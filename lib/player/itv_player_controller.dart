import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mirrors the state the web player keeps in usePlayer.ts: live latency, DVR window,
/// quality (Auto starting at 720p + 720/480/240), subtitles, audio tracks, low-latency, data saver.

enum QualityPref { auto, p720, p480, p240 }

extension QualityPrefX on QualityPref {
  int? get height => switch (this) {
        QualityPref.auto => null,
        QualityPref.p720 => 720,
        QualityPref.p480 => 480,
        QualityPref.p240 => 240,
      };
  static QualityPref fromHeight(int? h) =>
      QualityPref.values.firstWhere((q) => q.height == h, orElse: () => QualityPref.auto);
}

class QualityOption {
  final int height;
  final VideoTrack track;
  const QualityOption(this.height, this.track);
  String get label => '${height}p';
}

class ItvPlayerController extends ChangeNotifier {
  /// [live] = false for VOD files (Odysee MP4): no live badge/latency/auto-quality, bigger read-ahead.
  ItvPlayerController(this.player, this._prefs, {this.live = true});

  final bool live;
  final Player player;
  final SharedPreferences _prefs;
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _autoTimer;
  Timer? _catchUpTimer;
  double _rate = 1.0;
  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners(); // async ticks may finish after dispose
  }

  // ---- state (read by the UI) ----
  bool playing = false;
  bool buffering = true;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  /// koniec załadowanego do bufora zakresu (mpv: demuxer-cache-time) — szary pasek na osi, tylko VOD
  Duration buffered = Duration.zero;
  double volume = 0.8; // 0..1
  bool muted = false;
  List<QualityOption> qualities = const [];
  QualityPref quality = QualityPref.auto;
  int? activeHeight;
  List<AudioTrack> audioTracks = const [];
  String? activeAudioId;
  List<SubtitleTrack> subtitleTracks = const [];
  String? activeSubtitleId; // null / 'no' = off
  bool lowLatency = false;
  bool dataSaver = false;
  bool statsVisible = false;
  double bandwidthMbps = 0;

  /// Seconds behind the live edge (mpv grows `duration` as the playlist advances).
  double get behindSeconds => (duration - position).inMilliseconds.clamp(0, 1 << 31) / 1000.0;
  bool get isLive => live && behindSeconds < (lowLatency ? 6 : 8);
  double get latencySeconds => behindSeconds;
  bool get hasSubtitles => subtitleTracks.isNotEmpty;
  bool get subtitlesOn => activeSubtitleId != null && activeSubtitleId != 'no' && activeSubtitleId != 'auto';

  NativePlayer? get _native => player.platform is NativePlayer ? player.platform as NativePlayer : null;

  // ---- lifecycle ----
  Future<void> init() async {
    quality = QualityPrefX.fromHeight(_prefs.getInt('itv.player.quality'));
    lowLatency = _prefs.getBool('itv.player.lowLatency') ?? false;
    dataSaver = _prefs.getBool('itv.player.dataSaver') ?? false;
    volume = _prefs.getDouble('itv.player.volume') ?? 0.8;
    muted = _prefs.getBool('itv.player.muted') ?? false;
    await player.setVolume(muted ? 0 : volume * 100);
    await _applyLatencyProps();

    void on<T>(Stream<T> s, void Function(T) f) => _subs.add(s.listen((v) {
          f(v);
          notifyListeners();
        }));
    on(player.stream.playing, (v) => playing = v);
    on(player.stream.buffering, (v) => buffering = v);
    on(player.stream.position, (v) => position = v);
    on(player.stream.duration, (v) => duration = v);
    on(player.stream.buffer, (v) => buffered = v);
    on(player.stream.tracks, _onTracks);
    on(player.stream.track, (t) {
      if (_openLevel == null) activeHeight = t.video.h;
      activeAudioId = t.audio.id;
      activeSubtitleId = t.subtitle.id;
    });

    if (live) {
      _autoTimer = Timer.periodic(const Duration(seconds: 4), (_) => _autoTick());
      _catchUpTimer = Timer.periodic(const Duration(seconds: 1), (_) => _catchUp());
    } else {
      _autoTimer = Timer.periodic(const Duration(seconds: 4), (_) => _vodAutoTick());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _autoTimer?.cancel();
    _catchUpTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  void _onTracks(Tracks t) {
    if (_openLevel != null) {
      _readOtherTracks(t);
      return;
    }
    // One entry per height (the higher bitrate wins is not knowable here, so the first one is kept).
    final byHeight = <int, VideoTrack>{};
    for (final v in t.video) {
      final h = v.h ?? 0;
      if (h > 0) byHeight.putIfAbsent(h, () => v);
    }
    // mpv empties the list when a film ends; keep the levels in the menu
    if (!live && byHeight.isEmpty && qualities.isNotEmpty) return;
    qualities = [for (final e in byHeight.entries) QualityOption(e.key, e.value)]
      ..sort((a, b) => b.height.compareTo(a.height));
    _readOtherTracks(t);
    if (quality == QualityPref.auto) {
      _startAtDefault();
    } else {
      _applyManual();
    }
  }

  void _readOtherTracks(Tracks t) {
    audioTracks = t.audio.where((a) => a.id != 'auto' && a.id != 'no').toList();
    subtitleTracks = t.subtitle.where((s) => s.id != 'auto' && s.id != 'no').toList();
    _restoreSubtitlePref();
  }

  // ---- quality ----
  /// Set for a film or a live channel whose levels are separate playlists: opens the one of that height.
  /// Only one is loaded at a time, because mpv reads every level of a master playlist
  /// before the first picture, which takes seconds.
  Future<void> Function(int height)? _openLevel;

  void useLevels(Iterable<int> heights, int loaded, Future<void> Function(int height) open) {
    _openLevel = open;
    final sorted = heights.toList()..sort((a, b) => b.compareTo(a));
    qualities = [for (final h in sorted) QualityOption(h, VideoTrack.auto())];
    activeHeight = loaded;
    _stalls = -_openingTicks;
    notifyListeners();
  }

  /// The film is opened some other way now: the levels are mpv's video tracks again.
  void useTracks() {
    _openLevel = null;
    qualities = const [];
  }

  /// Which of [heights] to load first: the chosen one, else 720p (480p with data saver).
  int? heightAtLoad(Iterable<int> heights) {
    final sorted = heights.toList()..sort((a, b) => b.compareTo(a));
    final cap = quality.height ?? (dataSaver ? 480 : 720);
    return sorted.where((h) => h <= cap).firstOrNull ?? sorted.lastOrNull;
  }

  void _select(QualityOption pick) {
    if (activeHeight == pick.height) return;
    final open = _openLevel;
    if (open == null) {
      player.setVideoTrack(pick.track);
    } else {
      activeHeight = pick.height;
      _stalls = -_openingTicks;
      open(pick.height);
    }
  }

  /// Auto starts at 720p (or the closest lower level), 480p with data saver.
  void _startAtDefault() {
    final cap = dataSaver ? 480 : 720;
    final pick = qualities.where((q) => q.height <= cap).firstOrNull ?? qualities.lastOrNull;
    if (pick != null) _select(pick);
  }

  void _applyManual() {
    final want = quality.height;
    if (want == null || qualities.isEmpty) return;
    final pick = qualities.where((q) => q.height == want).firstOrNull ??
        qualities.where((q) => q.height < want).firstOrNull ??
        qualities.last;
    _select(pick);
  }

  void setQuality(QualityPref q) {
    quality = q;
    _prefs.setInt('itv.player.quality', q.height ?? 0);
    if (q == QualityPref.auto) {
      _startAtDefault();
    } else {
      _applyManual();
    }
    notifyListeners();
  }

  void setDataSaver(bool on) {
    dataSaver = on;
    _prefs.setBool('itv.player.dataSaver', on);
    if (quality == QualityPref.auto) _startAtDefault();
    notifyListeners();
  }

  // mpv does NOT adapt bitrate by itself (it plays the variant it was told to), so "Auto" is done
  // here: measure the network read speed and move between levels with hysteresis.
  static const _needMbps = {720: 2.8, 480: 1.2, 240: 0.4}; // ladder from the plan: 2.8 / 1.2 / 0.4 Mb/s
  int _upVotes = 0;

  Future<void> _autoTick() async {
    // Levels which are separate playlists: a switch reopens the stream and the read
    // speed of one live level says little, so go by stalls here too.
    if (_openLevel != null) return _vodAutoTick();
    final native = _native;
    if (native == null) return;
    try {
      final raw = await native.getProperty('cache-speed'); // bytes per second
      final mbps = (double.tryParse(raw) ?? 0) * 8 / 1e6;
      if (mbps > 0) bandwidthMbps = bandwidthMbps == 0 ? mbps : bandwidthMbps * 0.7 + mbps * 0.3;
    } catch (_) {
      return;
    }
    if (quality != QualityPref.auto || qualities.length < 2 || activeHeight == null) return;
    final cap = dataSaver ? 480 : 99999;
    final fit = qualities.where((q) => q.height <= cap && (_needMbps[q.height] ?? 0) <= bandwidthMbps * 0.7);
    final target = fit.firstOrNull ?? qualities.last; // best level that fits, else the lowest
    if (target.height < activeHeight! || buffering) {
      _upVotes = 0;
      if (target.height < activeHeight!) _select(target); // down: immediately
    } else if (target.height > activeHeight!) {
      if (++_upVotes >= 3) {
        _upVotes = 0;
        _select(target); // up: only after 3 good ticks (~12 s)
      }
    } else {
      _upVotes = 0;
    }
    notifyListeners();
  }

  // A film buffers far ahead, so the read speed says nothing once the buffer is full.
  // "Auto" for a film with several levels goes by stalls instead.
  // opening a playlist buffers for a moment, which must not count as a stall
  static const _openingTicks = 3;
  int _stalls = 0;
  int _calm = 0;

  void _vodAutoTick() {
    if (quality != QualityPref.auto || qualities.length < 2 || !playing) return;
    final i = qualities.indexWhere((q) => q.height == activeHeight); // highest first
    if (i < 0) return;
    if (buffering) {
      _calm = 0;
      if (++_stalls >= 2 && i < qualities.length - 1) {
        _stalls = 0;
        _select(qualities[i + 1]); // stalled for two ticks: one level down
      }
    } else {
      if (_stalls > 0) _stalls = 0;
      final cap = dataSaver ? 480 : 720;
      if (++_calm >= 30 && i > 0 && qualities[i - 1].height <= cap) {
        _calm = 0;
        _select(qualities[i - 1]); // two smooth minutes: one level up
      }
    }
  }

  // ---- audio / subtitles ----
  void setAudio(AudioTrack t) => player.setAudioTrack(t);

  void setSubtitle(SubtitleTrack? t) {
    player.setSubtitleTrack(t ?? SubtitleTrack.no());
    _prefs.setString('itv.player.subtitleLang', t?.language ?? '');
  }

  void _restoreSubtitlePref() {
    final lang = _prefs.getString('itv.player.subtitleLang');
    if (lang == null || lang.isEmpty || subtitlesOn) return;
    final hit = subtitleTracks.where((s) => s.language == lang).firstOrNull;
    if (hit != null) player.setSubtitleTrack(hit);
  }

  // ---- transport ----
  void togglePlay() => player.playOrPause();

  Duration _seekTarget = Duration.zero;
  DateTime _seekAt = DateTime(0);

  void seekBy(Duration d) {
    final now = DateTime.now();
    // seeks in quick succession add up, even before the player reports the new position
    final recent = now.difference(_seekAt) < const Duration(milliseconds: 600);
    var to = (recent ? _seekTarget : position) + d;
    if (to < Duration.zero) to = Duration.zero;
    if (duration > Duration.zero && to > duration) to = duration;
    _seekTarget = to;
    _seekAt = now;
    player.seek(to);
  }

  void seekTo(Duration d) => player.seek(d);

  void goLive() {
    // stay a few segments behind the edge, otherwise there is nothing to buffer
    final margin = Duration(milliseconds: (_targetDelay * 1000).round());
    if (duration > margin) player.seek(duration - margin);
    player.play();
  }

  void setVolume(double v) {
    volume = v.clamp(0.0, 1.0);
    muted = volume == 0;
    player.setVolume(volume * 100);
    _prefs.setDouble('itv.player.volume', volume == 0 ? 0.8 : volume);
    _prefs.setBool('itv.player.muted', muted);
    notifyListeners();
  }

  void toggleMute() {
    muted = !muted;
    player.setVolume(muted ? 0 : volume * 100);
    _prefs.setBool('itv.player.muted', muted);
    notifyListeners();
  }

  void toggleStats() {
    statsVisible = !statsVisible;
    notifyListeners();
  }

  // ---- latency ----
  /// Delay behind the live edge the player tries to keep, in seconds.
  double get _targetDelay => lowLatency ? 3.5 : 4.5;

  /// Every stall pushes playback further behind; win it back by playing 5 % faster.
  /// More than 10 s behind means the viewer rewound on purpose, so leave it alone.
  void _catchUp() {
    final behind = behindSeconds;
    var rate = _rate;
    if (buffering || !playing || behind > 10 || behind <= _targetDelay) {
      rate = 1.0;
    } else if (behind > _targetDelay + 0.7) {
      rate = 1.05;
    }
    if (rate != _rate) {
      _rate = rate;
      player.setRate(rate);
    }
  }

  Future<void> setLowLatency(bool on) async {
    lowLatency = on;
    _prefs.setBool('itv.player.lowLatency', on);
    await _applyLatencyProps();
    if (on) goLive();
    notifyListeners();
  }

  Future<void> _applyLatencyProps() async {
    final n = _native;
    if (n == null) return;
    if (!live) {
      // VOD: buffer ~2 min ahead (like YouTube) instead of the whole file; mpv keeps filling it while paused
      await n.setProperty('cache', 'yes');
      await n.setProperty('demuxer-readahead-secs', '120');
      await n.setProperty('demuxer-max-bytes', '150MiB');
      await n.setProperty('demuxer-max-back-bytes', '64MiB');
      return;
    }
    await n.setProperty('cache', 'yes');
    // when the buffer runs dry, wait until there is something in it again instead of stuttering
    await n.setProperty('cache-pause', 'yes');
    await n.setProperty('cache-pause-wait', lowLatency ? '1' : '2');
    await n.setProperty('demuxer-readahead-secs', lowLatency ? '6' : '20');
    await n.setProperty('demuxer-max-back-bytes', '64MiB'); // back buffer = DVR window (-10 s / seek bar)
    await n.setProperty('hls-bitrate', 'max'); // we choose the level ourselves via video tracks
  }
}

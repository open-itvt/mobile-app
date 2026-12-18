import 'dart:async';

import 'package:flutter/material.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'itv_player_controller.dart';
import 'package:itvt_dev/tv/pairing/pairing_manager.dart';

import 'itv_player_gate.dart';
import 'itv_player_view.dart';
import 'itv_theme.dart';

import '../services/odysee_playback.dart'; // installCaBundle, applyTls, clientWithBundle, OdyseeResolver, isPlayable, OdyseeLiveException
import '../widgets/load_error_view.dart';
import '../services/local_vod.dart';
import '../services/playback_session.dart';
import 'itv_settings_panel.dart';
import 'package:itvt_dev/player/video_output.dart';
import 'package:itvt_dev/pages/subpage/media_kit/cast_controller.dart';
import 'package:itvt_dev/pages/subpage/media_kit/widgets/cast_overlay.dart';
import 'package:itvt_dev/pages/subpage/media_kit/widgets/device_picker_dialog.dart';

/// Native Odysee VOD player v2: same resolve / TLS-bundle / Referer logic as OdyseeMpvScreen,
/// but with the shared ItvPlayerView UI (seek bar, ±10 s, subtitles/audio when the file has them,
/// the settings menu with the "Odtwarzacz" row).
///
/// Use it through ItvPlayerGate (see odysee_launch.dart) so that failures fall back to the web embed.
class OdyseeNativeScreen extends StatefulWidget {
  final String pageUrl; // https://odysee.com/@itvt:9/<name>:<x> (embed links are normalised)
  final String title;
  final String? claimId;
  final Duration? startAt;
  final ItvGateControl gate;
  final ItvTheme theme;
  final bool isTv;
  final VoidCallback? onBack;
  final List<ItvExtraRow> extraRows;
  /// TV: receives the handler for phone remote commands ("play", "pause", "seek_f", ...).
  final void Function(void Function(String) handler)? bindRemote;
  const OdyseeNativeScreen({
    super.key,
    required this.pageUrl,
    required this.title,
    this.claimId,
    this.startAt,
    required this.gate,
    this.theme = ItvTheme.blue,
    this.isTv = false,
    this.onBack,
    this.extraRows = const [],
    this.bindRemote,
  });

  @override
  State<OdyseeNativeScreen> createState() => _OdyseeNativeScreenState();
}

class _OdyseeNativeScreenState extends State<OdyseeNativeScreen> {
  late final Player _player = Player(configuration: const PlayerConfiguration(bufferSize: 32 * 1024 * 1024));
  late VideoController _video; // set in _start, before the controller
  ItvPlayerController? _ctrl;
  CastController? _cast; // phone only
  StreamSubscription<bool>? _playingSub; // TV only
  StreamSubscription<Duration>? _positionSub; // TV only
  String? _error;
  String _status = '';
  late final PlaybackHandle _session;

  String _s(String key) => mounted ? t(context, key) : '';
  bool _disposed = false;
  bool get _fs => MediaQuery.of(context).orientation == Orientation.landscape;

  @override
  void initState() {
    super.initState();
    widget.bindRemote?.call((a) {
      handleRemote(a);
    });
    _session = PlaybackSession.instance.attachPlayer(_player,
        title: widget.title, live: false, step: (d) => _ctrl?.seekBy(Duration(seconds: 10 * d)));
    if (widget.isTv) {
      _playingSub = _player.stream.playing.listen(PairingManager().updatePlaying);
      _positionSub = _player.stream.position.listen(PairingManager().updatePosition);
    } else {
      // only the iTVT TV app can open an Odysee page, so no Google Cast / DLNA here
      _cast = CastController(
        player: _player,
        videoUrl: _pageUrl,
        channelName: widget.title,
        claimId: widget.claimId,
        appOnly: true,
      );
      _cast!.addListener(() => _session.casting = _cast!.isCasting);
    }
    _start();
  }

  @override
  void dispose() {
    _disposed = true;
    widget.bindRemote?.call((_) {});
    _playingSub?.cancel();
    _positionSub?.cancel();
    _session.release();
    final cast = _cast;
    if (cast != null) {
      if (cast.isCastingToApp) cast.stopCasting(); // as when leaving a live channel
      cast.dispose();
    }
    _ctrl?.dispose();
    _player.dispose();
    super.dispose();
  }

  String get _pageUrl => widget.pageUrl.replaceFirst('/\$/embed/', '/');

  int _switches = 0;
  Duration? _switching; // where to return to while another quality is opening
  bool _resumeAfterSwitch = false;

  bool get _mayPlay => (!(_cast?.isCasting ?? false) || _cast!.isPlaying) && _session.mayStart();

  /// Our own film is a plain HLS stream: nothing to resolve, no Referer to send.
  Future<void> _openLocal() async {
    final p = _player.platform;
    if (p is NativePlayer) {
      await p.setProperty('tls-verify', 'yes');
      await p.setProperty('tls-ca-file', await installCaBundle());
    }
    if (_disposed) return;
    setState(() => _status = _s('video_loading'));
    String? failure;
    final errors = _player.stream.error.listen((e) => failure = e);
    try {
      final master = Uri.parse(localVodStreamUrl(_pageUrl));
      final levels = await _levels(master);
      if (_disposed) return;
      var url = master;
      final height = levels.isEmpty ? null : _ctrl!.heightAtLoad(levels.keys);
      if (height == null) {
        _ctrl!.useTracks(); // no list: mpv reads the master playlist itself
      } else {
        url = levels[height]!;
        _ctrl!.useLevels(levels.keys, height, (h) => _switchLevel(levels[h]!));
      }
      // Opened paused and started once there is a picture: asked to play straight away,
      // mpv can run past the end of a short film before its first frame is shown.
      await _player.open(Media(url.toString()), play: false);
      // mpv does not throw when it cannot load (e.g. a wrong device clock makes TLS fail):
      // without a picture in time, say so instead of spinning for ever
      for (var i = 0; i < 200; i++) {
        if (_disposed) return;
        if ((_player.state.width ?? 0) > 0) {
          if (_mayPlay) await _player.play();
          return;
        }
        if (failure != null && _player.state.duration == Duration.zero && i >= 60) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      throw '${_s('video_check_clock')}${failure == null ? '' : '\n$failure'}';
    } finally {
      await errors.cancel();
    }
  }

  /// The levels a master playlist offers, by height. Empty when it cannot be read.
  Future<Map<int, Uri>> _levels(Uri master) async {
    final client = clientWithBundle(await installCaBundle());
    try {
      final res = await client.get(master).timeout(const Duration(seconds: 10));
      return {
        for (final m in RegExp(r'#EXT-X-STREAM-INF:[^\n]*RESOLUTION=\d+x(\d+)[^\n]*\n([^#\s]\S*)').allMatches(res.body))
          int.parse(m[1]!): master.resolve(m[2]!),
      };
    } catch (_) {
      return {};
    } finally {
      client.close();
    }
  }

  /// Another quality of the same film: open its playlist and go back to the same place.
  Future<void> _switchLevel(Uri url) async {
    final turn = ++_switches;
    final at = _switching ?? _player.state.position;
    final resume = _player.state.playing || (_switching != null && _resumeAfterSwitch);
    _switching = at;
    _resumeAfterSwitch = resume;
    await _player.open(Media(url.toString()), play: false);
    for (var i = 0; i < 200 && (_player.state.width ?? 0) == 0; i++) {
      if (_disposed || turn != _switches) return;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (_disposed || turn != _switches) return;
    await _jumpTo(at);
    if (_disposed || turn != _switches) return;
    _switching = null;
    if (resume && _mayPlay) await _player.play();
  }

  Future<void> _start() async {
    setState(() {
      _error = null;
      _status = _s('odysee_connecting');
    });
    try {
      final ctrl = _ctrl ?? ItvPlayerController(_player, await SharedPreferences.getInstance(), live: false);
      if (_ctrl == null) {
        _video = await createVideoOutput(_player);
        await ctrl.init();
        _ctrl = ctrl;
      }
      if (isLocalVod(_pageUrl)) {
        await _openLocal();
      } else {
        await _openOdysee();
      }
      final start = widget.startAt;
      if (start != null) await _jumpTo(start);
      if (!_disposed) setState(() => _status = '');
    } on OdyseeLimitedException {
      // 429: play it in Odysee's web player, also when "Embed" is chosen.
      // Only for this video, the remembered choice stays.
      if (!_disposed) widget.gate.openWeb();
    } on OdyseeLiveException {
      _fail(_s('odysee_recording'));
    } catch (e) {
      _fail('$e');
    }
  }

  Future<void> _openOdysee() async {
      final ca = await installCaBundle();
      await applyTls(_player, ca); // tls-verify + bundled CA + Referer + ytdl=no + timeout
      final client = clientWithBundle(ca);
      final url = await OdyseeResolver(client).streamUrl(_pageUrl);
      if (_disposed) return;
      setState(() => _status = _s('stream_checking'));
      if (!await isPlayable(client, url)) {
        throw _s('stream_denied');
      }
      if (_disposed) return;
      setState(() => _status = _s('video_loading'));
      await _player.open(
          Media(url.toString(), httpHeaders: const {'Referer': 'https://odysee.com/'}),
          play: _mayPlay);
  }

  /// Media(start:) has no effect here, and mpv silently drops a seek sent while the
  /// file is still starting, so it is sent again until the position has really moved.
  /// Not while mpv is still fetching the new place: that takes several seconds on a
  /// long film, and another seek would throw the download away and start it again.
  Future<void> _jumpTo(Duration target) async {
    final p = _player.platform;
    var idle = 0; // seconds since the last seek in which mpv was not working on it
    var sent = false;
    for (var second = 0; second < 90; second++) {
      if (_disposed) return;
      if (_player.state.position >= target - const Duration(seconds: 2)) return;
      final busy = _player.state.buffering || (p is NativePlayer && await p.getProperty('seeking') == 'yes');
      idle = busy ? 0 : idle + 1;
      if (_disposed) return;
      if (_player.state.duration > Duration.zero && (!sent || idle >= 3)) {
        await _player.seek(target);
        sent = true;
        idle = 0;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  /// Auto mode: hand over to the web embed. Native mode: show the error with a retry.
  void _fail(String why) {
    if (_disposed) return;
    if (widget.gate.mode == PlayerMode.auto) {
      widget.gate.fallbackToWeb();
    } else {
      setState(() => _error = why);
    }
  }

  Future<void> _toggleFs() => _fs ? ItvFullscreen.portrait() : ItvFullscreen.enter();

  /// Hook for PairingManager / itvt-tvp ("play","pause","seek_f","seek_b","stop").
  Future<void> handleRemote(String action) async {
    final c = _ctrl;
    if (c == null) return;
    switch (action) {
      case 'play':
        await _player.play();
      case 'pause':
        await _player.pause();
      case 'seek_f':
        c.seekBy(const Duration(seconds: 10));
      case 'seek_b':
        c.seekBy(const Duration(seconds: -10));
      case 'stop':
        if (mounted) Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: PlaybackSession.instance.inPip,
        builder: (context, _, __) => _screen(context),
      );

  Widget _screen(BuildContext context) {
    if (_error != null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Stack(fit: StackFit.expand, children: [
          LoadErrorView(
            message: _s(isLocalVod(_pageUrl) ? 'video_failed' : 'odysee_failed'),
            details: _error,
            onRetry: _start,
          ),
          if (!isLocalVod(_pageUrl)) ItvSwitchChip(gate: widget.gate), // let the user move to the web player manually
        ]),
      );
    }
    final c = _ctrl;
    final cast = _cast;
    if (!widget.isTv && c != null && PlaybackSession.instance.inPip.value) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Video(controller: _video, fill: Colors.black, controls: NoVideoControls),
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        if (c != null)
          ItvPlayerView(
            ctrl: c,
            video: _video,
            title: widget.title,
            theme: widget.theme,
            isTv: widget.isTv,
            bindRemote: widget.isTv ? PairingManager().bindScreen : null,
            isFullscreen: _fs,
            live: false,
            busy: _status.isNotEmpty,
            onPip: widget.isTv ? null : PlaybackSession.instance.enterPip,
            extraRows: [if (!isLocalVod(_pageUrl)) widget.gate.menuRow(context), ...widget.extraRows],
            onFullscreen: widget.isTv ? null : _toggleFs,
            onBack: widget.onBack,
            onCast: cast == null
                ? null
                : () => showDialog(context: context, builder: (_) => DevicePickerDialog(controller: cast)),
          ),
        if (_status.isNotEmpty)
          Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 12),
              Text(_status, style: const TextStyle(color: Colors.white70)),
            ]),
          ),
        if (cast != null) ListenableBuilder(listenable: cast, builder: (_, __) => CastOverlay(controller: cast)),
      ]),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/player/itv_player_controller.dart';
import 'package:itvt_dev/player/itv_player_gate.dart';
import 'package:itvt_dev/player/itv_player_view.dart';
import 'package:itvt_dev/player/low_latency.dart';
import 'package:itvt_dev/player/video_output.dart';
import 'package:itvt_dev/services/channels.dart';
import 'package:itvt_dev/services/playback_session.dart';
import 'package:itvt_dev/services/web_player_url.dart';
import 'package:itvt_dev/tv/pairing/pairing_manager.dart';
import 'package:itvt_dev/tv/theme.dart';
import 'package:itvt_dev/tv/widgets/tv_focusable.dart';
import 'package:itvt_dev/tv/widgets/vod_web_player.dart';
import 'package:itvt_dev/player/live_levels.dart';
import 'package:itvt_dev/player/live_watchdog.dart';

/// Live channel on TV: mpv with the new player UI, or the web player.
/// Remote: OK play/pause, left/right ±10 s (hold to keep going), up settings, down channel list,
/// CH+/CH- next/previous channel.
class TvMpvPlayerScreen extends StatefulWidget {
  final String videoUrl;
  final String channelName;
  const TvMpvPlayerScreen({super.key, required this.videoUrl, required this.channelName});

  @override
  State<TvMpvPlayerScreen> createState() => _TvMpvPlayerScreenState();
}

class _TvMpvPlayerScreenState extends State<TvMpvPlayerScreen> {
  late String _url = widget.videoUrl;
  late String _name = widget.channelName;

  @override
  Widget build(BuildContext context) {
    Widget native(ItvGateControl gate) => _TvNativeLive(
          videoUrl: _url,
          channelName: _name,
          gate: gate,
          onChannelChanged: (url, name) {
            _url = url;
            _name = name;
          },
        );

    return ItvPlayerGate(
      prefsKey: 'live',
      nativeBuilder: (_, gate) => native(gate),
      webBuilder: (_, gate) {
        final slug = slugFromStreamUrl(_url);
        if (slug == null) return native(gate);
        return VodWebPlayer(
          embedUrl: webPlayerUrl(channel: slug, embedLayout: true).toString(),
          title: _name,
        );
      },
    );
  }
}

class _TvNativeLive extends StatefulWidget {
  final String videoUrl;
  final String channelName;
  final ItvGateControl gate;
  final void Function(String url, String name) onChannelChanged;
  const _TvNativeLive({
    required this.videoUrl,
    required this.channelName,
    required this.gate,
    required this.onChannelChanged,
  });

  @override
  State<_TvNativeLive> createState() => _TvNativeLiveState();
}

class _TvNativeLiveState extends State<_TvNativeLive> {
  late final Player _player = Player();
  late final VideoController _video; // set in _setup, before the controller
  ItvPlayerController? _ctrl;
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _reconnectTimer;
  LiveWatchdog? _watchdog;
  Timer? _webFallbackTimer;
  bool _ready = false;
  late final PlaybackHandle _session;
  late String _url = widget.videoUrl;
  String? _levelUrl; // the chosen quality's playlist
  String get _playUrl => _levelUrl ?? _url;
  late String _name = widget.channelName;
  List<Map<String, dynamic>> _channels = [];

  @override
  void initState() {
    super.initState();
    _session = PlaybackSession.instance.attachPlayer(_player, title: _name, live: true);
    _setup();
    loadChannelList().then((list) {
      if (mounted) _channels = list.channels;
    });
    PairingManager().claimPlayer(this, _name, _onCommand);
  }

  void _onCommand(String action) {
    if (!mounted) return;
    switch (action) {
      case 'play':
        _player.play();
      case 'pause' || 'stop':
        _player.pause();
      case 'seek_f':
        _ctrl?.seekBy(const Duration(seconds: 10));
      case 'seek_b':
        _ctrl?.seekBy(const Duration(seconds: -10));
    }
  }

  Future<void> _setup() async {
    // before the stream is opened, and before our own decoder settings (it sets its own)
    _video = await createVideoOutput(_player);
    final ctrl = ItvPlayerController(_player, await SharedPreferences.getInstance());
    if (!mounted) {
      ctrl.dispose();
      return;
    }
    _subs.add(_player.stream.width.listen((w) {
      if (w != null && w > 0) {
        _ready = true;
        _webFallbackTimer?.cancel();
        PairingManager().videoStarted();
      }
    }));
    _subs.add(_player.stream.playing.listen(PairingManager().updatePlaying));
    _subs.add(_player.stream.error.listen((e) {
      debugPrint('Player error: $e');
      _reconnect();
    }));
    _subs.add(_player.stream.completed.listen((done) {
      if (done) _reconnect();
    }));
    await ctrl.init();
    if (mounted && !await isAndroidEmulator()) await applyTvDecoding(_player);
    if (mounted) await applyLiveLowLatency(_player, startIndex: ctrl.lowLatency ? -1 : -2);
    if (!mounted) {
      ctrl.dispose();
      return;
    }
    setState(() => _ctrl = ctrl);
    _open();
    _watchdog = LiveWatchdog(_player,
        isLive: () => slugFromStreamUrl(_url) != null,
        reopen: () => _player.open(Media(_playUrl), play: _session.mayStart()));
  }

  /// Chooses which playlist of the channel to open. False if the channel changed meanwhile.
  Future<bool> _prepareLevels(ItvPlayerController ctrl, String Function() current) async {
    final url = current();
    _levelUrl = null;
    ctrl.useTracks();
    final levels = await liveLevels(url);
    if (!mounted || url != current()) return false;
    if (levels.length > 1) {
      final height = ctrl.heightAtLoad(levels.keys)!;
      _levelUrl = levels[height];
      ctrl.useLevels(levels.keys, height, (h) async {
        _levelUrl = levels[h];
        _player.open(Media(_playUrl), play: _session.mayStart());
      });
    }
    return true;
  }

  /// Opens [_url] in the preferred quality.
  Future<void> _open() async {
    final ctrl = _ctrl;
    _webFallbackTimer?.cancel();
    if (ctrl != null && !await _prepareLevels(ctrl, () => _url)) return;
    _player.open(Media(_playUrl), play: _session.mayStart());
    _webFallbackTimer?.cancel();
    if (_ready) return;
    _webFallbackTimer = Timer(const Duration(seconds: 15), () {
      if (mounted && !_ready && slugFromStreamUrl(_url) != null) widget.gate.fallbackToWeb();
    });
  }

  /// Reopens only if playback has really stopped: mpv also reports harmless errors.
  void _reconnect() {
    if (_reconnectTimer?.isActive ?? false) return;
    final before = _player.state.position;
    _reconnectTimer = Timer(const Duration(seconds: 6), () {
      if (!mounted) return;
      final moving = !_player.state.completed && _player.state.position > before;
      if (!moving && !(_watchdog?.pausedByUser ?? false)) _player.open(Media(_playUrl), play: _session.mayStart());
    });
  }

  void _switchChannel(Map<String, dynamic> ch) {
    _reconnectTimer?.cancel();
    setState(() {
      _url = ch['url'] as String;
      _name = (ch['name'] ?? 'iTVT').toString();
      _ready = false;
    });
    widget.onChannelChanged(_url, _name);
    _session.setTitle(_name);
    PairingManager().claimPlayer(this, _name, _onCommand);
    _open();
  }

  void _stepChannel(int step) {
    if (_channels.length < 2) return;
    final current = _channels.indexWhere((c) => c['name'] == _name);
    _switchChannel(_channels[(current + step) % _channels.length]);
  }

  void _showChannels() {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: TvTheme.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: SizedBox(
          width: 450,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(t(context, 'channels_list'),
                  style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
            ),
            const Divider(color: Colors.white12, height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _channels.length,
                itemBuilder: (_, i) {
                  final ch = _channels[i];
                  final name = (ch['name'] ?? 'iTVT').toString();
                  final selected = name == _name;
                  return TvFocusable(
                    autofocus: selected || (i == 0 && !_channels.any((c) => c['name'] == _name)),
                    onTap: () {
                      Navigator.pop(ctx);
                      _switchChannel(ch);
                    },
                    child: ListTile(
                      leading: Icon(Icons.tv, color: selected ? TvTheme.accent : Colors.white70),
                      title: Text(name, style: const TextStyle(color: Colors.white)),
                    ),
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  void dispose() {
    PairingManager().releasePlayer(this);
    _session.release();
    _reconnectTimer?.cancel();
    _watchdog?.cancel();
    _webFallbackTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _ctrl?.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _ctrl;
    return Scaffold(
      backgroundColor: Colors.black,
      body: ctrl == null
          ? const Center(child: CircularProgressIndicator(color: Colors.white))
          : ItvPlayerView(
              ctrl: ctrl,
              video: _video,
              title: _name,
              isTv: true,
              onBack: () => Navigator.of(context).pop(),
              onChannels: _showChannels,
              onChannelStep: _stepChannel,
              bindRemote: PairingManager().bindScreen,
            ),
    );
  }
}

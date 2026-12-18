import 'package:flutter/material.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:io';

import 'media_kit/cast_controller.dart';
import 'media_kit/widgets/cast_overlay.dart';
import 'media_kit/widgets/device_picker_dialog.dart';
import '../../player/itv_player_controller.dart';
import '../../player/itv_player_gate.dart';
import '../../player/itv_player_view.dart';
import '../../player/itv_settings_panel.dart';
import '../../player/low_latency.dart';
import '../../player/odysee_launch.dart';
import '../../player/web_live_screen.dart';
import '../../services/channels.dart';
import '../../services/local_vod.dart';
import '../../services/playback_session.dart';
import '../../services/web_player_url.dart';
import '../../widgets/live_info_panel.dart';
import 'package:itvt_dev/player/live_levels.dart';
import 'package:itvt_dev/player/live_watchdog.dart';

/// Entry point for all playback on the phone.
/// VOD ([vodEmbedUrl] set) goes to the Odysee player, anything else is a live channel.
/// Both have the Auto / Native / Web switch.
class MediaKitPlayerPage extends StatefulWidget {
  final String videoUrl;
  final String channelName;
  final String? vodEmbedUrl;
  final String? vodId;
  const MediaKitPlayerPage({super.key, required this.videoUrl, required this.channelName, this.vodEmbedUrl, this.vodId});

  @override
  State<MediaKitPlayerPage> createState() => _MediaKitPlayerPageState();
}

class _MediaKitPlayerPageState extends State<MediaKitPlayerPage> {
  // Current channel, kept here so it survives switching between native and web.
  late String _url = widget.videoUrl;
  late String _name = widget.channelName;

  // Playback opens in landscape; the fullscreen button goes back to portrait.
  @override
  void initState() {
    super.initState();
    ItvFullscreen.open();
  }

  @override
  void dispose() {
    ItvFullscreen.close();
    super.dispose();
  }

  void _shareVod() {
    SharePlus.instance.share(ShareParams(text: vodShareLink(widget.vodId!)));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.vodEmbedUrl != null) {
      return OdyseeVodPlayer(
        pageUrl: widget.vodEmbedUrl!,
        title: widget.channelName,
        claimId: widget.vodId,
        extraRows: [if (widget.vodId != null) ItvExtraRow(t(context, 'share'), '', _shareVod)],
      );
    }

    Widget native(ItvGateControl gate) => _NativeLivePlayer(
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
        if (slug == null) return native(gate); // demo stream: the web player does not have it
        return WebLiveScreen(
          url: webPlayerUrl(channel: slug, embedLayout: true),
          gate: gate,
          onBack: () => Navigator.of(context).maybePop(),
        );
      },
    );
  }
}

class _NativeLivePlayer extends StatefulWidget {
  final String videoUrl;
  final String channelName;
  final ItvGateControl gate;
  final void Function(String url, String name) onChannelChanged;
  const _NativeLivePlayer({
    required this.videoUrl,
    required this.channelName,
    required this.gate,
    required this.onChannelChanged,
  });

  @override
  State<_NativeLivePlayer> createState() => _NativeLivePlayerState();
}

class _NativeLivePlayerState extends State<_NativeLivePlayer> {
  late final Player player = Player();
  late final VideoController controller = VideoController(player);
  late final CastController castController;
  ItvPlayerController? _ctrl;
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _reconnectTimer;
  LiveWatchdog? _watchdog;
  Timer? _offlineTimer;
  Timer? _webFallbackTimer;
  bool _isPlayerReady = false;
  late final PlaybackHandle _session;
  bool _menuOpen = false;
  String _channelName = '';
  String _currentVideoUrl = '';
  String? _levelUrl; // the chosen quality's playlist
  List<Map<String, dynamic>> _channelsList = [];
  // keeps the player's state when it moves between fullscreen and the small player
  final _viewKey = GlobalKey();
  bool _isNextChannelAttempted = false;

  void _enterPip() => PlaybackSession.instance.enterPip();

  /// Previous / next buttons of the notification and the PiP window.
  void _stepChannel(int direction) {
    if (_channelsList.length < 2) return;
    final i = _channelsList.indexWhere((ch) => ch['name'] == _channelName);
    final ch = _channelsList[(i < 0 ? 0 : i + direction) % _channelsList.length];
    _switchChannel(ch['url'] as String, (ch['name'] ?? 'iTVT').toString());
  }

  @override
  void initState() {
    super.initState();
    _channelName = widget.channelName;
    _currentVideoUrl = widget.videoUrl;
    _session = PlaybackSession.instance.attachPlayer(player, title: _channelName, live: true, step: _stepChannel);
    castController = CastController(
      player: player,
      videoUrl: widget.videoUrl,
      channelName: widget.channelName,
    );
    _setupPlayer();
    castController.init();
    _loadChannels();
  }

  Future<void> _setupPlayer() async {
    final ctrl = ItvPlayerController(player, await SharedPreferences.getInstance());
    if (!mounted) {
      ctrl.dispose();
      return;
    }

    _subs.add(player.stream.width.listen((width) {
      if (width != null && width > 0 && mounted && !_isPlayerReady) {
        _offlineTimer?.cancel();
        _webFallbackTimer?.cancel();
        setState(() => _isPlayerReady = true);
      }
    }));
    _subs.add(player.stream.error.listen((error) {
      debugPrint('Player error: $error');
      _handleReconnect();
    }));
    _subs.add(player.stream.completed.listen((completed) {
      if (completed) _handleReconnect();
    }));

    await ctrl.init();
    if (!mounted) {
      ctrl.dispose();
      return;
    }
    await applyLiveLowLatency(player, startIndex: ctrl.lowLatency ? -1 : -2);
    if (!mounted) {
      ctrl.dispose();
      return;
    }
    setState(() => _ctrl = ctrl);
    _openChannel();
    _watchdog = LiveWatchdog(player,
        isLive: () => slugFromStreamUrl(_currentVideoUrl) != null, reopen: _startPlayback);
  }

  /// Opens [_currentVideoUrl] in the preferred quality, then waits for the picture.
  Future<void> _openChannel() async {
    final ctrl = _ctrl;
    if (ctrl != null && !await _prepareLevels(ctrl, () => _currentVideoUrl)) return;
    _startPlayback();
    _startOfflineTimer();
    _startWebFallbackTimer();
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
        _startPlayback();
      });
    }
    return true;
  }

  void _startPlayback() {
    player.open(
      Media(_levelUrl ?? _currentVideoUrl, extras: {'title': _channelName, 'artist': 'iTVT App'}),
      // a reconnect must not resume the phone while the TV is paused
      play: (!castController.isCasting || castController.isPlaying) && _session.mayStart(),
    );
  }

  /// mpv also reports harmless errors (e.g. a decoder it then replaces), so reopen
  /// only if playback has really stopped moving.
  void _handleReconnect() {
    if (_reconnectTimer?.isActive ?? false) return;
    final before = player.state.position;
    _reconnectTimer = Timer(const Duration(seconds: 6), () {
      if (!mounted) return;
      final moving = !player.state.completed && player.state.position > before;
      // a paused viewer is not made to play again; the watchdog takes over on play
      if (!moving && !(_watchdog?.pausedByUser ?? false)) _startPlayback();
    });
  }

  /// "Auto" mode: no picture after 15 s -> web player.
  void _startWebFallbackTimer() {
    _webFallbackTimer?.cancel();
    _webFallbackTimer = Timer(const Duration(seconds: 15), () {
      if (mounted && !_isPlayerReady && slugFromStreamUrl(_currentVideoUrl) != null) {
        widget.gate.fallbackToWeb();
      }
    });
  }

  @override
  void dispose() {
    _reconnectTimer?.cancel();
    _watchdog?.cancel();
    _offlineTimer?.cancel();
    _webFallbackTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _session.release();

    // Stop casting to TV app if we are leaving the player
    if (castController.isCastingToApp) {
      castController.stopCasting();
    }

    castController.dispose();
    _ctrl?.dispose();
    player.dispose();
    super.dispose();
  }

  bool get _isFullscreen => MediaQuery.of(context).orientation == Orientation.landscape;

  Future<void> _toggleFullscreen() => _isFullscreen ? ItvFullscreen.portrait() : ItvFullscreen.enter();

  void _showCastPicker() {
    showDialog(
      context: context,
      builder: (context) => DevicePickerDialog(controller: castController),
    );
  }

  Future<void> _handleStopCasting() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C1E),
        title: Text(t(context, 'stop_casting_title'), style: const TextStyle(color: Colors.white)),
        content: Text(t(context, 'stop_casting_question'), style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t(context, 'no'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(t(context, 'yes'), style: const TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (confirm == true) await castController.stopCasting();
  }

  Future<void> _handleBack() async {
    if (!castController.isCasting) {
      Navigator.pop(context);
      return;
    }

    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C1E),
        title: Text(t(context, 'casting_in_progress'), style: const TextStyle(color: Colors.white)),
        content: Text(t(context, 'casting_what'), style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, 'cancel'), child: Text(t(context, 'cancel'), style: const TextStyle(color: Colors.grey))),
          TextButton(onPressed: () => Navigator.pop(context, 'keep'), child: Text(t(context, 'keep_casting'), style: const TextStyle(color: Colors.blue))),
          TextButton(onPressed: () => Navigator.pop(context, 'stop'), child: Text(t(context, 'stop_and_exit'), style: const TextStyle(color: Colors.red))),
        ],
      ),
    );

    if (!mounted) return;
    if (result == 'stop') {
      await castController.stopCasting();
      if (mounted) Navigator.pop(context);
    } else if (result == 'keep') {
      Navigator.pop(context);
    }
  }

  void _showChannelDrawer() {
    final isPortrait = MediaQuery.of(context).orientation == Orientation.portrait;
    if (isPortrait) {
      _showChannelBottomSheet();
    } else {
      _showChannelSideDrawer();
    }
  }

  Widget _channelListContent(BuildContext ctx) {
    return FutureBuilder<ChannelList>(
      future: loadChannelList(),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator(color: Colors.lightBlue));
        } else if (!snapshot.hasData) {
          return Center(child: Text(t(context, 'failed_to_load'), style: const TextStyle(color: Colors.grey)));
        }
        final channels = snapshot.data!.channels;
        return ListView.builder(
          itemCount: channels.length,
          itemBuilder: (context, index) {
            final ch = channels[index];
            final name = (ch['name'] ?? 'iTVT').toString();
            final isCurrent = _channelName == name;
            return ListTile(
              dense: true,
              leading: Icon(Icons.tv, color: isCurrent ? Colors.lightBlue : Colors.white, size: 20),
              title: Text(name, style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal)),
              trailing: isCurrent ? const Icon(Icons.check, color: Colors.lightBlue, size: 18) : null,
              onTap: () {
                Navigator.pop(ctx);
                if (!isCurrent) _showSwitchConfirmation(ch);
              },
            );
          },
        );
      },
    );
  }

  void _showChannelBottomSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.5,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(t(context, 'select_channel_short'), style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              const Divider(color: Colors.white24, height: 1),
              Flexible(child: _channelListContent(ctx)),
            ],
          ),
        );
      },
    );
  }

  void _showChannelSideDrawer() {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.only(right: 0, top: 0, bottom: 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              width: MediaQuery.of(ctx).size.width * 0.3,
              height: double.infinity,
              color: const Color(0xFF1C1C1E),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(t(context, 'select_channel_short'), style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                  ),
                  const Divider(color: Colors.white24, height: 1),
                  Expanded(child: _channelListContent(ctx)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showSwitchConfirmation(dynamic channel) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C1E),
        title: Text(t(context, 'switch_channel_title'), style: const TextStyle(color: Colors.white)),
        content: Text(
          t(context, 'switch_channel_body'),
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t(context, 'cancel'), style: const TextStyle(color: Colors.grey))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(t(context, 'switch'), style: const TextStyle(color: Colors.lightBlue))),
        ],
      ),
    );
    if (confirm == true && mounted) {
      final url = channel['url'] as String;
      final name = channel['name'] as String;
      _switchChannel(url, name);
    }
  }

  void _switchChannel(String url, String name) {
    _offlineTimer?.cancel();
    _reconnectTimer?.cancel();
    setState(() {
      _channelName = name;
      _currentVideoUrl = url;
      _isPlayerReady = false;
    });
    widget.onChannelChanged(url, name);
    _session.setTitle(name);
    _webFallbackTimer?.cancel();
    _openChannel();
  }

  void _loadChannels() async {
    final list = await loadChannelList();
    if (mounted) setState(() => _channelsList = list.channels);
  }

  void _startOfflineTimer() {
    _offlineTimer?.cancel();
    _offlineTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && !_isPlayerReady && !_isNextChannelAttempted) {
        _tryNextChannel();
      }
    });
  }

  void _tryNextChannel() {
    final currentIdx = _channelsList.indexWhere(
      (ch) => ch['name'] == _channelName,
    );
    if (currentIdx < 0 || _channelsList.length < 2) return;
    _isNextChannelAttempted = true;
    final next = _channelsList[(currentIdx + 1) % _channelsList.length];
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(t(context, 'channel_offline')),
          duration: const Duration(seconds: 3),
          behavior: SnackBarBehavior.floating,
        ),
      );
      _switchChannel(next['url'] as String, (next['name'] ?? 'iTVT').toString());
    }
  }

  Widget _playerView(ItvPlayerController ctrl) => ItvPlayerView(
        key: _viewKey,
        ctrl: ctrl,
        video: controller,
        title: _channelName,
        isFullscreen: _isFullscreen,
        onBack: _handleBack,
        onCast: castController.isCasting ? _handleStopCasting : _showCastPicker,
        onPip: Platform.isAndroid ? _enterPip : null,
        onFullscreen: _toggleFullscreen,
        onChannels: _showChannelDrawer,
        onMenuChanged: (open) => _menuOpen = open,
      );

  /// Portrait: small player on top, programme guide and channel list below.
  Widget _withInfoPanel(Widget player) {
    return Column(children: [
      SafeArea(
        bottom: false,
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: MediaQuery.removePadding(context: context, removeTop: true, removeBottom: true, child: player),
        ),
      ),
      Expanded(
        child: SafeArea(
          top: false,
          child: LiveInfoPanel(
            channels: _channelsList,
            currentName: _channelName,
            onSelect: (ch) => _switchChannel(ch['url'] as String, (ch['name'] ?? 'iTVT').toString()),
          ),
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _ctrl;
    return ListenableBuilder(
      listenable: Listenable.merge([castController, PlaybackSession.instance.inPip]),
      builder: (context, _) {
        _session.casting = castController.isCasting;
        return PopScope(
          canPop: !castController.isCasting,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop || _menuOpen) return;
            _handleBack();
          },
          child: Scaffold(
            backgroundColor: Colors.black,
            body: Stack(
              fit: StackFit.expand,
              children: [
                if (ctrl == null)
                  const Center(child: CircularProgressIndicator(color: Colors.lightBlue))
                else if (PlaybackSession.instance.inPip.value)
                  Video(controller: controller, fill: Colors.black, controls: NoVideoControls)
                else if (!_isFullscreen)
                  _withInfoPanel(_playerView(ctrl))
                else
                  _playerView(ctrl),
                CastOverlay(
                  controller: castController,
                  onStop: _handleStopCasting,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

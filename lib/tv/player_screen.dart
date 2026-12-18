import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import 'package:itvt_dev/services/channels.dart';
import 'package:itvt_dev/tv/tv_mpv_player_screen.dart';
import 'package:itvt_dev/config/player_config.dart';
import 'package:itvt_dev/tv/theme.dart';
import 'package:itvt_dev/tv/widgets/tv_focusable.dart';
import 'package:itvt_dev/tv/pairing/pairing_manager.dart';
import 'dart:async';
import 'package:itvt_dev/config/locale.dart';

class PlayerScreen extends StatelessWidget {
  final String videoUrl;
  final String channelName;

  const PlayerScreen({super.key, required this.videoUrl, required this.channelName});

  @override
  Widget build(BuildContext context) => PlayerConfig.tvUseMediaKit
      ? TvMpvPlayerScreen(videoUrl: videoUrl, channelName: channelName)
      : _ExoPlayerScreen(videoUrl: videoUrl, channelName: channelName);
}

class _ExoPlayerScreen extends StatefulWidget {
  final String videoUrl;
  final String channelName;

  const _ExoPlayerScreen({required this.videoUrl, required this.channelName});

  @override
  State<_ExoPlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<_ExoPlayerScreen> {
  VideoPlayerController? _controller;
  Timer? _reconnectTimer;
  Timer? _offlineTimer;
  bool _isPlayerReady = false;
  bool _controlsVisible = true;
  String _channelName = '';
  String _currentVideoUrl = '';
  List<Map<String, dynamic>> _channelsList = [];
  bool _isNextChannelAttempted = false;
  Timer? _controlsTimer;

  @override
  void initState() {
    super.initState();
    _channelName = widget.channelName;
    _currentVideoUrl = widget.videoUrl;
    _initPlayer(_currentVideoUrl);
    _loadChannels();
    _resetControlsTimer();
    
    // Update TV pairing state

    // Remote control integration
    PairingManager().claimPlayer(this, _channelName, (action) {
      if (!mounted || _controller == null) return;
      switch (action) {
        case 'play': _controller!.play(); break;
        case 'pause': _controller!.pause(); break;
        case 'stop': _controller!.pause(); break;
        case 'seek_f': _controller!.seekTo((_controller!.value.position) + const Duration(seconds: 10)); break;
        case 'seek_b': _controller!.seekTo((_controller!.value.position) - const Duration(seconds: 10)); break;
      }
      setState(() {});
      _resetControlsTimer();
    });
  }

  Future<void> _initPlayer(String url) async {
    String finalUrl = url;
    if (finalUrl.contains('odysee.com/\$/embed')) {
      finalUrl = finalUrl.replaceFirst('/\$/embed/', '/');
    }

    // Dispose old controller if exists
    final oldController = _controller;
    if (oldController != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await oldController.dispose();
      });
    }

    setState(() {
      _isPlayerReady = false;
      _controller = VideoPlayerController.networkUrl(
        Uri.parse(finalUrl),
        videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: false),
      );
    });

    try {
      await _controller!.initialize();
      if (mounted) {
        setState(() {
          _isPlayerReady = true;
        });
        _controller!.play();
        _controller!.addListener(_onControllerUpdate);
        PairingManager().videoStarted();
      }
    } catch (e) {
      debugPrint('Video player initialization failed: $e');
      _handleReconnect();
    }
  }

  void _onControllerUpdate() {
    if (!mounted || _controller == null) return;
    
    // Auto-reconnect or try next channel if error occurs
    if (_controller!.value.hasError) {
      _handleReconnect();
    }
    
    // Sync UI with playing state if needed
    if (_controller!.value.isPlaying && !_controlsVisible && _controlsTimer == null) {
        // Just keeping state in sync
    }
  }

  void _resetControlsTimer() {
    setState(() => _controlsVisible = true);
    _controlsTimer?.cancel();
    _controlsTimer = Timer(const Duration(seconds: 7), () {
      if (mounted && _controller?.value.isPlaying == true) {
        setState(() => _controlsVisible = false);
      }
      _controlsTimer = null;
    });
  }

  void _handleReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) {
        _initPlayer(_currentVideoUrl);
      }
    });
  }

  void _switchChannel(String url, String name) {
    _offlineTimer?.cancel();
    _isNextChannelAttempted = false;
    setState(() {
      _channelName = name;
      _currentVideoUrl = url;
    });
    _initPlayer(url);
    _resetControlsTimer();
  }

  void _loadChannels() async {
    final list = await loadChannelList();
    if (mounted) setState(() => _channelsList = list.channels);
  }

  @override
  void dispose() {
    PairingManager().releasePlayer(this);
    _reconnectTimer?.cancel();
    _offlineTimer?.cancel();
    _controlsTimer?.cancel();
    _controller?.removeListener(_onControllerUpdate);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: FocusScope(
        autofocus: true,
        onKey: (node, RawKeyEvent event) {
          if (event is RawKeyDownEvent) {
            if (event.logicalKey == LogicalKeyboardKey.escape) {
              return KeyEventResult.ignored;
            }
            if (!_controlsVisible) {
              _resetControlsTimer();
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: _resetControlsTimer,
          behavior: HitTestBehavior.opaque,
          child: Stack(children: [
            if (_controller != null && _controller!.value.isInitialized)
              Center(
                child: AspectRatio(
                  aspectRatio: _controller!.value.aspectRatio,
                  child: VideoPlayer(_controller!),
                ),
              ),
            
            if (!_isPlayerReady)
              const Center(child: CircularProgressIndicator(color: Colors.white)),

            if (_controlsVisible)
              _buildControls(),
          ]),
        ),
      ),
    );
  }

  Widget _buildControls() {
    return Stack(children: [
      // Top Bar
      Positioned(top: 0, left: 0, right: 0, child: Container(
        padding: const EdgeInsets.fromLTRB(24, 40, 24, 20),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Colors.black.withValues(alpha: 0.8), Colors.transparent]),
        ),
        child: Row(children: [
          TvFocusable(
            onTap: () => Navigator.pop(context),
            child: const Padding(
              padding: EdgeInsets.all(8.0),
              child: Icon(Icons.arrow_back, color: Colors.white, size: 28),
            ),
          ),
          const SizedBox(width: 16),
          Text(_channelName, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
          const Spacer(),
          if (!_isPlayerReady)
            Text(t(context, 'loading'), style: TextStyle(color: TvTheme.textSecondary)),
        ]),
      )),

      // Bottom Controls
      Positioned(left: 0, right: 0, bottom: 0, child: Container(
        padding: const EdgeInsets.fromLTRB(32, 60, 32, 32),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter,
              colors: [Colors.black.withValues(alpha: 0.9), Colors.transparent]),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          // Timeline placeholder for Live
          VideoProgressIndicator(
            _controller!,
            allowScrubbing: true,
            colors: VideoProgressColors(
              playedColor: TvTheme.accent,
              bufferedColor: Colors.white.withValues(alpha: 0.2),
              backgroundColor: Colors.white.withValues(alpha: 0.1),
            ),
          ),
          const SizedBox(height: 24),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _controlBtn(Icons.skip_previous, () {
              final idx = _channelsList.indexWhere((c) => c['name'] == _channelName);
              if (idx > 0) _switchChannel(_channelsList[idx - 1]['url'] as String, _channelsList[idx - 1]['name'] as String);
            }),
            const SizedBox(width: 24),
            _controlBtn(Icons.replay_10, () => _controller?.seekTo((_controller?.value.position ?? Duration.zero) - const Duration(seconds: 10))),
            const SizedBox(width: 24),
            TvFocusable(
              autofocus: true,
              onTap: () {
                if (_controller?.value.isPlaying == true) {
                  _controller?.pause();
                } else {
                  _controller?.play();
                }
                setState(() {});
                _resetControlsTimer();
              },
              child: Container(
                width: 48, height: 48,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white),
                child: Icon((_controller?.value.isPlaying ?? false) ? Icons.pause : Icons.play_arrow,
                    color: Colors.black, size: 28),
              ),
            ),
            const SizedBox(width: 24),
            _controlBtn(Icons.forward_10, () => _controller?.seekTo((_controller?.value.position ?? Duration.zero) + const Duration(seconds: 10))),
            const SizedBox(width: 24),
            _controlBtn(Icons.skip_next, () {
              final idx = _channelsList.indexWhere((c) => c['name'] == _channelName);
              if (idx < _channelsList.length - 1 && idx >= 0) {
                _switchChannel(_channelsList[idx + 1]['url'] as String, _channelsList[idx + 1]['name'] as String);
              }
            }),
            const SizedBox(width: 48),
            _controlBtn(Icons.format_list_bulleted, _showChannelDrawer),
          ]),
        ]),
      )),
    ]);
  }

  Widget _controlBtn(IconData icon, VoidCallback onTap) {
    return TvFocusable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Icon(icon, color: Colors.white, size: 20),
      ),
    );
  }

  void _showChannelDrawer() {
    _controlsTimer?.cancel();
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 100, vertical: 50),
        child: Container(
          width: 450,
          decoration: BoxDecoration(color: TvTheme.cardBg, borderRadius: BorderRadius.circular(20)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(padding: EdgeInsets.all(24), child: Text(t(context, 'channels_list'), style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold))),
            const Divider(color: Colors.white12, height: 1),
            Flexible(child: ListView.builder(
              shrinkWrap: true,
              itemCount: _channelsList.length,
              itemBuilder: (context, index) {
                final ch = _channelsList[index];
                final isSel = _channelName == ch['name'];
                return TvFocusable(
                  onTap: () { Navigator.pop(ctx); _switchChannel(ch['url'], ch['name']); },
                  child: ListTile(
                    leading: Icon(Icons.tv, color: isSel ? TvTheme.accent : Colors.white70),
                    title: Text(ch['name'], style: TextStyle(color: Colors.white, fontWeight: isSel ? FontWeight.bold : FontWeight.normal)),
                    trailing: isSel ? const Icon(Icons.play_circle_fill, color: TvTheme.accent) : null,
                  ),
                );
              },
            )),
          ],
        ),
      ),
    )).then((_) => _resetControlsTimer());
  }
}

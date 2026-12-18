import 'package:flutter/material.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:itvt_dev/tv/pairing/pairing_manager.dart';
import 'package:itvt_dev/player/web_playback.dart';

class VodWebPlayer extends StatefulWidget {
  final String embedUrl;
  final String title;

  /// When set, a "switch player" button is shown top right (cursor + OK, or the Menu key).
  final VoidCallback? onSwitchPlayer;

  const VodWebPlayer({super.key, required this.embedUrl, required this.title, this.onSwitchPlayer});

  @override
  State<VodWebPlayer> createState() => _VodWebPlayerState();
}

class _VodWebPlayerState extends State<VodWebPlayer> {
  late final WebViewController _controller;
  bool _isLoading = true;
  late final WebPlayback _playback;
  
  // Virtual cursor state
  Offset _cursorPos = const Offset(0.5, 0.5); // Normalized 0.0 - 1.0
  bool _showCursor = false;
  final double _cursorSpeed = 0.02;

  @override
  void initState() {
    super.initState();
    PairingManager().claimPlayer(this, widget.title);

    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is AndroidWebViewPlatform) {
      params = AndroidWebViewControllerCreationParams();
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }

    _controller = WebViewController.fromPlatformCreationParams(params);

    _controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (String url) {
            if (mounted) setState(() => _isLoading = false);
          },
          onWebResourceError: (WebResourceError error) {
            debugPrint('WebView error: ${error.description}');
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.embedUrl));
    _playback = WebPlayback(_controller, title: widget.title, live: false);
  }

  void _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return;

    final switchPlayer = widget.onSwitchPlayer;
    if (switchPlayer != null && event is KeyDownEvent) {
      final ok = event.logicalKey == LogicalKeyboardKey.select ||
          event.logicalKey == LogicalKeyboardKey.enter ||
          event.logicalKey == LogicalKeyboardKey.gameButtonA;
      final onButton = _showCursor && _cursorPos.dx > 0.75 && _cursorPos.dy < 0.15;
      if (event.logicalKey == LogicalKeyboardKey.contextMenu || (ok && onButton)) {
        switchPlayer();
        return;
      }
    }

    setState(() {
      _showCursor = true;
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        _cursorPos = Offset(_cursorPos.dx, (_cursorPos.dy - _cursorSpeed).clamp(0.0, 1.0));
      } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        _cursorPos = Offset(_cursorPos.dx, (_cursorPos.dy + _cursorSpeed).clamp(0.0, 1.0));
      } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
        _cursorPos = Offset((_cursorPos.dx - _cursorSpeed).clamp(0.0, 1.0), _cursorPos.dy);
      } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
        _cursorPos = Offset((_cursorPos.dx + _cursorSpeed).clamp(0.0, 1.0), _cursorPos.dy);
      } else if (event.logicalKey == LogicalKeyboardKey.select || 
                 event.logicalKey == LogicalKeyboardKey.enter ||
                 event.logicalKey == LogicalKeyboardKey.gameButtonA) {
        _simulateClick();
      }
    });
  }

  Future<void> _simulateClick() async {
    final size = MediaQuery.of(context).size;
    final x = _cursorPos.dx * size.width;
    final y = _cursorPos.dy * size.height;
    
    // JavaScript to simulate click at specific coordinates
    await _controller.runJavaScript('''
      (function() {
        var el = document.elementFromPoint($x, $y);
        if (el) {
          el.click();
          // Also try to focus/click parent if it's a button/link
          var parent = el.closest('button, a, [role="button"]');
          if (parent && parent !== el) parent.click();
        }
      })();
    ''');
  }

  @override
  void dispose() {
    _playback.dispose();
    PairingManager().releasePlayer(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return PopScope(
      canPop: true,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: KeyboardListener(
          focusNode: FocusNode()..requestFocus(),
          onKeyEvent: _handleKeyEvent,
          child: Stack(
            children: [
              WebViewWidget(controller: _controller),
              
              if (_isLoading)
                const Center(child: CircularProgressIndicator(color: Colors.white)),

              if (widget.onSwitchPlayer != null)
                Positioned(
                  top: 16,
                  right: 16,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xCC15161A),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text('⇄ ${t(context, 'change_player')}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                  ),
                ),

              // Virtual Cursor Overlay
              if (_showCursor)
                Positioned(
                  left: _cursorPos.dx * size.width - 10,
                  top: _cursorPos.dy * size.height - 10,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.5),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.black, width: 2),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.3),
                          blurRadius: 4,
                          spreadRadius: 1,
                        )
                      ],
                    ),
                    child: const Center(
                      child: Icon(Icons.ads_click, size: 14, color: Colors.black),
                    ),
                  ),
                ),
                
              // Hint for user
              if (_showCursor)
                Positioned(
                  bottom: 20,
                  right: 20,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: Text(
                      t(context, 'dpad_hint'),
                      style: const TextStyle(color: Colors.white70, fontSize: 10),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../services/playback_session.dart';
import 'itv_player_gate.dart';
import 'web_playback.dart';

/// Phone: the shared web player (player-itv.itvt.xyz) in a WebView.
class WebLiveScreen extends StatefulWidget {
  final Uri url;
  final ItvGateControl gate;
  final VoidCallback onBack;
  const WebLiveScreen({super.key, required this.url, required this.gate, required this.onBack});

  @override
  State<WebLiveScreen> createState() => _WebLiveScreenState();
}

class _WebLiveScreenState extends State<WebLiveScreen> {
  late final WebViewController _web;
  bool _loaded = false;
  late final WebPlayback _playback;

  @override
  void dispose() {
    _playback.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) {
          if (mounted) setState(() => _loaded = true);
        },
      ));
    final platform = _web.platform;
    if (platform is AndroidWebViewController) {
      platform.setMediaPlaybackRequiresUserGesture(false);
    }
    _web.loadRequest(widget.url);
    _playback = WebPlayback(_web, title: 'iTVT', live: true);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: PlaybackSession.instance.inPip,
        builder: (context, pip, _) => _screen(pip),
      );

  Widget _screen(bool pip) => Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(children: [
            if (!pip) Row(children: [
              IconButton(onPressed: widget.onBack, icon: const Icon(Icons.arrow_back, color: Colors.white)),
              Expanded(child: ItvSwitchChip(gate: widget.gate)),
            ]),
            Expanded(
              child: Stack(fit: StackFit.expand, children: [
                WebViewWidget(controller: _web),
                if (!_loaded) const Center(child: CircularProgressIndicator()),
              ]),
            ),
          ]),
        ),
      );
}

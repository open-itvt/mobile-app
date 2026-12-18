import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/playback_session.dart';
import 'itv_player_gate.dart';
import 'web_playback.dart';

/// Odysee embed URL — the same one iVOD uses (VodPlayer.vue):
/// https://odysee.com/$/embed/<videoName>/<claimId>
/// [videoName] = `name` and [claimId] = `id` from /api/vod. Falls back to the page URL
/// (https://odysee.com/@itvt:9/<name>:<x>) when they are missing.
Uri odyseeEmbedUrl({String? videoName, String? claimId, String? pageUrl}) {
  if (videoName != null && videoName.isNotEmpty && claimId != null && claimId.isNotEmpty) {
    return Uri.parse('https://odysee.com/\$/embed/$videoName/$claimId');
  }
  final u = (pageUrl ?? '').replaceFirst('odysee.com/', 'odysee.com/\$/embed/');
  return Uri.parse(u);
}

/// Simple WebView screen for phones (webview_flutter). On the TV app pass the existing
/// `VodWebPlayer` as the web builder instead — it already handles D-pad clicks.
/// NOTE: on old Android TVs the system WebView may reject Odysee's Let's Encrypt chain
/// (no ISRG Root X1) — this web player is the fallback of last resort there, not the first choice.
class OdyseeEmbedScreen extends StatefulWidget {
  final Uri url;
  final ItvGateControl gate;
  final VoidCallback? onBack;
  const OdyseeEmbedScreen({super.key, required this.url, required this.gate, this.onBack});

  @override
  State<OdyseeEmbedScreen> createState() => _OdyseeEmbedScreenState();
}

class _OdyseeEmbedScreenState extends State<OdyseeEmbedScreen> {
  late final WebViewController _web = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setBackgroundColor(Colors.black)
    ..setNavigationDelegate(NavigationDelegate(
      onPageFinished: (_) {
        if (mounted) setState(() => _loaded = true);
      },
      // stay on the embed: block navigation to other pages
      onNavigationRequest: (r) => r.url.contains('odysee.com') || r.url.startsWith('about:')
          ? NavigationDecision.navigate
          : NavigationDecision.prevent,
    ))
    ..loadRequest(widget.url);
  bool _loaded = false;
  late final WebPlayback _playback;

  @override
  void initState() {
    super.initState();
    _playback = WebPlayback(_web, title: 'iTVT VOD', live: false);
  }

  @override
  void dispose() {
    _playback.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: PlaybackSession.instance.inPip,
        builder: (context, pip, _) => _screen(pip),
      );

  Widget _screen(bool pip) => Scaffold(
        backgroundColor: Colors.black,
        body: Stack(fit: StackFit.expand, children: [
          WebViewWidget(controller: _web),
          if (!_loaded) const Center(child: CircularProgressIndicator()),
          if (!pip) ItvSwitchChip(gate: widget.gate),
          if (!pip && widget.onBack != null)
            SafeArea(
              child: Align(
                alignment: Alignment.topLeft,
                child: IconButton(onPressed: widget.onBack, icon: const Icon(Icons.arrow_back, color: Colors.white)),
              ),
            ),
        ]),
      );
}

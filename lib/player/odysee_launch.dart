import 'package:flutter/material.dart';
import 'package:itvt_dev/services/local_vod.dart';
import 'package:itvt_dev/tv/pairing/pairing_manager.dart';
import 'package:itvt_dev/tv/widgets/vod_web_player.dart';

import 'itv_player_gate.dart';
import 'itv_settings_panel.dart';
import 'odysee_embed.dart';
import 'odysee_native_screen.dart';

/// Odysee VOD behind the Auto / Native / Web switch.
/// [pageUrl] and [claimId] are `url` and `id` from /api/vod.
class OdyseeVodPlayer extends StatefulWidget {
  final String pageUrl;
  final String title;
  final String? claimId;
  final bool isTv;
  /// Where to begin, e.g. where the phone was when it cast the video.
  final Duration? startAt;
  final List<ItvExtraRow> extraRows;
  const OdyseeVodPlayer({
    super.key,
    required this.pageUrl,
    required this.title,
    this.claimId,
    this.isTv = false,
    this.startAt,
    this.extraRows = const [],
  });

  @override
  State<OdyseeVodPlayer> createState() => _OdyseeVodPlayerState();
}

class _OdyseeVodPlayerState extends State<OdyseeVodPlayer> {
  // TV: the native player's handler for the phone's buttons
  void Function(String)? _nativeCommands;

  @override
  void initState() {
    super.initState();
    if (!widget.isTv) return;
    // claimed here, so it stays while Embed and Web replace each other
    PairingManager().claimPlayer(this, widget.title, (action) {
      if (!mounted) return;
      if (action == 'stop') {
        Navigator.of(context).maybePop();
      } else {
        _nativeCommands?.call(action);
      }
    });
  }

  @override
  void dispose() {
    PairingManager().releasePlayer(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final OdyseeVodPlayer(:pageUrl, :title, :claimId, :isTv, :extraRows) = widget;
    final segments = Uri.tryParse(pageUrl)?.pathSegments ?? const <String>[];
    final videoName = segments.isEmpty ? null : segments.last.split(':').first;
    // our own films are plain HLS and have one player, the app's own: nothing to switch to
    final local = isLocalVod(pageUrl);
    final embed = odyseeEmbedUrl(videoName: videoName, claimId: claimId, pageUrl: pageUrl);
    void back() => Navigator.of(context).maybePop();

    OdyseeNativeScreen native(ItvGateControl gate) => OdyseeNativeScreen(
          pageUrl: pageUrl,
          title: title,
          gate: gate,
          isTv: isTv,
          onBack: back,
          extraRows: extraRows,
          claimId: claimId,
          startAt: widget.startAt,
          bindRemote: isTv ? (handler) => _nativeCommands = handler : null,
        );

    // TV without the native player (tv_nomedialib) never gets here
    if (local) {
      return native(ItvGateControl(
        mode: PlayerMode.native,
        showingWeb: false,
        odysee: true,
        fallbackToWeb: () {},
        cycleMode: () {},
        openWeb: () {},
      ));
    }

    return ItvPlayerGate(
      prefsKey: 'odysee',
      modes: odyseePlayerModes,
      nativeBuilder: (_, gate) => native(gate),
      webBuilder: (_, gate) {
        // "Web" (and the Auto fallback): Odysee's embedded player in a web view.
        final start = widget.startAt;
        final url = start == null
            ? embed
            : embed.replace(queryParameters: {...embed.queryParameters, 't': '${start.inSeconds}'});
        return isTv
            ? VodWebPlayer(embedUrl: url.toString(), title: title, onSwitchPlayer: gate.cycleMode)
            : OdyseeEmbedScreen(url: url, gate: gate, onBack: back);
      },
    );
  }
}

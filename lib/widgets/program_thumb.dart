import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:itvt_dev/services/api_service.dart';

/// Thumbnail of the programme that is on now, from the EPG (`thumb`), or null.
String? currentThumbUrl(List<dynamic> epgChannels, Map<String, dynamic> channel) {
  final now = DateTime.now();
  for (final c in epgChannels.whereType<Map>()) {
    if (!((channel['id'] != null && c['id'] == channel['id']) || c['name'] == channel['name'])) continue;
    for (final item in ((c['epg'] as List?) ?? const []).whereType<Map>()) {
      final start = DateTime.tryParse('${item['start']}');
      final end = DateTime.tryParse('${item['end']}');
      final thumb = item['thumb'];
      if (start == null || end == null || start.isAfter(now) || !end.isAfter(now)) continue;
      if (thumb is! String || thumb.isEmpty) return null;
      // the API sends a path such as /api/thumb/<hash>
      return Uri.parse(ApiConfig.bases.first).resolve(thumb).toString();
    }
    return null;
  }
  return null;
}

/// Covers the card's placeholder. Draws nothing without a picture or when it
/// cannot be loaded, so the placeholder stays visible.
class ProgramThumb extends StatelessWidget {
  const ProgramThumb(this.url, {super.key});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final u = url;
    if (u == null) return const SizedBox.shrink();
    return Positioned.fill(
      child: CachedNetworkImage(
        imageUrl: u,
        fit: BoxFit.cover,
        memCacheWidth: 400,
        useOldImageOnUrlChange: true,
        errorWidget: (_, __, ___) => const SizedBox.shrink(),
      ),
    );
  }
}

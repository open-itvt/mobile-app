import 'dart:async';

import 'package:flutter/material.dart';
import 'package:itvt_dev/services/api_service.dart';
import 'package:itvt_dev/widgets/program_thumb.dart';
import 'package:itvt_dev/tv/widgets/tv_focusable.dart';
import 'package:itvt_dev/services/channels.dart';
import 'package:itvt_dev/widgets/load_error_view.dart';
import 'package:itvt_dev/config/locale.dart';

class ChannelGrid extends StatefulWidget {
  final bool compact;
  final void Function(String url, String name) onChannelTap;
  const ChannelGrid({super.key, this.compact = false, required this.onChannelTap});

  @override
  State<ChannelGrid> createState() => _ChannelGridState();
}

class _ChannelGridState extends State<ChannelGrid> {
  late Future<ChannelList> _channelsFuture;

  List<dynamic> _epg = const [];
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _channelsFuture = loadChannelList();
    _loadEpg();
    // the thumbnail follows the programme that is on now
    _clock = Timer.periodic(const Duration(minutes: 1), (timer) {
      setState(() {});
      if (timer.tick % 15 == 0) _loadEpg();
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  /// Only decorates the cards, so a failure is not an error here.
  Future<void> _loadEpg() async {
    try {
      final data = await ApiService.getEpg();
      if (mounted) setState(() => _epg = (data['channels'] as List?) ?? const []);
    } catch (e) {
      debugPrint('Channel grid: no EPG ($e)');
    }
  }

  void _reload() {
    setState(() {
      _channelsFuture = loadChannelList();
    });
    _loadEpg();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ChannelList>(
      future: _channelsFuture,
      builder: (ctx, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const SizedBox(
            height: 100,
            child: Center(child: CircularProgressIndicator(color: Colors.white)),
          );
        }
        if (snap.hasError) {
          return LoadErrorView(
            message: t(context, 'channels_load_error'),
            details: '${snap.error}',
            onRetry: _reload,
          );
        }

        final channels = [
          for (final c in snap.data!.channels)
            {
              'name': (c['name'] ?? t(context, 'channel_fallback')).toString(),
              'category': (c['category'] ?? t(context, 'general')).toString(),
              'url': c['url'],
              'thumb': currentThumbUrl(_epg, c),
            },
        ];
        final grid = _grid(channels);
        if (snap.data!.error == null) return grid;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ApiErrorBanner(onRetry: _reload),
            grid,
          ],
        );
      },
    );
  }

  Widget _grid(List<Map<String, dynamic>> channels) {
        if (widget.compact) {
          return SizedBox(
            height: 182,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 3),
              itemCount: channels.length,
              itemBuilder: (ctx, i) {
                final ch = channels[i];
                return Padding(
                  padding: const EdgeInsets.only(right: 13),
                  child: SizedBox(width: 182, child: _card(ch, widget.onChannelTap, context)),
                );
              },
            ),
          );
        }

        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(0, 0, 0, 13),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            mainAxisSpacing: 13,
            crossAxisSpacing: 13,
            childAspectRatio: 16 / 13,
          ),
          itemCount: channels.length,
          itemBuilder: (ctx, i) => _card(channels[i], widget.onChannelTap, context),
        );
  }
}

Widget _card(Map<String, dynamic> ch, void Function(String, String) onTap, BuildContext context) {
  final name = ch['name'] as String;
  final category = ch['category'] as String;
  final url = ch['url'] as String;
  return TvFocusable(
    onTap: () => onTap(url, name),
    child: Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(9)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C1E),
                borderRadius: BorderRadius.circular(9),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  Center(
                    child: Icon(Icons.live_tv_outlined,
                        color: const Color(0xFFAAAAAA).withValues(alpha: 0.2), size: 31),
                  ),
                  ProgramThumb(ch['thumb'] as String?),
                  Positioned(
                    right: 7, bottom: 7,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.circle, color: Colors.red, size: 5),
                          SizedBox(width: 3),
                          Text(t(context, 'live_badge'), style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(3, 8, 3, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 24, height: 24,
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A84FF).withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Center(
                    child: Text(name.isNotEmpty ? name[0].toUpperCase() : 'T',
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w500),
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text(category,
                          style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 9),
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 3),
        ],
      ),
    ),
  );
}

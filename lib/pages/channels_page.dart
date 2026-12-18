import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/pages/subpage/media_kit_player_page.dart';
import 'package:itvt_dev/services/api_service.dart';
import 'package:itvt_dev/services/channels.dart';
import 'package:itvt_dev/services/playback_session.dart';
import 'package:itvt_dev/widgets/load_error_view.dart';
import 'package:itvt_dev/widgets/program_thumb.dart';

// Colours from the design (design/MobileApp.dc.html, "compact" cards).
const _card = Color(0xFF1C1D21);
const _muted = Color(0xFF7C8492);
const _fill = Color(0xFF096690);
const _liveRed = Color(0xFFB4232A);

class ChannelsPage extends StatefulWidget {
  const ChannelsPage({super.key});

  @override
  State<ChannelsPage> createState() => _ChannelsPageState();
}

class _ChannelsPageState extends State<ChannelsPage> {
  late Future<ChannelList> _channelsFuture;
  List<dynamic> _epg = const [];
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _channelsFuture = loadChannelList();
    _loadEpg();
    // keeps the progress bars moving
    _clock = Timer.periodic(const Duration(minutes: 1), (timer) {
      setState(() {});
      // picks up thumbnails added while the page is open; nothing is asked in the background
      if (timer.tick % 15 == 0 && !PlaybackSession.instance.hidden) _loadEpg();
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  /// The guide only decorates the cards, so a failure here is not an error on this page.
  Future<void> _loadEpg({bool force = false}) async {
    try {
      final data = await ApiService.getEpg(force: force);
      if (mounted) setState(() => _epg = (data['channels'] as List?) ?? const []);
    } catch (e) {
      debugPrint('Channels page: no EPG ($e)');
    }
  }

  Future<void> _reload() async {
    final next = loadChannelList();
    setState(() {
      _channelsFuture = next;
    });
    await Future.wait([next, _loadEpg(force: true)]);
  }

  _Schedule _scheduleFor(Map<String, dynamic> channel) {
    Map? match;
    for (final c in _epg.whereType<Map>()) {
      if ((channel['id'] != null && c['id'] == channel['id']) || c['name'] == channel['name']) {
        match = c;
        break;
      }
    }
    final now = DateTime.now();
    _Program? current;
    _Program? next;
    for (final item in ((match?['epg'] as List?) ?? const []).whereType<Map>()) {
      final start = DateTime.tryParse('${item['start']}')?.toLocal();
      final end = DateTime.tryParse('${item['end']}')?.toLocal();
      if (start == null || end == null) continue;
      final program = _Program((item['title'] as String?) ?? '', start, end);
      if (!start.isAfter(now) && end.isAfter(now)) {
        current = program;
      } else if (start.isAfter(now) && (next == null || start.isBefore(next.start))) {
        next = program;
      }
    }
    return _Schedule(current, next);
  }

  void _openPlayer(Map<String, dynamic> channel) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => MediaKitPlayerPage(
          videoUrl: channel['url'] as String,
          channelName: (channel['name'] ?? 'iTVT').toString(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: FutureBuilder<ChannelList>(
          future: _channelsFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return LoadErrorView(
                message: t(context, 'channels_load_error'),
                details: '${snapshot.error}',
                onRetry: _reload,
              );
            }
            return RefreshIndicator(onRefresh: _reload, child: _list(snapshot.data!));
          },
        ),
      ),
    );
  }

  Widget _list(ChannelList data) {
    final channels = data.channels;
    final liveCount = channels.where((c) => c['hash'] != 'demo').length;
    final wide = MediaQuery.of(context).orientation == Orientation.landscape;

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, wide ? 10 : 22, 16, 14),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t(context, 'select_channel'),
                    style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text('${t(context, 'channels_live_now')}: $liveCount',
                    style: const TextStyle(color: _muted, fontSize: 13)),
                if (data.error != null) ...[
                  const SizedBox(height: 8),
                  ApiErrorBanner(onRetry: _reload),
                ],
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: wide ? 2 : 1,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              // grows with the system font size so the text never overflows the card
              mainAxisExtent: 36 + MediaQuery.textScalerOf(context).scale(66),
            ),
            delegate: SliverChildBuilderDelegate(
              (context, i) => _ChannelCard(
                channel: channels[i],
                schedule: _scheduleFor(channels[i]),
                thumb: currentThumbUrl(_epg, channels[i]),
                onTap: () => _openPlayer(channels[i]),
              ),
              childCount: channels.length,
            ),
          ),
        ),
        // only when no channel answers and the Demo one stands in
        if (liveCount < channels.length) SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 20),
          sliver: SliverToBoxAdapter(
            child: Text(
              t(context, 'demo_note'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF5F6672), fontSize: 12, height: 1.5),
            ),
          ),
        ),
      ],
    );
  }
}

class _Program {
  const _Program(this.title, this.start, this.end);
  final String title;
  final DateTime start;
  final DateTime end;
}

class _Schedule {
  const _Schedule(this.current, this.next);
  final _Program? current;
  final _Program? next;
}

class _ChannelCard extends StatelessWidget {
  const _ChannelCard({required this.channel, required this.schedule, required this.thumb, required this.onTap});

  final Map<String, dynamic> channel;
  final _Schedule schedule;
  final String? thumb;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hhmm = DateFormat('HH:mm');
    final current = schedule.current;
    final next = schedule.next;
    final name = (channel['name'] ?? 'iTVT').toString();
    final hash = channel['hash'] as String?;

    var progress = 0.0;
    var range = '';
    if (current != null) {
      final total = current.end.difference(current.start).inSeconds;
      if (total > 0) {
        progress = (DateTime.now().difference(current.start).inSeconds / total).clamp(0.0, 1.0);
      }
      final end = hhmm.format(current.end);
      range = '${hhmm.format(current.start)} – ${end == '00:00' ? '24:00' : end}';
    }

    return Material(
      color: _card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0x14FFFFFF)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        // share used to be a button on every tile; the design has none, so it moved to long press
        onLongPress: hash == null
            ? null
            : () => SharePlus.instance.share(ShareParams(text: 'https://app.itvt.xyz/ch/$hash')),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              _thumbnail(context),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
                        ),
                        Text(range, style: const TextStyle(color: _muted, fontSize: 11)),
                      ],
                    ),
                    Text(
                      current?.title ?? (channel['category'] ?? t(context, 'no_schedule')).toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFFC4C8D0), fontSize: 13),
                    ),
                    const SizedBox(height: 5),
                    LinearProgressIndicator(
                      value: progress,
                      minHeight: 3,
                      borderRadius: BorderRadius.circular(2),
                      color: _fill,
                      backgroundColor: const Color(0x1FFFFFFF),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      next == null
                          ? t(context, 'no_schedule')
                          : '${t(context, 'next_program')}: ${next.title} · ${hhmm.format(next.start)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _thumbnail(BuildContext context) {
    return Container(
      width: 120,
      height: 68,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF102A5C), Color(0xFF0B1220)],
          stops: [0, 0.7],
        ),
      ),
      child: Stack(
        children: [
          const Center(
            child: Text('iTVt',
                style: TextStyle(color: Colors.white, fontSize: 24, fontStyle: FontStyle.italic, fontWeight: FontWeight.w500)),
          ),
          ProgramThumb(thumb),
          Positioned(
            left: 8,
            top: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: _liveRed, borderRadius: BorderRadius.circular(4)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.circle, size: 5, color: Colors.white),
                  const SizedBox(width: 4),
                  Text(t(context, 'live_badge'),
                      textScaler: TextScaler.noScaling,
                      style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

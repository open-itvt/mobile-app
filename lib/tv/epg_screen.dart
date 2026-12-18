import 'package:itvt_dev/services/channels.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:itvt_dev/tv/widgets/tv_focusable.dart';
import 'package:itvt_dev/services/api_service.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/widgets/load_error_view.dart';
import 'package:itvt_dev/services/notification_service.dart';
import 'package:itvt_dev/services/reminder.dart';
import 'package:itvt_dev/tv/pairing/tv_wake.dart';

class EpgScreen extends StatefulWidget {
  final void Function(String url, String name) onChannelTap;
  const EpgScreen({super.key, required this.onChannelTap});

  @override
  State<EpgScreen> createState() => _EpgScreenState();
}

class _EpgScreenState extends State<EpgScreen> {
  late Future<List<Map<String, dynamic>>> _epgFuture;
  int _selectedDay = 0;
  bool _showAllChannels = true;
  String? _selectedChannel;

  /// Ids of the programmes the TV will switch on for.
  Set<int> _scheduled = {};

  @override
  void initState() {
    super.initState();
    _epgFuture = _fetchAndProcessEpg();
    _loadScheduled();
  }

  Future<void> _loadScheduled() async {
    final list = await NotificationService().reminders();
    if (mounted) setState(() => _scheduled = {for (final r in list) r.id});
  }

  int _idOf(Map<String, String> prog) => '${prog['channel']}${prog['title']}${prog['start']}'.hashCode & 0x7fffffff;

  Future<void> _toggleSchedule(Map<String, String> prog) async {
    final messenger = ScaffoldMessenger.of(context);
    final id = _idOf(prog);
    void say(String text) => messenger.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 6)));

    if (_scheduled.contains(id)) {
      final cancelled = t(context, 'reminder_cancelled');
      await NotificationService().cancel(id);
      say(cancelled);
      await _loadScheduled();
      return;
    }
    final done = t(context, 'schedule_set');
    final past = t(context, 'reminder_past');
    final failed = t(context, 'reminder_failed');
    final permission = t(context, 'schedule_permission');
    final start = DateTime.parse(prog['start']!);
    final channels = (await loadChannelList()).channels;
    final url = channels.where((c) => c['name'] == prog['channel']).map((c) => c['url'] as String).firstOrNull;
    if (url == null) return say(failed);
    final (result, _) = await NotificationService().schedule(
      Reminder(id: id, channel: prog['channel']!, title: prog['title']!, start: start, lead: 1),
      url: url,
    );
    await _loadScheduled();
    if (result != ReminderResult.scheduled) {
      return say(result == ReminderResult.alreadyStarted ? past : failed);
    }
    // without this permission Android does not let the app open by itself
    if (!await TvWake.allowed()) {
      say(permission);
      await TvWake.openPermissionSettings();
    } else {
      say('$done ${DateFormat('dd.MM HH:mm').format(start)}');
    }
  }

  Future<List<Map<String, dynamic>>> _fetchAndProcessEpg() async {
    final dataResponse = await ApiService.getEpg();
    final List<dynamic> data = dataResponse['channels'] ?? [];
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    // Collect unique channel names for filter
    final channelNames = <String>{};
    for (final ch in data) {
      channelNames.add((ch['name'] as String?) ?? '');
    }
    channelNames.removeWhere((n) => n.isEmpty);

    // Group programs by day
    final days = <Map<String, dynamic>>[];
    for (int offset = 0; offset < 14; offset++) {
      final day = today.add(Duration(days: offset));
      final programs = <Map<String, String>>[];

      for (final ch in data) {
        final channelName = (ch['name'] as String?) ?? '';
        final epgList = (ch['epg'] as List<dynamic>?) ?? const [];
        for (final item in epgList) {
          final start = DateTime.tryParse('${item['start']}')?.toLocal();
          final end = DateTime.tryParse('${item['end']}')?.toLocal();
          if (start == null || end == null) continue;
          final startDate = DateTime(start.year, start.month, start.day);
          if (startDate == day) {
            programs.add({
              'time': DateFormat('HH:mm').format(start),
              'endTime': DateFormat('HH:mm').format(end),
              'title': (item['title'] as String?) ?? '',
              'channel': channelName,
              'description': (item['description'] ?? '') as String,
              'start': start.toIso8601String(),
            });
          }
        }
      }
      if (programs.isNotEmpty) {
        programs.sort((a, b) => a['time']!.compareTo(b['time']!));
        final label = offset == 0
            ? '${t(context, 'today')} (${DateFormat('dd.MM').format(day)})'
            : offset == 1
                ? '${t(context, 'tomorrow')} (${DateFormat('dd.MM').format(day)})'
                : DateFormat('EEEE\ndd.MM').format(day);
        days.add({'label': label, 'programs': programs});
      }
    }
    return days;
  }

  Widget _buildDayChips(List<Map<String, dynamic>> days) {
    return SizedBox(
      height: 48,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        itemCount: days.length,
        itemBuilder: (ctx, i) {
          final day = days[i];
          final sel = _selectedDay == i;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TvFocusable(
              onTap: () => setState(() => _selectedDay = i),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: sel ? const Color(0xFFF1F1F1) : const Color(0xFF1C1C1E),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  day['label'] as String,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: sel ? Colors.black : Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildProgramItem(Map<String, String> prog) {
    final time = prog['time'] ?? '';
    final title = prog['title'] ?? '';
    final channel = prog['channel'] ?? '';
    return TvFocusable(
      onTap: () => _showProgramDialog(prog),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 60,
              child: Text(time,
                  style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 11)),
            ),
            const SizedBox(width: 12),
            Container(
              width: 4,
              height: 40,
              decoration: BoxDecoration(
                color: const Color(0xFF0A84FF).withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 12),
            if (_scheduled.contains(_idOf(prog)))
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child: Icon(Icons.alarm, size: 16, color: Color(0xFF0A84FF)),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(channel,
                      style: const TextStyle(color: Color(0xFF0A84FF), fontSize: 10)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The guide only knows the channel's name, the player needs its stream address.
  Future<void> _watchChannel(String name) async {
    final channels = (await loadChannelList()).channels;
    if (!mounted || channels.isEmpty) return;
    final channel = channels.firstWhere((c) => c['name'] == name, orElse: () => channels.first);
    widget.onChannelTap(channel['url'] as String, name);
  }

  void _showProgramDialog(Map<String, String> prog) {
    final title = prog['title'] ?? '';
    final channel = prog['channel'] ?? '';
    final time = prog['time'] ?? '';
    final description = prog['description'] ?? '';
    final upcoming = DateTime.parse(prog['start']!).isAfter(DateTime.now());
    final scheduled = _scheduled.contains(_idOf(prog));
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C1E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(title, style: const TextStyle(color: Colors.white, fontSize: 18)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(channel, style: const TextStyle(color: Color(0xFF0A84FF), fontSize: 14)),
          const SizedBox(height: 8),
          Text(time, style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 13)),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(description, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ],
        ]),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () {
              Navigator.pop(ctx);
              _watchChannel(channel);
            },
            child: Text(t(context, 'watch_channel'), style: TextStyle(color: Color(0xFF0A84FF))),
          ),
          if (upcoming)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _toggleSchedule(prog);
              },
              child: Text(t(context, scheduled ? 'schedule_cancel' : 'schedule'),
                  style: const TextStyle(color: Color(0xFF0A84FF))),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t(context, 'close'), style: TextStyle(color: Color(0xFFAAAAAA)))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _epgFuture,
      builder: (ctx, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: Colors.white));
        }
        if (snap.hasError) {
          return LoadErrorView(
            message: t(context, 'failed_load_epg'),
            details: '${snap.error}',
            onRetry: () => setState(() {
              _epgFuture = _fetchAndProcessEpg();
            }),
          );
        }
        final days = snap.data!;
        if (days.isEmpty) {
          return Center(child: Text(t(context, 'no_epg'), style: TextStyle(color: Color(0xFFAAAAAA), fontSize: 14)));
        }

        final programs = days[_selectedDay]['programs'] as List<Map<String, String>>;

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t(context, 'tv_guide'),
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  _buildDayChips(days),
                ],
              ),
            ),
            const Divider(color: Colors.white12, height: 1),
            Expanded(
              child: programs.isEmpty
                  ? Center(child: Text(t(context, 'no_programs'), style: TextStyle(color: Color(0xFFAAAAAA), fontSize: 13)))
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: programs.length,
                      separatorBuilder: (_, __) => const Divider(color: Colors.white10, height: 1, indent: 16),
                      itemBuilder: (ctx, i) => _buildProgramItem(programs[i]),
                    ),
            ),
          ],
        );
      },
    );
  }
}

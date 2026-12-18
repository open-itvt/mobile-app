import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:itvt_dev/services/api_service.dart';
import 'package:itvt_dev/services/notification_service.dart';
import 'package:itvt_dev/services/reminder.dart';
import 'package:itvt_dev/pages/subpage/reminders_page.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/widgets/load_error_view.dart';

class EpgPage extends StatefulWidget {
  const EpgPage({super.key});

  @override
  State<EpgPage> createState() => _EpgPageState();
}

class _EpgPageState extends State<EpgPage> {
  late Future<List<Map<String, dynamic>>> _epgFuture;
  int _visibleDays = 7;
  int _reminderCount = 0;

  @override
  void initState() {
    super.initState();
    _epgFuture = _fetchAndProcessEpg();
    _countReminders();
  }

  Future<void> _refreshEpg() async {
    _countReminders();
    setState(() {
      _epgFuture = _fetchAndProcessEpg();
    });
  }

  Future<List<Map<String, dynamic>>> _fetchAndProcessEpg() async {
    try {
      final dataResponse = await ApiService.getEpg();
      final List<dynamic> data = dataResponse['channels'] ?? [];
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final tomorrow = today.add(const Duration(days: 1));

      List<Map<String, String>> todayPrograms = [];
      List<Map<String, String>> tomorrowPrograms = [];
      Map<String, List<Map<String, String>>> soonPrograms = {};

      for (var channel in data) {
        final channelName = (channel['name'] as String?) ?? '';
        final epgList = (channel['epg'] as List<dynamic>?) ?? const [];

        for (var item in epgList) {
          final start = DateTime.tryParse('${item['start']}')?.toLocal();
          final end = DateTime.tryParse('${item['end']}')?.toLocal();
          if (start == null || end == null) continue;
          final startDate = DateTime(start.year, start.month, start.day);
          
          final Map<String, String> programInfo = {
            'time': DateFormat('HH:mm').format(start),
            'title': (item['title'] as String?) ?? '',
            'channel': channelName,
            'fullDate': DateFormat('dd.MM.yyyy').format(start),
            'startFull': DateFormat('yyyy-MM-dd HH:mm').format(start),
            'endFull': DateFormat('yyyy-MM-dd HH:mm').format(end),
            'description': (item['description'] ?? t(context, 'no_description')) as String,
          };

          if (startDate == today) {
            todayPrograms.add(programInfo);
          } else if (startDate == tomorrow) {
            tomorrowPrograms.add(programInfo);
          } else if (startDate.isAfter(tomorrow)) {
            final dateKey = programInfo['fullDate']!;
            soonPrograms.putIfAbsent(dateKey, () => []).add(programInfo);
          }
        }
      }

      todayPrograms.sort((a, b) => a['time']!.compareTo(b['time']!));
      tomorrowPrograms.sort((a, b) => a['time']!.compareTo(b['time']!));

      List<Map<String, dynamic>> processedData = [
        {
          'day': '${t(context, 'today')} (${DateFormat('dd.MM.yyyy').format(today)})',
          'programs': todayPrograms,
        },
        {
          'day': t(context, 'tomorrow'),
          'programs': tomorrowPrograms,
        },
      ];

      final sortedSoonDates = soonPrograms.keys.toList()..sort((a, b) {
        final dateA = DateFormat('dd.MM.yyyy').parse(a);
        final dateB = DateFormat('dd.MM.yyyy').parse(b);
        return dateA.compareTo(dateB);
      });

      for (var date in sortedSoonDates) {
        final programs = soonPrograms[date]!;
        programs.sort((a, b) => a['time']!.compareTo(b['time']!));
        processedData.add({
          'day': '${t(context, 'soon')} ($date)',
          'programs': programs,
        });
      }

      return processedData;
    } catch (e) {
      debugPrint('EPG Error: $e');
      rethrow;
    }
  }

  Future<void> _handleNotifyAction(Map<String, String> program) async {
    // read what needs the context before the first await
    final messenger = ScaffoldMessenger.of(context);
    final texts = {
      ReminderResult.scheduled: t(context, 'reminder_set'),
      ReminderResult.alreadyStarted: t(context, 'reminder_past'),
      ReminderResult.notAllowed: t(context, 'reminder_denied'),
      ReminderResult.failed: t(context, 'reminder_failed'),
    };
    final startFull = program['startFull']!;
    final overlayHint = t(context, 'alarm_overlay_hint');
    final allow = t(context, 'wake_needs_permission');
    final service = NotificationService();
    final (result, reminder) = await service.schedule(Reminder(
      id: (program['title']! + startFull).hashCode & 0x7fffffff,
      channel: program['channel']!,
      title: program['title']!,
      start: DateFormat('yyyy-MM-dd HH:mm').parse(startFull),
      lead: await service.defaultLead(),
    ));
    final when = result == ReminderResult.scheduled ? ' ${DateFormat('dd.MM.yyyy HH:mm').format(reminder.ringsAt)}' : '';
    final askOverlay = result == ReminderResult.scheduled && !await service.overlayAllowed();
    messenger.showSnackBar(SnackBar(
      content: Text(askOverlay ? '${texts[result]}$when\n$overlayHint' : '${texts[result]}$when'),
      duration: Duration(seconds: askOverlay ? 8 : 4),
      action: askOverlay ? SnackBarAction(label: allow, onPressed: service.openOverlaySettings) : null,
    ));
    await _countReminders();
  }

  Future<void> _countReminders() async {
    final count = (await NotificationService().reminders()).length;
    if (mounted) setState(() => _reminderCount = count);
  }

  Future<void> _openReminders() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RemindersPage()));
    await _countReminders();
  }

  void _showProgramDetails(Map<String, String> program) {
    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1C1C1E),
          title: Text(
            program['title']!,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "${t(context, 'description')}: ${program['description']!}",
                style: const TextStyle(color: Colors.grey, fontSize: 14),
              ),
              const SizedBox(height: 15),
              _buildDetailRow(t(context, 'channel'), program['channel']!),
              _buildDetailRow(t(context, 'start_time'), program['startFull']!),
              _buildDetailRow(t(context, 'end_time'), program['endFull']!),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(t(context, 'close'), style: const TextStyle(color: Colors.blue)),
            ),
            TextButton(
                onPressed: () async {
                  await _handleNotifyAction(program);
                  if (!context.mounted) return;
                  Navigator.of(dialogContext).pop();
                },
                child: Text(t(context, 'notify'), style: const TextStyle(color: Colors.blue))
            ),
            TextButton(
              onPressed: () {
                final shareText = "${program['title']}\n- ${program['description']}\n${t(context, 'start_time')}: ${program['startFull']}\n${t(context, 'end_time')}: ${program['endFull']}\n\n${t(context, 'shared_from')}";
                SharePlus.instance.share(
                    ShareParams(text: shareText)
                );
              },
              child: Text(t(context, 'share'), style: const TextStyle(color: Colors.blue)),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: RichText(
        text: TextSpan(
          style: const TextStyle(color: Colors.white, fontSize: 15),
          children: [
            TextSpan(text: "$label: ", style: const TextStyle(fontWeight: FontWeight.bold)),
            TextSpan(text: value),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 10),
              if (_reminderCount > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: const Color(0xFF1C1C1E),
                    borderRadius: BorderRadius.circular(12),
                    child: ListTile(
                      onTap: _openReminders,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      leading: const Icon(Icons.alarm, color: Colors.lightBlue),
                      title: Text('${t(context, 'scheduled_reminders')} ($_reminderCount)',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                      trailing: const Icon(Icons.chevron_right, color: Colors.white54),
                    ),
                  ),
                ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _refreshEpg,
                  color: Colors.lightBlue,
                  backgroundColor: const Color(0xFF1C1C1E),
                  child: FutureBuilder<List<Map<String, dynamic>>>(
                    future: _epgFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator(color: Colors.lightBlue));
                      } else if (snapshot.hasError) {
                        return SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          child: SizedBox(
                            height: 400,
                            child: LoadErrorView(
                              message: t(context, 'epg_load_error'),
                              details: '${snapshot.error}',
                              onRetry: _refreshEpg,
                            ),
                          ),
                        );
                      } else if (!snapshot.hasData || snapshot.data!.isEmpty) {
                        return SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          child: SizedBox(
                            height: 400,
                            child: Center(
                              child: Text(t(context, 'no_programs_found'),
                                style: const TextStyle(color: Colors.grey))
                            ),
                          ),
                        );
                      }

                      final epgData = snapshot.data!;
                      final displayData = epgData.take(_visibleDays).toList();
                      final hasMore = epgData.length > _visibleDays;
                      final showButton = hasMore || _visibleDays > 7;
                      return ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        itemCount: displayData.length + (showButton ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (showButton && index == displayData.length) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Center(
                                child: InkWell(
                                  onTap: () {
                                    setState(() {
                                      if (hasMore) {
                                        _visibleDays += 7;
                                      } else {
                                        _visibleDays = 7;
                                      }
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(12),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF1C1C1E),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          t(context, hasMore ? 'show_next_7_days' : 'collapse'),
                                          style: const TextStyle(
                                            color: Colors.lightBlue,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Icon(
                                          hasMore ? Icons.expand_more : Icons.expand_less,
                                          color: Colors.lightBlue,
                                          size: 20,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }
                          final dayData = epgData[index];
                          final programs = dayData['programs'] as List<Map<String, String>>;
                          
                          return Theme(
                            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                            child: ExpansionTile(
                              initiallyExpanded: index == 0,
                              title: Text(
                                dayData['day'],
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              iconColor: Colors.white,
                              collapsedIconColor: Colors.white,
                              children: programs.isEmpty
                                  ? [
                                      Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 20),
                                        child: Text(t(context, 'no_programs_scheduled'),
                                          style: const TextStyle(color: Colors.grey)),
                                      )
                                    ]
                                  : programs.map((p) => InkWell(
                                      onTap: () => _showProgramDetails(p),
                                      child: _buildProgramItem(p),
                                    )).toList(),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProgramItem(Map<String, String> program) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
      padding: const EdgeInsets.all(12.0),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(12.0),
      ),
      child: Row(
        children: [
          Text(
            program['time']!,
            style: TextStyle(
              color: Colors.grey[400],
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    program['title']!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    program['channel']!,
                    style: TextStyle(
                      color: Colors.lightBlue[300],
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

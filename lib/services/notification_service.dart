import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/services/api_service.dart';
import 'package:itvt_dev/services/channels.dart';
import 'package:itvt_dev/services/reminder.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

enum ReminderResult { scheduled, alreadyStarted, notAllowed, failed }

/// Programme reminders from the guide. On Android they are native alarms (ProgramAlarms.kt):
/// the phone rings like an alarm clock, the TV turns on and opens the channel.
/// Elsewhere they are plain scheduled notifications.
class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  static const _native = MethodChannel('itvt/alarm');
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> _init() async {
    if (_ready) return;
    tz_data.initializeTimeZones();
    await _plugin.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    ));
    _ready = true;
    if (Platform.isAndroid) await _moveOldReminders();
  }

  /// Reminders set by older versions were notifications, which some phones keep silent.
  Future<void> _moveOldReminders() async {
    try {
      for (final p in await _plugin.pendingNotificationRequests()) {
        final r = Reminder.fromPayload(p.id, p.payload);
        if (r != null && r.ringsAt.isAfter(DateTime.now())) await _setNative(r);
        await _plugin.cancel(p.id);
      }
    } catch (e) {
      debugPrint('Error moving old reminders: $e');
    }
  }

  Future<void> _setNative(Reminder r, {String? url}) async {
    final lang = await getSavedLocale();
    await _native.invokeMethod<void>('set', {
      'id': r.id,
      'at': r.ringsAt.millisecondsSinceEpoch,
      'start': r.start.millisecondsSinceEpoch,
      'payload': r.toPayload(),
      'title': '${r.channel} - ${r.title}',
      'text': r.lead == 0
          ? tr('upcoming_program', locale: lang)
          : tr('starts_in', locale: lang).replaceAll('{n}', '${r.lead}'),
      // the full-screen card
      'soon': tr('alarm_soon', locale: lang),
      'program': r.title,
      'time': DateFormat('HH:mm').format(r.start),
      'link': 'itvt://ch/${await _channelHashOf(r.channel)}',
      'dismiss': tr('alarm_dismiss', locale: lang),
      'open': tr('alarm_open', locale: lang),
      'channelName': tr('program_alarms', locale: lang),
      if (url != null) 'url': url,
      if (url != null) 'name': r.channel,
    });
  }

  static const _leadKey = 'reminder_lead_minutes';

  /// The lead time new reminders get.
  Future<int> defaultLead() async {
    final saved = (await SharedPreferences.getInstance()).getInt(_leadKey);
    return Reminder.leads.contains(saved) ? saved! : 0;
  }

  Future<void> setDefaultLead(int minutes) async =>
      (await SharedPreferences.getInstance()).setInt(_leadKey, minutes);

  /// The guide knows a channel's name, a link to it needs its short id.
  Future<String> _channelHashOf(String name) async {
    try {
      final channels = await ApiService.getChannels().timeout(const Duration(seconds: 3));
      for (final c in channels) {
        if (c['name'] == name) return channelHash(c);
      }
    } catch (_) {}
    return name.toLowerCase();
  }

  /// False until the user lets the alarm card show over other apps.
  Future<bool> overlayAllowed() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _native.invokeMethod<bool>('overlayAllowed') ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> openOverlaySettings() async {
    try {
      await _native.invokeMethod<void>('openOverlaySettings');
    } catch (e) {
      debugPrint('Error opening overlay settings: $e');
    }
  }

  /// Reminders that have not rung yet, soonest first.
  Future<List<Reminder>> reminders() async {
    try {
      await _init();
      final now = DateTime.now();
      final List<(int, String?)> pending;
      if (Platform.isAndroid) {
        final alarms = await _native.invokeListMethod<Map<Object?, Object?>>('list') ?? const [];
        pending = [for (final a in alarms) (a['id'] as int, a['payload'] as String?)];
      } else {
        pending = [for (final p in await _plugin.pendingNotificationRequests()) (p.id, p.payload)];
      }
      final list = [
        for (final (id, payload) in pending)
          if (Reminder.fromPayload(id, payload) case final r? when r.ringsAt.isAfter(now)) r,
      ];
      return list..sort((a, b) => a.ringsAt.compareTo(b.ringsAt));
    } catch (e) {
      debugPrint('Error reading reminders: $e');
      return [];
    }
  }

  Future<void> cancel(int id) async {
    await _init();
    if (Platform.isAndroid) {
      await _native.invokeMethod<void>('cancel', id);
    } else {
      await _plugin.cancel(id);
    }
  }

  /// Schedules (or moves) a reminder. If its lead time is already gone but the programme
  /// has not started, it rings at the start instead; the returned reminder says which.
  /// [url] is the channel the TV should open.
  Future<(ReminderResult, Reminder)> schedule(Reminder wanted, {String? url}) async {
    final now = DateTime.now();
    if (!wanted.start.isAfter(now)) return (ReminderResult.alreadyStarted, wanted);
    final reminder = wanted.ringsAt.isAfter(now) ? wanted : wanted.withLead(0);
    return (await _scheduleAlarm(reminder, url), reminder);
  }

  Future<ReminderResult> _scheduleAlarm(Reminder reminder, String? url) async {
    try {
      await _init();
      if (Platform.isAndroid) {
        final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        // the TV shows no notification, it opens the app
        if (url == null && await android?.requestNotificationsPermission() == false) {
          return ReminderResult.notAllowed;
        }
        if (await android?.canScheduleExactNotifications() == false) {
          await android?.requestExactAlarmsPermission();
        }
        await _setNative(reminder, url: url);
        return ReminderResult.scheduled;
      }

      final lang = await getSavedLocale();
      await _plugin.zonedSchedule(
        reminder.id,
        '${reminder.channel} - ${reminder.title}',
        tr('upcoming_program', locale: lang),
        tz.TZDateTime.from(reminder.ringsAt, tz.UTC), // the same instant, whatever the phone's time zone
        const NotificationDetails(iOS: DarwinNotificationDetails(interruptionLevel: InterruptionLevel.timeSensitive)),
        androidScheduleMode: AndroidScheduleMode.alarmClock,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        payload: reminder.toPayload(),
      );
      return ReminderResult.scheduled;
    } catch (e) {
      debugPrint('Error scheduling reminder: $e');
      return ReminderResult.failed;
    }
  }
}

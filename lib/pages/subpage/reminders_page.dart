import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/services/notification_service.dart';
import 'package:itvt_dev/services/reminder.dart';

/// "Scheduled notifications": the default lead time, and every pending reminder,
/// which can be moved or cancelled.
class RemindersPage extends StatefulWidget {
  const RemindersPage({super.key});

  @override
  State<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends State<RemindersPage> {
  final _service = NotificationService();
  List<Reminder>? _reminders;
  int _defaultLead = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final lead = await _service.defaultLead();
    final list = await _service.reminders();
    if (mounted) {
      setState(() {
        _defaultLead = lead;
        _reminders = list;
      });
    }
  }

  String _leadLabel(int minutes) =>
      minutes == 0 ? t(context, 'lead_at_start') : t(context, 'lead_before').replaceAll('{n}', '$minutes');

  Future<void> _setDefault(int minutes) async {
    setState(() => _defaultLead = minutes);
    await _service.setDefaultLead(minutes);
  }

  Future<void> _move(Reminder reminder, int minutes) async {
    final messenger = ScaffoldMessenger.of(context);
    final set = t(context, 'reminder_set');
    final failed = t(context, 'reminder_failed');
    final (result, moved) = await _service.schedule(reminder.withLead(minutes));
    final when = DateFormat('dd.MM.yyyy HH:mm').format(moved.ringsAt);
    messenger.showSnackBar(SnackBar(content: Text(result == ReminderResult.scheduled ? '$set $when' : failed)));
    await _load();
  }

  Future<void> _cancel(Reminder reminder) async {
    final messenger = ScaffoldMessenger.of(context);
    final cancelled = t(context, 'reminder_cancelled');
    await _service.cancel(reminder.id);
    messenger.showSnackBar(SnackBar(content: Text(cancelled)));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final reminders = _reminders;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(t(context, 'scheduled_reminders'), style: const TextStyle(fontSize: 19)),
      ),
      body: SafeArea(
        child: reminders == null
            ? const Center(child: CircularProgressIndicator(color: Colors.lightBlue))
            : ListView(padding: const EdgeInsets.all(16), children: [
                Text(t(context, 'remind_default'), style: const TextStyle(color: Colors.grey, fontSize: 14)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  for (final minutes in Reminder.leads)
                    ChoiceChip(
                      selected: _defaultLead == minutes,
                      onSelected: (_) => _setDefault(minutes),
                      showCheckmark: false,
                      label: Text(_leadLabel(minutes)),
                      labelStyle: const TextStyle(color: Colors.white),
                      backgroundColor: const Color(0xFF1C1C1E),
                      selectedColor: const Color(0xFF0B4F6C),
                      side: BorderSide(color: _defaultLead == minutes ? Colors.lightBlue : Colors.white12),
                    ),
                ]),
                const SizedBox(height: 16),
                if (reminders.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 48),
                    child: Text(t(context, 'no_reminders'),
                        textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
                  ),
                for (final r in reminders) _tile(r),
              ]),
      ),
    );
  }

  Widget _tile(Reminder r) {
    final date = DateFormat('dd.MM.yyyy HH:mm').format(r.start);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
      decoration: BoxDecoration(color: const Color(0xFF1C1C1E), borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 2),
            Text('${r.channel} · $date', style: const TextStyle(color: Colors.grey, fontSize: 13)),
            const SizedBox(height: 6),
            Row(children: [
              const Icon(Icons.alarm, size: 15, color: Colors.lightBlue),
              const SizedBox(width: 6),
              Flexible(
                child: Text('${DateFormat('HH:mm').format(r.ringsAt)} · ${_leadLabel(r.lead)}',
                    style: const TextStyle(color: Colors.lightBlue, fontSize: 13)),
              ),
            ]),
          ]),
        ),
        PopupMenuButton<int>(
          tooltip: t(context, 'change_time'),
          icon: const Icon(Icons.edit_outlined, color: Colors.white70),
          color: const Color(0xFF2C2C2E),
          onSelected: (minutes) => _move(r, minutes),
          itemBuilder: (_) => [
            for (final minutes in Reminder.leads)
              CheckedPopupMenuItem(
                value: minutes,
                checked: r.lead == minutes,
                child: Text(_leadLabel(minutes), style: const TextStyle(color: Colors.white)),
              ),
          ],
        ),
        IconButton(
          tooltip: t(context, 'cancel_reminder'),
          icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
          onPressed: () => _cancel(r),
        ),
      ]),
    );
  }
}

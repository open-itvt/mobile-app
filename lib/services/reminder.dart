import 'dart:convert';

/// A programme reminder as shown in "Scheduled notifications".
/// It travels as the payload of the system notification, so there is no second list to keep in sync.
class Reminder {
  const Reminder({required this.id, required this.channel, required this.title, required this.start, this.lead = 0});

  /// How many minutes before the programme the alarm may ring.
  static const leads = [0, 15, 30];

  final int id;
  final String channel;
  final String title;
  final DateTime start;
  final int lead;

  DateTime get ringsAt => start.subtract(Duration(minutes: lead));

  Reminder withLead(int minutes) => Reminder(id: id, channel: channel, title: title, start: start, lead: minutes);

  String toPayload() =>
      jsonEncode({'channel': channel, 'title': title, 'start': start.toIso8601String(), 'lead': lead});

  static Reminder? fromPayload(int id, String? payload) {
    try {
      final map = jsonDecode(payload!) as Map<String, dynamic>;
      return Reminder(
        id: id,
        channel: map['channel'] as String,
        title: map['title'] as String,
        start: DateTime.parse(map['start'] as String),
        lead: map['lead'] as int,
      );
    } catch (_) {
      return null;
    }
  }
}

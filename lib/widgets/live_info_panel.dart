import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/services/api_service.dart';

const _card = Color(0xFF1C1D21);
const _muted = Color(0xFF7C8492);
const _accent = Color(0xFF0A84FF);

/// Below the small player on the phone (portrait): the guide of the current channel
/// and a list for switching to another one.
class LiveInfoPanel extends StatefulWidget {
  final List<Map<String, dynamic>> channels;
  final String currentName;
  final void Function(Map<String, dynamic> channel) onSelect;
  const LiveInfoPanel({super.key, required this.channels, required this.currentName, required this.onSelect});

  @override
  State<LiveInfoPanel> createState() => _LiveInfoPanelState();
}

class _LiveInfoPanelState extends State<LiveInfoPanel> {
  List<Map> _epg = const [];
  bool _loading = true;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _load();
    // moves the progress bar and drops finished programmes
    _clock = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await ApiService.getEpg();
      _epg = ((data['channels'] as List?) ?? const []).whereType<Map>().toList();
    } catch (e) {
      debugPrint('Live panel: no EPG ($e)');
    }
    if (mounted) setState(() => _loading = false);
  }

  /// Running and upcoming programmes of a channel, in order.
  List<({String title, DateTime start, DateTime end})> _programmes(String name) {
    final id = widget.channels.where((c) => c['name'] == name).map((c) => c['id']).firstOrNull;
    final match = _epg.where((c) => (id != null && c['id'] == id) || c['name'] == name).firstOrNull;
    final now = DateTime.now();
    final list = <({String title, DateTime start, DateTime end})>[];
    for (final item in ((match?['epg'] as List?) ?? const []).whereType<Map>()) {
      final start = DateTime.tryParse('${item['start']}')?.toLocal();
      final end = DateTime.tryParse('${item['end']}')?.toLocal();
      if (start == null || end == null || !end.isAfter(now)) continue;
      list.add((title: (item['title'] as String?) ?? '', start: start, end: end));
    }
    return list..sort((a, b) => a.start.compareTo(b.start));
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Column(children: [
        TabBar(
          indicatorColor: _accent,
          labelColor: Colors.white,
          unselectedLabelColor: _muted,
          labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          tabs: [Tab(text: t(context, 'tab_program')), Tab(text: t(context, 'channels'))],
        ),
        Expanded(child: TabBarView(children: [_guide(), _channelList()])),
      ]),
    );
  }

  Widget _guide() {
    if (_loading) return const Center(child: CircularProgressIndicator(color: _accent));
    final list = _programmes(widget.currentName);
    if (list.isEmpty) {
      return Center(child: Text(t(context, 'no_program_data'), style: const TextStyle(color: _muted)));
    }
    final time = DateFormat('HH:mm');
    final now = DateTime.now();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
      itemCount: list.length,
      itemBuilder: (context, i) {
        final p = list[i];
        final live = !p.start.isAfter(now);
        final newDay = i > 0 && p.start.day != list[i - 1].start.day;
        final total = p.end.difference(p.start).inSeconds;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (newDay)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
              child: Text(DateFormat('dd.MM').format(p.start),
                  style: const TextStyle(color: _muted, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _card,
              borderRadius: BorderRadius.circular(10),
              border: live ? Border.all(color: _accent) : null,
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 52,
                child: Text(time.format(p.start),
                    style: TextStyle(color: live ? _accent : _muted, fontSize: 13, fontWeight: FontWeight.w700)),
              ),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.title,
                      style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: live ? FontWeight.w800 : FontWeight.w500)),
                  if (live && total > 0) ...[
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: (now.difference(p.start).inSeconds / total).clamp(0.0, 1.0),
                      minHeight: 3,
                      color: _accent,
                      backgroundColor: Colors.white12,
                    ),
                  ],
                ]),
              ),
            ]),
          ),
        ]);
      },
    );
  }

  Widget _channelList() {
    final now = DateTime.now();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
      itemCount: widget.channels.length,
      itemBuilder: (context, i) {
        final channel = widget.channels[i];
        final name = (channel['name'] ?? 'iTVT').toString();
        final selected = name == widget.currentName;
        final first = _programmes(name).firstOrNull;
        final running = first != null && !first.start.isAfter(now) ? first.title : null;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: _card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: selected ? const BorderSide(color: _accent) : BorderSide.none,
            ),
            child: ListTile(
              leading: Icon(Icons.tv, color: selected ? _accent : Colors.white70),
              title: Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              subtitle: running == null
                  ? null
                  : Text(running, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _muted)),
              trailing: selected ? const Icon(Icons.play_arrow_rounded, color: _accent) : null,
              onTap: selected ? null : () => widget.onSelect(channel),
            ),
          ),
        );
      },
    );
  }
}

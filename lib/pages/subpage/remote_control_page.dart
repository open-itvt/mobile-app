import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/services/pairing_service.dart';

class RemoteControlPage extends StatelessWidget {
  const RemoteControlPage({super.key});

  @override
  Widget build(BuildContext context) {
    final service = PairingService();

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(t(context, 'remote_control')),
        backgroundColor: Colors.black,
      ),
      body: Column(children: [
        _TvSelector(service),
        Expanded(
          child: Center(
            child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // D-Pad
            Column(
              children: [
                _HoldButton(service, 'up', Icons.keyboard_arrow_up, size: 64),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _HoldButton(service, 'left', Icons.keyboard_arrow_left, size: 64),
                    const SizedBox(width: 16),
                    _btn(Icons.radio_button_checked, () => service.sendCommand('select'), size: 80, color: Colors.lightBlue),
                    const SizedBox(width: 16),
                    _HoldButton(service, 'right', Icons.keyboard_arrow_right, size: 64),
                  ],
                ),
                _HoldButton(service, 'down', Icons.keyboard_arrow_down, size: 64),
              ],
            ),
            const SizedBox(height: 48),
            // Media & System Controls
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _HoldButton(service, 'seek_b', Icons.replay_10),
                const SizedBox(width: 24),
                _btn(Icons.play_arrow, () => service.sendCommand('play'), color: Colors.green),
                const SizedBox(width: 24),
                _btn(Icons.pause, () => service.sendCommand('pause'), color: Colors.orange),
                const SizedBox(width: 24),
                _HoldButton(service, 'seek_f', Icons.forward_10),
              ],
            ),
            const SizedBox(height: 32),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _btn(Icons.arrow_back, () => service.sendCommand('back'), label: t(context, 'btn_back')),
                const SizedBox(width: 40),
                _btn(Icons.stop, () => service.sendCommand('stop'), color: Colors.red, label: t(context, 'btn_stop')),
              ],
            ),
          ],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _btn(IconData icon, VoidCallback onTap, {double size = 48, Color? color, String? label}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: Icon(icon, size: size, color: color ?? Colors.white70),
          onPressed: () {
            HapticFeedback.lightImpact(); // the press is felt without looking at the phone
            onTap();
          },
          padding: const EdgeInsets.all(6),
        ),
        if (label != null) Text(label, style: const TextStyle(color: Colors.white38, fontSize: 12)),
      ],
    );
  }
}

/// Remote button that keeps sending while it is held: the TV then seeks faster and faster.
class _HoldButton extends StatefulWidget {
  final PairingService service;
  final String action;
  final IconData icon;
  final double size;
  const _HoldButton(this.service, this.action, this.icon, {this.size = 48});

  @override
  State<_HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<_HoldButton> {
  Timer? _repeat;
  int _inFlight = 0;

  Future<void> _send(String action) async {
    if (_inFlight >= 2) return; // a slow network must not queue up presses
    _inFlight++;
    await widget.service.sendCommand(action);
    _inFlight--;
  }

  void _stop() {
    _repeat?.cancel();
    _repeat = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onLongPressStart: (_) {
        HapticFeedback.mediumImpact();
        _send(widget.action);
        _repeat = Timer.periodic(const Duration(milliseconds: 300), (_) => _send('${widget.action}_hold'));
      },
      onLongPressEnd: (_) => _stop(),
      onLongPressCancel: _stop,
      child: IconButton(
        icon: Icon(widget.icon, size: widget.size, color: Colors.white70),
        onPressed: () {
          HapticFeedback.lightImpact();
          widget.service.sendCommand(widget.action);
        },
        padding: const EdgeInsets.all(6),
      ),
    );
  }
}

/// With two or more paired TVs: pick which one the remote controls.
class _TvSelector extends StatefulWidget {
  final PairingService service;
  const _TvSelector(this.service);

  @override
  State<_TvSelector> createState() => _TvSelectorState();
}

class _TvSelectorState extends State<_TvSelector> {
  List<PairedTv> _tvs = const [];
  String? _active;
  final _online = <String>{};
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    _load();
    _refresh = Timer.periodic(const Duration(seconds: 10), (_) => _check());
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final tvs = await widget.service.pairedTvs();
    final active = await widget.service.getPairedTvIp();
    if (!mounted) return;
    setState(() {
      _tvs = tvs;
      _active = active;
    });
    _check();
  }

  void _check() {
    if (_tvs.length < 2) return;
    for (final tv in _tvs) {
      widget.service.isReachable(tv).then((ok) {
        if (mounted) setState(() => ok ? _online.add(tv.address) : _online.remove(tv.address));
      });
    }
  }

  Future<void> _select(PairedTv tv) async {
    HapticFeedback.selectionClick();
    setState(() => _active = tv.address);
    await widget.service.select(tv);
  }

  @override
  Widget build(BuildContext context) {
    if (_tvs.length < 2) return const SizedBox.shrink();
    return SizedBox(
      width: double.infinity,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          for (final tv in _tvs)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                selected: tv.address == _active,
                onSelected: (_) => _select(tv),
                showCheckmark: false,
                avatar: Icon(Icons.circle, size: 10, color: _online.contains(tv.address) ? Colors.green : Colors.white24),
                // two TVs with the default name are told apart by their address
                label: Text(_tvs.where((e) => e.name == tv.name).length > 1 ? '${tv.name} · ${tv.address}' : tv.name),
                labelStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                backgroundColor: const Color(0xFF1C1C1E),
                selectedColor: const Color(0xFF0B4F6C),
                side: BorderSide(color: tv.address == _active ? Colors.lightBlue : Colors.white12),
              ),
            ),
        ]),
      ),
    );
  }
}

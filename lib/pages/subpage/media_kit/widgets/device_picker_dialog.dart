import 'dart:async';
import 'package:itvt_dev/config/locale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';
import 'package:media_cast_dlna/media_cast_dlna.dart';
import 'package:itvt_dev/services/pairing_service.dart';
import '../cast_controller.dart';

class DevicePickerDialog extends StatefulWidget {
  final CastController controller;
  const DevicePickerDialog({super.key, required this.controller});

  @override
  State<DevicePickerDialog> createState() => _DevicePickerDialogState();
}

class _DevicePickerDialogState extends State<DevicePickerDialog> {
  /// Addresses of the paired TVs that answer right now.
  final Set<String> _online = {};
  Timer? _refresh;

  Future<void> _check() async {
    for (final tv in await PairingService().pairedTvs()) {
      PairingService().isReachable(tv).then((ok) {
        if (mounted) setState(() => ok ? _online.add(tv.address) : _online.remove(tv.address));
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _check();
    _refresh = Timer.periodic(const Duration(seconds: 5), (_) => _check());
    if (!widget.controller.appOnly) widget.controller.startDlnaSearch();
  }

  @override
  void dispose() {
    _refresh?.cancel();
    if (!widget.controller.appOnly) widget.controller.stopDlnaSearch();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final dlnaDevices = widget.controller.currentDlnaDevices;
        return AlertDialog(
          backgroundColor: const Color(0xFF1C1C1E),
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(t(context, 'connect_device'), style: const TextStyle(color: Colors.white)),
              if (widget.controller.isDlnaSearching)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                ),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Header(t(context, 'available_devices')),
                  const Divider(color: Colors.white24, height: 1),
                  FutureBuilder<List<PairedTv>>(
                    future: PairingService().pairedTvs(),
                    builder: (context, snapshot) => Column(
                      children: [
                        if (widget.controller.appOnly && (snapshot.data?.isEmpty ?? false))
                          Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(t(context, 'no_devices'), style: const TextStyle(color: Colors.grey)),
                          ),
                        for (final tv in snapshot.data ?? const <PairedTv>[])
                          ListTile(
                            leading: const Icon(Icons.cast_connected, color: Colors.lightBlue),
                            title: Text(tv.name, style: const TextStyle(color: Colors.white)),
                            subtitle: Text(tv.address, style: const TextStyle(color: Colors.grey, fontSize: 12)),
                            trailing: _online.contains(tv.address) ? const _Available() : null,
                            onTap: () async {
                              final controller = widget.controller;
                              Navigator.pop(context);
                              await PairingService().select(tv);
                              controller.castToApp(tv.address, tv.name);
                            },
                          ),
                      ],
                    ),
                  ),
                  if (!widget.controller.appOnly) StreamBuilder<List<GoogleCastDevice>>(
                    stream: GoogleCastDiscoveryManager.instance.devicesStream,
                    builder: (context, snapshot) {
                      final castDevices = snapshot.data ?? [];
                      final allEmpty = castDevices.isEmpty && dlnaDevices.isEmpty;
                      if (allEmpty) {
                        return Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(t(context, 'no_devices'), style: const TextStyle(color: Colors.grey)),
                        );
                      }
                      return Column(
                        children: [
                          ...castDevices.map((device) => ListTile(
                            leading: const Icon(Icons.cast, color: Colors.white),
                            title: Text(device.friendlyName, style: const TextStyle(color: Colors.white)),
                            subtitle: const Text('Google Cast', style: TextStyle(color: Colors.grey, fontSize: 12)),
                            trailing: const _Available(), // listed only while it answers
                            onTap: () {
                              Navigator.pop(context);
                              widget.controller.connectAndCast(device);
                            },
                          )),
                          ...dlnaDevices.map((device) => ListTile(
                            leading: const Icon(Icons.tv, color: Colors.white),
                            title: Text(device.friendlyName, style: const TextStyle(color: Colors.white)),
                            subtitle: const Text('DLNA / Smart TV', style: TextStyle(color: Colors.grey, fontSize: 12)),
                            trailing: const _Available(),
                            onTap: () {
                              Navigator.pop(context);
                              widget.controller.castToDlna(device);
                            },
                          )),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(t(context, 'cancel'), style: const TextStyle(color: Colors.blue)),
            ),
          ],
        );
      },
    );
  }
}

class _Available extends StatelessWidget {
  const _Available();
  @override
  Widget build(BuildContext context) => Text(
    t(context, 'device_available'),
    style: const TextStyle(color: Colors.green, fontSize: 13, fontWeight: FontWeight.w600),
  );
}

class _Header extends StatelessWidget {
  final String text;
  const _Header(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8.0),
    child: Text(text, style: const TextStyle(color: Colors.grey, fontWeight: FontWeight.bold)),
  );
}

class _NoDevices extends StatelessWidget {
  final String text;
  const _NoDevices(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 16.0, bottom: 8.0),
    child: Text(text, style: const TextStyle(color: Colors.white54, fontSize: 13)),
  );
}

import 'package:flutter/material.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/player/itv_player_gate.dart';
import 'package:itvt_dev/services/playback_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AdditionalSettingsPage extends StatefulWidget {
  const AdditionalSettingsPage({super.key});

  @override
  State<AdditionalSettingsPage> createState() => _AdditionalSettingsPageState();
}

class _AdditionalSettingsPageState extends State<AdditionalSettingsPage> {
  PlayerMode? _odyseeMode;
  bool _autoPip = true;
  bool _dataSaver = false;

  @override
  void initState() {
    super.initState();
    loadPlayerMode('odysee', odyseePlayerModes).then((mode) {
      if (mounted) setState(() => _odyseeMode = mode);
    });
    SharedPreferences.getInstance().then((p) {
      if (mounted) {
        setState(() {
          _autoPip = p.getBool(autoPipPref) ?? true;
          _dataSaver = p.getBool(_dataSaverPref) ?? false;
        });
      }
    });
  }

  /// The same switch as in the player's own menu.
  static const _dataSaverPref = 'itv.player.dataSaver';

  Future<void> _setDataSaver(bool on) async {
    setState(() => _dataSaver = on);
    await (await SharedPreferences.getInstance()).setBool(_dataSaverPref, on);
  }

  Future<void> _setAutoPip(bool on) async {
    setState(() => _autoPip = on);
    await (await SharedPreferences.getInstance()).setBool(autoPipPref, on);
    PlaybackSession.instance.setAutoPip(on);
  }

  void _setOdyseeMode(PlayerMode? mode) {
    if (mode == null) return;
    setState(() => _odyseeMode = mode);
    savePlayerMode('odysee', mode);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(t(context, 'additional_settings')),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              decoration: BoxDecoration(color: const Color(0xFF1C1C1E), borderRadius: BorderRadius.circular(17)),
              child: Row(
                children: [
                  const Icon(Icons.picture_in_picture_alt_outlined, color: Colors.lightBlue, size: 28),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(t(context, 'auto_pip'),
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w500)),
                  ),
                  Switch(value: _autoPip, activeThumbColor: Colors.lightBlue, onChanged: _setAutoPip),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Text(t(context, 'auto_pip_hint'),
                  style: const TextStyle(color: Colors.grey, fontSize: 13, height: 1.6)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              decoration: BoxDecoration(color: const Color(0xFF1C1C1E), borderRadius: BorderRadius.circular(17)),
              child: Row(
                children: [
                  const Icon(Icons.data_saver_on, color: Colors.lightBlue, size: 28),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(t(context, 'data_saver'),
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w500)),
                  ),
                  Switch(value: _dataSaver, activeThumbColor: Colors.lightBlue, onChanged: _setDataSaver),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Text(t(context, 'data_saver_hint'),
                  style: const TextStyle(color: Colors.grey, fontSize: 13, height: 1.6)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(color: const Color(0xFF1C1C1E), borderRadius: BorderRadius.circular(17)),
              child: Row(
                children: [
                  const Icon(Icons.play_circle_outline, color: Colors.lightBlue, size: 28),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(t(context, 'odysee_player'),
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w500)),
                  ),
                  DropdownButton<PlayerMode>(
                    value: _odyseeMode,
                    dropdownColor: const Color(0xFF2C2C2E),
                    underline: const SizedBox.shrink(),
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                    items: [
                      for (final mode in odyseePlayerModes)
                        DropdownMenuItem(value: mode, child: Text(playerModeLabel(context, mode, odysee: true))),
                    ],
                    onChanged: _setOdyseeMode,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Text(t(context, 'odysee_player_hint'),
                  style: const TextStyle(color: Colors.grey, fontSize: 13, height: 1.6)),
            ),
          ],
        ),
      ),
    );
  }
}

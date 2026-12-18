import 'package:flutter/material.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'itv_settings_panel.dart';

/// Chooses between the NATIVE player (media_kit/mpv + ItvPlayerView) and a WEB embed
/// (WebView) — for live channels (our web player) and for Odysee VOD (Odysee embed).
/// UNTESTED (no Dart SDK / device).
///
/// auto   = native first; if it cannot play (live claim, 401/403, TLS, errors) switch to web
/// native = native only (errors are shown with a retry)
/// web    = web embed only
/// The index is stored in preferences, so add new values at the end.
enum PlayerMode { auto, native, web }

/// Live channels have no player choice: native, falling back to web by itself.
const livePlayerModes = [PlayerMode.auto];
const odyseePlayerModes = [PlayerMode.auto, PlayerMode.native, PlayerMode.web];

String playerModeLabel(BuildContext context, PlayerMode mode, {required bool odysee}) => switch (mode) {
      PlayerMode.auto => 'Auto',
      // Odysee calls the direct stream in the app's own player (mpv) "Embed"
      PlayerMode.native => odysee ? 'Embed' : t(context, 'player_native'),
      PlayerMode.web => 'Web',
    };

String _prefsName(String key) => 'itv.player.mode.$key';

/// The remembered choice for [key] ('odysee' or 'live'); `auto` if nothing valid is stored.
Future<PlayerMode> loadPlayerMode(String key, List<PlayerMode> allowed) async {
  final i = (await SharedPreferences.getInstance()).getInt(_prefsName(key));
  // 3 was the former "whole web page" choice
  final mode = i == 3
      ? PlayerMode.web
      : i != null && i >= 0 && i < PlayerMode.values.length
          ? PlayerMode.values[i]
          : PlayerMode.auto;
  return allowed.contains(mode) ? mode : PlayerMode.auto;
}

Future<void> savePlayerMode(String key, PlayerMode mode) async {
  await (await SharedPreferences.getInstance()).setInt(_prefsName(key), mode.index);
}

/// Handed to both builders so they can switch players and show the "Player" menu row.
class ItvGateControl {
  final PlayerMode mode;
  final bool showingWeb;
  final bool odysee;

  /// Native player calls this when it cannot play. In `auto` it switches to web;
  /// in `native` it does nothing (the native screen shows its own error/retry).
  final VoidCallback fallbackToWeb;

  /// Moves to the next allowed mode and remembers the choice.
  final VoidCallback cycleMode;

  /// Switches to web for this video only; the remembered choice stays.
  final VoidCallback openWeb;

  const ItvGateControl({
    required this.mode,
    required this.showingWeb,
    required this.odysee,
    required this.fallbackToWeb,
    required this.cycleMode,
    required this.openWeb,
  });

  String label(BuildContext context) => playerModeLabel(context, mode, odysee: odysee);

  /// Row for the settings menu, e.g. "Player  Auto · Native".
  ItvExtraRow menuRow(BuildContext context) {
    var value = label(context);
    if (mode == PlayerMode.auto) {
      value = '$value · ${playerModeLabel(context, showingWeb ? PlayerMode.web : PlayerMode.native, odysee: odysee)}';
    }
    return ItvExtraRow(t(context, 'player'), value, cycleMode);
  }
}

typedef GateBuilder = Widget Function(BuildContext context, ItvGateControl gate);

class ItvPlayerGate extends StatefulWidget {
  /// Persisted per use case, e.g. 'odysee' or 'live'.
  final String prefsKey;
  final GateBuilder nativeBuilder;
  final GateBuilder webBuilder;
  final List<PlayerMode> modes;

  const ItvPlayerGate({
    super.key,
    required this.prefsKey,
    required this.nativeBuilder,
    required this.webBuilder,
    this.modes = livePlayerModes,
  });

  @override
  State<ItvPlayerGate> createState() => _ItvPlayerGateState();
}

class _ItvPlayerGateState extends State<ItvPlayerGate> {
  PlayerMode? _mode; // null until prefs are read
  bool _fellBack = false; // auto mode: native failed during this session

  @override
  void initState() {
    super.initState();
    loadPlayerMode(widget.prefsKey, widget.modes).then((mode) {
      if (mounted) setState(() => _mode = mode);
    });
  }

  Future<void> _cycle() async {
    final next = widget.modes[(widget.modes.indexOf(_mode ?? PlayerMode.auto) + 1) % widget.modes.length];
    await savePlayerMode(widget.prefsKey, next);
    if (mounted) {
      setState(() {
        _mode = next;
        _fellBack = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = _mode;
    if (mode == null) return const ColoredBox(color: Colors.black);
    final web = mode == PlayerMode.web || (mode == PlayerMode.auto && _fellBack);
    final gate = ItvGateControl(
      mode: mode,
      showingWeb: web,
      odysee: widget.prefsKey == 'odysee',
      cycleMode: _cycle,
      openWeb: () {
        if (mounted) setState(() => _mode = PlayerMode.web);
      },
      fallbackToWeb: () {
        if (mode == PlayerMode.auto && mounted) setState(() => _fellBack = true);
      },
    );
    // key: switching players must rebuild the subtree (dispose mpv / WebView cleanly)
    return KeyedSubtree(
      key: ValueKey(web ? 'web' : 'native'),
      child: web ? widget.webBuilder(context, gate) : widget.nativeBuilder(context, gate),
    );
  }
}

/// Small corner button for WEB screens that have no menu of ours: returns to the native player.
class ItvSwitchChip extends StatelessWidget {
  final ItvGateControl gate;
  const ItvSwitchChip({super.key, required this.gate});

  @override
  Widget build(BuildContext context) => !gate.odysee
      ? const SizedBox.shrink()
      : SafeArea(
        child: Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: OutlinedButton.icon(
              onPressed: gate.cycleMode,
              icon: const Icon(Icons.swap_horiz, size: 18),
              label: Text('${t(context, 'player')}: ${gate.label(context)}'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: const Color(0xCC15161A),
                side: const BorderSide(color: Color(0x33FFFFFF)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
        ),
      );
}

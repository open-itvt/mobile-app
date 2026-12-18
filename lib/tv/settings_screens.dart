import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:itvt_dev/widgets/update_dialog.dart';
import 'package:itvt_dev/tv/pairing/tv_wake.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/widgets/version_dialog.dart';
import 'package:itvt_dev/widgets/whats_new.dart';
import 'package:itvt_dev/pages/subpage/privacy_policy_page.dart';
import 'package:itvt_dev/player/itv_player_gate.dart';
import 'package:itvt_dev/tv/widgets/tv_focusable.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _website = 'https://itvt.xyz';

void _open(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

/// Settings -> additional settings. OK on a row switches to the next value.
class TvAdditionalSettingsScreen extends StatefulWidget {
  const TvAdditionalSettingsScreen({super.key});

  @override
  State<TvAdditionalSettingsScreen> createState() => _TvAdditionalSettingsScreenState();
}

class _TvAdditionalSettingsScreenState extends State<TvAdditionalSettingsScreen> {
  SharedPreferences? _prefs;
  PlayerMode _odysee = PlayerMode.auto;

  // the same keys the player reads
  static const _lowLatency = 'itv.player.lowLatency';
  static const _dataSaver = 'itv.player.dataSaver';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final odysee = await loadPlayerMode('odysee', odyseePlayerModes);
    if (mounted) {
      setState(() {
        _prefs = prefs;
        _odysee = odysee;
      });
    }
  }

  Future<void> _toggle(String key) async {
    await _prefs?.setBool(key, !(_prefs?.getBool(key) ?? false));
    if (mounted) setState(() {});
  }

  void _nextOdysee() {
    final next = odyseePlayerModes[(odyseePlayerModes.indexOf(_odysee) + 1) % odyseePlayerModes.length];
    setState(() => _odysee = next);
    savePlayerMode('odysee', next);
  }

  @override
  Widget build(BuildContext context) {
    String onOff(String key) => t(context, (_prefs?.getBool(key) ?? false) ? 'on' : 'off');
    return _TvPage(title: t(context, 'additional_settings'), children: [
      _TvRow(Icons.bolt, t(context, 'low_latency'), onOff(_lowLatency), () => _toggle(_lowLatency), autofocus: true),
      _TvRow(Icons.data_saver_on, t(context, 'data_saver'), onOff(_dataSaver), () => _toggle(_dataSaver)),
      _TvRow(Icons.play_circle_outline, t(context, 'odysee_player'), playerModeLabel(context, _odysee, odysee: true),
          _nextOdysee),
      const _WakeRow(),
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(t(context, 'odysee_player_hint'),
            style: const TextStyle(color: Colors.white38, fontSize: 12, height: 1.5)),
      ),
    ]);
  }
}

/// "Wake on cast": on by itself up to Android 9, later it needs a system permission.
class _WakeRow extends StatefulWidget {
  const _WakeRow();

  @override
  State<_WakeRow> createState() => _WakeRowState();
}

class _WakeRowState extends State<_WakeRow> with WidgetsBindingObserver {
  bool? _allowed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // back from the system settings
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final allowed = await TvWake.allowed();
    if (mounted) setState(() => _allowed = allowed);
  }

  Future<void> _tap() async {
    if (_allowed != false || await TvWake.openPermissionSettings() || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t(context, 'wake_no_settings'))));
  }

  @override
  Widget build(BuildContext context) => _TvRow(Icons.cast_connected, t(context, 'wake_on_cast'),
      _allowed == null ? '' : t(context, _allowed! ? 'on' : 'wake_needs_permission'), _tap);
}

/// Settings -> information.
class TvInfoScreen extends StatelessWidget {
  const TvInfoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return _TvPage(title: t(context, 'information'), children: [
      _TvRow(Icons.privacy_tip, t(context, 'privacy_policy'), '', () => _open(context, const _TvPolicyScreen()),
          autofocus: true),
      _TvRow(Icons.mail_outline, t(context, 'contact'), '', () => _open(context, const _TvContactScreen())),
      _TvRow(Icons.language, t(context, 'website'), 'itvt.xyz', () => _open(context, const _TvWebsiteScreen())),
      _TvRow(Icons.new_releases_outlined, t(context, 'whats_new'), '', () => _open(context, const _TvWhatsNewScreen())),
      FutureBuilder<BuildInfo>(
        future: BuildInfo.load(),
        builder: (context, info) => _TvRow(Icons.info_outline, t(context, 'about'),
            'iTVT (TV) v${info.data?.version ?? ''}', () => showVersionDialog(context)),
      ),
      _TvRow(Icons.system_update, t(context, 'check_updates'), '', () => showUpdateDialog(context, kind: 'tv')),
    ]);
  }
}

class _TvWhatsNewScreen extends StatelessWidget {
  const _TvWhatsNewScreen();

  @override
  Widget build(BuildContext context) {
    // every entry takes focus, so the remote can scroll the list
    Widget entry(IconData icon, String title, String? text, {bool autofocus = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: TvFocusable(
            autofocus: autofocus,
            onTap: () {},
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: const Color(0xFF1C1C1E), borderRadius: BorderRadius.circular(9)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, color: const Color(0xFFAAAAAA), size: 16),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                    if (text != null)
                      Text(text, style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 11)),
                  ]),
                ),
              ]),
            ),
          ),
        );

    return _TvPage(title: t(context, 'whats_new'), children: [
      for (final (i, (title, text)) in whatsNewFeatures.indexed)
        entry(Icons.star_outline, t(context, title), t(context, text), autofocus: i == 0),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(t(context, 'new_fixes'), style: const TextStyle(color: Colors.white70, fontSize: 13)),
      ),
      for (final key in whatsNewFixes) entry(Icons.check, t(context, key), null),
    ]);
  }
}

class _TvContactScreen extends StatelessWidget {
  const _TvContactScreen();

  @override
  Widget build(BuildContext context) {
    return _TvPage(title: t(context, 'contact'), children: [
      for (final (i, (key, email)) in const [
        ('editorial_office', 'redakcja@itvt.xyz'),
        ('ads', 'ads@itvt.xyz'),
        ('it_news', 'itnews@itvt.xyz'),
        ('child_safety', 'safety@itvt.xyz'),
      ].indexed)
        _TvRow(Icons.mail_outline, t(context, key), email, () {}, autofocus: i == 0),
    ]);
  }
}

class _TvWebsiteScreen extends StatelessWidget {
  const _TvWebsiteScreen();

  @override
  Widget build(BuildContext context) {
    return _TvPage(title: t(context, 'website'), children: [
      Center(
        child: QrImageView(data: _website, size: 200, backgroundColor: Colors.white),
      ),
      const SizedBox(height: 16),
      Text(t(context, 'scan_qr'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60)),
      const SizedBox(height: 8),
      const Text(_website,
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 16),
      Center(child: TextButton(autofocus: true, onPressed: () => Navigator.pop(context), child: Text(t(context, 'close')))),
    ]);
  }
}

/// The policy page of the phone app; up/down on the remote scroll it.
class _TvPolicyScreen extends StatefulWidget {
  const _TvPolicyScreen();

  @override
  State<_TvPolicyScreen> createState() => _TvPolicyScreenState();
}

class _TvPolicyScreenState extends State<_TvPolicyScreen> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final down = e.logicalKey == LogicalKeyboardKey.arrowDown;
    if (e is KeyUpEvent || (!down && e.logicalKey != LogicalKeyboardKey.arrowUp) || !_scroll.hasClients) {
      return KeyEventResult.ignored;
    }
    final to = (_scroll.offset + (down ? 160 : -160)).clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.animateTo(to, duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) =>
      Focus(autofocus: true, onKeyEvent: _onKey, child: PrivacyPolicyPage(scrollController: _scroll));
}

class _TvPage extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _TvPage({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F0F0F),
      body: SafeArea(
        child: Center(
          child: SizedBox(
            width: 640,
            child: ListView(padding: const EdgeInsets.all(24), children: [
              Text(title, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 18),
              ...children,
            ]),
          ),
        ),
      ),
    );
  }
}

class _TvRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final VoidCallback onTap;
  final bool autofocus;
  const _TvRow(this.icon, this.title, this.value, this.onTap, {this.autofocus = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TvFocusable(
        autofocus: autofocus,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFF1C1C1E), borderRadius: BorderRadius.circular(9)),
          child: Row(children: [
            Icon(icon, color: const Color(0xFFAAAAAA), size: 18),
            const SizedBox(width: 13),
            Expanded(
              child: Text(title,
                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500)),
            ),
            Text(value, style: const TextStyle(color: Color(0xFF0A84FF), fontSize: 13)),
          ]),
        ),
      ),
    );
  }
}

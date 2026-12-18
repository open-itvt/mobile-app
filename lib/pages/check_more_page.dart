import 'package:flutter/material.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/pages/subpage/info_page.dart';
import 'package:itvt_dev/pages/subpage/remote_control_page.dart';
import 'package:itvt_dev/pages/subpage/pairing_page.dart';
import 'package:itvt_dev/services/pairing_service.dart';
import 'package:itvt_dev/widgets/language_picker.dart';
import 'package:itvt_dev/pages/subpage/additional_settings_page.dart';

class CheckMorePage extends StatefulWidget {
  const CheckMorePage({super.key});

  @override
  State<CheckMorePage> createState() => _CheckMorePageState();
}

class _CheckMorePageState extends State<CheckMorePage> {
  int _refreshKey = 0;

  Future<void> _pushAndRefresh(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) setState(() => _refreshKey++);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: OrientationBuilder(
            builder: (context, orientation) {
              return Column(
                children: [
                  const SizedBox(height: 16),
                  Expanded(
                    child: orientation == Orientation.portrait
                        ? _buildPortraitLayout()
                        : _buildLandscapeLayout(),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(
                      "(C) 2026 - iTVT Poland Group",
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey, fontSize: 15),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildPortraitLayout() {
    return FutureBuilder<bool>(
      key: ValueKey('portrait_$_refreshKey'),
      future: PairingService().isPaired(),
      builder: (context, snapshot) {
        final paired = snapshot.data ?? false;
        return ListView(
          children: [
            if (paired)
              _buildMenuButton(
                label: t(context, 'remote_control'),
                icon: Icons.settings_remote,
                onTap: () => _pushAndRefresh(const RemoteControlPage()),
              ),
            _buildMenuButton(
              label: t(context, 'tv_pairing'),
              icon: Icons.cast,
              onTap: () => _pushAndRefresh(const PairingPage()),
            ),
            _buildMenuButton(
              label: t(context, 'language'),
              icon: Icons.language,
              onTap: () async {
                final code = await showLanguagePicker(context);
                if (code != null && mounted) {
                  await saveLocale(code);
                  try { LocaleProvider.of(context).setLocale(code); } catch (_) {}
                  setState(() => _refreshKey++);
                }
              },
            ),
            _buildMenuButton(
              label: t(context, 'additional_settings'),
              icon: Icons.tune,
              onTap: () => _pushAndRefresh(const AdditionalSettingsPage()),
            ),
            _buildMenuButton(
              label: t(context, 'information'),
              icon: Icons.info_outline,
              onTap: () => _pushAndRefresh(const InfoPage()),
            ),
          ],
        );
      },
    );
  }

  Widget _buildLandscapeLayout() {
    return FutureBuilder<bool>(
      key: ValueKey('landscape_$_refreshKey'),
      future: PairingService().isPaired(),
      builder: (context, snapshot) {
        final paired = snapshot.data ?? false;
        return GridView(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 16,
            mainAxisExtent: 76, // a 60 dp tile and the button's own 16 dp margin
          ),
          children: [
            if (paired)
              _buildMenuButton(
                label: t(context, 'remote_control'),
                icon: Icons.settings_remote,
                onTap: () => _pushAndRefresh(const RemoteControlPage()),
              ),
            _buildMenuButton(
              label: t(context, 'tv_pairing'),
              icon: Icons.cast,
              onTap: () => _pushAndRefresh(const PairingPage()),
            ),
            _buildMenuButton(
              label: t(context, 'language'),
              icon: Icons.language,
              onTap: () async {
                final code = await showLanguagePicker(context);
                if (code != null && mounted) {
                  await saveLocale(code);
                  try { LocaleProvider.of(context).setLocale(code); } catch (_) {}
                  setState(() => _refreshKey++);
                }
              },
            ),
            _buildMenuButton(
              label: t(context, 'additional_settings'),
              icon: Icons.tune,
              onTap: () => _pushAndRefresh(const AdditionalSettingsPage()),
            ),
            _buildMenuButton(
              label: t(context, 'information'),
              icon: Icons.info_outline,
              onTap: () => _pushAndRefresh(const InfoPage()),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMenuButton({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(17.0),
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        height: 80,
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(17.0),
        ),
        child: Row(
          children: [
            const SizedBox(width: 20),
            Icon(icon, color: Colors.lightBlue, size: 28),
            const SizedBox(width: 20),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
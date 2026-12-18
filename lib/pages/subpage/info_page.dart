import 'package:flutter/material.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/pages/subpage/contact_page.dart';
import 'package:itvt_dev/pages/subpage/privacy_policy_page.dart';
import 'package:itvt_dev/widgets/update_dialog.dart';
import 'package:itvt_dev/widgets/version_dialog.dart';
import 'package:itvt_dev/widgets/whats_new.dart';
import 'package:url_launcher/url_launcher.dart';

/// "Information": privacy policy, contact and the website.
class InfoPage extends StatelessWidget {
  const InfoPage({super.key});

  @override
  Widget build(BuildContext context) {
    void open(Widget page) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

    Widget tile(IconData icon, String label, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Material(
            color: const Color(0xFF1C1C1E),
            borderRadius: BorderRadius.circular(17),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(17),
              child: SizedBox(
                height: 80,
                child: Row(children: [
                  const SizedBox(width: 20),
                  Icon(icon, color: Colors.lightBlue, size: 28),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Text(label,
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w500)),
                  ),
                  const Icon(Icons.chevron_right, color: Colors.white38),
                  const SizedBox(width: 12),
                ]),
              ),
            ),
          ),
        );

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(t(context, 'information')),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            tile(Icons.privacy_tip, t(context, 'privacy_policy'), () => open(const PrivacyPolicyPage())),
            tile(Icons.phone, t(context, 'contact'), () => open(const ContactPage())),
            tile(Icons.touch_app_rounded, t(context, 'open_website'),
                () => launchUrl(Uri.parse('https://itvt.xyz'), mode: LaunchMode.externalApplication)),
            tile(Icons.new_releases_outlined, t(context, 'whats_new'), () => open(const _WhatsNewPage())),
            tile(Icons.system_update, t(context, 'check_updates'), () => showUpdateDialog(context, kind: 'mobile')),
            FutureBuilder<BuildInfo>(
              future: BuildInfo.load(),
              builder: (context, info) => tile(Icons.info_outline,
                  '${t(context, 'version')} ${info.data?.version ?? ''}', () => showVersionDialog(context)),
            ),
          ],
        ),
      ),
    );
  }
}

class _WhatsNewPage extends StatelessWidget {
  const _WhatsNewPage();

  @override
  Widget build(BuildContext context) {
    const title = TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700);
    const body = TextStyle(color: Colors.white70, fontSize: 14, height: 1.5);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        titleTextStyle: title,
        title: Text(t(context, 'whats_new')),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final (name, text) in whatsNewFeatures)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(color: const Color(0xFF1C1C1E), borderRadius: BorderRadius.circular(17)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t(context, name), style: title),
                  const SizedBox(height: 6),
                  Text(t(context, text), style: body),
                ]),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
              child: Text(t(context, 'new_fixes'), style: title),
            ),
            for (final key in whatsNewFixes)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.check, color: Colors.lightBlue, size: 18),
                  const SizedBox(width: 10),
                  Expanded(child: Text(t(context, key), style: body)),
                ]),
              ),
          ],
        ),
      ),
    );
  }
}

import 'package:itvt_dev/config/locale.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_email_sender/flutter_email_sender.dart';

class ContactPage extends StatelessWidget {
  const ContactPage({super.key});

  Future<void> _launchEmail(String email, String subject) async {
    final Email emailData = Email(
      body: '',
      subject: subject,
      recipients: [email],
      isHTML: false,
    );

    try {
      await FlutterEmailSender.send(emailData);
    } catch (error) {
      debugPrint('Error sending email: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(t(context, 'contact')),
        backgroundColor: const Color(0xFF1C1C1E),
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 40.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                t(context, 'contact_us'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 48),
              _buildContactSection(
                context: context,
                title: t(context, 'editorial_office'),
                email: 'redakcja@itvt.xyz',
              ),
              const SizedBox(height: 40),
              _buildContactSection(
                context: context,
                title: t(context, 'ads'),
                email: 'ads@itvt.xyz',
              ),
              const SizedBox(height: 40),
              _buildContactSection(
                context: context,
                title: t(context, 'it_news'),
                email: 'itnews@itvt.xyz',
              ),
              const SizedBox(height: 40),
              _buildContactSection(
                context: context,
                title: t(context, 'child_safety'),
                email: 'safety@itvt.xyz',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContactSection({required BuildContext context, required String title, required String email}) {
    return Column(
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 8),
        Divider(color: Colors.grey[800], thickness: 1),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text(
              'Email: ',
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
            InkWell(
              onTap: () => _launchEmail(email, '${t(context, 'contact')}: $title'),
              onLongPress: () {
                Clipboard.setData(ClipboardData(text: email));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('${t(context, 'copied_to_clipboard')}: $email'),
                    duration: const Duration(seconds: 2),
                  ),
                );
              },
              child: Text(
                email,
                style: const TextStyle(
                  color: Colors.blue,
                  fontSize: 16,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

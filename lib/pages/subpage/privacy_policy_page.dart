import 'package:itvt_dev/config/locale.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:url_launcher/url_launcher.dart';

class PrivacyPolicyPage extends StatefulWidget {
  const PrivacyPolicyPage({super.key, this.scrollController});

  /// Lets the TV scroll the text with the remote.
  final ScrollController? scrollController;

  @override
  State<PrivacyPolicyPage> createState() => _PrivacyPolicyPageState();
}

class _PrivacyPolicyPageState extends State<PrivacyPolicyPage> {
  late Future<Map<String, dynamic>> _policyData;

  @override
  void initState() {
    super.initState();
    _policyData = _fetchPolicy();
  }

  Future<Map<String, dynamic>> _fetchPolicy() async {
    try {
      // the API has the policy in Polish and English only
      final lang = await getSavedLocale() == 'pl' ? 'pl' : 'en';
      final response = await http.get(Uri.parse('https://hub.itvt.xyz/api/lang/$lang'));
      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        throw Exception('Failed to load');
      }
    } catch (e) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.of(context).pop();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(t(context, 'api_error'))),
          );
        }
      });
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(t(context, 'privacy_policy')),
        backgroundColor: const Color(0xFF1C1C1E),
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _policyData,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: Colors.lightBlue));
          } else if (snapshot.hasError || !snapshot.hasData) {
            return const SizedBox.shrink();
          }

          final data = snapshot.data!;
          final pages = data['pages'] as Map<String, dynamic>? ?? {};
          final privacy = pages['privacy_policy'] as Map<String, dynamic>? ?? {};
          final childProtection = pages['child_protection_policy'] as Map<String, dynamic>? ?? {};

          return SingleChildScrollView(
            controller: widget.scrollController,
            padding: const EdgeInsets.all(24.0),
            child: SelectionArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (privacy.isNotEmpty) ...[
                    Text(
                      t(context, 'privacy_policy'),
                      style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 20),
                    ..._buildPrivacySections(privacy),
                  ],
                  
                  if (childProtection.isNotEmpty) ...[
                    const SizedBox(height: 30),
                    Divider(color: Colors.grey[800], thickness: 2),
                    const SizedBox(height: 30),
                    Text(
                      childProtection['title'] ?? t(context, 'child_protection'),
                      style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 20),
                    ..._buildChildProtectionSections(childProtection['sections']),
                  ],
                  
                  if (privacy.isEmpty && childProtection.isEmpty)
                    Center(
                      child: Text(t(context, 'no_api_data'), style: const TextStyle(color: Colors.grey)),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _buildPrivacySections(Map<String, dynamic> privacy) {
    List<Widget> widgets = [];
    privacy.forEach((key, value) {
      if (value is Map && value.containsKey('title')) {
        widgets.add(_buildSection(value['title'], value['content']));
      }
    });
    return widgets;
  }

  List<Widget> _buildChildProtectionSections(dynamic sections) {
    List<Widget> widgets = [];
    if (sections is Map<String, dynamic>) {
      sections.forEach((key, value) {
        if (value is Map && value.containsKey('title')) {
          widgets.add(_buildSection(value['title'], value['content']));
        }
      });
    }
    return widgets;
  }

  Widget _buildSection(String? title, dynamic content) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Text(
              title,
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
            ),
          const SizedBox(height: 8),
          _buildContent(content),
        ],
      ),
    );
  }

  Widget _buildContent(dynamic content) {
    if (content is String) {
      return _linkifiedText(content);
    } else if (content is Map) {
      List<String> parts = [];
      content.forEach((key, value) => parts.add(value.toString()));
      return _linkifiedText(parts.join('\n\n'));
    } else if (content is List) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: content.map((item) => Padding(
          padding: const EdgeInsets.only(bottom: 4.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('• ', style: TextStyle(color: Colors.grey, fontSize: 15)),
              Expanded(child: _linkifiedText(item.toString())),
            ],
          ),
        )).toList(),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _linkifiedText(String text) {
    final List<InlineSpan> spans = [];
    final RegExp urlRegExp = RegExp(
      r'((https?|ftp)://[^\s/$.?#].[^\s]*)',
      caseSensitive: false,
    );

    int start = 0;
    for (final Match match in urlRegExp.allMatches(text)) {
      if (match.start > start) {
        spans.add(TextSpan(
          text: text.substring(start, match.start),
          style: const TextStyle(color: Colors.grey, fontSize: 15),
        ));
      }

      final String url = match.group(0)!;
      spans.add(TextSpan(
        text: url,
        style: const TextStyle(color: Colors.blue, fontSize: 15, decoration: TextDecoration.underline),
        recognizer: TapGestureRecognizer()
          ..onTap = () async {
            final Uri uri = Uri.parse(url);
            if (await canLaunchUrl(uri)) {
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            }
          },
      ));
      start = match.end;
    }

    if (start < text.length) {
      spans.add(TextSpan(
        text: text.substring(start),
        style: const TextStyle(color: Colors.grey, fontSize: 15),
      ));
    }

    return SelectableText.rich(
      TextSpan(children: spans),
    );
  }
}

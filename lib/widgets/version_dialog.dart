import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:itvt_dev/config/locale.dart';

/// Version and time of this build, written into the APK by Gradle.
class BuildInfo {
  final String version;
  final DateTime? builtAt;
  const BuildInfo(this.version, this.builtAt);

  static Future<BuildInfo> load() async {
    try {
      final data = await const MethodChannel('itvt/build').invokeMapMethod<String, dynamic>('info');
      return BuildInfo(
        data!['version'] as String,
        DateTime.fromMillisecondsSinceEpoch(data['time'] as int),
      );
    } catch (_) {
      return const BuildInfo('—', null);
    }
  }
}

const _buildType = kReleaseMode ? 'release' : (kProfileMode ? 'profile' : 'debug');

Future<void> showVersionDialog(BuildContext context) async {
  final info = await BuildInfo.load();
  if (!context.mounted) return;
  final at = info.builtAt;

  Widget row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 130, child: Text(label, style: const TextStyle(color: Colors.white54, fontSize: 14))),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
        ]),
      );

  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: const Color(0xFF1C1C1E),
      title: const Text('iTVT', style: TextStyle(color: Colors.white)),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          row(t(context, 'version'), info.version),
          row('Dev build', at == null ? '—' : DateFormat('yyMMdd.HHmm').format(at)),
          row(t(context, 'release_date'), at == null ? '—' : DateFormat('dd.MM.yyyy HH:mm').format(at)),
          row(t(context, 'build_type'), _buildType),
        ]),
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context),
          style: ButtonStyle(
            foregroundColor: const WidgetStatePropertyAll(Colors.lightBlue),
            // visible frame when selected with the TV remote
            side: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.focused) ? const BorderSide(color: Colors.white, width: 2) : null,
            ),
          ),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

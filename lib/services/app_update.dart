// Checks GitHub for a newer release of the app (TV or phone) and downloads the APK for this device.

import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'odysee_playback.dart'; // installCaBundle, clientWithBundle: old TVs lack today's root certificates

const _latestRelease = 'https://api.github.com/repos/open-itvt/mobile-app/releases/latest';
const _channel = MethodChannel('itvt/update');

class AppUpdate {
  final String version;

  /// The APK for this device; null when the release has none.
  final String? fileName;
  final Uri? url;
  final int size;
  final String? sha256;
  const AppUpdate(this.version, {this.fileName, this.url, this.size = 0, this.sha256});
}

/// The architecture of the installed app, as release files name it.
String get installedAbi => switch (Abi.current()) {
      Abi.androidArm64 => 'arm64-v8a',
      Abi.androidX64 => 'x86_64',
      _ => 'armeabi-v7a',
    };

/// True when [other] ("3.4.0", "v3.10") is a higher version than [current].
bool isNewerVersion(String other, String current) {
  List<int> parts(String v) =>
      RegExp(r'\d+').allMatches(v.split(RegExp(r'[-+]')).first).map((m) => int.parse(m[0]!)).toList();
  final a = parts(other), b = parts(current);
  for (var i = 0; i < a.length || i < b.length; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

Future<http.Client> _client() async => clientWithBundle(await installCaBundle());

/// [kind] is how release files name the variant: "tv" or "mobile".
Future<AppUpdate> fetchLatestRelease(String kind) async {
  final client = await _client();
  try {
    final res = await client.get(Uri.parse(_latestRelease), headers: const {
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'itvt-app',
    }).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw HttpException('GitHub: ${res.statusCode}');
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final version = (j['tag_name'] as String).replaceFirst(RegExp('^v'), '');
    for (final a in (j['assets'] as List).cast<Map<String, dynamic>>()) {
      final name = a['name'] as String;
      if (!name.contains('-$kind-$installedAbi-') || !name.endsWith('.apk')) continue;
      final digest = a['digest'] as String?;
      return AppUpdate(
        version,
        fileName: name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_'),
        url: Uri.parse(a['browser_download_url'] as String),
        size: a['size'] as int,
        sha256: digest != null && digest.startsWith('sha256:') ? digest.substring(7) : null,
      );
    }
    return AppUpdate(version);
  } finally {
    client.close();
  }
}

/// Downloads the APK into the app's cache. [onProgress] gets 0..1.
Future<File> downloadUpdate(AppUpdate update, void Function(double) onProgress) async {
  final dir = Directory('${(await getTemporaryDirectory()).path}/updates');
  if (await dir.exists()) await dir.delete(recursive: true); // older downloads
  await dir.create(recursive: true);
  final file = File('${dir.path}/${update.fileName}');
  final client = await _client();
  try {
    final res = await client.send(http.Request('GET', update.url!)).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    final sink = file.openWrite();
    var got = 0;
    try {
      await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
        sink.add(chunk);
        got += chunk.length;
        if (update.size > 0) onProgress(got / update.size);
      }
    } finally {
      await sink.close();
    }
    if (update.size > 0 && got != update.size) throw const HttpException('incomplete download');
  } finally {
    client.close();
  }
  return file;
}

/// Checks the checksum and copies the APK to the public Download folder.
/// Returns false when the user refused the storage permission (Android 9 and older).
/// Throws when the file does not match the release's checksum.
Future<bool> saveToDownloads(File file, String? sha256) async =>
    await _channel.invokeMethod<bool>('save', {'path': file.path, 'sha256': sha256}) ?? false;

/// Opens the system installer. False if the device has none that accepts the file.
Future<bool> installApk(File file) async =>
    await _channel.invokeMethod<bool>('install', {'path': file.path}) ?? false;

/// Opens the Downloads list. False if the TV has no app for it.
Future<bool> openDownloadsFolder() async => await _channel.invokeMethod<bool>('openDownloads') ?? false;

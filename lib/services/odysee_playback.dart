// Play Odysee VOD natively with mpv (media_kit) instead of a WebView, so it does
// not depend on the TV's (outdated) Android CA store.
//
// WHY THIS WORKS (verified from here):
//  * api.na-backend.odysee.com serves  leaf(odysee.com) -> Let's Encrypt YE1 ->
//    ISRG Root YE -> ISRG Root X2 (cross-signed) -> ISRG Root X1.
//    It verifies with ONLY "ISRG Root X1" as trust anchor, and FAILS with
//    "unable to get local issuer certificate" when ISRG roots are absent —
//    exactly the situation on Android <= 7.0 (X1 was added in 7.1.1).
//  * libmpv in the app is built with its own mbedtls and options tls-verify /
//    tls-ca-file; it never reads Android's store. The app currently ships NO CA
//    file and never sets tls-ca-file, so today mpv HTTPS is effectively
//    unverified (mpv's documented default is tls-verify=no). Shipping a CA file
//    and turning verification on fixes old TVs AND makes the connection safe.
//  * `get` on the Odysee proxy API returns a ready direct URL for videos:
//        https://player.odycdn.com/v6/streams/<claim_id>/<sd_hash[:6]>.mp4
//    (checked live for a real iTVT claim). 21 of 25 VOD items are MP4 (720p/1080p).
//  * The other 4 items (live_event*, test_event25, live_demo_relay) are
//    LIVESTREAM claims: `get` answers "stream doesn't have source data".
//    They need the live HLS endpoint (not verified here) or the WebView fallback.
//
// NOT compiled/tested on a device. The player.odycdn.com CDN host was blocked in
// the authoring sandbox, so the actual MP4 download/seek could not be exercised.
//
// Setup:
//  1) pubspec: assets: [assets/certs/cacert.pem]; deps: media_kit, http, path_provider
//     (path_provider is already in the app).
//  2) Put assets/certs/cacert.pem in the project (ready-made file next to this one;
//     regenerate from https://curl.se/ca/cacert.pem a couple of times a year).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

/// Copies the bundled CA list to a real file (mpv needs a path) once per version.
Future<String> installCaBundle({String asset = 'assets/certs/cacert.pem'}) async {
  final dir = await getApplicationSupportDirectory();
  final file = File('${dir.path}/cacert.pem');
  final data = await rootBundle.load(asset);
  final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  if (!await file.exists() || await file.length() != bytes.length) {
    await file.writeAsBytes(bytes, flush: true);
  }
  return file.path;
}

/// Make mpv verify TLS against OUR roots (call before player.open()).
Future<void> applyTls(Player player, String caPath) async {
  final p = player.platform;
  if (p is! NativePlayer) return;
  await p.setProperty('tls-verify', 'yes');
  await p.setProperty('tls-ca-file', caPath);
  // player.odycdn.com answers 401 without this header (confirmed by the owner
  // with desktop mpv; 401 without / 206 with it from my side as well).
  await p.setProperty('http-header-fields', 'Referer: https://odysee.com/');
  await p.setProperty('ytdl', 'no'); // already a direct URL; skip yt-dlp lookup
  await p.setProperty('network-timeout', '60'); // cold P2P-backed ranges took ~10 s
}

/// Dart-side HTTP client that trusts the same bundle (for the resolve call).
http.Client clientWithBundle(String caPath) {
  final ctx = SecurityContext(withTrustedRoots: false)..setTrustedCertificates(caPath);
  return IOClient(HttpClient(context: ctx)..connectionTimeout = const Duration(seconds: 8));
}

class OdyseeLiveException implements Exception {
  @override
  String toString() => 'Livestream claim: no downloadable source (use live HLS / WebView)';
}

class OdyseeResolver {
  OdyseeResolver(this._client);
  final http.Client _client;
  static const _api = 'https://api.na-backend.odysee.com/api/v1/proxy';

  /// [pageUrl] is the item's `url` from /api/vod, e.g.
  /// https://odysee.com/@itvt:9/zagrajmy_27.09.24:b
  Future<Uri> streamUrl(String pageUrl) async {
    final path = Uri.parse(pageUrl).path.replaceFirst('/', ''); // @itvt:9/name:x
    final res = await _client
        .post(
          Uri.parse('$_api?m=get'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'jsonrpc': '2.0',
            'method': 'get',
            'params': {'uri': 'lbry://$path', 'save_file': false},
            'id': 1,
          }),
        )
        .timeout(const Duration(seconds: 10));
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final err = j['error'];
    if (err is Map) {
      if ('${err['message']}'.contains("doesn't have source data")) {
        throw OdyseeLiveException();
      }
      throw Exception('Odysee: ${err['message']}');
    }
    final url = (j['result'] as Map?)?['streaming_url'] as String?;
    if (url == null) throw Exception('Odysee: no streaming_url');
    return Uri.parse(url);
  }
}

/// The CDN keeps answering 429: Odysee is limiting this file for now.
class OdyseeLimitedException implements Exception {
  @override
  String toString() => 'Odysee: 429';
}

/// player.odycdn.com answers 401 ("this content cannot be accessed at the
/// moment") when the Referer header is missing, and 429 when it rate-limits.
/// Probe first with a tiny ranged GET (with Referer); fall back to the WebView
/// on anything but 200/206 so the user is never left with a dead item.
/// Throws [OdyseeLimitedException] when the last answer was still 429.
Future<bool> isPlayable(http.Client client, Uri url, {int attempts = 3}) async {
  var limited = false;
  for (var i = 0; i < attempts; i++) {
    try {
      final req = http.Request('GET', url)
        ..headers['Range'] = 'bytes=0-1023'
        ..headers['Referer'] = 'https://odysee.com/';
      final res = await client.send(req).timeout(const Duration(seconds: 15));
      await res.stream.drain<void>();
      if (res.statusCode == 200 || res.statusCode == 206) return true;
      // 429 = CDN rate limit: back off and retry; 401/403 = not allowed.
      if (res.statusCode != 429) return false;
      limited = true;
    } catch (_) {
      // timeout / network error: retry
    }
    if (i < attempts - 1) await Future<void>.delayed(Duration(seconds: 2 * (i + 1)));
  }
  if (limited) throw OdyseeLimitedException();
  return false;
}

/// Usage in the TV/mobile VOD screen (replaces the WebView):
///
///   final ca = await installCaBundle();
///   final player = Player();
///   await applyTls(player, ca);
///   final url = await OdyseeResolver(clientWithBundle(ca)).streamUrl(item['url']);
///   if (await isPlayable(clientWithBundle(ca), url)) {
///     await player.open(Media(url.toString()));
///   } else {
///     // 401 / timeout -> existing WebView page (app.itvt.xyz/vod/<id>)
///   }
///
/// On OdyseeLiveException fall back to the existing WebView (or hide the item
/// on TV until live HLS is wired in).
///
/// Notes
///  * Files are progressive MP4 (up to ~7 GB): mpv uses HTTP Range, so seeking
///    works if the CDN honours Range (normal for this CDN, but untested here).
///  * For a few seconds faster start: demuxer-max-bytes ~ 8 MB, cache-pause-initial=no,
///    keep hwdec on (see low_latency_player.dart; do NOT apply live_start_index to MP4).
///  * The API call is the undocumented endpoint Odysee's own web app uses; it can change.
///    Cache the resolved URL per item for a few minutes and keep the WebView as fallback.

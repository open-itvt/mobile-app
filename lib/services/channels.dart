// Channel list shared by every screen (mobile + TV).
//
// Rules:
//  * the API list is shown as it is;
//  * if the API is down, the known iTVT channel is still offered and [ChannelList.error] is set;
//  * the Demo channel is added (last) only when no real stream answers.

import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:itvt_dev/config/player_config.dart';
import 'package:itvt_dev/services/api_service.dart';

class ChannelList {
  const ChannelList(this.channels, {this.error});

  /// Each entry has at least: name, url, hash. May have: id, slug, category.
  final List<Map<String, dynamic>> channels;
  final Object? error;
}

const Map<String, dynamic> _fallbackItvt = {'id': 'itvt', 'name': 'iTVT', 'slug': 'itvt'};

const Map<String, dynamic> demoChannel = {
  'name': 'Demo',
  'category': 'Demo Broadcast',
  'url': PlayerConfig.demoUrl,
  'hash': 'demo',
};

String streamUrlFor(Map<String, dynamic> ch) {
  final url = ch['url']?.toString();
  if (url != null && url.isNotEmpty) return url;
  for (final field in ['channelSlug', 'slug', 'id']) {
    final key = ch[field]?.toString();
    if (key != null && key.isNotEmpty) {
      return 'https://video-itv.itvt.xyz/live/$key/index.m3u8';
    }
  }
  return PlayerConfig.demoUrl;
}

/// Short id used in share links (https://app.itvt.xyz/ch/<hash>).
String channelHash(Map<String, dynamic> ch) {
  final key = (ch['id'] ?? ch['slug'] ?? ch['channelSlug'] ?? 'itvt').toString();
  return key.length > 5 ? key.substring(0, 5) : key;
}

/// Slug of one of our live streams, or null (demo and foreign URLs).
String? slugFromStreamUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host != 'video-itv.itvt.xyz') return null;
  final s = uri.pathSegments;
  return s.length >= 2 && s[0] == 'live' ? s[1] : null;
}

Future<bool> _isReachable(String url) async {
  try {
    final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 3));
    return res.statusCode == 200 && res.body.trimLeft().startsWith('#EXTM3U');
  } catch (_) {
    return false;
  }
}

Future<ChannelList> loadChannelList() async {
  Object? error;
  var real = <Map<String, dynamic>>[];
  try {
    real = await ApiService.getChannels();
  } catch (e) {
    error = e;
  }
  if (real.isEmpty) real = [_fallbackItvt];

  final channels = [
    for (final c in real) {...c, 'url': streamUrlFor(c), 'hash': channelHash(c)},
  ];
  final reachable = await Future.wait(channels.map((c) => _isReachable(c['url'] as String)));
  if (!reachable.contains(true)) channels.add(demoChannel);
  return ChannelList(channels, error: error);
}

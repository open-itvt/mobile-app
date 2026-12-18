// HTTP access to api.itvt.xyz (TV + mobile).
//
// What changed vs. 3.3.0 (found by decompiling libapp.so):
//  * getChannels() used to return jsonDecode(body) typed as List. The server now
//    answers {"channels":[...],"tz":"Europe/Warsaw"}, so the cast threw a
//    TypeError and the UI silently fell back to the built-in demo channel.
//    Parsing now accepts BOTH shapes (bare array and {"channels": [...]}).
//  * every call has a timeout, a retry, and tries https first, then http
//    (some older TVs have trouble with one or the other).
//  * last good response is kept in memory, so a transient failure after a
//    successful load does not blank the screen.
//  * errors are logged (debugPrint) and thrown as ApiException with a
//    readable message the UI can show.
//
// Needs only packages the app already uses: http, flutter/foundation.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:itvt_dev/utils/vod_filter.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.cause});
  final String message;
  final Object? cause;
  @override
  String toString() => cause == null ? message : '$message ($cause)';
}

class ApiConfig {
  /// HTTPS only: no plain-text fallback.
  static const List<String> bases = [
    'https://api.itvt.xyz',
  ];
  static const Duration timeout = Duration(seconds: 10);
  static const int attemptsPerBase = 2;
}

class ApiService {
  static final Map<String, dynamic> _lastGood = {};
  static final Map<String, DateTime> _fetchedAt = {};
  static final Map<String, Future<dynamic>> _pending = {};

  /// Kept on disk with their ETag: the server answers 304 (no body) while
  /// nothing changed, and the last copy is shown when it cannot be reached.
  static const _persisted = {'/api/epg', '/api/vod'};

  /// Asked again no more often than this, unless forced.
  static const _ttl = {'/api/epg': Duration(minutes: 5), '/api/vod': Duration(minutes: 5)};

  /// Time zone announced by the API (e.g. "Europe/Warsaw"), if any.
  static String? serverTimeZone;

  // ---------------------------------------------------------------- core --

  static Future<dynamic> _getJson(
    String path, {
    Map<String, String>? query,
    bool force = false,
  }) {
    final key = '$path?${query ?? ''}';
    final ttl = query == null ? _ttl[path] : null;
    final at = _fetchedAt[key];
    if (!force && ttl != null && at != null && DateTime.now().difference(at) < ttl) {
      return Future.value(_lastGood[key]);
    }
    // screens asking at the same moment share one request
    return _pending[key] ??= _fetchJson(path, key, query)
        .whenComplete(() {
      _pending.remove(key);
    });
  }

  static Future<dynamic> _fetchJson(String path, String key, Map<String, String>? query) async {
    final store = query == null && _persisted.contains(path) ? await SharedPreferences.getInstance() : null;
    final oldBody = store?.getString('api.body:$path');
    final oldTag = oldBody == null ? null : store?.getString('api.etag:$path');
    Object? lastError;
    for (final base in ApiConfig.bases) {
      for (var attempt = 0; attempt < ApiConfig.attemptsPerBase; attempt++) {
        final uri = Uri.parse('$base$path')
            .replace(queryParameters: {
              ...?query,
            });
        final url = uri.query.isEmpty ? Uri.parse('$base$path') : uri;
        try {
          final res = await http.get(url, headers: {
            'Accept': 'application/json',
            if (oldTag != null) 'If-None-Match': oldTag,
          }).timeout(ApiConfig.timeout);
          final unchanged = res.statusCode == 304 && oldTag != null;
          if (res.statusCode != 200 && !unchanged) {
            throw ApiException('HTTP ${res.statusCode} from $uri');
          }
          final body = unchanged ? oldBody! : utf8.decode(res.bodyBytes);
          final json = jsonDecode(body);
          _lastGood[key] = json;
          _fetchedAt[key] = DateTime.now();
          final tag = res.headers['etag'];
          if (store != null && !unchanged) {
            await store.setString('api.body:$path', body);
            if (tag != null) {
              await store.setString('api.etag:$path', tag);
            } else {
              await store.remove('api.etag:$path');
            }
          }
          return json;
        } catch (e, st) {
          lastError = e;
          debugPrint('[ApiService] $uri failed (attempt ${attempt + 1}): $e');
          if (kDebugMode) debugPrint('$st');
          if (attempt + 1 < ApiConfig.attemptsPerBase) {
            await Future<void>.delayed(Duration(milliseconds: 400 * (attempt + 1)));
          }
        }
      }
    }
    final cached = _lastGood[key] ?? (oldBody == null ? null : jsonDecode(oldBody));
    if (cached != null) {
      debugPrint('[ApiService] using in-memory cache for $path');
      return cached;
    }
    throw ApiException('Cannot load $path', cause: lastError);
  }

  /// Accepts a bare array OR an object holding the array under [key].
  static List<Map<String, dynamic>> _asObjectList(dynamic json, String key) {
    final raw = json is List ? json : (json is Map ? json[key] : null);
    if (raw is! List) {
      throw ApiException(
        'Unexpected JSON for "$key": expected a list or {"$key": [...]}, '
        'got ${json.runtimeType}',
      );
    }
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  static Map<String, String>? _q(String? query) =>
      (query == null || query.isEmpty) ? null : {'q': query};

  // ----------------------------------------------------------- endpoints --

  /// Channels. Works with both `[...]` and `{"channels": [...], "tz": "..."}`.
  static Future<List<Map<String, dynamic>>> getChannels() async {
    final json = await _getJson('/api/channels');
    if (json is Map && json['tz'] is String) {
      serverTimeZone = json['tz'] as String;
    }
    return _asObjectList(json, 'channels');
  }

  /// EPG. Always returns {"channels": [...]} (wraps a bare list for safety).
  static Future<Map<String, dynamic>> getEpg({String? query, bool force = false}) async {
    final json = await _getJson('/api/epg', query: _q(query), force: force);
    if (json is Map<String, dynamic>) return json;
    if (json is Map) return Map<String, dynamic>.from(json);
    if (json is List) return {'channels': json};
    throw ApiException('Unexpected JSON for EPG: ${json.runtimeType}');
  }

  /// VOD. Returns {"items": [...]}, without live transmissions
  /// (they have `duration == 0` and no file to play).
  static Future<Map<String, dynamic>> getVod({String? query}) async {
    final json = await _getJson('/api/vod', query: _q(query));
    final items = _asObjectList(json, 'items');
    return {
      if (json is Map) ...Map<String, dynamic>.from(json),
      'items': withoutLiveClaims(items, (v) => v['duration'] as num?).toList(),
    };
  }

  static Future<Map<String, dynamic>> getVodDetail(String claimId) async {
    final json = await _getJson('/api/vod/$claimId');
    return Map<String, dynamic>.from(json as Map);
  }

  static Future<List<dynamic>> getEpgCategories() async =>
      await _getJson('/api/epg/categories') as List<dynamic>;

  static Future<List<dynamic>> getCategories() async =>
      await _getJson('/api/categories') as List<dynamic>;

  static Future<List<dynamic>> getScheduled() async =>
      await _getJson('/api/scheduled') as List<dynamic>;

  static String getThumbnailUrl(String hash) => '${ApiConfig.bases.first}/api/thumb/$hash';
}

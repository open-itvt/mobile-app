import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:itvt_dev/services/tvp.dart';
import 'dart:io';

/// One TV this phone has been paired with.
class PairedTv {
  const PairedTv({required this.address, this.token, this.name = 'iTVT TV'});

  /// IP (or IP:port) the user paired with; identifies the entry.
  final String address;
  final String? token;
  final String name;

  Map<String, dynamic> toJson() => {'address': address, 'token': token, 'name': name};

  factory PairedTv.fromJson(Map<String, dynamic> json) => PairedTv(
        address: json['address'] as String,
        token: json['token'] as String?,
        name: (json['name'] as String?) ?? 'iTVT TV',
      );
}

class PairingService {
  static const int port = 8895;

  // All paired TVs. The one in use is mirrored in 'paired_tv_ip' / 'paired_token'.
  static const _listKey = 'paired_tvs';

  // One WebSocket shared by every PairingService instance.
  static TvpClient? _tvp;
  static String? _tvpKey;
  static DateTime? _tvpRetryAfter; // TV without TVP: do not try on every key press
  static Future<TvpClient?>? _tvpConnecting;

  static Future<void> _closeTvp() async {
    await _tvp?.close();
    _tvp = null;
    _tvpKey = null;
    _tvpRetryAfter = null;
  }

  Future<TvpClient?> _tvpClient(String host, String token) {
    final key = '$host|$token';
    if (_tvp != null && _tvpKey == key) return Future.value(_tvp);
    return _tvpConnecting ??= _connectTvp(host, token, key).whenComplete(() => _tvpConnecting = null);
  }

  Future<TvpClient?> _connectTvp(String host, String token, String key) async {
    final retryAfter = _tvpRetryAfter;
    if (_tvpKey == null && retryAfter != null && DateTime.now().isBefore(retryAfter)) return null;
    await _closeTvp();
    final client = TvpClient(
      host: host,
      deviceId: await _getDeviceId(),
      deviceName: await _getDeviceName(),
      token: token,
    );
    try {
      await client.connect(timeout: const Duration(milliseconds: 1500));
    } catch (_) {
      await client.close();
      _tvpRetryAfter = DateTime.now().add(const Duration(minutes: 1));
      return null;
    }
    _tvp = client;
    _tvpKey = key;
    return client;
  }

  static String _baseUrl(String input) {
    if (input.startsWith('http')) return input;
    return input.contains(':') ? 'http://$input' : 'http://$input:$port';
  }

  Future<List<PairedTv>> pairedTvs() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_listKey);
    if (stored != null) {
      return [for (final e in jsonDecode(stored) as List) PairedTv.fromJson(Map<String, dynamic>.from(e as Map))];
    }
    // pairing made before there was a list
    final old = prefs.getString('paired_tv_ip');
    if (old == null) return [];
    final list = [PairedTv(address: old, token: prefs.getString('paired_token'))];
    await _save(list);
    return list;
  }

  Future<void> _save(List<PairedTv> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_listKey, jsonEncode([for (final tv in list) tv.toJson()]));
  }

  /// Makes [tv] the one that receives commands (null: none).
  Future<void> select(PairedTv? tv) async {
    final prefs = await SharedPreferences.getInstance();
    if (tv == null) {
      await prefs.remove('paired_tv_ip');
      await prefs.remove('paired_token');
    } else {
      await prefs.setString('paired_tv_ip', tv.address);
      final token = tv.token;
      if (token != null) {
        await prefs.setString('paired_token', token);
      } else {
        await prefs.remove('paired_token');
      }
    }
    await _closeTvp();
  }

  static const defaultName = 'iTVT TV';

  /// Where the TV at [address] (with or without a port) answers.
  Uri statusUrl(String address) => Uri.parse('${_baseUrl(address)}/status');

  /// Whether the TV app answers right now.
  Future<bool> isReachable(PairedTv tv) async {
    try {
      final res = await http.get(Uri.parse('${_baseUrl(tv.address)}/info')).timeout(const Duration(seconds: 2));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// The user's own name for a TV; empty restores the default one.
  Future<void> rename(PairedTv tv, String name) async {
    final list = await pairedTvs();
    await _save([
      for (final e in list)
        e.address == tv.address
            ? PairedTv(address: e.address, token: e.token, name: name.trim().isEmpty ? defaultName : name.trim())
            : e,
    ]);
  }

  /// Adds the TV to the list (or renews it) and selects it.
  Future<bool> pairWithTv(String input, String code, {String name = ''}) async {
    final address = input.trim();
    try {
      final deviceName = await _getDeviceName();
      final deviceId = await _getDeviceId();

      final response = await http.post(
        Uri.parse('${_baseUrl(address)}/pair'),
        body: jsonEncode({
          'code': code.trim(),
          'deviceId': deviceId,
          'deviceName': deviceName,
        }),
        headers: {'content-type': 'application/json'},
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final list = await pairedTvs();
        final index = list.indexWhere((e) => e.address == address);
        final tv = PairedTv(
          address: address,
          token: data['token'] as String?,
          // pairing again keeps the name given before
          name: name.trim().isNotEmpty ? name.trim() : (index >= 0 ? list[index].name : defaultName),
        );
        index >= 0 ? list[index] = tv : list.add(tv);
        await _save(list);
        await select(tv);
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// Tells the TV to forget this phone (if it is reachable) and drops it from the list.
  Future<void> remove(PairedTv tv) async {
    final list = await pairedTvs();
    final active = await getPairedTvIp();
    try {
      await http.post(
        Uri.parse('${_baseUrl(tv.address)}/unpair'),
        headers: {
          'content-type': 'application/json',
          if (tv.token != null) 'authorization': 'Bearer ${tv.token}',
        },
      ).timeout(const Duration(seconds: 2));
    } catch (_) {}
    final rest = list.where((e) => e.address != tv.address).toList();
    await _save(rest);
    if (active == tv.address) await select(rest.isEmpty ? null : rest.first);
  }

  Future<bool> isPaired() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey('paired_tv_ip');
  }

  Future<String?> getPairedTvIp() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('paired_tv_ip');
  }

  /// Sends over the WebSocket when the TV supports it, otherwise over HTTP.
  /// Returns true if the TV accepted the command.
  Future<bool> sendCommand(String action, {dynamic value}) async {
    final savedInput = await getPairedTvIp();
    if (savedInput == null) return false;
    var url = savedInput;
    if (!url.startsWith('http')) {
      url = url.contains(':') ? 'http://$url' : 'http://$url:$port';
    }
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('paired_token');

    if (token != null) {
      final tvp = await _tvpClient(Uri.parse(url).host, token);
      if (tvp != null && tvp.connected) {
        try {
          final ack = await tvp.command(
            action,
            params: value is Map ? Map<String, dynamic>.from(value) : null,
          );
          return ack['ok'] == true;
        } catch (_) {
          return false; // may have reached the TV: do not send it twice
        }
      }
    }

    try {
      final res = await http.post(
        Uri.parse('$url/control'),
        body: jsonEncode({'action': action, 'value': value}),
        headers: {
          'content-type': 'application/json',
          if (token != null) 'authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 2));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<String> _getDeviceName() async {
    final info = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      final android = await info.androidInfo;
      return '${android.brand} ${android.model}';
    } else if (Platform.isIOS) {
      final ios = await info.iosInfo;
      return ios.name;
    }
    return 'Mobile Device';
  }

  Future<String> _getDeviceId() async {
    final info = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      return (await info.androidInfo).id;
    } else if (Platform.isIOS) {
      return (await info.iosInfo).identifierForVendor ?? 'ios-device';
    }
    return 'unknown-device';
  }
}

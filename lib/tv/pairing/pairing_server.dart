import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:network_info_plus/network_info_plus.dart';

class PairingServer {
  static const int port = 8895;
  HttpServer? _server;
  String? _pairingCode;
  String? _sessionToken;
  String? _pairedDeviceId;
  Future<void>? _restoring;

  /// The token is the paired phone's "fingerprint": it is saved, so the pairing
  /// survives closing and updating the app. Only unpairing (or a new phone) drops it.
  static const _tokenKey = 'paired_session_token';

  Future<void> _restore() => _restoring ??= () async {
        final prefs = await SharedPreferences.getInstance();
        _sessionToken = prefs.getString(_tokenKey);
        _pairedDeviceId = prefs.getString('paired_device_id');
      }();

  final StreamController<bool> _pairingController = StreamController<bool>.broadcast();
  final StreamController<Map<String, dynamic>> _controlController = StreamController<Map<String, dynamic>>.broadcast();

  Stream<bool> get pairingStream => _pairingController.stream;
  Stream<Map<String, dynamic>> get controlStream => _controlController.stream;

  bool _isPlayerActive = false;
  String? _activeMediaTitle;

  bool _isPlaying = true;

  /// Playing or paused, so the phone can show the right button.
  void setPlaying(bool playing) => _isPlaying = playing;

  int? _position; // seconds into the video; null for live
  void setPosition(int? seconds) => _position = seconds;

  void setPlaybackState(bool active, {String? title}) {
    _isPlayerActive = active;
    _activeMediaTitle = title;
  }

  /// Generates a random session token.
  String _generateToken() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(32, (_) => rnd.nextInt(256));
    return base64Url.encode(bytes);
  }

  /// Middleware: reject control requests without valid session token.
  Middleware _authMiddleware() {
    return (Handler innerHandler) {
      return (Request request) async {
        // Allow /pair and /info without token
        final p = request.url.path;
        if (p == '/pair' || p == '/info' || p == '/status' || p == 'pair' || p == 'info' || p == 'status') {
          return innerHandler(request);
        }
        final auth = request.headers['authorization'];
        if (auth == null || _sessionToken == null || auth != 'Bearer $_sessionToken') {
          return Response.forbidden(jsonEncode({'error': 'unauthorized'}),
              headers: {'content-type': 'application/json'});
        }
        return innerHandler(request);
      };
    };
  }

  Future<void> start() async {
    await _restore();
    final router = Router();

    router.get('/status', (Request request) {
      return Response.ok(jsonEncode({
        'playerActive': _isPlayerActive,
        'playing': _isPlaying,
        'position': _position,
        'title': _activeMediaTitle,
      }), headers: {'content-type': 'application/json'});
    });

    router.get('/info', (Request request) {
      return Response.ok(jsonEncode({
        'name': 'iTVT TV',
        'id': Platform.localHostname,
      }), headers: {'content-type': 'application/json'});
    });

    router.post('/pair', (Request request) async {
      final payload = jsonDecode(await request.readAsString());
      final code = payload['code'];
      final deviceId = payload['deviceId'] as String?;
      final deviceName = payload['deviceName'] as String?;

      print('PAIR: code="$code" expected="$_pairingCode" deviceId="$deviceId"');

      if (code == _pairingCode && deviceId != null) {
        _sessionToken = _generateToken();
        _pairedDeviceId = deviceId;
        _pairingCode = null;

        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('paired_device_id', deviceId);
        await prefs.setString(_tokenKey, _sessionToken!);
        if (deviceName != null) {
          await prefs.setString('paired_device_name', deviceName);
        }

        _pairingController.add(true);

        return Response.ok(jsonEncode({
          'status': 'success',
          'token': _sessionToken,
        }), headers: {'content-type': 'application/json'});
      }
      return Response.forbidden(jsonEncode({'error': 'invalid_code'}),
          headers: {'content-type': 'application/json'});
    });

    router.post('/unpair', (Request request) async {
      await unpair();
      return Response.ok(jsonEncode({'status': 'unpaired'}),
          headers: {'content-type': 'application/json'});
    });

    router.post('/control', (Request request) async {
      final payload = jsonDecode(await request.readAsString());
      _controlController.add({
        'action': payload['action'],
        'value': payload['value'],
      });
      return Response.ok(jsonEncode({'status': 'success'}),
          headers: {'content-type': 'application/json'});
    });

    final handler = Pipeline().addMiddleware(_authMiddleware()).addHandler(router);

    _server = await io.serve(handler, InternetAddress.anyIPv4, port);
    print('Pairing Server running on ${_server!.address.address}:${_server!.port}');
  }

  Future<String> generateCode() async {
    final rnd = Random.secure();
    _pairingCode = (rnd.nextInt(900000) + 100000).toString();
    return _pairingCode!;
  }

  Future<String?> getIpAddress() async {
    return await NetworkInfo().getWifiIP();
  }

  String? get sessionToken => _sessionToken;

  Future<void> unpair() async {
    _sessionToken = null;
    _pairedDeviceId = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove('paired_device_id');
    await prefs.remove('paired_device_name');
    _pairingController.add(false);
  }

  Future<bool> isPaired() async {
    await _restore();
    return _sessionToken != null;
  }

  Future<String?> getPairedDeviceName() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('paired_device_name');
  }

  void stop() {
    _server?.close();
  }
}

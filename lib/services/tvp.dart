// itvt-tvp (iTVT TV Protocol) v1 — reference implementation, dart:io only.
//
// Replaces "one new HTTP request per remote-control command" with ONE
// persistent WebSocket per phone<->TV pair:
//   * UDP broadcast discovery (no typing IPs)
//   * pairing code -> token on first connect, token afterwards
//   * commands with ack (request/response by id), TV pushes state events
//   * built-in ping/pong (dart:io WebSocket.pingInterval) + auto-reconnect
//   * the old HTTP endpoints (/pair /control /status) can stay for old phones
//
// Pairing itself stays on HTTP (/pair); the WebSocket accepts the token issued there.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

const int tvpVersion = 1;
const int tvpPort = 8765;
const int tvpDiscoveryPort = 37020;
const String tvpSubprotocol = 'itvt-tvp.v1';
const String _discoverProbe = 'ITVT-TVP/1 DISCOVER';

// ------------------------------------------------------------------ TV side

typedef TvpCommandHandler = FutureOr<Map<String, dynamic>?> Function(
    String action, Map<String, dynamic> params);

class TvpServer {
  TvpServer({
    required this.deviceName,
    required this.deviceId,
    required this.onCommand,
    this.port = tvpPort,
    Set<String>? knownTokens,
    this.pairingCode,
    this.onTokenIssued,
    this.isValidToken,
  }) : _tokens = {...?knownTokens};

  final String deviceName;
  final String deviceId;
  final int port;
  final TvpCommandHandler onCommand;

  /// Shown on the TV screen. Cleared after one successful pairing.
  String? pairingCode;

  /// Persist the token (e.g. SharedPreferences) so pairing survives restarts.
  final void Function(String phoneId, String token)? onTokenIssued;

  /// Extra token check, for tokens issued outside this server.
  final bool Function(String token)? isValidToken;

  final Set<String> _tokens;
  final Set<WebSocket> _clients = {};
  final Map<String, dynamic> _state = {};
  HttpServer? _http;
  RawDatagramSocket? _udp;

  Future<void> start() async {
    _http = await HttpServer.bind(InternetAddress.anyIPv4, port, shared: true);
    _http!.listen(_onRequest, onError: (_) {});
    try {
      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, tvpDiscoveryPort,
          reuseAddress: true);
      _udp!.listen((e) {
        if (e != RawSocketEvent.read) return;
        final dg = _udp!.receive();
        if (dg == null) return;
        if (utf8.decode(dg.data, allowMalformed: true).trim() != _discoverProbe) return;
        final reply = jsonEncode({
          'proto': 'itvt-tvp/$tvpVersion',
          'id': deviceId,
          'name': deviceName,
          'port': port,
          'pairing': pairingCode != null,
        });
        _udp!.send(utf8.encode(reply), dg.address, dg.port);
      });
    } catch (_) {
      // Discovery is optional: manual IP still works.
    }
  }

  Future<void> stop() async {
    for (final c in _clients.toList()) {
      await c.close(1001, 'server stopping');
    }
    _clients.clear();
    _udp?.close();
    await _http?.close(force: true);
  }

  /// Drops every phone (used on unpair).
  void disconnectAll() {
    for (final c in _clients.toList()) {
      c.close(4401, 'unpaired');
    }
    _clients.clear();
  }

  /// Merge into the shared state and push to every connected phone.
  void pushState(Map<String, dynamic> patch) {
    _state.addAll(patch);
    final frame = jsonEncode({'t': 'state', ...patch});
    for (final c in _clients) {
      c.add(frame);
    }
  }

  Future<void> _onRequest(HttpRequest req) async {
    if (req.uri.path == '/tvp' && WebSocketTransformer.isUpgradeRequest(req)) {
      try {
        final ws = await WebSocketTransformer.upgrade(
          req,
          protocolSelector: (offered) =>
              offered.contains(tvpSubprotocol) ? tvpSubprotocol : offered.first,
        );
        ws.pingInterval = const Duration(seconds: 5);
        _serve(ws);
      } catch (_) {}
      return;
    }
    // Hook for the legacy /pair /control /status endpoints if you keep them.
    req.response
      ..statusCode = HttpStatus.notFound
      ..close();
  }

  String _newToken() {
    final r = Random.secure();
    return base64UrlEncode(List<int>.generate(24, (_) => r.nextInt(256)));
  }

  void _serve(WebSocket ws) {
    var authed = false;
    final helloTimer = Timer(const Duration(seconds: 5), () {
      if (!authed) ws.close(4400, 'hello timeout');
    });

    ws.listen((raw) async {
      Map<String, dynamic> m;
      try {
        m = jsonDecode(raw as String) as Map<String, dynamic>;
      } catch (_) {
        return;
      }

      if (!authed) {
        if (m['t'] != 'hello') {
          ws.close(4400, 'expected hello');
          return;
        }
        final token = m['token'] as String?;
        final code = m['code'] as String?;
        String? use;
        if (token != null && (_tokens.contains(token) || (isValidToken?.call(token) ?? false))) {
          use = token;
        } else if (code != null && pairingCode != null && code == pairingCode) {
          use = _newToken();
          _tokens.add(use);
          pairingCode = null; // one-shot
          onTokenIssued?.call((m['id'] as String?) ?? '', use);
        }
        if (use == null) {
          ws.add(jsonEncode({'t': 'error', 'code': 'unauthorized'}));
          ws.close(4401, 'unauthorized');
          return;
        }
        authed = true;
        helloTimer.cancel();
        _clients.add(ws);
        ws.add(jsonEncode({
          't': 'welcome',
          'v': tvpVersion,
          'token': use,
          'tv': {'id': deviceId, 'name': deviceName},
          'state': _state,
        }));
        return;
      }

      if (m['t'] == 'cmd') {
        final id = m['id'];
        try {
          final res = await onCommand(
            (m['a'] as String?) ?? '',
            Map<String, dynamic>.from((m['p'] as Map?) ?? const {}),
          );
          ws.add(jsonEncode({'t': 'ack', 'id': id, 'ok': true, if (res != null) 'r': res}));
        } catch (e) {
          ws.add(jsonEncode({'t': 'ack', 'id': id, 'ok': false, 'err': '$e'}));
        }
      }
    }, onDone: () {
      helloTimer.cancel();
      _clients.remove(ws);
    }, onError: (_) {
      _clients.remove(ws);
    }, cancelOnError: true);
  }
}

// -------------------------------------------------------------- phone side

class TvpDevice {
  TvpDevice(this.host, this.port, this.id, this.name, this.pairing);
  final String host;
  final int port;
  final String id;
  final String name;
  final bool pairing;
  @override
  String toString() => '$name @ $host:$port${pairing ? ' (pairing)' : ''}';
}

/// UDP broadcast discovery. Returns whatever answered within [timeout].
Future<List<TvpDevice>> tvpDiscover({Duration timeout = const Duration(milliseconds: 1200)}) async {
  final found = <String, TvpDevice>{};
  final sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  sock.broadcastEnabled = true;
  sock.listen((e) {
    if (e != RawSocketEvent.read) return;
    final dg = sock.receive();
    if (dg == null) return;
    try {
      final m = jsonDecode(utf8.decode(dg.data)) as Map<String, dynamic>;
      if ((m['proto'] as String?)?.startsWith('itvt-tvp/') != true) return;
      found[m['id'] as String] = TvpDevice(
          dg.address.address, (m['port'] as num).toInt(), m['id'] as String,
          (m['name'] as String?) ?? 'TV', m['pairing'] == true);
    } catch (_) {}
  });
  final probe = utf8.encode(_discoverProbe);
  sock.send(probe, InternetAddress('255.255.255.255'), tvpDiscoveryPort);
  await Future<void>.delayed(const Duration(milliseconds: 300));
  sock.send(probe, InternetAddress('255.255.255.255'), tvpDiscoveryPort); // 1 retry
  await Future<void>.delayed(timeout);
  sock.close();
  return found.values.toList();
}

class TvpClient {
  TvpClient({
    required this.host,
    required this.deviceId,
    required this.deviceName,
    this.port = tvpPort,
    this.token,
    this.code,
  });

  final String host;
  final int port;
  final String deviceId;
  final String deviceName;

  /// Persist after the first successful connect (see [onToken]).
  String? token;
  String? code; // pairing code typed by the user, first time only
  void Function(String token)? onToken;

  final _events = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get events => _events.stream;

  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  WebSocket? _ws;
  bool _ready = false;
  bool _closed = false;
  int _seq = 0;
  Completer<void>? _firstReady;

  bool get connected => _ready;

  /// Starts the connection loop; completes on first `welcome` or throws on
  /// `unauthorized` / timeout.
  Future<void> connect({Duration timeout = const Duration(seconds: 6)}) {
    _firstReady = Completer<void>();
    unawaited(_run());
    return _firstReady!.future.timeout(timeout, onTimeout: () {
      _closed = true;
      _ws?.close();
      throw TimeoutException('TVP connect timed out');
    });
  }

  Future<void> close() async {
    _closed = true;
    await _ws?.close(1000, 'bye');
  }

  Future<void> _run() async {
    var delay = const Duration(milliseconds: 250);
    while (!_closed) {
      try {
        final ws = await WebSocket.connect('ws://$host:$port/tvp',
            protocols: [tvpSubprotocol]).timeout(const Duration(seconds: 3));
        ws.pingInterval = const Duration(seconds: 5);
        _ws = ws;
        ws.add(jsonEncode({
          't': 'hello',
          'v': tvpVersion,
          'id': deviceId,
          'name': deviceName,
          if (token != null) 'token': token else if (code != null) 'code': code,
        }));
        final done = Completer<void>();
        ws.listen(_onFrame,
            onDone: () {
              if (!done.isCompleted) done.complete();
            },
            onError: (_) {
              if (!done.isCompleted) done.complete();
            },
            cancelOnError: true);
        await done.future;
        if (ws.closeCode == 4401) {
          _closed = true;
          if (!(_firstReady?.isCompleted ?? true)) {
            _firstReady!.completeError(StateError('unauthorized (wrong code / token)'));
          }
        }
        if (_ready) delay = const Duration(milliseconds: 250);
      } catch (_) {}
      _ready = false;
      _ws = null;
      for (final c in _pending.values) {
        if (!c.isCompleted) c.completeError(StateError('disconnected'));
      }
      _pending.clear();
      if (_closed) break;
      await Future<void>.delayed(delay);
      delay = Duration(milliseconds: min(delay.inMilliseconds * 2, 5000));
    }
  }

  void _onFrame(dynamic raw) {
    Map<String, dynamic> m;
    try {
      m = jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (m['t']) {
      case 'welcome':
        token = m['token'] as String?;
        code = null;
        if (token != null) onToken?.call(token!);
        _ready = true;
        if (!(_firstReady?.isCompleted ?? true)) _firstReady!.complete();
        _events.add(m);
      case 'ack':
        final c = _pending.remove((m['id'] as num).toInt());
        if (c != null && !c.isCompleted) c.complete(m);
      case 'state':
        _events.add(m);
    }
  }

  /// Sends a command and waits for the TV's ack (default 2 s, like the old HTTP timeout).
  Future<Map<String, dynamic>> command(
    String action, {
    Map<String, dynamic>? params,
    Duration timeout = const Duration(seconds: 2),
  }) {
    final ws = _ws;
    if (!_ready || ws == null) return Future.error(StateError('not connected'));
    final id = ++_seq;
    final c = Completer<Map<String, dynamic>>();
    _pending[id] = c;
    ws.add(jsonEncode({'t': 'cmd', 'id': id, 'a': action, if (params != null) 'p': params}));
    return c.future.timeout(timeout, onTimeout: () {
      _pending.remove(id);
      throw TimeoutException('TVP command "$action" not acked');
    });
  }
}

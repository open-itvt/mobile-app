import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/services/tvp.dart';
import 'package:itvt_dev/tv/pairing/pairing_server.dart';
import 'package:itvt_dev/tv/pairing/tv_wake.dart';

/// Singleton manager to handle pairing and remote commands across the TV app.
class PairingManager {
  static final PairingManager _instance = PairingManager._internal();
  factory PairingManager() => _instance;
  PairingManager._internal();

  final PairingServer server = PairingServer();
  StreamSubscription? _controlSub;
  StreamSubscription? _pairingSub;
  TvpServer? _tvp;
  
  // Open players, newest last. A screen being closed is disposed after its
  // successor has started, so each one only ever removes its own entry.
  final _players = <Object, ({String title, void Function(String)? onCommand})>{};
  Function(String url, String name, String? claimId, Duration? startAt)? _onOpenUrl;
  GlobalKey<NavigatorState>? _navigatorKey;
  
  // Direct action registry for the currently focused widget
  VoidCallback? _activeOnTap;
  Object? _activeOwner;

  void startServer() {
    _controlSub?.cancel();
    _controlSub = server.controlStream.listen(_handleCommand);
    _startAfterWake();
    _startTvp();
  }

  /// A cast brought the app up: when the phone stops casting, the app goes away again.
  bool _openedByCast = false;
  Timer? _closeTimer;

  /// A cast that started the app, until the home screen can open it.
  Map<String, dynamic>? _wakeCast;

  Future<void> _takeScheduled() async {
    _wakeCast = await TvWake.takePending() ?? _wakeCast;
    _openWakeCast();
  }

  Future<void> _startAfterWake() async {
    TvWake.onPending(_takeScheduled);
    _wakeCast = await TvWake.takePending();
    // a scheduled programme also arrives this way, but nobody will "stop casting" it
    _openedByCast = _wakeCast != null && _wakeCast!['scheduled'] == null;
    // the phone must keep seeing a player while this one is still starting
    if (_wakeCast != null) server.setPlaybackState(true);
    await server.start();
    _openWakeCast();
  }

  void _openWakeCast() {
    final cast = _wakeCast;
    if (cast == null || _onOpenUrl == null) return;
    _wakeCast = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleCommand({'action': 'open_url', 'value': cast}));
    WidgetsBinding.instance.scheduleFrame();
  }

  /// WebSocket channel + discovery for updated phones; HTTP stays for old ones.
  Future<void> _startTvp() async {
    final tvp = TvpServer(
      deviceName: 'iTVT TV',
      deviceId: Platform.localHostname,
      isValidToken: (token) => token == server.sessionToken,
      onCommand: (action, params) {
        _handleCommand({'action': action, 'value': params});
        return null;
      },
    );
    _tvp = tvp;
    _pairingSub?.cancel();
    _pairingSub = server.pairingStream.listen((_) => tvp.disconnectAll());
    try {
      await tvp.start();
    } catch (e) {
      debugPrint('TVP server not started: $e');
    }
  }

  void stopServer() {
    _controlSub?.cancel();
    _pairingSub?.cancel();
    _tvp?.stop();
    server.stop();
  }

  /// The programme the TV switched on for, until its channel plays.
  Map<String, dynamic>? _announcement;
  Timer? _announceTimer;
  bool _announcing = false;

  void _announceWhenPlaying(Map<String, dynamic>? scheduled) {
    _announceTimer?.cancel();
    _announcement = scheduled;
    // the web player does not report its first picture
    if (scheduled != null) _announceTimer = Timer(const Duration(seconds: 25), videoStarted);
  }

  /// A player shows its first picture.
  void videoStarted() {
    final scheduled = _announcement;
    final context = _navigatorKey?.currentContext;
    if (scheduled == null || context == null) return;
    _announcement = null;
    _announceTimer?.cancel();
    _announcing = true;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C1E),
        title: Text(t(ctx, 'scheduled_title'), style: const TextStyle(color: Colors.white)),
        content: Text(
          '${t(ctx, 'scheduled_program')}: ${scheduled['program']}\n'
          '${t(ctx, 'scheduled_time')}: ${scheduled['time']}',
          style: const TextStyle(color: Colors.white70, fontSize: 16, height: 1.6),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK', style: TextStyle(color: Color(0xFF0A84FF), fontSize: 16)),
          ),
        ],
      ),
    ).whenComplete(() => _announcing = false);
  }

  void setNavigatorKey(GlobalKey<NavigatorState> key) {
    _navigatorKey = key;
  }


  void updatePlaybackState(bool active, {String? title}) {
    server.setPlaybackState(active, title: title);
    _tvp?.pushState({'playerActive': active, 'title': title});
  }

  void updatePlaying(bool playing) => server.setPlaying(playing);

  void updatePosition(Duration position) {
    // zero is what a video reports before it has loaded
    if (position.inSeconds > 0) server.setPosition(position.inSeconds);
  }

  /// A player is on screen. [onCommand] receives play, pause, stop, seek_f, seek_b.
  void claimPlayer(Object owner, String title, [void Function(String)? onCommand]) {
    if (!_players.containsKey(owner)) {
      updatePlaying(true);
      server.setPosition(null);
    }
    _players[owner] = (title: title, onCommand: onCommand);
    updatePlaybackState(true, title: title);
  }

  void releasePlayer(Object owner) {
    if (_players.remove(owner) == null) return;
    // the viewer left the video and stays in the app: it is theirs now
    if (_players.isEmpty) _openedByCast = false;
    updatePlaybackState(_players.isNotEmpty, title: _players.isEmpty ? null : _players.values.last.title);
  }

  void registerActiveAction(Object owner, VoidCallback? onTap) {
    _activeOwner = owner;
    _activeOnTap = onTap;
  }

  void unregisterActiveAction(Object owner) {
    if (_activeOwner != owner) return;
    _activeOwner = null;
    _activeOnTap = null;
  }

  bool Function(String action)? _screenHandler;

  /// The open screen (the player) takes the remote's buttons. Returns a function that gives them back.
  VoidCallback bindScreen(bool Function(String action) handler) {
    _screenHandler = handler;
    return () {
      if (_screenHandler == handler) _screenHandler = null;
    };
  }

  void setOpenUrlHandler(Function(String url, String name, String? claimId, Duration? startAt) handler) {
    _onOpenUrl = handler;
    _openWakeCast();
  }

  void _handleCommand(Map<String, dynamic> cmd) {
    var action = cmd['action'] as String;
    debugPrint('PairingManager: Executing command: $action');

    if (action == 'stop' && _openedByCast) {
      _openedByCast = false;
      // the player goes first: closing the app under a running video crashes it
      _navigatorKey?.currentState?.popUntil((r) => r.isFirst);
      _closeTimer = Timer(const Duration(milliseconds: 1500), TvWake.close);
      return;
    }

    // the open player gets the buttons first (it seeks faster while one is held),
    // unless the "switched on as scheduled" dialog is over it
    if (action != 'open_url' && !_announcing && (_screenHandler?.call(action) ?? false)) return;
    // elsewhere a held button is just the button pressed again
    action = action.replaceAll('_hold', '');

    // Media controls
    if (['play', 'pause', 'stop', 'seek_f', 'seek_b'].contains(action)) {
      _players.values.map((p) => p.onCommand).nonNulls.lastOrNull?.call(action);
      return;
    }

    // App Control: Open URL
    if (action == 'open_url') {
      _closeTimer?.cancel(); // cast again while closing
      final data = cmd['value'] as Map<String, dynamic>;
      final scheduled = data['scheduled'] != null;
      if (scheduled) _openedByCast = false;
      TvWake.bringToFront().then((wasHidden) {
        if (wasHidden && !scheduled) _openedByCast = true;
      });
      final url = data['url'] as String;
      final name = data['name'] as String;
      final seconds = (data['position'] as num?)?.toInt() ?? 0;
      _announceWhenPlaying(data['scheduled'] as Map<String, dynamic>?);
      _onOpenUrl?.call(url, name, data['claimId'] as String?, seconds > 0 ? Duration(seconds: seconds) : null);
      return;
    }

    // Navigation controls using FocusManager (always reliable)
    switch (action) {
      case 'up': FocusManager.instance.primaryFocus?.focusInDirection(TraversalDirection.up); return;
      case 'down': FocusManager.instance.primaryFocus?.focusInDirection(TraversalDirection.down); return;
      case 'left': FocusManager.instance.primaryFocus?.focusInDirection(TraversalDirection.left); return;
      case 'right': FocusManager.instance.primaryFocus?.focusInDirection(TraversalDirection.right); return;
    }

    // Direct Action: SELECT / OK
    if (action == 'select') {
      if (_activeOnTap != null) {
        debugPrint('PairingManager: Calling active onTap callback');
        _activeOnTap!.call();
        return;
      }
      // an ordinary button (e.g. in a dialog): activate it directly
      final focused = FocusManager.instance.primaryFocus?.context;
      if (focused != null && Actions.maybeFind<ActivateIntent>(focused) != null) {
        Actions.invoke(focused, const ActivateIntent());
        return;
      }
      // one key only: a second one would press whatever gets the focus after the first
      _simulateKey(LogicalKeyboardKey.select, PhysicalKeyboardKey.select);
      return;
    }

    // Direct Action: BACK
    if (action == 'back') {
      debugPrint('PairingManager: Back action');
      _navigatorKey?.currentState?.maybePop();
      return;
    }
  }

  void _simulateKey(LogicalKeyboardKey lKey, PhysicalKeyboardKey pKey) {
    final time = Duration(milliseconds: DateTime.now().millisecondsSinceEpoch % 100000000);
    
    // Key Down
    ServicesBinding.instance.keyEventManager.handleKeyData(ui.KeyData(
      type: ui.KeyEventType.down,
      physical: pKey.usbHidUsage,
      logical: lKey.keyId,
      timeStamp: time,
      character: null,
      synthesized: true,
    ));

    // Key Up after short delay
    Future.delayed(const Duration(milliseconds: 60), () {
      ServicesBinding.instance.keyEventManager.handleKeyData(ui.KeyData(
        type: ui.KeyEventType.up,
        physical: pKey.usbHidUsage,
        logical: lKey.keyId,
        timeStamp: time + const Duration(milliseconds: 60),
        character: null,
        synthesized: true,
      ));
    });
  }
}

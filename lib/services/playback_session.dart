/// Every player on screen registers here. It keeps two promises:
///  * nothing is heard unless the app is on screen (picture-in-picture counts as on screen);
///  * on the phone the current player has the system media controls and picture-in-picture.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Phone setting: leaving the app while something plays shrinks it to picture-in-picture.
const autoPipPref = 'itv.player.autoPip';

class PlaybackHandle {
  PlaybackHandle._(this._session, this.title, this.live, this._play, this._pause, this._step);

  final PlaybackSession _session;
  final VoidCallback _play;
  final VoidCallback _pause;

  /// -1 / +1: previous or next channel (live), 10 s back or forward (a film).
  final void Function(int direction)? _step;
  final bool live;
  String title;
  bool playing = false;
  bool _casting = false;
  bool _resumeOnShow = false;
  StreamSubscription<bool>? _sub;

  /// Ask before starting by itself (open, reconnect). Off screen the answer is no,
  /// and the player is started when the app comes back.
  bool mayStart() {
    if (!_session.hidden) return true;
    _resumeOnShow = true;
    return false;
  }

  void setPlaying(bool value) {
    if (value == playing) return;
    playing = value;
    if (value && _session.hidden) {
      _resumeOnShow = true;
      _pause();
    }
    _session._push();
  }

  void setTitle(String value) {
    title = value;
    _session._push();
  }

  /// While the picture is on another device the phone offers no controls and no PiP.
  set casting(bool value) {
    if (value == _casting) return;
    _casting = value;
    _session._push();
  }

  void release() {
    _sub?.cancel();
    _session._handles.remove(this);
    _session._push();
  }
}

class PlaybackSession with WidgetsBindingObserver {
  PlaybackSession._() {
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler(_onNative);
  }

  static final PlaybackSession instance = PlaybackSession._();

  static const _channel = MethodChannel('itvt/pip');

  /// True while the app is shrunk to the picture-in-picture window.
  final ValueNotifier<bool> inPip = ValueNotifier(false);

  final List<PlaybackHandle> _handles = [];
  bool _autoPip = true;
  Map<String, Object>? _sent;

  bool get hidden {
    final s = WidgetsBinding.instance.lifecycleState;
    return s == AppLifecycleState.hidden || s == AppLifecycleState.paused || s == AppLifecycleState.detached;
  }

  PlaybackHandle attach({
    required String title,
    required bool live,
    required VoidCallback play,
    required VoidCallback pause,
    void Function(int direction)? step,
  }) {
    final h = PlaybackHandle._(this, title, live, play, pause, step);
    _handles.add(h);
    SharedPreferences.getInstance().then((p) {
      _autoPip = p.getBool(autoPipPref) ?? true;
      _push();
    });
    return h;
  }

  /// An mpv player: its own "playing" stream is followed.
  PlaybackHandle attachPlayer(Player player,
      {required String title, required bool live, void Function(int direction)? step}) {
    final h = attach(title: title, live: live, play: player.play, pause: player.pause, step: step);
    h._sub = player.stream.playing.listen(h.setPlaying);
    return h;
  }

  void setAutoPip(bool on) {
    _autoPip = on;
    _push();
  }

  void enterPip() => _invoke('enterPip');

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    for (final h in _handles) {
      if (hidden) {
        if (h.playing) h._pause();
      } else if (state == AppLifecycleState.resumed && h._resumeOnShow) {
        h._resumeOnShow = false;
        h._play();
      }
    }
  }

  Future<void> _onNative(MethodCall call) async {
    if (call.method == 'onPipModeChanged') {
      inPip.value = call.arguments == true;
      return;
    }
    if (call.method != 'onMediaAction' || _handles.isEmpty) return;
    final h = _handles.last;
    switch (call.arguments) {
      case 'play':
        h._play();
      case 'pause':
        h._pause();
      case 'prev':
        h._step?.call(-1);
      case 'next':
        h._step?.call(1);
    }
  }

  void _push() {
    final h = _handles.isEmpty ? null : _handles.last;
    final state = <String, Object>{
      'active': h != null && !h._casting,
      'playing': h?.playing ?? false,
      'title': h?.title ?? '',
      'live': h?.live ?? false,
      'step': h?._step != null,
      'autoPip': _autoPip,
    };
    if (mapEquals(state, _sent)) return;
    _sent = state;
    _invoke('session', state);
  }

  // only the phone app implements this
  void _invoke(String method, [Object? args]) {
    _channel.invokeMethod<void>(method, args).catchError((Object _) {});
  }
}

/// The same promises for the web players: what a page plays is stopped off screen,
/// and the system controls / PiP work on its <video>.
library;

import 'dart:async';

import 'package:webview_flutter/webview_flutter.dart';

import '../services/playback_session.dart';

class WebPlayback {
  WebPlayback(this._web, {required String title, required bool live}) {
    _handle = PlaybackSession.instance.attach(
      title: title,
      live: live,
      play: () => _run("v.play()"),
      pause: () => _run("v.pause()"),
      step: live ? null : (d) => _run("v.currentTime+=${d * 10}"),
    );
    // pages start by themselves, also when they finish loading off screen
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  final WebViewController _web;
  late final PlaybackHandle _handle;
  late final Timer _timer;

  void _run(String onVideo) {
    _web.runJavaScript("document.querySelectorAll('video,audio').forEach(v=>{$onVideo})").catchError((Object _) {});
  }

  Future<void> _tick() async {
    if (PlaybackSession.instance.hidden) _run("v.pause()");
    try {
      final r = await _web.runJavaScriptReturningResult(
          "Array.from(document.querySelectorAll('video,audio')).some(v=>!v.paused)");
      if (_timer.isActive) _handle.setPlaying(r.toString() == 'true');
    } catch (_) {}
  }

  void dispose() {
    _timer.cancel();
    _run("v.pause()");
    _handle.release();
  }
}

import 'dart:async';

import 'package:media_kit/media_kit.dart';

/// A live stream can stop without any error (the switcher dropped, the playlist no
/// longer grows) and mpv then waits for ever. If it has not moved for 6 s although
/// it is meant to play, [reopen] is called, again and again until it comes back.
/// A stream paused by the user is left alone until they press play.
class LiveWatchdog {
  LiveWatchdog(this.player, {required bool Function() isLive, required void Function() reopen}) {
    _playing = player.stream.playing.listen((playing) {
      _pauseCheck?.cancel();
      if (playing) {
        pausedByUser = false;
      } else {
        // the end of a stream also reports "paused", a moment before "completed"
        _pauseCheck = Timer(const Duration(milliseconds: 500), () {
          if (!player.state.completed && !player.state.playing) pausedByUser = true;
        });
      }
    });
    var last = Duration.zero;
    var stillTicks = 0;
    _tick = Timer.periodic(const Duration(seconds: 2), (_) {
      final state = player.state;
      final moved = state.position != last;
      last = state.position;
      final meantToPlay = !pausedByUser && (state.playing || state.completed);
      stillTicks = !moved && meantToPlay && isLive() ? stillTicks + 1 : 0;
      if (stillTicks < 3) return;
      stillTicks = -2; // a fresh connection gets 4 s more before the next try
      reopen();
    });
  }

  final Player player;
  bool pausedByUser = false;
  late final StreamSubscription<bool> _playing;
  late final Timer _tick;
  Timer? _pauseCheck;

  void cancel() {
    _playing.cancel();
    _tick.cancel();
    _pauseCheck?.cancel();
  }
}

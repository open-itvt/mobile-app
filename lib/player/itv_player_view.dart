import 'dart:async';

import 'package:flutter/material.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'itv_player_controller.dart';
import 'itv_settings_panel.dart';
import 'itv_theme.dart';

/// Native player UI modelled on the web player: top bar (NA ŻYWO · channel · quality tag),
/// seek bar with a dark fill + white thumb and a NA ŻYWO / OGLĄDAJ NA ŻYWO button, a control row
/// (play · −10 · +10 · volume · latency · CC · settings · PiP · Cast · fullscreen), auto-hide after 3 s,
/// double-tap ±10 s, stats overlay and the same settings menu.
///
/// Wiring (phone): pass [onPip]/[onCast] from the existing cast/PiP code, [onFullscreen] from
/// [ItvFullscreen]. Wiring (TV): `isTv: true` (controls stay reachable with the D-pad:
/// OK = play/pause, ←/→ = ±10 s, ↑ = settings menu, ↓ = channel list, back closes the menu first).
class ItvPlayerView extends StatefulWidget {
  final ItvPlayerController ctrl;
  final VideoController video;
  final String title;
  final String? subtitle; // current programme
  final ItvTheme theme;
  final bool isTv;
  final bool isFullscreen;
  /// true = live channel (NA ŻYWO, latency, DVR); false = VOD file (position / duration).
  final bool live;
  /// The host draws its own spinner (with a label), so this one stays away.
  final bool busy;
  final List<ItvExtraRow> extraRows;
  final VoidCallback? onPip;
  final VoidCallback? onCast;
  final VoidCallback? onFullscreen;
  final VoidCallback? onBack;
  final VoidCallback? onChannels;
  /// TV: next (+1) / previous (-1) channel for the CH+ / CH- keys.
  final ValueChanged<int>? onChannelStep;
  /// TV: connects the phone remote. Gets the handler, returns a function that disconnects it.
  final VoidCallback Function(bool Function(String action) handler)? bindRemote;
  /// Lets the host's own PopScope know that "back" belongs to the open menu.
  final ValueChanged<bool>? onMenuChanged;

  const ItvPlayerView({
    super.key,
    required this.ctrl,
    required this.video,
    required this.title,
    this.subtitle,
    this.theme = ItvTheme.blue,
    this.isTv = false,
    this.isFullscreen = false,
    this.live = true,
    this.busy = false,
    this.extraRows = const [],
    this.onPip,
    this.onCast,
    this.onFullscreen,
    this.onBack,
    this.onChannels,
    this.onChannelStep,
    this.bindRemote,
    this.onMenuChanged,
  });

  @override
  State<ItvPlayerView> createState() => _ItvPlayerViewState();
}

class _ItvPlayerViewState extends State<ItvPlayerView> {
  bool show = true;
  bool menuOpen = false;
  Timer? _hide;
  String? _hud; // "−10 s" / "+10 s"
  Timer? _hudT;
  int _hudSeconds = 0;
  DateTime _holdStart = DateTime(0);
  DateTime _lastStep = DateTime(0);
  final _rootFocus = FocusNode(debugLabel: 'itv-player');
  final _menuFocus = FocusScopeNode(debugLabel: 'itv-menu');
  VoidCallback? _unbindRemote;

  void _setMenu(bool open) {
    setState(() => menuOpen = open);
    widget.onMenuChanged?.call(open);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!open) {
        _rootFocus.requestFocus();
        _poke();
      } else if (widget.isTv) {
        _menuFocus.requestFocus(); // the panel then selects its first entry
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _unbindRemote = widget.bindRemote?.call(_onRemote);
    _poke();
  }

  @override
  void dispose() {
    _unbindRemote?.call();
    _hide?.cancel();
    _hudT?.cancel();
    _rootFocus.dispose();
    _menuFocus.dispose();
    super.dispose();
  }

  void _poke() {
    setState(() => show = true);
    _hide?.cancel();
    _hide = Timer(Duration(seconds: widget.isTv ? 5 : 3), () {
      if (mounted && widget.ctrl.playing && !menuOpen) setState(() => show = false);
    });
  }

  /// First press of a seek button: 10 s.
  void _press(int direction) {
    _holdStart = _lastStep = DateTime.now();
    _seek(10 * direction);
  }

  /// The button is still held: the longer, the bigger the jumps.
  void _hold(int direction) {
    final now = DateTime.now();
    final pause = now.difference(_lastStep);
    // key repeats arrive many times a second; jump at a steady pace
    if (pause < const Duration(milliseconds: 250)) return;
    // over a slow network the phone remote's repeats can be more than a second apart
    if (pause > const Duration(milliseconds: 1700)) _holdStart = now;
    _lastStep = now;
    final held = now.difference(_holdStart).inMilliseconds;
    final step = held < 1000 ? 10 : held < 2500 ? 30 : held < 4500 ? 60 : 120;
    _seek(step * direction);
  }

  void _seek(int s) {
    widget.ctrl.seekBy(Duration(seconds: s));
    // the label counts the whole jump while it is still on screen
    _hudSeconds = _hud != null && _hudSeconds.sign == s.sign ? _hudSeconds + s : s;
    final total = _hudSeconds.abs();
    final amount = total < 60 ? '$total s' : '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')} min';
    setState(() => _hud = '${s < 0 ? '−' : '+'}$amount');
    _hudT?.cancel();
    _hudT = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _hud = null);
    });
    _poke();
  }

  /// Buttons of the phone remote do the same as the keys of the TV remote.
  bool _onRemote(String action) {
    // a dialog (channel list) is on top: let the normal focus navigation handle it
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    if (menuOpen) {
      final focused = FocusManager.instance.primaryFocus;
      switch (action.replaceAll('_hold', '')) {
        case 'up':
          focused?.previousFocus();
        case 'down':
          focused?.nextFocus();
        case 'select':
          final target = focused?.context;
          if (target != null) Actions.maybeInvoke(target, const ActivateIntent());
        case 'back' || 'left':
          _setMenu(false);
        default:
          return false;
      }
      return true;
    }
    switch (action) {
      case 'select':
        widget.ctrl.togglePlay();
      case 'left' || 'seek_b':
        _press(-1);
      case 'right' || 'seek_f':
        _press(1);
      case 'left_hold' || 'seek_b_hold':
        _hold(-1);
      case 'right_hold' || 'seek_f_hold':
        _hold(1);
      case 'up':
        _setMenu(true);
      case 'down':
        widget.onChannels?.call();
      default:
        return false; // 'back' leaves the player the usual way
    }
    _poke();
    return true;
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final k = e.logicalKey;
    final seekBack = k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.mediaRewind;
    final seekForward = k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.mediaFastForward;
    // holding left/right keeps seeking; everything else reacts once per press
    if (e is! KeyDownEvent && !(e is KeyRepeatEvent && widget.isTv && !menuOpen && (seekBack || seekForward))) {
      return KeyEventResult.ignored;
    }
    if (menuOpen) {
      if (k == LogicalKeyboardKey.goBack || k == LogicalKeyboardKey.escape) {
        _setMenu(false);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored; // D-pad moves focus inside the menu
    }
    if (!widget.isTv) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.mediaPlayPause) {
      widget.ctrl.togglePlay();
    } else if (k == LogicalKeyboardKey.mediaPlay) {
      widget.ctrl.player.play();
    } else if (k == LogicalKeyboardKey.mediaPause || k == LogicalKeyboardKey.mediaStop) {
      widget.ctrl.player.pause();
    } else if (k == LogicalKeyboardKey.channelUp && widget.onChannelStep != null) {
      widget.onChannelStep!(1);
    } else if (k == LogicalKeyboardKey.channelDown && widget.onChannelStep != null) {
      widget.onChannelStep!(-1);
    } else if (seekBack || seekForward) {
      final direction = seekBack ? -1 : 1;
      e is KeyRepeatEvent ? _hold(direction) : _press(direction);
    } else if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.contextMenu) {
      _setMenu(true);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      widget.onChannels?.call();
    } else {
      return KeyEventResult.ignored;
    }
    _poke();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !menuOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && menuOpen) _setMenu(false);
      },
      child: Focus(
      focusNode: _rootFocus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: LayoutBuilder(builder: (context, box) {
        final compact = box.maxWidth < 560;
        return ListenableBuilder(
          listenable: widget.ctrl,
          builder: (context, _) {
            final visible = show || !widget.ctrl.playing || menuOpen;
            return Stack(fit: StackFit.expand, children: [
              ColoredBox(color: Colors.black, child: Video(controller: widget.video, controls: NoVideoControls)),
              // tap surface: tap toggles controls, double-tap on the sides seeks ±10 s
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => menuOpen ? _setMenu(false) : (show ? setState(() => show = false) : _poke()),
                onDoubleTapDown: (d) {
                  final x = d.localPosition.dx / box.maxWidth;
                  if (x < 0.35) {
                    _seek(-10);
                  } else if (x > 0.65) {
                    _seek(10);
                  } else {
                    widget.ctrl.togglePlay();
                  }
                },
                onDoubleTap: () {},
              ),
              if (widget.ctrl.buffering && !widget.busy) const Center(child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white)),
              if (_hud != null) Center(child: _pill(_hud!)),
              if (widget.ctrl.statsVisible) Positioned(top: 64, left: 14, child: _stats()),
              AnimatedOpacity(
                opacity: visible ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: IgnorePointer(ignoring: !visible, child: _chrome(compact)),
              ),
              if (menuOpen)
                Positioned(
                  right: compact ? 0 : 14,
                  top: compact ? 0 : null,
                  bottom: compact ? 0 : 96,
                  width: compact ? (box.maxWidth < 340 ? box.maxWidth : 340) : 320,
                  child: FocusScope(
                    node: _menuFocus,
                    child: ItvSettingsPanel(
                      tv: widget.isTv,
                      ctrl: widget.ctrl,
                      theme: widget.theme,
                      extraRows: [
                        for (final e in widget.extraRows)
                          ItvExtraRow(e.label, e.value, () {
                            _setMenu(false);
                            e.onTap();
                          }),
                      ],
                      onClose: () => _setMenu(false),
                    ),
                  ),
                ),
            ]);
          },
        );
      }),
      ),
    );
  }

  Widget _pill(String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(999)),
        child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)),
      );

  String _s(String key) => t(context, key);

  Widget _stats() {
    final c = widget.ctrl;
    Widget r(String k, String v) => Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(k, style: const TextStyle(color: ItvTheme.muted, fontSize: 12)),
          Text(v, style: const TextStyle(fontSize: 12)),
        ]);
    return Container(
      width: 250,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xE60A0B0E),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ItvTheme.line),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Align(alignment: Alignment.centerLeft, child: Text(_s('statistics'), style: TextStyle(color: widget.theme.accentText, fontWeight: FontWeight.w700, fontSize: 12))),
        r(_s('quality'), c.activeHeight != null ? '${c.activeHeight}p' : '—'),
        r(_s('bandwidth'), '${c.bandwidthMbps.toStringAsFixed(1)} Mb/s'),
        r(_s('live_delay'), '${c.latencySeconds.toStringAsFixed(1)} s'),
        r(_s('mode'), c.lowLatency ? _s('mode_low_latency') : _s('mode_standard')),
      ]),
    );
  }

  Widget _icon(IconData i, String tip, VoidCallback? onTap, {bool active = false, double size = 24}) => SizedBox(
        width: 44,
        height: 44,
        child: IconButton(
          tooltip: tip,
          onPressed: onTap,
          iconSize: size,
          icon: Icon(i),
          style: IconButton.styleFrom(
            foregroundColor: Colors.white,
            backgroundColor: active ? widget.theme.accentSoft : Colors.transparent,
            side: active ? BorderSide(color: widget.theme.accent) : BorderSide.none,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      );

  Widget _chrome(bool compact) {
    final c = widget.ctrl;
    final qualityTag = '${c.quality == QualityPref.auto ? 'AUTO${c.activeHeight != null ? ' · ' : ''}' : ''}'
        '${c.quality == QualityPref.auto ? (c.activeHeight != null ? '${c.activeHeight}p' : '') : '${c.quality.height}p'}';
    String fmt(Duration d) {
      String two(int n) => n.toString().padLeft(2, '0');
      return '${d.inHours > 0 ? '${d.inHours}:' : ''}${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
    }

    final timeLabel = !widget.live
        ? '${fmt(c.position)} / ${fmt(c.duration)}'
        : c.isLive
        ? '${_s('delay')} ${c.latencySeconds.toStringAsFixed(1)} s'
        : '−${(c.behindSeconds ~/ 60)}:${(c.behindSeconds.toInt() % 60).toString().padLeft(2, '0')} ${_s('behind_live')}';
    final maxMs = c.duration.inMilliseconds.toDouble();
    final posMs = c.position.inMilliseconds.toDouble().clamp(0, maxMs <= 0 ? 1 : maxMs).toDouble();
    // szary pasek „załadowano” (tylko VOD; na żywo zakres jest ruchomy)
    final bufMs = widget.live ? null : c.buffered.inMilliseconds.toDouble().clamp(posMs, maxMs <= 0 ? 1 : maxMs).toDouble();

    return Stack(children: [
      // top bar
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          // on the phone a solid 75% black, so the buttons stand out from a bright picture
          decoration: widget.isTv
              ? const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xB0000000), Color(0x00000000)]))
              : const BoxDecoration(color: Color(0xBF000000)),
          child: SafeArea(
            bottom: false,
            child: Row(children: [
              if (widget.onBack != null) _icon(Icons.arrow_back, _s('back'), widget.onBack),
              // the small player has no room for it, and the live button below says the same
              if (widget.live && !compact) ...[_liveBadge(c.isLive), const SizedBox(width: 10)],
              if (compact) const SizedBox(width: 4),
              Expanded(
                child: Row(children: [
                  Flexible(child: Text(widget.title, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: .7))),
                  if (!compact && widget.subtitle != null) ...[
                    const SizedBox(width: 10),
                    Flexible(child: Text(widget.subtitle!, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, color: Color(0xFFD1D5DB)))),
                  ],
                ]),
              ),
              if (compact && widget.onPip != null) _icon(Icons.picture_in_picture_alt_outlined, _s('pip'), widget.onPip, size: 20),
              if (widget.onCast != null) _icon(Icons.cast, _s('cast'), widget.onCast, size: 22),
              if ((widget.live || c.qualities.length > 1) && qualityTag.isNotEmpty) ...[const SizedBox(width: 6), _tag(qualityTag)],
            ]),
          ),
        ),
      ),
      // bottom controls
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 36, 14, 4),
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xD0000000)])),
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Expanded(
                  child: SliderTheme(
                    data: SliderThemeData(
                      trackHeight: 4,
                      activeTrackColor: widget.theme.accentStrong, // darker fill, like the web seek bar
                      inactiveTrackColor: ItvTheme.trackInactive,
                      secondaryActiveTrackColor: const Color(0x57FFFFFF), // buffered range, ~34% white like the web bar
                      thumbColor: Colors.white, // white thumb
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0, pressedElevation: 0),
                      overlayColor: const Color(0x4DFFFFFF),
                      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                      trackShape: const RoundedRectSliderTrackShape(),
                    ),
                    child: Slider(
                      min: 0,
                      max: maxMs <= 0 ? 1 : maxMs,
                      value: posMs,
                      secondaryTrackValue: bufMs,
                      onChanged: maxMs <= 1000 ? null : (v) => c.seekTo(Duration(milliseconds: v.round())),
                    ),
                  ),
                ),
                if (widget.live) ...[const SizedBox(width: 8), _liveButton(c)],
              ]),
              if (widget.isTv)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: _keyHint(_s(widget.onChannels != null ? 'remote_hint_live' : 'remote_hint_vod')),
                ),
              Row(children: [
                _icon(c.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, c.playing ? _s('pause') : _s('play'), c.togglePlay, size: 28),
                _icon(Icons.replay_10, _s('rewind_10'), () => _seek(-10), size: 26),
                _icon(Icons.forward_10, _s('forward_10'), () => _seek(10), size: 26),
                if (!widget.isTv) _icon(c.muted ? Icons.volume_off : Icons.volume_up, c.muted ? _s('unmute') : _s('mute'), c.toggleMute, size: 22),
                if (!compact && !widget.isTv)
                  SizedBox(
                    width: 90,
                    child: SliderTheme(
                      data: SliderThemeData(
                        trackHeight: 4,
                        activeTrackColor: widget.theme.accentStrong,
                        inactiveTrackColor: ItvTheme.trackInactive,
                        thumbColor: Colors.white,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0),
                        overlayShape: SliderComponentShape.noOverlay,
                      ),
                      child: Slider(value: c.muted ? 0 : c.volume, onChanged: c.setVolume),
                    ),
                  ),
                if (!compact)
                  Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Text(timeLabel, style: const TextStyle(fontSize: 13, color: ItvTheme.dim)),
                  ),
                const Spacer(),
                _cc(c),
                _icon(Icons.settings_outlined, _s('settings'), () => _setMenu(!menuOpen), active: menuOpen, size: 22),
                if (!compact && widget.onPip != null) _icon(Icons.picture_in_picture_alt_outlined, _s('pip'), widget.onPip, size: 22),
                if (widget.onFullscreen != null)
                  _icon(widget.isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen, widget.isFullscreen ? _s('exit_fullscreen') : _s('fullscreen'), widget.onFullscreen, size: 26),
              ]),
            ]),
          ),
        ),
      ),
    ]);
  }

  static const _arrows = {
    '◀': Icons.arrow_left,
    '▶': Icons.arrow_right,
    '▲': Icons.arrow_drop_up,
    '▼': Icons.arrow_drop_down,
  };

  /// The hint with real icons in place of the arrows (Android draws ◀ ▶ as colour emoji).
  Widget _keyHint(String text) => Text.rich(
        TextSpan(children: [
          for (final part in text.split(RegExp('(?=[◀▶▲▼])|(?<=[◀▶▲▼])')))
            _arrows.containsKey(part)
                ? WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Icon(_arrows[part], size: 20, color: ItvTheme.dim),
                  )
                : TextSpan(text: part),
        ]),
        style: const TextStyle(fontSize: 12, color: ItvTheme.dim),
      );

  Widget _liveBadge(bool live) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: live ? widget.theme.accentStrong : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: live ? null : Border.all(color: Colors.white54),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 7, height: 7, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(_s('live_badge'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .7)),
        ]),
      );

  Widget _liveButton(ItvPlayerController c) => SizedBox(
        height: 28,
        child: OutlinedButton(
          onPressed: c.goLive,
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            backgroundColor: c.isLive ? widget.theme.accentStrong : Colors.transparent,
            side: BorderSide(color: c.isLive ? widget.theme.accentStrong : Colors.white54),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          ),
          child: Text(c.isLive ? _s('live_badge') : _s('watch_live'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .6)),
        ),
      );

  Widget _tag(String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(6)),
        child: Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      );

  Widget _cc(ItvPlayerController c) => Opacity(
        opacity: c.hasSubtitles ? 1 : 0.4,
        child: SizedBox(
          height: 40,
          child: TextButton(
            onPressed: c.hasSubtitles
                ? () => c.subtitlesOn ? c.setSubtitle(null) : c.setSubtitle(c.subtitleTracks.first)
                : null,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              minimumSize: const Size(44, 40),
              backgroundColor: c.subtitlesOn ? widget.theme.accentSoft : Colors.transparent,
              side: BorderSide(color: c.subtitlesOn ? widget.theme.accent : Colors.transparent),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('CC', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          ),
        ),
      );
}

/// Real fullscreen for phones: landscape only + immersive system UI (the web player does the same).
class ItvFullscreen {
  static const _channel = MethodChannel('itvt/orientation');
  static int _players = 0;
  static bool _openedUpright = false;

  /// A player page opens: remember how the app was held, then go fullscreen.
  static Future<void> open() {
    if (_players++ == 0) {
      final size = WidgetsBinding.instance.platformDispatcher.views.first.physicalSize;
      _openedUpright = size.height >= size.width;
    }
    return enter();
  }

  /// The player page closes: an app that was upright stays upright, even with the phone still held sideways.
  static Future<void> close() async {
    if (--_players > 0 || !_openedUpright) return exit();
    await portrait();
    try {
      // gives rotation back to the system once the phone is upright again
      await _channel.invokeMethod('releaseWhenUpright');
    } on MissingPluginException {
      await exit();
    }
  }

  static Future<void> enter() async {
    try {
      await _channel.invokeMethod('cancel');
    } on MissingPluginException {
      // no native part (TV build)
    }
    await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  static Future<void> portrait() async {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  static Future<void> exit() async {
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }
}

import 'package:flutter/material.dart';
import 'package:itvt_dev/config/locale.dart';

import 'itv_player_controller.dart';
import 'itv_theme.dart';

enum SettingsView { main, quality, captions, audio }

/// Host-supplied row appended to the main menu (e.g. "Odtwarzacz: Auto / Natywny / Web").
class ItvExtraRow {
  final String label;
  final String value;
  final VoidCallback onTap;
  const ItvExtraRow(this.label, this.value, this.onTap);
}

/// Settings menu with the same rows and sub-menus as the web player
/// (Jakość · Napisy · Ścieżka dźwiękowa · Niskie opóźnienie · Oszczędzanie danych · Statystyki).
/// Selected rows get the accent border + soft accent background.
class ItvSettingsPanel extends StatefulWidget {
  final ItvPlayerController ctrl;
  final ItvTheme theme;
  final VoidCallback onClose;
  final List<ItvExtraRow> extraRows;
  const ItvSettingsPanel({
    super.key,
    required this.ctrl,
    required this.theme,
    required this.onClose,
    this.extraRows = const [],
    this.tv = false,
  });

  /// Remote control: select the first entry and frame the selected one.
  final bool tv;

  @override
  State<ItvSettingsPanel> createState() => _ItvSettingsPanelState();
}

class _ItvSettingsPanelState extends State<ItvSettingsPanel> {
  SettingsView view = SettingsView.main;
  final _list = FocusNode(debugLabel: 'itv-settings-list');
  SettingsView? _focusedView;

  /// For the remote: opening the menu or a submenu selects its first entry.
  void _focusFirstRow() {
    if (!widget.tv || _focusedView == view) return;
    _focusedView = view;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _list.traversalDescendants.firstOrNull?.requestFocus();
    });
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  static const _titles = {
    SettingsView.main: 'player_settings',
    SettingsView.quality: 'quality_title',
    SettingsView.captions: 'subtitles_title',
    SettingsView.audio: 'audio_title',
  };

  String _s(String key) => t(context, key);

  @override
  Widget build(BuildContext context) {
    _focusFirstRow();
    return ListenableBuilder(
      listenable: widget.ctrl,
      builder: (context, _) => Material(
        color: ItvTheme.panelBg,
        borderRadius: BorderRadius.circular(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _header(),
            const Divider(height: 1, color: ItvTheme.line),
            Flexible(
              child: Focus(
                focusNode: _list,
                canRequestFocus: false,
                skipTraversal: true,
                child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(6), children: _rows()),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// White frame around the entry the remote points at (same as on the other TV buttons).
  Widget _framed(Widget child) => !widget.tv
      ? child
      : Builder(builder: (context) {
          final focused = Focus.of(context).hasFocus;
          return DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              color: focused ? const Color(0x1FFFFFFF) : null,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: focused ? Colors.white : Colors.transparent, width: 2.5),
            ),
            child: child,
          );
        });

  Widget _header() => SizedBox(
        height: 48,
        child: Row(children: [
          TextButton.icon(
            onPressed: () => view == SettingsView.main ? widget.onClose() : setState(() => view = SettingsView.main),
            icon: const Icon(Icons.chevron_left, color: Colors.white70, size: 20),
            label: Text(_s(_titles[view]!),
                style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 2)),
          ),
          const Spacer(),
          IconButton(onPressed: widget.onClose, icon: const Icon(Icons.close, size: 18, color: Colors.white70), tooltip: _s('close')),
        ]),
      );

  List<Widget> _rows() {
    final c = widget.ctrl;
    switch (view) {
      case SettingsView.main:
        return [
          if (c.live || c.qualities.length > 1) _row(_s('quality'), _qualityValue(c), () => setState(() => view = SettingsView.quality)),
          _row(_s('subtitles'), c.hasSubtitles ? (c.subtitlesOn ? _subtitleName(c) : _s('off')) : _s('none'),
              c.hasSubtitles ? () => setState(() => view = SettingsView.captions) : null),
          _row(_s('audio_track'), c.audioTracks.length > 1 ? _audioName(c) : _s('single_track'),
              c.audioTracks.length > 1 ? () => setState(() => view = SettingsView.audio) : null),
          if (c.live) _row(_s('low_latency'), c.lowLatency ? _s('on') : _s('off'), () => c.setLowLatency(!c.lowLatency)),
          if (c.live || c.qualities.length > 1) _row(_s('data_saver'), c.dataSaver ? _s('on') : _s('off'), () => c.setDataSaver(!c.dataSaver)),
          _row(_s('statistics'), c.statsVisible ? _s('visible') : _s('hidden'), c.toggleStats),
          for (final e in widget.extraRows) _row(e.label, e.value, e.onTap),
        ];
      case SettingsView.quality:
        return [
          _option('Auto', _s('quality_auto_hint'),
              c.quality == QualityPref.auto, () {
            c.setQuality(QualityPref.auto);
            setState(() => view = SettingsView.main);
          }),
          for (final q in c.qualities)
            _option(q.label, q.height == 720 ? _s('default_quality') : '', c.quality.height == q.height, () {
              c.setQuality(QualityPrefX.fromHeight(q.height));
              setState(() => view = SettingsView.main);
            }),
          if (c.qualities.length < 2)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _s('single_quality_note'),
                style: const TextStyle(color: ItvTheme.muted, fontSize: 12),
              ),
            ),
        ];
      case SettingsView.captions:
        return [
          _option(_s('off'), '', !c.subtitlesOn, () {
            c.setSubtitle(null);
            setState(() => view = SettingsView.main);
          }),
          for (final t in c.subtitleTracks)
            _option(_trackName(t.title, t.language, t.id), '', c.activeSubtitleId == t.id, () {
              c.setSubtitle(t);
              setState(() => view = SettingsView.main);
            }),
        ];
      case SettingsView.audio:
        return [
          for (final t in c.audioTracks)
            _option(_trackName(t.title, t.language, t.id), '', c.activeAudioId == t.id, () {
              c.setAudio(t);
              setState(() => view = SettingsView.main);
            }),
        ];
    }
  }

  String _qualityValue(ItvPlayerController c) {
    if (c.quality == QualityPref.auto) return 'Auto${c.activeHeight != null ? ' · ${c.activeHeight}p' : ''}';
    return '${c.quality.height}p';
  }

  String _trackName(String? title, String? lang, String id) =>
      (title != null && title.isNotEmpty) ? title : (lang != null && lang.isNotEmpty ? lang.toUpperCase() : '${_s('track')} $id');

  String _subtitleName(ItvPlayerController c) {
    final t = c.subtitleTracks.where((s) => s.id == c.activeSubtitleId).firstOrNull;
    return t == null ? _s('on') : _trackName(t.title, t.language, t.id);
  }

  String _audioName(ItvPlayerController c) {
    final t = c.audioTracks.where((s) => s.id == c.activeAudioId).firstOrNull;
    return t == null ? '—' : _trackName(t.title, t.language, t.id);
  }

  Widget _row(String label, String value, VoidCallback? onTap) => Opacity(
        opacity: onTap == null ? 0.45 : 1,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          focusColor: const Color(0x4DFFFFFF), // the TV theme makes focus invisible by default
          onTap: onTap,
          child: _framed(Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              Expanded(child: Text(label, style: const TextStyle(fontSize: 15))),
              Text(value, style: TextStyle(fontSize: 14, color: widget.theme.accentText)),
            ]),
          )),
        ),
      );

  Widget _option(String label, String hint, bool selected, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          focusColor: const Color(0x4DFFFFFF), // the TV theme makes focus invisible by default
          onTap: onTap,
          child: _framed(Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: selected ? widget.theme.accentSoft : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: selected ? widget.theme.accent : Colors.transparent),
            ),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(label, style: const TextStyle(fontSize: 15)),
                  if (hint.isNotEmpty) Text(hint, style: const TextStyle(fontSize: 12, color: ItvTheme.muted)),
                ]),
              ),
              SizedBox(width: 18, child: selected ? Icon(Icons.check, size: 16, color: widget.theme.accentText) : null),
            ]),
          )),
        ),
      );
}

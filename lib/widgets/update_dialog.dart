import 'dart:io';

import 'package:flutter/material.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/services/app_update.dart';
import 'package:itvt_dev/widgets/version_dialog.dart';

/// Settings -> information -> check for updates.
/// [kind]: "tv" or "mobile".
Future<void> showUpdateDialog(BuildContext context, {required String kind}) =>
    showDialog<void>(context: context, builder: (_) => _UpdateDialog(kind));

enum _Step { checking, current, available, noFile, downloading, saved, failed }

class _UpdateDialog extends StatefulWidget {
  final String kind;
  const _UpdateDialog(this.kind);

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  _Step _step = _Step.checking;
  AppUpdate? _update;
  String _installed = '';
  File? _file;
  double _progress = 0;
  bool _inDownloads = false;
  String? _note; // why installing or opening the folder did not work
  String? _error;
  final _mainButton = FocusNode(); // download / install / retry

  @override
  void dispose() {
    _mainButton.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _check();
  }

  /// Changes the state; a new step also moves the remote's focus to its main button.
  void _set(VoidCallback change) {
    if (!mounted) return;
    final before = _step;
    setState(change);
    if (_step == before) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _mainButton.context != null) _mainButton.requestFocus();
    });
  }

  Future<void> _check() async {
    _set(() => _step = _Step.checking);
    try {
      final installed = (await BuildInfo.load()).version;
      final latest = await fetchLatestRelease(widget.kind);
      _set(() {
        _installed = installed;
        _update = latest;
        _step = !isNewerVersion(latest.version, installed)
            ? _Step.current
            : latest.url == null
                ? _Step.noFile
                : _Step.available;
      });
    } catch (e) {
      _set(() {
        _error = '$e';
        _step = _Step.failed;
      });
    }
  }

  Future<void> _download() async {
    _set(() {
      _step = _Step.downloading;
      _progress = 0;
    });
    try {
      final file = await downloadUpdate(_update!, (p) {
        // not more often than once per percent
        if (p - _progress >= 0.01 || p >= 1) _set(() => _progress = p);
      });
      final saved = await saveToDownloads(file, _update!.sha256);
      if (!mounted) return;
      _set(() {
        _file = file;
        _inDownloads = saved;
        _step = _Step.saved;
      });
      await _install();
    } catch (e) {
      _set(() {
        _error = '$e';
        _step = _Step.failed;
      });
    }
  }

  Future<void> _install() async {
    if (!await installApk(_file!)) {
      _set(() => _note = t(context, 'update_install_failed'));
      if (_inDownloads) await _openFolder();
    }
  }

  Future<void> _openFolder() async {
    if (!await openDownloadsFolder()) _set(() => _note = t(context, 'update_no_file_manager'));
  }

  Widget _button(String label, VoidCallback onPressed, {bool main = false, bool autofocus = false}) => TextButton(
        key: ValueKey(label),
        focusNode: main ? _mainButton : null,
        autofocus: autofocus,
        onPressed: onPressed,
        style: ButtonStyle(
          foregroundColor: const WidgetStatePropertyAll(Colors.lightBlue),
          // visible frame when selected with the TV remote
          side: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.focused) ? const BorderSide(color: Colors.white, width: 2) : null,
          ),
        ),
        child: Text(label),
      );

  @override
  Widget build(BuildContext context) {
    final version = _update?.version ?? '';
    final text = switch (_step) {
      _Step.checking => t(context, 'update_checking'),
      _Step.current => '${t(context, 'update_none')}\n${t(context, 'version')}: $_installed',
      _Step.available => '${t(context, 'update_available')}: $version\n${t(context, 'version')}: $_installed\n'
          '${_update!.fileName} (${(_update!.size / 1048576).toStringAsFixed(1)} MB)',
      _Step.noFile => '${t(context, 'update_available')}: $version\n${t(context, 'update_no_apk')} ($installedAbi)',
      _Step.downloading => '${t(context, 'update_downloading')} ${(_progress * 100).clamp(0, 100).round()}%',
      _Step.saved => _inDownloads
          ? '${t(context, 'update_saved')}\nDownload/${_update!.fileName}'
          : t(context, 'update_not_saved'),
      _Step.failed => '${t(context, 'update_error')}\n$_error',
    };
    return AlertDialog(
      backgroundColor: const Color(0xFF1C1C1E),
      title: Text(t(context, 'check_updates'), style: const TextStyle(color: Colors.white)),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.5)),
          if (_step == _Step.checking || _step == _Step.downloading) ...[
            const SizedBox(height: 16),
            LinearProgressIndicator(value: _step == _Step.downloading ? _progress : null),
          ],
          if (_note != null) ...[
            const SizedBox(height: 10),
            Text(_note!, style: const TextStyle(color: Colors.orangeAccent, fontSize: 13)),
          ],
        ]),
      ),
      actions: [
        if (_step == _Step.available) _button(t(context, 'update_download'), _download, main: true),
        if (_step == _Step.saved) _button(t(context, 'update_install'), _install, main: true),
        if (_step == _Step.saved && _inDownloads) _button(t(context, 'update_open_folder'), _openFolder),
        if (_step == _Step.failed) _button(t(context, 'try_again'), _check, main: true),
        _button('OK', () => Navigator.pop(context), autofocus: true),
      ],
    );
  }
}

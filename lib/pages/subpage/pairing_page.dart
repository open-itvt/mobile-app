import 'package:flutter/material.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/services/pairing_service.dart';
import 'package:itvt_dev/services/tvp.dart';

const _card = Color(0xFF1C1C1E);

/// "TV pairing": the list of paired TVs, or the pairing form when there are none yet.
class PairingPage extends StatefulWidget {
  const PairingPage({super.key});

  @override
  State<PairingPage> createState() => _PairingPageState();
}

class _PairingPageState extends State<PairingPage> {
  final _service = PairingService();
  List<PairedTv>? _tvs; // null while loading
  String? _active;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final tvs = await _service.pairedTvs();
    final active = await _service.getPairedTvIp();
    if (mounted) {
      setState(() {
        _tvs = tvs;
        _active = active;
      });
    }
  }

  Future<void> _select(PairedTv tv) async {
    await _service.select(tv);
    await _load();
  }

  Future<void> _rename(PairedTv tv) async {
    final name = await showDialog<String>(context: context, builder: (_) => _RenameDialog(tv.name));
    if (name == null) return;
    await _service.rename(tv, name);
    await _load();
  }

  Future<void> _confirmRemove(PairedTv tv) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _card,
        title: Text(t(context, 'remove_tv_title'), style: const TextStyle(color: Colors.white)),
        content: Text('${tv.name} (${tv.address})\n\n${t(context, 'remove_tv_question')}',
            style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t(context, 'cancel'), style: const TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t(context, 'remove'), style: const TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _service.remove(tv);
    await _load();
  }

  Future<void> _add() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (ctx) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(title: Text(t(ctx, 'tv_pairing')), backgroundColor: Colors.black),
        body: _PairingForm(onPaired: () => Navigator.of(ctx).pop()),
      ),
    ));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final tvs = _tvs;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: Text(t(context, 'tv_pairing')), backgroundColor: Colors.black),
      body: tvs == null
          ? const Center(child: CircularProgressIndicator(color: Colors.lightBlue))
          : tvs.isEmpty
              ? _PairingForm(onPaired: _load)
              : _list(tvs),
    );
  }

  Widget _list(List<PairedTv> tvs) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final tv in tvs)
            Padding(
              key: ValueKey(tv.address),
              padding: const EdgeInsets.only(bottom: 10),
              child: _SwipeToDelete(
                onDelete: () => _confirmRemove(tv),
                child: _tile(tv, tv.address == _active),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(t(context, 'swipe_to_remove'),
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white38, fontSize: 12)),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add, color: Colors.white),
            label: Text(t(context, 'add_tv'), style: const TextStyle(fontSize: 18, color: Colors.white)),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.lightBlue,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(PairedTv tv, bool active) => Material(
        color: _card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: active ? const BorderSide(color: Colors.lightBlue) : BorderSide.none,
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          leading: Icon(Icons.tv, color: active ? Colors.lightBlue : Colors.white70),
          title: Text(tv.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          subtitle: Text('${tv.address} · ${t(context, active ? 'active_tv' : 'tap_to_use')}',
              style: const TextStyle(color: Colors.white54, fontSize: 13)),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (active) const Icon(Icons.check_circle, color: Colors.green),
            IconButton(
              icon: const Icon(Icons.edit, color: Colors.white54, size: 20),
              tooltip: t(context, 'rename_tv'),
              onPressed: () => _rename(tv),
            ),
          ]),
          onTap: active ? null : () => _select(tv),
        ),
      );
}

class _RenameDialog extends StatefulWidget {
  final String name;
  const _RenameDialog(this.name);

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _controller = TextEditingController(text: widget.name)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: _card,
      title: Text(t(context, 'rename_tv'), style: const TextStyle(color: Colors.white)),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 30,
        textCapitalization: TextCapitalization.sentences,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(labelText: t(context, 'tv_name_label')),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t(context, 'cancel'), style: const TextStyle(color: Colors.grey)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(t(context, 'save'), style: const TextStyle(color: Colors.lightBlue)),
        ),
      ],
    );
  }
}

/// Swiping the child to the right uncovers a red bin; tapping the bin calls [onDelete].
class _SwipeToDelete extends StatefulWidget {
  final Widget child;
  final VoidCallback onDelete;
  const _SwipeToDelete({required this.child, required this.onDelete});

  @override
  State<_SwipeToDelete> createState() => _SwipeToDeleteState();
}

class _SwipeToDeleteState extends State<_SwipeToDelete> {
  static const _width = 82.0;
  double _offset = 0;

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      if (_offset > 0)
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: _width - 8,
          child: Material(
            color: Colors.red,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                setState(() => _offset = 0);
                widget.onDelete();
              },
              child: Icon(Icons.delete, color: Colors.white, semanticLabel: t(context, 'remove')),
            ),
          ),
        ),
      GestureDetector(
        onHorizontalDragUpdate: (d) => setState(() => _offset = (_offset + d.delta.dx).clamp(0.0, _width)),
        onHorizontalDragEnd: (d) {
          final speed = d.primaryVelocity ?? 0;
          setState(() => _offset = speed > 300 || (speed > -300 && _offset > _width / 2) ? _width : 0);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          transform: Matrix4.translationValues(_offset, 0, 0),
          child: widget.child,
        ),
      ),
    ]);
  }
}

/// IP + code shown on the TV. Used for the first TV and for every next one.
class _PairingForm extends StatefulWidget {
  final VoidCallback onPaired;
  const _PairingForm({required this.onPaired});

  @override
  State<_PairingForm> createState() => _PairingFormState();
}

class _PairingFormState extends State<_PairingForm> {
  final _codeController = TextEditingController();
  final _ipController = TextEditingController();
  final _nameController = TextEditingController();
  bool _isLoading = false;
  bool _isSearching = false;

  @override
  void dispose() {
    _codeController.dispose();
    _ipController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _findTv() async {
    setState(() => _isSearching = true);
    var found = <TvpDevice>[];
    try {
      found = await tvpDiscover();
    } catch (e) {
      debugPrint('TV discovery failed: $e');
    }
    if (!mounted) return;
    setState(() => _isSearching = false);
    if (found.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t(context, 'tv_not_found'))),
      );
      return;
    }
    final device = found.length == 1
        ? found.first
        : await showDialog<TvpDevice>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: Text(t(context, 'choose_tv')),
              children: [
                for (final d in found)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(ctx, d),
                    child: Text('${d.name} (${d.host})'),
                  ),
              ],
            ),
          );
    if (device != null && mounted) _ipController.text = device.host;
  }

  Future<void> _pair() async {
    if (_codeController.text.isEmpty || _ipController.text.isEmpty) return;

    setState(() => _isLoading = true);
    final success = await PairingService()
        .pairWithTv(_ipController.text, _codeController.text, name: _nameController.text);
    if (!mounted) return;
    setState(() => _isLoading = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t(context, success ? 'paired_success' : 'pairing_failed'))),
    );
    if (success) widget.onPaired();
  }

  InputDecoration _decoration(String label, {String? hint}) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white38),
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white12),
        filled: true,
        fillColor: _card,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t(context, 'pair_with_tv'),
                style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Text(t(context, 'enter_ip_code'), style: const TextStyle(color: Colors.white60, fontSize: 14)),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: _isSearching ? null : _findTv,
              icon: const Icon(Icons.wifi_find),
              label: Text(t(context, _isSearching ? 'searching' : 'find_tv')),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _ipController,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: Colors.white),
              decoration: _decoration(t(context, 'ip_address_label'), hint: 'e.g. 192.168.1.15'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _codeController,
              keyboardType: TextInputType.number,
              maxLength: 6,
              style: const TextStyle(color: Colors.white, fontSize: 24, letterSpacing: 4),
              decoration: _decoration(t(context, 'pairing_code_label')),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _nameController,
              textCapitalization: TextCapitalization.sentences,
              style: const TextStyle(color: Colors.white),
              decoration: _decoration(t(context, 'tv_name_optional')),
            ),
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: _isLoading ? null : _pair,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.lightBlue,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _isLoading
                  ? const CircularProgressIndicator(color: Colors.white)
                  : Text(t(context, 'pair_device'), style: const TextStyle(fontSize: 18, color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:itvt_dev/config/locale.dart';

/// Shows a dialog to pick a language. Returns the selected code or null.
Future<String?> showLanguagePicker(BuildContext context) async {
  final current = await getSavedLocale();
  String selected = current;

  return showDialog<String>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: const Color(0xFF1C1C1E),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            title: Text(t(ctx, 'select_language'),
                style: const TextStyle(color: Colors.white, fontSize: 18)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final code in supportedLocales)
                  _LanguageItem(
                    code: code,
                    selected: selected == code,
                    onTap: () => setDialogState(() => selected = code),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(t(ctx, 'cancel'),
                    style: const TextStyle(color: Colors.white38)),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, selected),
                child: Text(t(ctx, 'save'),
                    style: const TextStyle(
                        color: Color(0xFF0A84FF), fontWeight: FontWeight.w600)),
              ),
            ],
          );
        },
      );
    },
  );
}

/// A single language row with focus highlight and selection indicator.
class _LanguageItem extends StatefulWidget {
  final String code;
  final bool selected;
  final VoidCallback onTap;

  const _LanguageItem({
    required this.code,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_LanguageItem> createState() => _LanguageItemState();
}

class _LanguageItemState extends State<_LanguageItem> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Focus(
        onFocusChange: (f) => setState(() => _focused = f),
        onKeyEvent: (node, event) {
          if (event.logicalKey == LogicalKeyboardKey.select ||
              event.logicalKey == LogicalKeyboardKey.enter) {
            if (event is KeyDownEvent) {
              widget.onTap();
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: widget.selected
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: _focused
                  ? Border.all(color: Colors.white.withValues(alpha: 0.5), width: 2)
                  : widget.selected
                      ? Border.all(color: const Color(0xFF0A84FF).withValues(alpha: 0.5), width: 1)
                      : null,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    localeNames[widget.code] ?? widget.code,
                    style: TextStyle(
                      color: widget.selected ? Colors.white : Colors.white70,
                      fontSize: 16,
                      fontWeight: widget.selected ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ),
                if (widget.selected)
                  const Icon(Icons.check, color: Color(0xFF0A84FF), size: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

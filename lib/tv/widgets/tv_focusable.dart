import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:itvt_dev/tv/pairing/pairing_manager.dart';

/// Wrapper for Android TV input (DPad, mouse, touch) with focus highlight.
class TvFocusable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final void Function(bool)? onFocusChange;
  final bool autofocus;

  const TvFocusable({
    super.key,
    required this.child,
    this.onTap,
    this.onFocusChange,
    this.autofocus = false,
  });

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  bool _focused = false;
  late FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();
  }

  @override
  void didUpdateWidget(TvFocusable old) {
    super.didUpdateWidget(old);
    if (_focused) PairingManager().registerActiveAction(this, widget.onTap);
  }

  @override
  void dispose() {
    PairingManager().unregisterActiveAction(this);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) {
        // A pointer resting over the list must not take the focus away from a text field:
        // results appearing under it would interrupt typing.
        final typing = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;
        if (!typing && !_focusNode.hasFocus) {
          _focusNode.requestFocus();
        }
      },
      cursor: widget.onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: Focus(
          focusNode: _focusNode,
          autofocus: widget.autofocus,
          onFocusChange: (focused) {
            setState(() => _focused = focused);
            // the phone's OK button runs the action of whatever has the focus, and only that
            if (focused) {
              PairingManager().registerActiveAction(this, widget.onTap);
            } else {
              PairingManager().unregisterActiveAction(this);
            }
            widget.onFocusChange?.call(focused);
          },
          onKeyEvent: (node, event) {
            if (widget.onTap != null &&
                (event.logicalKey == LogicalKeyboardKey.select ||
                 event.logicalKey == LogicalKeyboardKey.enter ||
                 event.logicalKey == LogicalKeyboardKey.gameButtonA ||
                 event.logicalKey == LogicalKeyboardKey.space)) {
              if (event is KeyDownEvent) {
                widget.onTap!();
                return KeyEventResult.handled;
              }
            }
            return KeyEventResult.ignored;
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeInOut,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _focused ? Colors.white.withValues(alpha: 0.8) : Colors.transparent,
                width: 2.5,
              ),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

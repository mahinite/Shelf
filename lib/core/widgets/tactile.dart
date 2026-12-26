import 'package:flutter/material.dart';

/// Wraps any widget with the subtle "pressed card scales down slightly"
/// feedback the design calls for. Kept short and simple — 96% scale,
/// ~120ms — so it reads as tactile rather than springy/showy.
class Tactile extends StatefulWidget {
  const Tactile({
    super.key,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.onSecondaryTap,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;
  final Widget child;

  @override
  State<Tactile> createState() => _TactileState();
}

class _TactileState extends State<Tactile> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (value && widget.onTap == null) return;
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  void didUpdateWidget(covariant Tactile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onTap == null && _pressed) {
      _pressed = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && _pressed) {
      _pressed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool interactive = widget.onTap != null;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    final bool animateScale = interactive && !reduceMotion;

    final Widget content = animateScale
        ? AnimatedScale(
            scale: _pressed ? 0.96 : 1.0,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            child: widget.child,
          )
        : widget.child;

    final Widget gesture = GestureDetector(
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      onLongPressStart: animateScale ? (_) => _setPressed(false) : null,
      onSecondaryTap: widget.onSecondaryTap,
      onTapDown: animateScale ? (_) => _setPressed(true) : null,
      onTapUp: animateScale ? (_) => _setPressed(false) : null,
      onTapCancel: animateScale ? () => _setPressed(false) : null,
      child: content,
    );

    if (interactive) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: gesture,
      );
    }
    return gesture;
  }
}

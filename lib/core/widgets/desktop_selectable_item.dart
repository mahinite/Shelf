import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../platform/platform_support.dart';
import '../theme/app_spacing.dart';
import '../theme/shelf_colors.dart';

/// Reusable Windows desktop interaction wrapper for library items (rooms,
/// subjects, chapters, and documents).
///
/// Implements responsive desktop selection and navigation without modifying
/// [Tactile] or Android touch interactions:
/// - Primary press immediately previews visual selection and commits
///   [onSelect] on release without waiting for `kDoubleTapTimeout`.
/// - Movement beyond [kTouchSlop], pointer cancel, or long-press cancels the
///   pending selection cleanly.
/// - Right-click and middle-click never trigger selection or navigation.
/// - Double-click (standard Flutter recognizer) and `Enter` / `Numpad Enter`
///   ensure the item is selected and call [onOpen] exactly once.
/// - Uses a plain [Container] (no lagged implicit color animation) so theme
///   switches never freeze a stale light card fill while a route is offstage.
class DesktopSelectableItem extends StatefulWidget {
  const DesktopSelectableItem({
    super.key,
    required this.onOpen,
    required this.child,
    this.onSelect,
    this.onLongPress,
    this.onSecondaryTap,
    this.onSecondaryTapAt,
    this.selected = false,
    this.isCard = false,
    this.semanticLabel,
    this.padding,
    this.isWindows,
  });

  /// Called when the item is opened (double-click or `Enter` on Windows).
  final VoidCallback onOpen;

  /// Called when the item is selected (single-click or opened when unselected).
  final VoidCallback? onSelect;

  /// Preserved long-press action callback.
  final VoidCallback? onLongPress;

  /// Preserved secondary-click (right-click) action callback.
  final VoidCallback? onSecondaryTap;

  /// Secondary-click callback receiving the pointer's global position for
  /// cursor-anchored Windows context menus. Takes precedence over
  /// [onSecondaryTap] when both are supplied.
  final ValueChanged<Offset>? onSecondaryTapAt;

  /// Whether this item is currently selected in its parent list.
  final bool selected;

  /// When true, paints the card surface and 1px hairline border matching
  /// [RoomCard] and [SubjectListItem]. When false, paints a transparent flat
  /// row matching chapter and document rows.
  final bool isCard;

  /// Optional accessible label for screen readers.
  final String? semanticLabel;

  /// Optional inner padding applied inside the decorated container.
  final EdgeInsetsGeometry? padding;

  /// Optional platform override for tests. Defaults to
  /// [PlatformSupport.isWindows].
  final bool? isWindows;

  final Widget child;

  @override
  State<DesktopSelectableItem> createState() => _DesktopSelectableItemState();
}

class _DesktopSelectableItemState extends State<DesktopSelectableItem> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressedSelectPreview = false;

  int? _activePointer;
  Offset _pointerDownPosition = Offset.zero;
  bool _pointerMovedBeyondSlop = false;
  bool _suppressUpSelect = false;

  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode(
      debugLabel: widget.semanticLabel ?? 'Library item',
    );
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
  }

  void _setPressedPreview(bool value) {
    if (_pressedSelectPreview == value) return;
    setState(() => _pressedSelectPreview = value);
  }

  void _handleFocusChange(bool focused) {
    if (_focused != focused) {
      setState(() => _focused = focused);
    }
    if (focused && mounted) {
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      final renderObject = context.findRenderObject();
      renderObject?.showOnScreen(
        duration:
            reduceMotion ? Duration.zero : const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      );
    }
  }

  void _resetPointerTracking() {
    _activePointer = null;
    _pointerMovedBeyondSlop = false;
    _suppressUpSelect = false;
    _setPressedPreview(false);
  }

  void _selectAndFocus() {
    _focusNode.requestFocus();
    if (!widget.selected) {
      widget.onSelect?.call();
    }
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (_activePointer != null) return;
    if (event.kind == PointerDeviceKind.mouse &&
        event.buttons != kPrimaryMouseButton) {
      return;
    }

    _activePointer = event.pointer;
    _pointerDownPosition = event.position;
    _pointerMovedBeyondSlop = false;
    _suppressUpSelect = false;
    _setPressedPreview(true);
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointer || _pointerMovedBeyondSlop) return;
    if ((event.position - _pointerDownPosition).distance > kTouchSlop) {
      _pointerMovedBeyondSlop = true;
      _setPressedPreview(false);
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (event.pointer != _activePointer) return;
    _resetPointerTracking();
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (event.pointer != _activePointer) return;
    final bool shouldSelect = !_pointerMovedBeyondSlop && !_suppressUpSelect;
    _resetPointerTracking();
    if (shouldSelect) {
      _selectAndFocus();
    }
  }

  void _handleLongPress() {
    _suppressUpSelect = true;
    _setPressedPreview(false);
    widget.onLongPress?.call();
  }

  void _handleOpen() {
    _selectAndFocus();
    widget.onOpen();
  }

  void _handleSecondaryTapUp(TapUpDetails details) {
    _selectAndFocus();
    if (widget.onSecondaryTapAt != null) {
      widget.onSecondaryTapAt!(details.globalPosition);
    } else {
      widget.onSecondaryTap?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool windows = widget.isWindows ?? PlatformSupport.isWindows;
    if (!windows) {
      return widget.child;
    }

    final colors = context.colors;
    final bool visuallySelected = widget.selected || _pressedSelectPreview;

    final Color baseBackground =
        widget.isCard ? colors.surface : Colors.transparent;
    Color background = visuallySelected
        ? Color.alphaBlend(colors.surfaceSubtle, baseBackground)
        : baseBackground;
    if (_hovered) {
      background = Color.alphaBlend(
        colors.textPrimary.withValues(alpha: 0.04),
        background,
      );
    }

    final Color borderColor = visuallySelected
        ? colors.textSecondary.withValues(alpha: 0.65)
        : (widget.isCard ? colors.border : Colors.transparent);

    final borderRadius = BorderRadius.circular(AppRadius.md);

    final BoxDecoration? focusDecoration = _focused
        ? BoxDecoration(
            borderRadius: borderRadius,
            border: Border.all(
              color: colors.accent,
              width: 2,
            ),
          )
        : null;

    // Plain Container prevents lagged/frozen implicit color tweens when
    // switching themes while a route is offstage behind Settings.
    final Widget content = Container(
      width: double.infinity,
      padding: widget.padding,
      decoration: BoxDecoration(
        color: background,
        borderRadius: borderRadius,
        border: Border.all(color: borderColor, width: 1),
      ),
      foregroundDecoration: focusDecoration,
      child: widget.child,
    );

    return Semantics(
      label: widget.semanticLabel,
      selected: visuallySelected,
      button: true,
      onTap: _handleOpen,
      onLongPress: widget.onLongPress,
      child: FocusableActionDetector(
        focusNode: _focusNode,
        onFocusChange: _handleFocusChange,
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _handleOpen();
              return null;
            },
          ),
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => _setHovered(true),
          onExit: (_) => _setHovered(false),
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _handlePointerDown,
            onPointerMove: _handlePointerMove,
            onPointerCancel: _handlePointerCancel,
            onPointerUp: _handlePointerUp,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // Claims single-taps in the gesture arena so an enclosing
              // DesktopClearSelectionArea does not clear this item's selection.
              // Actual selection runs immediately via Listener above.
              onTap: () {},
              onDoubleTap: _handleOpen,
              onLongPress:
                  widget.onLongPress == null ? null : _handleLongPress,
              onSecondaryTapUp: (widget.onSecondaryTapAt != null ||
                      widget.onSecondaryTap != null)
                  ? _handleSecondaryTapUp
                  : null,
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

/// Clears Windows library selection when clicking genuinely empty space inside
/// a library list area. Sibling controls (FABs, app bar buttons, dialogs) sit
/// outside this wrapper so interacting with them never clears selection.
class DesktopClearSelectionArea extends StatelessWidget {
  const DesktopClearSelectionArea({
    super.key,
    required this.onClear,
    required this.child,
    this.isWindows,
  });

  final VoidCallback onClear;
  final Widget child;

  /// Optional platform override for tests. Defaults to
  /// [PlatformSupport.isWindows].
  final bool? isWindows;

  @override
  Widget build(BuildContext context) {
    final bool windows = isWindows ?? PlatformSupport.isWindows;
    if (!windows) {
      return child;
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        onClear();
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: child,
    );
  }
}

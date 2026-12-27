import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../platform/platform_support.dart';
import '../tabs/desktop_tab.dart';
import '../tabs/desktop_tab_controller.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../theme/shelf_colors.dart';

/// Browser-style horizontal tab strip for the Windows desktop shell.
///
/// Design & behavior (W3.3):
/// - Chrome/Edge-inspired tabs with restrained rounded top corners that connect
///   the active tab directly to the content area below.
/// - Home tab is pinned outside the scrollable reorderable list at index `0`:
///   always visible, never draggable, never closable, and no tab can move
///   before it.
/// - Closable PDF and Settings tabs share a responsive width (shrinking down to
///   a usable minimum before scrolling horizontally) and reorder horizontally
///   via [DesktopTabController.reorderTab].
/// - Close buttons follow Option C: visible on the active tab, hovered inactive
///   tabs, and focused tabs; hidden on other inactive tabs while keeping a
///   reserved slot so tab titles never shift.
/// - Clicking a close button never activates the tab or initiates a drag.
class DesktopTabStrip extends StatefulWidget {
  const DesktopTabStrip({
    super.key,
    required this.controller,
    this.isWindows,
  });

  static const double stripHeight = 40.0;
  static const double _topPadding = 5.0;
  static const double _horizontalPadding = 6.0;
  static const double _minMovableTabWidth = 112.0;
  static const double _maxMovableTabWidth = 210.0;
  static const double _defaultHomeWidth = 96.0;
  static const double _narrowHomeWidth = 84.0;
  static const double _narrowBreakpoint = 360.0;

  final DesktopTabController controller;

  /// Overrides platform detection in tests. Defaults to
  /// [PlatformSupport.isWindows].
  final bool? isWindows;

  @override
  State<DesktopTabStrip> createState() => _DesktopTabStripState();
}

class _DesktopTabStripState extends State<DesktopTabStrip> {
  final ScrollController _scrollController = ScrollController();

  String? _hoveredTabId;
  String? _draggingTabId;
  String _lastActiveTabId = '';
  int _lastTabCount = 0;
  double _lastMovableTabWidth = DesktopTabStrip._maxMovableTabWidth;
  bool _scrollEnsureScheduled = false;

  @override
  void initState() {
    super.initState();
    _syncSnapshot();
    widget.controller.addListener(_handleControllerChanged);
    if (widget.controller.activeIndex > 0) {
      _scheduleEnsureActiveTabVisible();
    }
  }

  @override
  void didUpdateWidget(covariant DesktopTabStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleControllerChanged);
      _syncSnapshot();
      _hoveredTabId = null;
      _draggingTabId = null;
      widget.controller.addListener(_handleControllerChanged);
      _scheduleEnsureActiveTabVisible();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerChanged);
    _scrollController.dispose();
    super.dispose();
  }

  void _syncSnapshot() {
    _lastActiveTabId = widget.controller.activeTabId;
    _lastTabCount = widget.controller.count;
  }

  void _handleControllerChanged() {
    if (!mounted) return;

    final nextActiveId = widget.controller.activeTabId;
    final nextCount = widget.controller.count;
    final bool shouldReveal =
        nextActiveId != _lastActiveTabId || nextCount != _lastTabCount;

    if (_hoveredTabId != null &&
        widget.controller.tabById(_hoveredTabId!) == null) {
      _hoveredTabId = null;
    }
    if (_draggingTabId != null &&
        widget.controller.tabById(_draggingTabId!) == null) {
      _draggingTabId = null;
    }

    _lastActiveTabId = nextActiveId;
    _lastTabCount = nextCount;

    setState(() {});

    if (shouldReveal) {
      _scheduleEnsureActiveTabVisible();
    }
  }

  void _scheduleEnsureActiveTabVisible() {
    if (_scrollEnsureScheduled) return;
    _scrollEnsureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollEnsureScheduled = false;
      if (!mounted) return;
      _ensureActiveTabVisible();
    });
  }

  void _ensureActiveTabVisible() {
    if (!_scrollController.hasClients) return;

    final activeIndex = widget.controller.activeIndex;
    if (activeIndex <= 0) {
      // Home is pinned outside the scrollable list and is always visible.
      return;
    }

    final movableIndex = activeIndex - 1;
    final tabWidth = _lastMovableTabWidth;
    final targetStart = movableIndex * tabWidth;
    final targetEnd = targetStart + tabWidth;

    final position = _scrollController.position;
    final viewStart = position.pixels;
    final viewEnd = viewStart + position.viewportDimension;
    final maxExtent = position.maxScrollExtent;

    double? destination;
    if (targetStart < viewStart) {
      destination = targetStart.clamp(0.0, maxExtent);
    } else if (targetEnd > viewEnd) {
      destination = (targetEnd - position.viewportDimension).clamp(
        0.0,
        maxExtent,
      );
    }

    if (destination != null && (destination - viewStart).abs() > 0.5) {
      _scrollController.animateTo(
        destination,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _setHoveredTab(String tabId, bool hovered) {
    if (!mounted) return;
    if (hovered) {
      if (_hoveredTabId != tabId) {
        setState(() => _hoveredTabId = tabId);
      }
    } else if (_hoveredTabId == tabId) {
      setState(() => _hoveredTabId = null);
    }
  }

  void _handleReorderStart(int movableIndex) {
    if (!mounted) return;
    final tabIndex = movableIndex + 1;
    if (tabIndex <= 0 || tabIndex >= widget.controller.count) return;
    setState(() {
      _draggingTabId = widget.controller.tabs[tabIndex].id;
      _hoveredTabId = null;
    });
  }

  void _handleReorderEnd(int movableIndex) {
    if (!mounted) return;
    if (_draggingTabId != null) {
      setState(() => _draggingTabId = null);
    }
  }

  void _handleReorderItem(int oldMovableIndex, int newMovableIndex) {
    // onReorderItem already adjusts newMovableIndex for the removed item at
    // oldMovableIndex. Offset by +1 because Home is pinned at controller index 0.
    widget.controller.reorderTab(oldMovableIndex + 1, newMovableIndex + 1);
  }

  Widget _buildDragProxy(
    Widget child,
    int index,
    Animation<double> animation,
  ) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, proxyChild) {
        final colors = context.colors;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final t = Curves.easeOut.transform(animation.value);

        final bool isTabActive = (index + 1 < widget.controller.count) &&
            widget.controller.tabs[index + 1].id ==
                widget.controller.activeTabId;

        return Material(
          color: Colors.transparent,
          elevation: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.background,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppRadius.md),
              ),
              border: isTabActive
                  ? Border(
                      bottom: BorderSide(
                        color: colors.border.withValues(alpha: 0.7),
                      ),
                    )
                  : Border.all(
                      color: colors.border.withValues(alpha: 0.9),
                    ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: (isDark ? 0.30 : 0.10) * t,
                  ),
                  blurRadius: 8 * t,
                  offset: Offset(0, 2 * t),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppRadius.md),
              ),
              child: proxyChild,
            ),
          ),
        );
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool windows = widget.isWindows ?? PlatformSupport.isWindows;
    if (!windows) {
      return const SizedBox.shrink();
    }

    final colors = context.colors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final tabs = widget.controller.tabs;
    final activeId = widget.controller.activeTabId;
    final homeTab = tabs.first;
    final List<DesktopTab> movableTabs =
        tabs.length > 1 ? tabs.sublist(1) : const <DesktopTab>[];

    // Calm recessed tab bar backing so the active tab (colors.background)
    // seamlessly merges into AppScaffold below.
    final Color stripBackground = Color.alphaBlend(
      Colors.black.withValues(alpha: isDark ? 0.22 : 0.045),
      colors.background,
    );
    final Color hairlineColor = colors.divider.withValues(alpha: 0.75);

    return Container(
      height: DesktopTabStrip.stripHeight,
      width: double.infinity,
      color: stripBackground,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Bottom border runs behind all tabs; the active tab paints its
          // opaque background over its span so it visually joins the content.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 1,
            child: ColoredBox(color: hairlineColor),
          ),
          Padding(
            padding: const EdgeInsets.only(
              top: DesktopTabStrip._topPadding,
              left: DesktopTabStrip._horizontalPadding,
              right: DesktopTabStrip._horizontalPadding,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final double homeWidth =
                    constraints.maxWidth < DesktopTabStrip._narrowBreakpoint
                        ? DesktopTabStrip._narrowHomeWidth
                        : DesktopTabStrip._defaultHomeWidth;
                final double availableForMovable =
                    (constraints.maxWidth - homeWidth).clamp(
                  0.0,
                  double.infinity,
                );
                final double movableTabWidth = movableTabs.isEmpty
                    ? DesktopTabStrip._maxMovableTabWidth
                    : (availableForMovable / movableTabs.length).clamp(
                        DesktopTabStrip._minMovableTabWidth,
                        DesktopTabStrip._maxMovableTabWidth,
                      );
                _lastMovableTabWidth = movableTabWidth;

                final bool isDragging = _draggingTabId != null;
                final bool homeActive = homeTab.id == activeId;
                final bool homeHovered =
                    !isDragging && _hoveredTabId == homeTab.id;
                final DesktopTab? firstMovable =
                    movableTabs.isEmpty ? null : movableTabs.first;
                final bool showHomeTrailingSeparator = firstMovable != null &&
                    !homeActive &&
                    !homeHovered &&
                    firstMovable.id != activeId &&
                    (_draggingTabId != firstMovable.id) &&
                    (isDragging || _hoveredTabId != firstMovable.id);

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: homeWidth,
                      child: _DesktopTabChip(
                        key: ValueKey('tab-chip-${homeTab.id}'),
                        tab: homeTab,
                        isActive: homeActive,
                        isHovered: homeHovered,
                        showTrailingSeparator: showHomeTrailingSeparator,
                        onHoverChanged: (hovered) =>
                            _setHoveredTab(homeTab.id, hovered),
                        onActivate: () =>
                            widget.controller.activateTab(homeTab.id),
                      ),
                    ),
                    Expanded(
                      child: movableTabs.isEmpty
                          ? const SizedBox.shrink()
                          : ReorderableListView.builder(
                              scrollController: _scrollController,
                              scrollDirection: Axis.horizontal,
                              buildDefaultDragHandles: false,
                              padding: EdgeInsets.zero,
                              physics: const ClampingScrollPhysics(),
                              itemExtent: movableTabWidth,
                              itemCount: movableTabs.length,
                              proxyDecorator: _buildDragProxy,
                              onReorderStart: _handleReorderStart,
                              onReorderEnd: _handleReorderEnd,
                              onReorderItem: _handleReorderItem,
                              itemBuilder: (context, movableIndex) {
                                final tab = movableTabs[movableIndex];
                                final isActive = tab.id == activeId;
                                final isHovered =
                                    !isDragging && _hoveredTabId == tab.id;
                                final DesktopTab? nextTab =
                                    movableIndex + 1 < movableTabs.length
                                        ? movableTabs[movableIndex + 1]
                                        : null;
                                final showTrailingSeparator = nextTab != null &&
                                    !isActive &&
                                    !isHovered &&
                                    nextTab.id != activeId &&
                                    _draggingTabId != nextTab.id &&
                                    (isDragging || _hoveredTabId != nextTab.id);

                                return _DesktopTabChip(
                                  key: ValueKey('tab-chip-${tab.id}'),
                                  tab: tab,
                                  isActive: isActive,
                                  isHovered: isHovered,
                                  reorderIndex: movableIndex,
                                  showTrailingSeparator: showTrailingSeparator,
                                  onHoverChanged: (hovered) =>
                                      _setHoveredTab(tab.id, hovered),
                                  onActivate: () =>
                                      widget.controller.activateTab(tab.id),
                                  onClose: tab.isClosable
                                      ? () => widget.controller.closeTab(tab.id)
                                      : null,
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Custom drag start listener that waits for a horizontal drag threshold before
/// claiming the pointer, preventing simple clicks from triggering reorder mode.
class _DesktopTabDragStartListener extends ReorderableDragStartListener {
  const _DesktopTabDragStartListener({
    required super.child,
    required super.index,
  });

  @override
  MultiDragGestureRecognizer createRecognizer() {
    return HorizontalMultiDragGestureRecognizer(
      debugOwner: this,
      allowedButtonsFilter: (buttons) => (buttons & kPrimaryButton) != 0,
    );
  }
}

class _DesktopTabChip extends StatefulWidget {
  const _DesktopTabChip({
    super.key,
    required this.tab,
    required this.isActive,
    required this.isHovered,
    required this.showTrailingSeparator,
    required this.onHoverChanged,
    required this.onActivate,
    this.reorderIndex,
    this.onClose,
  });

  static const double _closeSlotWidth = 24.0;
  static const double _closeButtonSize = 22.0;

  final DesktopTab tab;
  final bool isActive;
  final bool isHovered;
  final bool showTrailingSeparator;
  final ValueChanged<bool> onHoverChanged;
  final VoidCallback onActivate;
  final int? reorderIndex;
  final VoidCallback? onClose;

  @override
  State<_DesktopTabChip> createState() => _DesktopTabChipState();
}

class _DesktopTabChipState extends State<_DesktopTabChip> {
  bool _closeHovered = false;
  bool _focused = false;
  bool _closeFocused = false;

  IconData get _icon {
    switch (widget.tab.kind) {
      case DesktopTabKind.home:
        return Icons.home_outlined;
      case DesktopTabKind.pdf:
        return Icons.picture_as_pdf_outlined;
      case DesktopTabKind.settings:
        return Icons.settings_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final tab = widget.tab;
    final active = widget.isActive;
    final hovered = widget.isHovered;
    final showClose = widget.onClose != null &&
        (active || hovered || _closeHovered || _focused || _closeFocused);

    // Plain Container prevents stale implicit color tweens on theme toggle.
    final Color background = active
        ? colors.background
        : (hovered
            ? colors.textPrimary.withValues(alpha: isDark ? 0.08 : 0.055)
            : Colors.transparent);

    final Color foreground =
        (active || hovered || _focused) ? colors.textPrimary : colors.textSecondary;

    final Border? border = active
        ? Border(
            top: BorderSide(color: colors.border.withValues(alpha: 0.9)),
            left: BorderSide(color: colors.border.withValues(alpha: 0.9)),
            right: BorderSide(color: colors.border.withValues(alpha: 0.9)),
          )
        : (_focused
            ? Border(
                top: BorderSide(color: colors.accent.withValues(alpha: 0.65)),
                left: BorderSide(color: colors.accent.withValues(alpha: 0.65)),
                right: BorderSide(color: colors.accent.withValues(alpha: 0.65)),
              )
            : null);

    final Widget labelText = Text(
      tab.title,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: context.textStyles.metadata(colors).copyWith(
            fontSize: 13,
            height: 1.2,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: foreground,
          ),
    );

    final Widget tabBody = FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowFocusHighlight: (focused) {
        if (_focused != focused) {
          setState(() => _focused = focused);
        }
      },
      shortcuts: const <ShortcutActivator, Intent>{},
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onActivate();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        selected: active,
        label: tab.title,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onActivate,
          child: Padding(
            padding: EdgeInsets.only(
              left: 10,
              right: widget.onClose == null ? 10 : AppSpacing.xs,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(_icon, size: 15, color: foreground),
                const SizedBox(width: 6),
                Expanded(
                  child: tab.isHome
                      ? labelText
                      : Tooltip(
                          message: tab.title,
                          waitDuration: const Duration(milliseconds: 450),
                          child: labelText,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // Only the tab body participates in horizontal drag reordering so clicking
    // the close button can structurally never initiate a drag.
    final Widget interactiveBody = widget.reorderIndex != null
        ? _DesktopTabDragStartListener(
            index: widget.reorderIndex!,
            child: tabBody,
          )
        : tabBody;

    final Widget closeSlot = SizedBox(
      width: _DesktopTabChip._closeSlotWidth,
      height: _DesktopTabChip._closeButtonSize,
      child: showClose
          ? Center(
              child: Tooltip(
                message: 'Close ${tab.title}',
                waitDuration: const Duration(milliseconds: 450),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) {
                    if (!_closeHovered) {
                      setState(() => _closeHovered = true);
                    }
                  },
                  onExit: (_) {
                    if (_closeHovered) {
                      setState(() => _closeHovered = false);
                    }
                  },
                  child: FocusableActionDetector(
                    onShowFocusHighlight: (closeFocused) {
                      if (_closeFocused != closeFocused) {
                        setState(() => _closeFocused = closeFocused);
                      }
                    },
                    actions: <Type, Action<Intent>>{
                      ActivateIntent: CallbackAction<ActivateIntent>(
                        onInvoke: (_) {
                          widget.onClose?.call();
                          return null;
                        },
                      ),
                    },
                    child: Semantics(
                      button: true,
                      label: 'Close ${tab.title}',
                      excludeSemantics: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onClose,
                        child: Container(
                          width: _DesktopTabChip._closeButtonSize,
                          height: _DesktopTabChip._closeButtonSize,
                          decoration: BoxDecoration(
                            color: _closeHovered
                                ? colors.textPrimary
                                    .withValues(alpha: isDark ? 0.14 : 0.10)
                                : Colors.transparent,
                            border: _closeFocused
                                ? Border.all(
                                    color: colors.accent.withValues(alpha: 0.7),
                                  )
                                : null,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                          ),
                          child: Icon(
                            Icons.close,
                            size: 13.5,
                            color: (_closeHovered || _closeFocused)
                                ? colors.textPrimary
                                : colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            )
          : const SizedBox.shrink(),
    );

    return Focus(
      canRequestFocus: false,
      onFocusChange: (hasFocus) {
        if (!hasFocus && (_focused || _closeFocused)) {
          setState(() {
            _focused = false;
            _closeFocused = false;
          });
        }
      },
      child: MouseRegion(
        onEnter: (_) => widget.onHoverChanged(true),
        onExit: (_) {
          widget.onHoverChanged(false);
          if (_closeHovered) {
            setState(() => _closeHovered = false);
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(
              // Active tab sits flush on the bottom so its fill covers the
              // strip's bottom hairline; inactive tabs sit 1px above it.
              margin: active
                  ? EdgeInsets.zero
                  : const EdgeInsets.only(bottom: 1, left: 1, right: 1),
              padding: EdgeInsets.only(
                right: widget.onClose == null ? 0 : AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: background,
                border: border,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppRadius.md),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: interactiveBody),
                  if (widget.onClose != null)
                    Center(child: closeSlot),
                ],
              ),
            ),
            if (widget.showTrailingSeparator)
              Positioned(
                right: 0,
                top: 9,
                bottom: 10,
                child: IgnorePointer(
                  child: Container(
                    width: 1,
                    color: colors.divider.withValues(alpha: 0.75),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

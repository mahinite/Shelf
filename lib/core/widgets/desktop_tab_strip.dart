import 'package:flutter/material.dart';

import '../platform/platform_support.dart';
import '../tabs/desktop_tab.dart';
import '../tabs/desktop_tab_controller.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../theme/shelf_colors.dart';

/// Compact horizontal tab strip for the Windows desktop shell.
///
/// Renders the pinned Home tab (always first, no close button), closable PDF
/// tabs with tooltips for truncated titles, and the closable singleton Settings
/// tab. Drag reordering is deferred to W3.3.
class DesktopTabStrip extends StatelessWidget {
  const DesktopTabStrip({
    super.key,
    required this.controller,
    this.isWindows,
  });

  static const double stripHeight = 38.0;

  final DesktopTabController controller;

  /// Overrides platform detection in tests. Defaults to
  /// [PlatformSupport.isWindows].
  final bool? isWindows;

  @override
  Widget build(BuildContext context) {
    final bool windows = isWindows ?? PlatformSupport.isWindows;
    if (!windows) {
      return const SizedBox.shrink();
    }

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final colors = context.colors;
        final tabs = controller.tabs;
        final activeId = controller.activeTabId;

        return Container(
          height: stripHeight,
          width: double.infinity,
          decoration: BoxDecoration(
            color: colors.background,
            border: Border(
              bottom: BorderSide(color: colors.divider),
            ),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const ClampingScrollPhysics(),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final tab in tabs)
                  _DesktopTabChip(
                    key: ValueKey('tab-chip-${tab.id}'),
                    tab: tab,
                    isActive: tab.id == activeId,
                    onActivate: () => controller.activateTab(tab.id),
                    onClose: tab.isClosable
                        ? () => controller.closeTab(tab.id)
                        : null,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DesktopTabChip extends StatefulWidget {
  const _DesktopTabChip({
    super.key,
    required this.tab,
    required this.isActive,
    required this.onActivate,
    this.onClose,
  });

  final DesktopTab tab;
  final bool isActive;
  final VoidCallback onActivate;
  final VoidCallback? onClose;

  @override
  State<_DesktopTabChip> createState() => _DesktopTabChipState();
}

class _DesktopTabChipState extends State<_DesktopTabChip> {
  bool _hovered = false;
  bool _closeHovered = false;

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

  BoxConstraints get _constraints {
    switch (widget.tab.kind) {
      case DesktopTabKind.home:
        return const BoxConstraints(minWidth: 88, maxWidth: 140);
      case DesktopTabKind.pdf:
        return const BoxConstraints(minWidth: 120, maxWidth: 220);
      case DesktopTabKind.settings:
        return const BoxConstraints(minWidth: 112, maxWidth: 180);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tab = widget.tab;
    final active = widget.isActive;

    // Plain Container prevents stale implicit color tweens on theme toggle.
    final Color background = active
        ? colors.surface
        : (_hovered
            ? colors.textPrimary.withValues(alpha: 0.05)
            : Colors.transparent);

    final Color foreground =
        (active || _hovered) ? colors.textPrimary : colors.textSecondary;

    final Border border = active
        ? Border(
            top: BorderSide(color: colors.accent, width: 2),
            left: BorderSide(color: colors.border),
            right: BorderSide(color: colors.border),
          )
        : Border(
            top: const BorderSide(color: Colors.transparent, width: 2),
            right: BorderSide(color: colors.divider.withValues(alpha: 0.8)),
          );

    final Widget label = Text(
      tab.title,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: context.textStyles.metadata(colors).copyWith(
            fontSize: 13,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: foreground,
          ),
    );

    final Widget chipContent = Container(
      constraints: _constraints,
      padding: EdgeInsets.only(
        left: AppSpacing.sm + 4,
        right: widget.onClose == null ? AppSpacing.sm + 4 : AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: background,
        border: border,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Icon(_icon, size: 15, color: foreground),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: tab.isPdf
                ? Tooltip(
                    message: tab.title,
                    waitDuration: const Duration(milliseconds: 500),
                    child: label,
                  )
                : label,
          ),
          if (widget.onClose != null) ...[
            const SizedBox(width: AppSpacing.xs),
            Tooltip(
              message: 'Close ${tab.title}',
              waitDuration: const Duration(milliseconds: 500),
              child: Semantics(
                button: true,
                label: 'Close ${tab.title}',
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => setState(() => _closeHovered = true),
                  onExit: (_) => setState(() => _closeHovered = false),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onClose,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: _closeHovered
                            ? colors.textPrimary.withValues(alpha: 0.10)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: Icon(
                        Icons.close,
                        size: 14,
                        color: _closeHovered
                            ? colors.textPrimary
                            : colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Semantics(
        button: true,
        selected: active,
        label: tab.title,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onActivate,
          child: chipContent,
        ),
      ),
    );
  }
}

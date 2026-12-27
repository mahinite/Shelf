import 'package:flutter/material.dart';

import '../platform/platform_support.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../theme/shelf_colors.dart';
import 'desktop_content_frame.dart';

/// A single segment inside [DesktopBreadcrumbs].
///
/// Ancestor items provide [onTap] to return to the existing route. The current
/// (final) location omits [onTap] and renders as non-interactive primary text.
class BreadcrumbItem {
  const BreadcrumbItem({
    required this.label,
    this.onTap,
  });

  final String label;
  final VoidCallback? onTap;
}

/// Compact Windows-only breadcrumb bar aligned with centered library content.
///
/// Uses [DesktopScrollPadding] so the left edge lines up with library cards and
/// rows at every window width. Long names truncate with an ellipsis and never
/// overflow narrow windows.
class DesktopBreadcrumbs extends StatelessWidget {
  const DesktopBreadcrumbs({
    super.key,
    required this.items,
    this.isWindows,
  });

  final List<BreadcrumbItem> items;

  /// Overrides platform detection in tests. Defaults to
  /// [PlatformSupport.isWindows].
  final bool? isWindows;

  @override
  Widget build(BuildContext context) {
    final bool windows = isWindows ?? PlatformSupport.isWindows;
    if (!windows || items.isEmpty) {
      return const SizedBox.shrink();
    }

    final colors = context.colors;

    return DesktopScrollPadding(
      enabled: true,
      top: AppSpacing.sm,
      bottom: AppSpacing.xs,
      builder: (context, padding) => Padding(
        padding: padding,
        child: Semantics(
          label: 'Breadcrumb',
          child: Row(
            children: [
              for (int i = 0; i < items.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ExcludeSemantics(
                      child: Icon(
                        Icons.chevron_right,
                        size: 18,
                        color: colors.textSecondary.withValues(alpha: 0.65),
                      ),
                    ),
                  ),
                Flexible(
                  flex: i == items.length - 1 ? 2 : 1,
                  child: _BreadcrumbSegment(
                    item: items[i],
                    isCurrent: i == items.length - 1 || items[i].onTap == null,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BreadcrumbSegment extends StatefulWidget {
  const _BreadcrumbSegment({
    required this.item,
    required this.isCurrent,
  });

  final BreadcrumbItem item;
  final bool isCurrent;

  @override
  State<_BreadcrumbSegment> createState() => _BreadcrumbSegmentState();
}

class _BreadcrumbSegmentState extends State<_BreadcrumbSegment> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final baseStyle = context.textStyles.metadata(colors).copyWith(
          fontSize: 15,
          letterSpacing: 0.1,
          height: 1.35,
        );

    if (widget.isCurrent) {
      return Tooltip(
        message: widget.item.label,
        waitDuration: const Duration(milliseconds: 500),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: 2,
          ),
          child: Text(
            widget.item.label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: baseStyle.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }

    return Tooltip(
      message: widget.item.label,
      waitDuration: const Duration(milliseconds: 500),
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: widget.item.onTap,
          onHover: (hovered) {
            if (_hovered == hovered) return;
            setState(() => _hovered = hovered);
          },
          borderRadius: BorderRadius.circular(AppRadius.sm),
          hoverColor: colors.textPrimary.withValues(alpha: 0.05),
          focusColor: colors.textPrimary.withValues(alpha: 0.08),
          mouseCursor: SystemMouseCursors.click,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: 2,
            ),
            child: Text(
              widget.item.label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: baseStyle.copyWith(
                color: _hovered ? colors.textPrimary : colors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

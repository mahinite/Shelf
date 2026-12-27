import 'package:flutter/material.dart';

import '../models/document.dart';
import '../../../core/platform/platform_support.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/shelf_colors.dart';
import '../../../core/widgets/desktop_selectable_item.dart';
import '../../../core/widgets/tactile.dart';

/// A single row representing a document inside a chapter.
class DocumentListItem extends StatelessWidget {
  const DocumentListItem({
    super.key,
    required this.document,
    required this.onTap,
    this.onSelect,
    this.selected = false,
    this.onLongPress,
    this.onSecondaryTap,
    this.onSecondaryTapAt,
    this.onMiddleClick,
    this.isWindows,
  });

  final Document document;
  final VoidCallback onTap;
  final VoidCallback? onSelect;
  final bool selected;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;
  final ValueChanged<Offset>? onSecondaryTapAt;
  final VoidCallback? onMiddleClick;
  final bool? isWindows;

  @override
  Widget build(BuildContext context) {
    final bool windows = isWindows ?? PlatformSupport.isWindows;
    final Widget row = Row(
      children: [
        ExcludeSemantics(
          child: Icon(
            Icons.picture_as_pdf_outlined,
            size: 24,
            color: context.colors.textSecondary,
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Text(
            document.title,
            style: context.textStyles.body(context.colors),
          ),
        ),
        Icon(
          Icons.chevron_right,
          size: 18,
          color: context.colors.textSecondary,
        ),
      ],
    );

    if (windows) {
      return DesktopSelectableItem(
        isWindows: true,
        selected: selected,
        onSelect: onSelect,
        onOpen: onTap,
        onSecondaryTap: onSecondaryTap,
        onSecondaryTapAt: onSecondaryTapAt,
        onMiddleClick: onMiddleClick,
        semanticLabel: document.title,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.sm,
        ),
        child: row,
      );
    }

    return Tactile(
      onTap: onTap,
      onLongPress: onLongPress,
      onSecondaryTap: onSecondaryTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.sm,
        ),
        child: row,
      ),
    );
  }
}
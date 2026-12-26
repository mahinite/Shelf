import 'package:flutter/material.dart';
import '../models/subject.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/shelf_colors.dart';
import '../../../core/widgets/tactile.dart';

/// A quiet subject card displaying a neutral outlined icon beside the name.
class SubjectListItem extends StatelessWidget {
  const SubjectListItem({
    super.key,
    required this.subject,
    required this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
  });

  final Subject subject;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    return Tactile(
      onTap: onTap,
      onLongPress: onLongPress,
      onSecondaryTap: onSecondaryTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: context.colors.border),
        ),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.menu_book_outlined,
                size: 24,
                color: context.colors.textSecondary,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(subject.name, style: context.textStyles.sectionTitle(context.colors)),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '${subject.chapterCount ?? 0} chapter${subject.chapterCount == 1 ? '' : 's'}',
                    style: context.textStyles.metadata(context.colors),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: context.colors.textSecondary),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import '../models/room.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/shelf_colors.dart';
import '../../../core/widgets/tactile.dart';

/// Rooms are intentionally plain — no accent color, no left border strip.
/// Just a quiet card with the room name and a subject count.
class RoomCard extends StatelessWidget {
  const RoomCard({
    super.key,
    required this.room,
    required this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
  });

  final Room room;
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
                Icons.meeting_room_outlined,
                size: 24,
                color: context.colors.textSecondary,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(room.name, style: context.textStyles.sectionTitle(context.colors)),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '${room.subjectCount ?? 0} subject${room.subjectCount == 1 ? '' : 's'}',
                    style: context.textStyles.metadata(context.colors),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right,
              color: context.colors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

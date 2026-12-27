import 'package:flutter/material.dart';
import '../../core/services/haptic_service.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/theme/shelf_colors.dart';

/// Shared action identifiers for library item menus (Android bottom sheet and
/// Windows cursor-anchored context menu).
enum LibraryItemAction {
  rename,
  download,
  delete,
}

/// Action sheet shown on long-press (Android) with Rename/Download/Delete
/// options. If a callback is null, that option will not be shown.
class RenameDeleteSheet extends StatelessWidget {
  const RenameDeleteSheet({
    super.key,
    required this.currentName,
    required this.onRename,
    required this.onDelete,
    required this.itemType,
    this.hasChildren = false,
    this.onDownload,
  });

  final String currentName;
  final Future<void> Function(String newName)? onRename;
  final Future<void> Function()? onDelete;
  final Future<void> Function()? onDownload;
  final String itemType; // e.g., 'Room', 'Subject', 'Chapter', 'Document'
  final bool hasChildren; // whether deleting cascades to nested items

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onRename != null)
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(
                'Rename $itemType',
                style: context.textStyles.body(context.colors),
              ),
              onTap: () {
                Navigator.pop(context);
                showRenameItemDialog(
                  context: context,
                  currentName: currentName,
                  itemType: itemType,
                  onRename: onRename!,
                );
              },
            ),
          if (onDownload != null)
            ListTile(
              leading: const Icon(Icons.download_outlined),
              title: Text(
                'Download $itemType',
                style: context.textStyles.body(context.colors),
              ),
              onTap: () {
                Navigator.pop(context);
                onDownload!();
              },
            ),
          if (onDelete != null)
            ListTile(
              leading: Icon(
                Icons.delete_outline,
                color: context.colors.destructive,
              ),
              title: Text(
                'Delete $itemType',
                style: context.textStyles
                    .body(context.colors)
                    .copyWith(color: context.colors.destructive),
              ),
              onTap: () {
                Navigator.pop(context);
                showDeleteItemConfirmation(
                  context: context,
                  currentName: currentName,
                  itemType: itemType,
                  hasChildren: hasChildren,
                  onDelete: onDelete!,
                );
              },
            ),
          SizedBox(height: MediaQuery.of(context).padding.bottom),
        ],
      ),
    );
  }
}

/// Dispatches a selected [LibraryItemAction] using shared dialogs and
/// callbacks. Must be called with a valid screen [BuildContext] after any
/// popup menu or bottom sheet has closed.
Future<void> executeLibraryItemAction({
  required BuildContext context,
  required LibraryItemAction action,
  required String currentName,
  required String itemType,
  bool hasChildren = false,
  Future<void> Function(String newName)? onRename,
  Future<void> Function()? onDelete,
  Future<void> Function()? onDownload,
}) async {
  if (!context.mounted) return;
  switch (action) {
    case LibraryItemAction.rename:
      if (onRename != null) {
        await showRenameItemDialog(
          context: context,
          currentName: currentName,
          itemType: itemType,
          onRename: onRename,
        );
      }
    case LibraryItemAction.download:
      if (onDownload != null) {
        await onDownload();
      }
    case LibraryItemAction.delete:
      if (onDelete != null) {
        await showDeleteItemConfirmation(
          context: context,
          currentName: currentName,
          itemType: itemType,
          hasChildren: hasChildren,
          onDelete: onDelete,
        );
      }
  }
}

/// Shared rename dialog reused by Android bottom sheets and Windows context
/// menus.
Future<void> showRenameItemDialog({
  required BuildContext context,
  required String currentName,
  required String itemType,
  required Future<void> Function(String newName) onRename,
}) async {
  final controller = TextEditingController(text: currentName);

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('Rename $itemType'),
      content: TextField(
        controller: controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(
          hintText: '$itemType name',
        ),
        onSubmitted: (value) {
          final trimmed = value.trim();
          if (trimmed.isNotEmpty && trimmed != currentName) {
            Navigator.of(dialogContext).pop();
            onRename(trimmed);
          } else {
            Navigator.of(dialogContext).pop();
          }
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final trimmed = controller.text.trim();
            if (trimmed.isNotEmpty && trimmed != currentName) {
              HapticService.instance.action();
              Navigator.of(dialogContext).pop();
              onRename(trimmed);
            } else {
              Navigator.of(dialogContext).pop();
            }
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );

  WidgetsBinding.instance.addPostFrameCallback((_) {
    controller.dispose();
  });
}

/// Shared destructive delete confirmation dialog reused by Android bottom
/// sheets and Windows context menus.
Future<void> showDeleteItemConfirmation({
  required BuildContext context,
  required String currentName,
  required String itemType,
  required bool hasChildren,
  required Future<void> Function() onDelete,
}) {
  final warningText = hasChildren
      ? 'This will also delete all $itemType contents (documents, and for rooms, subjects and chapters too). This cannot be undone.'
      : 'This cannot be undone.';

  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('Delete $itemType?'),
      content: Text(
        'Are you sure you want to delete "$currentName"?\n\n$warningText',
        style: dialogContext.textStyles.body(dialogContext.colors),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: dialogContext.colors.destructive,
            foregroundColor: dialogContext.colors.onDestructive,
          ),
          onPressed: () {
            HapticService.instance.action();
            Navigator.of(dialogContext).pop();
            onDelete();
          },
          child: const Text('Delete'),
        ),
      ],
    ),
  );
}

/// Helper to show the rename/delete bottom sheet from a long-press gesture.
Future<void> showRenameDeleteSheet({
  required BuildContext context,
  required String currentName,
  Future<void> Function(String newName)? onRename,
  Future<void> Function()? onDelete,
  Future<void> Function()? onDownload,
  required String itemType,
  bool hasChildren = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (context) => RenameDeleteSheet(
      currentName: currentName,
      onRename: onRename,
      onDelete: onDelete,
      onDownload: onDownload,
      itemType: itemType,
      hasChildren: hasChildren,
    ),
  );
}

/// Shows a compact, cursor-anchored Windows popup menu for a library item.
///
/// Uses Flutter's built-in [showMenu] so Escape, outside clicks, keyboard
/// navigation, and viewport clamping behave natively. Waits for the menu route
/// to close before opening rename/delete dialogs with the caller's [context].
Future<void> showLibraryItemContextMenu({
  required BuildContext context,
  required Offset globalPosition,
  required String currentName,
  required String itemType,
  Future<void> Function(String newName)? onRename,
  Future<void> Function()? onDelete,
  Future<void> Function()? onDownload,
  bool hasChildren = false,
}) async {
  final colors = context.colors;
  final textStyle = context.textStyles.body(colors).copyWith(fontSize: 14);

  PopupMenuItem<LibraryItemAction> buildItem({
    required LibraryItemAction value,
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return PopupMenuItem<LibraryItemAction>(
      value: value,
      height: 40,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: textStyle.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }

  final items = <PopupMenuEntry<LibraryItemAction>>[
    if (onRename != null)
      buildItem(
        value: LibraryItemAction.rename,
        icon: Icons.edit_outlined,
        label: 'Rename $itemType',
        color: colors.textPrimary,
      ),
    if (onDownload != null)
      buildItem(
        value: LibraryItemAction.download,
        icon: Icons.download_outlined,
        label: 'Download $itemType',
        color: colors.textPrimary,
      ),
    if (onDelete != null)
      buildItem(
        value: LibraryItemAction.delete,
        icon: Icons.delete_outline,
        label: 'Delete $itemType',
        color: colors.destructive,
      ),
  ];

  if (items.isEmpty) return;

  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final localPosition = overlay.globalToLocal(globalPosition);
  final position = RelativeRect.fromRect(
    Rect.fromLTWH(localPosition.dx, localPosition.dy, 0, 0),
    Offset.zero & overlay.size,
  );

  final action = await showMenu<LibraryItemAction>(
    context: context,
    position: position,
    items: items,
    constraints: const BoxConstraints(minWidth: 168, maxWidth: 320),
    color: colors.surface,
    surfaceTintColor: Colors.transparent,
    elevation: 4,
    shadowColor: Colors.black.withValues(alpha: 0.16),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      side: BorderSide(color: colors.border),
    ),
  );

  if (action == null || !context.mounted) return;

  await executeLibraryItemAction(
    context: context,
    action: action,
    currentName: currentName,
    itemType: itemType,
    hasChildren: hasChildren,
    onRename: onRename,
    onDelete: onDelete,
    onDownload: onDownload,
  );
}

import 'package:flutter/material.dart';

import '../../../core/tabs/desktop_tab.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/shelf_colors.dart';

/// Fixed height of the calm per-pane header strip shown only in Windows paired
/// split view directly above [DesktopPdfToolbar].
const double kDesktopSplitPaneHeaderHeight = 36.0;

/// Slim Windows-only header rendered above each pane's W5 toolbar while a
/// paired split view is active.
///
/// Houses:
/// - A subtle `L` / `R` badge and top accent hairline for active-pane focus.
/// - A pane-local PDF selector listing only already-open PDF tabs (with
///   display-only duplicate numbers and current page numbers).
/// - A direct close (`×`) button beside the document title for that tab.
/// - Optional Exit split button (distinct from `×`) and narrow-window hint.
class DesktopSplitPaneHeader extends StatelessWidget {
  const DesktopSplitPaneHeader({
    super.key,
    required this.pane,
    required this.tab,
    required this.openPdfTabs,
    required this.duplicateNumbers,
    required this.otherPaneTabId,
    required this.isActivePane,
    required this.onSelectTab,
    required this.onCloseTab,
    this.onExitSplit,
    this.showNarrowHint = false,
  });

  final DesktopSplitPane pane;
  final DesktopTab tab;
  final List<DesktopTab> openPdfTabs;
  final Map<String, int> duplicateNumbers;
  final String otherPaneTabId;
  final bool isActivePane;
  final ValueChanged<String> onSelectTab;
  final VoidCallback onCloseTab;
  final VoidCallback? onExitSplit;
  final bool showNarrowHint;

  String get _paneLetter => pane == DesktopSplitPane.left ? 'L' : 'R';
  String get _paneLabel => pane == DesktopSplitPane.left ? 'left' : 'right';
  String get _otherPaneLabel =>
      pane == DesktopSplitPane.left ? 'right' : 'left';

  String _displayTitle(DesktopTab candidate) {
    final dup = duplicateNumbers[candidate.id];
    return dup != null ? '${candidate.title} #$dup' : candidate.title;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final currentDisplayTitle = _displayTitle(tab);
    final metadataStyle = context.textStyles.metadata(c);
    final titleStyle = metadataStyle.copyWith(
      fontSize: 12.5,
      fontWeight: isActivePane ? FontWeight.w600 : FontWeight.w500,
      color: isActivePane ? c.textPrimary : c.textSecondary,
    );

    final Color badgeBorder = isActivePane ? c.accent : c.border;
    final Color badgeBg = isActivePane
        ? c.accent.withValues(alpha: 0.12)
        : c.surfaceSubtle;
    final Color badgeFg = isActivePane ? c.accent : c.textSecondary;

    return Semantics(
      container: true,
      label: isActivePane
          ? 'Active $_paneLabel PDF pane header'
          : 'Inactive $_paneLabel PDF pane header',
      child: Container(
        key: ValueKey('split-pane-header-${pane.name}'),
        height: kDesktopSplitPaneHeaderHeight,
        decoration: BoxDecoration(
          color: c.surface,
          border: Border(
            top: BorderSide(
              color: isActivePane ? c.accent : Colors.transparent,
              width: 2.0,
            ),
            bottom: BorderSide(
              color: c.divider,
              width: 1.0,
            ),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Semantics(
              label: pane == DesktopSplitPane.left ? 'Left pane' : 'Right pane',
              excludeSemantics: true,
              child: Container(
                width: 18,
                height: 18,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: badgeBorder, width: 1),
                ),
                child: Text(
                  _paneLetter,
                  style: metadataStyle.copyWith(
                    fontSize: 10.5,
                    height: 1.0,
                    fontWeight: FontWeight.w700,
                    color: badgeFg,
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs + 2),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Semantics(
                        button: true,
                        label:
                            'Select PDF for $_paneLabel pane: $currentDisplayTitle',
                        child: PopupMenuButton<String>(
                          key: ValueKey('split-pane-selector-${pane.name}'),
                          tooltip: 'Switch PDF in $_paneLabel pane',
                          padding: EdgeInsets.zero,
                          position: PopupMenuPosition.under,
                          color: c.surface,
                          elevation: 4,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            side: BorderSide(color: c.border, width: 1),
                          ),
                          onSelected: onSelectTab,
                          itemBuilder: (context) => [
                            for (final candidate in openPdfTabs)
                              _buildSelectorItem(
                                c: c,
                                metadataStyle: metadataStyle,
                                candidate: candidate,
                              ),
                          ],
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 26),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.xs,
                                vertical: 2,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      currentDisplayTitle,
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                      style: titleStyle,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.keyboard_arrow_down,
                                    size: 16,
                                    color: isActivePane
                                        ? c.textPrimary
                                        : c.textSecondary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Tooltip(
                      message: 'Close $currentDisplayTitle',
                      waitDuration: const Duration(milliseconds: 450),
                      child: Semantics(
                        button: true,
                        label: 'Close $currentDisplayTitle',
                        excludeSemantics: true,
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: Material(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            child: InkWell(
                              key: ValueKey('split-pane-close-${pane.name}'),
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                              onTap: onCloseTab,
                              child: Icon(
                                Icons.close,
                                size: 14,
                                color: c.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (showNarrowHint) ...[
              Tooltip(
                message: 'Widen window to 860px for side-by-side view',
                child: Semantics(
                  label: 'Widen window to 860 pixels for side-by-side view',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                    child: Icon(
                      Icons.open_in_full,
                      size: 14,
                      color: c.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
            if (onExitSplit != null) ...[
              const SizedBox(width: AppSpacing.xs),
              Tooltip(
                message: 'Exit split view (keeps both tabs open)',
                waitDuration: const Duration(milliseconds: 450),
                child: Semantics(
                  button: true,
                  label: 'Exit split view',
                  excludeSemantics: true,
                  child: SizedBox(
                    height: 26,
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      child: InkWell(
                        key: const ValueKey('split-exit-button'),
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        onTap: onExitSplit,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.close_fullscreen,
                                size: 14,
                                color: c.textSecondary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Exit split',
                                style: metadataStyle.copyWith(
                                  fontSize: 12,
                                  color: c.textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  PopupMenuItem<String> _buildSelectorItem({
    required ShelfColors c,
    required TextStyle metadataStyle,
    required DesktopTab candidate,
  }) {
    final isCurrent = candidate.id == tab.id;
    final isOtherPane = candidate.id == otherPaneTabId;
    final label = _displayTitle(candidate);
    final page = candidate.pdfState?.page ?? 1;

    return PopupMenuItem<String>(
      key: ValueKey('split-selector-item-${pane.name}-${candidate.id}'),
      value: candidate.id,
      enabled: !isOtherPane,
      height: 36,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 18,
            child: isCurrent
                ? Icon(Icons.check, size: 15, color: c.accent)
                : null,
          ),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: metadataStyle.copyWith(
                color: isOtherPane ? c.textSecondary : c.textPrimary,
                fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            isOtherPane ? 'In $_otherPaneLabel pane' : 'p. $page',
            style: metadataStyle.copyWith(
              fontSize: 11.5,
              color: c.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

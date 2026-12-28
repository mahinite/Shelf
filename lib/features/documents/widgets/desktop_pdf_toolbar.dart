import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/tabs/desktop_tab.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/shelf_colors.dart';
import '../utils/pdf_view_math.dart';

/// Fixed single-row height for the Windows embedded PDF toolbar.
const double kDesktopPdfToolbarHeight = 42.0;

/// Compact square dimension for icon-only toolbar actions.
const double kDesktopPdfToolbarButtonSize = 32.0;

/// Immutable page slice listened to by [DesktopPdfToolbar] so scroll updates
/// do not rebuild the entire screen or `PdfViewer`.
@immutable
class PdfToolbarPageState {
  const PdfToolbarPageState({
    this.currentPage = 1,
    this.pageCount = 0,
  });

  final int currentPage;
  final int pageCount;

  @override
  bool operator ==(Object other) =>
      other is PdfToolbarPageState &&
      other.currentPage == currentPage &&
      other.pageCount == pageCount;

  @override
  int get hashCode => Object.hash(currentPage, pageCount);
}

/// Immutable zoom slice listened to by [DesktopPdfToolbar].
@immutable
class PdfToolbarZoomState {
  const PdfToolbarZoomState({
    this.zoom = 1.0,
    this.isManualZoom = false,
  });

  final double zoom;
  final bool isManualZoom;

  @override
  bool operator ==(Object other) =>
      other is PdfToolbarZoomState &&
      other.zoom == zoom &&
      other.isManualZoom == isManualZoom;

  @override
  int get hashCode => Object.hash(zoom, isManualZoom);
}

/// Immutable fit/rotation slice listened to by [DesktopPdfToolbar].
@immutable
class PdfToolbarFitState {
  const PdfToolbarFitState({
    this.fitMode = PdfFitMode.fitPage,
    this.isManualZoom = false,
    this.rotationQuarterTurns = 0,
  });

  final PdfFitMode fitMode;
  final bool isManualZoom;
  final int rotationQuarterTurns;

  @override
  bool operator ==(Object other) =>
      other is PdfToolbarFitState &&
      other.fitMode == fitMode &&
      other.isManualZoom == isManualZoom &&
      other.rotationQuarterTurns == rotationQuarterTurns;

  @override
  int get hashCode => Object.hash(fitMode, isManualZoom, rotationQuarterTurns);
}

/// Returns whether Print and Download should render inline in the toolbar
/// rather than inside the `⋮` overflow menu.
///
/// Uses a conservative `460px` floor plus the estimated core control width and
/// `77px` inline action cost (`9px` separator + `32px` Print + `4px` gap +
/// `32px` Download) and `24px` breathing room.
bool shouldShowInlinePdfActions(
  double availableWidth, {
  required double estimatedCoreWidth,
}) {
  const double inlineActionsWidth = 9.0 +
      kDesktopPdfToolbarButtonSize +
      AppSpacing.xs +
      kDesktopPdfToolbarButtonSize;
  const double breathingRoom = 24.0;
  final double breakpoint = math.max(
    460.0,
    estimatedCoreWidth + inlineActionsWidth + breathingRoom,
  );
  return availableWidth >= breakpoint;
}

enum _PdfOverflowAction {
  print,
  download,
  splitDisabled,
}

/// Unified single-row Windows PDF reader toolbar placed directly beneath the
/// tab strip (while `AppBar` is hidden on Windows embedded PDF tabs).
///
/// Never wraps, never scrolls horizontally, never overlaps controls, and keeps
/// page navigation, zoom, fit mode, and Rotate visible at minimum width
/// (`420px`, including `1.25x` text scaling).
class DesktopPdfToolbar extends StatefulWidget {
  const DesktopPdfToolbar({
    super.key,
    required this.pageStateListenable,
    required this.zoomStateListenable,
    required this.fitStateListenable,
    required this.onJumpToPage,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onToggleFit,
    required this.onRotateClockwise,
    required this.onPrint,
    required this.onDownload,
    this.controlsEnabled = true,
    this.documentActionsEnabled = true,
    this.splitAction,
    this.showDisabledSplitInOverflow = false,
  });

  final ValueListenable<PdfToolbarPageState> pageStateListenable;
  final ValueListenable<PdfToolbarZoomState> zoomStateListenable;
  final ValueListenable<PdfToolbarFitState> fitStateListenable;

  final ValueChanged<int> onJumpToPage;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onToggleFit;
  final VoidCallback onRotateClockwise;
  final VoidCallback onPrint;
  final VoidCallback onDownload;

  final bool controlsEnabled;
  final bool documentActionsEnabled;

  /// Optional single-pane Split view button rendered inline before Print and
  /// Download when space allows. Omitted while already inside split view.
  final Widget? splitAction;

  /// When `true` and inline actions collapse into overflow, displays a
  /// disabled hint explaining that widening the window enables split view.
  final bool showDisabledSplitInOverflow;

  @override
  State<DesktopPdfToolbar> createState() => _DesktopPdfToolbarState();
}

class _DesktopPdfToolbarState extends State<DesktopPdfToolbar> {
  late final TextEditingController _pageController;
  late final FocusNode _pageFocusNode;
  int _syncedPage = 1;

  @override
  void initState() {
    super.initState();
    _syncedPage = widget.pageStateListenable.value.currentPage;
    _pageController = TextEditingController(text: '$_syncedPage');
    _pageFocusNode = FocusNode(onKeyEvent: _handlePageFieldKeyEvent)
      ..addListener(_onPageFocusChanged);
    widget.pageStateListenable.addListener(_onPageStateChanged);
  }

  @override
  void didUpdateWidget(covariant DesktopPdfToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageStateListenable != widget.pageStateListenable) {
      oldWidget.pageStateListenable.removeListener(_onPageStateChanged);
      widget.pageStateListenable.addListener(_onPageStateChanged);
      _onPageStateChanged();
    }
  }

  @override
  void dispose() {
    widget.pageStateListenable.removeListener(_onPageStateChanged);
    _pageFocusNode
      ..removeListener(_onPageFocusChanged)
      ..dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _onPageStateChanged() {
    final page = widget.pageStateListenable.value.currentPage;
    if (page == _syncedPage && _pageController.text == '$page') return;
    _syncedPage = page;
    if (!_pageFocusNode.hasFocus) {
      _setPageText('$page');
    }
  }

  void _onPageFocusChanged() {
    if (_pageFocusNode.hasFocus) {
      _pageController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _pageController.text.length,
      );
    } else {
      // Unsubmitted focus loss reverts to the live current page.
      _setPageText('${widget.pageStateListenable.value.currentPage}');
    }
  }

  KeyEventResult _handlePageFieldKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
      _revertPageField();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _setPageText(String text) {
    _pageController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _revertPageField() {
    final current = widget.pageStateListenable.value.currentPage;
    _syncedPage = current;
    _setPageText('$current');
    _pageFocusNode.unfocus();
  }

  void _submitPageField(String raw) {
    final pageState = widget.pageStateListenable.value;
    final resolved = resolvePageInput(raw, pageState.pageCount);
    if (resolved == null) {
      _revertPageField();
      return;
    }
    _syncedPage = resolved;
    _setPageText('$resolved');
    _pageFocusNode.unfocus();
    widget.onJumpToPage(resolved);
  }

  double _measureTextWidth(String text, TextStyle style, BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    return painter.width;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final textStyle = context.textStyles.metadata(c).copyWith(
          color: c.textPrimary,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    final mutedStyle = textStyle.copyWith(color: c.textSecondary);

    return Container(
      key: const ValueKey('desktop-pdf-toolbar'),
      height: kDesktopPdfToolbarHeight,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(
          bottom: BorderSide(color: c.border, width: 1),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final pageCount = widget.pageStateListenable.value.pageCount;
          final pageDigits = math.max(1, '$pageCount'.length);
          final widestCountLabel = '/ ${'9' * pageDigits}';
          final textScaler = MediaQuery.textScalerOf(context);
          final double inputWidth = math.max(44.0, textScaler.scale(36.0));
          final double countWidth = math.max(
            28.0,
            _measureTextWidth(widestCountLabel, mutedStyle, context) + 2.0,
          );
          final double zoomLabelWidth = math.max(
            42.0,
            _measureTextWidth('500%', textStyle, context) + 4.0,
          );
          const double separatorTotalWidth = 1.0 + AppSpacing.xs * 2;

          final double coreWidth = AppSpacing.sm * 2 +
              inputWidth +
              AppSpacing.xs +
              countWidth +
              separatorTotalWidth +
              kDesktopPdfToolbarButtonSize +
              zoomLabelWidth +
              kDesktopPdfToolbarButtonSize +
              separatorTotalWidth +
              kDesktopPdfToolbarButtonSize +
              AppSpacing.xs +
              kDesktopPdfToolbarButtonSize;

          final double splitExtraWidth = widget.splitAction != null
              ? kDesktopPdfToolbarButtonSize + AppSpacing.xs
              : 0.0;
          final bool showInlineActions = shouldShowInlinePdfActions(
            constraints.maxWidth,
            estimatedCoreWidth: coreWidth + splitExtraWidth,
          );

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _buildPageGroup(
                  c: c,
                  textStyle: textStyle,
                  mutedStyle: mutedStyle,
                  inputWidth: inputWidth,
                ),
                _ToolbarSeparator(color: c.divider),
                _buildZoomGroup(
                  c: c,
                  textStyle: textStyle,
                  zoomLabelWidth: zoomLabelWidth,
                ),
                _ToolbarSeparator(color: c.divider),
                _buildFitButton(c: c),
                const SizedBox(width: AppSpacing.xs),
                _ToolbarIconButton(
                  key: const ValueKey('pdf-toolbar-rotate'),
                  icon: Icons.rotate_right,
                  tooltip: 'Rotate clockwise 90°',
                  color: c.textPrimary,
                  onPressed: widget.controlsEnabled
                      ? widget.onRotateClockwise
                      : null,
                ),
                const Spacer(),
                if (showInlineActions) ...[
                  if (widget.splitAction != null) ...[
                    widget.splitAction!,
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  _ToolbarSeparator(color: c.divider),
                  _ToolbarIconButton(
                    key: const ValueKey('pdf-toolbar-print'),
                    icon: Icons.print_outlined,
                    tooltip: 'Print (Ctrl+P)',
                    color: c.textPrimary,
                    onPressed: widget.documentActionsEnabled
                        ? widget.onPrint
                        : null,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  _ToolbarIconButton(
                    key: const ValueKey('pdf-toolbar-download'),
                    icon: Icons.download_outlined,
                    tooltip: 'Download (Ctrl+S)',
                    color: c.textPrimary,
                    onPressed: widget.documentActionsEnabled
                        ? widget.onDownload
                        : null,
                  ),
                ] else ...[
                  const SizedBox(width: AppSpacing.xs),
                  _buildOverflowMenu(c: c),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildPageGroup({
    required ShelfColors c,
    required TextStyle textStyle,
    required TextStyle mutedStyle,
    required double inputWidth,
  }) {
    return ValueListenableBuilder<PdfToolbarPageState>(
      valueListenable: widget.pageStateListenable,
      builder: (context, pageState, _) {
        final hasPages = widget.controlsEnabled && pageState.pageCount > 0;
        final totalLabel = pageState.pageCount > 0
            ? '/ ${pageState.pageCount}'
            : '/ —';

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: inputWidth,
              height: 28,
              child: TextField(
                key: const ValueKey('pdf-toolbar-page-input'),
                controller: _pageController,
                focusNode: _pageFocusNode,
                enabled: hasPages,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                maxLines: 1,
                style: textStyle,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[-0-9]')),
                ],
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  filled: true,
                  fillColor: c.background,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    borderSide: BorderSide(color: c.border, width: 1),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    borderSide: BorderSide(color: c.accent, width: 1.25),
                  ),
                  disabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    borderSide: BorderSide(
                      color: c.border.withValues(alpha: 0.5),
                      width: 1,
                    ),
                  ),
                ),
                onSubmitted: _submitPageField,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(
              totalLabel,
              key: const ValueKey('pdf-toolbar-page-count'),
              style: mutedStyle,
              maxLines: 1,
              softWrap: false,
            ),
          ],
        );
      },
    );
  }

  Widget _buildZoomGroup({
    required ShelfColors c,
    required TextStyle textStyle,
    required double zoomLabelWidth,
  }) {
    return ValueListenableBuilder<PdfToolbarZoomState>(
      valueListenable: widget.zoomStateListenable,
      builder: (context, zoomState, _) {
        final zoom = zoomState.zoom;
        final canZoomOut = widget.controlsEnabled &&
            zoomState.zoom > kMinManualZoom + 1e-4;
        final canZoomIn = widget.controlsEnabled &&
            zoomState.zoom < kMaxManualZoom - 1e-4;

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ToolbarIconButton(
              key: const ValueKey('pdf-toolbar-zoom-out'),
              icon: Icons.remove,
              tooltip: 'Zoom out (Ctrl+-)',
              color: c.textPrimary,
              onPressed: canZoomOut ? widget.onZoomOut : null,
            ),
            ConstrainedBox(
              constraints: BoxConstraints(minWidth: zoomLabelWidth),
              child: Text(
                formatZoomPercent(zoom),
                key: const ValueKey('pdf-toolbar-zoom-percent'),
                textAlign: TextAlign.center,
                style: textStyle,
                maxLines: 1,
                softWrap: false,
              ),
            ),
            _ToolbarIconButton(
              key: const ValueKey('pdf-toolbar-zoom-in'),
              icon: Icons.add,
              tooltip: 'Zoom in (Ctrl++)',
              color: c.textPrimary,
              onPressed: canZoomIn ? widget.onZoomIn : null,
            ),
          ],
        );
      },
    );
  }

  Widget _buildFitButton({required ShelfColors c}) {
    return ValueListenableBuilder<PdfToolbarFitState>(
      valueListenable: widget.fitStateListenable,
      builder: (context, fitState, _) {
        final isFitWidth = fitState.fitMode == PdfFitMode.fitWidth;
        final icon = isFitWidth
            ? Icons.swap_horiz
            : Icons.fit_screen_outlined;
        final tooltip = fitState.isManualZoom
            ? (isFitWidth ? 'Fit to width (Ctrl+0)' : 'Fit to page (Ctrl+0)')
            : (isFitWidth ? 'Switch to fit page' : 'Switch to fit width');

        return _ToolbarIconButton(
          key: const ValueKey('pdf-toolbar-fit'),
          icon: icon,
          tooltip: tooltip,
          color: c.textPrimary,
          selected: !fitState.isManualZoom,
          onPressed: widget.controlsEnabled ? widget.onToggleFit : null,
        );
      },
    );
  }

  Widget _buildOverflowMenu({required ShelfColors c}) {
    final style = context.textStyles.metadata(c).copyWith(color: c.textPrimary);

    return SizedBox(
      width: kDesktopPdfToolbarButtonSize,
      height: kDesktopPdfToolbarButtonSize,
      child: PopupMenuButton<_PdfOverflowAction>(
        key: const ValueKey('pdf-toolbar-overflow'),
        tooltip: 'More actions',
        padding: EdgeInsets.zero,
        iconSize: 18,
        position: PopupMenuPosition.under,
        constraints: const BoxConstraints(minWidth: 168.0, maxWidth: 340.0),
        color: c.surface,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(color: c.border, width: 1),
        ),
        icon: Icon(Icons.more_vert, color: c.textPrimary),
        enabled: widget.documentActionsEnabled,
        onSelected: (action) {
          switch (action) {
            case _PdfOverflowAction.print:
              widget.onPrint();
            case _PdfOverflowAction.download:
              widget.onDownload();
            case _PdfOverflowAction.splitDisabled:
              break;
          }
        },
        itemBuilder: (context) => [
          if (widget.showDisabledSplitInOverflow)
            PopupMenuItem<_PdfOverflowAction>(
              key: const ValueKey('pdf-overflow-split-disabled'),
              value: _PdfOverflowAction.splitDisabled,
              enabled: false,
              height: 36,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.vertical_split_outlined,
                    size: 16,
                    color: c.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      'Split view (widen to 860px)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.copyWith(color: c.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
          PopupMenuItem<_PdfOverflowAction>(
            key: const ValueKey('pdf-overflow-print'),
            value: _PdfOverflowAction.print,
            height: 36,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.print_outlined, size: 16, color: c.textPrimary),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    'Print (Ctrl+P)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
              ],
            ),
          ),
          PopupMenuItem<_PdfOverflowAction>(
            key: const ValueKey('pdf-overflow-download'),
            value: _PdfOverflowAction.download,
            height: 36,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.download_outlined, size: 16, color: c.textPrimary),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    'Download (Ctrl+S)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolbarSeparator extends StatelessWidget {
  const _ToolbarSeparator({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      child: SizedBox(
        width: 1,
        height: 18,
        child: ColoredBox(color: color),
      ),
    );
  }
}

class _ToolbarIconButton extends StatelessWidget {
  const _ToolbarIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onPressed,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final enabled = onPressed != null;

    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 450),
      child: SizedBox(
        width: kDesktopPdfToolbarButtonSize,
        height: kDesktopPdfToolbarButtonSize,
        child: Material(
          color: selected ? c.surfaceSubtle : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: Center(
              child: Icon(
                icon,
                size: 18,
                color: enabled ? color : color.withValues(alpha: 0.35),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

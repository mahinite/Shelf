import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../../features/documents/models/document.dart';
import '../../features/documents/screens/document_screen.dart';
import '../../features/documents/widgets/desktop_split_pane_header.dart';
import '../../features/home/screens/home_screen.dart';
import '../../features/settings/screens/settings_screen.dart';
import '../platform/platform_support.dart';
import '../tabs/desktop_session_coordinator.dart';
import '../tabs/desktop_session_store.dart';
import '../tabs/desktop_tab.dart';
import '../tabs/desktop_tab_controller.dart';
import '../tabs/desktop_tab_scope.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../theme/shelf_colors.dart';
import 'desktop_tab_strip.dart';

/// Minimum total content width required to render two paired PDF panes side by
/// side without crowding either `420px` W5 toolbar.
const double kMinSplitWindowWidth = 860.0;

/// Minimum width guaranteed to each visible pane while dragging the divider.
const double kMinSplitPaneWidth = 420.0;

/// Hit-target width of the vertical draggable divider between paired panes.
const double kSplitDividerWidth = 8.0;

/// Authenticated Windows desktop shell hosting the persistent tab strip,
/// Windows-only tab keyboard shortcuts, and retained content for Home, PDF
/// tabs, and the singleton Settings tab.
///
/// Owns and disposes its [DesktopTabController] unless an external one is
/// supplied (for tests). Signing out removes [DesktopShell] from `AuthGate`,
/// disposing the controller, keyboard handler, and all open tab subtrees.
class DesktopShell extends StatefulWidget {
  const DesktopShell({
    super.key,
    this.controller,
    this.userId,
    this.sessionCoordinator,
    this.sessionStore,
    this.verifyDocuments,
    this.onRegisterWindowCloseHandler,
    this.onRegisterWindowFocusHandler,
    this.homeBuilder,
    this.pdfBuilder,
    this.settingsBuilder,
    this.onExitRequested,
    this.isWindows,
  });

  /// Optional externally managed controller (useful for widget tests). When
  /// omitted, [DesktopShell] creates and disposes its own controller.
  final DesktopTabController? controller;

  /// Authenticated user ID scoping Windows desktop session persistence.
  /// When omitted (and [sessionCoordinator] is null), session persistence is
  /// inactive (preserving existing widget-test defaults).
  final String? userId;

  /// Optional externally managed coordinator (useful for widget tests).
  final DesktopSessionCoordinator? sessionCoordinator;

  /// Optional injectable store used when [DesktopShell] creates its own
  /// [DesktopSessionCoordinator].
  final DesktopSessionStore? sessionStore;

  /// Optional injectable document verifier used when [DesktopShell] creates
  /// its own [DesktopSessionCoordinator].
  final Future<List<Document>> Function(List<String> documentIds)?
      verifyDocuments;

  /// Registers the Windows `onWindowClose` flush callback (or `null` on
  /// dispose). Supplied by `main.dart` so `DesktopShell` avoids circular
  /// imports and tests can invoke close interception directly.
  final void Function(Future<void> Function()? handler)?
      onRegisterWindowCloseHandler;

  /// Registers the Windows `onWindowFocus` callback used for deferred offline
  /// re-verification.
  final void Function(VoidCallback? handler)? onRegisterWindowFocusHandler;

  /// Optional builder for the Home tab root (defaults to [HomeScreen]).
  final WidgetBuilder? homeBuilder;

  /// Optional builder for PDF tabs (defaults to embedded [DocumentScreen]).
  final Widget Function(BuildContext context, DesktopTab tab)? pdfBuilder;

  /// Optional builder for the Settings tab root (defaults to embedded
  /// [SettingsScreen]).
  final WidgetBuilder? settingsBuilder;

  /// Optional callback invoked when the user confirms exiting Shelf via
  /// `Ctrl+W` on Home. Defaults to `windowManager.close()`.
  final Future<void> Function()? onExitRequested;

  /// Overrides platform detection in tests. Defaults to
  /// [PlatformSupport.isWindows].
  final bool? isWindows;

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  static const Duration _unavailableNoticeDuration = Duration(seconds: 5);

  late final DesktopTabController _controller;
  late final bool _ownsController;
  DesktopSessionCoordinator? _coordinator;
  bool _ownsCoordinator = false;
  AppLifecycleListener? _lifecycleListener;

  final GlobalKey<NavigatorState> _homeNavigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'DesktopHomeNavigator');
  final GlobalKey<NavigatorState> _settingsNavigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'DesktopSettingsNavigator');

  bool _keyboardHandlerAttached = false;
  bool _windowHooksRegistered = false;
  bool _exitDialogOpen = false;
  bool _isExiting = false;

  int? _unavailableNoticeCount;
  Timer? _unavailableNoticeTimer;
  bool _showSavingNotice = false;

  bool get _isWindows => widget.isWindows ?? PlatformSupport.isWindows;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? DesktopTabController();
    _initSessionCoordinator();
    _syncKeyboardHandler();
  }

  void _initSessionCoordinator() {
    if (!_isWindows) return;

    if (widget.sessionCoordinator != null) {
      _coordinator = widget.sessionCoordinator;
      _ownsCoordinator = false;
    } else if (widget.userId != null && widget.userId!.isNotEmpty) {
      _coordinator = DesktopSessionCoordinator(
        userId: widget.userId!,
        controller: _controller,
        store: widget.sessionStore,
        verifyDocuments: widget.verifyDocuments,
        allowWindowDestroy: widget.onExitRequested,
        onDocumentsUnavailable: _showUnavailableDocumentsNotice,
      );
      _ownsCoordinator = true;
    }

    final coordinator = _coordinator;
    if (coordinator == null) return;

    _showSavingNotice = coordinator.showClosingIndicator.value;
    coordinator.showClosingIndicator.addListener(_onClosingIndicatorChanged);
    _lifecycleListener = AppLifecycleListener(
      onResume: coordinator.onWindowResumedOrFocused,
      onInactive: () => unawaited(coordinator.flushNow(reason: 'onInactive')),
      onHide: () => unawaited(coordinator.flushNow(reason: 'onHide')),
      onDetach: () => unawaited(coordinator.flushNow(reason: 'onDetach')),
    );
    widget.onRegisterWindowCloseHandler?.call(
      () => coordinator.flushAndAllowClose(reason: 'windowClose'),
    );
    widget.onRegisterWindowFocusHandler
        ?.call(coordinator.onWindowResumedOrFocused);
    _windowHooksRegistered = true;

    unawaited(coordinator.start());
  }

  void _onClosingIndicatorChanged() {
    final next = _coordinator?.showClosingIndicator.value ?? false;
    if (!mounted || _showSavingNotice == next) return;
    setState(() {
      _showSavingNotice = next;
    });
  }

  void _showUnavailableDocumentsNotice(int droppedCount) {
    if (!mounted || droppedCount <= 0) return;
    _unavailableNoticeTimer?.cancel();
    setState(() {
      _unavailableNoticeCount = droppedCount;
    });
    _unavailableNoticeTimer = Timer(_unavailableNoticeDuration, () {
      if (!mounted) return;
      setState(() {
        _unavailableNoticeCount = null;
      });
    });
  }

  void _dismissUnavailableNotice() {
    _unavailableNoticeTimer?.cancel();
    _unavailableNoticeTimer = null;
    if (_unavailableNoticeCount != null && mounted) {
      setState(() {
        _unavailableNoticeCount = null;
      });
    }
  }

  @override
  void didUpdateWidget(covariant DesktopShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncKeyboardHandler();
  }

  @override
  void dispose() {
    _unavailableNoticeTimer?.cancel();
    _unavailableNoticeTimer = null;
    if (_windowHooksRegistered) {
      widget.onRegisterWindowCloseHandler?.call(null);
      widget.onRegisterWindowFocusHandler?.call(null);
      _windowHooksRegistered = false;
    }
    _lifecycleListener?.dispose();
    _lifecycleListener = null;
    _coordinator?.showClosingIndicator.removeListener(
      _onClosingIndicatorChanged,
    );
    if (_ownsCoordinator) {
      _coordinator?.dispose();
    }
    _detachKeyboardHandler();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  void _syncKeyboardHandler() {
    if (_isWindows) {
      if (!_keyboardHandlerAttached) {
        HardwareKeyboard.instance.addHandler(_handleHardwareKey);
        _keyboardHandlerAttached = true;
      }
    } else {
      _detachKeyboardHandler();
    }
  }

  void _detachKeyboardHandler() {
    if (_keyboardHandlerAttached) {
      HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
      _keyboardHandlerAttached = false;
    }
  }

  bool _isDialogOrPopupOpen() {
    if (_exitDialogOpen) return true;
    final rootRoute = ModalRoute.of(context);
    if (rootRoute != null && !rootRoute.isCurrent) {
      return true;
    }
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext != null) {
      final focusedRoute = ModalRoute.of(focusContext);
      if (focusedRoute is PopupRoute) {
        return true;
      }
    }
    return false;
  }

  bool _isTextInputFocused() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  int? _digitForKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.digit1 ||
        key == LogicalKeyboardKey.numpad1) {
      return 1;
    }
    if (key == LogicalKeyboardKey.digit2 ||
        key == LogicalKeyboardKey.numpad2) {
      return 2;
    }
    if (key == LogicalKeyboardKey.digit3 ||
        key == LogicalKeyboardKey.numpad3) {
      return 3;
    }
    if (key == LogicalKeyboardKey.digit4 ||
        key == LogicalKeyboardKey.numpad4) {
      return 4;
    }
    if (key == LogicalKeyboardKey.digit5 ||
        key == LogicalKeyboardKey.numpad5) {
      return 5;
    }
    if (key == LogicalKeyboardKey.digit6 ||
        key == LogicalKeyboardKey.numpad6) {
      return 6;
    }
    if (key == LogicalKeyboardKey.digit7 ||
        key == LogicalKeyboardKey.numpad7) {
      return 7;
    }
    if (key == LogicalKeyboardKey.digit8 ||
        key == LogicalKeyboardKey.numpad8) {
      return 8;
    }
    if (key == LogicalKeyboardKey.digit9 ||
        key == LogicalKeyboardKey.numpad9) {
      return 9;
    }
    return null;
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (!mounted || !_isWindows) return false;
    if (event is! KeyDownEvent) return false;

    final keyboard = HardwareKeyboard.instance;
    // Ignore Alt/Meta chords so AltGr and system shortcuts are untouched.
    if (!keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return false;
    }

    // Never interfere with dialogs, popup menus, or editable text fields.
    if (_isDialogOrPopupOpen() || _isTextInputFocused()) {
      return false;
    }

    final key = event.logicalKey;
    final shift = keyboard.isShiftPressed;

    if (key == LogicalKeyboardKey.keyT) {
      if (shift) {
        _controller.reopenLastClosedTab();
      } else {
        _controller.focusHomeTab();
      }
      return true;
    }

    if (key == LogicalKeyboardKey.keyW && !shift) {
      if (_controller.activeTab.isHome) {
        _promptExitApp();
      } else if (_controller.isActiveTabInPair) {
        // Confirmed W7 rule: first Ctrl+W in paired view exits split and keeps
        // both PDF tabs open with the focused pane active full-width.
        _controller.exitSplit();
      } else {
        _controller.closeTab(_controller.activeTabId);
      }
      return true;
    }

    if (key == LogicalKeyboardKey.tab) {
      if (shift) {
        _controller.activatePreviousTab();
      } else {
        _controller.activateNextTab();
      }
      return true;
    }

    if (!shift) {
      final number = _digitForKey(key);
      if (number != null) {
        _controller.activateTabAtNumber(number);
        return true;
      }
    }

    return false;
  }

  Future<void> _promptExitApp() async {
    if (_exitDialogOpen || _isExiting || !mounted) return;
    _exitDialogOpen = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Exit Shelf?'),
          content: const Text(
            'Any open PDF tabs will be closed when you exit.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Exit'),
            ),
          ],
        ),
      );
      if (confirmed == true && mounted && !_isExiting) {
        _isExiting = true;
        try {
          final coordinator = _coordinator;
          if (coordinator != null) {
            await coordinator.flushAndAllowClose(
              reason: 'ctrlW',
              exitAction: widget.onExitRequested,
            );
          } else {
            final exitAction =
                widget.onExitRequested ?? () => windowManager.close();
            await exitAction();
          }
        } catch (_) {
          _isExiting = false;
          rethrow;
        }
      }
    } finally {
      _exitDialogOpen = false;
    }
  }

  String _displayTitleForTab(DesktopTab tab, Map<String, int> duplicates) {
    final dup = duplicates[tab.id];
    return dup != null ? '${tab.title} #$dup' : tab.title;
  }

  Widget _buildSinglePaneSplitAction({
    required BuildContext context,
    required DesktopTab tab,
    required List<DesktopTab> openPdfTabs,
    required Map<String, int> duplicateNumbers,
    required bool canStartSplit,
  }) {
    final c = context.colors;
    final style = context.textStyles.metadata(c).copyWith(color: c.textPrimary);
    final candidates = openPdfTabs
        .where((candidate) => candidate.id != tab.id)
        .toList(growable: false);
    final hasCandidates = candidates.isNotEmpty;
    final enabled = canStartSplit && hasCandidates;
    final tooltip = !canStartSplit
        ? 'Widen window to 860px to use split view'
        : (!hasCandidates
            ? 'Open another PDF tab to use split view'
            : 'Split view');

    if (!enabled) {
      return Tooltip(
        message: tooltip,
        waitDuration: const Duration(milliseconds: 450),
        child: Semantics(
          button: true,
          enabled: false,
          label: tooltip,
          excludeSemantics: true,
          child: SizedBox(
            width: 32,
            height: 32,
            child: Icon(
              Icons.vertical_split_outlined,
              size: 18,
              color: c.textPrimary.withValues(alpha: 0.35),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: 32,
      height: 32,
      child: PopupMenuButton<String>(
        key: ValueKey('pdf-toolbar-split-${tab.id}'),
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        iconSize: 18,
        position: PopupMenuPosition.under,
        color: c.surface,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(color: c.border, width: 1),
        ),
        icon: Icon(Icons.vertical_split_outlined, color: c.textPrimary),
        onSelected: (otherTabId) => _controller.pairWithActiveTab(otherTabId),
        itemBuilder: (context) => [
          for (final candidate in candidates)
            PopupMenuItem<String>(
              key: ValueKey('pdf-split-option-${candidate.id}'),
              value: candidate.id,
              height: 36,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.picture_as_pdf_outlined,
                    size: 16,
                    color: c.textPrimary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      _displayTitleForTab(candidate, duplicateNumbers),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'p. ${candidate.pdfState?.page ?? 1}',
                    style: style.copyWith(
                      fontSize: 11.5,
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTabContent(
    BuildContext context,
    DesktopTab tab, {
    required bool isActivePane,
    required bool manageAutofocus,
    required VoidCallback? onPaneFocused,
    required Widget? splitHeader,
    required Widget? splitToolbarAction,
    required bool showDisabledSplitInOverflow,
  }) {
    switch (tab.kind) {
      case DesktopTabKind.home:
        return Navigator(
          key: _homeNavigatorKey,
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/'),
            builder: widget.homeBuilder ?? (_) => const HomeScreen(),
          ),
        );
      case DesktopTabKind.pdf:
        if (widget.pdfBuilder != null) {
          final customBody = widget.pdfBuilder!(context, tab);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              splitHeader ?? const SizedBox.shrink(),
              Expanded(child: customBody),
            ],
          );
        }
        return DocumentScreen(
          document: tab.document!,
          roomCreatedBy: tab.roomCreatedBy ?? '',
          embeddedInTab: true,
          tabId: tab.id,
          initialPdfState: tab.pdfState,
          isActivePane: isActivePane,
          manageAutofocus: manageAutofocus,
          onPaneFocused: onPaneFocused,
          splitHeader: splitHeader,
          splitToolbarAction: splitToolbarAction,
          showDisabledSplitInOverflow: showDisabledSplitInOverflow,
          onPdfStateChanged: (nextState) {
            final changed = _controller.updatePdfState(
              tab.id,
              (_) => nextState,
              notify: false,
            );
            if (changed) {
              _coordinator?.scheduleSilentSave();
            }
          },
          onDocumentUpdated: (updated) => _controller.updateDocument(updated),
          registerSnapshotProvider: (tabId, provider) =>
              _controller.registerPdfStateSnapshotProvider(tabId, provider),
          unregisterSnapshotProvider: (tabId, provider) =>
              _controller.unregisterPdfStateSnapshotProvider(tabId, provider),
        );
      case DesktopTabKind.settings:
        return Navigator(
          key: _settingsNavigatorKey,
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/settings'),
            builder: widget.settingsBuilder ??
                (_) => const SettingsScreen(embeddedInTab: true),
          ),
        );
    }
  }

  Positioned _buildStackTabPane({
    required BuildContext context,
    required DesktopTab tab,
    required List<DesktopTab> openPdfTabs,
    required Map<String, int> duplicateNumbers,
    required String activeId,
    required String? leftId,
    required String? rightId,
    required bool showSideBySide,
    required bool showNarrowCollapsed,
    required bool canSplitWidth,
    required double totalWidth,
    required double totalHeight,
    required double leftWidth,
    required double rightLeft,
    required double rightWidth,
  }) {
    final isLeft = tab.id == leftId;
    final isRight = tab.id == rightId;
    final isInPair = isLeft || isRight;
    final isVisibleSideBySide = showSideBySide && isInPair;
    final isVisibleSingle = !showSideBySide && tab.id == activeId;
    final isVisible = isVisibleSideBySide || isVisibleSingle;
    final isFocusedPane = isVisibleSideBySide
        ? (isInPair && tab.id == activeId)
        : (tab.id == activeId);
    final DesktopSplitPane? pane = isLeft
        ? DesktopSplitPane.left
        : (isRight ? DesktopSplitPane.right : null);

    final double paneLeft =
        isVisibleSideBySide && isRight ? rightLeft : 0.0;
    final double paneWidth = isVisibleSideBySide
        ? (isLeft ? leftWidth : rightWidth)
        : totalWidth;

    final bool showHeader =
        tab.isPdf &&
        pane != null &&
        (isVisibleSideBySide || (showNarrowCollapsed && tab.id == activeId));
    final Widget? splitHeader = showHeader
        ? DesktopSplitPaneHeader(
            pane: pane,
            tab: tab,
            openPdfTabs: openPdfTabs,
            duplicateNumbers: duplicateNumbers,
            otherPaneTabId: isLeft ? (rightId ?? '') : (leftId ?? ''),
            isActivePane: isFocusedPane,
            onSelectTab: (nextTabId) =>
                _controller.replacePaneTab(pane, nextTabId),
            onCloseTab: () => _controller.closeTab(tab.id),
            onExitSplit: (isRight || showNarrowCollapsed)
                ? _controller.exitSplit
                : null,
            showNarrowHint: showNarrowCollapsed && tab.id == activeId,
          )
        : null;

    final bool showSinglePaneSplit =
        tab.isPdf && !isVisibleSideBySide && !showNarrowCollapsed;
    final Widget? splitToolbarAction = showSinglePaneSplit
        ? _buildSinglePaneSplitAction(
            context: context,
            tab: tab,
            openPdfTabs: openPdfTabs,
            duplicateNumbers: duplicateNumbers,
            canStartSplit: canSplitWidth,
          )
        : null;

    return Positioned(
      key: ValueKey('tab-pane-${tab.id}'),
      left: paneLeft,
      top: 0,
      width: paneWidth,
      height: totalHeight,
      child: Offstage(
        offstage: !isVisible,
        child: TickerMode(
          enabled: isVisible,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (isVisibleSideBySide && !isFocusedPane && pane != null)
                ? (_) => _controller.focusPane(pane)
                : null,
            child: ExcludeFocus(
              excluding: !isFocusedPane,
              child: _buildTabContent(
                context,
                tab,
                isActivePane: isFocusedPane,
                manageAutofocus: !isVisibleSideBySide,
                onPaneFocused: (isVisibleSideBySide && pane != null)
                    ? () => _controller.focusPane(pane)
                    : null,
                splitHeader: splitHeader,
                splitToolbarAction: splitToolbarAction,
                showDisabledSplitInOverflow:
                    showSinglePaneSplit && !canSplitWidth,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_isWindows) {
      return widget.homeBuilder?.call(context) ?? const HomeScreen();
    }

    return DesktopTabScope(
      controller: _controller,
      child: Material(
        color: context.colors.background,
        child: LayoutBuilder(
          builder: (context, rootConstraints) {
            final bool canStartSplit =
                rootConstraints.maxWidth >= kMinSplitWindowWidth;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DesktopTabStrip(
                  controller: _controller,
                  isWindows: true,
                  canStartSplit: canStartSplit,
                ),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ListenableBuilder(
                        listenable: _controller,
                        builder: (context, _) {
                          return LayoutBuilder(
                            builder: (context, constraints) {
                              final tabs = _controller.tabs;
                              final activeId = _controller.activeTabId;
                              final openPdfTabs = tabs
                                  .where((t) => t.isPdf)
                                  .toList(growable: false);
                              final duplicateNumbers =
                                  _controller.pdfDuplicateNumbers();
                              final isActiveTabInPair =
                                  _controller.isActiveTabInPair;
                              final totalWidth = constraints.maxWidth;
                              final totalHeight = constraints.maxHeight;
                              final canSplitWidth =
                                  totalWidth >= kMinSplitWindowWidth;
                              final showSideBySide =
                                  isActiveTabInPair && canSplitWidth;
                              final showNarrowCollapsed =
                                  isActiveTabInPair && !canSplitWidth;
                              final leftId = _controller.leftTabId;
                              final rightId = _controller.rightTabId;

                              final usableWidth =
                                  (totalWidth - kSplitDividerWidth)
                                      .clamp(0.0, double.infinity);
                              final minRatio = canSplitWidth && usableWidth > 0
                                  ? (kMinSplitPaneWidth / usableWidth).clamp(
                                      DesktopTabController.minSplitRatio,
                                      0.5,
                                    )
                                  : DesktopTabController.minSplitRatio;
                              final maxRatio = canSplitWidth
                                  ? (1.0 - minRatio).clamp(
                                      0.5,
                                      DesktopTabController.maxSplitRatio,
                                    )
                                  : DesktopTabController.maxSplitRatio;
                              final effectiveRatio = _controller.splitRatio
                                  .clamp(minRatio, maxRatio);
                              final leftWidth = showSideBySide
                                  ? usableWidth * effectiveRatio
                                  : totalWidth;
                              final rightLeft = showSideBySide
                                  ? leftWidth + kSplitDividerWidth
                                  : 0.0;
                              final rightWidth = showSideBySide
                                  ? (totalWidth - rightLeft)
                                      .clamp(0.0, totalWidth)
                                  : totalWidth;

                              // Keep every tab in the same keyed Stack with
                              // identical Positioned -> Offstage wrapper depth
                              // so entering/exiting split, swapping selectors,
                              // focusing panes, or resizing never disposes or
                              // reloads PdfViewer.
                              return Stack(
                                fit: StackFit.expand,
                                children: [
                                  for (final tab in tabs)
                                    _buildStackTabPane(
                                      context: context,
                                      tab: tab,
                                      openPdfTabs: openPdfTabs,
                                      duplicateNumbers: duplicateNumbers,
                                      activeId: activeId,
                                      leftId: leftId,
                                      rightId: rightId,
                                      showSideBySide: showSideBySide,
                                      showNarrowCollapsed: showNarrowCollapsed,
                                      canSplitWidth: canSplitWidth,
                                      totalWidth: totalWidth,
                                      totalHeight: totalHeight,
                                      leftWidth: leftWidth,
                                      rightLeft: rightLeft,
                                      rightWidth: rightWidth,
                                    ),
                                  if (showSideBySide)
                                    Positioned(
                                      key: const ValueKey('split-pane-divider'),
                                      left: leftWidth,
                                      top: 0,
                                      width: kSplitDividerWidth,
                                      height: totalHeight,
                                      child: Semantics(
                                        label: 'Resize split panes',
                                        hint:
                                            'Drag horizontally to resize panes, or double-click to reset',
                                        child: MouseRegion(
                                          cursor: SystemMouseCursors
                                              .resizeLeftRight,
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onDoubleTap: () => _controller
                                                .setSplitRatio(
                                              DesktopTabController
                                                  .defaultSplitRatio,
                                            ),
                                            onHorizontalDragUpdate: (details) {
                                              if (usableWidth <= 0) return;
                                              final nextRatio = (leftWidth +
                                                      details.delta.dx) /
                                                  usableWidth;
                                              _controller.setSplitRatio(
                                                nextRatio.clamp(
                                                  minRatio,
                                                  maxRatio,
                                                ),
                                              );
                                            },
                                            child: ColoredBox(
                                              color: context.colors.background,
                                              child: Center(
                                                child: Container(
                                                  width: 1,
                                                  height: double.infinity,
                                                  color: context.colors.border,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          );
                        },
                      ),
                  if (_unavailableNoticeCount != null)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 16,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Material(
                          key: const ValueKey('session-unavailable-notice'),
                          elevation: 4,
                          color: context.colors.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: context.colors.border),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    _unavailableNoticeCount == 1
                                        ? '1 document from your last session is no longer available.'
                                        : '$_unavailableNoticeCount documents from your last session are no longer available.',
                                    style: TextStyle(
                                      color: context.colors.textPrimary,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                IconButton(
                                  icon: Icon(
                                    Icons.close,
                                    size: 16,
                                    color: context.colors.textSecondary,
                                  ),
                                  tooltip: 'Dismiss',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _dismissUnavailableNotice,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_showSavingNotice)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 16,
                      child: IgnorePointer(
                        ignoring: true,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Semantics(
                            liveRegion: true,
                            label: 'Saving session',
                            child: Material(
                              key: const ValueKey('session-saving-notice'),
                              elevation: 4,
                              color: context.colors.surface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(color: context.colors.border),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: context.colors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      'Saving session…',
                                      style: TextStyle(
                                        color: context.colors.textPrimary,
                                        fontSize: 13,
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
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

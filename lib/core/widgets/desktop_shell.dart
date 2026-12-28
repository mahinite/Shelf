import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../../features/documents/models/document.dart';
import '../../features/documents/screens/document_screen.dart';
import '../../features/home/screens/home_screen.dart';
import '../../features/settings/screens/settings_screen.dart';
import '../platform/platform_support.dart';
import '../tabs/desktop_session_coordinator.dart';
import '../tabs/desktop_session_store.dart';
import '../tabs/desktop_tab.dart';
import '../tabs/desktop_tab_controller.dart';
import '../tabs/desktop_tab_scope.dart';
import '../theme/shelf_colors.dart';
import 'desktop_tab_strip.dart';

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

  Widget _buildTabContent(BuildContext context, DesktopTab tab) {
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
          return widget.pdfBuilder!(context, tab);
        }
        return DocumentScreen(
          document: tab.document!,
          roomCreatedBy: tab.roomCreatedBy ?? '',
          embeddedInTab: true,
          tabId: tab.id,
          initialPdfState: tab.pdfState,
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

  @override
  Widget build(BuildContext context) {
    if (!_isWindows) {
      return widget.homeBuilder?.call(context) ?? const HomeScreen();
    }

    return DesktopTabScope(
      controller: _controller,
      child: Material(
        color: context.colors.background,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DesktopTabStrip(
              controller: _controller,
              isWindows: true,
            ),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ListenableBuilder(
                    listenable: _controller,
                    builder: (context, _) {
                      final tabs = _controller.tabs;
                      final activeId = _controller.activeTabId;

                      // Use Stack of directly keyed Offstage panes rather than
                      // IndexedStack so Flutter reconciles tab elements by tab ID
                      // when inserting beside the active tab or reordering (instead
                      // of wrapping children in unkeyed positional slots).
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          for (final tab in tabs)
                            Offstage(
                              key: ValueKey('tab-pane-${tab.id}'),
                              offstage: tab.id != activeId,
                              child: TickerMode(
                                enabled: tab.id == activeId,
                                child: IgnorePointer(
                                  ignoring: tab.id != activeId,
                                  child: ExcludeFocus(
                                    excluding: tab.id != activeId,
                                    child: _buildTabContent(context, tab),
                                  ),
                                ),
                              ),
                            ),
                        ],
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
        ),
      ),
    );
  }
}

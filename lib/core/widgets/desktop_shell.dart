import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../../features/documents/screens/document_screen.dart';
import '../../features/home/screens/home_screen.dart';
import '../../features/settings/screens/settings_screen.dart';
import '../platform/platform_support.dart';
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
    this.homeBuilder,
    this.pdfBuilder,
    this.settingsBuilder,
    this.onExitRequested,
    this.isWindows,
  });

  /// Optional externally managed controller (useful for widget tests). When
  /// omitted, [DesktopShell] creates and disposes its own controller.
  final DesktopTabController? controller;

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
  late final DesktopTabController _controller;
  late final bool _ownsController;

  final GlobalKey<NavigatorState> _homeNavigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'DesktopHomeNavigator');
  final GlobalKey<NavigatorState> _settingsNavigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'DesktopSettingsNavigator');

  bool _keyboardHandlerAttached = false;
  bool _exitDialogOpen = false;
  bool _isExiting = false;

  bool get _isWindows => widget.isWindows ?? PlatformSupport.isWindows;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? DesktopTabController();
    _syncKeyboardHandler();
  }

  @override
  void didUpdateWidget(covariant DesktopShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncKeyboardHandler();
  }

  @override
  void dispose() {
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
          final exitAction =
              widget.onExitRequested ?? () => windowManager.close();
          await exitAction();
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
          onPdfStateChanged: (nextState) => _controller.updatePdfState(
            tab.id,
            (_) => nextState,
            notify: false,
          ),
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
              child: ListenableBuilder(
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
            ),
          ],
        ),
      ),
    );
  }
}

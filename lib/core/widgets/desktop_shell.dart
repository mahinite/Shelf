import 'package:flutter/material.dart';

import '../../features/documents/screens/document_screen.dart';
import '../../features/home/screens/home_screen.dart';
import '../../features/settings/screens/settings_screen.dart';
import '../platform/platform_support.dart';
import '../tabs/desktop_tab.dart';
import '../tabs/desktop_tab_controller.dart';
import '../tabs/desktop_tab_scope.dart';
import '../theme/shelf_colors.dart';
import 'desktop_tab_strip.dart';

/// Authenticated Windows desktop shell hosting the persistent tab strip and
/// retained content for Home, PDF tabs, and the singleton Settings tab.
///
/// Owns and disposes its [DesktopTabController] unless an external one is
/// supplied (for tests). Signing out removes [DesktopShell] from `AuthGate`,
/// disposing the controller and all open tab subtrees cleanly.
class DesktopShell extends StatefulWidget {
  const DesktopShell({
    super.key,
    this.controller,
    this.homeBuilder,
    this.pdfBuilder,
    this.settingsBuilder,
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

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? DesktopTabController();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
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
    final bool windows = widget.isWindows ?? PlatformSupport.isWindows;
    if (!windows) {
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

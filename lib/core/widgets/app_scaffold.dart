import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/haptic_service.dart';
import '../services/library_refresh.dart';
import '../theme/app_text_styles.dart';
import '../theme/notebook_background.dart';
import '../theme/shelf_colors.dart';
import 'bottom_action_bar.dart';
import 'desktop_breadcrumbs.dart';
import '../../features/settings/screens/settings_screen.dart';
import '../../features/documents/screens/scan_config_screen.dart';
import '../tabs/desktop_tab_scope.dart';
import '../../core/platform/platform_support.dart';
import '../../core/platform/scanner.dart';

/// Shared scaffold for every screen past login: subtle grid background,
/// a plain back-enabled app bar, and the persistent bottom action bar.
/// Kept as one small widget rather than a navigation package/controller —
/// there's no shared state to manage, just a consistent shell.
class AppScaffold extends StatelessWidget {
  const AppScaffold({
    super.key,
    required this.title,
    required this.body,
    this.showBackButton = false,
    this.actions,
    this.showSettingsAction = true,
    this.onSettingsTap,
    this.breadcrumbs,
    this.isWindows,
  });

  final String title;
  final Widget body;
  final bool showBackButton;
  final List<Widget>? actions;

  /// Whether to show the top-right Settings button on Windows. Set to false on
  /// Settings itself and its sub-screens so users cannot push duplicates.
  final bool showSettingsAction;

  /// Optional override for Settings navigation (defaults to pushing
  /// [SettingsScreen]). Useful for tests and future desktop tab integration.
  final VoidCallback? onSettingsTap;

  /// Optional library navigation breadcrumbs rendered on Windows only. Leave
  /// null on non-library screens such as Settings and the PDF reader.
  final List<BreadcrumbItem>? breadcrumbs;

  /// Overrides platform detection in tests. Defaults to
  /// [PlatformSupport.isWindows].
  final bool? isWindows;

  void _goHome(BuildContext context) {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

Future<void> _handleScanTap(BuildContext context) async {
  if (kDebugMode) {
    debugPrint('[scan] _handleScanTap ENTERED, context.mounted=${context.mounted}');
  }
  final scanner = ScannerImpl();
  await runScanFlow(
    scan: () async {
      final imagePaths = await scanner.scanDocument(pageLimit: 100);
      if (kDebugMode) {
        debugPrint('[scan] scanner returned. imagePaths==null? ${imagePaths == null}.count=${imagePaths?.length}');
        if (imagePaths == null || imagePaths.isEmpty) {
          debugPrint('[scan] no images -> user cancelled or unsupported, returning');
        } else {
          debugPrint('[scan] imagePaths count=${imagePaths.length}');
        }
      }
      return imagePaths;
    },
    openConfig: (imagePaths) async {
      if (!context.mounted) {
        if (kDebugMode) {
          debugPrint('[scan] context not mounted before push -> returning');
        }
        return null;
      }
      if (kDebugMode) {
        debugPrint('[scan] calling Navigator.of(context).push(MaterialPageRoute(builder: ScanConfigScreen))');
      }
      return Navigator.of(context).push<LibraryChangeEvent>(
        MaterialPageRoute(
          builder: (_) => ScanConfigScreen(imagePaths: imagePaths),
        ),
      );
    },
    bus: LibraryRefreshBus.instance,
  );
}

  void _goToSettings(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );
  }

  bool _canGoBack(BuildContext context) {
    final route = ModalRoute.of(context);
    return route != null && route.isCurrent && Navigator.of(context).canPop();
  }

  void _handleBack(BuildContext context) {
    if (_canGoBack(context)) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool windows = isWindows ?? PlatformSupport.isWindows;
    final bool canScan = !windows && PlatformSupport.supportsScan;
    final bool isDesktop = isWindows ?? PlatformSupport.isDesktop;
    final bool enableBackShortcuts = showBackButton && isDesktop;

    final Widget content = windows && breadcrumbs != null && breadcrumbs!.isNotEmpty
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DesktopBreadcrumbs(
                items: breadcrumbs!,
                isWindows: true,
              ),
              Expanded(child: body),
            ],
          )
        : body;

    Widget child = NotebookBackground(child: content);

    if (enableBackShortcuts) {
      child = CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              _handleBack(context),
          const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): () =>
              _handleBack(context),
        },
        child: FocusScope(
          autofocus: true,
          child: child,
        ),
      );
    }

    final bool canDismiss = showBackButton &&
        (ModalRoute.of(context)?.impliesAppBarDismissal ?? false);
    final bool useAndroidBackButton =
        canDismiss && !windows && PlatformSupport.isAndroid;

    final VoidCallback openSettings = onSettingsTap ??
        () {
          final tabController =
              windows ? DesktopTabScope.maybeOf(context) : null;
          if (tabController != null) {
            tabController.openSettings();
          } else {
            _goToSettings(context);
          }
        };

    final List<Widget>? resolvedActions = windows && showSettingsAction
        ? [
            ...?actions,
            IconButton(
              icon: const Icon(Icons.settings_outlined),
              tooltip: 'Settings',
              color: context.colors.textPrimary,
              onPressed: openSettings,
            ),
          ]
        : actions;

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: showBackButton && !useAndroidBackButton,
        leading: useAndroidBackButton
            ? BackButton(
                onPressed: () {
                  HapticService.instance.selection();
                  Navigator.of(context).maybePop();
                },
              )
            : null,
        iconTheme: IconThemeData(color: context.colors.textPrimary),
        title: Text(title, style: context.textStyles.sectionTitle(context.colors)),
        actions: resolvedActions,
      ),
      body: child,
      bottomNavigationBar: windows
          ? null
          : BottomActionBar(
              onHomeTap: () {
                HapticService.instance.selection();
                _goHome(context);
              },
              onScanTap: canScan
                  ? () {
                      HapticService.instance.action();
                      _handleScanTap(context);
                    }
                  : () {},
              onSettingsTap: () {
                HapticService.instance.selection();
                openSettings();
              },
              showScan: canScan,
            ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/core/navigation/shelf_page_route.dart';
import 'package:shelf/core/services/library_refresh.dart';
import 'package:shelf/core/theme/app_text_styles.dart';
import 'package:shelf/core/theme/app_theme.dart';

Widget _buildTestApp({
  required GlobalKey<NavigatorState> navigatorKey,
  Widget? home,
  bool disableAnimations = false,
}) {
  return MaterialApp(
    navigatorKey: navigatorKey,
    theme: AppTheme.theme,
    builder: (context, child) {
      return MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: disableAnimations,
        ),
        child: child ?? const SizedBox.shrink(),
      );
    },
    home: home ?? const Scaffold(body: Center(child: Text('Home Screen'))),
  );
}

class _RefreshOnReturnHarness extends StatefulWidget {
  const _RefreshOnReturnHarness({
    required this.bus,
    required this.onRefresh,
  });

  final LibraryRefreshBus bus;
  final VoidCallback onRefresh;

  @override
  State<_RefreshOnReturnHarness> createState() =>
      _RefreshOnReturnHarnessState();
}

class _RefreshOnReturnHarnessState extends State<_RefreshOnReturnHarness> {
  bool _needsRefresh = false;

  @override
  void initState() {
    super.initState();
    widget.bus.addListener(_onLibraryChanged);
  }

  @override
  void dispose() {
    widget.bus.removeListener(_onLibraryChanged);
    super.dispose();
  }

  void _onLibraryChanged() {
    if (!mounted) return;
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? false;
    if (isCurrent) {
      _needsRefresh = false;
      widget.onRefresh();
    } else {
      _needsRefresh = true;
    }
  }

  Future<void> _openChild() async {
    final result = await Navigator.of(context).push<bool>(
      buildShelfPageRoute<bool>(
        useAndroidTransition: true,
        builder: (context) => Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Child Screen'),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Back'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('Back With Flag'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted && (result == true || _needsRefresh)) {
      _needsRefresh = false;
      widget.onRefresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          onPressed: _openChild,
          child: const Text('Open Child'),
        ),
      ),
    );
  }
}

void main() {
  late bool previousUseGoogleFonts;

  setUpAll(() {
    previousUseGoogleFonts = AppTextStyles.useGoogleFonts;
    AppTextStyles.useGoogleFonts = false;
  });

  tearDownAll(() {
    AppTextStyles.useGoogleFonts = previousUseGoogleFonts;
  });

  group('ShelfPageRoute platform gating and approved parameters', () {
    test('returns ShelfPageRoute on Android and MaterialPageRoute otherwise',
        () {
      final androidRoute = buildShelfPageRoute<bool>(
        useAndroidTransition: true,
        builder: (_) => const SizedBox.shrink(),
      );
      expect(androidRoute, isA<ShelfPageRoute<bool>>());
      expect(androidRoute, isA<MaterialPageRoute<bool>>());

      final windowsRoute = buildShelfPageRoute<bool>(
        useAndroidTransition: false,
        builder: (_) => const SizedBox.shrink(),
      );
      expect(windowsRoute, isA<MaterialPageRoute<bool>>());
      expect(windowsRoute, isNot(isA<ShelfPageRoute<bool>>()));

      expect(ShelfPageRoute.forwardDuration, const Duration(milliseconds: 220));
      expect(ShelfPageRoute.reverseDuration, const Duration(milliseconds: 190));
      expect(ShelfPageRoute.initialOffset, const Offset(0.06, 0.0));
      expect(ShelfPageRoute.motionCurve, Curves.easeOutCubic);
    });
  });

  group('ShelfPageRoute transitions and navigation', () {
    testWidgets(
        'animates forward with fade + subtle horizontal slide and no blur',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_buildTestApp(navigatorKey: navKey));

      final route = buildShelfPageRoute<bool>(
        useAndroidTransition: true,
        builder: (_) => const Scaffold(
          body: Center(child: Text('Room Screen')),
        ),
      );
      navKey.currentState!.push(route);

      await tester.pump();
      await tester.pump();
      expect(find.byType(BackdropFilter), findsNothing);

      final fadeFinder = find.ancestor(
        of: find.text('Room Screen'),
        matching: find.byType(FadeTransition),
      );
      final slideFinder = find.ancestor(
        of: find.text('Room Screen'),
        matching: find.byType(SlideTransition),
      );
      expect(fadeFinder, findsOneWidget);
      expect(slideFinder, findsOneWidget);

      // Start of transition.
      expect(tester.widget<FadeTransition>(fadeFinder).opacity.value, 0.0);
      expect(
        tester.widget<SlideTransition>(slideFinder).position.value,
        equals(ShelfPageRoute.initialOffset),
      );

      // Midpoint of 220ms forward duration.
      await tester.pump(const Duration(milliseconds: 110));
      final midOpacity =
          tester.widget<FadeTransition>(fadeFinder).opacity.value;
      final midOffset =
          tester.widget<SlideTransition>(slideFinder).position.value;
      expect(midOpacity, greaterThan(0.0));
      expect(midOpacity, lessThan(1.0));
      expect(midOffset.dx, greaterThan(0.0));
      expect(midOffset.dx, lessThan(ShelfPageRoute.initialOffset.dx));
      expect(midOffset.dy, equals(0.0));

      // Settled end state.
      await tester.pumpAndSettle();
      expect(tester.widget<FadeTransition>(fadeFinder).opacity.value, 1.0);
      expect(
        tester.widget<SlideTransition>(slideFinder).position.value,
        equals(Offset.zero),
      );
    });

    testWidgets('reverses smoothly on pop and preserves return value',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_buildTestApp(navigatorKey: navKey));

      final resultFuture = navKey.currentState!.push<bool>(
        buildShelfPageRoute<bool>(
          useAndroidTransition: true,
          builder: (_) => const Scaffold(
            body: Center(child: Text('Room Screen')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      navKey.currentState!.pop(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 95));

      final fadeFinder = find.ancestor(
        of: find.text('Room Screen'),
        matching: find.byType(FadeTransition),
      );
      final slideFinder = find.ancestor(
        of: find.text('Room Screen'),
        matching: find.byType(SlideTransition),
      );
      final revOpacity =
          tester.widget<FadeTransition>(fadeFinder).opacity.value;
      final revOffset =
          tester.widget<SlideTransition>(slideFinder).position.value;
      expect(revOpacity, greaterThan(0.0));
      expect(revOpacity, lessThan(1.0));
      expect(revOffset.dx, greaterThan(0.0));
      expect(revOffset.dx, lessThan(ShelfPageRoute.initialOffset.dx));

      await tester.pumpAndSettle();
      expect(await resultFuture, isTrue);
      expect(find.text('Room Screen'), findsNothing);
      expect(find.text('Home Screen'), findsOneWidget);
    });

    testWidgets('supports system back via maybePop', (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_buildTestApp(navigatorKey: navKey));

      navKey.currentState!.push<bool>(
        buildShelfPageRoute<bool>(
          useAndroidTransition: true,
          builder: (_) => const Scaffold(
            body: Center(child: Text('Room Screen')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final popped = await navKey.currentState!.maybePop();
      expect(popped, isTrue);
      await tester.pumpAndSettle();

      expect(find.text('Room Screen'), findsNothing);
      expect(find.text('Home Screen'), findsOneWidget);
    });

    testWidgets('omits fade and slide when reduced motion is enabled',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        _buildTestApp(
          navigatorKey: navKey,
          disableAnimations: true,
        ),
      );

      navKey.currentState!.push<bool>(
        buildShelfPageRoute<bool>(
          useAndroidTransition: true,
          builder: (_) => const Scaffold(
            body: Center(child: Text('Room Screen')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Room Screen'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('Room Screen'),
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: find.text('Room Screen'),
          matching: find.byType(SlideTransition),
        ),
        findsNothing,
      );

      await tester.pumpAndSettle();
      navKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('Home Screen'), findsOneWidget);
    });

    testWidgets(
        'pushing full Home -> Room -> Subject -> Chapter -> PDF chain stays settled without stacking',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_buildTestApp(navigatorKey: navKey));

      for (final label in [
        'Room Screen',
        'Subject Screen',
        'Chapter Screen',
        'PDF Screen',
      ]) {
        navKey.currentState!.push(
          buildShelfPageRoute<void>(
            useAndroidTransition: true,
            builder: (_) => Scaffold(body: Center(child: Text(label))),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(label), findsOneWidget);
        expect(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(FadeTransition),
          ),
          findsOneWidget,
        );
      }

      // Pop back through every level and verify each returns settled.
      for (final expectedBack in [
        'Chapter Screen',
        'Subject Screen',
        'Room Screen',
      ]) {
        navKey.currentState!.pop();
        await tester.pumpAndSettle();
        expect(find.text(expectedBack), findsOneWidget);
        expect(
          tester
              .widget<FadeTransition>(
                find.ancestor(
                  of: find.text(expectedBack),
                  matching: find.byType(FadeTransition),
                ),
              )
              .opacity
              .value,
          equals(1.0),
        );
        expect(
          tester
              .widget<SlideTransition>(
                find.ancestor(
                  of: find.text(expectedBack),
                  matching: find.byType(SlideTransition),
                ),
              )
              .position
              .value,
          equals(Offset.zero),
        );
      }

      navKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('Home Screen'), findsOneWidget);
    });

    testWidgets(
        'pushing a standard MaterialPageRoute child does not stack Room transition',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_buildTestApp(navigatorKey: navKey));

      navKey.currentState!.push<bool>(
        buildShelfPageRoute<bool>(
          useAndroidTransition: true,
          builder: (_) => const Scaffold(
            body: Center(child: Text('Room Screen')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      navKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(
            body: Center(child: Text('Room Members Screen')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Room Members Screen'), findsOneWidget);

      navKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('Room Screen'), findsOneWidget);
      expect(
        tester
            .widget<FadeTransition>(
              find.ancestor(
                of: find.text('Room Screen'),
                matching: find.byType(FadeTransition),
              ),
            )
            .opacity
            .value,
        equals(1.0),
      );

      navKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('Home Screen'), findsOneWidget);
    });

    testWidgets(
        'preserves deferred refresh and boolean return flag after pop',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final bus = LibraryRefreshBus();
      var refreshes = 0;

      await tester.pumpWidget(
        _buildTestApp(
          navigatorKey: navKey,
          home: _RefreshOnReturnHarness(
            bus: bus,
            onRefresh: () => refreshes++,
          ),
        ),
      );

      // Deferred refresh triggered by bus while child route is active.
      await tester.tap(find.text('Open Child'));
      await tester.pumpAndSettle();
      bus.notify(
        const LibraryChangeEvent.documentCreated(chapterId: 'ch-1'),
        source: Object(),
      );
      expect(refreshes, equals(0));

      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(refreshes, equals(1));

      // Return value `true` triggers refresh directly.
      await tester.tap(find.text('Open Child'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back With Flag'));
      await tester.pumpAndSettle();
      expect(refreshes, equals(2));
    });
  });
}

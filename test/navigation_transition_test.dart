import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/core/navigation/shelf_page_route.dart';
import 'package:shelf/core/theme/app_text_styles.dart';
import 'package:shelf/core/theme/app_theme.dart';

Widget _buildTestApp({
  required GlobalKey<NavigatorState> navigatorKey,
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
    home: const Scaffold(body: Center(child: Text('Home Screen'))),
  );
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

  group('ShelfPreviewPageRoute platform gating', () {
    test('returns ShelfPreviewPageRoute on Android and MaterialPageRoute otherwise',
        () {
      final androidRoute = buildShelfPreviewRoute<bool>(
        useAndroidTransition: true,
        builder: (_) => const SizedBox.shrink(),
      );
      expect(androidRoute, isA<ShelfPreviewPageRoute<bool>>());
      expect(androidRoute, isA<MaterialPageRoute<bool>>());

      final windowsRoute = buildShelfPreviewRoute<bool>(
        useAndroidTransition: false,
        builder: (_) => const SizedBox.shrink(),
      );
      expect(windowsRoute, isA<MaterialPageRoute<bool>>());
      expect(windowsRoute, isNot(isA<ShelfPreviewPageRoute<bool>>()));
    });
  });

  group('ShelfPreviewPageRoute transitions and navigation', () {
    testWidgets('animates forward with fade + subtle horizontal slide and no blur',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_buildTestApp(navigatorKey: navKey));

      final route = buildShelfPreviewRoute<bool>(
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
        equals(ShelfPreviewPageRoute.initialOffset),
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
      expect(midOffset.dx, lessThan(ShelfPreviewPageRoute.initialOffset.dx));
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
        buildShelfPreviewRoute<bool>(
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
      expect(revOffset.dx, lessThan(ShelfPreviewPageRoute.initialOffset.dx));

      await tester.pumpAndSettle();
      expect(await resultFuture, isTrue);
      expect(find.text('Room Screen'), findsNothing);
      expect(find.text('Home Screen'), findsOneWidget);
    });

    testWidgets('supports system back via maybePop', (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_buildTestApp(navigatorKey: navKey));

      navKey.currentState!.push<bool>(
        buildShelfPreviewRoute<bool>(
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
        buildShelfPreviewRoute<bool>(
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
        'pushing a standard MaterialPageRoute child does not stack Room transition',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_buildTestApp(navigatorKey: navKey));

      navKey.currentState!.push<bool>(
        buildShelfPreviewRoute<bool>(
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
            body: Center(child: Text('Subject Screen')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Subject Screen'), findsOneWidget);

      // Pop back to Room, then back to Home.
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
  });
}

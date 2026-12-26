import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/core/theme/app_text_styles.dart';
import 'package:shelf/core/theme/app_theme.dart';
import 'package:shelf/core/theme/notebook_background.dart';
import 'package:shelf/core/widgets/tactile.dart';

Widget _wrap({
  required Widget child,
  ThemeData? theme,
  bool disableAnimations = false,
}) {
  return MaterialApp(
    theme: theme ?? AppTheme.theme,
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Scaffold(body: Center(child: child)),
    ),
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

  group('Tactile press feedback and accessibility', () {
    testWidgets('scales down on press and recovers to 1.0 on tap',
        (tester) async {
      var taps = 0;

      await tester.pumpWidget(
        _wrap(
          child: Tactile(
            onTap: () => taps++,
            child: const SizedBox(width: 120, height: 48, child: Text('Card')),
          ),
        ),
      );

      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        equals(1.0),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Card')),
      );
      await tester.pump(kPressTimeout + const Duration(milliseconds: 1));
      await tester.pump();
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        equals(0.96),
      );

      await gesture.up();
      await tester.pumpAndSettle();

      expect(taps, equals(1));
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        equals(1.0),
      );
    });

    testWidgets('rapid taps and cancelled gestures recover cleanly',
        (tester) async {
      var taps = 0;

      await tester.pumpWidget(
        _wrap(
          child: Tactile(
            onTap: () => taps++,
            child: const SizedBox(width: 120, height: 48, child: Text('Card')),
          ),
        ),
      );

      final center = tester.getCenter(find.text('Card'));

      // Two rapid taps back-to-back.
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 30));
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      expect(taps, equals(2));
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        equals(1.0),
      );

      // Cancelled pointer gesture resets scale without firing onTap.
      final gesture = await tester.startGesture(center);
      await tester.pump(kPressTimeout + const Duration(milliseconds: 1));
      await tester.pump();
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        equals(0.96),
      );
      await gesture.cancel();
      await tester.pumpAndSettle();

      expect(taps, equals(2));
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        equals(1.0),
      );
    });

    testWidgets('preserves long-press and secondary-tap callbacks',
        (tester) async {
      var longPressed = false;
      var secondaryTapped = false;

      await tester.pumpWidget(
        _wrap(
          child: Tactile(
            onTap: () {},
            onLongPress: () => longPressed = true,
            onSecondaryTap: () => secondaryTapped = true,
            child: const SizedBox(width: 120, height: 48, child: Text('Card')),
          ),
        ),
      );

      final center = tester.getCenter(find.text('Card'));

      // Long press triggers and recovers scale.
      final lpGesture = await tester.startGesture(center);
      await tester.pump(kPressTimeout + const Duration(milliseconds: 1));
      await tester.pump();
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        equals(0.96),
      );
      await tester.pump(kLongPressTimeout);
      await lpGesture.up();
      await tester.pumpAndSettle();

      expect(longPressed, isTrue);
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        equals(1.0),
      );

      // Secondary click triggers callback.
      final mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await mouse.down(center);
      await mouse.up();
      await tester.pump();

      expect(secondaryTapped, isTrue);
    });

    testWidgets('omits AnimatedScale when reduced motion is enabled',
        (tester) async {
      var taps = 0;

      await tester.pumpWidget(
        _wrap(
          disableAnimations: true,
          child: Tactile(
            onTap: () => taps++,
            child: const SizedBox(width: 120, height: 48, child: Text('Card')),
          ),
        ),
      );

      expect(find.byType(AnimatedScale), findsNothing);
      await tester.tap(find.text('Card'));
      await tester.pump();
      expect(taps, equals(1));
    });

    testWidgets('clears pressed state if disabled mid-press', (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: Tactile(
            onTap: () {},
            child: const SizedBox(width: 120, height: 48, child: Text('Card')),
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Card')),
      );
      await tester.pump(kPressTimeout + const Duration(milliseconds: 1));
      await tester.pump();
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        equals(0.96),
      );

      // Disable onTap while pressed: AnimatedScale unmounts immediately.
      await tester.pumpWidget(
        _wrap(
          child: const Tactile(
            onTap: null,
            child: SizedBox(width: 120, height: 48, child: Text('Card')),
          ),
        ),
      );
      await gesture.cancel();
      await tester.pump();
      expect(find.byType(AnimatedScale), findsNothing);

      // Re-enable onTap: must start back at 1.0, not stuck at 0.96.
      await tester.pumpWidget(
        _wrap(
          child: Tactile(
            onTap: () {},
            child: const SizedBox(width: 120, height: 48, child: Text('Card')),
          ),
        ),
      );
      await tester.pump();
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        equals(1.0),
      );
    });
  });

  group('NotebookBackground repaint isolation and theme updates', () {
    testWidgets('isolates static grid in a RepaintBoundary sibling',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: const NotebookBackground(
            child: SizedBox(width: 200, height: 200),
          ),
        ),
      );

      final gridPaintFinder = find.descendant(
        of: find.byType(NotebookBackground),
        matching: find.byType(CustomPaint),
      );
      expect(gridPaintFinder, findsOneWidget);

      final customPaint = tester.widget<CustomPaint>(gridPaintFinder);
      expect(customPaint.child, isNull);

      final boundaryFinder = find.descendant(
        of: find.byType(NotebookBackground),
        matching: find.byType(RepaintBoundary),
      );
      expect(boundaryFinder, findsOneWidget);
      expect(
        find.descendant(of: boundaryFinder, matching: gridPaintFinder),
        findsOneWidget,
      );
    });

    testWidgets('repaints only when gridLineColor changes across themes',
        (tester) async {
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('light'),
          child: _wrap(
            theme: AppTheme.theme,
            child: const NotebookBackground(
              child: SizedBox(width: 200, height: 200),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final lightPainter = tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byType(NotebookBackground),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter!;

      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('dark'),
          child: _wrap(
            theme: AppTheme.darkTheme,
            child: const NotebookBackground(
              child: SizedBox(width: 200, height: 200),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final darkPainter = tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byType(NotebookBackground),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter!;

      expect(lightPainter.shouldRepaint(lightPainter), isFalse);
      expect(darkPainter.shouldRepaint(darkPainter), isFalse);
      expect(darkPainter.shouldRepaint(lightPainter), isTrue);
    });
  });
}

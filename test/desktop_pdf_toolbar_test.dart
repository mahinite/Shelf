import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/core/theme/app_text_styles.dart';
import 'package:shelf/core/theme/app_theme.dart';
import 'package:shelf/features/documents/widgets/desktop_pdf_toolbar.dart';
import 'package:shelf/features/documents/widgets/pdf_zoom_popup.dart';

Widget _buildToolbarHarness({
  required double width,
  required ValueNotifier<PdfToolbarPageState> pageNotifier,
  required ValueNotifier<PdfToolbarZoomState> zoomNotifier,
  required ValueNotifier<PdfToolbarFitState> fitNotifier,
  double textScaleFactor = 1.0,
  ValueChanged<int>? onJumpToPage,
  VoidCallback? onZoomIn,
  VoidCallback? onZoomOut,
  VoidCallback? onToggleFit,
  VoidCallback? onRotateClockwise,
  VoidCallback? onPrint,
  VoidCallback? onDownload,
}) {
  return MaterialApp(
    theme: AppTheme.theme,
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 600),
        textScaler: TextScaler.linear(textScaleFactor),
      ),
      child: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: DesktopPdfToolbar(
              pageStateListenable: pageNotifier,
              zoomStateListenable: zoomNotifier,
              fitStateListenable: fitNotifier,
              onJumpToPage: onJumpToPage ?? (_) {},
              onZoomIn: onZoomIn ?? () {},
              onZoomOut: onZoomOut ?? () {},
              onToggleFit: onToggleFit ?? () {},
              onRotateClockwise: onRotateClockwise ?? () {},
              onPrint: onPrint ?? () {},
              onDownload: onDownload ?? () {},
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() {
    AppTextStyles.useGoogleFonts = false;
  });

  group('DesktopPdfToolbar layout and overflow', () {
    testWidgets(
        'fits all 6 core controls and overflow button at exact 420px without overflow or overlap',
        (tester) async {
      final page = ValueNotifier(
        const PdfToolbarPageState(currentPage: 12, pageCount: 9999),
      );
      final zoom = ValueNotifier(const PdfToolbarZoomState(zoom: 5.0));
      final fit = ValueNotifier(const PdfToolbarFitState());
      addTearDown(page.dispose);
      addTearDown(zoom.dispose);
      addTearDown(fit.dispose);

      await tester.pumpWidget(
        _buildToolbarHarness(
          width: 420,
          pageNotifier: page,
          zoomNotifier: zoom,
          fitNotifier: fit,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('desktop-pdf-toolbar')), findsOneWidget);
      expect(find.byType(SingleChildScrollView), findsNothing);

      final coreKeys = <Key>[
        const ValueKey('pdf-toolbar-page-input'),
        const ValueKey('pdf-toolbar-page-count'),
        const ValueKey('pdf-toolbar-zoom-out'),
        const ValueKey('pdf-toolbar-zoom-percent'),
        const ValueKey('pdf-toolbar-zoom-in'),
        const ValueKey('pdf-toolbar-fit'),
        const ValueKey('pdf-toolbar-rotate'),
        const ValueKey('pdf-toolbar-overflow'),
      ];

      final rects = <Rect>[];
      for (final key in coreKeys) {
        final finder = find.byKey(key);
        expect(finder, findsOneWidget);
        rects.add(tester.getRect(finder));
      }

      // Strictly left-to-right ordering with zero horizontal overlap.
      for (int i = 1; i < rects.length; i++) {
        expect(
          rects[i].left,
          greaterThanOrEqualTo(rects[i - 1].right - 0.1),
          reason: 'Control $i overlaps control ${i - 1}',
        );
      }

      // Print and Download are inside overflow only (not inline).
      expect(find.byKey(const ValueKey('pdf-toolbar-print')), findsNothing);
      expect(find.byKey(const ValueKey('pdf-toolbar-download')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('pdf-toolbar-overflow')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pdf-overflow-print')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('pdf-overflow-download')),
        findsOneWidget,
      );

      // Escape closes the overflow dropdown cleanly.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pdf-overflow-print')), findsNothing);
    });

    testWidgets('fits cleanly at 420px with 1.25x Windows text scaling',
        (tester) async {
      final page = ValueNotifier(
        const PdfToolbarPageState(currentPage: 88, pageCount: 9999),
      );
      final zoom = ValueNotifier(const PdfToolbarZoomState(zoom: 5.0));
      final fit = ValueNotifier(const PdfToolbarFitState());
      addTearDown(page.dispose);
      addTearDown(zoom.dispose);
      addTearDown(fit.dispose);

      await tester.pumpWidget(
        _buildToolbarHarness(
          width: 420,
          textScaleFactor: 1.25,
          pageNotifier: page,
          zoomNotifier: zoom,
          fitNotifier: fit,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('pdf-toolbar-rotate')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('pdf-toolbar-overflow')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('pdf-toolbar-print')), findsNothing);
    });

    testWidgets(
        'shows Print and Download inline without overflow or duplicates at 520px',
        (tester) async {
      final page = ValueNotifier(
        const PdfToolbarPageState(currentPage: 3, pageCount: 120),
      );
      final zoom = ValueNotifier(const PdfToolbarZoomState(zoom: 1.25));
      final fit = ValueNotifier(const PdfToolbarFitState());
      addTearDown(page.dispose);
      addTearDown(zoom.dispose);
      addTearDown(fit.dispose);

      await tester.pumpWidget(
        _buildToolbarHarness(
          width: 520,
          pageNotifier: page,
          zoomNotifier: zoom,
          fitNotifier: fit,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('pdf-toolbar-print')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('pdf-toolbar-download')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('pdf-toolbar-overflow')), findsNothing);
    });
  });

  group('DesktopPdfToolbar page input behavior', () {
    testWidgets('clamps out-of-range integers on Enter and reverts invalid text',
        (tester) async {
      final page = ValueNotifier(
        const PdfToolbarPageState(currentPage: 5, pageCount: 20),
      );
      final zoom = ValueNotifier(const PdfToolbarZoomState(zoom: 1.0));
      final fit = ValueNotifier(const PdfToolbarFitState());
      addTearDown(page.dispose);
      addTearDown(zoom.dispose);
      addTearDown(fit.dispose);

      int? jumped;
      await tester.pumpWidget(
        _buildToolbarHarness(
          width: 600,
          pageNotifier: page,
          zoomNotifier: zoom,
          fitNotifier: fit,
          onJumpToPage: (target) => jumped = target,
        ),
      );
      await tester.pumpAndSettle();

      final inputFinder = find.byKey(const ValueKey('pdf-toolbar-page-input'));

      // Out-of-range high value clamps to 20.
      await tester.enterText(inputFinder, '999');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(jumped, equals(20));

      // Reset displayed current page to 7, then submit empty text -> reverts.
      page.value = const PdfToolbarPageState(currentPage: 7, pageCount: 20);
      jumped = null;
      await tester.pumpAndSettle();
      await tester.enterText(inputFinder, '');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(jumped, isNull);
      expect(tester.widget<TextField>(inputFinder).controller!.text, '7');

      // Escape reverts uncommitted edits.
      await tester.enterText(inputFinder, '19');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(jumped, isNull);
      expect(tester.widget<TextField>(inputFinder).controller!.text, '7');
    });
  });

  group('PdfZoomPopup', () {
    testWidgets('shows rounded percentage and invokes Reset callback',
        (tester) async {
      final state = ValueNotifier(
        const PdfZoomPopupState(visible: true, zoom: 1.375),
      );
      addTearDown(state.dispose);

      bool resetTapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            body: Center(
              child: PdfZoomPopup(
                stateListenable: state,
                onReset: () => resetTapped = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('138%'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pdf-zoom-popup-reset')));
      await tester.pump();
      expect(resetTapped, isTrue);

      state.value = const PdfZoomPopupState(visible: false, zoom: 1.0);
      await tester.pumpAndSettle();
      final opacity = tester.widget<AnimatedOpacity>(
        find.byType(AnimatedOpacity),
      );
      expect(opacity.opacity, equals(0.0));
    });
  });
}

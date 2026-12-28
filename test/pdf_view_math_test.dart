import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shelf/core/tabs/desktop_tab.dart';
import 'package:shelf/features/documents/utils/pdf_view_math.dart';

void main() {
  group('zoom ladder and clamping', () {
    test('manual zoom clamps strictly to 25%..500%', () {
      expect(clampManualZoom(0.05), equals(0.25));
      expect(clampManualZoom(0.25), equals(0.25));
      expect(clampManualZoom(1.37), equals(1.37));
      expect(clampManualZoom(5.00), equals(5.00));
      expect(clampManualZoom(8.50), equals(5.00));
      expect(clampManualZoom(double.nan), equals(1.0));
      expect(clampManualZoom(double.infinity), equals(1.0));
      expect(clampManualZoom(-2.0), equals(1.0));
    });

    test('ladder matches agreed W5 stops', () {
      expect(
        kPdfZoomLadder,
        equals(<double>[
          0.25,
          0.30,
          0.40,
          0.50,
          0.60,
          0.70,
          0.80,
          0.90,
          1.00,
          1.10,
          1.25,
          1.50,
          1.75,
          2.00,
          2.50,
          3.00,
          4.00,
          5.00,
        ]),
      );
    });

    test('mid-step zoom snaps cleanly to adjacent ladder stops', () {
      expect(nextZoomStep(1.37), equals(1.50));
      expect(previousZoomStep(1.37), equals(1.25));
      expect(nextZoomStep(0.10), equals(0.25));
      expect(previousZoomStep(0.10), equals(0.25));
      expect(previousZoomStep(0.25), equals(0.25));
      expect(nextZoomStep(5.00), equals(5.00));
      expect(nextZoomStep(6.00), equals(5.00));
      expect(nextZoomStep(1.00), equals(1.10));
      expect(previousZoomStep(1.00), equals(0.90));
    });

    test('zoom percentage rounds to nearest whole integer', () {
      expect(formatZoomPercent(1.0), equals('100%'));
      expect(formatZoomPercent(1.374), equals('137%'));
      expect(formatZoomPercent(1.375), equals('138%'));
      expect(formatZoomPercent(0.184), equals('18%'));
      expect(formatZoomPercent(5.0), equals('500%'));
      expect(formatZoomPercent(double.nan), equals('100%'));
    });
  });

  group('computeAutoFitZoom', () {
    test('allows automatic fit zoom below 25%', () {
      final zoom = computeAutoFitZoom(
        fitMode: PdfFitMode.fitPage,
        viewportSize: const Size(300, 400),
        pageSize: const Size(2000, 3000),
        margin: 8.0,
      );
      expect(zoom, lessThan(kMinManualZoom));
      expect(zoom, closeTo(384.0 / 3000.0, 1e-6));
    });

    test('swaps page dimensions on odd quarter turns', () {
      final fitPortrait = computeAutoFitZoom(
        fitMode: PdfFitMode.fitWidth,
        viewportSize: const Size(816, 616),
        pageSize: const Size(400, 800),
        margin: 8.0,
        rotationQuarterTurns: 0,
      );
      final fitRotated90 = computeAutoFitZoom(
        fitMode: PdfFitMode.fitWidth,
        viewportSize: const Size(816, 616),
        pageSize: const Size(400, 800),
        margin: 8.0,
        rotationQuarterTurns: 1,
      );
      expect(fitPortrait, closeTo(800.0 / 400.0, 1e-6));
      expect(fitRotated90, closeTo(800.0 / 800.0, 1e-6));
    });

    test('returns 1.0 safely for invalid dimensions', () {
      expect(
        computeAutoFitZoom(
          fitMode: PdfFitMode.fitPage,
          viewportSize: Size.zero,
          pageSize: const Size(600, 800),
        ),
        equals(1.0),
      );
    });
  });

  group('resolvePageInput', () {
    test('reverts empty and non-numeric input', () {
      expect(resolvePageInput('', 20), isNull);
      expect(resolvePageInput('   ', 20), isNull);
      expect(resolvePageInput('abc', 20), isNull);
      expect(resolvePageInput('12.5', 20), isNull);
      expect(resolvePageInput('3/20', 20), isNull);
    });

    test('clamps out-of-range integers to 1..pageCount', () {
      expect(resolvePageInput('0', 20), equals(1));
      expect(resolvePageInput('-7', 20), equals(1));
      expect(resolvePageInput(' 12 ', 20), equals(12));
      expect(resolvePageInput('999', 20), equals(20));
      expect(resolvePageInput('5', 0), equals(1));
    });
  });

  group('explicit PdfPageRotation mapping', () {
    test('maps every quarter turn explicitly without relying on enum order', () {
      expect(pdfPageRotationForQuarterTurns(0), equals(PdfPageRotation.none));
      expect(
        pdfPageRotationForQuarterTurns(1),
        equals(PdfPageRotation.clockwise90),
      );
      expect(
        pdfPageRotationForQuarterTurns(2),
        equals(PdfPageRotation.clockwise180),
      );
      expect(
        pdfPageRotationForQuarterTurns(3),
        equals(PdfPageRotation.clockwise270),
      );
      expect(pdfPageRotationForQuarterTurns(4), equals(PdfPageRotation.none));
      expect(
        pdfPageRotationForQuarterTurns(-1),
        equals(PdfPageRotation.clockwise270),
      );

      expect(quarterTurnsForPdfPageRotation(PdfPageRotation.none), equals(0));
      expect(
        quarterTurnsForPdfPageRotation(PdfPageRotation.clockwise90),
        equals(1),
      );
      expect(
        quarterTurnsForPdfPageRotation(PdfPageRotation.clockwise180),
        equals(2),
      );
      expect(
        quarterTurnsForPdfPageRotation(PdfPageRotation.clockwise270),
        equals(3),
      );
    });

    test('cycles cleanly through 0 -> 90 -> 180 -> 270 -> 0 from any base', () {
      for (final base in PdfPageRotation.values) {
        expect(addQuarterTurnsToPdfPageRotation(base, 0), equals(base));
        expect(addQuarterTurnsToPdfPageRotation(base, 4), equals(base));
      }

      expect(
        addQuarterTurnsToPdfPageRotation(PdfPageRotation.clockwise90, 1),
        equals(PdfPageRotation.clockwise180),
      );
      expect(
        addQuarterTurnsToPdfPageRotation(PdfPageRotation.clockwise90, 2),
        equals(PdfPageRotation.clockwise270),
      );
      expect(
        addQuarterTurnsToPdfPageRotation(PdfPageRotation.clockwise90, 3),
        equals(PdfPageRotation.none),
      );
      expect(
        addQuarterTurnsToPdfPageRotation(PdfPageRotation.clockwise270, 1),
        equals(PdfPageRotation.none),
      );
    });
  });

  group('computeCurrentPageByVerticalOverlap', () {
    test('picks page with greatest vertical overlap even when wider than tall',
        () {
      // Simulates rotated landscape pages where documentSize.width > height.
      const pages = <Rect>[
        Rect.fromLTWH(0, 0, 1200, 300),
        Rect.fromLTWH(0, 316, 1200, 300),
        Rect.fromLTWH(0, 632, 1200, 300),
      ];
      expect(
        computeCurrentPageByVerticalOverlap(
          const Rect.fromLTWH(0, 250, 1200, 320),
          pages,
        ),
        equals(2),
      );
    });

    test('breaks equal-overlap ties using distance to viewport center', () {
      // Both pages overlap viewport [100, 320] by exactly 100px; page 1's
      // center (100) is closer to viewport center (210) than page 2's (520).
      const closerPage1 = <Rect>[
        Rect.fromLTWH(0, 0, 400, 200),
        Rect.fromLTWH(0, 220, 400, 600),
      ];
      expect(
        computeCurrentPageByVerticalOverlap(
          const Rect.fromLTWH(0, 100, 400, 220),
          closerPage1,
        ),
        equals(1),
      );

      // Both pages overlap viewport [500, 720] by exactly 100px; page 2's
      // center (720) is closer to viewport center (610) than page 1's (300).
      const closerPage2 = <Rect>[
        Rect.fromLTWH(0, 0, 400, 600),
        Rect.fromLTWH(0, 620, 400, 200),
      ];
      expect(
        computeCurrentPageByVerticalOverlap(
          const Rect.fromLTWH(0, 500, 400, 220),
          closerPage2,
        ),
        equals(2),
      );
    });

    test('falls back to nearest page center inside a page gap', () {
      const pages = <Rect>[
        Rect.fromLTWH(0, 0, 400, 300),
        Rect.fromLTWH(0, 500, 400, 300),
      ];
      expect(
        computeCurrentPageByVerticalOverlap(
          const Rect.fromLTWH(0, 320, 400, 40),
          pages,
        ),
        equals(1),
      );
      expect(
        computeCurrentPageByVerticalOverlap(
          const Rect.fromLTWH(0, 440, 400, 40),
          pages,
        ),
        equals(2),
      );
    });
  });

  group('PdfReadingState remembered fitMode + isManualZoom', () {
    test('preserves remembered fitMode when entering manual zoom', () {
      const initial = PdfReadingState();
      expect(initial.fitMode, equals(PdfFitMode.fitPage));
      expect(initial.isManualZoom, isFalse);

      final widthFit = initial.copyWith(fitMode: PdfFitMode.fitWidth);
      final manual = widthFit.copyWith(isManualZoom: true, zoom: 1.5);
      expect(manual.fitMode, equals(PdfFitMode.fitWidth));
      expect(manual.isManualZoom, isTrue);
      expect(manual.zoom, equals(1.5));

      final restored = manual.copyWith(isManualZoom: false);
      expect(restored.fitMode, equals(PdfFitMode.fitWidth));
      expect(restored.isManualZoom, isFalse);
    });
  });
}

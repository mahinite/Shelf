import 'dart:math' as math;
import 'dart:ui';

import 'package:pdfrx/pdfrx.dart';

import '../../../core/tabs/desktop_tab.dart';

/// Minimum allowed manual zoom scale (25%).
const double kMinManualZoom = 0.25;

/// Maximum allowed manual zoom scale (500%).
const double kMaxManualZoom = 5.0;

/// Predefined stepped zoom ladder shared by toolbar `+`/`-` and keyboard
/// `Ctrl++`/`Ctrl+=`/`Ctrl+-` shortcuts.
const List<double> kPdfZoomLadder = <double>[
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
];

const double _kZoomStepEpsilon = 1e-6;

/// Clamps a manual zoom value into `[kMinManualZoom, kMaxManualZoom]`.
///
/// Falls back to `1.0` for non-finite values so corrupted input never poisons
/// the viewer transform matrix.
double clampManualZoom(double zoom) {
  if (!zoom.isFinite || zoom <= 0) return 1.0;
  return zoom.clamp(kMinManualZoom, kMaxManualZoom);
}

/// Returns the next predefined ladder level strictly above [currentZoom],
/// clamped to [kMaxManualZoom].
double nextZoomStep(double currentZoom) {
  if (!currentZoom.isFinite || currentZoom <= 0) return 1.0;
  for (final step in kPdfZoomLadder) {
    if (step > currentZoom + _kZoomStepEpsilon) {
      return step;
    }
  }
  return kMaxManualZoom;
}

/// Returns the previous predefined ladder level strictly below [currentZoom],
/// clamped to [kMinManualZoom].
double previousZoomStep(double currentZoom) {
  if (!currentZoom.isFinite || currentZoom <= 0) return 1.0;
  for (int i = kPdfZoomLadder.length - 1; i >= 0; i--) {
    final step = kPdfZoomLadder[i];
    if (step < currentZoom - _kZoomStepEpsilon) {
      return step;
    }
  }
  return kMinManualZoom;
}

/// Formats a zoom scale as a rounded whole-number percentage string (e.g. `137%`).
String formatZoomPercent(double zoom) {
  if (!zoom.isFinite || zoom <= 0) return '100%';
  return '${(zoom * 100).round()}%';
}

/// Computes automatic fit zoom for [fitMode] given [viewportSize] and unrotated
/// or already-oriented [pageSize].
///
/// - Automatic fit zoom is **not** clamped at [kMinManualZoom] so large pages
///   in compact windows can fit below 25%.
/// - Set [rotationQuarterTurns] only when [pageSize] is still unrotated; if
///   [pageSize] already comes from a rotated `PdfPage` layout rect, pass `0`.
double computeAutoFitZoom({
  required PdfFitMode fitMode,
  required Size viewportSize,
  required Size pageSize,
  double margin = 8.0,
  int rotationQuarterTurns = 0,
}) {
  if (!viewportSize.width.isFinite ||
      !viewportSize.height.isFinite ||
      !pageSize.width.isFinite ||
      !pageSize.height.isFinite ||
      viewportSize.width <= 0 ||
      viewportSize.height <= 0 ||
      pageSize.width <= 0 ||
      pageSize.height <= 0) {
    return 1.0;
  }

  final turns = normalizeQuarterTurns(rotationQuarterTurns);
  final swapAxes = turns.isOdd;
  final effectivePageWidth = swapAxes ? pageSize.height : pageSize.width;
  final effectivePageHeight = swapAxes ? pageSize.width : pageSize.height;

  final safeMargin = margin.isFinite && margin > 0 ? margin : 0.0;
  final availableWidth = math.max(1.0, viewportSize.width - safeMargin * 2);
  final availableHeight = math.max(1.0, viewportSize.height - safeMargin * 2);

  final widthScale = availableWidth / effectivePageWidth;
  switch (fitMode) {
    case PdfFitMode.fitWidth:
      return widthScale.isFinite && widthScale > 0 ? widthScale : 1.0;
    case PdfFitMode.fitPage:
      final heightScale = availableHeight / effectivePageHeight;
      final fit = math.min(widthScale, heightScale);
      return fit.isFinite && fit > 0 ? fit : 1.0;
  }
}

/// Resolves user text entered in the editable toolbar page-number field.
///
/// - Empty or non-integer text returns `null` (caller reverts to current page).
/// - Integer text is clamped to `[1, pageCount]` (minimum `1` when
///   `pageCount < 1`).
int? resolvePageInput(String raw, int pageCount) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final parsed = int.tryParse(trimmed);
  if (parsed == null) return null;
  final maxPage = pageCount < 1 ? 1 : pageCount;
  return parsed.clamp(1, maxPage);
}

/// Explicit mapping from `pdfrx`'s [PdfPageRotation] enum to clockwise quarter
/// turns (`0..3`). Never relies on `enum.index`.
int quarterTurnsForPdfPageRotation(PdfPageRotation rotation) {
  switch (rotation) {
    case PdfPageRotation.none:
      return 0;
    case PdfPageRotation.clockwise90:
      return 1;
    case PdfPageRotation.clockwise180:
      return 2;
    case PdfPageRotation.clockwise270:
      return 3;
  }
}

/// Explicit mapping from clockwise quarter turns to `pdfrx`'s
/// [PdfPageRotation] enum. Never indexes `PdfPageRotation.values`.
PdfPageRotation pdfPageRotationForQuarterTurns(int quarterTurns) {
  switch (normalizeQuarterTurns(quarterTurns)) {
    case 0:
      return PdfPageRotation.none;
    case 1:
      return PdfPageRotation.clockwise90;
    case 2:
      return PdfPageRotation.clockwise180;
    case 3:
      return PdfPageRotation.clockwise270;
    default:
      return PdfPageRotation.none;
  }
}

/// Returns the [PdfPageRotation] obtained by rotating [base] clockwise by
/// [deltaQuarterTurns].
PdfPageRotation addQuarterTurnsToPdfPageRotation(
  PdfPageRotation base,
  int deltaQuarterTurns,
) {
  final baseTurns = quarterTurnsForPdfPageRotation(base);
  return pdfPageRotationForQuarterTurns(baseTurns + deltaQuarterTurns);
}

/// Determines the 1-based current page purely by vertical overlap with
/// [visibleRect], breaking ties by shortest distance to the viewport's vertical
/// center.
///
/// Avoids `pdfrx`'s default `isHorizontal = documentSize.width > height` check
/// so short/wide PDFs and 90-degree-rotated portrait documents track pages
/// reliably in vertical continuous scroll.
int? computeCurrentPageByVerticalOverlap(
  Rect visibleRect,
  List<Rect> pageRects,
) {
  if (pageRects.isEmpty) return null;
  if (!visibleRect.top.isFinite || !visibleRect.bottom.isFinite) return 1;

  final viewportCenterY = (visibleRect.top + visibleRect.bottom) / 2.0;
  int? bestPage;
  double bestOverlap = 0.0;
  double bestCenterDist = double.infinity;

  for (int i = 0; i < pageRects.length; i++) {
    final rect = pageRects[i];
    final overlapTop = math.max(visibleRect.top, rect.top);
    final overlapBottom = math.min(visibleRect.bottom, rect.bottom);
    final overlap = overlapBottom - overlapTop;
    if (overlap <= 0) continue;

    final pageCenterY = (rect.top + rect.bottom) / 2.0;
    final centerDist = (pageCenterY - viewportCenterY).abs();

    if (overlap > bestOverlap + 0.5 ||
        ((overlap - bestOverlap).abs() <= 0.5 &&
            centerDist < bestCenterDist)) {
      bestOverlap = overlap;
      bestCenterDist = centerDist;
      bestPage = i + 1;
    }
  }

  if (bestPage != null) return bestPage;

  // Fallback when viewport lands in a gap between pages: nearest page center.
  int nearestPage = 1;
  double nearestDist = double.infinity;
  for (int i = 0; i < pageRects.length; i++) {
    final rect = pageRects[i];
    final pageCenterY = (rect.top + rect.bottom) / 2.0;
    final dist = (pageCenterY - viewportCenterY).abs();
    if (dist < nearestDist) {
      nearestDist = dist;
      nearestPage = i + 1;
    }
  }
  return nearestPage;
}

/// Validates and constructs a document-safe [PdfReadingState] update.
///
/// Rejects invalid page numbers (`< 1`) and replaces non-finite or negative
/// scroll offsets with safe defaults.
bool isValidPdfScrollOffset(double value) => value.isFinite && value >= 0.0;

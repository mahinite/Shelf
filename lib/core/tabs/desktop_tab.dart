import 'package:flutter/foundation.dart';

import '../../features/documents/models/document.dart';

/// Categories of top-level tabs supported by the Windows desktop shell.
enum DesktopTabKind {
  home,
  pdf,
  settings,
}

/// Identifies a side inside the Windows paired-tab split view.
enum DesktopSplitPane {
  left,
  right,
}

/// Desired automatic zoom/fit behavior for a PDF tab.
///
/// New PDF tabs default to [fitPage] per the recorded W5 reader preference;
/// manual zoom sets [PdfReadingState.isManualZoom] to `true` without erasing
/// the remembered automatic fit mode so `Ctrl+0` and Fit toggling restore it.
enum PdfFitMode {
  fitPage,
  fitWidth,
}

/// Normalizes quarter-turn rotation values into `0..3` (0, 90, 180, 270 deg).
int normalizeQuarterTurns(int turns) => ((turns % 4) + 4) % 4;

/// Immutable, viewer-agnostic runtime reading state owned by a single PDF tab.
///
/// Deliberately avoids coupling to `pdfrx` controllers, widgets, or
/// `BuildContext` so duplicate tabs viewing the same [Document] retain
/// independent page, zoom/fit, scroll, and rotation values.
@immutable
class PdfReadingState {
  const PdfReadingState({
    this.page = 1,
    this.fitMode = PdfFitMode.fitPage,
    this.isManualZoom = false,
    this.zoom,
    this.scrollX = 0.0,
    this.scrollY = 0.0,
    this.rotationQuarterTurns = 0,
  })  : assert(page >= 1, 'page must be 1-based and >= 1'),
        assert(
          rotationQuarterTurns >= 0 && rotationQuarterTurns < 4,
          'rotationQuarterTurns must be normalized to 0..3',
        );

  /// 1-based active page number.
  final int page;

  /// Remembered automatic fit mode for this tab. Defaults to
  /// [PdfFitMode.fitPage] and is preserved when [isManualZoom] becomes `true`.
  final PdfFitMode fitMode;

  /// Whether manual zoom currently overrides automatic fitting ([fitMode]).
  final bool isManualZoom;

  /// Observed or manually requested viewer zoom scale. Null until initialized
  /// by the viewer.
  final double? zoom;

  /// Last observed horizontal offset in document coordinates (when supported).
  final double scrollX;

  /// Last observed vertical offset in document coordinates (when supported).
  final double scrollY;

  /// Current rotation in clockwise 90-degree increments (`0..3`), persisted
  /// per tab across Windows desktop restarts.
  final int rotationQuarterTurns;

  PdfReadingState copyWith({
    int? page,
    PdfFitMode? fitMode,
    bool? isManualZoom,
    double? zoom,
    bool clearZoom = false,
    double? scrollX,
    double? scrollY,
    int? rotationQuarterTurns,
  }) {
    final resolvedPage = page == null ? this.page : (page < 1 ? 1 : page);
    final resolvedRotation = rotationQuarterTurns == null
        ? this.rotationQuarterTurns
        : normalizeQuarterTurns(rotationQuarterTurns);

    return PdfReadingState(
      page: resolvedPage,
      fitMode: fitMode ?? this.fitMode,
      isManualZoom: isManualZoom ?? this.isManualZoom,
      zoom: clearZoom ? null : (zoom ?? this.zoom),
      scrollX: scrollX ?? this.scrollX,
      scrollY: scrollY ?? this.scrollY,
      rotationQuarterTurns: resolvedRotation,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PdfReadingState &&
        other.page == page &&
        other.fitMode == fitMode &&
        other.isManualZoom == isManualZoom &&
        other.zoom == zoom &&
        other.scrollX == scrollX &&
        other.scrollY == scrollY &&
        other.rotationQuarterTurns == rotationQuarterTurns;
  }

  @override
  int get hashCode => Object.hash(
        page,
        fitMode,
        isManualZoom,
        zoom,
        scrollX,
        scrollY,
        rotationQuarterTurns,
      );

  @override
  String toString() {
    return 'PdfReadingState('
        'page: $page, '
        'fitMode: $fitMode, '
        'isManualZoom: $isManualZoom, '
        'zoom: $zoom, '
        'scrollX: $scrollX, '
        'scrollY: $scrollY, '
        'rotationQuarterTurns: $rotationQuarterTurns)';
  }
}

/// Pure data model representing a single Windows desktop tab.
///
/// A tab's [id] is independent from [Document.id] so the same PDF can be open
/// in multiple independent tabs simultaneously. No widgets, `BuildContext`,
/// `NavigatorState`, or PDF viewer controllers are stored here.
@immutable
class DesktopTab {
  const DesktopTab._({
    required this.id,
    required this.kind,
    required this.title,
    this.document,
    this.roomCreatedBy,
    this.pdfState,
  })  : assert(
          kind != DesktopTabKind.pdf || document != null,
          'PDF tabs require a Document',
        ),
        assert(
          kind != DesktopTabKind.pdf || pdfState != null,
          'PDF tabs require a PdfReadingState',
        );

  /// Creates the pinned Home tab.
  const DesktopTab.home({
    required String id,
    String title = 'Home',
  }) : this._(
          id: id,
          kind: DesktopTabKind.home,
          title: title,
        );

  /// Creates a PDF tab backed by [document] with its own unique tab [id] and
  /// independent [pdfState].
  DesktopTab.pdf({
    required String id,
    required Document document,
    String? roomCreatedBy,
    PdfReadingState pdfState = const PdfReadingState(),
  }) : this._(
          id: id,
          kind: DesktopTabKind.pdf,
          title: document.title,
          document: document,
          roomCreatedBy: roomCreatedBy,
          pdfState: pdfState,
        );

  /// Creates the singleton Settings tab.
  const DesktopTab.settings({
    required String id,
    String title = 'Settings',
  }) : this._(
          id: id,
          kind: DesktopTabKind.settings,
          title: title,
        );

  /// Unique tab identity, independent of [Document.id].
  final String id;

  final DesktopTabKind kind;

  final String title;

  /// Backing document for [DesktopTabKind.pdf] tabs; null otherwise.
  final Document? document;

  /// Optional room creator ID carried alongside PDF tabs for W3.2
  /// `DocumentScreen` integration.
  final String? roomCreatedBy;

  /// Independent runtime reading state for [DesktopTabKind.pdf] tabs; null
  /// otherwise.
  final PdfReadingState? pdfState;

  bool get isHome => kind == DesktopTabKind.home;
  bool get isPdf => kind == DesktopTabKind.pdf;
  bool get isSettings => kind == DesktopTabKind.settings;
  bool get isClosable => kind != DesktopTabKind.home;
  bool get isMovable => kind != DesktopTabKind.home;

  /// Returns a copy keeping [id] and [kind] unchanged.
  DesktopTab copyWith({
    String? title,
    Document? document,
    String? roomCreatedBy,
    PdfReadingState? pdfState,
  }) {
    return DesktopTab._(
      id: id,
      kind: kind,
      title: title ?? this.title,
      document: kind == DesktopTabKind.pdf ? (document ?? this.document) : null,
      roomCreatedBy: kind == DesktopTabKind.pdf
          ? (roomCreatedBy ?? this.roomCreatedBy)
          : null,
      pdfState: kind == DesktopTabKind.pdf ? (pdfState ?? this.pdfState) : null,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is DesktopTab &&
        other.id == id &&
        other.kind == kind &&
        other.title == title &&
        other.document?.id == document?.id &&
        other.roomCreatedBy == roomCreatedBy &&
        other.pdfState == pdfState;
  }

  @override
  int get hashCode => Object.hash(
        id,
        kind,
        title,
        document?.id,
        roomCreatedBy,
        pdfState,
      );

  @override
  String toString() => 'DesktopTab(id: $id, kind: $kind, title: $title)';
}

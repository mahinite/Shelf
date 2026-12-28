import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../features/documents/models/document.dart';
import 'desktop_tab.dart';

/// Current schema version for persisted Windows desktop tab sessions.
const int kDesktopSessionSchemaVersion = 1;

/// Safety cap on the number of tabs parsed or saved in one desktop session
/// payload so malformed storage can never stall startup.
const int kMaxSavedDesktopTabs = 50;

double _sanitizeScrollOffset(Object? raw) {
  if (raw is num) {
    final value = raw.toDouble();
    if (value.isFinite && value >= 0.0) {
      return value;
    }
  }
  return 0.0;
}

double? _sanitizeZoom(Object? raw) {
  if (raw is num) {
    final value = raw.toDouble();
    if (value.isFinite && value > 0.0) {
      return value;
    }
  }
  return null;
}

int _sanitizePage(Object? raw) {
  if (raw is int) {
    return raw >= 1 ? raw : 1;
  }
  if (raw is num && raw.isFinite) {
    final truncated = raw.toInt();
    return raw == truncated && truncated >= 1 ? truncated : 1;
  }
  return 1;
}

int _sanitizeQuarterTurns(Object? raw) {
  if (raw is int) {
    return normalizeQuarterTurns(raw);
  }
  if (raw is num && raw.isFinite) {
    final truncated = raw.toInt();
    if (raw == truncated) {
      return normalizeQuarterTurns(truncated);
    }
  }
  return 0;
}

PdfFitMode _parseFitMode(Object? raw) {
  if (raw == PdfFitMode.fitWidth.name) {
    return PdfFitMode.fitWidth;
  }
  return PdfFitMode.fitPage;
}

PdfReadingState _parsePdfReadingState(Object? raw) {
  if (raw is! Map<Object?, Object?>) {
    return const PdfReadingState();
  }

  final page = _sanitizePage(raw['page']);
  final fitMode = _parseFitMode(raw['fitMode']);
  final zoom = _sanitizeZoom(raw['zoom']);
  final rawIsManualZoom = raw['isManualZoom'];
  final isManualZoom = rawIsManualZoom is bool && rawIsManualZoom && zoom != null;
  final scrollX = _sanitizeScrollOffset(raw['scrollX']);
  final scrollY = _sanitizeScrollOffset(raw['scrollY']);
  final rotationQuarterTurns = _sanitizeQuarterTurns(
    raw['rotationQuarterTurns'],
  );

  return PdfReadingState(
    page: page,
    fitMode: fitMode,
    isManualZoom: isManualZoom,
    zoom: zoom,
    scrollX: scrollX,
    scrollY: scrollY,
    rotationQuarterTurns: rotationQuarterTurns,
  );
}

Map<String, Object?> _pdfReadingStateToJson(PdfReadingState state) {
  final safeZoom =
      state.zoom != null && state.zoom!.isFinite && state.zoom! > 0.0
          ? state.zoom
          : null;
  final safeManualZoom = state.isManualZoom && safeZoom != null;
  final safeScrollX =
      state.scrollX.isFinite && state.scrollX >= 0.0 ? state.scrollX : 0.0;
  final safeScrollY =
      state.scrollY.isFinite && state.scrollY >= 0.0 ? state.scrollY : 0.0;

  return <String, Object?>{
    'page': state.page < 1 ? 1 : state.page,
    'fitMode': state.fitMode.name,
    'isManualZoom': safeManualZoom,
    'zoom': safeZoom,
    'scrollX': safeScrollX,
    'scrollY': safeScrollY,
    'rotationQuarterTurns': normalizeQuarterTurns(state.rotationQuarterTurns),
  };
}

String? _nonEmptyString(Object? raw) {
  if (raw is String && raw.isNotEmpty) {
    return raw;
  }
  return null;
}

int? _positiveInt(Object? raw) {
  if (raw is int && raw > 0) {
    return raw;
  }
  return null;
}

/// Minimal persisted representation of a single Windows desktop tab.
///
/// Stores only the fields required to reopen a PDF tab and locate its local
/// `DocumentCacheManager` entry without modifying or serializing the full
/// [Document] model.
@immutable
class SavedDesktopTab {
  const SavedDesktopTab.home()
      : kind = DesktopTabKind.home,
        documentId = null,
        chapterId = null,
        title = null,
        updatedAt = null,
        filePath = null,
        pageCount = null,
        roomCreatedBy = null,
        pdfState = null;

  const SavedDesktopTab.pdf({
    required String this.documentId,
    required String this.chapterId,
    required String this.title,
    required DateTime this.updatedAt,
    this.filePath,
    this.pageCount,
    this.roomCreatedBy,
    this.pdfState = const PdfReadingState(),
  }) : kind = DesktopTabKind.pdf;

  final DesktopTabKind kind;
  final String? documentId;
  final String? chapterId;
  final String? title;
  final DateTime? updatedAt;
  final String? filePath;
  final int? pageCount;
  final String? roomCreatedBy;
  final PdfReadingState? pdfState;

  bool get isHome => kind == DesktopTabKind.home;
  bool get isPdf => kind == DesktopTabKind.pdf;

  /// Converts a runtime [DesktopTab] into a [SavedDesktopTab], or returns
  /// `null` for tabs that are never persisted (such as Settings).
  static SavedDesktopTab? fromDesktopTab(DesktopTab tab) {
    if (tab.isHome) {
      return const SavedDesktopTab.home();
    }
    if (tab.isPdf && tab.document != null) {
      final doc = tab.document!;
      return SavedDesktopTab.pdf(
        documentId: doc.id,
        chapterId: doc.chapterId,
        title: tab.title,
        updatedAt: doc.updatedAt.toUtc(),
        filePath: doc.filePath,
        pageCount: doc.pageCount,
        roomCreatedBy: tab.roomCreatedBy,
        pdfState: tab.pdfState ?? const PdfReadingState(),
      );
    }
    return null;
  }

  /// Constructs a lightweight fallback [Document] for immediate offline
  /// rendering from `DocumentCacheManager` until Supabase responds.
  Document toFallbackDocument() {
    assert(isPdf, 'Only PDF saved tabs can produce a fallback Document');
    final timestamp = updatedAt!.toUtc();
    return Document(
      id: documentId!,
      chapterId: chapterId!,
      title: title!,
      createdAt: timestamp,
      updatedAt: timestamp,
      filePath: filePath,
      fileSize: null,
      pageCount: pageCount,
      position: 0,
      createdBy: null,
    );
  }

  Map<String, Object?> toJson() {
    if (isHome) {
      return const <String, Object?>{'kind': 'home'};
    }
    return <String, Object?>{
      'kind': 'pdf',
      'documentId': documentId,
      'chapterId': chapterId,
      'title': title,
      'updatedAt': updatedAt!.toUtc().toIso8601String(),
      'filePath': filePath,
      'pageCount': pageCount,
      'roomCreatedBy': roomCreatedBy,
      'pdfState': _pdfReadingStateToJson(pdfState ?? const PdfReadingState()),
    };
  }

  /// Parses one raw tab map. Returns `null` for Settings, unknown kinds, or
  /// malformed PDF entries so partial sessions can still recover cleanly.
  static SavedDesktopTab? tryFromJson(Object? raw) {
    if (raw is! Map<Object?, Object?>) return null;
    final kind = raw['kind'];
    if (kind == DesktopTabKind.home.name) {
      return const SavedDesktopTab.home();
    }
    if (kind != DesktopTabKind.pdf.name) {
      // Deliberately skips Settings and unknown tab kinds.
      return null;
    }

    final documentId = _nonEmptyString(raw['documentId']);
    final chapterId = _nonEmptyString(raw['chapterId']);
    final title = _nonEmptyString(raw['title']);
    final rawUpdatedAt = _nonEmptyString(raw['updatedAt']);
    if (documentId == null ||
        chapterId == null ||
        title == null ||
        rawUpdatedAt == null) {
      return null;
    }

    final updatedAt = DateTime.tryParse(rawUpdatedAt)?.toUtc();
    if (updatedAt == null) {
      return null;
    }

    final filePath = _nonEmptyString(raw['filePath']);
    final pageCount = _positiveInt(raw['pageCount']);
    final roomCreatedBy = _nonEmptyString(raw['roomCreatedBy']);
    final pdfState = _parsePdfReadingState(raw['pdfState']);

    return SavedDesktopTab.pdf(
      documentId: documentId,
      chapterId: chapterId,
      title: title,
      updatedAt: updatedAt,
      filePath: filePath,
      pageCount: pageCount,
      roomCreatedBy: roomCreatedBy,
      pdfState: pdfState,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is SavedDesktopTab &&
        other.kind == kind &&
        other.documentId == documentId &&
        other.chapterId == chapterId &&
        other.title == title &&
        other.updatedAt == updatedAt &&
        other.filePath == filePath &&
        other.pageCount == pageCount &&
        other.roomCreatedBy == roomCreatedBy &&
        other.pdfState == pdfState;
  }

  @override
  int get hashCode => Object.hash(
        kind,
        documentId,
        chapterId,
        title,
        updatedAt,
        filePath,
        pageCount,
        roomCreatedBy,
        pdfState,
      );
}

/// Versioned snapshot of a user's Windows desktop tab strip.
///
/// Enforces W4/W6 invariants on both creation and parse:
/// - Exactly one Home tab at index `0`.
/// - Settings is never included.
/// - Intentional duplicate PDF tabs are preserved in order.
/// - `activeTabSlot` always points inside `0..tabs.length - 1`, falling back
///   to the nearest preceding valid tab when a previously active entry is
///   dropped (such as Settings).
@immutable
class DesktopSessionSnapshot {
  DesktopSessionSnapshot({
    this.schemaVersion = kDesktopSessionSchemaVersion,
    required this.userId,
    required this.savedAt,
    required List<SavedDesktopTab> tabs,
    required int activeTabSlot,
  })  : tabs = List<SavedDesktopTab>.unmodifiable(tabs),
        activeTabSlot =
            tabs.isEmpty ? 0 : activeTabSlot.clamp(0, tabs.length - 1);

  final int schemaVersion;
  final String userId;
  final DateTime savedAt;
  final List<SavedDesktopTab> tabs;
  final int activeTabSlot;

  /// Builds a normalized snapshot from live runtime [DesktopTab] instances.
  factory DesktopSessionSnapshot.fromTabs({
    required String userId,
    required List<DesktopTab> tabs,
    required String activeTabId,
    DateTime? savedAt,
  }) {
    final normalized = <SavedDesktopTab>[const SavedDesktopTab.home()];
    int activeInputIndex = 0;
    for (int i = 0; i < tabs.length; i++) {
      if (tabs[i].id == activeTabId) {
        activeInputIndex = i;
        break;
      }
    }

    int mappedActiveSlot = 0;
    for (int i = 0; i < tabs.length; i++) {
      if (normalized.length >= kMaxSavedDesktopTabs) break;
      final tab = tabs[i];
      if (tab.isHome) {
        if (i <= activeInputIndex) {
          mappedActiveSlot = 0;
        }
        continue;
      }
      final saved = SavedDesktopTab.fromDesktopTab(tab);
      if (saved == null) continue; // Skips Settings and non-persistable tabs.

      final newSlot = normalized.length;
      normalized.add(saved);
      if (i <= activeInputIndex) {
        mappedActiveSlot = newSlot;
      }
    }

    return DesktopSessionSnapshot(
      userId: userId,
      savedAt: (savedAt ?? DateTime.now()).toUtc(),
      tabs: normalized,
      activeTabSlot: mappedActiveSlot,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'schemaVersion': schemaVersion,
      'userId': userId,
      'savedAt': savedAt.toUtc().toIso8601String(),
      'activeTabSlot': activeTabSlot,
      'tabs': tabs.map((tab) => tab.toJson()).toList(growable: false),
    };
  }

  String encode() => jsonEncode(toJson());

  /// Canonical JSON representation excluding volatile [savedAt] so identical
  /// tab strips and reading states can skip redundant disk writes.
  String contentSignature() => jsonEncode(<String, Object?>{
        'schemaVersion': schemaVersion,
        'userId': userId,
        'activeTabSlot': activeTabSlot,
        'tabs': tabs.map((tab) => tab.toJson()).toList(growable: false),
      });

  /// Safely decodes and validates a JSON string for [expectedUserId].
  /// Returns `null` on corrupt JSON, wrong version, or user mismatch.
  static DesktopSessionSnapshot? tryDecode(
    String? raw, {
    required String expectedUserId,
  }) {
    if (raw == null || raw.isEmpty || expectedUserId.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      return tryFromJson(decoded, expectedUserId: expectedUserId);
    } catch (_) {
      return null;
    }
  }

  /// Strictly parses a decoded JSON object for [expectedUserId].
  static DesktopSessionSnapshot? tryFromJson(
    Object? root, {
    required String expectedUserId,
  }) {
    if (expectedUserId.isEmpty || root is! Map<Object?, Object?>) {
      return null;
    }

    final version = root['schemaVersion'];
    if (version != kDesktopSessionSchemaVersion) {
      return null;
    }

    final userId = _nonEmptyString(root['userId']);
    if (userId != expectedUserId) {
      return null;
    }

    final rawTabs = root['tabs'];
    if (rawTabs is! List<Object?>) {
      return null;
    }

    final rawSavedAt = _nonEmptyString(root['savedAt']);
    final savedAt = (rawSavedAt != null ? DateTime.tryParse(rawSavedAt) : null)
            ?.toUtc() ??
        DateTime.now().toUtc();

    final rawActiveSlotObj = root['activeTabSlot'];
    final rawActiveSlot = rawActiveSlotObj is int ? rawActiveSlotObj : 0;

    final normalized = <SavedDesktopTab>[const SavedDesktopTab.home()];
    int mappedActiveSlot = 0;

    for (int i = 0; i < rawTabs.length; i++) {
      if (normalized.length >= kMaxSavedDesktopTabs) break;
      final parsed = SavedDesktopTab.tryFromJson(rawTabs[i]);
      if (parsed == null) continue; // Skips Settings, unknown, malformed tabs.

      if (parsed.isHome) {
        if (i <= rawActiveSlot) {
          mappedActiveSlot = 0;
        }
        continue;
      }

      final newSlot = normalized.length;
      normalized.add(parsed);
      if (i <= rawActiveSlot) {
        mappedActiveSlot = newSlot;
      }
    }

    return DesktopSessionSnapshot(
      schemaVersion: kDesktopSessionSchemaVersion,
      userId: expectedUserId,
      savedAt: savedAt,
      tabs: normalized,
      activeTabSlot: mappedActiveSlot,
    );
  }
}

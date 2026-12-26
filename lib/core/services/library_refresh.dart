import 'package:flutter/foundation.dart';

/// Categories of local library mutations that can affect other mounted screens.
enum LibraryChangeKind {
  room,
  subject,
  chapter,
  documentCreated,
  documentUpdated,
  documentDeleted,
}

/// Describes a completed local mutation so relevant screens refresh once
/// without requiring users to leave and reopen views.
@immutable
class LibraryChangeEvent {
  const LibraryChangeEvent({
    required this.kind,
    this.roomId,
    this.subjectId,
    this.chapterId,
    this.documentId,
    this.updatedAt,
    this.pageCount,
    this.fileSize,
    this.filePath,
    this.source,
  });

  const LibraryChangeEvent.room({
    this.roomId,
    this.source,
  })  : kind = LibraryChangeKind.room,
        subjectId = null,
        chapterId = null,
        documentId = null,
        updatedAt = null,
        pageCount = null,
        fileSize = null,
        filePath = null;

  const LibraryChangeEvent.subject({
    required this.roomId,
    this.subjectId,
    this.source,
  })  : kind = LibraryChangeKind.subject,
        chapterId = null,
        documentId = null,
        updatedAt = null,
        pageCount = null,
        fileSize = null,
        filePath = null;

  const LibraryChangeEvent.chapter({
    required this.roomId,
    required this.subjectId,
    this.chapterId,
    this.source,
  })  : kind = LibraryChangeKind.chapter,
        documentId = null,
        updatedAt = null,
        pageCount = null,
        fileSize = null,
        filePath = null;

  const LibraryChangeEvent.documentCreated({
    this.roomId,
    this.subjectId,
    required this.chapterId,
    this.documentId,
    this.source,
  })  : kind = LibraryChangeKind.documentCreated,
        updatedAt = null,
        pageCount = null,
        fileSize = null,
        filePath = null;

  const LibraryChangeEvent.documentUpdated({
    this.roomId,
    this.subjectId,
    this.chapterId,
    required this.documentId,
    this.updatedAt,
    this.pageCount,
    this.fileSize,
    this.filePath,
    this.source,
  }) : kind = LibraryChangeKind.documentUpdated;

  const LibraryChangeEvent.documentDeleted({
    this.roomId,
    this.subjectId,
    required this.chapterId,
    required this.documentId,
    this.source,
  })  : kind = LibraryChangeKind.documentDeleted,
        updatedAt = null,
        pageCount = null,
        fileSize = null,
        filePath = null;

  final LibraryChangeKind kind;
  final String? roomId;
  final String? subjectId;
  final String? chapterId;
  final String? documentId;
  final DateTime? updatedAt;
  final int? pageCount;
  final int? fileSize;
  final String? filePath;

  /// Optional emitter reference so the screen that initiated and already
  /// refreshed itself can ignore its own broadcast.
  final Object? source;

  LibraryChangeEvent copyWithSource(Object? source) {
    return LibraryChangeEvent(
      kind: kind,
      roomId: roomId,
      subjectId: subjectId,
      chapterId: chapterId,
      documentId: documentId,
      updatedAt: updatedAt,
      pageCount: pageCount,
      fileSize: fileSize,
      filePath: filePath,
      source: source,
    );
  }
}

/// Lightweight in-process notifier for completed local mutations.
///
/// Screens subscribe while mounted: if they are the active route they refresh
/// immediately; otherwise they set a dirty flag and refresh once on return.
class LibraryRefreshBus extends ChangeNotifier {
  LibraryRefreshBus();

  static final LibraryRefreshBus instance = LibraryRefreshBus();

  LibraryChangeEvent? _lastEvent;

  LibraryChangeEvent? get lastEvent => _lastEvent;

  void notify(LibraryChangeEvent event, {Object? source}) {
    _lastEvent = source != null ? event.copyWithSource(source) : event;
    notifyListeners();
  }
}

/// Runs the global scan flow: scans pages, opens configuration, and emits a
/// [LibraryChangeEvent] only when the configuration save succeeds.
Future<LibraryChangeEvent?> runScanFlow({
  required Future<List<String>?> Function() scan,
  required Future<LibraryChangeEvent?> Function(List<String> imagePaths)
      openConfig,
  required LibraryRefreshBus bus,
}) async {
  final imagePaths = await scan();
  if (imagePaths == null || imagePaths.isEmpty) {
    return null;
  }
  final event = await openConfig(imagePaths);
  if (event != null) {
    bus.notify(event);
  }
  return event;
}

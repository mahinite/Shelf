import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/core/services/document_cache_manager.dart';
import 'package:shelf/core/services/library_refresh.dart';
import 'package:shelf/core/services/list_load_controller.dart';
import 'package:shelf/features/documents/models/document.dart';

void main() {
  group('LibraryRefreshBus & scan flow', () {
    test('notifies listeners on successful mutation and preserves source', () {
      final bus = LibraryRefreshBus();
      final source = Object();
      final received = <LibraryChangeEvent>[];
      bus.addListener(() {
        final event = bus.lastEvent;
        if (event != null) received.add(event);
      });

      bus.notify(
        const LibraryChangeEvent.subject(roomId: 'room-1', subjectId: 'sub-1'),
        source: source,
      );

      expect(received, hasLength(1));
      expect(received.single.kind, equals(LibraryChangeKind.subject));
      expect(received.single.roomId, equals('room-1'));
      expect(received.single.subjectId, equals('sub-1'));
      expect(identical(received.single.source, source), isTrue);
    });

    test('successful scan upload notifies bus with documentCreated event',
        () async {
      final bus = LibraryRefreshBus();
      final events = <LibraryChangeEvent>[];
      bus.addListener(() => events.add(bus.lastEvent!));

      final result = await runScanFlow(
        scan: () async => ['/tmp/page1.jpg'],
        openConfig: (paths) async {
          expect(paths, equals(['/tmp/page1.jpg']));
          return const LibraryChangeEvent.documentCreated(
            roomId: 'r1',
            subjectId: 's1',
            chapterId: 'c1',
            documentId: 'd1',
          );
        },
        bus: bus,
      );

      expect(result, isNotNull);
      expect(events, hasLength(1));
      expect(events.single.kind, equals(LibraryChangeKind.documentCreated));
      expect(events.single.chapterId, equals('c1'));
      expect(events.single.documentId, equals('d1'));
    });

    test('successful scan append notifies bus with updated document metadata',
        () async {
      final bus = LibraryRefreshBus();
      final events = <LibraryChangeEvent>[];
      bus.addListener(() => events.add(bus.lastEvent!));
      final updatedAt = DateTime.utc(2026, 12, 26, 10, 0, 0);

      await runScanFlow(
        scan: () async => ['/tmp/page2.jpg'],
        openConfig: (_) async => LibraryChangeEvent.documentUpdated(
          roomId: 'r1',
          subjectId: 's1',
          chapterId: 'c1',
          documentId: 'd1',
          updatedAt: updatedAt,
          pageCount: 2,
          fileSize: 4096,
          filePath: 'documents/notes-d1.pdf',
        ),
        bus: bus,
      );

      expect(events, hasLength(1));
      expect(events.single.kind, equals(LibraryChangeKind.documentUpdated));
      expect(events.single.documentId, equals('d1'));
      expect(events.single.updatedAt, equals(updatedAt));
      expect(events.single.pageCount, equals(2));
    });

    test('cancelled scanner returns early and does not trigger refresh',
        () async {
      final bus = LibraryRefreshBus();
      var configOpened = false;
      var notified = 0;
      bus.addListener(() => notified++);

      for (final cancelled in <List<String>?>[null, <String>[]]) {
        final result = await runScanFlow(
          scan: () async => cancelled,
          openConfig: (_) async {
            configOpened = true;
            return const LibraryChangeEvent.documentCreated(chapterId: 'c1');
          },
          bus: bus,
        );
        expect(result, isNull);
      }

      expect(configOpened, isFalse);
      expect(notified, equals(0));
    });

    test('cancelled or failed scan config does not trigger refresh', () async {
      final bus = LibraryRefreshBus();
      var notified = 0;
      bus.addListener(() => notified++);

      final result = await runScanFlow(
        scan: () async => ['/tmp/page1.jpg'],
        openConfig: (_) async => null,
        bus: bus,
      );

      expect(result, isNull);
      expect(notified, equals(0));
    });
  });

  group('ListLoadController cache, failure, and race protection', () {
    test('initial load reads cache then replaces with live remote data',
        () async {
      var readCount = 0;
      final written = <List<Map<String, dynamic>>>[];
      final snapshots = <List<String>>[];

      final controller = ListLoadController<String>(
        readCache: () async {
          readCount++;
          return [
            {'name': 'Cached Room'},
          ];
        },
        writeCache: (items) async => written.add(items),
        fetchRemote: () async => ['Fresh Room'],
        fromJson: (j) => j['name'] as String,
        toJson: (s) => {'name': s},
      );

      final failedWithExisting = await controller.load(
        isMounted: () => true,
        onChanged: () => snapshots.add(List.of(controller.items)),
        errorPrefix: 'Error',
      );

      expect(failedWithExisting, isFalse);
      expect(readCount, equals(1));
      expect(snapshots, equals([['Cached Room'], ['Fresh Room']]));
      expect(controller.error, isNull);
      expect(controller.isLoading, isFalse);
      expect(written.single, equals([{'name': 'Fresh Room'}]));
    });

    test('refresh skips stale cache so displayed data never flickers',
        () async {
      var readCount = 0;
      final snapshots = <List<String>>[];
      var remoteItems = ['Initial'];

      final controller = ListLoadController<String>(
        readCache: () async {
          readCount++;
          return [
            {'name': 'Stale Cached'},
          ];
        },
        writeCache: (_) async {},
        fetchRemote: () async => List.of(remoteItems),
        fromJson: (j) => j['name'] as String,
        toJson: (s) => {'name': s},
      );

      await controller.load(
        isMounted: () => true,
        onChanged: () {},
        errorPrefix: 'Error',
      );
      expect(readCount, equals(1));

      remoteItems = ['Initial', 'Newly Created'];
      final failed = await controller.load(
        isMounted: () => true,
        onChanged: () => snapshots.add(List.of(controller.items)),
        errorPrefix: 'Error',
        useCache: false,
      );

      expect(failed, isFalse);
      expect(readCount, equals(1));
      expect(snapshots, equals([['Initial', 'Newly Created']]));
    });

    test('failed refresh preserves existing displayed items without error view',
        () async {
      var shouldFail = false;
      final controller = ListLoadController<String>(
        readCache: () async => null,
        writeCache: (_) async {},
        fetchRemote: () async {
          if (shouldFail) throw Exception('Network offline');
          return ['Saved Room'];
        },
        fromJson: (j) => j['name'] as String,
        toJson: (s) => {'name': s},
      );

      await controller.load(
        isMounted: () => true,
        onChanged: () {},
        errorPrefix: 'Could not load rooms.',
      );
      expect(controller.items, equals(['Saved Room']));

      shouldFail = true;
      final failedWithExisting = await controller.load(
        isMounted: () => true,
        onChanged: () {},
        errorPrefix: 'Could not load rooms.',
        useCache: false,
      );

      expect(failedWithExisting, isTrue);
      expect(controller.items, equals(['Saved Room']));
      expect(controller.error, isNull);
      expect(controller.isLoading, isFalse);
    });

    test('failed cold start with no cache exposes error message', () async {
      final controller = ListLoadController<String>(
        readCache: () async => null,
        writeCache: (_) async {},
        fetchRemote: () async => throw Exception('offline'),
        fromJson: (j) => j['name'] as String,
        toJson: (s) => {'name': s},
      );

      final failedWithExisting = await controller.load(
        isMounted: () => true,
        onChanged: () {},
        errorPrefix: 'Could not load rooms.',
      );

      expect(failedWithExisting, isFalse);
      expect(controller.items, isEmpty);
      expect(controller.error, contains('Could not load rooms.'));
      expect(controller.isLoading, isFalse);
    });

    test('stale response cannot overwrite newer data or cache', () async {
      final first = Completer<List<String>>();
      final second = Completer<List<String>>();
      var call = 0;
      final written = <List<Map<String, dynamic>>>[];

      final controller = ListLoadController<String>(
        readCache: () async => null,
        writeCache: (items) async => written.add(items),
        fetchRemote: () {
          call++;
          return call == 1 ? first.future : second.future;
        },
        fromJson: (j) => j['name'] as String,
        toJson: (s) => {'name': s},
      );

      final load1 = controller.load(
        isMounted: () => true,
        onChanged: () {},
        errorPrefix: 'Error',
        useCache: false,
      );
      final load2 = controller.load(
        isMounted: () => true,
        onChanged: () {},
        errorPrefix: 'Error',
        useCache: false,
      );

      // Newer request finishes first.
      second.complete(['New Data']);
      await load2;
      expect(controller.items, equals(['New Data']));

      // Older request arrives late — must be discarded.
      first.complete(['Stale Data']);
      await load1;
      expect(controller.items, equals(['New Data']));
      expect(written, hasLength(1));
      expect(written.single, equals([{'name': 'New Data'}]));
    });

    test('does not notify or write cache after widget unmounts', () async {
      final completer = Completer<List<String>>();
      var mounted = true;
      var changed = 0;
      var written = 0;

      final controller = ListLoadController<String>(
        readCache: () async => null,
        writeCache: (_) async => written++,
        fetchRemote: () => completer.future,
        fromJson: (j) => j['name'] as String,
        toJson: (s) => {'name': s},
      );

      final future = controller.load(
        isMounted: () => mounted,
        onChanged: () => changed++,
        errorPrefix: 'Error',
        useCache: false,
      );

      mounted = false;
      completer.complete(['Late Data']);
      await future;

      expect(changed, equals(0));
      expect(written, equals(0));
      expect(controller.items, isEmpty);
    });
  });

  group('PDF cache invalidation for appended documents', () {
    test('updatedAt change produces a distinct cache key', () {
      final t1 = DateTime.utc(2026, 12, 26, 10, 0, 0);
      final t2 = DateTime.utc(2026, 12, 26, 10, 5, 0);

      final docV1 = Document(
        id: 'doc-1',
        chapterId: 'ch-1',
        title: 'Notes',
        createdAt: t1,
        updatedAt: t1,
        position: 0,
      );
      final docV2 = Document(
        id: 'doc-1',
        chapterId: 'ch-1',
        title: 'Notes',
        createdAt: t1,
        updatedAt: t2,
        position: 0,
      );

      final keyV1 = DocumentCacheManager.cacheKeyFor(docV1);
      final keyV2 = DocumentCacheManager.cacheKeyFor(docV2);

      expect(keyV1, equals(DocumentCacheManager.cacheKeyForId('doc-1', t1)));
      expect(keyV2, equals(DocumentCacheManager.cacheKeyForId('doc-1', t2)));
      expect(keyV1, isNot(equals(keyV2)));
    });

    test('invalidateCacheKey removes old version and ignores cleanup errors',
        () async {
      final removed = <String>[];
      final oldKey = DocumentCacheManager.cacheKeyForId(
        'doc-1',
        DateTime.utc(2026, 12, 26, 10, 0, 0),
      );

      await DocumentCacheManager.invalidateCacheKey(
        oldKey,
        removeFile: (key) async => removed.add(key),
      );
      expect(removed, equals([oldKey]));

      // Must not throw if cache removal fails.
      await DocumentCacheManager.invalidateCacheKey(
        oldKey,
        removeFile: (_) async => throw Exception('cache busy'),
      );
    });
  });
}

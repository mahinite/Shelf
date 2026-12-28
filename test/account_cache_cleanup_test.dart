import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/core/services/account_cache_cleanup.dart';
import 'package:shelf/core/services/cache_service.dart';

void main() {
  late Directory tempDir;
  late CacheService cacheService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('shelf_account_cache_');
    cacheService = CacheService.forTesting(tempDir);
    SharedPreferences.setMockInitialValues({
      'theme_mode': 'dark',
      'haptics_enabled': false,
      'window_width': 1200.0,
    });
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'Windows sign-out clears desktop session, list caches, and PDF cache so User B sees nothing offline',
    () async {
      await cacheService.writeList('rooms', [
        {'id': 'room-a', 'name': 'User A Physics'},
      ]);
      await cacheService.writeList('chapters_s1', [
        {'id': 'chap-a', 'name': 'Thermodynamics'},
      ]);
      await cacheService.writeList('documents_c1', [
        {'id': 'doc-a', 'title': 'Midterm Notes.pdf'},
      ]);

      final fakePdfCache = <String>{'doc-a_123456'};
      String? clearedSessionUserId;

      await AccountCacheCleanup.clearForSignOut(
        userId: 'user-a',
        isWindows: true,
        clearDesktopSession: (id) async {
          clearedSessionUserId = id;
        },
        clearListCache: cacheService.clearAll,
        clearPdfCache: () async {
          fakePdfCache.clear();
        },
      );

      // User B launches offline after User A signs out.
      expect(clearedSessionUserId, equals('user-a'));
      expect(await cacheService.readList('rooms'), isNull);
      expect(await cacheService.readList('chapters_s1'), isNull);
      expect(await cacheService.readList('documents_c1'), isNull);
      expect(fakePdfCache, isEmpty);

      // Unrelated preferences remain untouched.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('theme_mode'), equals('dark'));
      expect(prefs.getBool('haptics_enabled'), isFalse);
      expect(prefs.getDouble('window_width'), equals(1200.0));
    },
  );

  test(
    'Android sign-out clears list caches and PDF cache without touching desktop session hooks',
    () async {
      await cacheService.writeList('rooms', [
        {'id': 'room-a', 'name': 'User A Chemistry'},
      ]);
      final fakePdfCache = <String>{'doc-a_999'};
      bool desktopClearCalled = false;

      await AccountCacheCleanup.clearForSignOut(
        userId: 'user-a',
        isWindows: false,
        clearDesktopSession: (_) async {
          desktopClearCalled = true;
        },
        clearListCache: cacheService.clearAll,
        clearPdfCache: () async {
          fakePdfCache.clear();
        },
      );

      expect(desktopClearCalled, isFalse);
      expect(await cacheService.readList('rooms'), isNull);
      expect(fakePdfCache, isEmpty);
    },
  );

  test(
    'cleanup failures never throw or trap the user and logs omit user IDs',
    () async {
      bool listClearAttempted = false;
      bool pdfClearAttempted = false;
      final logs = <String>[];

      await AccountCacheCleanup.clearForSignOut(
        userId: 'secret-user-id-123',
        isWindows: true,
        clearDesktopSession: (_) async {
          throw const FileSystemException('locked');
        },
        clearListCache: () async {
          listClearAttempted = true;
          throw const FileSystemException('permission denied');
        },
        clearPdfCache: () async {
          pdfClearAttempted = true;
          throw StateError('cache busy');
        },
        logWarning: logs.add,
      );

      expect(listClearAttempted, isTrue);
      expect(pdfClearAttempted, isTrue);
      expect(logs, hasLength(3));
      for (final message in logs) {
        expect(message, isNot(contains('secret-user-id-123')));
        expect(message, isNot(contains('permission denied')));
      }
    },
  );
}

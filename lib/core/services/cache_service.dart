import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Singleton JSON-file cache service.
///
/// Stores list data as JSON files under `<appDocumentsDir>/cache/<key>.json`
/// to support stale-while-revalidate loading on list screens.
///
/// Mirrors the singleton pattern used by [WorkerClient]:
/// `CacheService._()` private constructor with a single `instance` accessor.
class CacheService {
  CacheService._({Future<Directory> Function()? baseDirectoryProvider})
      : _baseDirectoryProvider =
            baseDirectoryProvider ?? getApplicationDocumentsDirectory;

  @visibleForTesting
  factory CacheService.forTesting(Directory baseDirectory) => CacheService._(
        baseDirectoryProvider: () async => baseDirectory,
      );

  static final CacheService instance = CacheService._();

  final Future<Directory> Function() _baseDirectoryProvider;

  /// Resolves (and creates if necessary) the cache directory at
  /// `<appDocumentsDir>/cache`.
  Future<Directory> _getCacheDir({bool createIfMissing = true}) async {
    final base = await _baseDirectoryProvider();
    final cacheDir = Directory('${base.path}/cache');
    if (createIfMissing && !await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }
    return cacheDir;
  }

  /// Reads a cached list identified by [key].
  ///
  /// Returns the decoded list, or `null` if the file does not exist or
  /// cannot be parsed. Never throws — caching failures must not break
  /// the calling screen.
  Future<List<Map<String, dynamic>>?> readList(String key) async {
    try {
      final cacheDir = await _getCacheDir(createIfMissing: false);
      final file = File('${cacheDir.path}/$key.json');
      if (!await file.exists()) return null;
      final contents = await file.readAsString();
      final data = jsonDecode(contents);
      if (data is! List) return null;
      return data
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (e, stack) {
      if (kDebugMode) {
        debugPrint('CacheService.readList failed for key=$key: $e');
        debugPrintStack(stackTrace: stack);
      }
      return null;
    }
  }

  /// Writes [items] to cache under [key], creating the `cache/` subdirectory
  /// if needed. Failures are logged via [debugPrint] in debug builds rather
  /// than rethrown.
  Future<void> writeList(String key, List<Map<String, dynamic>> items) async {
    try {
      final cacheDir = await _getCacheDir();
      final file = File('${cacheDir.path}/$key.json');
      await file.writeAsString(jsonEncode(items));
    } catch (e, stack) {
      if (kDebugMode) {
        debugPrint('CacheService.writeList failed for key=$key: $e');
        debugPrintStack(stackTrace: stack);
      }
    }
  }

  /// Deletes the entire `cache/` directory and all cached files.
  Future<void> clearAll() async {
    try {
      final cacheDir = await _getCacheDir(createIfMissing: false);
      if (await cacheDir.exists()) {
        await cacheDir.delete(recursive: true);
      }
    } catch (e, stack) {
      if (kDebugMode) {
        debugPrint('CacheService.clearAll failed (${e.runtimeType})');
        debugPrintStack(stackTrace: stack);
      }
    }
  }
}

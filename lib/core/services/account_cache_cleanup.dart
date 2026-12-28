import 'package:flutter/foundation.dart';

import '../platform/platform_support.dart';
import '../tabs/desktop_session_coordinator.dart';
import 'cache_service.dart';
import 'document_cache_manager.dart';

/// Coordinates clearing account-specific local caches during logout and
/// account deletion across both Android and Windows.
///
/// Intentionally leaves unrelated app preferences untouched (theme mode,
/// haptics toggle, and Windows window geometry).
class AccountCacheCleanup {
  AccountCacheCleanup._();

  /// Clears locally persisted account data for the signing-out account:
  /// - Windows persisted desktop tab session (on Windows only)
  /// - JSON hierarchy list cache (`CacheService`)
  /// - Cached PDF files (`DocumentCacheManager`)
  ///
  /// Cleanup failures are caught and logged safely without user IDs or
  /// document contents so they never trap the user on logout.
  static Future<void> clearForSignOut({
    required String? userId,
    bool? isWindows,
    Future<void> Function(String? userId)? clearDesktopSession,
    Future<void> Function()? clearListCache,
    Future<void> Function()? clearPdfCache,
    void Function(String message)? logWarning,
  }) async {
    final windows = isWindows ?? PlatformSupport.isWindows;
    final log = logWarning ?? _defaultLog;

    if (windows) {
      try {
        await (clearDesktopSession ?? DesktopSessionCoordinator.clearForSignOut)(
          userId,
        );
      } catch (e) {
        log('AccountCacheCleanup: desktop session clear failed (${e.runtimeType})');
      }
    }

    try {
      await (clearListCache ?? CacheService.instance.clearAll)();
    } catch (e) {
      log('AccountCacheCleanup: list cache clear failed (${e.runtimeType})');
    }

    try {
      await (clearPdfCache ?? DocumentCacheManager.instance.emptyCache)();
    } catch (e) {
      log('AccountCacheCleanup: PDF cache clear failed (${e.runtimeType})');
    }
  }

  static void _defaultLog(String message) {
    if (kDebugMode) {
      debugPrint(message);
    }
  }
}

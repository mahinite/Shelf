import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'desktop_session.dart';

/// Per-user local storage for Windows desktop tab sessions, backed by
/// [SharedPreferences].
///
/// Mirrors [HapticService]'s injectable `prefsProvider` pattern so unit tests
/// can exercise persistence and error handling without platform channels.
class DesktopSessionStore {
  DesktopSessionStore({
    Future<SharedPreferences> Function()? prefsProvider,
  }) : _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  static final DesktopSessionStore instance = DesktopSessionStore();

  static const String keyPrefix = 'desktop_session_v1_';

  static String keyForUser(String userId) => '$keyPrefix$userId';

  final Future<SharedPreferences> Function() _prefsProvider;

  /// Loads and strictly validates the saved session for [userId].
  /// Returns `null` when unset, corrupt, outdated, mismatched, or unreadable.
  Future<DesktopSessionSnapshot?> load(String userId) async {
    if (userId.isEmpty) return null;
    try {
      final prefs = await _prefsProvider();
      final raw = prefs.getString(keyForUser(userId));
      return DesktopSessionSnapshot.tryDecode(raw, expectedUserId: userId);
    } catch (e) {
      debugPrint('DesktopSessionStore.load failed: $e');
      return null;
    }
  }

  /// Persists [snapshot] under its user-scoped key.
  ///
  /// Rethrows storage failures so shutdown callers can log them and apply
  /// their non-blocking close policy explicitly.
  Future<void> save(DesktopSessionSnapshot snapshot) async {
    if (snapshot.userId.isEmpty) return;
    final prefs = await _prefsProvider();
    final encoded = snapshot.encode();
    final wrote = await prefs.setString(keyForUser(snapshot.userId), encoded);
    if (!wrote) {
      throw StateError('SharedPreferences.setString returned false');
    }
  }

  /// Clears the saved session for [userId], logging any storage error so
  /// sign-out is never blocked.
  Future<void> clear(String userId) async {
    if (userId.isEmpty) return;
    try {
      final prefs = await _prefsProvider();
      await prefs.remove(keyForUser(userId));
    } catch (e) {
      debugPrint('DesktopSessionStore.clear failed: $e');
    }
  }
}

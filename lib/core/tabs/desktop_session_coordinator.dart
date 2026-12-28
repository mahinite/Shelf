import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/documents/models/document.dart';
import '../platform/platform_support.dart';
import '../services/crash_logger.dart';
import '../services/library_refresh.dart';
import 'desktop_session.dart';
import 'desktop_session_store.dart';
import 'desktop_tab_controller.dart';

/// Enables Windows startup/shutdown phase timing logs in debug/profile builds,
/// or in Release builds launched with `--dart-define=SHELF_TIMING=true`.
const bool kShelfTimingEnabled =
    kDebugMode || kProfileMode || bool.fromEnvironment('SHELF_TIMING');

/// Emits a concise `[timing]` log line when [kShelfTimingEnabled] is true.
void logDesktopTiming(String message) {
  if (kShelfTimingEnabled) {
    debugPrint('[timing] $message');
  }
}

/// Coordinates W6 Windows desktop session persistence, offline-safe deferred
/// Supabase verification, and non-blocking close flushing.
///
/// Design invariants:
/// - Network/timeout/server errors mean "unverified", never "deleted or revoked".
///   Restored tabs stay open on cached PDFs and are re-verified when connectivity
///   returns (backoff timer, app resume/window focus, or `LibraryRefreshBus`).
/// - Only a definitive Supabase 2xx list response drops missing/RLS-inaccessible
///   restored tabs and triggers the single summary notice.
/// - Freshly opened tabs created after startup are never auto-dropped by
///   verification of an earlier restored batch.
/// - Both structural (`250ms`) and silent PDF reading-state (`500ms`) changes
///   schedule debounced saves; saves are single-flight coalesced, skip no-op
///   writes using `contentSignature()` (excluding volatile `savedAt`), and
///   never block shutdown if persistence fails or times out.
/// - `flushAndAllowClose()` exposes a delayed [showClosingIndicator] signal so
///   slow saves show accessible feedback without flashing on fast closes.
/// - Sign-out cancels pending saves, clears the user's stored session, and
///   suppresses any late `dispose()` flush.
class DesktopSessionCoordinator {
  DesktopSessionCoordinator({
    required this.userId,
    required this.controller,
    DesktopSessionStore? store,
    Future<List<Document>> Function(List<String> documentIds)? verifyDocuments,
    Future<void> Function()? allowWindowDestroy,
    this.onDocumentsUnavailable,
    bool Function()? isAuthSessionActive,
    LibraryRefreshBus? refreshBus,
    this.structuralDebounce = const Duration(milliseconds: 250),
    this.silentDebounce = const Duration(milliseconds: 500),
    this.saveTimeout = const Duration(milliseconds: 1500),
    this.closingFeedbackDelay = const Duration(milliseconds: 150),
    this.verifyTimeout = const Duration(seconds: 5),
    this.minVerifyInterval = const Duration(seconds: 5),
    this.retryBackoff = const <Duration>[
      Duration(seconds: 15),
      Duration(seconds: 30),
      Duration(seconds: 60),
      Duration(seconds: 120),
    ],
    void Function(Object error, StackTrace stackTrace)? logError,
  })  : _store = store ?? DesktopSessionStore.instance,
        _verifyDocuments = verifyDocuments,
        _allowWindowDestroy = allowWindowDestroy,
        _isAuthSessionActive = isAuthSessionActive,
        _refreshBus = refreshBus ?? LibraryRefreshBus.instance,
        _logError = logError ?? CrashLogger.logError {
    if (userId.isNotEmpty) {
      _activeByUserId[userId] = this;
    }
    controller.addListener(_onControllerChanged);
    _refreshBus.addListener(_onLibraryRefresh);
  }

  /// Active coordinators indexed by authenticated `userId` so `SettingsScreen`
  /// can cancel pending saves and clear storage before `signOut()` without
  /// threading coordinator instances through nested navigator routes.
  static final Map<String, DesktopSessionCoordinator> _activeByUserId =
      <String, DesktopSessionCoordinator>{};

  /// Cancels any pending save for [userId], prevents `dispose()` from
  /// re-writing state, and clears [userId]'s saved Windows session store entry.
  static Future<void> clearForSignOut(
    String? userId, {
    DesktopSessionStore? store,
  }) async {
    if (userId == null || userId.isEmpty) return;
    _activeByUserId[userId]?.markSessionCleared();
    await (store ?? DesktopSessionStore.instance).clear(userId);
  }

  final String userId;
  final DesktopTabController controller;
  final DesktopSessionStore _store;
  final Future<List<Document>> Function(List<String> documentIds)?
      _verifyDocuments;
  final Future<void> Function()? _allowWindowDestroy;
  final void Function(int droppedDocumentCount)? onDocumentsUnavailable;
  final bool Function()? _isAuthSessionActive;
  final LibraryRefreshBus _refreshBus;
  final void Function(Object error, StackTrace stackTrace) _logError;

  final Duration structuralDebounce;
  final Duration silentDebounce;
  final Duration saveTimeout;
  final Duration closingFeedbackDelay;
  final Duration verifyTimeout;
  final Duration minVerifyInterval;
  final List<Duration> retryBackoff;

  /// Restored tab IDs grouped by `documentId` awaiting a definitive Supabase
  /// response. Freshly opened user tabs are never inserted here.
  final Map<String, Set<String>> _unverifiedTabIdsByDocId =
      <String, Set<String>>{};

  final ValueNotifier<bool> _showClosingIndicator = ValueNotifier<bool>(false);

  /// Becomes `true` only if `flushAndAllowClose()` takes longer than
  /// [closingFeedbackDelay], allowing the shell to display a calm
  /// `"Saving session…"` indicator without flickering on fast closes.
  ValueListenable<bool> get showClosingIndicator => _showClosingIndicator;

  bool _started = false;
  bool _isRestoring = false;
  bool _isClosing = false;
  bool _sessionCleared = false;
  bool _disposed = false;
  bool _verificationInFlight = false;
  bool _hasShownUnavailableNotice = false;
  DateTime? _lastVerifyAttemptAt;
  int _retryAttempt = 0;

  Timer? _saveTimer;
  bool _pendingStructuralSave = false;
  Timer? _retryTimer;
  Timer? _closingFeedbackTimer;

  Future<void>? _inFlightSave;
  bool _saveDirtyDuringInFlight = false;
  String? _lastSavedSignature;
  int _saveWriteCount = 0;
  int _skippedSaveCount = 0;

  @visibleForTesting
  int get unverifiedDocumentCount => _unverifiedTabIdsByDocId.length;

  @visibleForTesting
  bool get isRestoring => _isRestoring;

  @visibleForTesting
  bool get isClosing => _isClosing;

  @visibleForTesting
  bool get isSessionCleared => _sessionCleared;

  @visibleForTesting
  int get saveWriteCount => _saveWriteCount;

  @visibleForTesting
  int get skippedSaveCount => _skippedSaveCount;

  bool _isSessionStillValid() {
    if (_sessionCleared || userId.isEmpty) return false;
    final customCheck = _isAuthSessionActive;
    if (customCheck != null) {
      return customCheck();
    }
    try {
      final session = Supabase.instance.client.auth.currentSession;
      return session != null && session.user.id == userId;
    } catch (_) {
      // In tests where Supabase isn't initialized, rely on explicit flags.
      return true;
    }
  }

  /// Idempotently loads the saved session for [userId], hydrates the tab
  /// controller immediately from minimal persisted metadata (offline-safe),
  /// and kicks off background Supabase verification.
  Future<void> start() async {
    if (_started || _disposed || _sessionCleared || userId.isEmpty) return;
    _started = true;
    _isRestoring = true;

    final startSw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
    bool shouldVerify = false;
    int restoredCount = 0;
    try {
      final loadSw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
      final snapshot = await _store.load(userId);
      loadSw?.stop();
      logDesktopTiming(
        'session.load ms=${loadSw?.elapsedMilliseconds ?? 0} '
        'found=${snapshot != null} savedTabs=${snapshot?.tabs.length ?? 0}',
      );

      if (_disposed || _sessionCleared || _isClosing || snapshot == null) {
        return;
      }

      // If the user already opened tabs before async load finished, never
      // clobber their live tab strip.
      if (controller.count > 1) {
        return;
      }

      final restoreSw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
      final restoredPdfs = controller.restoreSession(
        tabs: snapshot.tabs,
        activeTabSlot: snapshot.activeTabSlot,
      );
      restoreSw?.stop();
      restoredCount = restoredPdfs.length;
      // Seed signature with the exact hydrated content so a clean startup with
      // no changes does not re-write the same session bytes on close.
      _lastSavedSignature = snapshot.contentSignature();
      logDesktopTiming(
        'session.restore ms=${restoreSw?.elapsedMilliseconds ?? 0} '
        'pdfTabs=$restoredCount active=${controller.activeTabId}',
      );

      for (final tab in restoredPdfs) {
        final docId = tab.document?.id;
        if (docId == null || docId.isEmpty) continue;
        _unverifiedTabIdsByDocId.putIfAbsent(docId, () => <String>{}).add(tab.id);
      }
      shouldVerify = _unverifiedTabIdsByDocId.isNotEmpty;
    } catch (error, stack) {
      _logError(error, stack);
    } finally {
      _isRestoring = false;
      startSw?.stop();
      logDesktopTiming(
        'session.start totalMs=${startSw?.elapsedMilliseconds ?? 0} '
        'restoredPdfs=$restoredCount willVerify=$shouldVerify',
      );
    }

    if (shouldVerify) {
      unawaited(verifyPendingDocuments(force: true));
    }
  }

  /// Suppresses all future saves (including on `dispose()` / close) and cancels
  /// pending timers. Called immediately before `signOut()`.
  void markSessionCleared() {
    _sessionCleared = true;
    _lastSavedSignature = null;
    _saveDirtyDuringInFlight = false;
    _cancelTimers();
  }

  /// Schedules a save after a structural tab change (open, close, activate,
  /// reorder, metadata update). Upgrades any slower pending silent save to the
  /// shorter structural debounce window.
  void scheduleStructuralSave() {
    if (!_canScheduleSave()) return;
    if (_pendingStructuralSave && (_saveTimer?.isActive ?? false)) return;

    _saveTimer?.cancel();
    _pendingStructuralSave = true;
    _saveTimer = Timer(structuralDebounce, _runScheduledSave);
  }

  /// Schedules a save after a silent `notify: false` PDF reading-state update.
  /// Keeps any sooner structural save timer untouched.
  void scheduleSilentSave() {
    if (!_canScheduleSave()) return;
    if (_saveTimer?.isActive ?? false) return;

    _pendingStructuralSave = false;
    _saveTimer = Timer(silentDebounce, _runScheduledSave);
  }

  /// Re-checks unverified restored documents when the app resumes or window
  /// regains focus.
  void onWindowResumedOrFocused() {
    if (_disposed || _isClosing || _sessionCleared) return;
    if (_unverifiedTabIdsByDocId.isEmpty) return;
    unawaited(verifyPendingDocuments());
  }

  /// Verifies all currently unverified restored documents in one batch query.
  ///
  /// - Network, timeout, or server errors leave tabs intact with NO notice and
  ///   schedule bounded exponential backoff retry.
  /// - Only a definitive returned list removes confirmed missing/inaccessible
  ///   restored tabs and triggers [onDocumentsUnavailable] once.
  Future<void> verifyPendingDocuments({bool force = false}) async {
    if (_disposed ||
        _isClosing ||
        _sessionCleared ||
        _verificationInFlight ||
        _unverifiedTabIdsByDocId.isEmpty) {
      return;
    }
    if (!_isSessionStillValid()) return;

    final now = DateTime.now();
    if (!force &&
        _lastVerifyAttemptAt != null &&
        now.difference(_lastVerifyAttemptAt!) < minVerifyInterval) {
      return;
    }

    _retryTimer?.cancel();
    _retryTimer = null;
    _verificationInFlight = true;
    _lastVerifyAttemptAt = now;

    final docIds = List<String>.unmodifiable(_unverifiedTabIdsByDocId.keys);
    final verifySw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
    String outcome = 'offline';
    try {
      final verifier = _verifyDocuments ?? _defaultVerifyDocuments;
      final accessibleDocs = await verifier(docIds);
      if (_disposed || _isClosing || _sessionCleared) {
        outcome = 'canceled';
        return;
      }

      _retryAttempt = 0;

      final accessibleById = <String, Document>{
        for (final doc in accessibleDocs) doc.id: doc,
      };
      final tabsToClose = <String>{};
      final droppedDocIds = <String>{};
      bool anyUpdated = false;

      for (final docId in docIds) {
        final trackedTabIds = _unverifiedTabIdsByDocId.remove(docId);
        final freshDoc = accessibleById[docId];
        if (freshDoc != null) {
          if (controller.updateDocument(freshDoc)) {
            anyUpdated = true;
          }
        } else if (trackedTabIds != null && trackedTabIds.isNotEmpty) {
          final survivingTracked = trackedTabIds
              .where((tabId) => controller.tabById(tabId) != null)
              .toSet();
          if (survivingTracked.isNotEmpty) {
            tabsToClose.addAll(survivingTracked);
            droppedDocIds.add(docId);
          }
        }
      }

      if (tabsToClose.isNotEmpty) {
        controller.closeTabsByIds(tabsToClose);
        if (!_hasShownUnavailableNotice && droppedDocIds.isNotEmpty) {
          _hasShownUnavailableNotice = true;
          onDocumentsUnavailable?.call(droppedDocIds.length);
        }
      }

      // Note: controller.updateDocument / closeTabsByIds already notify
      // _onControllerChanged() -> scheduleStructuralSave() when state actually
      // changed, so no unconditional save is needed on a clean no-op verify.
      outcome = 'ok(updated=$anyUpdated,dropped=${droppedDocIds.length})';
    } catch (_) {
      // Network error, timeout, or transient server/auth failure means Shelf
      // cannot verify access yet. Keep all restored tabs open from cache and
      // retry once connectivity returns.
      _scheduleRetry();
    } finally {
      verifySw?.stop();
      _verificationInFlight = false;
      logDesktopTiming(
        'session.verify ms=${verifySw?.elapsedMilliseconds ?? 0} '
        'docs=${docIds.length} outcome=$outcome',
      );
    }
  }

  /// Synchronously captures all live PDF tab states and flushes them to disk
  /// without closing the window (e.g., on app backgrounding / inactive).
  ///
  /// Ignored while [isClosing] is `true` so lifecycle events emitted during
  /// shutdown never race [flushAndAllowClose].
  Future<void> flushNow({String reason = 'flushNow'}) async {
    _saveTimer?.cancel();
    _saveTimer = null;
    _pendingStructuralSave = false;

    if (_disposed ||
        _isClosing ||
        _isRestoring ||
        _sessionCleared ||
        !_isSessionStillValid()) {
      return;
    }

    await _captureAndSave(reason: reason);
  }

  /// Concrete Windows exit flow shared by title-bar `×`, `Alt+F4`, and `Ctrl+W`:
  /// 1. Guards against re-entrancy (`_isClosing`).
  /// 2. Cancels debounce and retry timers.
  /// 3. Starts the delayed `"Saving session…"` feedback timer.
  /// 4. Captures live PDF reading state synchronously via snapshot providers and
  ///    coalesces onto any in-flight save within a single [saveTimeout] budget.
  /// 5. Persists safely; write failures/timeouts are logged and **never** block
  ///    window shutdown.
  /// 6. Releases close prevention and terminates via [exitAction] or
  ///    `allowWindowDestroy`.
  Future<void> flushAndAllowClose({
    String reason = 'close',
    Future<void> Function()? exitAction,
  }) async {
    if (_isClosing) return;
    _isClosing = true;
    _cancelTimers();

    final totalSw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
    final budgetSw = Stopwatch()..start();

    _closingFeedbackTimer?.cancel();
    _closingFeedbackTimer = Timer(closingFeedbackDelay, () {
      if (!_disposed) {
        _showClosingIndicator.value = true;
      }
    });

    try {
      if (!_isRestoring && !_sessionCleared && _isSessionStillValid()) {
        await _captureAndSave(
          reason: reason,
          budgetSw: budgetSw,
        );
      }
    } catch (error, stack) {
      // Defensive catch so unexpected capture errors can never trap the user.
      _logError(error, stack);
    } finally {
      final destroySw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
      try {
        final action =
            exitAction ?? _allowWindowDestroy ?? _defaultAllowWindowDestroy;
        await action();
      } catch (error, stack) {
        _logError(error, stack);
      } finally {
        destroySw?.stop();
        totalSw?.stop();
        _closingFeedbackTimer?.cancel();
        _closingFeedbackTimer = null;
        if (!_disposed && _showClosingIndicator.value) {
          _showClosingIndicator.value = false;
        }
        logDesktopTiming(
          'session.close reason=$reason '
          'destroyActionMs=${destroySw?.elapsedMilliseconds ?? 0} '
          'totalMs=${totalSw?.elapsedMilliseconds ?? 0} '
          'writes=$_saveWriteCount skipped=$_skippedSaveCount',
        );
      }
    }
  }

  /// Detaches listeners, cancels timers, and unregisters this coordinator.
  /// Performs a best-effort save only when unmounting normally without
  /// sign-out or an active close/in-flight write.
  void dispose() {
    if (_disposed) return;
    final shouldBestEffortFlush = !_isClosing &&
        !_isRestoring &&
        !_sessionCleared &&
        _inFlightSave == null &&
        _isSessionStillValid();
    _disposed = true;
    _cancelTimers();
    _closingFeedbackTimer?.cancel();
    _closingFeedbackTimer = null;

    if (identical(_activeByUserId[userId], this)) {
      _activeByUserId.remove(userId);
    }
    controller.removeListener(_onControllerChanged);
    _refreshBus.removeListener(_onLibraryRefresh);

    if (shouldBestEffortFlush) {
      final snapshot = _buildSnapshot();
      final signature = snapshot.contentSignature();
      if (signature != _lastSavedSignature) {
        unawaited(
          _store.save(snapshot).timeout(saveTimeout).then((_) {
            _lastSavedSignature = signature;
            _saveWriteCount++;
          }).catchError((Object error, StackTrace stack) {
            _logError(error, stack);
          }),
        );
      } else {
        _skippedSaveCount++;
      }
    }

    _showClosingIndicator.dispose();
  }

  bool _canScheduleSave() =>
      !_disposed &&
      !_isRestoring &&
      !_isClosing &&
      !_sessionCleared &&
      _isSessionStillValid();

  void _cancelTimers() {
    _saveTimer?.cancel();
    _saveTimer = null;
    _pendingStructuralSave = false;
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  void _onControllerChanged() {
    if (_disposed || _isClosing) return;

    // Prune any restored unverified tab IDs that the user closed manually.
    if (_unverifiedTabIdsByDocId.isNotEmpty) {
      final openIds = controller.tabs.map((t) => t.id).toSet();
      _unverifiedTabIdsByDocId.removeWhere((_, tabIds) {
        tabIds.removeWhere((id) => !openIds.contains(id));
        return tabIds.isEmpty;
      });
      if (_unverifiedTabIdsByDocId.isEmpty) {
        _retryTimer?.cancel();
        _retryTimer = null;
      }
    }

    scheduleStructuralSave();
  }

  void _onLibraryRefresh() {
    if (_disposed || _isClosing || _sessionCleared) return;
    if (_unverifiedTabIdsByDocId.isEmpty) return;
    unawaited(verifyPendingDocuments());
  }

  void _runScheduledSave() {
    _saveTimer = null;
    final wasStructural = _pendingStructuralSave;
    _pendingStructuralSave = false;
    if (!_canScheduleSave()) return;
    unawaited(
      _captureAndSave(reason: wasStructural ? 'structural' : 'silent'),
    );
  }

  DesktopSessionSnapshot _buildSnapshot() {
    controller.captureAllPdfStates();
    return DesktopSessionSnapshot.fromTabs(
      userId: userId,
      tabs: controller.tabs,
      activeTabId: controller.activeTabId,
    );
  }

  Duration _remainingTimeout(Stopwatch? budgetSw) {
    if (budgetSw == null) return saveTimeout;
    final remaining = saveTimeout - budgetSw.elapsed;
    return remaining.isNegative ? Duration.zero : remaining;
  }

  Future<void> _captureAndSave({
    String reason = 'scheduled',
    Stopwatch? budgetSw,
  }) async {
    // Coalesce onto any in-flight save so SharedPreferences never sees
    // overlapping concurrent writes from lifecycle + close triggers.
    final existing = _inFlightSave;
    if (existing != null) {
      _saveDirtyDuringInFlight = true;
      final waitTimeout = _remainingTimeout(budgetSw);
      if (waitTimeout == Duration.zero) {
        logDesktopTiming('session.save SKIP_BUDGET reason=$reason');
        return;
      }
      try {
        await existing.timeout(waitTimeout);
      } catch (_) {
        // Error/timeout logged by the in-flight owner.
      }
      // If the prior write is still hung on the platform channel after our
      // timeout budget, do not pile another write on top of it.
      if (_inFlightSave != null) {
        logDesktopTiming('session.save SKIP_STALLED reason=$reason');
        return;
      }
      if (_sessionCleared || (!_isClosing && _disposed)) {
        return;
      }
    }

    final writeTimeout = _remainingTimeout(budgetSw);
    if (budgetSw != null && writeTimeout == Duration.zero) {
      logDesktopTiming('session.save SKIP_BUDGET reason=$reason');
      return;
    }

    final captureSw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
    final snapshot = _buildSnapshot();
    final signature = snapshot.contentSignature();
    captureSw?.stop();

    if (signature == _lastSavedSignature) {
      _skippedSaveCount++;
      logDesktopTiming(
        'session.save SKIP_UNCHANGED reason=$reason '
        'captureMs=${captureSw?.elapsedMilliseconds ?? 0} '
        'skipped=$_skippedSaveCount',
      );
      return;
    }

    final completer = Completer<void>();
    _inFlightSave = completer.future;
    _saveDirtyDuringInFlight = false;
    final saveSw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
    bool succeeded = false;
    bool timedOut = false;

    void markSettled() {
      if (identical(_inFlightSave, completer.future)) {
        _inFlightSave = null;
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    }

    Object? saveError;
    StackTrace? saveStack;
    try {
      final rawSave = _store.save(snapshot);
      rawSave.then<void>(
        (_) {
          markSettled();
        },
        onError: (Object error, StackTrace stack) {
          saveError = error;
          saveStack = stack;
          if (timedOut) {
            _logError(error, stack);
          }
          markSettled();
        },
      );

      await completer.future.timeout(writeTimeout);
      if (saveError != null) {
        Error.throwWithStackTrace(
          saveError!,
          saveStack ?? StackTrace.current,
        );
      }
      _lastSavedSignature = signature;
      _saveWriteCount++;
      succeeded = true;
    } on TimeoutException catch (error, stack) {
      timedOut = true;
      _logError(error, stack);
    } catch (error, stack) {
      markSettled();
      _logError(error, stack);
    } finally {
      saveSw?.stop();
      logDesktopTiming(
        'session.save ${succeeded ? "OK" : (timedOut ? "TIMEOUT" : "ERR")} '
        'reason=$reason '
        'captureMs=${captureSw?.elapsedMilliseconds ?? 0} '
        'saveMs=${saveSw?.elapsedMilliseconds ?? 0} '
        'sigChars=${signature.length} '
        'writes=$_saveWriteCount skipped=$_skippedSaveCount',
      );
    }

    // If state changed while writing during normal operation, run one
    // coalesced trailing capture/write.
    if (_saveDirtyDuringInFlight &&
        !_disposed &&
        !_sessionCleared &&
        !_isClosing &&
        _isSessionStillValid()) {
      _saveDirtyDuringInFlight = false;
      await _captureAndSave(reason: 'coalesced');
    }
  }

  void _scheduleRetry() {
    if (_disposed ||
        _isClosing ||
        _sessionCleared ||
        _unverifiedTabIdsByDocId.isEmpty ||
        retryBackoff.isEmpty) {
      return;
    }

    final index = _retryAttempt.clamp(0, retryBackoff.length - 1);
    final delay = retryBackoff[index];
    if (_retryAttempt < retryBackoff.length - 1) {
      _retryAttempt++;
    }

    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      unawaited(verifyPendingDocuments(force: true));
    });
  }

  Future<List<Document>> _defaultVerifyDocuments(
    List<String> documentIds,
  ) async {
    final data = await Supabase.instance.client
        .from('documents')
        .select()
        .inFilter('id', documentIds)
        .timeout(verifyTimeout);
    return (data as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .map(Document.fromJson)
        .toList();
  }

  Future<void> _defaultAllowWindowDestroy() async {
    if (!PlatformSupport.isWindows) return;
    final preventSw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
    try {
      await _platformSetPreventClose(false);
    } catch (error, stack) {
      _logError(error, stack);
    } finally {
      preventSw?.stop();
      logDesktopTiming(
        'window.setPreventClose(false) ms=${preventSw?.elapsedMilliseconds ?? 0}',
      );
    }

    final destroySw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
    await _platformDestroyWindow();
    destroySw?.stop();
    logDesktopTiming(
      'window.destroy ms=${destroySw?.elapsedMilliseconds ?? 0}',
    );
  }

  Future<void> _platformSetPreventClose(bool prevent) async {
    // Kept as a tiny indirection so non-Windows test runs never touch channels.
    if (!PlatformSupport.isWindows) return;
    await windowClosePlatformBridge.setPreventClose(prevent);
  }

  Future<void> _platformDestroyWindow() async {
    if (!PlatformSupport.isWindows) return;
    await windowClosePlatformBridge.destroy();
  }
}

/// Thin platform wrapper around `window_manager` close APIs.
///
/// Bound inside `lib/main.dart` on Windows so `desktop_session_coordinator.dart`
/// avoids importing `window_manager` directly in pure Dart/widget test runs.
class DesktopWindowCloseBridge {
  Future<void> Function(bool prevent) setPreventClose = (_) async {};
  Future<void> Function() destroy = () async {};
}

final DesktopWindowCloseBridge windowClosePlatformBridge =
    DesktopWindowCloseBridge();

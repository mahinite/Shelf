import 'package:flutter/foundation.dart';

import '../../features/documents/models/document.dart';
import 'desktop_session.dart';
import 'desktop_tab.dart';

/// State controller for Windows browser-style tabs.
///
/// Follows Shelf's existing [ChangeNotifier] pattern (matching
/// `LibraryRefreshBus`). Enforces these invariants across every operation:
/// - Exactly one Home tab exists, pinned at index `0`.
/// - Home cannot be closed or moved.
/// - At most one Settings tab exists; reopening focuses it.
/// - Every PDF open creates a new tab with a unique ID, independent of
///   [Document.id], inserted immediately after the active tab.
/// - Each PDF tab holds its own independent [PdfReadingState].
/// - Active tab ID always references a tab currently in [tabs].
/// - Listeners are notified only when state actually changes.
class _ClosedTabEntry {
  const _ClosedTabEntry({
    required this.tab,
    required this.originalIndex,
  });

  final DesktopTab tab;
  final int originalIndex;
}

/// Synchronous, read-only callback returning the latest valid [PdfReadingState]
/// for a mounted PDF tab right before [DesktopTabController.closeTab] captures
/// the tab into closed-tab history.
///
/// Must never mutate controller state, emit notifications, or retain widget or
/// controller references inside the returned state object.
typedef PdfStateSnapshotProvider = PdfReadingState? Function();

class DesktopTabController extends ChangeNotifier {
  DesktopTabController()
      : _tabs = <DesktopTab>[const DesktopTab.home(id: homeTabId)],
        _activeTabId = homeTabId;

  static const String homeTabId = 'home';
  static const String settingsTabId = 'settings';

  /// Maximum number of recently closed tabs retained in memory for
  /// `Ctrl+Shift+T`. Older entries are evicted FIFO when the limit is exceeded.
  /// History is intentionally session-only and not persisted across restarts.
  static const int maxClosedHistory = 20;

  /// Bounds for the ephemeral paired-tab split ratio.
  static const double minSplitRatio = 0.25;
  static const double maxSplitRatio = 0.75;
  static const double defaultSplitRatio = 0.5;

  final List<DesktopTab> _tabs;
  final List<_ClosedTabEntry> _closedHistory = <_ClosedTabEntry>[];
  final Map<String, PdfStateSnapshotProvider> _pdfStateSnapshotProviders =
      <String, PdfStateSnapshotProvider>{};
  String _activeTabId;
  int _nextPdfTabSequence = 1;

  // Ephemeral paired-tab split state (never persisted in W6 session storage).
  String? _leftTabId;
  String? _rightTabId;
  DesktopSplitPane _activePane = DesktopSplitPane.left;
  double _splitRatio = defaultSplitRatio;

  /// Immutable snapshot of tabs in visual order. Home is always at index `0`.
  List<DesktopTab> get tabs => List<DesktopTab>.unmodifiable(_tabs);

  String get activeTabId => _activeTabId;

  DesktopTab get activeTab =>
      _tabs.firstWhere((tab) => tab.id == _activeTabId);

  int get activeIndex => _tabs.indexWhere((tab) => tab.id == _activeTabId);

  int get count => _tabs.length;

  bool get hasSettingsTab => _tabs.any((tab) => tab.isSettings);

  int get closedHistoryCount => _closedHistory.length;

  bool get canReopenClosedTab => _closedHistory.isNotEmpty;

  String? get leftTabId => _leftTabId;

  String? get rightTabId => _rightTabId;

  DesktopSplitPane get activePane => _activePane;

  double get splitRatio => _splitRatio;

  bool get isPaired => _leftTabId != null && _rightTabId != null;

  /// True when a pair exists and the currently active tab belongs to it.
  bool get isActiveTabInPair =>
      isPaired && (_activeTabId == _leftTabId || _activeTabId == _rightTabId);

  DesktopTab? get leftTab => _leftTabId == null ? null : tabById(_leftTabId!);

  DesktopTab? get rightTab =>
      _rightTabId == null ? null : tabById(_rightTabId!);

  /// Returns the tab ID for the last-active pane inside the current pair, or
  /// `null` when no pair exists.
  String? get lastActivePairedTabId => !isPaired
      ? null
      : (_activePane == DesktopSplitPane.left ? _leftTabId : _rightTabId);

  bool isTabInPair(String tabId) =>
      isPaired && (tabId == _leftTabId || tabId == _rightTabId);

  DesktopSplitPane? paneForTab(String tabId) {
    if (!isPaired) return null;
    if (tabId == _leftTabId) return DesktopSplitPane.left;
    if (tabId == _rightTabId) return DesktopSplitPane.right;
    return null;
  }

  /// Computes 1-based display-only duplicate numbers (`#1`, `#2`, ...) for PDF
  /// tabs sharing the exact same title in left-to-right strip order. Unique
  /// titles are omitted so titles and W6 storage remain unchanged.
  Map<String, int> pdfDuplicateNumbers() {
    final idsByTitle = <String, List<String>>{};
    for (final tab in _tabs) {
      if (!tab.isPdf) continue;
      idsByTitle.putIfAbsent(tab.title, () => <String>[]).add(tab.id);
    }
    final result = <String, int>{};
    for (final ids in idsByTitle.values) {
      if (ids.length <= 1) continue;
      for (int i = 0; i < ids.length; i++) {
        result[ids[i]] = i + 1;
      }
    }
    return result;
  }

  DesktopTab? tabById(String tabId) {
    for (final tab in _tabs) {
      if (tab.id == tabId) return tab;
    }
    return null;
  }

  int indexOfTab(String tabId) => _tabs.indexWhere((tab) => tab.id == tabId);

  String _allocatePdfTabId() => 'pdf-${_nextPdfTabSequence++}';

  int _insertIndexAfterActive() {
    final current = activeIndex;
    final raw = current < 0 ? _tabs.length : (current + 1).clamp(1, _tabs.length);
    return _avoidPairGap(raw);
  }

  int _avoidPairGap(int index) {
    if (!isPaired) return index;
    final leftIdx = indexOfTab(_leftTabId!);
    final rightIdx = indexOfTab(_rightTabId!);
    if (leftIdx > 0 && rightIdx == leftIdx + 1 && index == rightIdx) {
      return (rightIdx + 1).clamp(1, _tabs.length);
    }
    return index;
  }

  void _clearPairState() {
    _leftTabId = null;
    _rightTabId = null;
    _activePane = DesktopSplitPane.left;
    _splitRatio = defaultSplitRatio;
  }

  void _moveTabAdjacent(
    String tabIdToMove,
    String anchorTabId, {
    required bool afterAnchor,
  }) {
    final moveIdx = indexOfTab(tabIdToMove);
    if (moveIdx <= 0) return;
    final tab = _tabs.removeAt(moveIdx);
    final anchorIdx = indexOfTab(anchorTabId);
    if (anchorIdx <= 0) {
      _tabs.insert(moveIdx.clamp(1, _tabs.length), tab);
      return;
    }
    final targetIdx =
        (afterAnchor ? anchorIdx + 1 : anchorIdx).clamp(1, _tabs.length);
    _tabs.insert(targetIdx, tab);
  }

  /// Derives logical tab stops where any active pair counts as a single stop
  /// resolving to its last-active pane. Never mutates [_tabs] or W6 storage.
  List<String> _logicalTabStopIds() {
    if (!isPaired) {
      return <String>[for (final tab in _tabs) tab.id];
    }
    final pairTarget = lastActivePairedTabId!;
    final stops = <String>[];
    for (final tab in _tabs) {
      if (tab.id == _leftTabId) {
        stops.add(pairTarget);
      } else if (tab.id == _rightTabId) {
        continue;
      } else {
        stops.add(tab.id);
      }
    }
    return stops;
  }

  /// Pairs two existing distinct PDF tabs side by side, placing [rightTabId]
  /// immediately after [leftTabId] in the tab strip.
  bool createPair(
    String leftTabId,
    String rightTabId, {
    DesktopSplitPane activePane = DesktopSplitPane.left,
  }) {
    if (leftTabId == rightTabId) return false;
    final left = tabById(leftTabId);
    final right = tabById(rightTabId);
    if (left == null || right == null || !left.isPdf || !right.isPdf) {
      return false;
    }

    _moveTabAdjacent(rightTabId, leftTabId, afterAnchor: true);
    _leftTabId = leftTabId;
    _rightTabId = rightTabId;
    _activePane = activePane;
    _activeTabId = activePane == DesktopSplitPane.left ? leftTabId : rightTabId;
    _splitRatio = defaultSplitRatio;
    notifyListeners();
    return true;
  }

  /// Pairs [otherTabId] beside the currently active PDF tab (active on the
  /// left, [otherTabId] on the right).
  bool pairWithActiveTab(
    String otherTabId, {
    DesktopSplitPane activePane = DesktopSplitPane.left,
  }) {
    if (!activeTab.isPdf) return false;
    return createPair(_activeTabId, otherTabId, activePane: activePane);
  }

  /// Replaces only [pane]'s PDF inside the current pair using an already-open
  /// PDF tab. The displaced tab remains open as an ordinary unpaired tab, and
  /// the newly chosen tab moves immediately adjacent to its partner.
  bool replacePaneTab(DesktopSplitPane pane, String newTabId) {
    if (!isPaired) return false;
    final candidate = tabById(newTabId);
    if (candidate == null || !candidate.isPdf) return false;

    final otherId = pane == DesktopSplitPane.left ? _rightTabId! : _leftTabId!;
    if (newTabId == otherId) return false;

    final currentId =
        pane == DesktopSplitPane.left ? _leftTabId! : _rightTabId!;
    if (newTabId == currentId) {
      return focusPane(pane);
    }

    if (pane == DesktopSplitPane.left) {
      _moveTabAdjacent(newTabId, _rightTabId!, afterAnchor: false);
      _leftTabId = newTabId;
    } else {
      _moveTabAdjacent(newTabId, _leftTabId!, afterAnchor: true);
      _rightTabId = newTabId;
    }
    _activePane = pane;
    _activeTabId = newTabId;
    notifyListeners();
    return true;
  }

  /// Focuses [pane] inside the current pair and makes its tab active.
  bool focusPane(DesktopSplitPane pane) {
    if (!isPaired) return false;
    final targetId =
        pane == DesktopSplitPane.left ? _leftTabId! : _rightTabId!;
    if (_activePane == pane && _activeTabId == targetId) return false;
    _activePane = pane;
    _activeTabId = targetId;
    notifyListeners();
    return true;
  }

  /// Exits paired view without closing either PDF tab. If a paired pane was
  /// focused, its PDF becomes the active full-width tab.
  bool exitSplit() {
    if (!isPaired) return false;
    _clearPairState();
    notifyListeners();
    return true;
  }

  /// Updates the ephemeral divider ratio, clamped to [minSplitRatio]..[maxSplitRatio].
  bool setSplitRatio(double ratio) {
    if (!ratio.isFinite) return false;
    final clamped = ratio.clamp(minSplitRatio, maxSplitRatio);
    if ((clamped - _splitRatio).abs() < 1e-4) return false;
    _splitRatio = clamped;
    notifyListeners();
    return true;
  }

  /// Opens [document] in a brand-new PDF tab inserted beside the active tab
  /// (never wedged between paired tabs).
  ///
  /// Always allocates a unique tab ID even if [document.id] is already open.
  /// Set [activate] to `false` to open in the background without changing the
  /// active tab.
  DesktopTab openPdf(
    Document document, {
    String? roomCreatedBy,
    bool activate = true,
    PdfReadingState initialState = const PdfReadingState(),
  }) {
    final tab = DesktopTab.pdf(
      id: _allocatePdfTabId(),
      document: document,
      roomCreatedBy: roomCreatedBy,
      pdfState: initialState,
    );
    _tabs.insert(_insertIndexAfterActive(), tab);
    if (activate) {
      _activeTabId = tab.id;
    }
    notifyListeners();
    return tab;
  }

  /// Opens the singleton Settings tab beside the active tab (never wedged
  /// between paired tabs), or focuses the existing Settings tab if open.
  DesktopTab openSettings({bool activate = true}) {
    final existingIndex = _tabs.indexWhere((tab) => tab.isSettings);
    if (existingIndex >= 0) {
      final existing = _tabs[existingIndex];
      if (activate && _activeTabId != existing.id) {
        _activeTabId = existing.id;
        notifyListeners();
      }
      return existing;
    }

    const tab = DesktopTab.settings(id: settingsTabId);
    _tabs.insert(_insertIndexAfterActive(), tab);
    if (activate) {
      _activeTabId = tab.id;
    }
    notifyListeners();
    return tab;
  }

  /// Activates an existing tab by [tabId]. Selecting a paired tab restores
  /// split view and focuses that specific pane. Selecting an unrelated tab,
  /// Home, or Settings leaves any pair intact in the strip.
  bool activateTab(String tabId) {
    final index = indexOfTab(tabId);
    if (index < 0) return false;

    final pane = paneForTab(tabId);
    final paneChanged = pane != null && _activePane != pane;
    if (_activeTabId == tabId && !paneChanged) return false;

    _activeTabId = tabId;
    if (pane != null) {
      _activePane = pane;
    }
    notifyListeners();
    return true;
  }

  /// Focuses the pinned Home tab (`Ctrl+T`), leaving any pair intact.
  bool focusHomeTab() => activateTab(homeTabId);

  /// Switches to the next logical tab stop, wrapping from the last stop back
  /// to Home (`Ctrl+Tab`). Treats a paired view as one tab stop.
  bool activateNextTab() {
    final stops = _logicalTabStopIds();
    if (stops.length <= 1) return false;
    final currentStop = _currentLogicalStopIndex(stops);
    final nextStop = (currentStop + 1) % stops.length;
    return activateTab(stops[nextStop]);
  }

  /// Switches to the previous logical tab stop, wrapping from Home to the last
  /// stop (`Ctrl+Shift+Tab`). Treats a paired view as one tab stop.
  bool activatePreviousTab() {
    final stops = _logicalTabStopIds();
    if (stops.length <= 1) return false;
    final currentStop = _currentLogicalStopIndex(stops);
    final prevStop = (currentStop - 1 + stops.length) % stops.length;
    return activateTab(stops[prevStop]);
  }

  /// Activates the 1-based logical tab stop at [number] (`Ctrl+1`..`Ctrl+9`),
  /// where `1` is Home and any active pair counts as one position focusing its
  /// last-active pane. Returns `false` when out of range.
  bool activateTabAtNumber(int number) {
    if (number < 1 || number > 9) return false;
    final stops = _logicalTabStopIds();
    final index = number - 1;
    if (index >= stops.length) return false;
    return activateTab(stops[index]);
  }

  int _currentLogicalStopIndex(List<String> stops) {
    final targetId = isActiveTabInPair ? lastActivePairedTabId! : _activeTabId;
    final idx = stops.indexOf(targetId);
    return idx < 0 ? 0 : idx;
  }

  /// Registers a synchronous pre-close snapshot [provider] for an existing PDF
  /// tab. Ignored for missing or non-PDF tabs.
  void registerPdfStateSnapshotProvider(
    String tabId,
    PdfStateSnapshotProvider provider,
  ) {
    final tab = tabById(tabId);
    if (tab == null || !tab.isPdf) return;
    _pdfStateSnapshotProviders[tabId] = provider;
  }

  /// Unregisters [provider] only if it is still the active entry for [tabId].
  ///
  /// Uses [identical] so a delayed `dispose()` from an older widget instance
  /// never removes a newer provider registered for the same [tabId].
  void unregisterPdfStateSnapshotProvider(
    String tabId,
    PdfStateSnapshotProvider provider,
  ) {
    if (identical(_pdfStateSnapshotProviders[tabId], provider)) {
      _pdfStateSnapshotProviders.remove(tabId);
    }
  }

  @visibleForTesting
  bool hasPdfStateSnapshotProvider(String tabId) =>
      _pdfStateSnapshotProviders.containsKey(tabId);

  @override
  void dispose() {
    _pdfStateSnapshotProviders.clear();
    super.dispose();
  }

  /// Closes the tab identified by [tabId].
  ///
  /// Home cannot be closed and is never recorded in closed-tab history.
  /// For PDF tabs, synchronously captures the latest valid [PdfReadingState]
  /// from any registered [PdfStateSnapshotProvider] while both the tab and
  /// provider are still registered, then removes both before appending the
  /// immutable snapshot to closed-tab history. Closing the active tab selects
  /// its immediate left neighbor. Closing an inactive tab preserves the active
  /// tab. Returns `true` if a tab was closed.
  bool closeTab(String tabId) {
    final index = indexOfTab(tabId);
    if (index <= 0) return false; // Missing (-1) or pinned Home (0).

    final closingActive = _activeTabId == tabId;
    final closingPaired = isTabInPair(tabId);
    final wasActiveTabInPair = isActiveTabInPair;
    final String? survivorId = closingPaired
        ? (tabId == _leftTabId ? _rightTabId : _leftTabId)
        : null;
    var tabToClose = _tabs[index];
    final provider = _pdfStateSnapshotProviders[tabId];

    // 1. Capture synchronously while tab AND provider are still registered.
    //    Contract: provider() must be synchronous and read-only (no mutations).
    if (tabToClose.isPdf && provider != null) {
      final latestState = provider();
      if (latestState != null && latestState != tabToClose.pdfState) {
        tabToClose = tabToClose.copyWith(pdfState: latestState);
      }
    }

    // 2. Remove the tab and its snapshot provider AFTER capture finishes.
    _tabs.removeAt(index);
    _pdfStateSnapshotProviders.remove(tabId);

    // 3. Save the captured immutable snapshot in closed-tab history.
    _closedHistory.add(
      _ClosedTabEntry(tab: tabToClose, originalIndex: index),
    );
    if (_closedHistory.length > maxClosedHistory) {
      _closedHistory.removeAt(0);
    }

    if (closingPaired) {
      _clearPairState();
      if ((closingActive || wasActiveTabInPair) &&
          survivorId != null &&
          tabById(survivorId) != null) {
        _activeTabId = survivorId;
      } else if (closingActive) {
        _activeTabId = _tabs[index - 1].id;
      }
    } else if (closingActive) {
      _activeTabId = _tabs[index - 1].id;
    }

    notifyListeners();
    return true;
  }

  /// Reopens the most recently closed tab from the in-memory history stack
  /// (`Ctrl+Shift+T`).
  ///
  /// - PDF tabs receive a new unique tab ID while preserving their saved
  ///   [PdfReadingState] and `roomCreatedBy`.
  /// - Duplicate PDFs remain completely independent.
  /// - Settings respects its singleton invariant (focusing the existing tab if
  ///   already open).
  /// - Returns `null` without notifying when history is empty.
  DesktopTab? reopenLastClosedTab({bool activate = true}) {
    if (_closedHistory.isEmpty) return null;

    final entry = _closedHistory.removeLast();
    if (entry.tab.isSettings) {
      final existingIndex = _tabs.indexWhere((tab) => tab.isSettings);
      if (existingIndex >= 0) {
        final existing = _tabs[existingIndex];
        if (activate && _activeTabId != existing.id) {
          _activeTabId = existing.id;
          notifyListeners();
        }
        return existing;
      }

      const tab = DesktopTab.settings(id: settingsTabId);
      final insertIndex = _avoidPairGap(entry.originalIndex.clamp(1, _tabs.length));
      _tabs.insert(insertIndex, tab);
      if (activate) {
        _activeTabId = tab.id;
      }
      notifyListeners();
      return tab;
    }

    if (entry.tab.isPdf && entry.tab.document != null) {
      final tab = DesktopTab.pdf(
        id: _allocatePdfTabId(),
        document: entry.tab.document!,
        roomCreatedBy: entry.tab.roomCreatedBy,
        pdfState: entry.tab.pdfState ?? const PdfReadingState(),
      );
      final insertIndex = _avoidPairGap(entry.originalIndex.clamp(1, _tabs.length));
      _tabs.insert(insertIndex, tab);
      if (activate) {
        _activeTabId = tab.id;
      }
      notifyListeners();
      return tab;
    }

    return null;
  }

  /// Moves a movable tab from [oldIndex] to target slot [newIndex] in [tabs].
  ///
  /// Home remains pinned at index `0`, so any index `<= 0`, out-of-range index,
  /// or no-op move returns `false` without notifying. Tab identity and
  /// [activeTabId] are preserved across reordering. When a pair exists,
  /// dragging either paired tab moves the pair as a contiguous 2-tab block, and
  /// dragging an unrelated tab snaps outside the pair so adjacency is kept.
  bool reorderTab(int oldIndex, int newIndex) {
    if (oldIndex <= 0 || oldIndex >= _tabs.length) return false;
    if (newIndex <= 0 || newIndex >= _tabs.length) return false;
    if (oldIndex == newIndex) return false;

    if (!isPaired) {
      final tab = _tabs.removeAt(oldIndex);
      _tabs.insert(newIndex, tab);
      notifyListeners();
      return true;
    }

    final leftIdx = indexOfTab(_leftTabId!);
    final rightIdx = indexOfTab(_rightTabId!);
    if (leftIdx <= 0 || rightIdx != leftIdx + 1) {
      final tab = _tabs.removeAt(oldIndex);
      _tabs.insert(newIndex, tab);
      notifyListeners();
      return true;
    }

    final beforeOrder = _tabs.map((t) => t.id).toList(growable: false);

    if (oldIndex == leftIdx || oldIndex == rightIdx) {
      if (newIndex == leftIdx || newIndex == rightIdx) return false;
      final rightTab = _tabs.removeAt(rightIdx);
      final leftTab = _tabs.removeAt(leftIdx);
      final insertAt =
          (newIndex > rightIdx ? newIndex - 1 : newIndex).clamp(1, _tabs.length);
      _tabs.insert(insertAt, leftTab);
      _tabs.insert(insertAt + 1, rightTab);
    } else {
      final tab = _tabs.removeAt(oldIndex);
      final nextLeft = indexOfTab(_leftTabId!);
      final nextRight = indexOfTab(_rightTabId!);
      int target = newIndex.clamp(1, _tabs.length);
      if (nextRight == nextLeft + 1 && target == nextRight) {
        target = oldIndex < leftIdx
            ? (nextRight + 1).clamp(1, _tabs.length)
            : nextLeft;
      }
      _tabs.insert(target, tab);
    }

    bool changed = false;
    for (int i = 0; i < _tabs.length; i++) {
      if (_tabs[i].id != beforeOrder[i]) {
        changed = true;
        break;
      }
    }
    if (!changed) return false;

    notifyListeners();
    return true;
  }

  /// Updates the runtime [PdfReadingState] of the PDF tab identified by [tabId].
  ///
  /// Leaves other tabs (including duplicates of the same document) untouched.
  /// Pass `notify: false` for silent runtime synchronization from high-frequency
  /// PDF reading events so the tab strip and shell do not rebuild. Returns
  /// `false` without notifying if [tabId] is missing, not a PDF tab, or the
  /// updater returns an equal state.
  bool updatePdfState(
    String tabId,
    PdfReadingState Function(PdfReadingState current) updater, {
    bool notify = true,
  }) {
    final index = indexOfTab(tabId);
    if (index < 0) return false;

    final tab = _tabs[index];
    if (!tab.isPdf || tab.pdfState == null) return false;

    final nextState = updater(tab.pdfState!);
    if (nextState == tab.pdfState) return false;

    _tabs[index] = tab.copyWith(pdfState: nextState);
    if (notify) {
      notifyListeners();
    }
    return true;
  }

  /// Synchronously pulls the latest valid [PdfReadingState] from every
  /// registered [PdfStateSnapshotProvider] and updates internal tab state
  /// silently (no [notifyListeners] call).
  ///
  /// Used by W6 shutdown and lifecycle flushes so pending throttled scroll,
  /// zoom, page, or rotation updates are never lost.
  Map<String, PdfReadingState> captureAllPdfStates() {
    final captured = <String, PdfReadingState>{};
    for (int i = 0; i < _tabs.length; i++) {
      final tab = _tabs[i];
      if (!tab.isPdf) continue;

      final provider = _pdfStateSnapshotProviders[tab.id];
      if (provider != null) {
        final latest = provider();
        if (latest != null && latest != tab.pdfState) {
          _tabs[i] = tab.copyWith(pdfState: latest);
          captured[tab.id] = latest;
          continue;
        }
      }
      if (tab.pdfState != null) {
        captured[tab.id] = tab.pdfState!;
      }
    }
    return Map<String, PdfReadingState>.unmodifiable(captured);
  }

  /// Atomically hydrates the tab strip from a persisted W6 session snapshot.
  ///
  /// - Always places pinned Home at index `0`.
  /// - Skips Settings and any non-PDF entries.
  /// - Allocates fresh unique tab IDs for every restored PDF tab (preserving
  ///   intentional duplicates and independent [PdfReadingState] values).
  /// - Clears session-only closed-tab history and notifies listeners once.
  ///
  /// Returns the newly created PDF [DesktopTab] instances in visual order so
  /// the session coordinator can track only restored tabs for deferred
  /// Supabase verification.
  List<DesktopTab> restoreSession({
    required List<SavedDesktopTab> tabs,
    int activeTabSlot = 0,
  }) {
    _tabs
      ..clear()
      ..add(const DesktopTab.home(id: homeTabId));
    _closedHistory.clear();
    _pdfStateSnapshotProviders.clear();
    _clearPairState();

    final restoredPdfs = <DesktopTab>[];
    int mappedActiveIndex = 0;

    for (int i = 0; i < tabs.length; i++) {
      final entry = tabs[i];
      if (entry.isHome) {
        if (i <= activeTabSlot) {
          mappedActiveIndex = 0;
        }
        continue;
      }
      if (!entry.isPdf) continue;

      final restoredTab = DesktopTab.pdf(
        id: _allocatePdfTabId(),
        document: entry.toFallbackDocument(),
        roomCreatedBy: entry.roomCreatedBy,
        pdfState: entry.pdfState ?? const PdfReadingState(),
      );
      final insertedIndex = _tabs.length;
      _tabs.add(restoredTab);
      restoredPdfs.add(restoredTab);
      if (i <= activeTabSlot) {
        mappedActiveIndex = insertedIndex;
      }
    }

    _activeTabId = _tabs[mappedActiveIndex.clamp(0, _tabs.length - 1)].id;
    notifyListeners();
    return List<DesktopTab>.unmodifiable(restoredPdfs);
  }

  /// Refreshes metadata (`title`, `updatedAt`, `filePath`, `pageCount`, etc.)
  /// on every open PDF tab referencing [updated.id], preserving tab IDs,
  /// `roomCreatedBy`, and [PdfReadingState].
  ///
  /// Returns `true` and notifies listeners once if any tab changed.
  bool updateDocument(Document updated) {
    bool changed = false;
    for (int i = 0; i < _tabs.length; i++) {
      final tab = _tabs[i];
      final current = tab.document;
      if (!tab.isPdf || current == null || current.id != updated.id) {
        continue;
      }

      final metadataChanged = tab.title != updated.title ||
          current.chapterId != updated.chapterId ||
          current.updatedAt != updated.updatedAt ||
          current.filePath != updated.filePath ||
          current.fileSize != updated.fileSize ||
          current.pageCount != updated.pageCount ||
          current.position != updated.position;
      if (!metadataChanged) continue;

      _tabs[i] = tab.copyWith(
        title: updated.title,
        document: updated,
      );
      changed = true;
    }

    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Removes all matching non-Home tabs in a single batch **without** pushing
  /// them into closed-tab history (used when Supabase confirms restored
  /// documents were deleted or revoked).
  ///
  /// If the active tab is removed, selects the nearest surviving tab to its
  /// left (guaranteed at least Home at index `0`). Returns the removed count.
  int closeTabsByIds(Set<String> tabIds) {
    if (tabIds.isEmpty) return 0;

    final previousActiveIndex = activeIndex;
    final activeRemoved = tabIds.contains(_activeTabId);
    final wasPaired = isPaired;
    final wasActiveTabInPair = isActiveTabInPair;
    final pairAffected = wasPaired &&
        (tabIds.contains(_leftTabId) || tabIds.contains(_rightTabId));
    final String? survivingPairTabId = pairAffected
        ? (!tabIds.contains(_leftTabId)
            ? _leftTabId
            : (!tabIds.contains(_rightTabId) ? _rightTabId : null))
        : null;
    int removedCount = 0;
    int removedBeforeActive = 0;

    for (int i = _tabs.length - 1; i >= 1; i--) {
      final tab = _tabs[i];
      if (!tabIds.contains(tab.id)) continue;

      _tabs.removeAt(i);
      _pdfStateSnapshotProviders.remove(tab.id);
      removedCount++;
      if (i < previousActiveIndex) {
        removedBeforeActive++;
      }
    }

    if (removedCount == 0) return 0;

    if (pairAffected) {
      _clearPairState();
      if (survivingPairTabId != null &&
          (activeRemoved || wasActiveTabInPair) &&
          tabById(survivingPairTabId) != null) {
        _activeTabId = survivingPairTabId;
        notifyListeners();
        return removedCount;
      }
    }

    if (activeRemoved) {
      final fallbackIndex =
          (previousActiveIndex - removedBeforeActive - 1).clamp(
        0,
        _tabs.length - 1,
      );
      _activeTabId = _tabs[fallbackIndex].id;
    }

    notifyListeners();
    return removedCount;
  }
}

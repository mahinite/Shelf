import 'package:flutter/foundation.dart';

import '../../features/documents/models/document.dart';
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

  final List<DesktopTab> _tabs;
  final List<_ClosedTabEntry> _closedHistory = <_ClosedTabEntry>[];
  final Map<String, PdfStateSnapshotProvider> _pdfStateSnapshotProviders =
      <String, PdfStateSnapshotProvider>{};
  String _activeTabId;
  int _nextPdfTabSequence = 1;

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
    if (current < 0) return _tabs.length;
    return (current + 1).clamp(1, _tabs.length);
  }

  /// Opens [document] in a brand-new PDF tab inserted beside the active tab.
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

  /// Opens the singleton Settings tab beside the active tab, or focuses the
  /// existing Settings tab if one is already open.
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

  /// Activates an existing tab by [tabId]. Returns `true` if the active tab
  /// changed, or `false` (without notifying) for unknown or already-active IDs.
  bool activateTab(String tabId) {
    if (_activeTabId == tabId) return false;
    final index = indexOfTab(tabId);
    if (index < 0) return false;

    _activeTabId = tabId;
    notifyListeners();
    return true;
  }

  /// Focuses the pinned Home tab (`Ctrl+T`).
  bool focusHomeTab() => activateTab(homeTabId);

  /// Switches to the next tab, wrapping from the last tab back to Home
  /// (`Ctrl+Tab`).
  bool activateNextTab() {
    if (_tabs.length <= 1) return false;
    final nextIndex = (activeIndex + 1) % _tabs.length;
    return activateTab(_tabs[nextIndex].id);
  }

  /// Switches to the previous tab, wrapping from Home to the last tab
  /// (`Ctrl+Shift+Tab`).
  bool activatePreviousTab() {
    if (_tabs.length <= 1) return false;
    final prevIndex = (activeIndex - 1 + _tabs.length) % _tabs.length;
    return activateTab(_tabs[prevIndex].id);
  }

  /// Activates the 1-based tab at [number] (`Ctrl+1`..`Ctrl+9`), where `1` is
  /// Home. Returns `false` (no-op) when [number] is out of range or no tab
  /// exists at that position.
  bool activateTabAtNumber(int number) {
    if (number < 1 || number > 9) return false;
    final index = number - 1;
    if (index >= _tabs.length) return false;
    return activateTab(_tabs[index].id);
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

    if (closingActive) {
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
      final insertIndex = entry.originalIndex.clamp(1, _tabs.length);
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
      final insertIndex = entry.originalIndex.clamp(1, _tabs.length);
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
  /// [activeTabId] are preserved across reordering.
  bool reorderTab(int oldIndex, int newIndex) {
    if (oldIndex <= 0 || oldIndex >= _tabs.length) return false;
    if (newIndex <= 0 || newIndex >= _tabs.length) return false;
    if (oldIndex == newIndex) return false;

    final tab = _tabs.removeAt(oldIndex);
    _tabs.insert(newIndex, tab);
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
}

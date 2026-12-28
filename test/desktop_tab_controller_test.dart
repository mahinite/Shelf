import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/core/tabs/desktop_session.dart';
import 'package:shelf/core/tabs/desktop_tab.dart';
import 'package:shelf/core/tabs/desktop_tab_controller.dart';
import 'package:shelf/features/documents/models/document.dart';

Document _makeDoc({
  required String id,
  required String title,
  int position = 0,
}) {
  final now = DateTime.utc(2026, 1, 1);
  return Document(
    id: id,
    chapterId: 'ch-1',
    title: title,
    createdAt: now,
    updatedAt: now,
    position: position,
  );
}

void main() {
  group('DesktopTabController', () {
    test('initial state contains one active Home tab', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);

      expect(controller.count, equals(1));
      expect(controller.tabs.single.isHome, isTrue);
      expect(controller.tabs.single.id, equals(DesktopTabController.homeTabId));
      expect(controller.tabs.single.isClosable, isFalse);
      expect(controller.tabs.single.isMovable, isFalse);
      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));
      expect(controller.activeTab.isHome, isTrue);
      expect(controller.activeIndex, equals(0));
      expect(controller.hasSettingsTab, isFalse);
      expect(
        () => controller.tabs.add(const DesktopTab.settings(id: 'injected')),
        throwsUnsupportedError,
      );
    });

    test('Home cannot be closed', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      expect(controller.closeTab(DesktopTabController.homeTabId), isFalse);
      expect(controller.count, equals(1));
      expect(controller.activeTab.isHome, isTrue);
      expect(notifications, equals(0));
    });

    test('Home cannot be reordered or displaced from index 0', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      controller.openPdf(_makeDoc(id: 'd1', title: 'Lecture 1.pdf'));
      controller.openPdf(_makeDoc(id: 'd2', title: 'Lecture 2.pdf'));
      final originalOrder = controller.tabs.map((t) => t.id).toList();
      var notifications = 0;
      controller.addListener(() => notifications++);

      expect(controller.reorderTab(0, 1), isFalse);
      expect(controller.reorderTab(0, 2), isFalse);
      expect(controller.reorderTab(1, 0), isFalse);
      expect(controller.reorderTab(2, 0), isFalse);
      expect(controller.tabs.map((t) => t.id).toList(), equals(originalOrder));
      expect(notifications, equals(0));
    });

    test('opening a PDF creates a new active tab defaulting to fitPage', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final doc = _makeDoc(id: 'doc-1', title: 'Thermodynamics.pdf');

      final tab = controller.openPdf(doc, roomCreatedBy: 'creator-1');

      expect(controller.count, equals(2));
      expect(tab.isPdf, isTrue);
      expect(tab.isClosable, isTrue);
      expect(tab.isMovable, isTrue);
      expect(tab.title, equals('Thermodynamics.pdf'));
      expect(tab.document, same(doc));
      expect(tab.roomCreatedBy, equals('creator-1'));
      expect(controller.activeTabId, equals(tab.id));
      expect(tab.pdfState, isNotNull);
      expect(tab.pdfState!.page, equals(1));
      expect(tab.pdfState!.fitMode, equals(PdfFitMode.fitPage));
      expect(tab.pdfState!.zoom, isNull);
      expect(tab.pdfState!.scrollX, equals(0.0));
      expect(tab.pdfState!.scrollY, equals(0.0));
      expect(tab.pdfState!.rotationQuarterTurns, equals(0));
    });

    test('opening the same PDF twice creates unique tab IDs separate from doc ID',
        () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final doc = _makeDoc(id: 'shared-doc-id', title: 'Notes.pdf');

      final first = controller.openPdf(doc);
      final second = controller.openPdf(doc);

      expect(controller.count, equals(3));
      expect(first.id, isNot(equals(second.id)));
      expect(first.id, isNot(equals(doc.id)));
      expect(second.id, isNot(equals(doc.id)));
      expect(first.document!.id, equals(doc.id));
      expect(second.document!.id, equals(doc.id));
      expect(controller.activeTabId, equals(second.id));
    });

    test('duplicate PDFs retain independent runtime state', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final doc = _makeDoc(id: 'doc-dup', title: 'Calculus.pdf');

      final tabA = controller.openPdf(doc);
      final tabB = controller.openPdf(doc);

      controller.updatePdfState(
        tabA.id,
        (s) => s.copyWith(
          page: 12,
          fitMode: PdfFitMode.fitPage,
          isManualZoom: true,
          zoom: 1.75,
          scrollX: 40.0,
          scrollY: 320.0,
          rotationQuarterTurns: 1,
        ),
      );
      controller.updatePdfState(
        tabB.id,
        (s) => s.copyWith(
          page: 3,
          fitMode: PdfFitMode.fitWidth,
          scrollY: 95.0,
          rotationQuarterTurns: -1, // normalizes to 3
        ),
      );

      final stateA = controller.tabById(tabA.id)!.pdfState!;
      final stateB = controller.tabById(tabB.id)!.pdfState!;

      expect(stateA.page, equals(12));
      expect(stateA.fitMode, equals(PdfFitMode.fitPage));
      expect(stateA.isManualZoom, isTrue);
      expect(stateA.zoom, equals(1.75));
      expect(stateA.scrollX, equals(40.0));
      expect(stateA.scrollY, equals(320.0));
      expect(stateA.rotationQuarterTurns, equals(1));

      expect(stateB.page, equals(3));
      expect(stateB.fitMode, equals(PdfFitMode.fitWidth));
      expect(stateB.zoom, isNull);
      expect(stateB.scrollX, equals(0.0));
      expect(stateB.scrollY, equals(95.0));
      expect(stateB.rotationQuarterTurns, equals(3));

      // Clearing zoom and clamping invalid page/rotation values.
      controller.updatePdfState(
        tabA.id,
        (s) => s.copyWith(
          page: 0,
          fitMode: PdfFitMode.fitPage,
          clearZoom: true,
          rotationQuarterTurns: 5,
        ),
      );
      final resetA = controller.tabById(tabA.id)!.pdfState!;
      expect(resetA.page, equals(1));
      expect(resetA.fitMode, equals(PdfFitMode.fitPage));
      expect(resetA.zoom, isNull);
      expect(resetA.rotationQuarterTurns, equals(1));
      expect(controller.tabById(tabB.id)!.pdfState, equals(stateB));
    });

    test('background opening preserves the active tab', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final tabA = controller.openPdf(_makeDoc(id: 'd1', title: 'A.pdf'));

      final tabB = controller.openPdf(
        _makeDoc(id: 'd2', title: 'B.pdf'),
        activate: false,
      );

      expect(controller.activeTabId, equals(tabA.id));
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([DesktopTabController.homeTabId, tabA.id, tabB.id]),
      );
    });

    test('new tabs are inserted immediately after the active tab', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final tabA = controller.openPdf(_makeDoc(id: 'd1', title: 'A.pdf'));
      final tabC = controller.openPdf(_makeDoc(id: 'd3', title: 'C.pdf'));

      // Activate A and open B -> order becomes [Home, A, B, C].
      controller.activateTab(tabA.id);
      final tabB = controller.openPdf(_makeDoc(id: 'd2', title: 'B.pdf'));
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([DesktopTabController.homeTabId, tabA.id, tabB.id, tabC.id]),
      );

      // Activate Home and open Settings -> inserted right after Home.
      controller.activateTab(DesktopTabController.homeTabId);
      final settings = controller.openSettings();
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([
          DesktopTabController.homeTabId,
          settings.id,
          tabA.id,
          tabB.id,
          tabC.id,
        ]),
      );
    });

    test('Settings opens once and is focused on subsequent requests', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final pdf = controller.openPdf(_makeDoc(id: 'd1', title: 'A.pdf'));

      final first = controller.openSettings();
      expect(controller.hasSettingsTab, isTrue);
      expect(controller.activeTabId, equals(first.id));
      expect(controller.count, equals(3));

      // Switch away and request Settings again: focuses existing instance.
      controller.activateTab(pdf.id);
      var notifications = 0;
      controller.addListener(() => notifications++);

      final second = controller.openSettings();
      expect(second.id, equals(first.id));
      expect(controller.count, equals(3));
      expect(controller.tabs.where((t) => t.isSettings).length, equals(1));
      expect(controller.activeTabId, equals(first.id));
      expect(notifications, equals(1));

      // Requesting Settings again while already active is a no-op.
      final third = controller.openSettings();
      expect(third.id, equals(first.id));
      expect(notifications, equals(1));

      // Background request for existing Settings preserves active tab.
      controller.activateTab(pdf.id);
      notifications = 0;
      final background = controller.openSettings(activate: false);
      expect(background.id, equals(first.id));
      expect(controller.activeTabId, equals(pdf.id));
      expect(notifications, equals(0));
    });

    test('closing the active tab selects its immediate left neighbor', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final tabA = controller.openPdf(_makeDoc(id: 'd1', title: 'A.pdf'));
      final tabB = controller.openPdf(_makeDoc(id: 'd2', title: 'B.pdf'));
      final tabC = controller.openPdf(_makeDoc(id: 'd3', title: 'C.pdf'));

      // Close middle active tab B -> selects A.
      controller.activateTab(tabB.id);
      expect(controller.closeTab(tabB.id), isTrue);
      expect(controller.activeTabId, equals(tabA.id));
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([DesktopTabController.homeTabId, tabA.id, tabC.id]),
      );

      // Close leftmost closable active tab A -> selects Home.
      expect(controller.closeTab(tabA.id), isTrue);
      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));
    });

    test('closing an inactive tab preserves the active tab', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final tabA = controller.openPdf(_makeDoc(id: 'd1', title: 'A.pdf'));
      final tabB = controller.openPdf(_makeDoc(id: 'd2', title: 'B.pdf'));
      final tabC = controller.openPdf(_makeDoc(id: 'd3', title: 'C.pdf'));

      controller.activateTab(tabC.id);
      expect(controller.closeTab(tabA.id), isTrue);
      expect(controller.activeTabId, equals(tabC.id));
      expect(controller.activeIndex, equals(2));
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([DesktopTabController.homeTabId, tabB.id, tabC.id]),
      );
    });

    test('reordering preserves active tab identity and tab IDs', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final tabA = controller.openPdf(_makeDoc(id: 'd1', title: 'A.pdf'));
      final tabB = controller.openPdf(_makeDoc(id: 'd2', title: 'B.pdf'));
      final tabC = controller.openPdf(_makeDoc(id: 'd3', title: 'C.pdf'));
      final settings = controller.openSettings();

      controller.activateTab(tabA.id);
      expect(controller.reorderTab(1, 3), isTrue);
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([
          DesktopTabController.homeTabId,
          tabB.id,
          tabC.id,
          tabA.id,
          settings.id,
        ]),
      );
      expect(controller.activeTabId, equals(tabA.id));
      expect(controller.activeIndex, equals(3));

      // Move Settings ahead of B -> [Home, Settings, B, C, A].
      expect(controller.reorderTab(4, 1), isTrue);
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([
          DesktopTabController.homeTabId,
          settings.id,
          tabB.id,
          tabC.id,
          tabA.id,
        ]),
      );
      expect(controller.activeTabId, equals(tabA.id));
      expect(controller.activeIndex, equals(4));
      expect(controller.tabs.first.isHome, isTrue);
    });

    test('invalid operations do not corrupt state', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final tabA = controller.openPdf(_makeDoc(id: 'd1', title: 'A.pdf'));
      final settings = controller.openSettings();
      final snapshot = controller.tabs.map((t) => t.id).toList();
      var notifications = 0;
      controller.addListener(() => notifications++);

      expect(controller.activateTab('missing'), isFalse);
      expect(controller.closeTab('missing'), isFalse);
      expect(controller.reorderTab(-1, 1), isFalse);
      expect(controller.reorderTab(1, -1), isFalse);
      expect(controller.reorderTab(1, 99), isFalse);
      expect(controller.reorderTab(99, 1), isFalse);
      expect(controller.reorderTab(1, 1), isFalse);
      expect(
        controller.updatePdfState(
          DesktopTabController.homeTabId,
          (s) => s.copyWith(page: 2),
        ),
        isFalse,
      );
      expect(
        controller.updatePdfState(
          settings.id,
          (s) => s.copyWith(page: 2),
        ),
        isFalse,
      );
      expect(
        controller.updatePdfState('missing', (s) => s.copyWith(page: 2)),
        isFalse,
      );

      expect(controller.tabs.map((t) => t.id).toList(), equals(snapshot));
      expect(controller.activeTabId, equals(settings.id));
      expect(controller.tabById(tabA.id)!.pdfState!.page, equals(1));
      expect(notifications, equals(0));
    });

    test('closing all closable tabs leaves a valid active Home tab', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      controller.openPdf(_makeDoc(id: 'd1', title: 'A.pdf'));
      controller.openPdf(_makeDoc(id: 'd2', title: 'B.pdf'));
      controller.openSettings();

      final closableIds = controller.tabs
          .where((tab) => tab.isClosable)
          .map((tab) => tab.id)
          .toList();
      for (final id in closableIds) {
        expect(controller.closeTab(id), isTrue);
      }

      expect(controller.count, equals(1));
      expect(controller.activeTab.isHome, isTrue);
      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));
      expect(controller.hasSettingsTab, isFalse);
    });

    test('notifications occur only when state actually changes', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      // Activating already-active Home does not notify.
      expect(
        controller.activateTab(DesktopTabController.homeTabId),
        isFalse,
      );
      expect(notifications, equals(0));

      // Opening PDF notifies once.
      final tabA = controller.openPdf(_makeDoc(id: 'd1', title: 'A.pdf'));
      expect(notifications, equals(1));

      // Activating already-active PDF does not notify.
      expect(controller.activateTab(tabA.id), isFalse);
      expect(notifications, equals(1));

      // Updating PDF state with equal value does not notify.
      expect(controller.updatePdfState(tabA.id, (s) => s), isFalse);
      expect(notifications, equals(1));

      // Updating PDF state with a real change notifies once.
      expect(
        controller.updatePdfState(tabA.id, (s) => s.copyWith(page: 4)),
        isTrue,
      );
      expect(notifications, equals(2));

      // Switching back to Home notifies once.
      expect(
        controller.activateTab(DesktopTabController.homeTabId),
        isTrue,
      );
      expect(notifications, equals(3));

      // Closing PDF notifies once.
      expect(controller.closeTab(tabA.id), isTrue);
      expect(notifications, equals(4));
    });
  });

  group('DesktopTabController W4 shortcuts & closed-tab history', () {
    test('focusHomeTab focuses existing Home tab without notifying if active',
        () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      expect(controller.focusHomeTab(), isFalse);
      expect(notifications, equals(0));

      controller.openPdf(_makeDoc(id: 'd1', title: 'A.pdf'));
      notifications = 0;
      expect(controller.focusHomeTab(), isTrue);
      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));
      expect(notifications, equals(1));
    });

    test('activateNextTab and activatePreviousTab wrap around correctly', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);

      // Single Home tab is a no-op.
      expect(controller.activateNextTab(), isFalse);
      expect(controller.activatePreviousTab(), isFalse);

      final a = controller.openPdf(_makeDoc(id: 'd1', title: 'A.pdf'));
      final b = controller.openPdf(_makeDoc(id: 'd2', title: 'B.pdf'));
      // Order: [home, a, b], active b.

      // Forward wraps from last (b) -> Home.
      expect(controller.activateNextTab(), isTrue);
      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));
      expect(controller.activateNextTab(), isTrue);
      expect(controller.activeTabId, equals(a.id));
      expect(controller.activateNextTab(), isTrue);
      expect(controller.activeTabId, equals(b.id));

      // Backward wraps from Home -> last (b).
      controller.focusHomeTab();
      expect(controller.activatePreviousTab(), isTrue);
      expect(controller.activeTabId, equals(b.id));
      expect(controller.activatePreviousTab(), isTrue);
      expect(controller.activeTabId, equals(a.id));
      expect(controller.activatePreviousTab(), isTrue);
      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));
    });

    test('activateTabAtNumber selects valid 1-9 tabs and ignores unavailable',
        () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final a = controller.openPdf(_makeDoc(id: 'd1', title: 'A.pdf'));
      final b = controller.openPdf(_makeDoc(id: 'd2', title: 'B.pdf'));
      // Order: [home, a, b].
      var notifications = 0;
      controller.addListener(() => notifications++);

      expect(controller.activateTabAtNumber(1), isTrue);
      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));
      expect(controller.activateTabAtNumber(2), isTrue);
      expect(controller.activeTabId, equals(a.id));
      expect(controller.activateTabAtNumber(3), isTrue);
      expect(controller.activeTabId, equals(b.id));

      notifications = 0;
      expect(controller.activateTabAtNumber(0), isFalse);
      expect(controller.activateTabAtNumber(4), isFalse);
      expect(controller.activateTabAtNumber(9), isFalse);
      expect(controller.activateTabAtNumber(10), isFalse);
      expect(controller.activeTabId, equals(b.id));
      expect(notifications, equals(0));
    });

    test('reopening empty history does nothing', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      expect(controller.canReopenClosedTab, isFalse);
      expect(controller.closedHistoryCount, equals(0));
      expect(controller.reopenLastClosedTab(), isNull);
      expect(notifications, equals(0));
    });

    test(
        'reopening closed PDF tabs restores saved reading state with fresh unique IDs in LIFO order',
        () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final sharedDoc = _makeDoc(id: 'doc-shared', title: 'Physics.pdf');

      final first = controller.openPdf(sharedDoc, roomCreatedBy: 'room-owner');
      controller.updatePdfState(
        first.id,
        (s) => s.copyWith(
          page: 9,
          fitMode: PdfFitMode.fitWidth,
          zoom: 1.4,
          scrollX: 12.0,
          scrollY: 310.0,
          rotationQuarterTurns: 1,
        ),
      );

      final second = controller.openPdf(sharedDoc, roomCreatedBy: 'room-owner');
      controller.updatePdfState(
        second.id,
        (s) => s.copyWith(
          page: 3,
          fitMode: PdfFitMode.fitWidth,
          isManualZoom: true,
          zoom: 2.0,
          scrollY: 88.0,
          rotationQuarterTurns: 3,
        ),
      );

      final expectedFirstState = controller.tabById(first.id)!.pdfState!;
      final expectedSecondState = controller.tabById(second.id)!.pdfState!;

      // Close first, then second -> LIFO reopen must bring back second first.
      expect(controller.closeTab(first.id), isTrue);
      expect(controller.closeTab(second.id), isTrue);
      expect(controller.closedHistoryCount, equals(2));

      final reopenedSecond = controller.reopenLastClosedTab()!;
      expect(reopenedSecond.id, isNot(equals(second.id)));
      expect(reopenedSecond.id, isNot(equals(first.id)));
      expect(reopenedSecond.document!.id, equals(sharedDoc.id));
      expect(reopenedSecond.roomCreatedBy, equals('room-owner'));
      expect(reopenedSecond.pdfState, equals(expectedSecondState));
      expect(controller.activeTabId, equals(reopenedSecond.id));

      final reopenedFirst = controller.reopenLastClosedTab()!;
      expect(reopenedFirst.id, isNot(equals(first.id)));
      expect(reopenedFirst.id, isNot(equals(reopenedSecond.id)));
      expect(reopenedFirst.pdfState, equals(expectedFirstState));
      expect(controller.activeTabId, equals(reopenedFirst.id));
      expect(controller.closedHistoryCount, equals(0));
    });

    test('Settings reopening respects singleton invariant and Home is never queued',
        () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);

      expect(controller.closeTab(DesktopTabController.homeTabId), isFalse);
      expect(controller.closedHistoryCount, equals(0));

      final settings = controller.openSettings();
      expect(controller.closeTab(settings.id), isTrue);
      expect(controller.hasSettingsTab, isFalse);

      // Reopen Settings while closed -> restores singleton.
      final reopened = controller.reopenLastClosedTab()!;
      expect(reopened.isSettings, isTrue);
      expect(controller.tabs.where((t) => t.isSettings).length, equals(1));

      // Close Settings, manually open Settings again, then reopen from history
      // -> must focus existing singleton rather than duplicating.
      expect(controller.closeTab(reopened.id), isTrue);
      final pdf = controller.openPdf(_makeDoc(id: 'd1', title: 'Notes.pdf'));
      final existing = controller.openSettings();
      controller.activateTab(pdf.id);

      final fromHistory = controller.reopenLastClosedTab()!;
      expect(fromHistory.id, equals(existing.id));
      expect(controller.tabs.where((t) => t.isSettings).length, equals(1));
      expect(controller.activeTabId, equals(existing.id));
    });

    test('closed-tab history is bounded to maxClosedHistory', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);

      for (int i = 1; i <= DesktopTabController.maxClosedHistory + 5; i++) {
        final tab = controller.openPdf(_makeDoc(id: 'd-$i', title: 'Doc $i.pdf'));
        controller.closeTab(tab.id);
      }

      expect(
        controller.closedHistoryCount,
        equals(DesktopTabController.maxClosedHistory),
      );
      final latest = controller.reopenLastClosedTab()!;
      expect(
        latest.title,
        equals('Doc ${DesktopTabController.maxClosedHistory + 5}.pdf'),
      );
    });
  });

  group('W5 silent sync and pre-close snapshot lifecycle', () {
    test('updatePdfState with notify: false updates state without notifying',
        () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final tab = controller.openPdf(_makeDoc(id: 'd-silent', title: 'S.pdf'));

      int notifications = 0;
      controller.addListener(() => notifications++);

      final changed = controller.updatePdfState(
        tab.id,
        (s) => s.copyWith(
          page: 7,
          fitMode: PdfFitMode.fitWidth,
          isManualZoom: true,
          zoom: 1.5,
          scrollY: 420.0,
          rotationQuarterTurns: 2,
        ),
        notify: false,
      );

      expect(changed, isTrue);
      expect(notifications, equals(0));
      final updated = controller.tabById(tab.id)!.pdfState!;
      expect(updated.page, equals(7));
      expect(updated.fitMode, equals(PdfFitMode.fitWidth));
      expect(updated.isManualZoom, isTrue);
      expect(updated.zoom, equals(1.5));
      expect(updated.scrollY, equals(420.0));
      expect(updated.rotationQuarterTurns, equals(2));
    });

    test(
        'closeTab captures provider while tab and provider are registered, then removes both',
        () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final tab = controller.openPdf(_makeDoc(id: 'd-snap', title: 'Snap.pdf'));
      controller.updatePdfState(
        tab.id,
        (s) => s.copyWith(page: 2, scrollY: 40.0),
        notify: false,
      );

      bool sawTabDuringCapture = false;
      bool sawProviderDuringCapture = false;
      const pendingState = PdfReadingState(
        page: 14,
        fitMode: PdfFitMode.fitWidth,
        isManualZoom: true,
        zoom: 1.25,
        scrollX: 18.0,
        scrollY: 912.5,
        rotationQuarterTurns: 3,
      );

      PdfReadingState? provider() {
        sawTabDuringCapture = controller.tabById(tab.id) != null;
        sawProviderDuringCapture =
            controller.hasPdfStateSnapshotProvider(tab.id);
        return pendingState;
      }

      controller.registerPdfStateSnapshotProvider(tab.id, provider);
      expect(controller.hasPdfStateSnapshotProvider(tab.id), isTrue);

      bool sawRemovedOnNotify = false;
      controller.addListener(() {
        sawRemovedOnNotify = controller.tabById(tab.id) == null &&
            !controller.hasPdfStateSnapshotProvider(tab.id);
      });

      expect(controller.closeTab(tab.id), isTrue);
      expect(sawTabDuringCapture, isTrue);
      expect(sawProviderDuringCapture, isTrue);
      expect(sawRemovedOnNotify, isTrue);
      expect(controller.hasPdfStateSnapshotProvider(tab.id), isFalse);

      final reopened = controller.reopenLastClosedTab()!;
      expect(reopened.id, isNot(equals(tab.id)));
      expect(reopened.pdfState, equals(pendingState));
    });

    test('null snapshot preserves prior valid reading state on close', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final tab = controller.openPdf(_makeDoc(id: 'd-null', title: 'Null.pdf'));
      const valid = PdfReadingState(
        page: 6,
        fitMode: PdfFitMode.fitWidth,
        zoom: 1.4,
        scrollY: 220.0,
        rotationQuarterTurns: 1,
      );
      controller.updatePdfState(tab.id, (_) => valid, notify: false);
      controller.registerPdfStateSnapshotProvider(tab.id, () => null);

      expect(controller.closeTab(tab.id), isTrue);
      final reopened = controller.reopenLastClosedTab()!;
      expect(reopened.pdfState, equals(valid));
    });

    test(
        'stale unregister does not remove a newer provider registered for the same tab ID',
        () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final tab = controller.openPdf(_makeDoc(id: 'd-id', title: 'Id.pdf'));

      PdfReadingState? oldProvider() => const PdfReadingState(page: 2);
      PdfReadingState? newProvider() => const PdfReadingState(page: 9);

      controller.registerPdfStateSnapshotProvider(tab.id, oldProvider);
      controller.registerPdfStateSnapshotProvider(tab.id, newProvider);
      controller.unregisterPdfStateSnapshotProvider(tab.id, oldProvider);

      expect(controller.hasPdfStateSnapshotProvider(tab.id), isTrue);
      expect(controller.closeTab(tab.id), isTrue);
      final reopened = controller.reopenLastClosedTab()!;
      expect(reopened.pdfState?.page, equals(9));
    });

    test('ignores registration for missing or non-PDF tabs and clears on dispose',
        () {
      final controller = DesktopTabController();
      final settings = controller.openSettings();
      PdfReadingState? provider() => const PdfReadingState(page: 3);

      controller.registerPdfStateSnapshotProvider(
        DesktopTabController.homeTabId,
        provider,
      );
      controller.registerPdfStateSnapshotProvider(settings.id, provider);
      controller.registerPdfStateSnapshotProvider('missing-tab', provider);
      expect(
        controller.hasPdfStateSnapshotProvider(DesktopTabController.homeTabId),
        isFalse,
      );
      expect(controller.hasPdfStateSnapshotProvider(settings.id), isFalse);
      expect(controller.hasPdfStateSnapshotProvider('missing-tab'), isFalse);

      final pdf = controller.openPdf(_makeDoc(id: 'd-disp', title: 'D.pdf'));
      controller.registerPdfStateSnapshotProvider(pdf.id, provider);
      expect(controller.hasPdfStateSnapshotProvider(pdf.id), isTrue);

      controller.dispose();
      expect(controller.hasPdfStateSnapshotProvider(pdf.id), isFalse);
    });
  });

  group('W6 session restore, captureAllPdfStates, updateDocument, closeTabsByIds',
      () {
    test('restoreSession enforces Home at 0, preserves duplicates, clears history, and notifies once',
        () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);

      // Seed prior closed-tab history that must be cleared on restore.
      final temp = controller.openPdf(_makeDoc(id: 'old', title: 'Old.pdf'));
      controller.closeTab(temp.id);
      expect(controller.closedHistoryCount, equals(1));

      final updatedAt = DateTime.utc(2026, 8, 1);
      final savedTabs = <SavedDesktopTab>[
        const SavedDesktopTab.home(),
        SavedDesktopTab.pdf(
          documentId: 'doc-shared',
          chapterId: 'ch-1',
          title: 'Shared.pdf',
          updatedAt: updatedAt,
          roomCreatedBy: 'owner-1',
          pdfState: const PdfReadingState(
            page: 5,
            fitMode: PdfFitMode.fitWidth,
            isManualZoom: true,
            zoom: 1.5,
            scrollY: 420.0,
            rotationQuarterTurns: 1,
          ),
        ),
        SavedDesktopTab.pdf(
          documentId: 'doc-shared',
          chapterId: 'ch-1',
          title: 'Shared.pdf',
          updatedAt: updatedAt,
          roomCreatedBy: 'owner-1',
          pdfState: const PdfReadingState(
            page: 2,
            fitMode: PdfFitMode.fitPage,
            scrollY: 30.0,
            rotationQuarterTurns: 3,
          ),
        ),
      ];

      int notifications = 0;
      controller.addListener(() => notifications++);

      final restored = controller.restoreSession(
        tabs: savedTabs,
        activeTabSlot: 2,
      );

      expect(notifications, equals(1));
      expect(controller.closedHistoryCount, equals(0));
      expect(controller.count, equals(3));
      expect(controller.tabs[0].isHome, isTrue);
      expect(controller.tabs[0].id, equals(DesktopTabController.homeTabId));
      expect(restored.length, equals(2));
      expect(restored[0].id, isNot(equals(restored[1].id)));
      expect(restored[0].pdfState!.rotationQuarterTurns, equals(1));
      expect(restored[1].pdfState!.rotationQuarterTurns, equals(3));
      expect(controller.activeTabId, equals(restored[1].id));
    });

    test('captureAllPdfStates pulls live provider state silently without notifying',
        () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final tabA = controller.openPdf(_makeDoc(id: 'a', title: 'A.pdf'));
      final tabB = controller.openPdf(_makeDoc(id: 'b', title: 'B.pdf'));

      const liveA = PdfReadingState(
        page: 11,
        fitMode: PdfFitMode.fitWidth,
        isManualZoom: true,
        zoom: 1.75,
        scrollY: 640.0,
        rotationQuarterTurns: 2,
      );
      controller.registerPdfStateSnapshotProvider(tabA.id, () => liveA);

      int notifications = 0;
      controller.addListener(() => notifications++);

      final captured = controller.captureAllPdfStates();
      expect(notifications, equals(0));
      expect(captured[tabA.id], equals(liveA));
      expect(captured[tabB.id], equals(const PdfReadingState()));
      expect(controller.tabById(tabA.id)!.pdfState, equals(liveA));
    });

    test('updateDocument updates all duplicate tabs without resetting reading state',
        () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final initialDoc = _makeDoc(id: 'shared', title: 'Old Title');
      final tabA = controller.openPdf(initialDoc, roomCreatedBy: 'owner-1');
      final tabB = controller.openPdf(initialDoc, roomCreatedBy: 'owner-1');
      controller.updatePdfState(
        tabA.id,
        (s) => s.copyWith(page: 6, rotationQuarterTurns: 1),
        notify: false,
      );

      final updatedDoc = Document(
        id: 'shared',
        chapterId: 'ch-2',
        title: 'New Title',
        createdAt: initialDoc.createdAt,
        updatedAt: DateTime.utc(2026, 9, 10),
        filePath: 'documents/shared-v2.pdf',
        pageCount: 30,
        position: 1,
      );

      int notifications = 0;
      controller.addListener(() => notifications++);

      expect(controller.updateDocument(updatedDoc), isTrue);
      expect(notifications, equals(1));
      expect(controller.tabById(tabA.id)!.title, equals('New Title'));
      expect(controller.tabById(tabB.id)!.title, equals('New Title'));
      expect(
        controller.tabById(tabA.id)!.document!.updatedAt,
        equals(updatedDoc.updatedAt),
      );
      expect(controller.tabById(tabA.id)!.pdfState!.page, equals(6));
      expect(
        controller.tabById(tabA.id)!.pdfState!.rotationQuarterTurns,
        equals(1),
      );
      expect(controller.tabById(tabA.id)!.roomCreatedBy, equals('owner-1'));

      // Identical second call is a no-op.
      expect(controller.updateDocument(updatedDoc), isFalse);
      expect(notifications, equals(1));
    });

    test('closeTabsByIds removes confirmed unavailable tabs without adding to history',
        () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final tabA = controller.openPdf(_makeDoc(id: 'a', title: 'A.pdf'));
      final tabB = controller.openPdf(_makeDoc(id: 'b', title: 'B.pdf'));
      final tabC = controller.openPdf(_makeDoc(id: 'c', title: 'C.pdf'));
      controller.activateTab(tabB.id);

      final removed = controller.closeTabsByIds({
        DesktopTabController.homeTabId, // protected
        tabA.id,
        tabB.id,
      });

      expect(removed, equals(2));
      expect(controller.closedHistoryCount, equals(0));
      expect(controller.count, equals(2));
      expect(controller.tabs[0].isHome, isTrue);
      expect(controller.tabs[1].id, equals(tabC.id));
      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));
    });
  });
}

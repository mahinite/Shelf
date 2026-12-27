import 'package:flutter_test/flutter_test.dart';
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
          fitMode: PdfFitMode.custom,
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
      expect(stateA.fitMode, equals(PdfFitMode.custom));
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
}

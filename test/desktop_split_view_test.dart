import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/core/tabs/desktop_session.dart';
import 'package:shelf/core/tabs/desktop_tab.dart';
import 'package:shelf/core/tabs/desktop_tab_controller.dart';
import 'package:shelf/core/theme/app_text_styles.dart';
import 'package:shelf/core/theme/app_theme.dart';
import 'package:shelf/core/widgets/desktop_shell.dart';
import 'package:shelf/features/documents/models/document.dart';
import 'package:shelf/features/documents/widgets/desktop_pdf_toolbar.dart';
import 'package:shelf/features/documents/widgets/desktop_split_pane_header.dart';

Document _makeDoc(String id, String title) {
  final now = DateTime.utc(2026, 1, 1);
  return Document(
    id: id,
    chapterId: 'ch-1',
    title: title,
    createdAt: now,
    updatedAt: now,
    position: 0,
  );
}

Future<void> _setSurfaceSize(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Widget _wrapApp(Widget home, {ThemeData? theme}) {
  return MaterialApp(
    theme: theme ?? AppTheme.theme,
    home: home,
  );
}

Future<void> _sendCtrlShortcut(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  }
  await tester.sendKeyDownEvent(key);
  await tester.sendKeyUpEvent(key);
  if (shift) {
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  }
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

Future<void> _rightClick(WidgetTester tester, Finder finder) async {
  final gesture = await tester.startGesture(
    tester.getCenter(finder),
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

class _StatefulFakePdf extends StatefulWidget {
  const _StatefulFakePdf({
    required this.tabId,
    required this.title,
    this.onCreated,
    this.onDisposed,
  });

  final String tabId;
  final String title;
  final ValueChanged<String>? onCreated;
  final ValueChanged<String>? onDisposed;

  @override
  State<_StatefulFakePdf> createState() => _StatefulFakePdfState();
}

class _StatefulFakePdfState extends State<_StatefulFakePdf> {
  @override
  void initState() {
    super.initState();
    widget.onCreated?.call(widget.tabId);
  }

  @override
  void dispose() {
    widget.onDisposed?.call(widget.tabId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.transparent,
      child: Center(
        child: Text('PaneBody:${widget.tabId}:${widget.title}'),
      ),
    );
  }
}

void main() {
  late bool previousUseGoogleFonts;

  setUpAll(() {
    previousUseGoogleFonts = AppTextStyles.useGoogleFonts;
    AppTextStyles.useGoogleFonts = false;
  });

  tearDownAll(() {
    AppTextStyles.useGoogleFonts = previousUseGoogleFonts;
  });

  group('W7 paired-tab split view widget behavior', () {
    testWidgets(
        'context menu pairs and exits split while displaying L/R badges and duplicate #N labels',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final shared = _makeDoc('doc-shared', 'Notes.pdf');
      final first = controller.openPdf(shared);
      final second = controller.openPdf(shared);
      controller.activateTab(first.id);

      await tester.pumpWidget(
        _wrapApp(
          DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const Text('Home Root'),
            pdfBuilder: (_, tab) => _StatefulFakePdf(
              tabId: tab.id,
              title: tab.title,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Duplicate display titles distinguish both chips.
      expect(find.text('Notes.pdf #1'), findsOneWidget);
      expect(find.text('Notes.pdf #2'), findsOneWidget);

      // Right-click the second tab chip to pair beside active tab.
      await _rightClick(tester, find.byKey(ValueKey('tab-chip-${second.id}')));
      expect(find.text('Pair beside active tab'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('tab-context-pair-${second.id}')));
      await tester.pumpAndSettle();

      expect(controller.isPaired, isTrue);
      expect(controller.leftTabId, equals(first.id));
      expect(controller.rightTabId, equals(second.id));
      expect(find.byKey(ValueKey('tab-pair-badge-${first.id}')), findsOneWidget);
      expect(find.byKey(ValueKey('tab-pair-badge-${second.id}')), findsOneWidget);
      expect(find.byKey(const ValueKey('split-pane-header-left')), findsOneWidget);
      expect(find.byKey(const ValueKey('split-pane-header-right')), findsOneWidget);
      expect(find.byKey(const ValueKey('split-exit-button')), findsOneWidget);
      expect(find.byKey(const ValueKey('split-pane-divider')), findsOneWidget);

      // Close button tooltip/semantics use the disambiguated #1 / #2 titles.
      expect(find.byTooltip('Close Notes.pdf #1'), findsWidgets);
      expect(find.byTooltip('Close Notes.pdf #2'), findsWidgets);

      // Right-click either paired tab chip to exit split keeping both tabs open.
      await _rightClick(tester, find.byKey(ValueKey('tab-chip-${first.id}')));
      await tester.tap(find.byKey(ValueKey('tab-context-exit-split-${first.id}')));
      await tester.pumpAndSettle();

      expect(controller.isPaired, isFalse);
      expect(controller.tabById(first.id), isNotNull);
      expect(controller.tabById(second.id), isNotNull);
      expect(find.byKey(const ValueKey('split-pane-divider')), findsNothing);
    });

    testWidgets(
        'Ctrl+W exits paired view first keeping both tabs, then closes active tab on second press',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final a = controller.openPdf(_makeDoc('a', 'Questions.pdf'));
      final b = controller.openPdf(_makeDoc('b', 'Answers.pdf'));
      controller.createPair(a.id, b.id, activePane: DesktopSplitPane.right);

      int exitCalls = 0;
      await tester.pumpWidget(
        _wrapApp(
          DesktopShell(
            controller: controller,
            isWindows: true,
            onExitRequested: () async => exitCalls++,
            homeBuilder: (_) => const Text('Home Root'),
            pdfBuilder: (_, tab) => _StatefulFakePdf(
              tabId: tab.id,
              title: tab.title,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // First Ctrl+W exits split keeping both tabs open and focused pane (B) active.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyW);
      expect(controller.isPaired, isFalse);
      expect(controller.activeTabId, equals(b.id));
      expect(controller.tabById(a.id), isNotNull);
      expect(controller.tabById(b.id), isNotNull);

      // Second Ctrl+W closes B following normal W4 behavior (selects left neighbor A).
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyW);
      expect(controller.tabById(b.id), isNull);
      expect(controller.activeTabId, equals(a.id));

      // Home Ctrl+W still prompts exit confirmation.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyT);
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyW);
      expect(find.text('Exit Shelf?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(exitCalls, equals(0));
    });

    testWidgets(
        'Ctrl+W exits split even when narrowed below 860px and resizing preserves reader instances',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final created = <String>[];
      final disposed = <String>[];

      final a = controller.openPdf(_makeDoc('a', 'A.pdf'));
      final b = controller.openPdf(_makeDoc('b', 'B.pdf'));
      controller.createPair(a.id, b.id, activePane: DesktopSplitPane.left);

      await tester.pumpWidget(
        _wrapApp(
          DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const Text('Home Root'),
            pdfBuilder: (_, tab) => _StatefulFakePdf(
              tabId: tab.id,
              title: tab.title,
              onCreated: created.add,
              onDisposed: disposed.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      created.clear();
      disposed.clear();

      // Narrow below 860px -> keeps pair intact, collapses visually with narrow hint.
      await _setSurfaceSize(tester, const Size(700, 760));
      await tester.pumpAndSettle();

      expect(controller.isPaired, isTrue);
      expect(find.byKey(const ValueKey('split-pane-divider')), findsNothing);
      expect(find.byKey(const ValueKey('split-exit-button')), findsOneWidget);
      expect(find.byIcon(Icons.open_in_full), findsOneWidget);
      expect(created, isEmpty);
      expect(disposed, isEmpty);

      // Widening back above 860px restores side-by-side without recreating readers.
      await _setSurfaceSize(tester, const Size(1100, 760));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('split-pane-divider')), findsOneWidget);
      expect(created, isEmpty);
      expect(disposed, isEmpty);

      // Narrow again and verify Ctrl+W still exits split keeping both open.
      await _setSurfaceSize(tester, const Size(700, 760));
      await tester.pumpAndSettle();
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyW);
      expect(controller.isPaired, isFalse);
      expect(controller.tabById(a.id), isNotNull);
      expect(controller.tabById(b.id), isNotNull);
      expect(controller.activeTabId, equals(a.id));
    });

    testWidgets(
        'Ctrl+Tab and Ctrl+1-9 treat pair as one stop while clicking chips focuses specific pane',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final a = controller.openPdf(_makeDoc('a', 'A.pdf'));
      final b = controller.openPdf(_makeDoc('b', 'B.pdf'));
      final c = controller.openPdf(_makeDoc('c', 'C.pdf'));
      controller.createPair(a.id, b.id, activePane: DesktopSplitPane.right);

      await tester.pumpWidget(
        _wrapApp(
          DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const Text('Home Root'),
            pdfBuilder: (_, tab) => _StatefulFakePdf(
              tabId: tab.id,
              title: tab.title,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Selecting C leaves the pair intact and hides split view.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.tab);
      expect(controller.activeTabId, equals(c.id));
      expect(controller.isPaired, isTrue);
      expect(find.byKey(const ValueKey('split-pane-divider')), findsNothing);

      // Ctrl+2 restores split focusing last-active pane (right / B).
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.digit2);
      expect(controller.activeTabId, equals(b.id));
      expect(controller.activePane, equals(DesktopSplitPane.right));
      expect(find.byKey(const ValueKey('split-pane-divider')), findsOneWidget);

      // Clicking the left chip restores/focuses left pane (A).
      await tester.tap(find.byKey(ValueKey('tab-chip-${a.id}')));
      await tester.pumpAndSettle();
      expect(controller.activeTabId, equals(a.id));
      expect(controller.activePane, equals(DesktopSplitPane.left));

      // Clicking the right pane body switches focus back to right pane.
      await tester.tap(find.byKey(ValueKey('tab-pane-${b.id}')));
      await tester.pumpAndSettle();
      expect(controller.activeTabId, equals(b.id));
      expect(controller.activePane, equals(DesktopSplitPane.right));
    });

    testWidgets(
        'pane header selector replaces only that pane and direct close dissolves pair to survivor',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final a = controller.openPdf(_makeDoc('a', 'A.pdf'));
      final b = controller.openPdf(_makeDoc('b', 'B.pdf'));
      final c = controller.openPdf(_makeDoc('c', 'C.pdf'));
      controller.createPair(a.id, b.id, activePane: DesktopSplitPane.left);

      await tester.pumpWidget(
        _wrapApp(
          DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const Text('Home Root'),
            pdfBuilder: (_, tab) => _StatefulFakePdf(
              tabId: tab.id,
              title: tab.title,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open left pane selector: B is disabled ("In right pane"), C is selectable.
      await tester.tap(find.byKey(const ValueKey('split-pane-selector-left')));
      await tester.pumpAndSettle();
      expect(find.text('In right pane'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('split-selector-item-left-${c.id}')));
      await tester.pumpAndSettle();

      expect(controller.leftTabId, equals(c.id));
      expect(controller.rightTabId, equals(b.id));
      expect(controller.tabById(a.id), isNotNull);

      // Direct pane header × closes only left tab (C) and expands survivor (B).
      await tester.tap(find.byKey(const ValueKey('split-pane-close-left')));
      await tester.pumpAndSettle();
      expect(controller.isPaired, isFalse);
      expect(controller.tabById(c.id), isNull);
      expect(controller.activeTabId, equals(b.id));
      expect(find.byKey(const ValueKey('split-pane-divider')), findsNothing);
    });

    testWidgets(
        'split divider clamps drag ratio and double-click resets to 0.5',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1000, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final a = controller.openPdf(_makeDoc('a', 'A.pdf'));
      final b = controller.openPdf(_makeDoc('b', 'B.pdf'));
      controller.createPair(a.id, b.id);

      await tester.pumpWidget(
        _wrapApp(
          DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const Text('Home Root'),
            pdfBuilder: (_, tab) => _StatefulFakePdf(
              tabId: tab.id,
              title: tab.title,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final divider = find.byKey(const ValueKey('split-pane-divider'));
      await tester.drag(divider, const Offset(-450, 0));
      await tester.pumpAndSettle();
      expect(controller.splitRatio, greaterThanOrEqualTo(0.42));

      // Double-tap resets to default 0.5.
      await tester.tap(divider);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(divider);
      await tester.pumpAndSettle();
      expect(
        controller.splitRatio,
        closeTo(DesktopTabController.defaultSplitRatio, 0.001),
      );
    });

    testWidgets('DesktopPdfToolbar shows disabled split hint in compact overflow',
        (tester) async {
      await _setSurfaceSize(tester, const Size(420, 200));
      final pageState = ValueNotifier(
        const PdfToolbarPageState(currentPage: 1, pageCount: 10),
      );
      final zoomState = ValueNotifier(const PdfToolbarZoomState(zoom: 1.0));
      final fitState = ValueNotifier(const PdfToolbarFitState());
      addTearDown(() {
        pageState.dispose();
        zoomState.dispose();
        fitState.dispose();
      });

      await tester.pumpWidget(
        _wrapApp(
          Scaffold(
            body: SizedBox(
              width: 420,
              child: DesktopPdfToolbar(
                pageStateListenable: pageState,
                zoomStateListenable: zoomState,
                fitStateListenable: fitState,
                onJumpToPage: (_) {},
                onZoomIn: () {},
                onZoomOut: () {},
                onToggleFit: () {},
                onRotateClockwise: () {},
                onPrint: () {},
                onDownload: () {},
                showDisabledSplitInOverflow: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('pdf-toolbar-overflow')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pdf-overflow-split-disabled')), findsOneWidget);
      expect(find.text('Split view (widen to 860px)'), findsOneWidget);
    });

    test('W6 DesktopSessionSnapshot JSON omits all ephemeral split/pair fields', () {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final a = controller.openPdf(_makeDoc('a', 'A.pdf'));
      final b = controller.openPdf(_makeDoc('b', 'B.pdf'));
      controller.createPair(a.id, b.id, activePane: DesktopSplitPane.right);

      final snapshot = DesktopSessionSnapshot.fromTabs(
        userId: 'user-1',
        tabs: controller.tabs,
        activeTabId: controller.activeTabId,
      );
      final encoded = snapshot.encode();
      expect(encoded, isNot(contains('leftTabId')));
      expect(encoded, isNot(contains('rightTabId')));
      expect(encoded, isNot(contains('splitRatio')));
      expect(encoded, isNot(contains('activePane')));
      expect(encoded, isNot(contains('pair')));
    });

    testWidgets(
        'DesktopSplitPaneHeader renders Exit split distinct from direct close and truncates long titles',
        (tester) async {
      await _setSurfaceSize(tester, const Size(420, 120));
      int closed = 0;
      int exited = 0;
      final tabA = DesktopTab.pdf(
        id: 'pdf-1',
        document: _makeDoc(
          'd1',
          'Extremely Long Study Notes Document Title For Split View.pdf',
        ),
      );
      final tabB = DesktopTab.pdf(
        id: 'pdf-2',
        document: _makeDoc('d2', 'Partner.pdf'),
      );

      await tester.pumpWidget(
        _wrapApp(
          Scaffold(
            body: SizedBox(
              width: 420,
              child: DesktopSplitPaneHeader(
                pane: DesktopSplitPane.right,
                tab: tabA,
                openPdfTabs: [tabA, tabB],
                duplicateNumbers: const {},
                otherPaneTabId: tabB.id,
                isActivePane: true,
                showNarrowHint: true,
                onSelectTab: (_) {},
                onCloseTab: () => closed++,
                onExitSplit: () => exited++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('split-pane-close-right')));
      expect(closed, equals(1));
      expect(exited, equals(0));

      await tester.tap(find.byKey(const ValueKey('split-exit-button')));
      expect(exited, equals(1));
      expect(closed, equals(1));
    });
  });
}

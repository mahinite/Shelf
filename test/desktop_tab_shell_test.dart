import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/core/tabs/desktop_tab_controller.dart';
import 'package:shelf/core/tabs/desktop_tab_scope.dart';
import 'package:shelf/core/theme/app_text_styles.dart';
import 'package:shelf/core/theme/app_theme.dart';
import 'package:shelf/core/widgets/app_scaffold.dart';
import 'package:shelf/core/widgets/desktop_shell.dart';
import 'package:shelf/core/widgets/desktop_tab_strip.dart';
import 'package:shelf/features/documents/models/document.dart';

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

class _FakeReader extends StatefulWidget {
  const _FakeReader({
    required this.tabId,
    required this.title,
    this.focusNode,
    this.onCreated,
    this.onDisposed,
  });

  final String tabId;
  final String title;
  final FocusNode? focusNode;
  final ValueChanged<String>? onCreated;
  final ValueChanged<String>? onDisposed;

  @override
  State<_FakeReader> createState() => _FakeReaderState();
}

class _FakeReaderState extends State<_FakeReader> {
  int page = 1;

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
    return Focus(
      focusNode: widget.focusNode,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Reader:${widget.tabId}:${widget.title}'),
            Text('Page:$page'),
            ElevatedButton(
              onPressed: () => setState(() => page++),
              child: Text('NextPage:${widget.tabId}'),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _setSurfaceSize(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Widget _wrapApp({
  required Widget home,
  ThemeData? theme,
}) {
  return MaterialApp(
    theme: theme ?? AppTheme.theme,
    home: home,
  );
}

Future<TestGesture> _hoverWidget(WidgetTester tester, Finder finder) async {
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.addPointer(location: Offset.zero);
  addTearDown(gesture.removePointer);
  await tester.pump();
  await gesture.moveTo(tester.getCenter(finder));
  await tester.pump();
  return gesture;
}

Future<void> _dragTab(
  WidgetTester tester,
  Finder finder,
  Offset totalDelta, {
  int steps = 10,
}) async {
  final gesture = await tester.startGesture(
    tester.getCenter(finder),
    kind: PointerDeviceKind.mouse,
    buttons: kPrimaryButton,
  );
  await tester.pump();
  final step = Offset(totalDelta.dx / steps, totalDelta.dy / steps);
  for (int i = 0; i < steps; i++) {
    await gesture.moveBy(step);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pump(const Duration(milliseconds: 100));
  await gesture.up();
  await tester.pumpAndSettle();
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

  group('DesktopShell W3.2 integration', () {
    testWidgets('Windows launches with one visible Home tab and no close button',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const AppScaffold(
              title: 'Shelf',
              isWindows: true,
              body: Text('Home Library'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DesktopTabStrip), findsOneWidget);
      expect(controller.count, equals(1));
      expect(controller.activeTab.isHome, isTrue);

      final homeChip = find.byKey(
        const ValueKey('tab-chip-${DesktopTabController.homeTabId}'),
      );
      expect(homeChip, findsOneWidget);
      expect(
        find.descendant(of: homeChip, matching: find.byIcon(Icons.close)),
        findsNothing,
      );
      expect(find.text('Home Library'), findsOneWidget);
      expect(controller.closeTab(DesktopTabController.homeTabId), isFalse);
      expect(controller.count, equals(1));
    });

    testWidgets('Android retains its existing shell without DesktopTabStrip',
        (tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            isWindows: false,
            homeBuilder: (_) => const AppScaffold(
              title: 'Shelf',
              isWindows: false,
              body: Text('Android Home'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DesktopTabStrip), findsNothing);
      expect(find.text('Android Home'), findsOneWidget);
    });

    testWidgets(
        'opening the same PDF twice creates separate independent tabs and disposes only the closed one',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final created = <String>[];
      final disposed = <String>[];
      final doc = _makeDoc('doc-shared', 'Calculus.pdf');

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (context) => AppScaffold(
              title: 'Shelf',
              isWindows: true,
              body: ElevatedButton(
                onPressed: () =>
                    DesktopTabScope.maybeOf(context)?.openPdf(doc),
                child: const Text('Open Calculus'),
              ),
            ),
            pdfBuilder: (_, tab) => _FakeReader(
              tabId: tab.id,
              title: tab.title,
              onCreated: created.add,
              onDisposed: disposed.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open first copy.
      await tester.tap(find.text('Open Calculus'));
      await tester.pumpAndSettle();
      final firstId = controller.activeTabId;
      expect(controller.count, equals(2));
      expect(find.text('Reader:$firstId:Calculus.pdf'), findsOneWidget);

      // Advance first copy to page 3.
      await tester.tap(find.text('NextPage:$firstId'));
      await tester.tap(find.text('NextPage:$firstId'));
      await tester.pump();
      expect(find.text('Page:3'), findsOneWidget);

      // Switch to Home and open second copy of the SAME document.
      await tester.tap(
        find.byKey(const ValueKey('tab-chip-${DesktopTabController.homeTabId}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Calculus'));
      await tester.pumpAndSettle();
      final secondId = controller.activeTabId;

      expect(secondId, isNot(equals(firstId)));
      expect(controller.count, equals(3));
      expect(created, equals([firstId, secondId]));
      // Second copy starts independently at page 1.
      expect(find.text('Page:1'), findsOneWidget);

      // Switch back to first copy: still on page 3.
      await tester.tap(find.byKey(ValueKey('tab-chip-$firstId')));
      await tester.pumpAndSettle();
      expect(find.text('Page:3'), findsOneWidget);

      // Close second (inactive) tab: hover first (Option C reveals ×), then
      // close preserves active first tab and disposes only second.
      final secondChip = find.byKey(ValueKey('tab-chip-$secondId'));
      expect(
        find.descendant(of: secondChip, matching: find.byIcon(Icons.close)),
        findsNothing,
      );
      await _hoverWidget(tester, secondChip);
      await tester.tap(
        find.descendant(
          of: secondChip,
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pumpAndSettle();

      expect(controller.activeTabId, equals(firstId));
      expect(disposed, equals([secondId]));
      expect(find.text('Page:3'), findsOneWidget);

      // Close first (active) tab: disposes first and selects left neighbor (Home).
      await tester.tap(
        find.descendant(
          of: find.byKey(ValueKey('tab-chip-$firstId')),
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pumpAndSettle();

      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));
      expect(disposed, equals([secondId, firstId]));
      expect(find.text('Open Calculus'), findsOneWidget);
    });

    testWidgets(
        'switching Home preserves nested navigation stack and closing active PDF selects left neighbor',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final doc1 = _makeDoc('d1', 'Lecture 1.pdf');
      final doc2 = _makeDoc('d2', 'Lecture 2.pdf');

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (homeContext) => AppScaffold(
              title: 'Shelf',
              isWindows: true,
              body: ElevatedButton(
                onPressed: () => Navigator.of(homeContext).push(
                  MaterialPageRoute<void>(
                    builder: (chapterContext) => AppScaffold(
                      title: 'Chapter 1',
                      showBackButton: true,
                      isWindows: true,
                      body: Column(
                        children: [
                          const Text('Inside Chapter 1'),
                          ElevatedButton(
                            onPressed: () => DesktopTabScope.maybeOf(
                              chapterContext,
                            )?.openPdf(doc1),
                            child: const Text('Open Doc 1'),
                          ),
                          ElevatedButton(
                            onPressed: () => DesktopTabScope.maybeOf(
                              chapterContext,
                            )?.openPdf(doc2),
                            child: const Text('Open Doc 2'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                child: const Text('Go To Chapter'),
              ),
            ),
            pdfBuilder: (_, tab) => _FakeReader(
              tabId: tab.id,
              title: tab.title,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Go To Chapter'));
      await tester.pumpAndSettle();
      expect(find.text('Inside Chapter 1'), findsOneWidget);

      await tester.tap(find.text('Open Doc 1'));
      await tester.pumpAndSettle();
      final doc1Id = controller.activeTabId;
      expect(controller.activeTab.title, equals('Lecture 1.pdf'));

      // Switch back to Home -> Chapter 1 is still mounted on top of Home's stack.
      await tester.tap(
        find.byKey(const ValueKey('tab-chip-${DesktopTabController.homeTabId}')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Inside Chapter 1'), findsOneWidget);

      // Switch back to Doc 1 and open Doc 2 beside it -> [Home, Doc 1, Doc 2].
      await tester.tap(find.byKey(ValueKey('tab-chip-$doc1Id')));
      await tester.pumpAndSettle();
      final doc2Id = controller.openPdf(doc2).id;
      await tester.pumpAndSettle();
      expect(controller.activeTab.title, equals('Lecture 2.pdf'));

      // Close active Doc 2 -> selects immediate left neighbor (Doc 1).
      await tester.tap(
        find.descendant(
          of: find.byKey(ValueKey('tab-chip-$doc2Id')),
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.activeTabId, equals(doc1Id));
      expect(find.text('Reader:$doc1Id:Lecture 1.pdf'), findsOneWidget);
    });

    testWidgets(
        'Settings opens once as singleton and internal back navigation stays inside Settings tab',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const AppScaffold(
              title: 'Shelf',
              isWindows: true,
              body: Text('Home Root'),
            ),
            settingsBuilder: (settingsContext) => AppScaffold(
              title: 'Settings',
              showSettingsAction: false,
              isWindows: true,
              body: ElevatedButton(
                onPressed: () => Navigator.of(settingsContext).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AppScaffold(
                      title: 'Crash Logs',
                      showBackButton: true,
                      showSettingsAction: false,
                      isWindows: true,
                      body: Text('Crash Logs Body'),
                    ),
                  ),
                ),
                child: const Text('Open Crash Logs'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Clicking the top-right Settings icon opens the singleton Settings tab.
      final settingsBtn = find.descendant(
        of: find.byType(AppBar),
        matching: find.widgetWithIcon(IconButton, Icons.settings_outlined),
      );
      await tester.tap(settingsBtn);
      await tester.pumpAndSettle();
      expect(controller.count, equals(2));
      expect(controller.activeTab.isSettings, isTrue);

      // Push an internal route inside Settings and navigate back.
      await tester.tap(find.text('Open Crash Logs'));
      await tester.pumpAndSettle();
      expect(find.text('Crash Logs Body'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      // Back stayed inside Settings tab (did not close tab or touch Home).
      expect(find.text('Open Crash Logs'), findsOneWidget);
      expect(controller.count, equals(2));
      expect(controller.activeTab.isSettings, isTrue);

      // Switch to Home and tap Settings again -> focuses existing tab, no duplicate.
      await tester.tap(
        find.byKey(const ValueKey('tab-chip-${DesktopTabController.homeTabId}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(settingsBtn);
      await tester.pumpAndSettle();
      expect(controller.count, equals(2));
      expect(controller.tabs.where((t) => t.isSettings).length, equals(1));
      expect(controller.activeTab.isSettings, isTrue);
    });

    testWidgets('inactive tab content cannot receive keyboard focus',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final focusNodes = <String, FocusNode>{};
      addTearDown(() {
        for (final node in focusNodes.values) {
          node.dispose();
        }
      });

      final tabA = controller.openPdf(_makeDoc('d1', 'A.pdf'));
      final tabB = controller.openPdf(_makeDoc('d2', 'B.pdf'));

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const SizedBox.shrink(),
            pdfBuilder: (_, tab) {
              final node = focusNodes.putIfAbsent(tab.id, FocusNode.new);
              return _FakeReader(
                tabId: tab.id,
                title: tab.title,
                focusNode: node,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Active tab B can hold focus; inactive tab A is excluded from focus.
      expect(controller.activeTabId, equals(tabB.id));
      focusNodes[tabB.id]!.requestFocus();
      await tester.pump();
      expect(focusNodes[tabB.id]!.hasFocus, isTrue);

      focusNodes[tabA.id]!.requestFocus();
      await tester.pump();
      expect(focusNodes[tabA.id]!.hasFocus, isFalse);
      expect(
        find.ancestor(
          of: find.text('Reader:${tabA.id}:A.pdf', skipOffstage: false),
          matching: find.byWidgetPredicate(
            (w) => w is ExcludeFocus && w.excluding,
            skipOffstage: false,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('tab strip overflow scrolls cleanly with no layout errors',
        (tester) async {
      await _setSurfaceSize(tester, const Size(420, 640));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);

      for (int i = 1; i <= 6; i++) {
        controller.openPdf(
          _makeDoc(
            'doc-$i',
            'Very Long Study Document Title Number $i.pdf',
          ),
        );
      }
      controller.openSettings();

      for (final entry in <String, ThemeData>{
        'light': AppTheme.theme,
        'dark': AppTheme.darkTheme,
      }.entries) {
        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey(entry.key),
            child: _wrapApp(
              theme: entry.value,
              home: DesktopShell(
                controller: controller,
                isWindows: true,
                homeBuilder: (_) => const SizedBox.shrink(),
                pdfBuilder: (_, tab) => _FakeReader(
                  tabId: tab.id,
                  title: tab.title,
                ),
                settingsBuilder: (_) => const Text('Settings'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DesktopTabStrip), findsOneWidget, reason: entry.key);
        expect(tester.takeException(), isNull, reason: entry.key);
      }
    });
  });

  group('DesktopTabStrip W3.3 polish & drag reordering', () {
    testWidgets('Home remains first, cannot be dragged, and never shows close button',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final pdf1 = controller.openPdf(_makeDoc('d1', 'Alpha.pdf'));
      final pdf2 = controller.openPdf(_makeDoc('d2', 'Beta.pdf'));
      controller.activateTab(DesktopTabController.homeTabId);

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const Text('Home Body'),
            pdfBuilder: (_, tab) => _FakeReader(tabId: tab.id, title: tab.title),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final homeChip = find.byKey(
        const ValueKey('tab-chip-${DesktopTabController.homeTabId}'),
      );
      // Home never displays × even when active and hovered.
      expect(
        find.descendant(of: homeChip, matching: find.byIcon(Icons.close)),
        findsNothing,
      );
      final hoverHome = await _hoverWidget(tester, homeChip);
      expect(
        find.descendant(of: homeChip, matching: find.byIcon(Icons.close)),
        findsNothing,
      );
      await hoverHome.moveTo(Offset.zero);
      await tester.pump();

      // Attempting to drag Home right must not move it.
      await _dragTab(tester, homeChip, const Offset(300, 0));
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([DesktopTabController.homeTabId, pdf1.id, pdf2.id]),
      );

      // Attempting to drag a PDF tab left past Home must keep Home at index 0.
      await _dragTab(
        tester,
        find.byKey(ValueKey('tab-chip-${pdf1.id}')),
        const Offset(-260, 0),
      );
      expect(controller.tabs.first.id, equals(DesktopTabController.homeTabId));
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([DesktopTabController.homeTabId, pdf1.id, pdf2.id]),
      );
    });

    testWidgets('PDF tabs reorder horizontally and active tab identity survives',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final a = controller.openPdf(_makeDoc('d1', 'Doc A.pdf'));
      final b = controller.openPdf(_makeDoc('d2', 'Doc B.pdf'));
      final c = controller.openPdf(_makeDoc('d3', 'Doc C.pdf'));
      // Each openPdf inserts after and activates the new tab: [home, a, b, c].
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([DesktopTabController.homeTabId, a.id, b.id, c.id]),
      );
      expect(controller.activeTabId, equals(c.id));

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const SizedBox.shrink(),
            pdfBuilder: (_, tab) => _FakeReader(tabId: tab.id, title: tab.title),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Drag inactive tab A past tab B -> [home, b, a, c].
      await _dragTab(
        tester,
        find.byKey(ValueKey('tab-chip-${a.id}')),
        const Offset(250, 0),
      );
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([DesktopTabController.homeTabId, b.id, a.id, c.id]),
      );
      // Active tab identity (C) is preserved.
      expect(controller.activeTabId, equals(c.id));

      // Drag active tab C left before A -> [home, b, c, a].
      await _dragTab(
        tester,
        find.byKey(ValueKey('tab-chip-${c.id}')),
        const Offset(-250, 0),
      );
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([DesktopTabController.homeTabId, b.id, c.id, a.id]),
      );
      expect(controller.activeTabId, equals(c.id));
    });

    testWidgets('Settings tab can be reordered among PDF tabs', (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final a = controller.openPdf(_makeDoc('d1', 'Doc A.pdf'));
      final settings = controller.openSettings();
      // Order: [home, a, settings].
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([DesktopTabController.homeTabId, a.id, settings.id]),
      );

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const SizedBox.shrink(),
            pdfBuilder: (_, tab) => _FakeReader(tabId: tab.id, title: tab.title),
            settingsBuilder: (_) => const Text('Settings Body'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _dragTab(
        tester,
        find.byKey(ValueKey('tab-chip-${settings.id}')),
        const Offset(-250, 0),
      );
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([DesktopTabController.homeTabId, settings.id, a.id]),
      );
      expect(controller.activeTabId, equals(settings.id));
    });

    testWidgets(
        'reordering duplicate PDFs preserves independent reader state without recreating widgets',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final created = <String>[];
      final disposed = <String>[];
      final sharedDoc = _makeDoc('doc-dup', 'Shared.pdf');
      final first = controller.openPdf(sharedDoc);
      final second = controller.openPdf(sharedDoc);

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const SizedBox.shrink(),
            pdfBuilder: (_, tab) => _FakeReader(
              tabId: tab.id,
              title: tab.title,
              onCreated: created.add,
              onDisposed: disposed.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Advance second copy to page 2.
      await tester.tap(find.text('NextPage:${second.id}'));
      await tester.pump();
      expect(find.text('Page:2'), findsOneWidget);

      // Switch to first copy and advance it to page 4.
      await tester.tap(find.byKey(ValueKey('tab-chip-${first.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('NextPage:${first.id}'));
      await tester.tap(find.text('NextPage:${first.id}'));
      await tester.tap(find.text('NextPage:${first.id}'));
      await tester.pump();
      expect(find.text('Page:4'), findsOneWidget);

      created.clear();
      disposed.clear();

      // Order is [home, first, second]. Drag first right past second -> [home, second, first].
      await _dragTab(
        tester,
        find.byKey(ValueKey('tab-chip-${first.id}')),
        const Offset(250, 0),
      );
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([DesktopTabController.homeTabId, second.id, first.id]),
      );
      expect(created, isEmpty);
      expect(disposed, isEmpty);
      expect(controller.activeTabId, equals(first.id));
      expect(find.text('Page:4'), findsOneWidget);

      // Switch to second copy: still on page 2.
      await tester.tap(find.byKey(ValueKey('tab-chip-${second.id}')));
      await tester.pumpAndSettle();
      expect(find.text('Page:2'), findsOneWidget);
    });

    testWidgets(
        'close buttons follow Option C, do not shift title, and do not activate or drag on click',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final activations = <String>[];
      controller.addListener(() {
        activations.add(controller.activeTabId);
      });

      final a = controller.openPdf(_makeDoc('d1', 'Active.pdf'));
      final b = controller.openPdf(_makeDoc('d2', 'Inactive.pdf'));
      controller.activateTab(a.id);
      activations.clear();

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const SizedBox.shrink(),
            pdfBuilder: (_, tab) => _FakeReader(tabId: tab.id, title: tab.title),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final activeChip = find.byKey(ValueKey('tab-chip-${a.id}'));
      final inactiveChip = find.byKey(ValueKey('tab-chip-${b.id}'));

      // Active shows ×; inactive hides ×.
      expect(
        find.descendant(of: activeChip, matching: find.byIcon(Icons.close)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: inactiveChip, matching: find.byIcon(Icons.close)),
        findsNothing,
      );

      final titleBeforeHover = tester.getTopLeft(find.text('Inactive.pdf')).dx;

      // Hovering inactive reveals × without shifting the title horizontally.
      await _hoverWidget(tester, inactiveChip);
      expect(
        find.descendant(of: inactiveChip, matching: find.byIcon(Icons.close)),
        findsOneWidget,
      );
      final titleAfterHover = tester.getTopLeft(find.text('Inactive.pdf')).dx;
      expect(titleAfterHover, equals(titleBeforeHover));

      // Clicking × on inactive closes it without activating it or dragging.
      final closeBtn = find.descendant(
        of: inactiveChip,
        matching: find.byIcon(Icons.close),
      );
      final closeGesture = await tester.startGesture(
        tester.getCenter(closeBtn),
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryButton,
      );
      await tester.pump();
      await closeGesture.up();
      await tester.pumpAndSettle();

      expect(controller.tabById(b.id), isNull);
      expect(controller.activeTabId, equals(a.id));
      expect(activations, isNot(contains(b.id)));
      expect(
        controller.tabs.map((t) => t.id).toList(),
        equals([DesktopTabController.homeTabId, a.id]),
      );
    });

    testWidgets('cancelled drag preserves tab order, active tab, and state',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final a = controller.openPdf(_makeDoc('d1', 'Doc A.pdf'));
      final b = controller.openPdf(_makeDoc('d2', 'Doc B.pdf'));
      final originalOrder = controller.tabs.map((t) => t.id).toList();

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const SizedBox.shrink(),
            pdfBuilder: (_, tab) => _FakeReader(tabId: tab.id, title: tab.title),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(ValueKey('tab-chip-${a.id}'))),
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryButton,
      );
      await tester.pump();
      await gesture.moveBy(const Offset(120, 0));
      await tester.pump(const Duration(milliseconds: 32));
      await gesture.moveBy(const Offset(120, 0));
      await tester.pump(const Duration(milliseconds: 32));
      await gesture.cancel();
      await tester.pumpAndSettle();

      expect(controller.tabs.map((t) => t.id).toList(), equals(originalOrder));
      expect(controller.activeTabId, equals(b.id));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'long titles truncate with ellipsis and tooltip; many tabs stay usable in narrow windows',
        (tester) async {
      await _setSurfaceSize(tester, const Size(420, 640));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);

      const longTitle =
          'Extremely Long Quantum Mechanics Lecture Notes Chapter Twelve.pdf';
      final first = controller.openPdf(_makeDoc('doc-1', longTitle));
      for (int i = 2; i <= 8; i++) {
        controller.openPdf(_makeDoc('doc-$i', 'Study Guide $i.pdf'));
      }
      final last = controller.openSettings();

      await tester.pumpWidget(
        _wrapApp(
          theme: AppTheme.darkTheme,
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const SizedBox.shrink(),
            pdfBuilder: (_, tab) => _FakeReader(tabId: tab.id, title: tab.title),
            settingsBuilder: (_) => const Text('Settings'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Switching to the first (off-screen left) tab scrolls it back into view.
      controller.activateTab(first.id);
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('tab-chip-${first.id}')),
        findsOneWidget,
      );
      final titleText = tester.widget<Text>(find.text(longTitle));
      expect(titleText.overflow, equals(TextOverflow.ellipsis));
      expect(titleText.maxLines, equals(1));
      expect(
        find.ancestor(
          of: find.text(longTitle),
          matching: find.byWidgetPredicate(
            (w) => w is Tooltip && w.message == longTitle,
          ),
        ),
        findsOneWidget,
      );

      // Switching to the last (off-screen right) tab scrolls it into view.
      controller.activateTab(last.id);
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('tab-chip-${last.id}')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}

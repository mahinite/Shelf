import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/core/services/library_refresh.dart';
import 'package:shelf/core/tabs/desktop_session.dart';
import 'package:shelf/core/tabs/desktop_session_coordinator.dart';
import 'package:shelf/core/tabs/desktop_session_store.dart';
import 'package:shelf/core/tabs/desktop_tab.dart';
import 'package:shelf/core/tabs/desktop_tab_controller.dart';
import 'package:shelf/core/tabs/desktop_tab_scope.dart';
import 'package:shelf/core/theme/app_text_styles.dart';
import 'package:shelf/core/theme/app_theme.dart';
import 'package:shelf/core/widgets/app_scaffold.dart';
import 'package:shelf/core/widgets/desktop_selectable_item.dart';
import 'package:shelf/core/widgets/desktop_shell.dart';
import 'package:shelf/core/widgets/desktop_tab_strip.dart';
import 'package:shelf/features/documents/models/document.dart';
import 'package:shelf/features/documents/widgets/document_list_item.dart';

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
    this.initialPage = 1,
    this.focusNode,
    this.onCreated,
    this.onDisposed,
  });

  final String tabId;
  final String title;
  final int initialPage;
  final FocusNode? focusNode;
  final ValueChanged<String>? onCreated;
  final ValueChanged<String>? onDisposed;

  @override
  State<_FakeReader> createState() => _FakeReaderState();
}

class _FakeReaderState extends State<_FakeReader> {
  late int page;

  @override
  void initState() {
    super.initState();
    page = widget.initialPage;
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

  group('DesktopShell W4 keyboard shortcuts & productivity', () {
    testWidgets(
        'Ctrl+T focuses Home, Ctrl+Tab and Ctrl+Shift+Tab wrap, and Ctrl+1-9 select valid tabs only',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final a = controller.openPdf(_makeDoc('d1', 'Doc A.pdf'));
      final b = controller.openPdf(_makeDoc('d2', 'Doc B.pdf'));

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const Text('Home Root'),
            pdfBuilder: (_, tab) => _FakeReader(tabId: tab.id, title: tab.title),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Order: [home, a, b], active b.
      expect(controller.activeTabId, equals(b.id));

      // Ctrl+T focuses existing Home tab.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyT);
      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));

      // Ctrl+Tab cycles forward and wraps from last back to Home.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.tab);
      expect(controller.activeTabId, equals(a.id));
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.tab);
      expect(controller.activeTabId, equals(b.id));
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.tab);
      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));

      // Ctrl+Shift+Tab cycles backward and wraps from Home to last.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.tab, shift: true);
      expect(controller.activeTabId, equals(b.id));
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.tab, shift: true);
      expect(controller.activeTabId, equals(a.id));

      // Ctrl+1..3 select valid tabs; Ctrl+9 does nothing.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.digit1);
      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.digit3);
      expect(controller.activeTabId, equals(b.id));
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.digit2);
      expect(controller.activeTabId, equals(a.id));
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.digit9);
      expect(controller.activeTabId, equals(a.id));
    });

    testWidgets(
        'Ctrl+W closes active tab to left neighbor and Ctrl+Shift+T reopens with saved state in LIFO order',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final a = controller.openPdf(_makeDoc('d1', 'Doc A.pdf'));
      controller.updatePdfState(
        a.id,
        (s) => s.copyWith(page: 5, fitMode: PdfFitMode.fitWidth),
      );
      final b = controller.openPdf(_makeDoc('d2', 'Doc B.pdf'));
      controller.updatePdfState(
        b.id,
        (s) => s.copyWith(
          page: 8,
          fitMode: PdfFitMode.fitPage,
          isManualZoom: true,
          zoom: 1.8,
        ),
      );

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const Text('Home Root'),
            pdfBuilder: (_, tab) => _FakeReader(
              tabId: tab.id,
              title: tab.title,
              initialPage: tab.pdfState?.page ?? 1,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Close active B -> selects left neighbor A.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyW);
      expect(controller.tabById(b.id), isNull);
      expect(controller.activeTabId, equals(a.id));
      expect(find.text('Page:5'), findsOneWidget);

      // Close active A -> selects Home.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyW);
      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));

      // Ctrl+Shift+T reopens A first (last closed), restoring page 5 & fitWidth.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyT, shift: true);
      final reopenedA = controller.activeTab;
      expect(reopenedA.id, isNot(equals(a.id)));
      expect(reopenedA.title, equals('Doc A.pdf'));
      expect(reopenedA.pdfState?.page, equals(5));
      expect(reopenedA.pdfState?.fitMode, equals(PdfFitMode.fitWidth));
      expect(find.text('Page:5'), findsOneWidget);

      // Ctrl+Shift+T reopens B next, restoring page 8 & custom zoom.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyT, shift: true);
      final reopenedB = controller.activeTab;
      expect(reopenedB.id, isNot(equals(b.id)));
      expect(reopenedB.title, equals('Doc B.pdf'));
      expect(reopenedB.pdfState?.page, equals(8));
      expect(reopenedB.pdfState?.zoom, equals(1.8));
      expect(find.text('Page:8'), findsOneWidget);
    });

    testWidgets(
        'Ctrl+W on Home prompts exit confirmation; cancel stays open and confirm exits once',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      int exitCalls = 0;

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            onExitRequested: () async => exitCalls++,
            homeBuilder: (_) => const Text('Home Root'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open confirmation dialog.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyW);
      expect(find.text('Exit Shelf?'), findsOneWidget);

      // Pressing Ctrl+W again while dialog is open does not duplicate it.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyW);
      expect(find.text('Exit Shelf?'), findsOneWidget);

      // Cancel keeps Shelf open without exiting.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Exit Shelf?'), findsNothing);
      expect(exitCalls, equals(0));
      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));

      // Reopen and confirm exit.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyW);
      expect(find.text('Exit Shelf?'), findsOneWidget);
      await tester.tap(find.text('Exit'));
      await tester.pumpAndSettle();
      expect(exitCalls, equals(1));
    });

    testWidgets(
        'middle-clicking a document opens a background PDF tab and middle-clicking a tab does nothing',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final doc = _makeDoc('doc-bg', 'Background Notes.pdf');
      int normalOpens = 0;
      int selects = 0;
      int rightClicks = 0;

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (context) => AppScaffold(
              title: 'Shelf',
              isWindows: true,
              body: DocumentListItem(
                document: doc,
                isWindows: true,
                onSelect: () => selects++,
                onTap: () {
                  normalOpens++;
                  DesktopTabScope.maybeOf(context)?.openPdf(doc);
                },
                onSecondaryTap: () => rightClicks++,
                onMiddleClick: () => DesktopTabScope.maybeOf(context)?.openPdf(
                  doc,
                  activate: false,
                ),
              ),
            ),
            pdfBuilder: (_, tab) => _FakeReader(tabId: tab.id, title: tab.title),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Middle-click the document row -> opens background tab, active stays Home.
      final docRow = find.text('Background Notes.pdf');
      final middleClick = await tester.startGesture(
        tester.getCenter(docRow),
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await tester.pump();
      await middleClick.up();
      await tester.pumpAndSettle();

      expect(controller.count, equals(2));
      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));
      expect(normalOpens, equals(0));
      expect(selects, equals(0));
      expect(rightClicks, equals(0));

      // Middle-clicking the existing PDF tab chip does nothing (no switch/close/drag).
      final pdfTab = controller.tabs[1];
      final tabChip = find.byKey(ValueKey('tab-chip-${pdfTab.id}'));
      final middleOnTab = await tester.startGesture(
        tester.getCenter(tabChip),
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await tester.pump();
      await middleOnTab.up();
      await tester.pumpAndSettle();

      expect(controller.count, equals(2));
      expect(controller.activeTabId, equals(DesktopTabController.homeTabId));
    });

    testWidgets(
        'text fields and open dialogs block tab shortcuts from closing or switching tabs',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final textController = TextEditingController();
      addTearDown(textController.dispose);
      final a = controller.openPdf(_makeDoc('d1', 'Doc A.pdf'));
      final b = controller.openPdf(_makeDoc('d2', 'Doc B.pdf'));

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const SizedBox.shrink(),
            pdfBuilder: (ctx, tab) => Column(
              children: [
                TextField(controller: textController),
                ElevatedButton(
                  onPressed: () => showDialog<void>(
                    context: ctx,
                    builder: (_) => const AlertDialog(
                      title: Text('Rename Room'),
                      content: Text('Editing'),
                    ),
                  ),
                  child: const Text('Open Dialog'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.activeTabId, equals(b.id));

      // Focus the text field: Ctrl+W and Ctrl+Tab must NOT close or switch tabs.
      await tester.tap(find.byType(TextField).first);
      await tester.pump();
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyW);
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.tab);
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyT);
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.digit1);
      expect(controller.count, equals(3));
      expect(controller.activeTabId, equals(b.id));

      // Unfocus text field and open a modal dialog: Ctrl+W must NOT close underlying tab.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.tap(find.text('Open Dialog').first);
      await tester.pumpAndSettle();
      expect(find.text('Rename Room'), findsOneWidget);

      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyW);
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyT);
      expect(controller.count, equals(3));
      expect(controller.activeTabId, equals(b.id));
      expect(controller.tabById(a.id), isNotNull);
    });

    testWidgets('Android shell registers no Windows tab shortcuts',
        (tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));
      int exitCalls = 0;

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            isWindows: false,
            onExitRequested: () async => exitCalls++,
            homeBuilder: (_) => const AppScaffold(
              title: 'Shelf',
              isWindows: false,
              body: Text('Android Home'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyW);
      expect(find.text('Exit Shelf?'), findsNothing);
      expect(exitCalls, equals(0));
      expect(find.byType(DesktopTabStrip), findsNothing);
      expect(find.text('Android Home'), findsOneWidget);
    });
  });

  group('AppScaffold Escape & Alt+Left focus regression tests', () {
    Future<void> sendAltLeft(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
    }

    Future<void> sendEscape(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }

    Widget buildSelectableScreen({
      required String title,
      required bool showBackButton,
      required String itemLabel,
      WidgetBuilder? onOpenNext,
      String? emptySpaceKey,
    }) {
      bool selected = false;
      return StatefulBuilder(
        builder: (context, setState) => AppScaffold(
          title: title,
          showBackButton: showBackButton,
          isWindows: true,
          body: DesktopClearSelectionArea(
            isWindows: true,
            onClear: () => setState(() => selected = false),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DesktopSelectableItem(
                  isWindows: true,
                  isCard: true,
                  selected: selected,
                  semanticLabel: itemLabel,
                  onSelect: () => setState(() => selected = true),
                  onOpen: () {
                    if (onOpenNext != null) {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: onOpenNext),
                      );
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(itemLabel),
                  ),
                ),
                Expanded(
                  child: SizedBox(
                    key: ValueKey(emptySpaceKey ?? 'empty-$title'),
                    width: double.infinity,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    testWidgets(
        'Escape works with an item selected and both Escape and Alt+Left work after clicking empty space',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (homeContext) => AppScaffold(
              title: 'Home',
              isWindows: true,
              body: ElevatedButton(
                onPressed: () => Navigator.of(homeContext).push(
                  MaterialPageRoute<void>(
                    builder: (_) => buildSelectableScreen(
                      title: 'Room',
                      showBackButton: true,
                      itemLabel: 'Physics Room Item',
                    ),
                  ),
                ),
                child: const Text('Open Room'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Escape with an item selected pops back to Home.
      await tester.tap(find.text('Open Room'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Physics Room Item'));
      await tester.pump();
      await sendEscape(tester);
      expect(find.text('Open Room'), findsOneWidget);

      // 2. Select item -> click genuinely empty space -> Escape still pops Home.
      await tester.tap(find.text('Open Room'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Physics Room Item'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('empty-Room')));
      await tester.pump();
      await sendEscape(tester);
      expect(find.text('Open Room'), findsOneWidget);

      // 3. Repeat with Alt+Left after clicking empty space.
      await tester.tap(find.text('Open Room'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Physics Room Item'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('empty-Room')));
      await tester.pump();
      await sendAltLeft(tester);
      expect(find.text('Open Room'), findsOneWidget);
    });

    testWidgets(
        'Escape does not affect background Home route when PDF tab is active, and works after returning to Home',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final doc = _makeDoc('d1', 'Notes.pdf');

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (homeContext) => AppScaffold(
              title: 'Home',
              isWindows: true,
              body: ElevatedButton(
                onPressed: () => Navigator.of(homeContext).push(
                  MaterialPageRoute<void>(
                    builder: (_) => buildSelectableScreen(
                      title: 'Room',
                      showBackButton: true,
                      itemLabel: 'Room Item',
                    ),
                  ),
                ),
                child: const Text('Open Room'),
              ),
            ),
            pdfBuilder: (_, tab) => AppScaffold(
              title: tab.title,
              showBackButton: false,
              showSettingsAction: false,
              isWindows: true,
              body: Text('Reader:${tab.id}'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Room'));
      await tester.pumpAndSettle();
      expect(find.text('Room Item'), findsOneWidget);

      final pdfTab = controller.openPdf(doc);
      await tester.pumpAndSettle();
      expect(find.text('Reader:${pdfTab.id}'), findsOneWidget);

      // Escape on active PDF tab does not close it or pop Home in background.
      await sendEscape(tester);
      expect(controller.activeTabId, equals(pdfTab.id));
      expect(controller.count, equals(2));

      // Switch back to Home: Room is still mounted. Click empty space -> Escape pops.
      await tester.tap(
        find.byKey(const ValueKey('tab-chip-${DesktopTabController.homeTabId}')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Room Item'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('empty-Room')));
      await tester.pump();
      await sendEscape(tester);
      expect(find.text('Open Room'), findsOneWidget);
    });

    testWidgets('Escape dismisses open context menu or dialog without popping Room',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (homeContext) => AppScaffold(
              title: 'Home',
              isWindows: true,
              body: ElevatedButton(
                onPressed: () => Navigator.of(homeContext).push(
                  MaterialPageRoute<void>(
                    builder: (roomContext) => AppScaffold(
                      title: 'Room',
                      showBackButton: true,
                      isWindows: true,
                      body: Column(
                        children: [
                          ElevatedButton(
                            onPressed: () => showMenu<String>(
                              context: roomContext,
                              position: const RelativeRect.fromLTRB(
                                100,
                                100,
                                200,
                                200,
                              ),
                              items: const [
                                PopupMenuItem<String>(
                                  value: 'rename',
                                  child: Text('Rename Menu Item'),
                                ),
                              ],
                            ),
                            child: const Text('Open Context Menu'),
                          ),
                          ElevatedButton(
                            onPressed: () => showDialog<void>(
                              context: roomContext,
                              builder: (_) => const AlertDialog(
                                title: Text('Edit Room Dialog'),
                                content: TextField(autofocus: true),
                              ),
                            ),
                            child: const Text('Open Rename Dialog'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                child: const Text('Open Room'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Room'));
      await tester.pumpAndSettle();

      // Context menu open -> Escape dismisses only menu.
      await tester.tap(find.text('Open Context Menu'));
      await tester.pumpAndSettle();
      expect(find.text('Rename Menu Item'), findsOneWidget);
      await sendEscape(tester);
      expect(find.text('Rename Menu Item'), findsNothing);
      expect(find.text('Open Context Menu'), findsOneWidget);

      // Dialog with focused TextField open -> Escape dismisses only dialog.
      await tester.tap(find.text('Open Rename Dialog'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Room Dialog'), findsOneWidget);
      await sendEscape(tester);
      expect(find.text('Edit Room Dialog'), findsNothing);
      expect(find.text('Open Rename Dialog'), findsOneWidget);
    });

    testWidgets(
        'Escape steps back cleanly through nested library navigation with no selection and stops at Home',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (homeContext) => AppScaffold(
              title: 'Home',
              isWindows: true,
              body: ElevatedButton(
                onPressed: () => Navigator.of(homeContext).push(
                  MaterialPageRoute<void>(
                    builder: (roomContext) => AppScaffold(
                      title: 'Room',
                      showBackButton: true,
                      isWindows: true,
                      body: ElevatedButton(
                        onPressed: () => Navigator.of(roomContext).push(
                          MaterialPageRoute<void>(
                            builder: (subjectContext) => AppScaffold(
                              title: 'Subject',
                              showBackButton: true,
                              isWindows: true,
                              body: ElevatedButton(
                                onPressed: () => Navigator.of(subjectContext).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const AppScaffold(
                                      title: 'Chapter',
                                      showBackButton: true,
                                      isWindows: true,
                                      body: Text('Inside Chapter'),
                                    ),
                                  ),
                                ),
                                child: const Text('Open Chapter'),
                              ),
                            ),
                          ),
                        ),
                        child: const Text('Open Subject'),
                      ),
                    ),
                  ),
                ),
                child: const Text('Open Room'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Room'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Subject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Chapter'));
      await tester.pumpAndSettle();
      expect(find.text('Inside Chapter'), findsOneWidget);

      await sendEscape(tester);
      expect(find.text('Open Chapter'), findsOneWidget);

      await sendEscape(tester);
      expect(find.text('Open Subject'), findsOneWidget);

      await sendEscape(tester);
      expect(find.text('Open Room'), findsOneWidget);

      // Extra Escape on Home does not crash or open exit confirmation.
      await sendEscape(tester);
      expect(find.text('Open Room'), findsOneWidget);
      expect(find.text('Exit Shelf?'), findsNothing);
    });
  });

  group('W5 silent sync and pre-close snapshot shell integration', () {
    testWidgets(
        'silent updatePdfState(notify: false) does not trigger DesktopTabStrip rebuilds',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final tab = controller.openPdf(_makeDoc('d-s', 'Silent.pdf'));

      int listenerNotifications = 0;
      controller.addListener(() => listenerNotifications++);

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const Text('Home'),
            pdfBuilder: (_, t) => Text('PDF:${t.id}'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      listenerNotifications = 0;
      for (int page = 2; page <= 6; page++) {
        controller.updatePdfState(
          tab.id,
          (s) => s.copyWith(page: page, scrollY: page * 120.0),
          notify: false,
        );
      }
      await tester.pump();

      expect(listenerNotifications, equals(0));
      expect(controller.tabById(tab.id)?.pdfState?.page, equals(6));
      expect(controller.tabById(tab.id)?.pdfState?.scrollY, equals(720.0));
    });

    testWidgets(
        'closing via Ctrl+W or X button synchronously captures pending throttled state for Ctrl+Shift+T',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final a = controller.openPdf(_makeDoc('d-a', 'Alpha.pdf'));
      final b = controller.openPdf(_makeDoc('d-b', 'Beta.pdf'));

      const pendingA = PdfReadingState(
        page: 11,
        fitMode: PdfFitMode.fitWidth,
        isManualZoom: true,
        zoom: 1.5,
        scrollX: 12.0,
        scrollY: 640.0,
        rotationQuarterTurns: 1,
      );
      const pendingB = PdfReadingState(
        page: 4,
        fitMode: PdfFitMode.fitPage,
        isManualZoom: false,
        zoom: 0.72,
        scrollY: 180.0,
        rotationQuarterTurns: 3,
      );

      controller.registerPdfStateSnapshotProvider(a.id, () => pendingA);
      controller.registerPdfStateSnapshotProvider(b.id, () => pendingB);

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            isWindows: true,
            homeBuilder: (_) => const Text('Home'),
            pdfBuilder: (_, t) => Text('PDF:${t.id}:${t.pdfState?.page}'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Close active B with Ctrl+W.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyW);
      await tester.pumpAndSettle();
      expect(controller.tabById(b.id), isNull);

      // Close A via the tab strip X button.
      await tester.tap(
        find.descendant(
          of: find.byKey(ValueKey('tab-chip-${a.id}')),
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.tabById(a.id), isNull);

      // Reopen A first (LIFO) -> pendingA preserved verbatim.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyT, shift: true);
      await tester.pumpAndSettle();
      expect(controller.activeTab.pdfState, equals(pendingA));
      expect(controller.activeTab.id, isNot(equals(a.id)));

      // Reopen B next -> pendingB preserved verbatim.
      await _sendCtrlShortcut(tester, LogicalKeyboardKey.keyT, shift: true);
      await tester.pumpAndSettle();
      expect(controller.activeTab.pdfState, equals(pendingB));
      expect(controller.activeTab.id, isNot(equals(b.id)));
    });
  });

  group('W6 desktop session restoration & close flow', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets(
        'DesktopShell restores saved tabs, refreshes metadata, drops confirmed missing duplicates, and shows one dismissible notice',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final store = DesktopSessionStore();
      final docKeep = _makeDoc('doc-keep', 'Keep.pdf');
      final docGone = _makeDoc('doc-gone', 'Gone.pdf');

      await store.save(
        DesktopSessionSnapshot.fromTabs(
          userId: 'u-w6',
          tabs: [
            const DesktopTab.home(id: 'home'),
            DesktopTab.pdf(
              id: 'pdf-1',
              document: docKeep,
              pdfState: const PdfReadingState(
                page: 3,
                fitMode: PdfFitMode.fitWidth,
                rotationQuarterTurns: 1,
              ),
            ),
            DesktopTab.pdf(
              id: 'pdf-2',
              document: docGone,
              pdfState: const PdfReadingState(page: 8),
            ),
            DesktopTab.pdf(
              id: 'pdf-3',
              document: docGone,
              pdfState: const PdfReadingState(page: 2),
            ),
          ],
          activeTabId: 'pdf-2',
        ),
      );

      VoidCallback? focusHandler;
      Future<void> Function()? closeHandler;

      final controller = DesktopTabController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            userId: 'u-w6',
            isWindows: true,
            sessionStore: store,
            verifyDocuments: (ids) async => [
              Document(
                id: 'doc-keep',
                chapterId: 'ch-1',
                title: 'Keep Updated.pdf',
                createdAt: docKeep.createdAt,
                updatedAt: DateTime.utc(2026, 6, 1),
                position: 0,
              ),
            ],
            onRegisterWindowCloseHandler: (handler) => closeHandler = handler,
            onRegisterWindowFocusHandler: (handler) => focusHandler = handler,
            homeBuilder: (_) => const Text('Home'),
            pdfBuilder: (_, t) => Text('PDF:${t.title}:${t.pdfState?.page}'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(closeHandler, isNotNull);
      expect(focusHandler, isNotNull);
      expect(controller.count, equals(2)); // Home + Keep Updated
      expect(controller.tabs[1].title, equals('Keep Updated.pdf'));
      expect(controller.tabs[1].pdfState!.rotationQuarterTurns, equals(1));
      // Active tab was Gone -> falls back cleanly to Keep Updated.
      expect(controller.activeTab.title, equals('Keep Updated.pdf'));
      // Exactly one summary notice shown for the confirmed unavailable document.
      expect(
        find.byKey(const ValueKey('session-unavailable-notice')),
        findsOneWidget,
      );
      expect(
        find.text('1 document from your last session is no longer available.'),
        findsOneWidget,
      );

      // Dismiss notice cleanly.
      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('session-unavailable-notice')),
        findsNothing,
      );
    });

    test(
        'offline restore keeps all tabs with no notice, then deferred re-check drops only restored unavailable tabs',
        () async {
      final store = DesktopSessionStore();
      final docKeep = _makeDoc('doc-keep', 'Keep.pdf');
      final docGone = _makeDoc('doc-gone', 'Gone.pdf');
      final bus = LibraryRefreshBus();

      await store.save(
        DesktopSessionSnapshot.fromTabs(
          userId: 'u-offline',
          tabs: [
            const DesktopTab.home(id: 'home'),
            DesktopTab.pdf(
              id: 'pdf-1',
              document: docKeep,
              pdfState: const PdfReadingState(
                page: 4,
                rotationQuarterTurns: 2,
              ),
            ),
            DesktopTab.pdf(
              id: 'pdf-2',
              document: docGone,
              pdfState: const PdfReadingState(page: 8),
            ),
          ],
          activeTabId: 'pdf-2',
        ),
      );

      bool isOnline = false;
      int verifyCalls = 0;
      final notices = <int>[];
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final coordinator = DesktopSessionCoordinator(
        userId: 'u-offline',
        controller: controller,
        store: store,
        refreshBus: bus,
        minVerifyInterval: Duration.zero,
        isAuthSessionActive: () => true,
        onDocumentsUnavailable: notices.add,
        verifyDocuments: (ids) async {
          verifyCalls++;
          if (!isOnline) {
            throw TimeoutException('offline');
          }
          return [
            Document(
              id: 'doc-keep',
              chapterId: 'ch-1',
              title: 'Keep Refreshed.pdf',
              createdAt: docKeep.createdAt,
              updatedAt: DateTime.utc(2026, 7, 1),
              position: 0,
            ),
          ];
        },
      );
      addTearDown(bus.dispose);
      addTearDown(coordinator.dispose);

      await coordinator.start();
      await pumpEventQueue();

      // Offline: ALL saved tabs remain open, zero notice shown.
      expect(verifyCalls, equals(1));
      expect(controller.count, equals(3));
      expect(coordinator.unverifiedDocumentCount, equals(2));
      expect(notices, isEmpty);

      // User opens a brand-new tab of doc-gone after startup; deferred
      // verification must NOT auto-close this freshly opened tab.
      final freshTab = controller.openPdf(docGone);
      expect(controller.count, equals(4));

      // Connectivity returns -> focus triggers deferred verification.
      isOnline = true;
      coordinator.onWindowResumedOrFocused();
      await pumpEventQueue();

      expect(verifyCalls, equals(2));
      expect(coordinator.unverifiedDocumentCount, equals(0));
      expect(notices, equals([1]));
      expect(controller.tabById(freshTab.id), isNotNull);
      expect(
        controller.tabs.where((t) => t.document?.id == 'doc-gone').length,
        equals(1),
      );
      expect(controller.tabs[1].title, equals('Keep Refreshed.pdf'));
      expect(controller.tabs[1].pdfState!.rotationQuarterTurns, equals(2));
    });

    test(
        'flushAndAllowClose captures pending silent state, prevents re-entrancy, and closes even when save fails',
        () async {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      final tab = controller.openPdf(_makeDoc('d1', 'Notes.pdf'));
      const pending = PdfReadingState(
        page: 15,
        fitMode: PdfFitMode.fitWidth,
        isManualZoom: true,
        zoom: 2.0,
        scrollY: 1200.0,
        rotationQuarterTurns: 3,
      );
      controller.registerPdfStateSnapshotProvider(tab.id, () => pending);

      final store = DesktopSessionStore();
      int destroyCalls = 0;
      final bus = LibraryRefreshBus();
      final coordinator = DesktopSessionCoordinator(
        userId: 'u-close',
        controller: controller,
        store: store,
        refreshBus: bus,
        allowWindowDestroy: () async => destroyCalls++,
        isAuthSessionActive: () => true,
      );
      addTearDown(coordinator.dispose);
      addTearDown(bus.dispose);

      await coordinator.flushAndAllowClose();
      // Second call must be ignored by re-entrancy guard.
      await coordinator.flushAndAllowClose();

      expect(destroyCalls, equals(1));
      final saved = await store.load('u-close');
      expect(saved, isNotNull);
      expect(saved!.tabs[1].pdfState, equals(pending));

      // Verify failing/throwing save never traps the window on close.
      final failingStore = _ThrowingSaveStore();
      int failedDestroyCalls = 0;
      final loggedErrors = <Object>[];
      final failCoordinator = DesktopSessionCoordinator(
        userId: 'u-fail',
        controller: controller,
        store: failingStore,
        refreshBus: bus,
        allowWindowDestroy: () async => failedDestroyCalls++,
        isAuthSessionActive: () => true,
        logError: (error, _) => loggedErrors.add(error),
      );
      addTearDown(failCoordinator.dispose);

      await failCoordinator.flushAndAllowClose();
      expect(failedDestroyCalls, equals(1));
      expect(loggedErrors.length, equals(1));
    });

    test('clearForSignOut wipes session and prevents dispose from re-writing it',
        () async {
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      controller.openPdf(_makeDoc('d1', 'Private.pdf'));

      final store = DesktopSessionStore();
      final bus = LibraryRefreshBus();
      final coordinator = DesktopSessionCoordinator(
        userId: 'u-signout',
        controller: controller,
        store: store,
        refreshBus: bus,
        isAuthSessionActive: () => true,
      );
      addTearDown(bus.dispose);

      await coordinator.flushNow();
      expect(await store.load('u-signout'), isNotNull);

      await DesktopSessionCoordinator.clearForSignOut(
        'u-signout',
        store: store,
      );
      coordinator.dispose();

      expect(await store.load('u-signout'), isNull);
    });

    testWidgets('Android ignores desktop session hooks and restore',
        (tester) async {
      bool registeredClose = false;
      bool registeredFocus = false;
      final controller = DesktopTabController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            controller: controller,
            userId: 'u-android',
            isWindows: false,
            onRegisterWindowCloseHandler: (_) => registeredClose = true,
            onRegisterWindowFocusHandler: (_) => registeredFocus = true,
            homeBuilder: (_) => const Text('Android Home'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Android Home'), findsOneWidget);
      expect(registeredClose, isFalse);
      expect(registeredFocus, isFalse);
    });
  });

  group('W6 Stages A–C save coalescing & delayed closing feedback', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test(
        'no-op restore skips unchanged saves on flush and clean verification',
        () async {
      final doc = _makeDoc('doc-clean', 'Clean.pdf');
      final initial = DesktopSessionSnapshot.fromTabs(
        userId: 'u-noop',
        tabs: [
          const DesktopTab.home(id: 'home'),
          DesktopTab.pdf(
            id: 'pdf-1',
            document: doc,
            pdfState: const PdfReadingState(page: 2, rotationQuarterTurns: 1),
          ),
        ],
        activeTabId: 'pdf-1',
        savedAt: DateTime.utc(2026, 1, 1, 8, 0),
      );

      final store = _ControlledSaveStore(initialSnapshot: initial);
      final bus = LibraryRefreshBus();
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      addTearDown(bus.dispose);

      int destroyCalls = 0;
      final coordinator = DesktopSessionCoordinator(
        userId: 'u-noop',
        controller: controller,
        store: store,
        refreshBus: bus,
        verifyDocuments: (_) async => [doc],
        allowWindowDestroy: () async => destroyCalls++,
        isAuthSessionActive: () => true,
      );
      addTearDown(coordinator.dispose);

      await coordinator.start();
      await pumpEventQueue();

      expect(store.saveCalls, equals(0));
      expect(coordinator.saveWriteCount, equals(0));

      await coordinator.flushNow(reason: 'onInactive');
      expect(store.saveCalls, equals(0));
      expect(coordinator.skippedSaveCount, equals(1));

      await coordinator.flushAndAllowClose(reason: 'windowClose');
      expect(destroyCalls, equals(1));
      expect(store.saveCalls, equals(0));
      expect(coordinator.saveWriteCount, equals(0));
      expect(coordinator.skippedSaveCount, equals(2));
    });

    test(
        'flushAndAllowClose coalesces behind in-flight save, ignores flushNow while closing, and persists latest state',
        () async {
      final firstWrite = Completer<void>();
      final store = _ControlledSaveStore(
        onSave: (callIndex, _) async {
          if (callIndex == 1) {
            await firstWrite.future;
          }
        },
      );
      final bus = LibraryRefreshBus();
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      addTearDown(bus.dispose);

      final tab = controller.openPdf(_makeDoc('d-c', 'Coalesce.pdf'));
      controller.updatePdfState(tab.id, (s) => s.copyWith(page: 2));

      int destroyCalls = 0;
      final coordinator = DesktopSessionCoordinator(
        userId: 'u-coalesce',
        controller: controller,
        store: store,
        refreshBus: bus,
        saveTimeout: const Duration(seconds: 2),
        allowWindowDestroy: () async => destroyCalls++,
        isAuthSessionActive: () => true,
      );
      addTearDown(coordinator.dispose);

      // Kick off slow in-flight save #1 (page 2).
      final firstFlush = coordinator.flushNow(reason: 'onInactive');
      await pumpEventQueue();
      expect(store.saveCalls, equals(1));
      expect(store.maxConcurrentSaves, equals(1));

      // User scrolls to page 9 and hits Close while save #1 is still running.
      controller.updatePdfState(
        tab.id,
        (s) => s.copyWith(page: 9, scrollY: 420.0),
        notify: false,
      );
      final closeFuture = coordinator.flushAndAllowClose(reason: 'windowClose');
      // Lifecycle event during close must be ignored.
      await coordinator.flushNow(reason: 'onHide');
      await pumpEventQueue();

      // Still only write #1 in flight; window has not closed yet.
      expect(store.saveCalls, equals(1));
      expect(store.maxConcurrentSaves, equals(1));
      expect(destroyCalls, equals(0));

      // Release write #1 -> close performs one final write (#2) with page 9.
      firstWrite.complete();
      await Future.wait([firstFlush, closeFuture]);

      expect(store.maxConcurrentSaves, equals(1));
      expect(store.saveCalls, equals(2));
      expect(destroyCalls, equals(1));
      expect(store.lastSaved?.tabs[1].pdfState?.page, equals(9));
      expect(store.lastSaved?.tabs[1].pdfState?.scrollY, equals(420.0));
    });

    test(
        'stalled in-flight write times out within budget without piling on another write and still closes',
        () async {
      final stalled = Completer<void>();
      addTearDown(() {
        if (!stalled.isCompleted) stalled.complete();
      });
      final store = _ControlledSaveStore(
        onSave: (_, __) => stalled.future,
      );
      final bus = LibraryRefreshBus();
      final controller = DesktopTabController();
      addTearDown(controller.dispose);
      addTearDown(bus.dispose);

      final tab = controller.openPdf(_makeDoc('d-stall', 'Stall.pdf'));
      final errors = <Object>[];
      int destroyCalls = 0;

      final coordinator = DesktopSessionCoordinator(
        userId: 'u-stall',
        controller: controller,
        store: store,
        refreshBus: bus,
        saveTimeout: const Duration(milliseconds: 80),
        closingFeedbackDelay: const Duration(milliseconds: 20),
        allowWindowDestroy: () async => destroyCalls++,
        isAuthSessionActive: () => true,
        logError: (error, _) => errors.add(error),
      );
      addTearDown(coordinator.dispose);

      // Start write #1 which never settles.
      final firstFlush = coordinator.flushNow(reason: 'onInactive');
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await firstFlush;

      expect(store.saveCalls, equals(1));
      expect(errors.length, equals(1));
      expect(errors.single, isA<TimeoutException>());

      // Mutate and close while write #1 is STILL hung -> must NOT issue write #2.
      controller.updatePdfState(tab.id, (s) => s.copyWith(page: 12));
      await coordinator.flushAndAllowClose(reason: 'windowClose');

      expect(store.saveCalls, equals(1));
      expect(store.maxConcurrentSaves, equals(1));
      expect(destroyCalls, equals(1));
    });

    testWidgets(
        'fast close never flashes Saving session notice while slow close shows accessible notice and hides on completion',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));

      // 1. Fast close completes before delay -> overlay never appears.
      final fastController = DesktopTabController();
      addTearDown(fastController.dispose);
      fastController.openPdf(_makeDoc('d-fast', 'Fast.pdf'));
      final fastStore = _ControlledSaveStore();
      final fastBus = LibraryRefreshBus();
      addTearDown(fastBus.dispose);
      int fastDestroyCalls = 0;
      final fastCoordinator = DesktopSessionCoordinator(
        userId: 'u-fast',
        controller: fastController,
        store: fastStore,
        refreshBus: fastBus,
        closingFeedbackDelay: const Duration(milliseconds: 150),
        allowWindowDestroy: () async => fastDestroyCalls++,
        isAuthSessionActive: () => true,
      );
      addTearDown(fastCoordinator.dispose);

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            key: const ValueKey('fast-shell'),
            controller: fastController,
            sessionCoordinator: fastCoordinator,
            isWindows: true,
            homeBuilder: (_) => const Text('Home'),
            pdfBuilder: (_, t) => Text('PDF:${t.title}'),
          ),
        ),
      );
      await tester.pump();

      await fastCoordinator.flushAndAllowClose(reason: 'windowClose');
      await tester.pump();
      expect(fastDestroyCalls, equals(1));
      expect(find.byKey(const ValueKey('session-saving-notice')), findsNothing);

      // 2. Slow close exceeding delay shows accessible notice, then clears on finish.
      final slowWrite = Completer<void>();
      final slowStore = _ControlledSaveStore(
        onSave: (_, __) => slowWrite.future,
      );
      final slowBus = LibraryRefreshBus();
      addTearDown(slowBus.dispose);
      final slowController = DesktopTabController();
      addTearDown(slowController.dispose);
      slowController.openPdf(_makeDoc('d-slow', 'Slow.pdf'));
      int slowDestroyCalls = 0;
      final slowCoordinator = DesktopSessionCoordinator(
        userId: 'u-slow',
        controller: slowController,
        store: slowStore,
        refreshBus: slowBus,
        closingFeedbackDelay: const Duration(milliseconds: 100),
        saveTimeout: const Duration(seconds: 2),
        allowWindowDestroy: () async => slowDestroyCalls++,
        isAuthSessionActive: () => true,
      );
      addTearDown(slowCoordinator.dispose);

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            key: const ValueKey('slow-shell'),
            controller: slowController,
            sessionCoordinator: slowCoordinator,
            isWindows: true,
            homeBuilder: (_) => const Text('Home'),
            pdfBuilder: (_, t) => Text('PDF:${t.title}'),
          ),
        ),
      );
      await tester.pump();

      final closeFuture =
          slowCoordinator.flushAndAllowClose(reason: 'windowClose');
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.byKey(const ValueKey('session-saving-notice')), findsNothing);

      await tester.pump(const Duration(milliseconds: 80));
      expect(
        find.byKey(const ValueKey('session-saving-notice')),
        findsOneWidget,
      );
      expect(find.text('Saving session…'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.liveRegion == true &&
              w.properties.label == 'Saving session',
        ),
        findsOneWidget,
      );

      slowWrite.complete();
      await closeFuture;
      await tester.pump();
      expect(slowDestroyCalls, equals(1));
      expect(find.byKey(const ValueKey('session-saving-notice')), findsNothing);
    });

    testWidgets(
        'unmounting DesktopShell with owned coordinator disposes cleanly without ValueNotifier errors',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final store = _ControlledSaveStore();

      await tester.pumpWidget(
        _wrapApp(
          home: DesktopShell(
            userId: 'u-dispose',
            sessionStore: store,
            isWindows: true,
            homeBuilder: (_) => const Text('Home'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Simulate sign-out removing DesktopShell from the tree.
      await tester.pumpWidget(_wrapApp(home: const Text('Signed Out')));
      await tester.pumpAndSettle();

      expect(find.text('Signed Out'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

class _ControlledSaveStore extends DesktopSessionStore {
  _ControlledSaveStore({
    this.initialSnapshot,
    this.onSave,
  });

  final DesktopSessionSnapshot? initialSnapshot;
  final Future<void> Function(int callIndex, DesktopSessionSnapshot snapshot)?
      onSave;

  int saveCalls = 0;
  int _activeSaves = 0;
  int maxConcurrentSaves = 0;
  DesktopSessionSnapshot? lastSaved;

  @override
  Future<DesktopSessionSnapshot?> load(String userId) async =>
      lastSaved ?? initialSnapshot;

  @override
  Future<void> save(DesktopSessionSnapshot snapshot) async {
    saveCalls++;
    final callIndex = saveCalls;
    _activeSaves++;
    if (_activeSaves > maxConcurrentSaves) {
      maxConcurrentSaves = _activeSaves;
    }
    lastSaved = snapshot;
    try {
      await onSave?.call(callIndex, snapshot);
    } finally {
      _activeSaves--;
    }
  }

  @override
  Future<void> clear(String userId) async {
    lastSaved = null;
  }
}

class _ThrowingSaveStore extends DesktopSessionStore {
  @override
  Future<DesktopSessionSnapshot?> load(String userId) async => null;

  @override
  Future<void> save(DesktopSessionSnapshot snapshot) async {
    throw StateError('disk full');
  }

  @override
  Future<void> clear(String userId) async {}
}

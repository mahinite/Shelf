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

      // Close second (inactive) tab: preserves active first tab and disposes only second.
      await tester.tap(
        find.descendant(
          of: find.byKey(ValueKey('tab-chip-$secondId')),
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
}

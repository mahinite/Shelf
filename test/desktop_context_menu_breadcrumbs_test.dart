import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/core/navigation/shelf_page_route.dart';
import 'package:shelf/core/theme/app_text_styles.dart';
import 'package:shelf/core/theme/app_theme.dart';
import 'package:shelf/core/theme/shelf_colors.dart';
import 'package:shelf/core/widgets/app_scaffold.dart';
import 'package:shelf/core/widgets/desktop_breadcrumbs.dart';
import 'package:shelf/core/widgets/desktop_selectable_item.dart';
import 'package:shelf/core/widgets/rename_delete_sheet.dart';
import 'package:shelf/features/rooms/models/room.dart';
import 'package:shelf/features/rooms/widgets/room_card.dart';

class _TestItem {
  const _TestItem({
    required this.id,
    required this.name,
    this.itemType = 'Room',
    this.hasChildren = true,
    this.canRename = true,
    this.canDownload = false,
    this.canDelete = true,
  });

  final String id;
  final String name;
  final String itemType;
  final bool hasChildren;
  final bool canRename;
  final bool canDownload;
  final bool canDelete;
}

class _ContextMenuHarness extends StatefulWidget {
  const _ContextMenuHarness({
    super.key,
    required this.items,
    this.onOpened,
    this.onRenamed,
    this.onDownloaded,
    this.onDeleted,
  });

  final List<_TestItem> items;
  final ValueChanged<String>? onOpened;
  final void Function(String id, String newName)? onRenamed;
  final ValueChanged<String>? onDownloaded;
  final ValueChanged<String>? onDeleted;

  @override
  State<_ContextMenuHarness> createState() => _ContextMenuHarnessState();
}

class _ContextMenuHarnessState extends State<_ContextMenuHarness> {
  String? _selectedId;

  String? get selectedId => _selectedId;

  void _select(String id) {
    if (_selectedId == id) return;
    setState(() => _selectedId = id);
  }

  void _clear() {
    if (_selectedId == null) return;
    setState(() => _selectedId = null);
  }

  @override
  Widget build(BuildContext context) {
    return DesktopClearSelectionArea(
      isWindows: true,
      onClear: _clear,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          for (final item in widget.items)
            DesktopSelectableItem(
              key: ValueKey(item.id),
              isWindows: true,
              isCard: true,
              selected: _selectedId == item.id,
              semanticLabel: item.name,
              padding: const EdgeInsets.all(16),
              onSelect: () => _select(item.id),
              onOpen: () => widget.onOpened?.call(item.id),
              onSecondaryTapAt: (globalPosition) => showLibraryItemContextMenu(
                context: context,
                globalPosition: globalPosition,
                currentName: item.name,
                itemType: item.itemType,
                hasChildren: item.hasChildren,
                onRename: item.canRename
                    ? (newName) async => widget.onRenamed?.call(item.id, newName)
                    : null,
                onDownload: item.canDownload
                    ? () async => widget.onDownloaded?.call(item.id)
                    : null,
                onDelete: item.canDelete
                    ? () async => widget.onDeleted?.call(item.id)
                    : null,
              ),
              child: Text(item.name),
            ),
        ],
      ),
    );
  }
}

class _StackObserver extends NavigatorObserver {
  final List<Route<dynamic>> stack = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    stack.add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    stack.remove(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    stack.remove(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : stack.indexOf(oldRoute);
    if (index >= 0 && newRoute != null) {
      stack[index] = newRoute;
    }
  }
}

class _StatefulHierarchyPage extends StatefulWidget {
  const _StatefulHierarchyPage({
    super.key,
    required this.title,
    required this.breadcrumbs,
    this.nextLabel,
    this.onNext,
  });

  final String title;
  final List<BreadcrumbItem> breadcrumbs;
  final String? nextLabel;
  final VoidCallback? onNext;

  @override
  State<_StatefulHierarchyPage> createState() => _StatefulHierarchyPageState();
}

class _StatefulHierarchyPageState extends State<_StatefulHierarchyPage> {
  int counter = 0;

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: widget.title,
      showBackButton: widget.breadcrumbs.length > 1,
      isWindows: true,
      breadcrumbs: widget.breadcrumbs,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Screen: ${widget.title}'),
            Text('Counter: $counter'),
            ElevatedButton(
              onPressed: () => setState(() => counter++),
              child: Text('Increment ${widget.title}'),
            ),
            if (widget.nextLabel != null && widget.onNext != null)
              TextButton(
                onPressed: widget.onNext,
                child: Text(widget.nextLabel!),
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

Future<void> _rightClickAt(WidgetTester tester, Offset position) async {
  final mouse = await tester.createGesture(
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await mouse.down(position);
  await mouse.up();
  await mouse.removePointer();
  await tester.pumpAndSettle();
}

Widget _wrapApp({
  required Widget home,
  ThemeData? theme,
  List<NavigatorObserver>? observers,
}) {
  return MaterialApp(
    theme: theme ?? AppTheme.theme,
    navigatorObservers: observers ?? const [],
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

  group('Windows context menus', () {
    testWidgets(
        'right-click selects item without navigating, anchors menu near pointer, and dismiss keeps selection',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final opened = <String>[];
      final renamed = <String>[];
      final deleted = <String>[];
      final key = GlobalKey<_ContextMenuHarnessState>();

      await tester.pumpWidget(
        _wrapApp(
          home: Scaffold(
            body: _ContextMenuHarness(
              key: key,
              items: const [
                _TestItem(id: 'r1', name: 'Physics'),
                _TestItem(id: 'r2', name: 'Chemistry'),
              ],
              onOpened: opened.add,
              onRenamed: (id, name) => renamed.add('$id:$name'),
              onDeleted: deleted.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Right-click Physics: selects Physics without opening it.
      final physicsPos = tester.getCenter(find.text('Physics'));
      await _rightClickAt(tester, physicsPos);
      expect(key.currentState!.selectedId, equals('r1'));
      expect(opened, isEmpty);
      expect(find.text('Rename Room'), findsOneWidget);
      expect(find.text('Delete Room'), findsOneWidget);

      // Menu appears near pointer and inside the window.
      final menuRect = tester.getRect(find.text('Rename Room'));
      expect((menuRect.left - physicsPos.dx).abs(), lessThan(120));
      expect((menuRect.top - physicsPos.dy).abs(), lessThan(120));
      expect(menuRect.right, lessThanOrEqualTo(1100));
      expect(menuRect.bottom, lessThanOrEqualTo(760));

      // Escape dismisses menu with no mutation and leaves Physics selected.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Rename Room'), findsNothing);
      expect(key.currentState!.selectedId, equals('r1'));
      expect(renamed, isEmpty);
      expect(deleted, isEmpty);

      // Right-click Chemistry: replaces selection on Physics.
      await _rightClickAt(tester, tester.getCenter(find.text('Chemistry')));
      expect(key.currentState!.selectedId, equals('r2'));
      expect(opened, isEmpty);
      expect(find.text('Rename Room'), findsOneWidget);

      // Clicking outside dismisses menu with no mutation and leaves Chemistry selected.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Rename Room'), findsNothing);
      expect(key.currentState!.selectedId, equals('r2'));
      expect(renamed, isEmpty);
      expect(deleted, isEmpty);
    });

    testWidgets('available actions respect callbacks and skip empty menus',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final downloaded = <String>[];

      await tester.pumpWidget(
        _wrapApp(
          home: Scaffold(
            body: _ContextMenuHarness(
              items: const [
                _TestItem(
                  id: 's1',
                  name: 'Organic Chemistry',
                  itemType: 'Subject',
                  canRename: true,
                  canDelete: false,
                ),
                _TestItem(
                  id: 'd1',
                  name: 'Lecture 01.pdf',
                  itemType: 'Document',
                  hasChildren: false,
                  canRename: true,
                  canDownload: true,
                  canDelete: false,
                ),
                _TestItem(
                  id: 'r-readonly',
                  name: 'Shared Room',
                  itemType: 'Room',
                  canRename: false,
                  canDownload: false,
                  canDelete: false,
                ),
              ],
              onDownloaded: downloaded.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Subject with rename-only hides Delete.
      await _rightClickAt(
        tester,
        tester.getCenter(find.text('Organic Chemistry')),
      );
      expect(find.text('Rename Subject'), findsOneWidget);
      expect(find.text('Delete Subject'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Document includes Rename + Download and invokes Download once.
      await _rightClickAt(
        tester,
        tester.getCenter(find.text('Lecture 01.pdf')),
      );
      expect(find.text('Rename Document'), findsOneWidget);
      expect(find.text('Download Document'), findsOneWidget);
      expect(find.text('Delete Document'), findsNothing);
      await tester.tap(find.text('Download Document'));
      await tester.pumpAndSettle();
      expect(downloaded, equals(['d1']));

      // Read-only Room with no permitted callbacks opens no popup menu.
      await _rightClickAt(tester, tester.getCenter(find.text('Shared Room')));
      expect(find.byType(PopupMenuItem<LibraryItemAction>), findsNothing);
    });

    testWidgets(
        'rename opens shared dialog after menu closes; delete requires confirmation once',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final renamed = <String>[];
      final deleted = <String>[];

      await tester.pumpWidget(
        _wrapApp(
          home: Scaffold(
            body: _ContextMenuHarness(
              items: const [
                _TestItem(
                  id: 'r1',
                  name: 'Physics',
                  itemType: 'Room',
                  hasChildren: true,
                ),
              ],
              onRenamed: (id, name) => renamed.add('$id:$name'),
              onDeleted: deleted.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Rename via popup -> dialog -> Save.
      await _rightClickAt(tester, tester.getCenter(find.text('Physics')));
      await tester.tap(find.text('Rename Room'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Applied Physics');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(renamed, equals(['r1:Applied Physics']));

      // Delete via popup -> confirmation dialog with cascade warning -> Cancel.
      await _rightClickAt(tester, tester.getCenter(find.text('Physics')));
      await tester.tap(find.text('Delete Room'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Delete Room?'), findsOneWidget);
      expect(
        find.textContaining('This will also delete all Room contents'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(deleted, isEmpty);

      // Delete confirmed calls callback exactly once.
      await _rightClickAt(tester, tester.getCenter(find.text('Physics')));
      await tester.tap(find.text('Delete Room'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(deleted, equals(['r1']));
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('Android retains existing bottom sheet via showRenameDeleteSheet',
        (tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));
      var deleted = 0;

      await tester.pumpWidget(
        _wrapApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showRenameDeleteSheet(
                    context: context,
                    currentName: 'Lecture 01.pdf',
                    itemType: 'Document',
                    hasChildren: false,
                    onRename: (_) async {},
                    onDownload: () async {},
                    onDelete: () async => deleted++,
                  ),
                  child: const Text('Open sheet'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open sheet'));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(RenameDeleteSheet), findsOneWidget);
      expect(find.byType(PopupMenuItem<LibraryItemAction>), findsNothing);
      expect(find.text('Rename Document'), findsOneWidget);
      expect(find.text('Download Document'), findsOneWidget);
      expect(find.text('Delete Document'), findsOneWidget);

      await tester.tap(find.text('Delete Document'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('This cannot be undone.'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(deleted, equals(1));
    });

    testWidgets(
        'Windows RoomCard hold-click does not trigger long-press; Android RoomCard still does',
        (tester) async {
      final room = Room(
        id: 'room-1',
        name: 'Exam Prep',
        createdBy: 'user-1',
        createdAt: DateTime.utc(2026, 1, 1),
        subjectCount: 2,
      );
      var winLongPress = 0;
      var winRightClick = 0;
      var winOpened = 0;
      var androidLongPress = 0;

      // Windows: hold-click does not fire onLongPress or open popup; right-click does.
      await _setSurfaceSize(tester, const Size(1100, 760));
      await tester.pumpWidget(
        _wrapApp(
          home: Scaffold(
            body: Column(
              children: [
                RoomCard(
                  room: room,
                  isWindows: true,
                  onTap: () => winOpened++,
                  onLongPress: () => winLongPress++,
                  onSecondaryTapAt: (_) => winRightClick++,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final winCenter = tester.getCenter(find.text('Exam Prep'));
      final holdMouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await holdMouse.down(winCenter);
      await tester.pump(const Duration(milliseconds: 650));
      await holdMouse.up();
      await holdMouse.removePointer();
      await tester.pump(const Duration(milliseconds: 350));

      expect(winLongPress, equals(0));
      expect(winRightClick, equals(0));
      expect(winOpened, equals(0));

      await _rightClickAt(tester, winCenter);
      expect(winRightClick, equals(1));
      expect(winLongPress, equals(0));
      expect(winOpened, equals(0));

      // Android: long-press callback still fires as before.
      await _setSurfaceSize(tester, const Size(412, 915));
      await tester.pumpWidget(
        _wrapApp(
          home: Scaffold(
            body: RoomCard(
              room: room,
              isWindows: false,
              onTap: () {},
              onLongPress: () => androidLongPress++,
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.longPress(find.text('Exam Prep'));
      await tester.pumpAndSettle();
      expect(androidLongPress, equals(1));
    });
  });

  group('Windows breadcrumbs', () {
    testWidgets(
        'reflect hierarchy, navigate back to existing routes without duplicating, and preserve state',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      final observer = _StackObserver();
      final homeKey = GlobalKey<_StatefulHierarchyPageState>();
      final roomKey = GlobalKey<_StatefulHierarchyPageState>();
      final subjectKey = GlobalKey<_StatefulHierarchyPageState>();

      await tester.pumpWidget(
        _wrapApp(
          observers: [observer],
          home: Builder(
            builder: (homeContext) => _StatefulHierarchyPage(
              key: homeKey,
              title: 'Shelf',
              breadcrumbs: const [BreadcrumbItem(label: 'Home')],
              nextLabel: 'Open Room',
              onNext: () => Navigator.of(homeContext).push(
                buildShelfPageRoute<void>(
                  useAndroidTransition: false,
                  settings: RouteSettings(name: ShelfRoutes.room('r1')),
                  builder: (roomContext) => _StatefulHierarchyPage(
                    key: roomKey,
                    title: 'Physics',
                    breadcrumbs: [
                      BreadcrumbItem(
                        label: 'Home',
                        onTap: () => ShelfRoutes.popToHome(roomContext),
                      ),
                      const BreadcrumbItem(label: 'Physics'),
                    ],
                    nextLabel: 'Open Subject',
                    onNext: () => Navigator.of(roomContext).push(
                      buildShelfPageRoute<void>(
                        useAndroidTransition: false,
                        settings: RouteSettings(name: ShelfRoutes.subject('s1')),
                        builder: (subjectContext) => _StatefulHierarchyPage(
                          key: subjectKey,
                          title: 'Mechanics',
                          breadcrumbs: [
                            BreadcrumbItem(
                              label: 'Home',
                              onTap: () => ShelfRoutes.popToHome(subjectContext),
                            ),
                            BreadcrumbItem(
                              label: 'Physics',
                              onTap: () => ShelfRoutes.popToNamed(
                                subjectContext,
                                ShelfRoutes.room('r1'),
                              ),
                            ),
                            const BreadcrumbItem(label: 'Mechanics'),
                          ],
                          nextLabel: 'Open Chapter',
                          onNext: () => Navigator.of(subjectContext).push(
                            buildShelfPageRoute<void>(
                              useAndroidTransition: false,
                              settings: RouteSettings(
                                name: ShelfRoutes.chapter('c1'),
                              ),
                              builder: (chapterContext) => _StatefulHierarchyPage(
                                title: 'Kinematics',
                                breadcrumbs: [
                                  BreadcrumbItem(
                                    label: 'Home',
                                    onTap: () =>
                                        ShelfRoutes.popToHome(chapterContext),
                                  ),
                                  BreadcrumbItem(
                                    label: 'Physics',
                                    onTap: () => ShelfRoutes.popToNamed(
                                      chapterContext,
                                      ShelfRoutes.room('r1'),
                                    ),
                                  ),
                                  BreadcrumbItem(
                                    label: 'Mechanics',
                                    onTap: () => ShelfRoutes.popToNamed(
                                      chapterContext,
                                      ShelfRoutes.subject('s1'),
                                    ),
                                  ),
                                  const BreadcrumbItem(label: 'Kinematics'),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Home displays single non-interactive Home breadcrumb.
      expect(find.byType(DesktopBreadcrumbs), findsOneWidget);
      final homeCrumb = find.descendant(
        of: find.byType(DesktopBreadcrumbs),
        matching: find.text('Home'),
      );
      expect(homeCrumb, findsOneWidget);
      expect(
        find.ancestor(of: homeCrumb, matching: find.byType(InkWell)),
        findsNothing,
      );

      // Increment Home counter to verify state is preserved on return.
      await tester.tap(find.text('Increment Shelf'));
      await tester.pump();
      expect(homeKey.currentState!.counter, equals(1));

      // Navigate Home -> Room -> Subject -> Chapter.
      await tester.tap(find.text('Open Room'));
      await tester.pumpAndSettle();
      final roomRoute = observer.stack.last;
      await tester.tap(find.text('Increment Physics'));
      await tester.pump();
      expect(roomKey.currentState!.counter, equals(1));

      await tester.tap(find.text('Open Subject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Chapter'));
      await tester.pumpAndSettle();
      expect(observer.stack.length, equals(4));

      // Chapter displays full 4-level breadcrumb; current item is non-interactive.
      final crumbs = find.byType(DesktopBreadcrumbs);
      expect(
        find.descendant(of: crumbs, matching: find.text('Home')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: crumbs, matching: find.text('Physics')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: crumbs, matching: find.text('Mechanics')),
        findsOneWidget,
      );
      final chapterCrumb = find.descendant(
        of: crumbs,
        matching: find.text('Kinematics'),
      );
      expect(chapterCrumb, findsOneWidget);
      expect(
        find.ancestor(of: chapterCrumb, matching: find.byType(InkWell)),
        findsNothing,
      );

      // Clicking ancestor Physics pops back to the existing Room route (no duplicate).
      await tester.tap(
        find.descendant(of: crumbs, matching: find.text('Physics')),
      );
      await tester.pumpAndSettle();
      expect(observer.stack.length, equals(2));
      expect(observer.stack.last, same(roomRoute));
      expect(roomKey.currentState!.counter, equals(1));

      // Clicking Home pops back to the existing Home route with preserved state.
      await tester.tap(
        find.descendant(
          of: find.byType(DesktopBreadcrumbs),
          matching: find.text('Home'),
        ),
      );
      await tester.pumpAndSettle();
      expect(observer.stack.length, equals(1));
      expect(homeKey.currentState!.counter, equals(1));
    });

    testWidgets('omits breadcrumbs on Android and non-library Windows screens',
        (tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));
      await tester.pumpWidget(
        _wrapApp(
          home: const AppScaffold(
            title: 'Physics',
            showBackButton: true,
            isWindows: false,
            breadcrumbs: [
              BreadcrumbItem(label: 'Home'),
              BreadcrumbItem(label: 'Physics'),
            ],
            body: Text('Android Room'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DesktopBreadcrumbs), findsNothing);

      await _setSurfaceSize(tester, const Size(1100, 760));
      await tester.pumpWidget(
        _wrapApp(
          home: const AppScaffold(
            title: 'Settings',
            showBackButton: true,
            showSettingsAction: false,
            isWindows: true,
            body: Text('Settings Screen'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DesktopBreadcrumbs), findsNothing);
    });

    testWidgets('long breadcrumb names do not overflow narrow windows (light & dark)',
        (tester) async {
      await _setSurfaceSize(tester, const Size(420, 640));

      for (final entry in <String, ThemeData>{
        'light': AppTheme.theme,
        'dark': AppTheme.darkTheme,
      }.entries) {
        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey(entry.key),
            child: _wrapApp(
              theme: entry.value,
              home: AppScaffold(
                title: 'Very Long Chapter',
                showBackButton: true,
                isWindows: true,
                breadcrumbs: [
                  BreadcrumbItem(label: 'Home', onTap: () {}),
                  BreadcrumbItem(
                    label:
                        'An Exceptionally Long Study Room Name For Narrow Windows',
                    onTap: () {},
                  ),
                  BreadcrumbItem(
                    label:
                        'A Very Long Subject Title That Should Truncate Gracefully',
                    onTap: () {},
                  ),
                  const BreadcrumbItem(
                    label:
                        'Chapter 01: Extremely Detailed Introduction To Thermodynamics',
                  ),
                ],
                body: const SizedBox.shrink(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: entry.key);
      }
    });

    testWidgets('breadcrumbs align with centered 1000px content on wide Windows',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1440, 900));

      await tester.pumpWidget(
        _wrapApp(
          home: AppScaffold(
            title: 'Physics',
            showBackButton: true,
            isWindows: true,
            breadcrumbs: [
              BreadcrumbItem(label: 'Home', onTap: () {}),
              const BreadcrumbItem(label: 'Physics'),
            ],
            body: const SizedBox.shrink(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rowRect = tester.getRect(
        find.descendant(
          of: find.byType(DesktopBreadcrumbs),
          matching: find.byType(Row),
        ),
      );
      expect(rowRect.left, equals(220.0));
      expect(rowRect.width, equals(1000.0));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'uses refined 15px Inter typography without changing global metadata size',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));

      for (final entry in <String, ({ThemeData theme, ShelfColors colors})>{
        'light': (theme: AppTheme.theme, colors: ShelfColors.light),
        'dark': (theme: AppTheme.darkTheme, colors: ShelfColors.dark),
      }.entries) {
        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey(entry.key),
            child: _wrapApp(
              theme: entry.value.theme,
              home: AppScaffold(
                title: 'Mechanics',
                showBackButton: true,
                isWindows: true,
                breadcrumbs: [
                  BreadcrumbItem(label: 'Home', onTap: () {}),
                  const BreadcrumbItem(label: 'Mechanics'),
                ],
                body: const SizedBox.shrink(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final crumbs = find.byType(DesktopBreadcrumbs);
        final ancestorStyle = tester
            .widget<Text>(
              find.descendant(of: crumbs, matching: find.text('Home')),
            )
            .style!;
        final currentStyle = tester
            .widget<Text>(
              find.descendant(of: crumbs, matching: find.text('Mechanics')),
            )
            .style!;

        expect(ancestorStyle.fontSize, equals(15.0), reason: entry.key);
        expect(currentStyle.fontSize, equals(15.0), reason: entry.key);
        expect(ancestorStyle.fontFamily, equals('Inter'), reason: entry.key);
        expect(currentStyle.fontFamily, equals('Inter'), reason: entry.key);
        expect(
          ancestorStyle.color,
          equals(entry.value.colors.textSecondary),
          reason: entry.key,
        );
        expect(
          currentStyle.color,
          equals(entry.value.colors.textPrimary),
          reason: entry.key,
        );
        expect(currentStyle.fontWeight, equals(FontWeight.w600), reason: entry.key);
        expect(
          AppTextStyles.instance.metadata(entry.value.colors).fontSize,
          equals(13.0),
          reason: '${entry.key} global metadata stays 13px',
        );
        expect(tester.takeException(), isNull, reason: entry.key);
      }
    });
  });
}

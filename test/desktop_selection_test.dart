import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/core/theme/app_text_styles.dart';
import 'package:shelf/core/theme/app_theme.dart';
import 'package:shelf/core/theme/shelf_colors.dart';
import 'package:shelf/core/widgets/desktop_selectable_item.dart';
import 'package:shelf/features/documents/models/document.dart';
import 'package:shelf/features/documents/widgets/document_list_item.dart';
import 'package:shelf/features/rooms/models/room.dart';
import 'package:shelf/features/rooms/widgets/room_card.dart';
import 'package:shelf/features/subjects/models/subject.dart';
import 'package:shelf/features/subjects/widgets/subject_list_item.dart';

class _TestItem {
  const _TestItem(this.id, this.name);

  final String id;
  final String name;
}

class _SelectableListHarness extends StatefulWidget {
  const _SelectableListHarness({
    super.key,
    required this.items,
    required this.onOpened,
    this.onSelected,
    this.onSecondary,
    this.onFabTap,
    this.enableClearArea = false,
  });

  final List<_TestItem> items;
  final ValueChanged<String> onOpened;
  final ValueChanged<String>? onSelected;
  final ValueChanged<String>? onSecondary;
  final VoidCallback? onFabTap;
  final bool enableClearArea;

  @override
  State<_SelectableListHarness> createState() => _SelectableListHarnessState();
}

class _SelectableListHarnessState extends State<_SelectableListHarness> {
  String? _selectedId;

  String? get selectedId => _selectedId;

  void _select(String id) {
    if (_selectedId == id) return;
    setState(() => _selectedId = id);
    widget.onSelected?.call(id);
  }

  void _clear() {
    if (_selectedId == null) return;
    setState(() => _selectedId = null);
  }

  @override
  void didUpdateWidget(covariant _SelectableListHarness oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedId != null &&
        !widget.items.any((item) => item.id == _selectedId)) {
      _selectedId = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget list = ListView(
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
            onOpen: () => widget.onOpened(item.id),
            onSecondaryTap: widget.onSecondary == null
                ? null
                : () => widget.onSecondary!(item.id),
            child: Text(item.name),
          ),
      ],
    );

    if (widget.enableClearArea) {
      list = DesktopClearSelectionArea(
        isWindows: true,
        onClear: _clear,
        child: list,
      );
    }

    if (widget.onFabTap == null) {
      return list;
    }

    return Stack(
      children: [
        list,
        Positioned(
          right: 20,
          bottom: 20,
          child: FloatingActionButton(
            onPressed: widget.onFabTap,
            child: const Icon(Icons.add),
          ),
        ),
      ],
    );
  }
}

Widget _wrapApp({
  required Widget child,
  ThemeData? theme,
}) {
  return MaterialApp(
    theme: theme ?? AppTheme.theme,
    home: Scaffold(body: child),
  );
}

Container _itemContainerOf(WidgetTester tester, String label) {
  final containers = tester.widgetList<Container>(
    find.descendant(
      of: find.ancestor(
        of: find.text(label),
        matching: find.byType(DesktopSelectableItem),
      ),
      matching: find.byType(Container),
    ),
  );
  return containers.first;
}

BoxDecoration _decorationOf(WidgetTester tester, String label) {
  return _itemContainerOf(tester, label).decoration! as BoxDecoration;
}

BoxDecoration? _focusDecorationOf(WidgetTester tester, String label) {
  return _itemContainerOf(tester, label).foregroundDecoration as BoxDecoration?;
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

  group('DesktopSelectableItem immediate selection & navigation', () {
    testWidgets(
        'visual selection appears immediately before kDoubleTapTimeout expires',
        (tester) async {
      final opened = <String>[];
      final selectedCalls = <String>[];
      final key = GlobalKey<_SelectableListHarnessState>();

      await tester.pumpWidget(
        _wrapApp(
          child: _SelectableListHarness(
            key: key,
            items: const [
              _TestItem('r1', 'Physics'),
              _TestItem('r2', 'Chemistry'),
            ],
            onOpened: opened.add,
            onSelected: selectedCalls.add,
          ),
        ),
      );
      await tester.pump();

      final selectedColor = Color.alphaBlend(
        ShelfColors.light.surfaceSubtle,
        ShelfColors.light.surface,
      );
      final selectedHoveredColor = Color.alphaBlend(
        ShelfColors.light.textPrimary.withValues(alpha: 0.04),
        selectedColor,
      );

      final mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await mouse.down(tester.getCenter(find.text('Physics')));
      await tester.pump();

      // Immediate visual feedback on press (0ms elapsed; mouse also hovers).
      expect(
        _decorationOf(tester, 'Physics').color,
        equals(selectedHoveredColor),
      );
      expect(opened, isEmpty);

      // Commit on release well before kDoubleTapTimeout (300ms).
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 50));

      expect(key.currentState!.selectedId, equals('r1'));
      expect(selectedCalls, equals(['r1']));
      expect(opened, isEmpty);
      expect(
        _decorationOf(tester, 'Physics').color,
        equals(selectedHoveredColor),
      );

      // Clicking B immediately replaces selection on A (no 300ms wait).
      // Move and remove the first pointer so Physics exits hover and the second
      // click uses a fresh pointer ID while Physics's double-tap timer is active.
      await mouse.moveTo(const Offset(1000, 1000));
      await tester.pump();
      await mouse.removePointer();
      await tester.pump();

      final mouseB = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await mouseB.down(tester.getCenter(find.text('Chemistry')));
      await mouseB.up();
      await tester.pump(const Duration(milliseconds: 50));

      expect(key.currentState!.selectedId, equals('r2'));
      expect(selectedCalls, equals(['r1', 'r2']));
      expect(opened, isEmpty);
      expect(
        _decorationOf(tester, 'Physics').color,
        equals(ShelfColors.light.surface),
      );
      expect(
        _decorationOf(tester, 'Chemistry').color,
        equals(selectedHoveredColor),
      );

      // Wait out the double-tap window: no duplicate selection or open.
      await tester.pump(const Duration(milliseconds: 350));
      expect(selectedCalls, equals(['r1', 'r2']));
      expect(opened, isEmpty);
    });

    testWidgets('drag past slop, cancel, and middle-click do not select',
        (tester) async {
      final opened = <String>[];
      final selectedCalls = <String>[];
      final key = GlobalKey<_SelectableListHarnessState>();

      await tester.pumpWidget(
        _wrapApp(
          child: _SelectableListHarness(
            key: key,
            items: const [_TestItem('r1', 'Physics')],
            onOpened: opened.add,
            onSelected: selectedCalls.add,
          ),
        ),
      );
      await tester.pump();

      final center = tester.getCenter(find.text('Physics'));

      // Drag past kTouchSlop cancels selection preview.
      final dragMouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await dragMouse.down(center);
      await tester.pump();
      await dragMouse.moveBy(const Offset(0, 40));
      await tester.pump();
      expect(
        _decorationOf(tester, 'Physics').color,
        equals(ShelfColors.light.surface),
      );
      await dragMouse.up();
      await tester.pump();
      expect(key.currentState!.selectedId, isNull);
      expect(selectedCalls, isEmpty);

      // Pointer cancel clears preview without selecting (mouse still hovers).
      final hoveredSurface = Color.alphaBlend(
        ShelfColors.light.textPrimary.withValues(alpha: 0.04),
        ShelfColors.light.surface,
      );
      final cancelMouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await cancelMouse.down(center);
      await tester.pump();
      await cancelMouse.cancel();
      await tester.pump();
      expect(key.currentState!.selectedId, isNull);
      expect(
        _decorationOf(tester, 'Physics').color,
        equals(hoveredSurface),
      );

      // Middle-click does not select or open.
      final middleMouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await middleMouse.down(center);
      await middleMouse.up();
      await tester.pump();
      expect(key.currentState!.selectedId, isNull);
      expect(selectedCalls, isEmpty);
      expect(opened, isEmpty);

      // Drain DoubleTapGestureRecognizer timers created on drag/cancel downs.
      await tester.pump(const Duration(milliseconds: 350));
      expect(key.currentState!.selectedId, isNull);
      expect(selectedCalls, isEmpty);
      expect(opened, isEmpty);
    });

    testWidgets(
        'double-clicking B after selecting A opens B once and leaves B selected',
        (tester) async {
      final opened = <String>[];
      final selectedCalls = <String>[];
      final key = GlobalKey<_SelectableListHarnessState>();

      await tester.pumpWidget(
        _wrapApp(
          child: _SelectableListHarness(
            key: key,
            items: const [
              _TestItem('r1', 'Alpha'),
              _TestItem('r2', 'Beta'),
            ],
            onOpened: opened.add,
            onSelected: selectedCalls.add,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Alpha'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(key.currentState!.selectedId, equals('r1'));

      // Wait out Alpha's double-tap window before double-clicking Beta.
      await tester.pump(const Duration(milliseconds: 350));

      await tester.tap(find.text('Beta'));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();

      expect(opened, equals(['r2']));
      expect(key.currentState!.selectedId, equals('r2'));
      expect(selectedCalls, equals(['r1', 'r2']));
      expect(
        _decorationOf(tester, 'Alpha').color,
        equals(ShelfColors.light.surface),
      );
      expect(
        _decorationOf(tester, 'Beta').color,
        equals(
          Color.alphaBlend(
            ShelfColors.light.surfaceSubtle,
            ShelfColors.light.surface,
          ),
        ),
      );
    });

    testWidgets(
        'Enter selects and opens the focused item while clearing previous selection',
        (tester) async {
      final opened = <String>[];
      final key = GlobalKey<_SelectableListHarnessState>();

      await tester.pumpWidget(
        _wrapApp(
          child: _SelectableListHarness(
            key: key,
            items: const [
              _TestItem('r1', 'Biology'),
              _TestItem('r2', 'History'),
            ],
            onOpened: opened.add,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Biology'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(key.currentState!.selectedId, equals('r1'));
      expect(
        (_focusDecorationOf(tester, 'Biology')?.border as Border?)?.top.color,
        equals(ShelfColors.light.accent),
      );

      // Tab moves focus to History without opening or altering selection yet.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(opened, isEmpty);
      expect(key.currentState!.selectedId, equals('r1'));
      expect(
        (_focusDecorationOf(tester, 'History')?.border as Border?)?.top.color,
        equals(ShelfColors.light.accent),
      );

      // Enter selects History (clearing Biology) and opens History once.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(opened, equals(['r2']));
      expect(key.currentState!.selectedId, equals('r2'));
    });

    testWidgets(
        'empty-space click clears selection, while item click and FAB do not',
        (tester) async {
      var fabTaps = 0;
      final opened = <String>[];
      final key = GlobalKey<_SelectableListHarnessState>();

      await tester.pumpWidget(
        _wrapApp(
          child: _SelectableListHarness(
            key: key,
            enableClearArea: true,
            onFabTap: () => fabTaps++,
            items: const [
              _TestItem('r1', 'Physics'),
              _TestItem('r2', 'Chemistry'),
            ],
            onOpened: opened.add,
          ),
        ),
      );
      await tester.pump();

      // Item click keeps selection even after gesture arena resolves.
      await tester.tap(find.text('Physics'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(key.currentState!.selectedId, equals('r1'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(key.currentState!.selectedId, equals('r1'));

      // Interactive FAB sibling does not clear selection.
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pump(const Duration(milliseconds: 350));
      expect(fabTaps, equals(1));
      expect(key.currentState!.selectedId, equals('r1'));

      // Empty space below the list clears selection.
      await tester.tapAt(const Offset(200, 500));
      await tester.pump(const Duration(milliseconds: 350));
      expect(key.currentState!.selectedId, isNull);
      expect(opened, isEmpty);
    });

    testWidgets('hover updates surface subtly in light and dark themes',
        (tester) async {
      for (final entry in <String, ({ThemeData theme, ShelfColors colors})>{
        'light': (theme: AppTheme.theme, colors: ShelfColors.light),
        'dark': (theme: AppTheme.darkTheme, colors: ShelfColors.dark),
      }.entries) {
        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey(entry.key),
            child: _wrapApp(
              theme: entry.value.theme,
              child: DesktopSelectableItem(
                isWindows: true,
                isCard: true,
                onOpen: () {},
                padding: const EdgeInsets.all(16),
                child: const Text('Hover Room'),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(
          _decorationOf(tester, 'Hover Room').color,
          equals(entry.value.colors.surface),
          reason: '${entry.key} resting surface',
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await tester.pump();
        await mouse.moveTo(tester.getCenter(find.text('Hover Room')));
        await tester.pump();

        final expectedHover = Color.alphaBlend(
          entry.value.colors.textPrimary.withValues(alpha: 0.04),
          entry.value.colors.surface,
        );
        expect(
          _decorationOf(tester, 'Hover Room').color,
          equals(expectedHover),
          reason: '${entry.key} hover surface',
        );

        await mouse.moveTo(const Offset(1000, 1000));
        await tester.pump();
        await mouse.removePointer();
        expect(
          _decorationOf(tester, 'Hover Room').color,
          equals(entry.value.colors.surface),
          reason: '${entry.key} exits hover cleanly',
        );
      }
    });

    testWidgets(
        'theme switch updates DesktopSelectableItem card surface with no stale white animation',
        (tester) async {
      final mode = ValueNotifier<ThemeMode>(ThemeMode.light);
      addTearDown(mode.dispose);

      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: mode,
          builder: (context, themeMode, _) {
            return MaterialApp(
              theme: AppTheme.theme,
              darkTheme: AppTheme.darkTheme,
              themeMode: themeMode,
              themeAnimationDuration: Duration.zero,
              home: Scaffold(
                body: DesktopSelectableItem(
                  isWindows: true,
                  isCard: true,
                  onOpen: () {},
                  padding: const EdgeInsets.all(16),
                  child: const Text('Theme Card'),
                ),
              ),
            );
          },
        ),
      );
      await tester.pump();
      expect(
        _decorationOf(tester, 'Theme Card').color,
        equals(ShelfColors.light.surface),
      );

      // No AnimatedContainer inside DesktopSelectableItem: color updates on the
      // very first frame when ThemeData switches to dark.
      mode.value = ThemeMode.dark;
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(DesktopSelectableItem),
          matching: find.byType(AnimatedContainer),
        ),
        findsNothing,
      );
      expect(
        _decorationOf(tester, 'Theme Card').color,
        equals(ShelfColors.dark.surface),
      );

      mode.value = ThemeMode.light;
      await tester.pump();
      expect(
        _decorationOf(tester, 'Theme Card').color,
        equals(ShelfColors.light.surface),
      );
    });

    testWidgets(
        'selection follows stable IDs across reorders and clears when removed',
        (tester) async {
      final key = GlobalKey<_SelectableListHarnessState>();
      final opened = <String>[];

      Widget buildHarness(List<_TestItem> items) => _wrapApp(
            child: _SelectableListHarness(
              key: key,
              items: items,
              onOpened: opened.add,
            ),
          );

      await tester.pumpWidget(
        buildHarness(const [
          _TestItem('r1', 'Alpha'),
          _TestItem('r2', 'Beta'),
        ]),
      );
      await tester.pump();

      await tester.tap(find.text('Beta'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(key.currentState!.selectedId, equals('r2'));

      await tester.pumpWidget(
        buildHarness(const [
          _TestItem('r3', 'Gamma'),
          _TestItem('r2', 'Beta Renamed'),
          _TestItem('r1', 'Alpha'),
        ]),
      );
      await tester.pump();
      expect(key.currentState!.selectedId, equals('r2'));
      expect(
        _decorationOf(tester, 'Beta Renamed').color,
        equals(
          Color.alphaBlend(
            ShelfColors.light.surfaceSubtle,
            ShelfColors.light.surface,
          ),
        ),
      );
      expect(
        _decorationOf(tester, 'Gamma').color,
        equals(ShelfColors.light.surface),
      );

      await tester.pumpWidget(
        buildHarness(const [
          _TestItem('r3', 'Gamma'),
          _TestItem('r1', 'Alpha'),
        ]),
      );
      await tester.pump();
      expect(key.currentState!.selectedId, isNull);
    });

    testWidgets(
        'right-click selects and fires callback; primary hold-click does not open actions',
        (tester) async {
      final opened = <String>[];
      final secondary = <String>[];
      final key = GlobalKey<_SelectableListHarnessState>();

      await tester.pumpWidget(
        _wrapApp(
          child: _SelectableListHarness(
            key: key,
            items: const [_TestItem('r1', 'Chemistry')],
            onOpened: opened.add,
            onSecondary: secondary.add,
          ),
        ),
      );
      await tester.pump();

      final center = tester.getCenter(find.text('Chemistry'));

      // Holding primary mouse button does not trigger secondary actions or open.
      final holdMouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await holdMouse.down(center);
      await tester.pump(const Duration(milliseconds: 650));
      await holdMouse.up();
      await holdMouse.removePointer();
      await tester.pump(const Duration(milliseconds: 350));

      expect(secondary, isEmpty);
      expect(opened, isEmpty);
      expect(key.currentState!.selectedId, equals('r1'));

      // W2.3: right-click selects the targeted item immediately without opening.
      final rightMouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await rightMouse.down(center);
      await rightMouse.up();
      await rightMouse.removePointer();
      await tester.pump();

      expect(secondary, equals(['r1']));
      expect(key.currentState!.selectedId, equals('r1'));
      expect(opened, isEmpty);
    });
  });

  group('Library item widgets Windows vs Android', () {
    final now = DateTime.utc(2026, 1, 1);
    final room = Room(
      id: 'room-1',
      name: 'Exam Prep',
      createdBy: 'user-1',
      createdAt: now,
      subjectCount: 2,
    );
    final subject = Subject(
      id: 'subj-1',
      roomId: 'room-1',
      name: 'Organic Chemistry',
      position: 0,
      createdAt: now,
      chapterCount: 3,
    );
    final document = Document(
      id: 'doc-1',
      chapterId: 'ch-1',
      title: 'Lecture 01.pdf',
      createdAt: now,
      updatedAt: now,
      position: 0,
    );

    testWidgets('Android keeps single-tap navigation on room, subject, and doc',
        (tester) async {
      var roomOpened = 0;
      var subjectOpened = 0;
      var docOpened = 0;

      await tester.pumpWidget(
        _wrapApp(
          child: Column(
            children: [
              RoomCard(
                room: room,
                isWindows: false,
                onTap: () => roomOpened++,
              ),
              SubjectListItem(
                subject: subject,
                isWindows: false,
                onTap: () => subjectOpened++,
              ),
              DocumentListItem(
                document: document,
                isWindows: false,
                onTap: () => docOpened++,
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(DesktopSelectableItem), findsNothing);

      await tester.tap(find.text('Exam Prep'));
      await tester.tap(find.text('Organic Chemistry'));
      await tester.tap(find.text('Lecture 01.pdf'));
      await tester.pump();

      expect(roomOpened, equals(1));
      expect(subjectOpened, equals(1));
      expect(docOpened, equals(1));
    });

    testWidgets(
        'Windows uses DesktopSelectableItem on room, subject, and doc widgets',
        (tester) async {
      var roomSelected = 0;
      var roomOpened = 0;
      var subjectOpened = 0;
      var docOpened = 0;

      await tester.pumpWidget(
        _wrapApp(
          child: Column(
            children: [
              RoomCard(
                room: room,
                isWindows: true,
                onSelect: () => roomSelected++,
                onTap: () => roomOpened++,
              ),
              SubjectListItem(
                subject: subject,
                isWindows: true,
                onTap: () => subjectOpened++,
              ),
              DocumentListItem(
                document: document,
                isWindows: true,
                onTap: () => docOpened++,
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(DesktopSelectableItem), findsNWidgets(3));

      await tester.tap(find.text('Exam Prep'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(roomSelected, equals(1));
      expect(roomOpened, equals(0));

      await tester.tap(find.text('Lecture 01.pdf'));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.text('Lecture 01.pdf'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(docOpened, equals(1));
      expect(subjectOpened, equals(0));
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/core/theme/app_text_styles.dart';
import 'package:shelf/core/theme/app_theme.dart';
import 'package:shelf/core/theme/shelf_colors.dart';
import 'package:shelf/features/documents/models/document.dart';
import 'package:shelf/features/documents/widgets/document_list_item.dart';
import 'package:shelf/features/rooms/models/room.dart';
import 'package:shelf/features/rooms/widgets/room_card.dart';
import 'package:shelf/features/subjects/models/subject.dart';
import 'package:shelf/features/subjects/widgets/subject_list_item.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    AppTextStyles.useGoogleFonts = false;
  });

  tearDownAll(() {
    AppTextStyles.useGoogleFonts = true;
  });

  Widget wrap({
    required ThemeData theme,
    required Widget child,
    double width = 360,
    double textScale = 1.0,
  }) {
    return MaterialApp(
      theme: theme,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: width, child: child),
            ),
          ),
        ),
      ),
    );
  }

  Room makeRoom({String name = 'Study Group', int subjectCount = 2}) => Room(
        id: 'r1',
        name: name,
        createdBy: 'u1',
        createdAt: DateTime.utc(2026, 1, 1),
        subjectCount: subjectCount,
      );

  Subject makeSubject({
    String name = 'Mathematics',
    int chapterCount = 3,
    String? color,
  }) =>
      Subject(
        id: 's1',
        roomId: 'r1',
        name: name,
        color: color,
        position: 0,
        createdAt: DateTime.utc(2026, 1, 1),
        chapterCount: chapterCount,
      );

  Document makeDocument({String title = 'Lecture Notes'}) => Document(
        id: 'd1',
        chapterId: 'c1',
        title: title,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
        position: 0,
      );

  void expectPlainExcludedIcon(
    WidgetTester tester, {
    required IconData iconData,
    required Color expectedColor,
  }) {
    final iconFinder = find.byIcon(iconData);
    expect(iconFinder, findsOneWidget);

    final icon = tester.widget<Icon>(iconFinder);
    expect(icon.size, equals(24));
    expect(icon.color, equals(expectedColor));
    expect(icon.semanticLabel, isNull);

    expect(
      find.ancestor(
        of: iconFinder,
        matching: find.byType(ExcludeSemantics),
      ),
      findsWidgets,
    );
  }

  for (final mode in [
    (label: 'light', theme: () => AppTheme.theme, colors: ShelfColors.light),
    (label: 'dark', theme: () => AppTheme.darkTheme, colors: ShelfColors.dark),
  ]) {
    group('Hierarchy icons (${mode.label} theme)', () {
      testWidgets('RoomCard shows neutral 24px room icon and chevron',
          (tester) async {
        await tester.pumpWidget(
          wrap(
            theme: mode.theme(),
            child: RoomCard(
              room: makeRoom(),
              onTap: () {},
            ),
          ),
        );

        expectPlainExcludedIcon(
          tester,
          iconData: Icons.meeting_room_outlined,
          expectedColor: mode.colors.textSecondary,
        );
        expect(find.text('Study Group'), findsOneWidget);
        expect(find.text('2 subjects'), findsOneWidget);

        final chevron = tester.widget<Icon>(find.byIcon(Icons.chevron_right));
        expect(chevron.color, equals(mode.colors.textSecondary));
      });

      testWidgets(
          'SubjectListItem uses identical neutral styling regardless of subject name or color',
          (tester) async {
        for (final name in [
          'Mathematics',
          'Physics',
          'Literature',
          'Chemistry',
          'History',
          'Custom Seminar',
        ]) {
          await tester.pumpWidget(
            wrap(
              theme: mode.theme(),
              child: SubjectListItem(
                subject: makeSubject(name: name, color: '#FF00FF'),
                onTap: () {},
              ),
            ),
          );

          expectPlainExcludedIcon(
            tester,
            iconData: Icons.menu_book_outlined,
            expectedColor: mode.colors.textSecondary,
          );
          expect(find.text(name), findsOneWidget);

          // Ensure legacy 4px colored side strip is gone.
          final stripContainers = tester
              .widgetList<Container>(find.byType(Container))
              .where((c) => c.constraints?.maxWidth == 4);
          expect(stripContainers, isEmpty);

          final chevron =
              tester.widget<Icon>(find.byIcon(Icons.chevron_right));
          expect(chevron.color, equals(mode.colors.textSecondary));
        }
      });

      testWidgets(
          'DocumentListItem shows neutral 24px PDF icon without legacy badge',
          (tester) async {
        await tester.pumpWidget(
          wrap(
            theme: mode.theme(),
            child: DocumentListItem(
              document: makeDocument(),
              onTap: () {},
            ),
          ),
        );

        expectPlainExcludedIcon(
          tester,
          iconData: Icons.picture_as_pdf_outlined,
          expectedColor: mode.colors.textSecondary,
        );
        expect(find.text('PDF'), findsNothing);
        expect(find.text('Lecture Notes'), findsOneWidget);

        final chevron = tester.widget<Icon>(find.byIcon(Icons.chevron_right));
        expect(chevron.color, equals(mode.colors.textSecondary));
      });
    });
  }

  group('Long names, text scaling, and interactions', () {
    const longName =
        'Very Long Organic Chemistry Laboratory Reference Notes and Problem Sets Volume Two';

    testWidgets('RoomCard wraps long names at 2x text scale and fires gestures',
        (tester) async {
      var tapped = false;
      var longPressed = false;

      await tester.pumpWidget(
        wrap(
          theme: AppTheme.theme,
          width: 320,
          textScale: 2.0,
          child: RoomCard(
            room: makeRoom(name: longName),
            isWindows: false,
            onTap: () => tapped = true,
            onLongPress: () => longPressed = true,
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      await tester.tap(find.text(longName));
      await tester.pump();
      expect(tapped, isTrue);

      await tester.longPress(find.text(longName));
      await tester.pump();
      expect(longPressed, isTrue);
    });

    testWidgets(
        'SubjectListItem wraps long names at 2x text scale and fires gestures',
        (tester) async {
      var tapped = false;
      var longPressed = false;

      await tester.pumpWidget(
        wrap(
          theme: AppTheme.darkTheme,
          width: 320,
          textScale: 2.0,
          child: SubjectListItem(
            subject: makeSubject(name: longName),
            isWindows: false,
            onTap: () => tapped = true,
            onLongPress: () => longPressed = true,
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      await tester.tap(find.text(longName));
      await tester.pump();
      expect(tapped, isTrue);

      await tester.longPress(find.text(longName));
      await tester.pump();
      expect(longPressed, isTrue);
    });

    testWidgets(
        'DocumentListItem wraps long titles at 2x text scale and fires gestures',
        (tester) async {
      var tapped = false;
      var longPressed = false;

      await tester.pumpWidget(
        wrap(
          theme: AppTheme.darkTheme,
          width: 320,
          textScale: 2.0,
          child: DocumentListItem(
            document: makeDocument(title: longName),
            isWindows: false,
            onTap: () => tapped = true,
            onLongPress: () => longPressed = true,
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      await tester.tap(find.text(longName));
      await tester.pump();
      expect(tapped, isTrue);

      await tester.longPress(find.text(longName));
      await tester.pump();
      expect(longPressed, isTrue);
    });
  });
}

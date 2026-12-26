import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/core/theme/app_spacing.dart';
import 'package:shelf/core/theme/app_text_styles.dart';
import 'package:shelf/core/theme/app_theme.dart';
import 'package:shelf/core/widgets/app_scaffold.dart';
import 'package:shelf/core/widgets/bottom_action_bar.dart';
import 'package:shelf/core/widgets/desktop_content_frame.dart';

Widget _wrapApp({
  required Widget home,
  ThemeData? theme,
}) {
  return MaterialApp(
    theme: theme ?? AppTheme.theme,
    home: home,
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

void main() {
  late bool previousUseGoogleFonts;

  setUpAll(() {
    previousUseGoogleFonts = AppTextStyles.useGoogleFonts;
    AppTextStyles.useGoogleFonts = false;
  });

  tearDownAll(() {
    AppTextStyles.useGoogleFonts = previousUseGoogleFonts;
  });

  group('AppScaffold Windows vs Android shell', () {
    testWidgets('Windows hides BottomActionBar and shows top-right Settings',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));
      var settingsTapped = false;

      await tester.pumpWidget(
        _wrapApp(
          home: AppScaffold(
            title: 'Shelf',
            isWindows: true,
            onSettingsTap: () => settingsTapped = true,
            actions: const [
              IconButton(
                icon: Icon(Icons.people_outline),
                tooltip: 'Members',
                onPressed: null,
              ),
            ],
            body: const SizedBox.shrink(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(BottomActionBar), findsNothing);

      final appBar = find.byType(AppBar);
      final settingsButton = find.descendant(
        of: appBar,
        matching: find.widgetWithIcon(IconButton, Icons.settings_outlined),
      );
      final membersButton = find.descendant(
        of: appBar,
        matching: find.widgetWithIcon(IconButton, Icons.people_outline),
      );
      expect(settingsButton, findsOneWidget);
      expect(membersButton, findsOneWidget);
      expect(
        tester.widget<IconButton>(settingsButton).tooltip,
        equals('Settings'),
      );

      // Existing actions stay to the left of the top-right Settings entry.
      expect(
        tester.getTopRight(settingsButton).dx,
        greaterThan(tester.getTopRight(membersButton).dx),
      );

      await tester.tap(settingsButton);
      await tester.pump();
      expect(settingsTapped, isTrue);
    });

    testWidgets(
        'Windows hides top-right Settings when showSettingsAction is false',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));

      await tester.pumpWidget(
        _wrapApp(
          home: const AppScaffold(
            title: 'Settings',
            showBackButton: true,
            showSettingsAction: false,
            isWindows: true,
            body: Text('Settings content'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(BottomActionBar), findsNothing);
      expect(
        find.widgetWithIcon(IconButton, Icons.settings_outlined),
        findsNothing,
      );
    });

    testWidgets(
        'Windows Settings button is keyboard focusable and supports navigation',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));

      await tester.pumpWidget(
        _wrapApp(
          home: Builder(
            builder: (context) => AppScaffold(
              title: 'Shelf',
              isWindows: true,
              onSettingsTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AppScaffold(
                      title: 'Settings',
                      showBackButton: true,
                      showSettingsAction: false,
                      isWindows: true,
                      body: Text('Settings destination'),
                    ),
                  ),
                );
              },
              body: const Text('Home content'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final settingsButton = find.descendant(
        of: find.byType(AppBar),
        matching: find.widgetWithIcon(IconButton, Icons.settings_outlined),
      );
      expect(settingsButton, findsOneWidget);
      expect(
        tester.widget<IconButton>(settingsButton).tooltip,
        equals('Settings'),
      );

      // Focus the Settings IconButton and activate it with Enter.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, isNotNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Settings destination'), findsOneWidget);
      expect(
        find.widgetWithIcon(IconButton, Icons.settings_outlined),
        findsNothing,
      );

      // Existing desktop back navigation (back arrow) returns to Home.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Home content'), findsOneWidget);
      expect(find.text('Settings destination'), findsNothing);
    });

    testWidgets(
        'Android retains BottomActionBar and omits top-right Settings action',
        (tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));

      await tester.pumpWidget(
        _wrapApp(
          home: const AppScaffold(
            title: 'Shelf',
            isWindows: false,
            body: Text('Android Home'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(BottomActionBar), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.widgetWithIcon(IconButton, Icons.settings_outlined),
        ),
        findsNothing,
      );
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
    });

    testWidgets('Windows shell renders cleanly in light and dark themes',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1100, 760));

      for (final entry in <String, ThemeData>{
        'light': AppTheme.theme,
        'dark': AppTheme.darkTheme,
      }.entries) {
        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey(entry.key),
            child: _wrapApp(
              theme: entry.value,
              home: const AppScaffold(
                title: 'Shelf',
                isWindows: true,
                body: Text('Themed content'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.widgetWithIcon(IconButton, Icons.settings_outlined),
          findsOneWidget,
          reason: entry.key,
        );
        expect(find.byType(BottomActionBar), findsNothing, reason: entry.key);
        expect(tester.takeException(), isNull, reason: entry.key);
      }
    });
  });

  group('DesktopContentFrame and DesktopScrollPadding', () {
    test('scrollPadding centers wide Windows views and preserves Android', () {
      const margin = AppSpacing.containerMargin;

      expect(
        DesktopContentFrame.scrollPadding(viewportWidth: 1440, enabled: true),
        equals(const EdgeInsets.fromLTRB(220, margin, 220, margin)),
      );
      expect(
        DesktopContentFrame.scrollPadding(viewportWidth: 1100, enabled: true),
        equals(const EdgeInsets.fromLTRB(50, margin, 50, margin)),
      );
      expect(
        DesktopContentFrame.scrollPadding(viewportWidth: 420, enabled: true),
        equals(const EdgeInsets.fromLTRB(margin, margin, margin, margin)),
      );
      expect(
        DesktopContentFrame.scrollPadding(viewportWidth: 1440, enabled: false),
        equals(const EdgeInsets.fromLTRB(margin, margin, margin, margin)),
      );
    });

    testWidgets('wide Windows list constrains and centers content at 1000px',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1440, 900));

      await tester.pumpWidget(
        _wrapApp(
          home: AppScaffold(
            title: 'Shelf',
            isWindows: true,
            body: DesktopScrollPadding(
              enabled: true,
              builder: (context, padding) => ListView(
                padding: padding,
                children: const [
                  SizedBox(
                    key: ValueKey('room-card'),
                    height: 64,
                    child: Card(child: Text('Physics Room')),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rect = tester.getRect(find.byKey(const ValueKey('room-card')));
      expect(rect.width, equals(DesktopContentFrame.defaultMaxWidth));
      expect(rect.left, equals(220.0));
      expect(1440.0 - rect.right, equals(220.0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('narrow minimum Windows size (420x640) does not overflow',
        (tester) async {
      await _setSurfaceSize(tester, const Size(420, 640));

      await tester.pumpWidget(
        _wrapApp(
          home: AppScaffold(
            title: 'Very Long Study Room Title That Fits Comfortably',
            showBackButton: true,
            isWindows: true,
            body: DesktopScrollPadding(
              enabled: true,
              builder: (context, padding) => ListView(
                padding: padding,
                children: const [
                  SizedBox(
                    key: ValueKey('narrow-card'),
                    height: 64,
                    child: Card(
                      child: Padding(
                        padding: EdgeInsets.all(AppSpacing.md),
                        child: Text('A narrow room row'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rect = tester.getRect(find.byKey(const ValueKey('narrow-card')));
      expect(rect.left, equals(AppSpacing.containerMargin));
      expect(rect.width, equals(420.0 - AppSpacing.containerMargin * 2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Android list keeps standard container margin without centering',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1440, 900));

      await tester.pumpWidget(
        _wrapApp(
          home: AppScaffold(
            title: 'Shelf',
            isWindows: false,
            body: DesktopScrollPadding(
              enabled: false,
              builder: (context, padding) => ListView(
                padding: padding,
                children: const [
                  SizedBox(
                    key: ValueKey('android-card'),
                    height: 64,
                    child: Card(child: Text('Android Room')),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rect = tester.getRect(find.byKey(const ValueKey('android-card')));
      expect(rect.left, equals(AppSpacing.containerMargin));
      expect(rect.width, equals(1440.0 - AppSpacing.containerMargin * 2));
      expect(find.byType(BottomActionBar), findsOneWidget);
    });

    testWidgets('DesktopContentFrame constrains wide error view on Windows',
        (tester) async {
      await _setSurfaceSize(tester, const Size(1440, 900));

      await tester.pumpWidget(
        _wrapApp(
          home: const AppScaffold(
            title: 'Shelf',
            isWindows: true,
            body: DesktopContentFrame(
              enabled: true,
              child: SizedBox(
                key: ValueKey('error-box'),
                width: double.infinity,
                child: Text('Could not load your study rooms.'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rect = tester.getRect(find.byKey(const ValueKey('error-box')));
      expect(
        rect.width,
        equals(
          DesktopContentFrame.defaultMaxWidth -
              AppSpacing.containerMargin * 2,
        ),
      );
      expect(rect.center.dx, closeTo(720.0, 0.5));
      expect(tester.takeException(), isNull);
    });
  });
}

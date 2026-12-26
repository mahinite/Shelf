import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/core/services/haptic_service.dart';
import 'package:shelf/core/theme/app_text_styles.dart';
import 'package:shelf/core/theme/app_theme.dart';
import 'package:shelf/core/widgets/tactile.dart';

class _FakeHaptics {
  int selectionCalls = 0;
  int lightCalls = 0;
  int mediumCalls = 0;
  bool shouldThrow = false;
  bool supported = true;

  late final HapticService service = HapticService(
    isSupported: () => supported,
    selectionClick: () async {
      selectionCalls++;
      if (shouldThrow) {
        throw PlatformException(code: 'HAPTIC_UNAVAILABLE');
      }
    },
    lightImpact: () async {
      lightCalls++;
      if (shouldThrow) {
        throw PlatformException(code: 'HAPTIC_UNAVAILABLE');
      }
    },
    mediumImpact: () async {
      mediumCalls++;
      if (shouldThrow) {
        throw PlatformException(code: 'HAPTIC_UNAVAILABLE');
      }
    },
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

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('HapticService approved mapping and persistence', () {
    test(
        'defaults to enabled and maps selection/open, action, and longPress accurately',
        () async {
      final fake = _FakeHaptics();
      await fake.service.load();
      expect(fake.service.value, isTrue);

      await fake.service.selection();
      await fake.service.open();
      expect(fake.selectionCalls, equals(2));
      expect(fake.lightCalls, equals(0));
      expect(fake.mediumCalls, equals(0));

      await fake.service.action();
      expect(fake.selectionCalls, equals(2));
      expect(fake.lightCalls, equals(1));
      expect(fake.mediumCalls, equals(0));

      await fake.service.longPress();
      expect(fake.selectionCalls, equals(2));
      expect(fake.lightCalls, equals(1));
      expect(fake.mediumCalls, equals(1));
    });

    test('turning haptics off prevents all explicit haptic feedback', () async {
      final fake = _FakeHaptics();
      await fake.service.setEnabled(false);
      expect(fake.service.value, isFalse);

      await fake.service.selection();
      await fake.service.open();
      await fake.service.action();
      await fake.service.longPress();

      expect(fake.selectionCalls, equals(0));
      expect(fake.lightCalls, equals(0));
      expect(fake.mediumCalls, equals(0));
    });

    test('persists preference across service instances', () async {
      final first = _FakeHaptics();
      await first.service.load();
      expect(first.service.value, isTrue);

      await first.service.setEnabled(false);

      // Simulate app restart with a fresh HapticService instance.
      final second = _FakeHaptics();
      await second.service.load();
      expect(second.service.value, isFalse);

      await second.service.open();
      expect(second.selectionCalls, equals(0));

      await second.service.setEnabled(true);
      final third = _FakeHaptics();
      await third.service.load();
      expect(third.service.value, isTrue);

      await third.service.open();
      expect(third.selectionCalls, equals(1));
    });

    test('Windows / non-Android mode does not invoke Android haptics',
        () async {
      final fake = _FakeHaptics()..supported = false;
      await fake.service.load();

      await fake.service.selection();
      await fake.service.open();
      await fake.service.action();
      await fake.service.longPress();

      expect(fake.selectionCalls, equals(0));
      expect(fake.lightCalls, equals(0));
      expect(fake.mediumCalls, equals(0));
    });

    test('haptic platform errors never interrupt user actions', () async {
      final fake = _FakeHaptics()..shouldThrow = true;
      var actionCompleted = false;

      await fake.service.selection();
      await fake.service.open();
      await fake.service.action();
      await fake.service.longPress();
      actionCompleted = true;

      expect(actionCompleted, isTrue);
      expect(fake.selectionCalls, equals(2));
      expect(fake.lightCalls, equals(1));
      expect(fake.mediumCalls, equals(1));
    });
  });

  group('Haptics gesture and Settings toggle integration', () {
    testWidgets(
        'fires one expected haptic per action, none on secondary tap or disabled button',
        (tester) async {
      final fake = _FakeHaptics();
      var navigated = false;
      var actionsOpened = false;
      var saved = false;
      var wentBack = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            appBar: AppBar(
              leading: BackButton(
                onPressed: () {
                  fake.service.selection();
                  wentBack = true;
                },
              ),
            ),
            body: Column(
              children: [
                Tactile(
                  onTap: () {
                    fake.service.open();
                    navigated = true;
                  },
                  onLongPress: () {
                    fake.service.longPress();
                    actionsOpened = true;
                  },
                  onSecondaryTap: () {
                    actionsOpened = true;
                  },
                  child: const SizedBox(
                    width: 160,
                    height: 48,
                    child: Center(child: Text('Room Card')),
                  ),
                ),
                const Tactile(
                  onTap: null,
                  child: SizedBox(
                    width: 160,
                    height: 48,
                    child: Center(child: Text('Disabled Save')),
                  ),
                ),
                Tactile(
                  onTap: () {
                    fake.service.action();
                    saved = true;
                  },
                  child: const SizedBox(
                    width: 160,
                    height: 48,
                    child: Center(child: Text('Active Save')),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      // Visible back arrow -> selectionClick once.
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      expect(wentBack, isTrue);
      expect(fake.selectionCalls, equals(1));
      expect(fake.lightCalls, equals(0));
      expect(fake.mediumCalls, equals(0));

      // Tap hierarchy card -> selectionClick once.
      await tester.tap(find.text('Room Card'));
      await tester.pumpAndSettle();
      expect(navigated, isTrue);
      expect(fake.selectionCalls, equals(2));
      expect(fake.lightCalls, equals(0));
      expect(fake.mediumCalls, equals(0));

      // Long-press hierarchy card -> mediumImpact once.
      await tester.longPress(find.text('Room Card'));
      await tester.pumpAndSettle();
      expect(actionsOpened, isTrue);
      expect(fake.mediumCalls, equals(1));

      // Secondary click (right-click) -> no haptic feedback.
      actionsOpened = false;
      final mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await mouse.down(tester.getCenter(find.text('Room Card')));
      await mouse.up();
      await tester.pump();
      expect(actionsOpened, isTrue);
      expect(fake.selectionCalls, equals(2));
      expect(fake.lightCalls, equals(0));
      expect(fake.mediumCalls, equals(1));

      // Disabled button -> no haptic feedback.
      await tester.tap(find.text('Disabled Save'));
      await tester.pump();
      expect(fake.lightCalls, equals(0));

      // Active action button -> lightImpact once.
      await tester.tap(find.text('Active Save'));
      await tester.pumpAndSettle();
      expect(saved, isTrue);
      expect(fake.lightCalls, equals(1));
      expect(fake.mediumCalls, equals(1));
    });

    testWidgets(
        'haptics toggle is silent when turned off and emits one selection tick when turned on',
        (tester) async {
      final fake = _FakeHaptics();
      await fake.service.load();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: fake.service,
              builder: (context, enabled, _) {
                return SwitchListTile(
                  title: const Text('Haptics'),
                  subtitle: Text(enabled ? 'On' : 'Off'),
                  value: enabled,
                  onChanged: (value) async {
                    await fake.service.setEnabled(value);
                    if (value) {
                      fake.service.selection();
                    }
                  },
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Turn OFF: no explicit haptic fired and preference persisted.
      expect(find.text('On'), findsOneWidget);
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();

      expect(find.text('Off'), findsOneWidget);
      expect(fake.service.value, isFalse);
      expect(fake.selectionCalls, equals(0));
      expect(fake.lightCalls, equals(0));
      expect(fake.mediumCalls, equals(0));

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(HapticService.prefsKey), isFalse);

      await fake.service.open();
      expect(fake.selectionCalls, equals(0));

      // Turn ON: persists true and emits exactly one selection tick.
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();

      expect(find.text('On'), findsOneWidget);
      expect(fake.service.value, isTrue);
      expect(fake.selectionCalls, equals(1));
      expect(prefs.getBool(HapticService.prefsKey), isTrue);
    });
  });
}

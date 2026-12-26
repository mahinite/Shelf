import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../platform/platform_support.dart';

/// Manages intentional, action-based Android haptic feedback and its persisted
/// user toggle (enabled by default).
///
/// Mirrors [ThemeModeNotifier]: extends [ValueNotifier<bool>] so `main()` loads
/// the preference before `runApp()` and `SettingsScreen` listens directly.
///
/// On non-Android platforms (including Windows), all triggers are no-ops.
/// Platform errors are caught and logged so haptics never block navigation,
/// saving, or uploads.
class HapticService extends ValueNotifier<bool> {
  static const String prefsKey = 'haptics_enabled';

  /// Single shared instance used across the app.
  static final HapticService instance = HapticService();

  HapticService({
    bool Function()? isSupported,
    Future<void> Function()? selectionClick,
    Future<void> Function()? lightImpact,
    Future<void> Function()? mediumImpact,
    Future<SharedPreferences> Function()? prefsProvider,
    bool initialEnabled = true,
  })  : _isSupported = isSupported ?? (() => PlatformSupport.isAndroid),
        _selectionClick = selectionClick ?? HapticFeedback.selectionClick,
        _lightImpact = lightImpact ?? HapticFeedback.lightImpact,
        _mediumImpact = mediumImpact ?? HapticFeedback.mediumImpact,
        _prefsProvider = prefsProvider ?? SharedPreferences.getInstance,
        super(initialEnabled);

  final bool Function() _isSupported;
  final Future<void> Function() _selectionClick;
  final Future<void> Function() _lightImpact;
  final Future<void> Function() _mediumImpact;
  final Future<SharedPreferences> Function() _prefsProvider;

  /// Loads the saved preference from [SharedPreferences]. Defaults to `true`
  /// when unset or if reading fails.
  Future<void> load() async {
    try {
      final prefs = await _prefsProvider();
      value = prefs.getBool(prefsKey) ?? true;
    } catch (e) {
      debugPrint('HapticService.load failed: $e');
    }
  }

  /// Updates and persists the haptics preference.
  Future<void> setEnabled(bool enabled) async {
    if (value == enabled) return;
    value = enabled;
    try {
      final prefs = await _prefsProvider();
      await prefs.setBool(prefsKey, enabled);
    } catch (e) {
      debugPrint('HapticService.setEnabled failed: $e');
    }
  }

  /// Subtle selection tick for navigation chrome and settings toggles.
  Future<void> selection() => _trigger(_selectionClick);

  /// Subtle selection tick for opening a room, subject, chapter, or PDF.
  Future<void> open() => _trigger(_selectionClick);

  /// Light impact for deliberate actions (Save, Scan, Upload, Create, Join,
  /// Delete confirm).
  Future<void> action() => _trigger(_lightImpact);

  /// Noticeable impact for long-pressing a hierarchy card to open its actions.
  Future<void> longPress() => _trigger(_mediumImpact);

  Future<void> _trigger(Future<void> Function() feedback) async {
    if (!value || !_isSupported()) return;
    try {
      await feedback();
    } catch (e) {
      debugPrint('HapticService feedback failed: $e');
    }
  }
}

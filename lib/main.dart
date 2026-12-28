import 'dart:async';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'features/auth/screens/login_screen.dart';
import 'features/home/screens/home_screen.dart';
import 'core/theme/app_theme.dart';
import 'core/services/crash_logger.dart';
import 'core/services/haptic_service.dart';
import 'core/services/theme_notifier.dart';
import 'core/services/update_service.dart';
import 'core/platform/platform_support.dart';
import 'core/tabs/desktop_session_coordinator.dart';
import 'core/widgets/desktop_shell.dart';

Future<void> main() async {
  final startupSw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
  WidgetsFlutterBinding.ensureInitialized();

  // Windows-only window geometry setup before runApp. Visibility (show/maximize)
  // is deferred until after Flutter's first rendered frame so the window never
  // presents an unpainted white surface during cold startup.
  bool savedMaximized = false;
  _WindowSizeListener? windowSizeListener;
  if (PlatformSupport.isWindows) {
    final wmSw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
    await windowManager.ensureInitialized();
    wmSw?.stop();
    logDesktopTiming(
      'startup.windowManagerInit ms=${wmSw?.elapsedMilliseconds ?? 0}',
    );

    final winPrefsSw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
    final prefs = await SharedPreferences.getInstance();
    final savedWidth = prefs.getDouble('window_width');
    final savedHeight = prefs.getDouble('window_height');
    savedMaximized = prefs.getBool('window_maximized') ?? false;
    winPrefsSw?.stop();
    logDesktopTiming(
      'startup.windowPrefs ms=${winPrefsSw?.elapsedMilliseconds ?? 0}',
    );

    const minSize = Size(
      _WindowSizeListener.minWindowWidth,
      _WindowSizeListener.minWindowHeight,
    );
    const defaultSize = Size(1100, 760);
    final Size initialSize = (savedWidth != null &&
            savedHeight != null &&
            savedWidth.isFinite &&
            savedHeight.isFinite)
        ? Size(
            savedWidth.clamp(minSize.width, double.infinity),
            savedHeight.clamp(minSize.height, double.infinity),
          )
        : defaultSize;

    final windowOptions = WindowOptions(
      title: 'Shelf',
      minimumSize: minSize,
      size: initialSize,
      center: true,
      titleBarStyle: TitleBarStyle.normal,
      windowButtonVisibility: true,
      skipTaskbar: false,
    );
    final waitSw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
    await windowManager.waitUntilReadyToShow(windowOptions);
    waitSw?.stop();
    logDesktopTiming(
      'startup.waitUntilReadyToShow ms=${waitSw?.elapsedMilliseconds ?? 0}',
    );

    // Register now with _isReady = false so startup sizing/maximizing cannot
    // overwrite persisted normal window bounds.
    windowSizeListener = _WindowSizeListener();
    windowManager.addListener(windowSizeListener);

    windowClosePlatformBridge.setPreventClose = windowManager.setPreventClose;
    windowClosePlatformBridge.destroy = windowManager.destroy;
  }

  // Set up crash logging before runApp
  FlutterError.onError = (details) {
    CrashLogger.logError(details.exception, details.stack ?? StackTrace.current);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    CrashLogger.logError(error, stack);
    return true;
  };

  final envSw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
  await dotenv.load(fileName: '.env');
  envSw?.stop();
  if (PlatformSupport.isWindows) {
    logDesktopTiming('startup.dotenv ms=${envSw?.elapsedMilliseconds ?? 0}');
  }

  final supaSw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
  await Supabase.initialize(
    url: dotenv.env['SUPABASE_URL']!,
    publishableKey: dotenv.env['SUPABASE_ANON_KEY']!,
  );
  supaSw?.stop();
  if (PlatformSupport.isWindows) {
    logDesktopTiming('startup.supabase ms=${supaSw?.elapsedMilliseconds ?? 0}');
  }

  // Initialize Google Sign-In only on platforms that support native flow.
  // On Windows (and other non-Android platforms) the env keys must not be read.
  if (PlatformSupport.supportsNativeGoogleSignIn) {
    final webClientId = dotenv.env['GOOGLE_WEB_CLIENT_ID']!;
    final androidClientId = dotenv.env['GOOGLE_ANDROID_CLIENT_ID']!;
    // iOS client ID (optional, if targeting iOS):
    // final iosClientId = dotenv.env['GOOGLE_IOS_CLIENT_ID'];

    await GoogleSignIn.instance.initialize(
      serverClientId: webClientId,
      clientId: androidClientId,
      // iOS client ID is optional — omit if not targeting iOS
      // If iOS is added later, uncomment and add GOOGLE_IOS_CLIENT_ID to .env:
      // clientId: iosClientId!,
    );
  }

  // Load persisted preferences before runApp so the first frame uses them.
  final prefsSw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
  await ThemeModeNotifier.instance.load();
  await HapticService.instance.load();
  prefsSw?.stop();
  if (PlatformSupport.isWindows) {
    logDesktopTiming('startup.prefsLoad ms=${prefsSw?.elapsedMilliseconds ?? 0}');
    logDesktopTiming(
      'startup.preRunApp ms=${startupSw?.elapsedMilliseconds ?? 0}',
    );
  }

  runApp(
    ShelfApp(
      onRegisterWindowCloseHandler: windowSizeListener?.setCloseHandlerForUser,
      onRegisterWindowFocusHandler: windowSizeListener?.setFocusHandlerForUser,
    ),
  );

  // Reveal the Windows window only after the first application frame has been
  // rendered, avoiding any unpainted white surface or early maximize race.
  if (PlatformSupport.isWindows && windowSizeListener != null) {
    final listener = windowSizeListener;
    final shouldMaximize = savedMaximized;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final firstFrameMs = startupSw?.elapsedMilliseconds ?? 0;
      final revealSw = kShelfTimingEnabled ? (Stopwatch()..start()) : null;
      if (shouldMaximize) {
        await windowManager.maximize();
      } else {
        await windowManager.show();
      }
      await windowManager.focus();
      revealSw?.stop();
      startupSw?.stop();
      logDesktopTiming(
        'startup.firstFrame ms=$firstFrameMs '
        'revealMs=${revealSw?.elapsedMilliseconds ?? 0} '
        'totalMs=${startupSw?.elapsedMilliseconds ?? 0}',
      );
      listener.markReady();
    });
  }
}

class _WindowSizeListener with WindowListener {
  static const int _debounceMs = 300;
  static const double minWindowWidth = 420;
  static const double minWindowHeight = 640;

  Timer? _debounceTimer;
  bool _isReady = false;
  int _closeHandlerVersion = 0;
  String? _closeHandlerOwner;
  String? _focusHandlerOwner;
  Future<void> Function()? _closeHandler;
  VoidCallback? _focusHandler;

  void markReady() {
    _isReady = true;
  }

  void setCloseHandlerForUser(
    String userId,
    Future<void> Function()? handler,
  ) {
    if (handler == null) {
      if (_closeHandlerOwner != userId) return;
      _closeHandlerOwner = null;
      _closeHandler = null;
    } else {
      _closeHandlerOwner = userId;
      _closeHandler = handler;
    }
    final version = ++_closeHandlerVersion;
    final prevent = _closeHandler != null;
    unawaited(
      windowManager.setPreventClose(prevent).catchError((Object e) {
        if (version == _closeHandlerVersion) {
          debugPrint('windowManager.setPreventClose($prevent) failed: $e');
        }
      }),
    );
  }

  void setFocusHandlerForUser(String userId, VoidCallback? handler) {
    if (handler == null) {
      if (_focusHandlerOwner != userId) return;
      _focusHandlerOwner = null;
      _focusHandler = null;
    } else {
      _focusHandlerOwner = userId;
      _focusHandler = handler;
    }
  }

  @override
  void onWindowClose() {
    _debounceTimer?.cancel();
    final handler = _closeHandler;
    if (handler == null) {
      unawaited(
        windowManager
            .setPreventClose(false)
            .catchError((_) {})
            .then((_) => windowManager.destroy()),
      );
      return;
    }
    unawaited(handler());
  }

  @override
  void onWindowFocus() {
    _focusHandler?.call();
  }

  @override
  void onWindowResize() {
    if (!_isReady) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: _debounceMs), () async {
      if (!_isReady) return;
      if (await windowManager.isMaximized() ||
          await windowManager.isMinimized() ||
          await windowManager.isFullScreen()) {
        return;
      }
      final size = await windowManager.getSize();
      if (!size.width.isFinite ||
          !size.height.isFinite ||
          size.width < minWindowWidth ||
          size.height < minWindowHeight) {
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('window_width', size.width);
      await prefs.setDouble('window_height', size.height);
    });
  }

  @override
  void onWindowMaximize() {
    if (!_isReady) return;
    _debounceTimer?.cancel();
    _saveMaximized(true);
  }

  @override
  void onWindowUnmaximize() {
    if (!_isReady) return;
    _saveMaximized(false);
  }

  Future<void> _saveMaximized(bool maximized) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('window_maximized', maximized);
  }
}

class ShelfApp extends StatefulWidget {
  const ShelfApp({
    super.key,
    this.onRegisterWindowCloseHandler,
    this.onRegisterWindowFocusHandler,
  });

  final void Function(String userId, Future<void> Function()? handler)?
      onRegisterWindowCloseHandler;
  final void Function(String userId, VoidCallback? handler)?
      onRegisterWindowFocusHandler;

  @override
  State<ShelfApp> createState() => _ShelfAppState();
}

class _ShelfAppState extends State<ShelfApp> {
  final ThemeModeNotifier _themeNotifier = ThemeModeNotifier.instance;

  @override
  void initState() {
    super.initState();
    if (!UpdateService.autoUpdateChecksEnabled) return;
    // Check for updates after the first frame is rendered.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // We need a BuildContext to show a dialog.
      // We can use the context from this state if it's mounted.
      if (mounted) {
        UpdateService.checkForUpdate(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: _themeNotifier,
      builder: (context, themeMode, _) {
        return MaterialApp(
          title: 'Shelf',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.theme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeMode,
          home: AuthGate(
            onRegisterWindowCloseHandler: widget.onRegisterWindowCloseHandler,
            onRegisterWindowFocusHandler: widget.onRegisterWindowFocusHandler,
          ),
        );
      },
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    this.onRegisterWindowCloseHandler,
    this.onRegisterWindowFocusHandler,
  });

  final void Function(String userId, Future<void> Function()? handler)?
      onRegisterWindowCloseHandler;
  final void Function(String userId, VoidCallback? handler)?
      onRegisterWindowFocusHandler;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  Session? _session;
  StreamSubscription<AuthState>? _authStateSubscription;

  @override
  void initState() {
    super.initState();
    try {
      final client = Supabase.instance.client;
      _session = client.auth.currentSession;
      if (kDebugMode) {
        debugPrint('[auth] AuthGate init. currentSession before listener == null? ${_session == null}');
      }
      _authStateSubscription = client.auth.onAuthStateChange.listen((data) {
        if (kDebugMode) {
          debugPrint('[auth] onAuthStateChange event=${data.event} sessionBefore=${_session == null ? 'null' : 'non-null'} sessionAfter=${data.session == null ? 'null' : 'non-null'}');
        }
        if (mounted) {
          setState(() {
            _session = data.session;
          });
        }
      });
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Supabase not initialized in AuthGate (likely in test environment): $e');
      }
    }
  }

  @override
  void dispose() {
    _authStateSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_session != null) {
      if (PlatformSupport.isWindows) {
        final userId = _session!.user.id;
        return DesktopShell(
          key: ValueKey(userId),
          userId: userId,
          onRegisterWindowCloseHandler:
              widget.onRegisterWindowCloseHandler == null
                  ? null
                  : (handler) =>
                      widget.onRegisterWindowCloseHandler!(userId, handler),
          onRegisterWindowFocusHandler:
              widget.onRegisterWindowFocusHandler == null
                  ? null
                  : (handler) =>
                      widget.onRegisterWindowFocusHandler!(userId, handler),
        );
      }
      return const HomeScreen();
    }
    return const LoginScreen();
  }
}
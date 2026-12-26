import 'package:flutter/material.dart';

import '../platform/platform_support.dart';

/// Builds a route using Shelf's Stage 3.2 preview transition on Android, or a
/// standard [MaterialPageRoute] on other platforms (keeping Windows unchanged).
Route<T> buildShelfPreviewRoute<T>({
  required WidgetBuilder builder,
  RouteSettings? settings,
  bool? useAndroidTransition,
}) {
  final enabled = useAndroidTransition ?? PlatformSupport.isAndroid;
  if (!enabled) {
    return MaterialPageRoute<T>(
      builder: builder,
      settings: settings,
    );
  }
  return ShelfPreviewPageRoute<T>(
    builder: builder,
    settings: settings,
  );
}

/// Subtle Android-only preview transition (Home → Room): gentle fade-in plus
/// a small horizontal drift toward the destination, reversing smoothly on pop.
///
/// Extends [MaterialPageRoute] so system back navigation, pop return values,
/// and transitions to child [MaterialPageRoute] screens continue working
/// without stacking a second custom transition.
class ShelfPreviewPageRoute<T> extends MaterialPageRoute<T> {
  ShelfPreviewPageRoute({
    required super.builder,
    super.settings,
  });

  static const Duration forwardDuration = Duration(milliseconds: 220);
  static const Duration reverseDuration = Duration(milliseconds: 190);
  static const Offset initialOffset = Offset(0.06, 0.0);
  static const Curve motionCurve = Curves.easeOutCubic;

  static final Animatable<Offset> _slideTween = Tween<Offset>(
    begin: initialOffset,
    end: Offset.zero,
  ).chain(CurveTween(curve: motionCurve));

  static final Animatable<double> _fadeTween = Tween<double>(
    begin: 0.0,
    end: 1.0,
  ).chain(CurveTween(curve: motionCurve));

  @override
  Duration get transitionDuration => forwardDuration;

  @override
  Duration get reverseTransitionDuration => reverseDuration;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return child;
    }

    return FadeTransition(
      opacity: animation.drive(_fadeTween),
      child: SlideTransition(
        position: animation.drive(_slideTween),
        child: child,
      ),
    );
  }
}

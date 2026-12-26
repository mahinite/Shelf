import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../platform/platform_support.dart';
import '../theme/app_spacing.dart';

/// Shared Windows desktop width constraint for centered library content.
///
/// On Windows, keeps non-scrollable content (such as empty or error views)
/// horizontally centered up to [maxWidth] while retaining at least
/// [minHorizontalPadding] on narrow windows. On non-Windows platforms, returns
/// [child] unchanged so Android layout stays untouched.
class DesktopContentFrame extends StatelessWidget {
  const DesktopContentFrame({
    super.key,
    required this.child,
    this.maxWidth = defaultMaxWidth,
    this.minHorizontalPadding = AppSpacing.containerMargin,
    this.enabled,
  });

  /// Default maximum content width for Windows library screens (logical px).
  static const double defaultMaxWidth = 1000.0;

  final Widget child;
  final double maxWidth;
  final double minHorizontalPadding;

  /// Overrides platform detection in tests. Defaults to
  /// [PlatformSupport.isWindows].
  final bool? enabled;

  /// Computes symmetric horizontal padding for a scrollable list so content is
  /// centered within [maxWidth] on wide Windows windows and keeps at least
  /// [minHorizontalPadding] when the window narrows.
  ///
  /// When inactive (Android), returns [minHorizontalPadding] horizontally with
  /// [top] and [bottom] unchanged.
  static EdgeInsets scrollPadding({
    required double viewportWidth,
    double maxWidth = defaultMaxWidth,
    double minHorizontalPadding = AppSpacing.containerMargin,
    double top = AppSpacing.containerMargin,
    double bottom = AppSpacing.containerMargin,
    bool? enabled,
  }) {
    final bool active = enabled ?? PlatformSupport.isWindows;
    if (!active) {
      return EdgeInsets.fromLTRB(
        minHorizontalPadding,
        top,
        minHorizontalPadding,
        bottom,
      );
    }

    final double horizontal = math.max(
      minHorizontalPadding,
      (viewportWidth - maxWidth) / 2,
    );
    return EdgeInsets.fromLTRB(horizontal, top, horizontal, bottom);
  }

  @override
  Widget build(BuildContext context) {
    final bool active = enabled ?? PlatformSupport.isWindows;
    if (!active) {
      return child;
    }

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: minHorizontalPadding),
          child: child,
        ),
      ),
    );
  }
}

/// Provides viewport-aware outer padding to scrollable library lists on
/// Windows so wheel scrolling works across the full window width while the
/// list items remain centered up to [maxWidth].
///
/// On non-Windows platforms, invokes [builder] directly with standard
/// [AppSpacing.containerMargin] padding and no [LayoutBuilder].
class DesktopScrollPadding extends StatelessWidget {
  const DesktopScrollPadding({
    super.key,
    required this.builder,
    this.maxWidth = DesktopContentFrame.defaultMaxWidth,
    this.minHorizontalPadding = AppSpacing.containerMargin,
    this.top = AppSpacing.containerMargin,
    this.bottom = AppSpacing.containerMargin,
    this.enabled,
  });

  final Widget Function(BuildContext context, EdgeInsets padding) builder;
  final double maxWidth;
  final double minHorizontalPadding;
  final double top;
  final double bottom;

  /// Overrides platform detection in tests. Defaults to
  /// [PlatformSupport.isWindows].
  final bool? enabled;

  @override
  Widget build(BuildContext context) {
    final bool active = enabled ?? PlatformSupport.isWindows;
    if (!active) {
      return builder(
        context,
        EdgeInsets.fromLTRB(
          minHorizontalPadding,
          top,
          minHorizontalPadding,
          bottom,
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = DesktopContentFrame.scrollPadding(
          viewportWidth: constraints.maxWidth,
          maxWidth: maxWidth,
          minHorizontalPadding: minHorizontalPadding,
          top: top,
          bottom: bottom,
          enabled: true,
        );
        return builder(context, padding);
      },
    );
  }
}

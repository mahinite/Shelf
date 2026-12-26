import 'package:flutter/material.dart';

import '../platform/platform_support.dart';
import '../theme/shelf_colors.dart';

/// Adds Android pull-to-refresh around library list scrollables while leaving
/// Windows scrolling behavior unchanged.
///
/// Use [scrollPhysics] on [ListView]s and [centeredScrollable] on empty/error
/// views so short and empty lists remain pull-to-refreshable on Android without
/// introducing nested scrollables.
class ShelfRefreshContainer extends StatelessWidget {
  const ShelfRefreshContainer({
    super.key,
    required this.onRefresh,
    required this.child,
    this.enabled,
  });

  /// Invoked when the user pulls down on Android. Must return the real refresh
  /// [Future] so the indicator remains active until loading finishes.
  final Future<void> Function() onRefresh;

  /// The scrollable subtree to wrap.
  final Widget child;

  /// Overrides platform detection in tests. Defaults to
  /// [PlatformSupport.isAndroid].
  final bool? enabled;

  /// Returns [AlwaysScrollableScrollPhysics] when pull-to-refresh is enabled
  /// so short and empty lists can still be pulled down.
  static ScrollPhysics? scrollPhysics({bool? enabled}) {
    final active = enabled ?? PlatformSupport.isAndroid;
    return active ? const AlwaysScrollableScrollPhysics() : null;
  }

  /// Wraps a centered empty or error state in a non-nested scrollable that
  /// fills the viewport height when pull-to-refresh is enabled, preserving a
  /// plain [Center] on Windows.
  static Widget centeredScrollable({
    required Widget child,
    bool? enabled,
  }) {
    final active = enabled ?? PlatformSupport.isAndroid;
    if (!active) {
      return Center(child: child);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight:
                  constraints.hasBoundedHeight ? constraints.maxHeight : 0,
              minWidth: constraints.hasBoundedWidth ? constraints.maxWidth : 0,
            ),
            child: Center(child: child),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = enabled ?? PlatformSupport.isAndroid;
    if (!active) {
      return child;
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      color: context.colors.accent,
      backgroundColor: context.colors.surface,
      child: child,
    );
  }
}

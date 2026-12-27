import 'package:flutter/widgets.dart';

import '../tabs/desktop_tab_controller.dart';

/// Exposes the owning [DesktopTabController] to descendants inside the Windows
/// tab shell (such as [AppScaffold] Settings actions and `ChapterScreen` PDF
/// opening) without affecting Android or standalone screen tests.
class DesktopTabScope extends InheritedWidget {
  const DesktopTabScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final DesktopTabController controller;

  /// Returns the nearest [DesktopTabController] without registering a rebuild
  /// dependency, keeping callers safe inside tap/async event handlers.
  static DesktopTabController? maybeOf(BuildContext context) {
    return context
        .getInheritedWidgetOfExactType<DesktopTabScope>()
        ?.controller;
  }

  @override
  bool updateShouldNotify(DesktopTabScope oldWidget) =>
      controller != oldWidget.controller;
}

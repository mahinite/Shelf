import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/core/services/library_refresh.dart';
import 'package:shelf/core/services/list_load_controller.dart';
import 'package:shelf/core/theme/app_text_styles.dart';
import 'package:shelf/core/theme/app_theme.dart';
import 'package:shelf/core/theme/shelf_colors.dart';
import 'package:shelf/core/widgets/shelf_refresh_container.dart';

/// Minimal test harness matching the 4 hierarchy screens' pull-to-refresh
/// wiring: [ListLoadController] + [ShelfRefreshContainer] + optional
/// [LibraryRefreshBus].
class _FakeLibraryList extends StatefulWidget {
  const _FakeLibraryList({
    required this.controller,
    required this.refreshEnabled,
    this.emptyLabel = 'No items yet.',
    this.bus,
    this.onLoadCall,
    this.onFailedWithExisting,
  });

  final ListLoadController<String> controller;
  final bool refreshEnabled;
  final String emptyLabel;
  final LibraryRefreshBus? bus;
  final void Function(bool useCache)? onLoadCall;
  final VoidCallback? onFailedWithExisting;

  @override
  State<_FakeLibraryList> createState() => _FakeLibraryListState();
}

class _FakeLibraryListState extends State<_FakeLibraryList> {
  @override
  void initState() {
    super.initState();
    widget.bus?.addListener(_onBusChanged);
    _load();
  }

  @override
  void dispose() {
    widget.bus?.removeListener(_onBusChanged);
    super.dispose();
  }

  void _onBusChanged() {
    final event = widget.bus?.lastEvent;
    if (event == null || event.source == this) return;
    _load(useCache: false);
  }

  Future<void> _load({bool useCache = true}) async {
    widget.onLoadCall?.call(useCache);
    final failedWithExisting = await widget.controller.load(
      isMounted: () => mounted,
      onChanged: () => setState(() {}),
      errorPrefix: 'Could not load items.',
      useCache: useCache,
    );
    if (failedWithExisting && !useCache && mounted) {
      widget.onFailedWithExisting?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final loader = widget.controller;
    if (loader.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (loader.error != null) {
      return ShelfRefreshContainer(
        enabled: widget.refreshEnabled,
        onRefresh: () => _load(useCache: false),
        child: ShelfRefreshContainer.centeredScrollable(
          enabled: widget.refreshEnabled,
          child: Text(loader.error!, textAlign: TextAlign.center),
        ),
      );
    }

    if (loader.items.isEmpty) {
      return ShelfRefreshContainer(
        enabled: widget.refreshEnabled,
        onRefresh: () => _load(useCache: false),
        child: ShelfRefreshContainer.centeredScrollable(
          enabled: widget.refreshEnabled,
          child: Text(widget.emptyLabel),
        ),
      );
    }

    return ShelfRefreshContainer(
      enabled: widget.refreshEnabled,
      onRefresh: () => _load(useCache: false),
      child: ListView.separated(
        physics: ShelfRefreshContainer.scrollPhysics(
          enabled: widget.refreshEnabled,
        ),
        itemCount: loader.items.length,
        separatorBuilder: (_, __) => const Divider(),
        itemBuilder: (context, index) => ListTile(
          title: Text(loader.items[index]),
        ),
      ),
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

ListLoadController<String> _makeController({
  required Future<List<String>> Function() fetchRemote,
  Future<List<Map<String, dynamic>>?> Function()? readCache,
}) {
  return ListLoadController<String>(
    readCache: readCache ?? () async => null,
    writeCache: (_) async {},
    fetchRemote: fetchRemote,
    fromJson: (json) => json['name'] as String,
    toJson: (value) => {'name': value},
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

  group('ShelfRefreshContainer Android pull-to-refresh', () {
    testWidgets('pull-to-refresh triggers a fresh fetch with useCache: false',
        (tester) async {
      final useCacheCalls = <bool>[];
      var cacheReads = 0;
      var remoteItems = ['Room A', 'Room B'];

      final controller = _makeController(
        readCache: () async {
          cacheReads++;
          return [
            {'name': 'Stale Room'},
          ];
        },
        fetchRemote: () async => List.of(remoteItems),
      );

      await tester.pumpWidget(
        _wrapApp(
          child: _FakeLibraryList(
            controller: controller,
            refreshEnabled: true,
            onLoadCall: useCacheCalls.add,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(useCacheCalls, equals([true]));
      expect(cacheReads, equals(1));
      expect(find.text('Room A'), findsOneWidget);

      remoteItems = ['Room A', 'Room B', 'Room C'];
      await tester.drag(find.byType(ListView), const Offset(0, 300));
      await tester.pumpAndSettle();

      expect(useCacheCalls, equals([true, false]));
      expect(cacheReads, equals(1));
      expect(find.text('Room C'), findsOneWidget);
    });

    testWidgets('empty list can be pulled to refresh', (tester) async {
      var remoteItems = <String>[];
      final useCacheCalls = <bool>[];

      final controller = _makeController(
        fetchRemote: () async => List.of(remoteItems),
      );

      await tester.pumpWidget(
        _wrapApp(
          child: _FakeLibraryList(
            controller: controller,
            refreshEnabled: true,
            emptyLabel: 'No subjects yet.',
            onLoadCall: useCacheCalls.add,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No subjects yet.'), findsOneWidget);

      remoteItems = ['Physics'];
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, 300),
      );
      await tester.pumpAndSettle();

      expect(useCacheCalls, equals([true, false]));
      expect(find.text('No subjects yet.'), findsNothing);
      expect(find.text('Physics'), findsOneWidget);
    });

    testWidgets('short single-item list can be pulled to refresh',
        (tester) async {
      var remoteItems = ['Only One Chapter'];
      final useCacheCalls = <bool>[];

      final controller = _makeController(
        fetchRemote: () async => List.of(remoteItems),
      );

      await tester.pumpWidget(
        _wrapApp(
          child: _FakeLibraryList(
            controller: controller,
            refreshEnabled: true,
            onLoadCall: useCacheCalls.add,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Only One Chapter'), findsOneWidget);

      remoteItems = ['Only One Chapter', 'Chapter Two'];
      await tester.drag(find.byType(ListView), const Offset(0, 300));
      await tester.pumpAndSettle();

      expect(useCacheCalls, equals([true, false]));
      expect(find.text('Chapter Two'), findsOneWidget);
    });

    testWidgets('indicator stays active until the fetch future completes',
        (tester) async {
      var fetchCount = 0;
      final pendingRefresh = Completer<List<String>>();

      final controller = _makeController(
        fetchRemote: () {
          fetchCount++;
          if (fetchCount == 1) {
            return Future.value(['Initial Doc']);
          }
          return pendingRefresh.future;
        },
      );

      await tester.pumpWidget(
        _wrapApp(
          child: _FakeLibraryList(
            controller: controller,
            refreshEnabled: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Initial Doc'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, 300));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // Still waiting on the network future: spinner remains visible and
      // existing content stays on screen.
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      expect(find.text('Initial Doc'), findsOneWidget);

      pendingRefresh.complete(['Updated Doc']);
      await tester.pumpAndSettle();

      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(find.text('Updated Doc'), findsOneWidget);
    });

    testWidgets('failed refresh preserves existing content and notifies caller',
        (tester) async {
      var shouldFail = false;
      var nonDisruptiveFailures = 0;

      final controller = _makeController(
        fetchRemote: () async {
          if (shouldFail) {
            throw Exception('Network unavailable');
          }
          return ['Saved Document'];
        },
      );

      await tester.pumpWidget(
        _wrapApp(
          child: _FakeLibraryList(
            controller: controller,
            refreshEnabled: true,
            onFailedWithExisting: () => nonDisruptiveFailures++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Saved Document'), findsOneWidget);

      shouldFail = true;
      await tester.drag(find.byType(ListView), const Offset(0, 300));
      await tester.pumpAndSettle();

      expect(nonDisruptiveFailures, equals(1));
      expect(find.text('Saved Document'), findsOneWidget);
      expect(find.textContaining('Could not load items.'), findsNothing);
      expect(find.byType(RefreshProgressIndicator), findsNothing);
    });

    testWidgets('error state can be pulled to refresh and recover',
        (tester) async {
      var shouldFail = true;

      final controller = _makeController(
        fetchRemote: () async {
          if (shouldFail) {
            throw Exception('Offline');
          }
          return ['Recovered Room'];
        },
      );

      await tester.pumpWidget(
        _wrapApp(
          child: _FakeLibraryList(
            controller: controller,
            refreshEnabled: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not load items.'), findsOneWidget);

      shouldFail = false;
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, 300),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not load items.'), findsNothing);
      expect(find.text('Recovered Room'), findsOneWidget);
    });

    testWidgets('disabled mode preserves Windows behavior with no indicator',
        (tester) async {
      final controller = _makeController(
        fetchRemote: () async => ['Windows Item'],
      );

      await tester.pumpWidget(
        _wrapApp(
          child: _FakeLibraryList(
            controller: controller,
            refreshEnabled: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(RefreshIndicator), findsNothing);
      expect(
        ShelfRefreshContainer.scrollPhysics(enabled: false),
        isNull,
      );
      expect(
        ShelfRefreshContainer.scrollPhysics(enabled: true),
        isA<AlwaysScrollableScrollPhysics>(),
      );
    });

    testWidgets('uses theme-aware accent and surface colors in both modes',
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
              child: ShelfRefreshContainer(
                enabled: true,
                onRefresh: () async {},
                child: ListView(
                  physics: ShelfRefreshContainer.scrollPhysics(enabled: true),
                  children: const [Text('Item')],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final indicator = tester.widget<RefreshIndicator>(
          find.byType(RefreshIndicator),
        );
        expect(
          indicator.color,
          equals(entry.value.colors.accent),
          reason: '${entry.key} RefreshIndicator color should use accent',
        );
        expect(
          indicator.backgroundColor,
          equals(entry.value.colors.surface),
          reason:
              '${entry.key} RefreshIndicator background should use surface',
        );
      }
    });

    testWidgets(
        'automatic refresh bus still updates list and newer response wins',
        (tester) async {
      final bus = LibraryRefreshBus();
      var callCount = 0;
      final pullCompleter = Completer<List<String>>();
      final busCompleter = Completer<List<String>>();

      final controller = _makeController(
        fetchRemote: () {
          callCount++;
          if (callCount == 1) return Future.value(['Initial']);
          if (callCount == 2) return pullCompleter.future;
          return busCompleter.future;
        },
      );

      await tester.pumpWidget(
        _wrapApp(
          child: _FakeLibraryList(
            controller: controller,
            refreshEnabled: true,
            bus: bus,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Initial'), findsOneWidget);

      // Start a pull-to-refresh.
      await tester.drag(find.byType(ListView), const Offset(0, 300));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(callCount, equals(2));

      // While pull is in flight, an automatic mutation refresh fires.
      bus.notify(
        const LibraryChangeEvent.documentCreated(chapterId: 'ch-1'),
        source: Object(),
      );
      await tester.pump();
      expect(callCount, equals(3));

      // Newer automatic refresh resolves first.
      busCompleter.complete(['Fresh After Mutation']);
      await tester.pump();
      expect(find.text('Fresh After Mutation'), findsOneWidget);

      // Older pull response finishes late and must not overwrite newer data.
      pullCompleter.complete(['Stale Pull Result']);
      await tester.pumpAndSettle();

      expect(find.text('Fresh After Mutation'), findsOneWidget);
      expect(find.text('Stale Pull Result'), findsNothing);
    });
  });
}

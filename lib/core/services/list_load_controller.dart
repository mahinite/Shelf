/// Coordinates stale-while-revalidate loading with race protection for
/// hierarchy list screens.
///
/// Guarantees:
/// - Only initial loads (`useCache: true` and no live items yet) hydrate from
///   disk cache so refreshes never flash stale data over newer in-memory lists.
/// - Older in-flight responses are discarded if a newer load started later.
/// - Failed refreshes preserve existing displayed items instead of clearing them.
class ListLoadController<T> {
  ListLoadController({
    required this.readCache,
    required this.writeCache,
    required this.fetchRemote,
    required this.fromJson,
    required this.toJson,
  });

  final Future<List<Map<String, dynamic>>?> Function() readCache;
  final Future<void> Function(List<Map<String, dynamic>> items) writeCache;
  final Future<List<T>> Function() fetchRemote;
  final T Function(Map<String, dynamic> json) fromJson;
  final Map<String, dynamic> Function(T item) toJson;

  List<T> items = [];
  bool isLoading = true;
  String? error;

  bool _hasLoadedLive = false;
  int _loadVersion = 0;

  /// Loads list data, calling [onChanged] whenever visible state updates.
  ///
  /// Returns `true` if a refresh failed while keeping previously displayed
  /// items (allowing callers to show non-disruptive feedback).
  Future<bool> load({
    required bool Function() isMounted,
    required void Function() onChanged,
    required String errorPrefix,
    bool useCache = true,
  }) async {
    final requestId = ++_loadVersion;

    if (useCache && !_hasLoadedLive && items.isEmpty) {
      final cached = await readCache();
      if (!isMounted() || requestId != _loadVersion) return false;

      if (cached != null) {
        items = cached.map(fromJson).toList();
        isLoading = false;
        error = null;
        onChanged();
      }
    }

    try {
      final remote = await fetchRemote();
      if (!isMounted() || requestId != _loadVersion) return false;

      items = remote;
      _hasLoadedLive = true;
      isLoading = false;
      error = null;
      onChanged();

      await writeCache(remote.map(toJson).toList());
      return false;
    } catch (e) {
      if (!isMounted() || requestId != _loadVersion) return false;

      if (items.isNotEmpty) {
        isLoading = false;
        onChanged();
        return true;
      }

      error = '$errorPrefix\n$e';
      isLoading = false;
      onChanged();
      return false;
    }
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/navigation/shelf_page_route.dart';
import '../../../core/platform/platform_support.dart';
import '../../../core/services/cache_service.dart';
import '../../../core/services/haptic_service.dart';
import '../../../core/services/library_refresh.dart';
import '../../../core/services/list_load_controller.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/shelf_colors.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/desktop_breadcrumbs.dart';
import '../../../core/widgets/desktop_content_frame.dart';
import '../../../core/widgets/desktop_selectable_item.dart';
import '../../../core/widgets/rename_delete_sheet.dart';
import '../../../core/widgets/shelf_refresh_container.dart';
import '../../rooms/widgets/room_card.dart';
import '../../rooms/screens/room_screen.dart';
import '../../rooms/models/room.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final ListLoadController<Room> _loader;
  bool _needsRefresh = false;
  String? _selectedRoomId;

  List<Room> get _rooms => _loader.items;
  bool get _isLoading => _loader.isLoading;
  String? get _error => _loader.error;

  @override
  void initState() {
    super.initState();
    _loader = ListLoadController<Room>(
      readCache: () => CacheService.instance.readList('rooms'),
      writeCache: (items) => CacheService.instance.writeList('rooms', items),
      fetchRemote: _loadRooms,
      fromJson: Room.fromJson,
      toJson: (r) => r.toJson(),
    );
    LibraryRefreshBus.instance.addListener(_onLibraryChanged);
    _load();
  }

  @override
  void dispose() {
    LibraryRefreshBus.instance.removeListener(_onLibraryChanged);
    super.dispose();
  }

  void _onLibraryChanged() {
    final event = LibraryRefreshBus.instance.lastEvent;
    if (event == null || event.source == this) return;
    if (event.kind != LibraryChangeKind.room &&
        event.kind != LibraryChangeKind.subject) {
      return;
    }

    if (!mounted) return;
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? false;
    if (isCurrent) {
      _needsRefresh = false;
      _load(useCache: false);
    } else {
      _needsRefresh = true;
    }
  }

  void _pruneSelection() {
    if (_selectedRoomId != null &&
        !_rooms.any((r) => r.id == _selectedRoomId)) {
      _selectedRoomId = null;
    }
  }

  void _selectRoom(String roomId) {
    if (_selectedRoomId == roomId) return;
    setState(() => _selectedRoomId = roomId);
  }

  void _clearRoomSelection() {
    if (_selectedRoomId == null) return;
    setState(() => _selectedRoomId = null);
  }

  Future<void> _load({bool useCache = true}) async {
    final failedWithExistingData = await _loader.load(
      isMounted: () => mounted,
      onChanged: () {
        _pruneSelection();
        setState(() {});
      },
      errorPrefix: 'Could not load your study rooms.\n',
      useCache: useCache,
    );
    if (failedWithExistingData && !useCache && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Couldn\'t refresh study rooms. Showing saved data.'),
        ),
      );
    }
  }

  Future<List<Room>> _loadRooms() async {
    final supabase = Supabase.instance.client;
    final user = supabase.auth.currentUser;

    if (user == null) {
      throw Exception('No authenticated user.');
    }

    if (kDebugMode) {
      debugPrint('LOAD ROOMS: session exists = ${supabase.auth.currentSession != null}');
    }

    final response = await supabase
        .from('rooms')
        .select(
          'id, name, created_by, created_at, '
          'subjects(count), '
          'room_members!inner(user_id)',
        )
        .eq('room_members.user_id', user.id)
        .order('created_at', ascending: true);

    return (response as List).map((json) => Room.fromJson(json)).toList();
  }

  Future<void> _createRoom() async {
    if (kDebugMode) debugPrint('CREATE ROOM: started');

    final controller = TextEditingController();

    final name = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('New Study Room'),
          content: TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              hintText: 'Room name',
            ),
            onSubmitted: (value) {
              final trimmed = value.trim();

              if (trimmed.isNotEmpty) {
                Navigator.of(context).pop(trimmed);
              }
            },
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final trimmed = controller.text.trim();

                if (trimmed.isNotEmpty) {
                  HapticService.instance.action();
                  Navigator.of(context).pop(trimmed);
                }
              },
              child: const Text('Create'),
            ),
          ],
        );
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.dispose();
    });

    if (name == null || name.isEmpty) {
      if (kDebugMode) debugPrint('CREATE ROOM: cancelled');
      return;
    }

    if (kDebugMode) debugPrint('CREATE ROOM: checking auth');

    try {
      final supabase = Supabase.instance.client;

      final user = supabase.auth.currentUser;

      if (user == null) {
        if (kDebugMode) debugPrint('CREATE ROOM: NO USER');
        throw Exception('No authenticated user.');
      }

      final session = supabase.auth.currentSession;

      if (kDebugMode) {
        debugPrint('CREATE ROOM: session exists = ${session != null}');
      }

      if (session == null) {
        throw Exception('No active Supabase session.');
      }

      if (session.isExpired) {
        if (kDebugMode) debugPrint('CREATE ROOM: session is expired');
        throw Exception('Supabase session has expired.');
      }

      if (kDebugMode) debugPrint('CREATE ROOM: attempting rooms INSERT');

      final room = await supabase
          .from('rooms')
          .insert({
            'name': name,
            'created_by': user.id,
          })
          .select()
          .single();

      if (kDebugMode) debugPrint('CREATE ROOM: adding room member');

      await supabase.from('room_members').insert({
        'room_id': room['id'],
        'user_id': user.id,
      });

      if (kDebugMode) debugPrint('CREATE ROOM: member created');

      if (!mounted) return;

      _load(useCache: false);

      if (kDebugMode) debugPrint('CREATE ROOM: complete');
    } catch (error) {
      if (kDebugMode) debugPrint('CREATE ROOM ERROR: ${error.runtimeType}');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not create room.\n$error',
          ),
        ),
      );
    }
  }

  Future<void> _renameRoom(Room room, String newName) async {
    try {
      await Supabase.instance.client
          .from('rooms')
          .update({'name': newName}).eq('id', room.id);

      if (!mounted) return;

      _load(useCache: false);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Room renamed to $newName')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not rename room.\n$error')),
      );
    }
  }

  Future<void> _deleteRoom(Room room) async {
    try {
      final result = await Supabase.instance.client.from('rooms').delete().eq('id', room.id).select();

      if (!mounted) return;

      if (result.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('You don\'t have permission to delete this room')),
        );
        return;
      }

      _load(useCache: false);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Room deleted')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete room.\n$error')),
      );
    }
  }

  Future<void> _joinRoomByCode() async {
    final controller = TextEditingController();

    final code = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Join Room'),
          content: TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              hintText: 'Invite code',
              labelText: 'Invite Code',
            ),
            onSubmitted: (value) {
              final trimmed = value.trim().toUpperCase();
              if (trimmed.isNotEmpty) {
                Navigator.of(context).pop(trimmed);
              }
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final trimmed = controller.text.trim().toUpperCase();
                if (trimmed.isNotEmpty) {
                  HapticService.instance.action();
                  Navigator.of(context).pop(trimmed);
                }
              },
              child: const Text('Join'),
            ),
          ],
        );
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.dispose();
    });

    if (code == null || code.isEmpty) {
      return;
    }

    try {
      final response = await Supabase.instance.client.rpc(
        'join_room_by_code',
        params: {'code': code},
      );

      if (!mounted) return;

      // join_room_by_code returns a single room object (not a list)
      if (kDebugMode) {
        debugPrint('join_room_by_code returned ${response == null ? 'null' : 'room'}');
      }
      if (response == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invalid invite code')),
        );
        return;
      }
      final room = Room.fromJson(response as Map<String, dynamic>);

      _needsRefresh = false;
      _load(useCache: false);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Joined "${room.name}"')),
        );

        final leftRoom = await Navigator.of(context).push<bool>(
          buildShelfPageRoute<bool>(
            settings: RouteSettings(name: ShelfRoutes.room(room.id)),
            builder: (_) => RoomScreen(room: room),
          ),
        );

        if (mounted && (leftRoom == true || _needsRefresh)) {
          _needsRefresh = false;
          _load(useCache: false);
        }
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not join room: $e')),
      );
    }
  }

  void _showRoomActions(Room room, {Offset? globalPosition}) {
    final currentUserId = Supabase.instance.client.auth.currentUser?.id;
    final isCreator = currentUserId == room.createdBy;
    final onRename =
        isCreator ? (String newName) => _renameRoom(room, newName) : null;
    final onDelete = isCreator ? () => _deleteRoom(room) : null;

    if (PlatformSupport.isWindows && globalPosition != null) {
      showLibraryItemContextMenu(
        context: context,
        globalPosition: globalPosition,
        currentName: room.name,
        itemType: 'Room',
        hasChildren: true,
        onRename: onRename,
        onDelete: onDelete,
      );
      return;
    }

    showRenameDeleteSheet(
      context: context,
      currentName: room.name,
      itemType: 'Room',
      hasChildren: true,
      onRename: onRename,
      onDelete: onDelete,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'Shelf',
      breadcrumbs: const [BreadcrumbItem(label: 'Home')],
      body: Stack(
        children: [
          if (_isLoading)
            const Center(
              child: CircularProgressIndicator(),
            )
          else if (_error != null)
            ShelfRefreshContainer(
              onRefresh: () => _load(useCache: false),
              child: ShelfRefreshContainer.centeredScrollable(
                child: DesktopContentFrame(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.containerMargin,
                    ),
                    child: Text(
                      _error!,
                      style: context.textStyles.body(context.colors),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            )
          else
            DesktopClearSelectionArea(
              onClear: _clearRoomSelection,
              child: DesktopScrollPadding(
                builder: (context, padding) => ShelfRefreshContainer(
                  onRefresh: () => _load(useCache: false),
                  child: ListView(
                    physics: ShelfRefreshContainer.scrollPhysics(),
                    padding: padding,
                    children: [
                Text(
                  'Good to see you',
                  style: context.textStyles.largeTitle(context.colors),
                ),
                const SizedBox(height: AppSpacing.xl),
                Text(
                  'Your Study Rooms',
                  style: context.textStyles.sectionTitle(context.colors),
                ),
                const SizedBox(height: AppSpacing.md),
                if (_rooms.isEmpty)
                  const Text('No study rooms yet.')
                else
                  for (final room in _rooms) ...[
                    RoomCard(
                      key: ValueKey(room.id),
                      room: room,
                      selected: _selectedRoomId == room.id,
                      onSelect: () => _selectRoom(room.id),
                      onTap: () async {
                        HapticService.instance.open();
                        final leftRoom = await Navigator.of(context).push<bool>(
                          buildShelfPageRoute<bool>(
                            settings: RouteSettings(
                              name: ShelfRoutes.room(room.id),
                            ),
                            builder: (_) => RoomScreen(
                              room: room,
                            ),
                          ),
                        );
                        if (mounted && (leftRoom == true || _needsRefresh)) {
                          _needsRefresh = false;
                          _load(useCache: false);
                        }
                      },
                      onLongPress: () {
                        HapticService.instance.longPress();
                        _showRoomActions(room);
                      },
                      onSecondaryTap: () => _showRoomActions(room),
                      onSecondaryTapAt: (pos) =>
                          _showRoomActions(room, globalPosition: pos),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                const SizedBox(height: 80),
              ],
                  ),
                ),
              ),
            ),
          Positioned(
            right: AppSpacing.containerMargin,
            bottom: AppSpacing.containerMargin,
            child: FloatingActionButton(
              onPressed: _createRoom,
              child: const Icon(Icons.add),
            ),
          ),
          Positioned(
            right: AppSpacing.containerMargin * 3 + 56, // FAB width + margin
            bottom: AppSpacing.containerMargin,
            child: FloatingActionButton.small(
              onPressed: _joinRoomByCode,
              heroTag: 'joinRoomFab',
              child: const Icon(Icons.login),
            ),
          ),
        ],
      ),
    );
  }
}

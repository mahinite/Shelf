import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/room.dart';
import '../../../core/navigation/shelf_page_route.dart';
import '../../../core/platform/platform_support.dart';
import '../../../core/services/cache_service.dart';
import '../../../core/services/haptic_service.dart';
import '../../../core/services/library_refresh.dart';
import '../../../core/services/list_load_controller.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/desktop_breadcrumbs.dart';
import '../../../core/widgets/desktop_content_frame.dart';
import '../../../core/widgets/desktop_selectable_item.dart';
import '../../../core/widgets/rename_delete_sheet.dart';
import '../../../core/widgets/shelf_refresh_container.dart';
import '../../subjects/models/subject.dart';
import '../../subjects/widgets/subject_list_item.dart';
import '../../subjects/screens/subject_screen.dart';
import 'room_members_screen.dart';

class RoomScreen extends StatefulWidget {
  const RoomScreen({
    super.key,
    required this.room,
  });

  final Room room;

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  late final ListLoadController<Subject> _loader;
  bool _needsRefresh = false;
  String? _selectedSubjectId;

  List<Subject> get _subjects => _loader.items;
  bool get _isLoading => _loader.isLoading;
  String? get _error => _loader.error;

  @override
  void initState() {
    super.initState();
    final cacheKey = 'subjects_${widget.room.id}';
    _loader = ListLoadController<Subject>(
      readCache: () => CacheService.instance.readList(cacheKey),
      writeCache: (items) => CacheService.instance.writeList(cacheKey, items),
      fetchRemote: _loadSubjects,
      fromJson: Subject.fromJson,
      toJson: (s) => s.toJson(),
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
    final relevant = (event.kind == LibraryChangeKind.room ||
            event.kind == LibraryChangeKind.subject ||
            event.kind == LibraryChangeKind.chapter) &&
        (event.roomId == null || event.roomId == widget.room.id);
    if (!relevant) return;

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
    if (_selectedSubjectId != null &&
        !_subjects.any((s) => s.id == _selectedSubjectId)) {
      _selectedSubjectId = null;
    }
  }

  void _selectSubject(String subjectId) {
    if (_selectedSubjectId == subjectId) return;
    setState(() => _selectedSubjectId = subjectId);
  }

  void _clearSubjectSelection() {
    if (_selectedSubjectId == null) return;
    setState(() => _selectedSubjectId = null);
  }

  Future<void> _load({bool useCache = true}) async {
    final failedWithExistingData = await _loader.load(
      isMounted: () => mounted,
      onChanged: () {
        _pruneSelection();
        setState(() {});
      },
      errorPrefix: 'Could not load subjects.',
      useCache: useCache,
    );
    if (failedWithExistingData && !useCache && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Couldn\'t refresh subjects. Showing saved data.'),
        ),
      );
    }
  }

  Future<List<Subject>> _loadSubjects() async {
    final data = await Supabase.instance.client
        .from('subjects')
        .select('*, chapters(count)')
        .eq('room_id', widget.room.id)
        .order('position', ascending: true);

    return (data as List).map((json) => Subject.fromJson(json)).toList();
  }

  Future<void> _createSubject() async {
    final controller = TextEditingController();

    final name = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('New Subject'),
          content: TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              hintText: 'Subject name',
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
              onPressed: () => Navigator.of(context).pop(),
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
      return;
    }

    try {
      final nextPosition = await _nextSubjectPosition();

      await Supabase.instance.client.from('subjects').insert({
        'room_id': widget.room.id,
        'name': name,
        'position': nextPosition,
      });

      if (!mounted) return;

      _load(useCache: false);
      LibraryRefreshBus.instance.notify(
        LibraryChangeEvent.subject(roomId: widget.room.id),
        source: this,
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not create subject.\n$error'),
        ),
      );
    }
  }

  Future<int> _nextSubjectPosition() async {
    final data = await Supabase.instance.client
        .from('subjects')
        .select('position')
        .eq('room_id', widget.room.id)
        .order('position', ascending: false)
        .limit(1);

    if (data.isEmpty) {
      return 0;
    }

    return (data.first['position'] as int) + 1;
  }

  Future<void> _renameSubject(Subject subject, String newName) async {
    try {
      await Supabase.instance.client
          .from('subjects')
          .update({'name': newName}).eq('id', subject.id);

      if (!mounted) return;

      _load(useCache: false);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Subject renamed to $newName')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not rename subject.\n$error')),
      );
    }
  }

  Future<void> _deleteSubject(Subject subject) async {
    try {
      final result = await Supabase.instance.client
          .from('subjects')
          .delete()
          .eq('id', subject.id)
          .select();

      if (!mounted) return;

      if (result.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('You don\'t have permission to delete this subject')),
        );
        return;
      }

      _load(useCache: false);
      LibraryRefreshBus.instance.notify(
        LibraryChangeEvent.subject(
          roomId: widget.room.id,
          subjectId: subject.id,
        ),
        source: this,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Subject deleted')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete subject.\n$error')),
      );
    }
  }

  void _showSubjectActions(Subject subject, {Offset? globalPosition}) {
    final currentUserId = Supabase.instance.client.auth.currentUser?.id;
    final isRoomCreator = currentUserId == widget.room.createdBy;
    Future<void> onRename(String newName) => _renameSubject(subject, newName);
    final onDelete = isRoomCreator ? () => _deleteSubject(subject) : null;

    if (PlatformSupport.isWindows && globalPosition != null) {
      showLibraryItemContextMenu(
        context: context,
        globalPosition: globalPosition,
        currentName: subject.name,
        itemType: 'Subject',
        hasChildren: true,
        onRename: onRename, // rename is allowed for all members
        onDelete: onDelete,
      );
      return;
    }

    showRenameDeleteSheet(
      context: context,
      currentName: subject.name,
      itemType: 'Subject',
      hasChildren: true,
      onRename: onRename, // rename is allowed for all members
      onDelete: onDelete,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: widget.room.name,
      showBackButton: true,
      breadcrumbs: [
        BreadcrumbItem(
          label: 'Home',
          onTap: () => ShelfRoutes.popToHome(context),
        ),
        BreadcrumbItem(label: widget.room.name),
      ],
      actions: [
        IconButton(
          icon: const Icon(Icons.people_outline),
          onPressed: () async {
            if (!mounted) return;
            final navigator = Navigator.of(context);
            final leftRoom = await navigator.push<bool>(
              MaterialPageRoute(
                builder: (_) => RoomMembersScreen(room: widget.room),
              ),
            );
            if (leftRoom == true && mounted) {
              navigator.pop(true); // Propagate leave signal to Home
            }
          },
        ),
      ],
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ShelfRefreshContainer(
                  onRefresh: () => _load(useCache: false),
                  child: ShelfRefreshContainer.centeredScrollable(
                    child: DesktopContentFrame(
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                )
              : Stack(
                  children: [
                    if (_subjects.isEmpty)
                      ShelfRefreshContainer(
                        onRefresh: () => _load(useCache: false),
                        child: ShelfRefreshContainer.centeredScrollable(
                          child: const Text('No subjects yet.'),
                        ),
                      )
                    else
                      DesktopClearSelectionArea(
                        onClear: _clearSubjectSelection,
                        child: DesktopScrollPadding(
                          builder: (context, padding) => ShelfRefreshContainer(
                            onRefresh: () => _load(useCache: false),
                            child: ListView.separated(
                              physics: ShelfRefreshContainer.scrollPhysics(),
                              padding: padding,
                              itemCount: _subjects.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: AppSpacing.md),
                          itemBuilder: (context, index) {
                            final subject = _subjects[index];

                            return SubjectListItem(
                              key: ValueKey(subject.id),
                              subject: subject,
                              selected: _selectedSubjectId == subject.id,
                              onSelect: () => _selectSubject(subject.id),
                              onTap: () async {
                                HapticService.instance.open();
                                await Navigator.of(context).push(
                                  buildShelfPageRoute(
                                    settings: RouteSettings(
                                      name: ShelfRoutes.subject(subject.id),
                                    ),
                                    builder: (_) => SubjectScreen(
                                      subject: subject,
                                      roomCreatedBy: widget.room.createdBy,
                                      roomName: widget.room.name,
                                    ),
                                  ),
                                );
                                if (mounted && _needsRefresh) {
                                  _needsRefresh = false;
                                  _load(useCache: false);
                                }
                              },
                              onLongPress: () {
                                HapticService.instance.longPress();
                                _showSubjectActions(subject);
                              },
                              onSecondaryTap: () => _showSubjectActions(subject),
                              onSecondaryTapAt: (pos) => _showSubjectActions(
                                subject,
                                globalPosition: pos,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                    Positioned(
                      right: AppSpacing.containerMargin,
                      bottom: AppSpacing.containerMargin,
                      child: FloatingActionButton(
                        onPressed: _createSubject,
                        child: const Icon(Icons.add),
                      ),
                    ),
                  ],
                ),
    );
  }
}

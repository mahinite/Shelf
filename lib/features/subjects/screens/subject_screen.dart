import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/subject.dart';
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
import '../../../core/widgets/tactile.dart';
import '../../chapters/models/chapter.dart';
import '../../chapters/screens/chapter_screen.dart';

class SubjectScreen extends StatefulWidget {
  const SubjectScreen({
    super.key,
    required this.subject,
    required this.roomCreatedBy,
    this.roomName,
  });

  final Subject subject;
  final String roomCreatedBy;
  final String? roomName;

  @override
  State<SubjectScreen> createState() => _SubjectScreenState();
}

class _SubjectScreenState extends State<SubjectScreen> {
  late final ListLoadController<Chapter> _loader;
  bool _needsRefresh = false;
  String? _selectedChapterId;

  List<Chapter> get _chapters => _loader.items;
  bool get _isLoading => _loader.isLoading;
  String? get _error => _loader.error;

  @override
  void initState() {
    super.initState();
    final cacheKey = 'chapters_${widget.subject.id}';
    _loader = ListLoadController<Chapter>(
      readCache: () => CacheService.instance.readList(cacheKey),
      writeCache: (items) => CacheService.instance.writeList(cacheKey, items),
      fetchRemote: _loadChapters,
      fromJson: Chapter.fromJson,
      toJson: (c) => c.toJson(),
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
    final relevant = (event.kind == LibraryChangeKind.subject ||
            event.kind == LibraryChangeKind.chapter) &&
        (event.subjectId == null || event.subjectId == widget.subject.id);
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
    if (_selectedChapterId != null &&
        !_chapters.any((c) => c.id == _selectedChapterId)) {
      _selectedChapterId = null;
    }
  }

  void _selectChapter(String chapterId) {
    if (_selectedChapterId == chapterId) return;
    setState(() => _selectedChapterId = chapterId);
  }

  void _clearChapterSelection() {
    if (_selectedChapterId == null) return;
    setState(() => _selectedChapterId = null);
  }

  Future<void> _load({bool useCache = true}) async {
    final failedWithExistingData = await _loader.load(
      isMounted: () => mounted,
      onChanged: () {
        _pruneSelection();
        setState(() {});
      },
      errorPrefix: 'Could not load chapters.',
      useCache: useCache,
    );
    if (failedWithExistingData && !useCache && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Couldn\'t refresh chapters. Showing saved data.'),
        ),
      );
    }
  }

  Future<List<Chapter>> _loadChapters() async {
    final data = await Supabase.instance.client
        .from('chapters')
        .select()
        .eq('subject_id', widget.subject.id)
        .order('position', ascending: true);

    return (data as List).map((json) => Chapter.fromJson(json)).toList();
  }

  Future<void> _createChapter() async {
    final controller = TextEditingController();

    final name = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('New Chapter'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'Chapter name',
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
      final nextPosition = await _nextChapterPosition();

      await Supabase.instance.client.from('chapters').insert({
        'subject_id': widget.subject.id,
        'name': name,
        'position': nextPosition,
      });

      if (!mounted) return;

      _load(useCache: false);
      LibraryRefreshBus.instance.notify(
        LibraryChangeEvent.chapter(
          roomId: widget.subject.roomId,
          subjectId: widget.subject.id,
        ),
        source: this,
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not create chapter.\n$error'),
        ),
      );
    }
  }

  Future<int> _nextChapterPosition() async {
    final data = await Supabase.instance.client
        .from('chapters')
        .select('position')
        .eq('subject_id', widget.subject.id)
        .order('position', ascending: false)
        .limit(1);

    if (data.isEmpty) {
      return 0;
    }

    return (data.first['position'] as int) + 1;
  }

  Future<void> _renameChapter(Chapter chapter, String newName) async {
    try {
      await Supabase.instance.client
          .from('chapters')
          .update({'name': newName}).eq('id', chapter.id);

      if (!mounted) return;

      _load(useCache: false);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Chapter renamed to $newName')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not rename chapter.\n$error')),
      );
    }
  }

  Future<void> _deleteChapter(Chapter chapter) async {
    try {
      final result = await Supabase.instance.client
          .from('chapters')
          .delete()
          .eq('id', chapter.id)
          .select();

      if (!mounted) return;

      if (result.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('You don\'t have permission to delete this chapter')),
        );
        return;
      }

      _load(useCache: false);
      LibraryRefreshBus.instance.notify(
        LibraryChangeEvent.chapter(
          roomId: widget.subject.roomId,
          subjectId: widget.subject.id,
          chapterId: chapter.id,
        ),
        source: this,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Chapter deleted')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete chapter.\n$error')),
      );
    }
  }

  void _showChapterActions(Chapter chapter, {Offset? globalPosition}) {
    final currentUserId = Supabase.instance.client.auth.currentUser?.id;
    final isRoomCreator = currentUserId == widget.roomCreatedBy;
    Future<void> onRename(String newName) => _renameChapter(chapter, newName);
    final onDelete = isRoomCreator ? () => _deleteChapter(chapter) : null;

    if (PlatformSupport.isWindows && globalPosition != null) {
      showLibraryItemContextMenu(
        context: context,
        globalPosition: globalPosition,
        currentName: chapter.name,
        itemType: 'Chapter',
        hasChildren: true,
        onRename: onRename, // rename is allowed for all members
        onDelete: onDelete,
      );
      return;
    }

    showRenameDeleteSheet(
      context: context,
      currentName: chapter.name,
      itemType: 'Chapter',
      hasChildren: true,
      onRename: onRename, // rename is allowed for all members
      onDelete: onDelete,
    );
  }

  @override
  Widget build(BuildContext context) {
    final breadcrumbs = <BreadcrumbItem>[
      BreadcrumbItem(
        label: 'Home',
        onTap: () => ShelfRoutes.popToHome(context),
      ),
      if (widget.roomName != null && widget.roomName!.isNotEmpty)
        BreadcrumbItem(
          label: widget.roomName!,
          onTap: () => ShelfRoutes.popToNamed(
            context,
            ShelfRoutes.room(widget.subject.roomId),
          ),
        ),
      BreadcrumbItem(label: widget.subject.name),
    ];

    return AppScaffold(
      title: widget.subject.name,
      showBackButton: true,
      breadcrumbs: breadcrumbs,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ShelfRefreshContainer(
                  onRefresh: () => _load(useCache: false),
                  child: ShelfRefreshContainer.centeredScrollable(
                    child: DesktopContentFrame(
                      child: Text(
                        _error!,
                        style: context.textStyles.body(context.colors),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                )
              : Stack(
                  children: [
                    if (_chapters.isEmpty)
                      ShelfRefreshContainer(
                        onRefresh: () => _load(useCache: false),
                        child: ShelfRefreshContainer.centeredScrollable(
                          child: const Text('No chapters yet.'),
                        ),
                      )
                    else
                      DesktopClearSelectionArea(
                        onClear: _clearChapterSelection,
                        child: DesktopScrollPadding(
                          builder: (context, padding) => ShelfRefreshContainer(
                            onRefresh: () => _load(useCache: false),
                            child: ListView.separated(
                              physics: ShelfRefreshContainer.scrollPhysics(),
                              padding: padding,
                              itemCount: _chapters.length,
                          separatorBuilder: (_, __) => const Divider(),
                          itemBuilder: (context, index) {
                            final chapter = _chapters[index];
                            final Widget row = Row(
                              children: [
                                ExcludeSemantics(
                                  child: Icon(
                                    Icons.folder_outlined,
                                    size: 24,
                                    color: context.colors.textSecondary,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.md),
                                Expanded(
                                  child: Text(
                                    chapter.name,
                                    style: context.textStyles.body(context.colors),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right,
                                  size: 18,
                                  color: context.colors.textSecondary,
                                ),
                              ],
                            );

                            Future<void> openChapter() async {
                              HapticService.instance.open();
                              await Navigator.of(context).push(
                                buildShelfPageRoute(
                                  settings: RouteSettings(
                                    name: ShelfRoutes.chapter(chapter.id),
                                  ),
                                  builder: (_) => ChapterScreen(
                                    chapter: chapter,
                                    roomCreatedBy: widget.roomCreatedBy,
                                    roomId: widget.subject.roomId,
                                    roomName: widget.roomName,
                                    subjectName: widget.subject.name,
                                  ),
                                ),
                              );
                              if (mounted && _needsRefresh) {
                                _needsRefresh = false;
                                _load(useCache: false);
                              }
                            }

                            if (PlatformSupport.isWindows) {
                              return DesktopSelectableItem(
                                key: ValueKey(chapter.id),
                                isWindows: true,
                                selected: _selectedChapterId == chapter.id,
                                onSelect: () => _selectChapter(chapter.id),
                                onOpen: openChapter,
                                onLongPress: () {
                                  HapticService.instance.longPress();
                                  _showChapterActions(chapter);
                                },
                                onSecondaryTap: () => _showChapterActions(chapter),
                                onSecondaryTapAt: (pos) => _showChapterActions(
                                  chapter,
                                  globalPosition: pos,
                                ),
                                semanticLabel: chapter.name,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.sm,
                                  vertical: AppSpacing.sm,
                                ),
                                child: row,
                              );
                            }

                            return Tactile(
                              onTap: openChapter,
                              onLongPress: () {
                                HapticService.instance.longPress();
                                _showChapterActions(chapter);
                              },
                              onSecondaryTap: () => _showChapterActions(chapter),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: AppSpacing.sm,
                                ),
                                child: row,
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
                        onPressed: _createChapter,
                        child: const Icon(Icons.add),
                      ),
                    ),
                  ],
                ),
    );
  }
}

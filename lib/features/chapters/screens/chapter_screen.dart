import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/chapter.dart';
import '../../documents/models/document.dart';
import '../../documents/services/document_download_service.dart';
import '../../../core/navigation/shelf_page_route.dart';
import '../../../core/services/cache_service.dart';
import '../../../core/services/haptic_service.dart';
import '../../../core/services/document_cache_manager.dart';
import '../../../core/services/library_refresh.dart';
import '../../../core/services/list_load_controller.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/shelf_colors.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/desktop_content_frame.dart';
import '../../../core/widgets/desktop_selectable_item.dart';
import '../../../core/widgets/rename_delete_sheet.dart';
import '../../../core/widgets/shelf_refresh_container.dart';
import '../../documents/widgets/document_list_item.dart';
import '../../documents/screens/document_screen.dart';

class ChapterScreen extends StatefulWidget {
  const ChapterScreen({
    super.key,
    required this.chapter,
    required this.roomCreatedBy,
  });

  final Chapter chapter;
  final String roomCreatedBy;

  @override
  State<ChapterScreen> createState() => _ChapterScreenState();
}

class _ChapterScreenState extends State<ChapterScreen> {
  late final ListLoadController<Document> _loader;
  bool _needsRefresh = false;
  String? _selectedDocumentId;

  List<Document> get _documents => _loader.items;
  bool get _isLoading => _loader.isLoading;
  String? get _error => _loader.error;

  @override
  void initState() {
    super.initState();
    final cacheKey = 'documents_${widget.chapter.id}';
    _loader = ListLoadController<Document>(
      readCache: () => CacheService.instance.readList(cacheKey),
      writeCache: (items) => CacheService.instance.writeList(cacheKey, items),
      fetchRemote: _loadDocuments,
      fromJson: Document.fromJson,
      toJson: (d) => d.toJson(),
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
    final relevant = (event.kind == LibraryChangeKind.chapter ||
            event.kind == LibraryChangeKind.documentCreated ||
            event.kind == LibraryChangeKind.documentUpdated ||
            event.kind == LibraryChangeKind.documentDeleted) &&
        (event.chapterId == null || event.chapterId == widget.chapter.id);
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
    if (_selectedDocumentId != null &&
        !_documents.any((d) => d.id == _selectedDocumentId)) {
      _selectedDocumentId = null;
    }
  }

  void _selectDocument(String documentId) {
    if (_selectedDocumentId == documentId) return;
    setState(() => _selectedDocumentId = documentId);
  }

  void _clearDocumentSelection() {
    if (_selectedDocumentId == null) return;
    setState(() => _selectedDocumentId = null);
  }

  Future<void> _load({bool useCache = true}) async {
    final failedWithExistingData = await _loader.load(
      isMounted: () => mounted,
      onChanged: () {
        _pruneSelection();
        setState(() {});
      },
      errorPrefix: 'Could not load documents.',
      useCache: useCache,
    );
    if (failedWithExistingData && !useCache && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Couldn\'t refresh documents. Showing saved data.'),
        ),
      );
    }
  }

  Future<List<Document>> _loadDocuments() async {
    final data = await Supabase.instance.client
        .from('documents')
        .select()
        .eq('chapter_id', widget.chapter.id)
        .order('position', ascending: true);

    return (data as List).map((json) => Document.fromJson(json)).toList();
  }

  Future<void> _renameDocument(Document document, String newName) async {
    try {
      await Supabase.instance.client
          .from('documents')
          .update({'title': newName}).eq('id', document.id);

      if (!mounted) return;

      _load(useCache: false);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Document renamed to $newName')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not rename document.\n$error')),
      );
    }
  }

  Future<void> _deleteDocument(Document document) async {
    try {
      final result = await Supabase.instance.client
          .from('documents')
          .delete()
          .eq('id', document.id)
          .select();

      if (!mounted) return;

      if (result.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('You don\'t have permission to delete this document')),
        );
        return;
      }

      DocumentCacheManager.instance.invalidateDocumentVersion(
        documentId: document.id,
        updatedAt: document.updatedAt,
      );
      _load(useCache: false);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Document deleted')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete document.\n$error')),
      );
    }
  }

  Future<void> _downloadDocument(Document document) async {
    await DocumentDownloadService.instance.downloadDocument(context, document);
  }

  void _showDocumentActions(Document document) {
    final currentUserId = Supabase.instance.client.auth.currentUser?.id;
    final isRoomCreator = currentUserId == widget.roomCreatedBy;
    final isUploader = currentUserId == document.createdBy;
    final canDelete = isRoomCreator || isUploader;

    showRenameDeleteSheet(
      context: context,
      currentName: document.title,
      itemType: 'Document',
      hasChildren: false,
      onRename: (newName) => _renameDocument(document, newName), // rename is allowed for all members
      onDownload: () => _downloadDocument(document),
      onDelete: canDelete ? () => _deleteDocument(document) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: widget.chapter.name,
      showBackButton: true,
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
              : _documents.isEmpty
                  ? ShelfRefreshContainer(
                      onRefresh: () => _load(useCache: false),
                      child: ShelfRefreshContainer.centeredScrollable(
                        child: const Text('No documents yet.'),
                      ),
                    )
                  : DesktopClearSelectionArea(
                      onClear: _clearDocumentSelection,
                      child: DesktopScrollPadding(
                        builder: (context, padding) => ShelfRefreshContainer(
                          onRefresh: () => _load(useCache: false),
                          child: ListView.separated(
                            physics: ShelfRefreshContainer.scrollPhysics(),
                            padding: padding,
                            itemCount: _documents.length,
                            separatorBuilder: (_, __) => const Divider(),
                            itemBuilder: (context, index) {
                              final document = _documents[index];

                              return DocumentListItem(
                                key: ValueKey(document.id),
                                document: document,
                                selected: _selectedDocumentId == document.id,
                                onSelect: () => _selectDocument(document.id),
                                onTap: () => _openDocument(context, document),
                                onLongPress: () {
                                  HapticService.instance.longPress();
                                  _showDocumentActions(document);
                                },
                                onSecondaryTap: () => _showDocumentActions(document),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
    );
  }

  Future<void> _openDocument(
    BuildContext context,
    Document document,
  ) async {
    HapticService.instance.open();
    await Navigator.of(context).push(
      buildShelfPageRoute(
        builder: (_) => DocumentScreen(document: document, roomCreatedBy: widget.roomCreatedBy),
      ),
    );
    if (mounted && _needsRefresh) {
      _needsRefresh = false;
      _load(useCache: false);
    }
  }
}

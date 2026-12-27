import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:printing/printing.dart';

import '../models/document.dart';
import '../services/document_download_service.dart';
import '../../../core/services/document_cache_manager.dart';
import '../../../core/services/library_refresh.dart';
import '../../../core/platform/platform_support.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/shelf_colors.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/tactile.dart';
import '../widgets/pdf_fast_scroll.dart';

/// Factor applied to the initial/fit zoom on double-tap.
/// Tunable: adjust on device for preferred double-tap zoom level.
const double kDoubleTapZoomFactor = 2.5;

/// Alternative [interactionEndFrictionCoefficient] for a longer, Drive-like coast.
/// Default in pdfrx is 0.0000135 (very short coast). Uncomment to use.
/// const double kAlternativeInteractionEndFrictionCoefficient = 0.1;

class DocumentScreen extends StatefulWidget {
  const DocumentScreen({
    super.key,
    required this.document,
    required this.roomCreatedBy,
    this.embeddedInTab = false,
  });

  final Document document;
  final String roomCreatedBy;

  /// When hosted inside `DesktopShell`, hides redundant back and Settings
  /// actions while keeping reader title, download, and print controls intact.
  final bool embeddedInTab;

  @override
  State<DocumentScreen> createState() => _DocumentScreenState();
}

class _DocumentScreenState extends State<DocumentScreen> {
  late Document _document;
  File? _cachedFile;
  bool _isLoading = true;
  String? _errorMessage;
  int _loadVersion = 0;
  int _viewerRevision = 0;
  late final PdfViewerController _pdfController;

  String get _objectPath =>
      _document.filePath ?? 'documents/${_document.id}.pdf';

  @override
  void initState() {
    super.initState();
    _document = widget.document;
    _pdfController = PdfViewerController();
    LibraryRefreshBus.instance.addListener(_onLibraryChanged);
    _loadDocument();
  }

  @override
  void didUpdateWidget(covariant DocumentScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document.id != widget.document.id ||
        oldWidget.document.updatedAt != widget.document.updatedAt) {
      _document = widget.document;
      _loadDocument(forceRefresh: true);
    }
  }

  @override
  void dispose() {
    LibraryRefreshBus.instance.removeListener(_onLibraryChanged);
    super.dispose();
  }

  void _onLibraryChanged() {
    final event = LibraryRefreshBus.instance.lastEvent;
    if (event == null ||
        event.kind != LibraryChangeKind.documentUpdated ||
        event.documentId != _document.id) {
      return;
    }

    final previousUpdatedAt = _document.updatedAt;
    _document = Document(
      id: _document.id,
      chapterId: _document.chapterId,
      title: _document.title,
      createdAt: _document.createdAt,
      updatedAt: event.updatedAt ?? DateTime.now().toUtc(),
      filePath: event.filePath ?? _document.filePath,
      fileSize: event.fileSize ?? _document.fileSize,
      pageCount: event.pageCount ?? _document.pageCount,
      position: _document.position,
      createdBy: _document.createdBy,
    );

    // Ensure the pre-append PDF version cannot be served again.
    DocumentCacheManager.instance.invalidateDocumentVersion(
      documentId: _document.id,
      updatedAt: previousUpdatedAt,
    );

    if (mounted) {
      _loadDocument(forceRefresh: true);
    }
  }

  Future<void> _loadDocument({bool forceRefresh = false}) async {
    final requestId = ++_loadVersion;
    if (_cachedFile == null) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    final cacheKey = DocumentCacheManager.cacheKeyFor(_document);

    if (!forceRefresh) {
      final cached = await DocumentCacheManager.instance
          .getFileFromCache(cacheKey);
      if (!mounted || requestId != _loadVersion) return;
      if (cached != null) {
        setState(() {
          _cachedFile = cached.file;
          _isLoading = false;
          _errorMessage = null;
        });
      }
    }

    try {
      final file = await DocumentCacheManager.instance
          .getSingleFile(_objectPath, key: cacheKey);
      if (!mounted || requestId != _loadVersion) return;
      final bool fileChanged = forceRefresh || _cachedFile?.path != file.path;
      setState(() {
        _cachedFile = file;
        if (fileChanged) {
          _viewerRevision++;
        }
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted || requestId != _loadVersion) return;
      if (_cachedFile != null) {
        if (forceRefresh) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Pages saved, but could not reload the updated PDF. Reopen to try again.',
              ),
            ),
          );
        }
        return;
      }
      setState(() {
        _errorMessage = 'Failed to load document: $e';
        _isLoading = false;
      });
    }
  }

  void _retry() {
    _loadDocument(forceRefresh: _cachedFile != null);
  }

  Future<void> _download() async {
    if (_cachedFile == null) return;
    final bytes = await _cachedFile!.readAsBytes();
    if (!mounted) return;
    await DocumentDownloadService.instance.downloadDocument(
      context,
      _document,
      bytes: bytes,
    );
  }

  Future<void> _print() async {
    if (_cachedFile == null) return;
    final bytes = await _cachedFile!.readAsBytes();
    try {
      await Printing.layoutPdf(onLayout: (_) async => bytes);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not print: $e')),
      );
    }
  }

  List<Widget> _buildDesktopActions() {
    if (!PlatformSupport.isDesktop) return [];
    return [
      IconButton(
        icon: const Icon(Icons.download_outlined),
        tooltip: 'Download (Ctrl+S)',
        onPressed: _download,
      ),
      IconButton(
        icon: const Icon(Icons.print_outlined),
        tooltip: 'Print (Ctrl+P)',
        onPressed: _print,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = PlatformSupport.isDesktop;
    Widget child = _buildBody();

    if (isDesktop) {
      child = Focus(
        autofocus: true,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyS, control: true): _download,
            const SingleActivator(LogicalKeyboardKey.keyP, control: true): _print,
          },
          child: child,
        ),
      );
    }

    return AppScaffold(
      title: _document.title,
      showBackButton: !widget.embeddedInTab,
      showSettingsAction: !widget.embeddedInTab,
      actions: _buildDesktopActions(),
      body: child,
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.containerMargin),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _errorMessage!,
                style: context.textStyles.body(context.colors).copyWith(color: context.colors.destructive),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.md),
              Tactile(
                onTap: _retry,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.md,
                  ),
                  decoration: BoxDecoration(
                    color: context.colors.accent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Retry',
                    style: context.textStyles.buttonLabel(context.colors).copyWith(
                      color: context.colors.onAccent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_cachedFile == null) {
      return Center(
        child: Text(
          'Document is empty',
          style: context.textStyles.bodySecondary(context.colors),
        ),
      );
    }

    return PdfViewer.file(
      _cachedFile!.path,
      key: ValueKey(
        '${_document.id}_${_document.updatedAt.millisecondsSinceEpoch}_$_viewerRevision',
      ),
      controller: _pdfController,
      params: PdfViewerParams(
        textSelectionParams: const PdfTextSelectionParams(enabled: false),
        buildContextMenu: (context, params) => null,
        onGeneralTap: (context, controller, details) {
          switch (details.type) {
            case PdfViewerGeneralTapType.longPress:
            case PdfViewerGeneralTapType.secondaryTap:
              return true; // consume, no context menu
            case PdfViewerGeneralTapType.doubleTap: {
              final docPos = controller.localToDocument(details.localPosition);
              controller.zoomUp(loop: true, zoomCenter: docPos);
              return true; // consume
            }
            case PdfViewerGeneralTapType.tap:
              return false; // let default handling (clears selection, etc.)
          }
        },
        onKey: (params, key, isRealKeyPress) {
          final isCommandPressed =
              HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
          if (key == LogicalKeyboardKey.digit0 && isCommandPressed) {
            final fitZoom = _pdfController.coverScale;
            _pdfController.setZoom(
              _pdfController.centerPosition,
              fitZoom,
              duration: const Duration(milliseconds: 200),
            );
            return true;
          }
          return false;
        },
        keyHandlerParams: const PdfViewerKeyHandlerParams(autofocus: true),
        zoomStepsDelegateProvider: const _TwoStopZoomStepsProvider(),
        scrollPhysics: const ClampingScrollPhysics(),
        viewerOverlayBuilder: (context, size, handleLinkTap) {
          final pageCount = _pdfController.pageCount;
          if (pageCount <= 1) return <Widget>[];
          return <Widget>[
            PdfFastScroll(controller: _pdfController),
          ];
        },
      ),
    );
  }
}

/// Zoom steps provider that returns exactly two stops:
/// 1. The initial/fit zoom (coverScale from metrics)
/// 2. min(coverScale * kDoubleTapZoomFactor, metrics.maxScale)
/// Sorted ascending, no duplicates.
class _TwoStopZoomStepsProvider extends PdfViewerZoomStepsDelegateProvider {
  const _TwoStopZoomStepsProvider();

  @override
  PdfViewerZoomStepsDelegate create() => _TwoStopZoomStepsDelegate();

  @override
  bool operator ==(Object other) => other is _TwoStopZoomStepsProvider;

  @override
  int get hashCode => runtimeType.hashCode;
}

class _TwoStopZoomStepsDelegate implements PdfViewerZoomStepsDelegate {
  @override
  void dispose() {}

  @override
  List<double> generateZoomStops(PdfViewerLayoutMetrics metrics) {
    final fitZoom = metrics.coverScale;
    final double targetZoom = (fitZoom * kDoubleTapZoomFactor).clamp(fitZoom, metrics.maxScale);
    final stops = <double>[fitZoom];
    if (targetZoom > fitZoom + 0.01) {
      stops.add(targetZoom);
    }
    return stops;
  }
}
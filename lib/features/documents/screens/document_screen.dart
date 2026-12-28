import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:printing/printing.dart';

import '../../../core/platform/platform_support.dart';
import '../../../core/services/document_cache_manager.dart';
import '../../../core/services/library_refresh.dart';
import '../../../core/tabs/desktop_tab.dart';
import '../../../core/tabs/desktop_tab_controller.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/shelf_colors.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/tactile.dart';
import '../models/document.dart';
import '../services/document_download_service.dart';
import '../utils/pdf_view_math.dart';
import '../widgets/desktop_pdf_toolbar.dart';
import '../widgets/pdf_fast_scroll.dart';
import '../widgets/pdf_zoom_popup.dart';

/// Factor applied to the initial/fit zoom on double-tap.
/// Tunable: adjust on device for preferred double-tap zoom level.
const double kDoubleTapZoomFactor = 2.5;

/// Auto-dismiss duration for the temporary bottom-center zoom popup.
const Duration _kZoomPopupDuration = Duration(milliseconds: 1800);

/// Trailing throttle window for silent tab reading-state synchronization.
const Duration _kStateSyncThrottle = Duration(milliseconds: 200);

/// Default viewer page margin matching `pdfrx`'s standard spacing.
const double _kDefaultViewerPageMargin = 8.0;

/// Alternative [interactionEndFrictionCoefficient] for a longer, Drive-like coast.
/// Default in pdfrx is 0.0000135 (very short coast). Uncomment to use.
/// const double kAlternativeInteractionEndFrictionCoefficient = 0.1;

class DocumentScreen extends StatefulWidget {
  const DocumentScreen({
    super.key,
    required this.document,
    required this.roomCreatedBy,
    this.embeddedInTab = false,
    this.tabId,
    this.initialPdfState,
    this.onPdfStateChanged,
    this.registerSnapshotProvider,
    this.unregisterSnapshotProvider,
    this.onDocumentUpdated,
    this.isActivePane = true,
    this.manageAutofocus = true,
    this.onPaneFocused,
    this.splitHeader,
    this.splitToolbarAction,
    this.showDisabledSplitInOverflow = false,
  });

  final Document document;
  final String roomCreatedBy;

  /// When hosted inside `DesktopShell`, hides redundant back and Settings
  /// actions on Windows and switches to the unified single-row PDF toolbar
  /// directly below the tab strip (Android behavior remains unchanged).
  final bool embeddedInTab;

  /// Unique desktop tab ID (independent of [Document.id]) used to isolate
  /// `pdfrx` document instances across duplicate tabs on Windows.
  final String? tabId;

  /// Initial reading state restored when opening or reopening a PDF tab.
  final PdfReadingState? initialPdfState;

  /// Called silently (throttled) when page, zoom, fit mode, scroll, or
  /// rotation changes on a Windows embedded PDF tab.
  final ValueChanged<PdfReadingState>? onPdfStateChanged;

  /// Registers this screen's synchronous pre-close snapshot provider on
  /// `DesktopTabController`.
  final void Function(String tabId, PdfStateSnapshotProvider provider)?
      registerSnapshotProvider;

  /// Unregisters this screen's snapshot provider using identity matching.
  final void Function(String tabId, PdfStateSnapshotProvider provider)?
      unregisterSnapshotProvider;

  /// Notifies the desktop tab shell when this document's metadata (such as
  /// `updatedAt`, `filePath`, or `pageCount`) changes in-session so persisted
  /// session cache keys stay current.
  final ValueChanged<Document>? onDocumentUpdated;

  /// Whether this PDF tab owns keyboard shortcuts in Windows paired split view.
  /// Defaults to `true` so single-pane and Android behavior are unchanged.
  final bool isActivePane;

  /// Passed to `PdfViewerKeyHandlerParams.autofocus` on Windows. Disabled by
  /// `DesktopShell` when paired panes are visible so viewers never fight for
  /// autofocus.
  final bool manageAutofocus;

  /// Called when `Ctrl+wheel` zooms this pane while it was inactive so focus
  /// follows the pointer before anchoring zoom at the cursor.
  final VoidCallback? onPaneFocused;

  /// Optional slim pane header rendered directly above [DesktopPdfToolbar]
  /// while this tab is shown in Windows paired split view.
  final Widget? splitHeader;

  /// Optional Split view entry action passed to [DesktopPdfToolbar] while in
  /// single-pane Windows view.
  final Widget? splitToolbarAction;

  /// When `true` and toolbar actions collapse into overflow, shows a disabled
  /// Split view hint explaining that widening the window enables split view.
  final bool showDisabledSplitInOverflow;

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

  late PdfViewerController _pdfController;
  PdfDocument? _activePdfDocument;
  StreamSubscription<PdfDocumentEvent>? _documentEventSubscription;

  // Memoized per-tab document ref so duplicate tabs get distinct PDFium handles
  // without recreating the ref on unrelated rebuilds.
  PdfDocumentRefFile? _documentRef;
  String? _documentRefPath;
  String? _documentRefTabId;
  int? _documentRefRevision;

  // Deferred rotation & progressive-load safety.
  bool _pagesLoadCompleted = false;
  int _basePagesCapturedForRevision = -1;
  List<PdfPage>? _basePages;
  int? _pendingRotationQuarterTurns;

  // Memoized viewer params so callbacks keep stable identity for
  // PdfViewerParams.operator == while letting Dart infer pdfrx typedefs.
  PdfViewerParams? _cachedDesktopParams;
  Color? _cachedDesktopBgColor;
  bool? _cachedDesktopAutofocus;
  PdfViewerParams? _cachedAndroidParams;

  // Reading state & restoration guards.
  late PdfFitMode _fitMode;
  late bool _isManualZoom;
  double? _manualZoom;
  late int _rotationQuarterTurns;
  late int _initialPageNumber;
  late PdfReadingState _lastValidPdfState;
  PdfReadingState? _pendingRestoreState;
  bool _isRestoringState = false;
  int _restoreEpoch = 0;
  int _restoredRevision = -1;
  Size _lastViewportSize = Size.zero;

  // Two-layer rebuild isolation for toolbar & zoom popup.
  late final ValueNotifier<PdfToolbarPageState> _pageInfoNotifier;
  late final ValueNotifier<PdfToolbarZoomState> _zoomInfoNotifier;
  late final ValueNotifier<PdfToolbarFitState> _fitStateNotifier;
  late final ValueNotifier<PdfZoomPopupState> _zoomPopupNotifier;

  Timer? _zoomPopupTimer;
  Timer? _stateSyncTimer;

  // Stored once so `identical()` in unregisterSnapshotProvider is guaranteed.
  late final PdfStateSnapshotProvider _snapshotProvider =
      _captureCurrentPdfState;
  String? _registeredTabId;
  void Function(String tabId, PdfStateSnapshotProvider provider)?
      _registeredUnregister;

  bool get _useDesktopToolbar =>
      PlatformSupport.isWindows && widget.embeddedInTab;

  String get _objectPath =>
      _document.filePath ?? 'documents/${_document.id}.pdf';

  @override
  void initState() {
    super.initState();
    _document = widget.document;

    final seed = widget.initialPdfState ?? const PdfReadingState();
    _fitMode = seed.fitMode;
    _isManualZoom = seed.isManualZoom;
    _manualZoom = seed.zoom;
    _rotationQuarterTurns = seed.rotationQuarterTurns;
    _pendingRotationQuarterTurns =
        _rotationQuarterTurns == 0 ? null : _rotationQuarterTurns;
    _initialPageNumber = seed.page;
    _lastValidPdfState = seed;

    _pageInfoNotifier = ValueNotifier<PdfToolbarPageState>(
      PdfToolbarPageState(
        currentPage: seed.page,
        pageCount: _document.pageCount ?? 0,
      ),
    );
    _zoomInfoNotifier = ValueNotifier<PdfToolbarZoomState>(
      PdfToolbarZoomState(
        zoom: seed.zoom ?? 1.0,
        isManualZoom: seed.isManualZoom,
      ),
    );
    _fitStateNotifier = ValueNotifier<PdfToolbarFitState>(
      PdfToolbarFitState(
        fitMode: seed.fitMode,
        isManualZoom: seed.isManualZoom,
        rotationQuarterTurns: seed.rotationQuarterTurns,
      ),
    );
    _zoomPopupNotifier = ValueNotifier<PdfZoomPopupState>(
      const PdfZoomPopupState(),
    );

    _pdfController = _createPdfController();
    _registerSnapshotProviderIfNeeded();
    LibraryRefreshBus.instance.addListener(_onLibraryChanged);
    _loadDocument();
  }

  @override
  void didUpdateWidget(covariant DocumentScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabId != widget.tabId ||
        oldWidget.registerSnapshotProvider != widget.registerSnapshotProvider ||
        oldWidget.unregisterSnapshotProvider !=
            widget.unregisterSnapshotProvider) {
      _unregisterSnapshotProviderIfNeeded();
      _registerSnapshotProviderIfNeeded();
    }
    if (oldWidget.document.id != widget.document.id ||
        oldWidget.document.updatedAt != widget.document.updatedAt) {
      _document = widget.document;
      _loadDocument(forceRefresh: true);
    }
    if (_useDesktopToolbar && !oldWidget.isActivePane && widget.isActivePane) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.isActivePane || !_pdfController.isReady) return;
        if (_isDialogOrPopupOpen() || _isTextInputFocused()) return;
        _pdfController.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _zoomPopupTimer?.cancel();
    _stateSyncTimer?.cancel();
    _unregisterSnapshotProviderIfNeeded();
    LibraryRefreshBus.instance.removeListener(_onLibraryChanged);
    _documentEventSubscription?.cancel();
    _documentEventSubscription = null;
    _activePdfDocument = null;
    _basePages = null;
    _pdfController.removeListener(_onPdfMatrixChanged);
    _pageInfoNotifier.dispose();
    _zoomInfoNotifier.dispose();
    _fitStateNotifier.dispose();
    _zoomPopupNotifier.dispose();
    super.dispose();
  }

  PdfViewerController _createPdfController() {
    final controller = PdfViewerController();
    if (_useDesktopToolbar) {
      controller.addListener(_onPdfMatrixChanged);
    }
    return controller;
  }

  void _resetViewerForNewRevision() {
    _documentEventSubscription?.cancel();
    _documentEventSubscription = null;
    _activePdfDocument = null;
    _basePages = null;
    _pagesLoadCompleted = false;
    _basePagesCapturedForRevision = -1;
    _restoredRevision = -1;
    _pendingRotationQuarterTurns =
        _rotationQuarterTurns == 0 ? null : _rotationQuarterTurns;
    _pendingRestoreState = _lastValidPdfState;

    _pdfController.removeListener(_onPdfMatrixChanged);
    _pdfController = _createPdfController();
    _documentRef = null;
    _documentRefPath = null;
    _documentRefTabId = null;
    _documentRefRevision = null;
  }

  void _registerSnapshotProviderIfNeeded() {
    final tabId = widget.tabId;
    final register = widget.registerSnapshotProvider;
    if (!_useDesktopToolbar || tabId == null || register == null) return;
    _registeredTabId = tabId;
    _registeredUnregister = widget.unregisterSnapshotProvider;
    register(tabId, _snapshotProvider);
  }

  void _unregisterSnapshotProviderIfNeeded() {
    final tabId = _registeredTabId;
    final unregister = _registeredUnregister;
    _registeredTabId = null;
    _registeredUnregister = null;
    if (tabId != null && unregister != null) {
      unregister(tabId, _snapshotProvider);
    }
  }

  PdfDocumentRefFile _ensureDocumentRef() {
    final path = _cachedFile!.path;
    final tabScope = widget.tabId ?? _document.id;
    final existing = _documentRef;
    if (existing != null &&
        _documentRefPath == path &&
        _documentRefTabId == tabScope &&
        _documentRefRevision == _viewerRevision) {
      return existing;
    }

    final created = PdfDocumentRefFile(
      path,
      key: PdfDocumentRefKey(path, <Object?>[tabScope, _viewerRevision]),
      autoDispose: true,
    );
    _documentRef = created;
    _documentRefPath = path;
    _documentRefTabId = tabScope;
    _documentRefRevision = _viewerRevision;
    return created;
  }

  /// Synchronous, read-only pre-close snapshot callback registered on
  /// `DesktopTabController`.
  PdfReadingState? _captureCurrentPdfState() {
    _stateSyncTimer?.cancel();
    _stateSyncTimer = null;

    if (!_pdfController.isReady ||
        _activePdfDocument == null ||
        _pdfController.pageCount <= 0) {
      return _lastValidPdfState.copyWith(
        fitMode: _fitMode,
        isManualZoom: _isManualZoom,
        rotationQuarterTurns: _rotationQuarterTurns,
      );
    }

    if (_isRestoringState) {
      return (_pendingRestoreState ?? _lastValidPdfState).copyWith(
        rotationQuarterTurns: _rotationQuarterTurns,
      );
    }

    final pageCount = _pdfController.pageCount;
    final rawPage = _pdfController.pageNumber ?? _pageInfoNotifier.value.currentPage;
    final page = rawPage.clamp(1, pageCount);
    final rawZoom = _pdfController.currentZoom;
    final zoom = rawZoom.isFinite && rawZoom > 0
        ? rawZoom
        : _lastValidPdfState.zoom;
    final visible = _pdfController.visibleRect;
    final scrollX = isValidPdfScrollOffset(visible.left)
        ? visible.left
        : _lastValidPdfState.scrollX;
    final scrollY = isValidPdfScrollOffset(visible.top)
        ? visible.top
        : _lastValidPdfState.scrollY;

    final snapshot = PdfReadingState(
      page: page,
      fitMode: _fitMode,
      isManualZoom: _isManualZoom,
      zoom: zoom,
      scrollX: scrollX,
      scrollY: scrollY,
      rotationQuarterTurns: _rotationQuarterTurns,
    );
    _lastValidPdfState = snapshot;
    return snapshot;
  }

  void _scheduleStateSync() {
    if (!_useDesktopToolbar || widget.onPdfStateChanged == null) return;
    if (_isRestoringState) return;
    if (_stateSyncTimer?.isActive ?? false) return;
    _stateSyncTimer = Timer(_kStateSyncThrottle, _flushStateSync);
  }

  void _flushStateSync() {
    _stateSyncTimer?.cancel();
    _stateSyncTimer = null;
    if (!mounted || !_useDesktopToolbar || widget.onPdfStateChanged == null) {
      return;
    }
    final snapshot = _captureCurrentPdfState();
    if (snapshot != null) {
      widget.onPdfStateChanged!(snapshot);
    }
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
    widget.onDocumentUpdated?.call(_document);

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
          if (_useDesktopToolbar) {
            _resetViewerForNewRevision();
          }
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

  bool _isDialogOrPopupOpen() {
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      return true;
    }
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext != null) {
      final focusedRoute = ModalRoute.of(focusContext);
      if (focusedRoute is PopupRoute) {
        return true;
      }
    }
    return false;
  }

  bool _isTextInputFocused() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _handleDownloadShortcut() {
    if (!widget.isActivePane || _isDialogOrPopupOpen() || _isTextInputFocused()) {
      return;
    }
    _download();
  }

  void _handlePrintShortcut() {
    if (!widget.isActivePane || _isDialogOrPopupOpen() || _isTextInputFocused()) {
      return;
    }
    _print();
  }

  // ---------------------------------------------------------------------------
  // Stable instance tear-offs for PdfViewerParams (preserves operator ==)
  // ---------------------------------------------------------------------------

  int? _calculateCurrentPageNumber(
    Rect visibleRect,
    List<Rect> pageRects,
    PdfViewerController controller,
  ) {
    return computeCurrentPageByVerticalOverlap(visibleRect, pageRects);
  }

  void _onViewerReady(PdfDocument document, PdfViewerController controller) {
    if (!mounted || !_useDesktopToolbar) return;

    _activePdfDocument = document;
    _documentEventSubscription?.cancel();
    _documentEventSubscription = document.events.listen(_onDocumentEvent);

    final pageCount = controller.pageCount;
    if (pageCount > 0) {
      _pageInfoNotifier.value = PdfToolbarPageState(
        currentPage: (_pageInfoNotifier.value.currentPage).clamp(1, pageCount),
        pageCount: pageCount,
      );
    }

    final alreadyLoaded =
        document.pages.isNotEmpty && document.pages.every((p) => p.isLoaded);
    if (alreadyLoaded) {
      _handlePagesLoadComplete(document);
    } else if (_pendingRotationQuarterTurns == null &&
        _restoredRevision != _viewerRevision) {
      _beginRestoreState(_pendingRestoreState ?? _lastValidPdfState);
    }
  }

  void _onDocumentEvent(PdfDocumentEvent event) {
    if (!mounted || !_useDesktopToolbar) return;
    final doc = _activePdfDocument;
    if (doc == null) return;
    if (event is PdfDocumentLoadCompleteEvent) {
      _handlePagesLoadComplete(doc);
    }
  }

  void _handlePagesLoadComplete(PdfDocument document) {
    _pagesLoadCompleted = true;
    final revision = _viewerRevision;

    // Capture original unrotated pages exactly once per revision (set pages
    // resets _documentLoadCompleteNotified in pdfrx_engine).
    if (_basePagesCapturedForRevision != revision) {
      _basePages = List<PdfPage>.unmodifiable(document.pages);
      _basePagesCapturedForRevision = revision;
    }

    final pendingTurns = _pendingRotationQuarterTurns;
    if (pendingTurns != null) {
      _pendingRotationQuarterTurns = null;
      final restoreTarget = _pendingRestoreState ?? _lastValidPdfState;
      _applyRotationToDocument(
        pendingTurns,
        anchorPage: restoreTarget.page,
        afterRotateRestore:
            _restoredRevision != revision ? restoreTarget : null,
      );
      return;
    }

    if (_restoredRevision != revision) {
      _beginRestoreState(_pendingRestoreState ?? _lastValidPdfState);
    }
  }

  void _onViewSizeChanged(
    Size viewSize,
    Size? oldViewSize,
    PdfViewerController controller,
  ) {
    if (!mounted || !_useDesktopToolbar) return;
    _lastViewportSize = viewSize;
    if (!controller.isReady || _isRestoringState) return;
    if (!_isManualZoom) {
      final currentPage = _currentPageNumber();
      _applyAutoFitZoom(
        controller: controller,
        fitMode: _fitMode,
        anchorPage: currentPage,
        preserveTop: false,
      );
    }
  }

  void _onPageChanged(int? pageNumber) {
    if (!mounted || !_useDesktopToolbar || pageNumber == null) return;
    if (_isRestoringState) return;
    final pageCount = _pdfController.pageCount;
    final clamped = pageCount > 0 ? pageNumber.clamp(1, pageCount) : pageNumber;
    _pageInfoNotifier.value = PdfToolbarPageState(
      currentPage: clamped,
      pageCount: pageCount,
    );
    _scheduleStateSync();
  }

  void _onPdfMatrixChanged() {
    if (!mounted || !_useDesktopToolbar || !_pdfController.isReady) return;
    final zoom = _pdfController.currentZoom;
    if (zoom.isFinite && zoom > 0) {
      _zoomInfoNotifier.value = PdfToolbarZoomState(
        zoom: zoom,
        isManualZoom: _isManualZoom,
      );
    }

    final pageCount = _pdfController.pageCount;
    if (pageCount > 0) {
      final page = (_pdfController.pageNumber ?? _pageInfoNotifier.value.currentPage)
          .clamp(1, pageCount);
      _pageInfoNotifier.value = PdfToolbarPageState(
        currentPage: page,
        pageCount: pageCount,
      );
    }

    if (!_isRestoringState) {
      _scheduleStateSync();
    }
  }

  void _onInteractionStart(ScaleStartDetails details) {
    _cancelRestoreOnUserGesture();
  }

  PdfViewerParams _ensureDesktopParams(Color backgroundColor) {
    final existing = _cachedDesktopParams;
    if (existing != null &&
        _cachedDesktopBgColor == backgroundColor &&
        _cachedDesktopAutofocus == widget.manageAutofocus) {
      return existing;
    }
    final created = PdfViewerParams(
      backgroundColor: backgroundColor,
      textSelectionParams: const PdfTextSelectionParams(enabled: false),
      buildContextMenu: _buildNullContextMenu,
      calculateCurrentPageNumber: _calculateCurrentPageNumber,
      onViewerReady: _onViewerReady,
      onViewSizeChanged: _onViewSizeChanged,
      onPageChanged: _onPageChanged,
      onInteractionStart: _onInteractionStart,
      onGeneralTap: (context, controller, details) {
        switch (details.type) {
          case PdfViewerGeneralTapType.longPress:
          case PdfViewerGeneralTapType.secondaryTap:
            return true; // consume, no context menu
          case PdfViewerGeneralTapType.doubleTap:
            _cancelRestoreOnUserGesture();
            final docPos = controller.localToDocument(details.localPosition);
            _isManualZoom = true;
            _updateFitNotifier();
            controller.zoomUp(loop: true, zoomCenter: docPos);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !controller.isReady) return;
              final clamped = clampManualZoom(controller.currentZoom);
              if ((clamped - controller.currentZoom).abs() > 1e-4) {
                _applyZoomAtAnchor(
                  controller: controller,
                  targetZoom: clamped,
                  anchorDoc: docPos,
                  anchorLocal: details.localPosition,
                );
              }
              _manualZoom = controller.currentZoom;
              _zoomInfoNotifier.value = PdfToolbarZoomState(
                zoom: controller.currentZoom,
                isManualZoom: true,
              );
              _scheduleStateSync();
            });
            return true;
          case PdfViewerGeneralTapType.tap:
            return false;
        }
      },
      onKey: _onDesktopKey,
      keyHandlerParams:
          PdfViewerKeyHandlerParams(autofocus: widget.manageAutofocus),
      zoomStepsDelegateProvider: const _TwoStopZoomStepsProvider(),
      // Disable pdfrx's built-in Ctrl+wheel step zoom so our cursor-anchored
      // continuous [0.25, 5.00] handler owns it without double-zooming.
      scaleByPointerScale: 0.0,
      scrollPhysics: const ClampingScrollPhysics(),
      viewerOverlayBuilder: _buildViewerOverlay,
    );
    _cachedDesktopParams = created;
    _cachedDesktopBgColor = backgroundColor;
    _cachedDesktopAutofocus = widget.manageAutofocus;
    return created;
  }

  PdfViewerParams _ensureAndroidParams() {
    return _cachedAndroidParams ??= PdfViewerParams(
      textSelectionParams: const PdfTextSelectionParams(enabled: false),
      buildContextMenu: _buildNullContextMenu,
      onGeneralTap: (context, controller, details) {
        switch (details.type) {
          case PdfViewerGeneralTapType.longPress:
          case PdfViewerGeneralTapType.secondaryTap:
            return true; // consume, no context menu
          case PdfViewerGeneralTapType.doubleTap:
            final docPos = controller.localToDocument(details.localPosition);
            controller.zoomUp(loop: true, zoomCenter: docPos);
            return true; // consume
          case PdfViewerGeneralTapType.tap:
            return false;
        }
      },
      onKey: _onAndroidKey,
      keyHandlerParams: const PdfViewerKeyHandlerParams(autofocus: true),
      zoomStepsDelegateProvider: const _TwoStopZoomStepsProvider(),
      scrollPhysics: const ClampingScrollPhysics(),
      viewerOverlayBuilder: _buildViewerOverlay,
    );
  }

  bool _onAndroidKey(
    PdfViewerKeyHandlerParams params,
    LogicalKeyboardKey key,
    bool isRealKeyPress,
  ) {
    final isCommandPressed = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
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
  }

  bool _onDesktopKey(
    PdfViewerKeyHandlerParams params,
    LogicalKeyboardKey key,
    bool isRealKeyPress,
  ) {
    if (!widget.isActivePane || _isDialogOrPopupOpen() || _isTextInputFocused()) {
      return false;
    }

    final keyboard = HardwareKeyboard.instance;
    final ctrl = keyboard.isControlPressed;
    final alt = keyboard.isAltPressed;
    final meta = keyboard.isMetaPressed;

    if (ctrl && !alt && !meta) {
      if (key == LogicalKeyboardKey.equal ||
          key == LogicalKeyboardKey.add ||
          key == LogicalKeyboardKey.numpadAdd) {
        _zoomInStepped();
        return true;
      }
      if (key == LogicalKeyboardKey.minus ||
          key == LogicalKeyboardKey.numpadSubtract) {
        _zoomOutStepped();
        return true;
      }
      if (key == LogicalKeyboardKey.digit0 ||
          key == LogicalKeyboardKey.numpad0) {
        _restoreRememberedFitMode();
        return true;
      }
      if (key == LogicalKeyboardKey.keyS) {
        _download();
        return true;
      }
      if (key == LogicalKeyboardKey.keyP) {
        _print();
        return true;
      }
      return false;
    }

    if (ctrl || alt || meta) return false;

    if (key == LogicalKeyboardKey.arrowLeft) {
      _jumpToPage(_currentPageNumber() - 1);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _jumpToPage(_currentPageNumber() + 1);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _scrollByViewportPixels(-72.0);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _scrollByViewportPixels(72.0);
      return true;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      final step = math.max(120.0, _effectiveViewportSize().height * 0.85);
      _scrollByViewportPixels(-step);
      return true;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      final step = math.max(120.0, _effectiveViewportSize().height * 0.85);
      _scrollByViewportPixels(step);
      return true;
    }

    return false;
  }

  List<Widget> _buildViewerOverlay(
    BuildContext context,
    Size size,
    Object? handleLinkTap,
  ) {
    final pageCount = _pdfController.pageCount;
    if (pageCount <= 1) return <Widget>[];
    return <Widget>[
      PdfFastScroll(controller: _pdfController),
    ];
  }

  // ---------------------------------------------------------------------------
  // Zoom, Fit, Rotation, Navigation & Restoration helpers
  // ---------------------------------------------------------------------------

  int _currentPageNumber() {
    final count = _pdfController.isReady ? _pdfController.pageCount : 0;
    final raw = (_pdfController.isReady ? _pdfController.pageNumber : null) ??
        _pageInfoNotifier.value.currentPage;
    if (count > 0) return raw.clamp(1, count);
    return raw < 1 ? 1 : raw;
  }

  Size _effectiveViewportSize() {
    if (_lastViewportSize.width > 0 && _lastViewportSize.height > 0) {
      return _lastViewportSize;
    }
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      return box.size;
    }
    return MediaQuery.sizeOf(context);
  }

  void _cancelRestoreOnUserGesture() {
    if (!_isRestoringState) return;
    _isRestoringState = false;
    _pendingRestoreState = null;
    _restoreEpoch++;
  }

  void _beginRestoreState(PdfReadingState target) {
    if (!_pdfController.isReady || _pdfController.layout.pageLayouts.isEmpty) {
      return;
    }
    _restoredRevision = _viewerRevision;
    _isRestoringState = true;
    _pendingRestoreState = target;
    final epoch = ++_restoreEpoch;

    _fitMode = target.fitMode;
    _isManualZoom = target.isManualZoom;
    _manualZoom = target.isManualZoom && target.zoom != null
        ? clampManualZoom(target.zoom!)
        : target.zoom;
    _updateFitNotifier();

    final controller = _pdfController;
    final pageCount = controller.pageCount;
    final clampedPage = target.page.clamp(1, pageCount);

    final double targetZoom;
    if (target.isManualZoom && target.zoom != null) {
      targetZoom = clampManualZoom(target.zoom!);
    } else {
      targetZoom = _computeFitZoomForPage(
        controller: controller,
        fitMode: target.fitMode,
        pageNumber: clampedPage,
      );
    }

    final hasExplicitScroll = target.scrollX > 0.5 || target.scrollY > 0.5;
    if (hasExplicitScroll) {
      _applyMatrixForDocOffset(
        controller: controller,
        zoom: targetZoom,
        docX: target.scrollX,
        docY: target.scrollY,
      );
    } else {
      _jumpToPageTop(
        controller: controller,
        pageNumber: clampedPage,
        zoom: targetZoom,
      );
    }

    _pageInfoNotifier.value = PdfToolbarPageState(
      currentPage: clampedPage,
      pageCount: pageCount,
    );
    _zoomInfoNotifier.value = PdfToolbarZoomState(
      zoom: targetZoom,
      isManualZoom: _isManualZoom,
    );

    // Wait two post-frame ticks so pdfrx's microtask onPageChanged settles
    // before unlocking live state capture.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || epoch != _restoreEpoch) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || epoch != _restoreEpoch) return;
        _isRestoringState = false;
        _pendingRestoreState = null;
        _lastValidPdfState = target.copyWith(
          page: clampedPage,
          zoom: targetZoom,
          rotationQuarterTurns: _rotationQuarterTurns,
        );
      });
    });
  }

  void _applyRotationToDocument(
    int targetQuarterTurns, {
    int? anchorPage,
    PdfReadingState? afterRotateRestore,
  }) {
    final turns = normalizeQuarterTurns(targetQuarterTurns);
    _rotationQuarterTurns = turns;
    _updateFitNotifier();
    _lastValidPdfState = _lastValidPdfState.copyWith(
      rotationQuarterTurns: turns,
    );

    final doc = _activePdfDocument;
    final basePages = _basePages;
    if (!_pagesLoadCompleted || doc == null || basePages == null) {
      _pendingRotationQuarterTurns = turns;
      _scheduleStateSync();
      return;
    }

    if (doc.pages.length != basePages.length) {
      return;
    }

    final preservedPage = anchorPage ?? _currentPageNumber();
    final expectedRevision = _viewerRevision;

    // Always derive from unrotated base pages so zero PdfPageRotated wrappers
    // accumulate across repeated 0 -> 90 -> 180 -> 270 -> 0 cycles.
    final nextPages = turns == 0
        ? basePages
        : List<PdfPage>.unmodifiable(<PdfPage>[
            for (final base in basePages)
              base.rotatedTo(
                addQuarterTurnsToPdfPageRotation(base.rotation, turns),
              ),
          ]);

    doc.pages = nextPages;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _viewerRevision != expectedRevision) return;
      final controller = _pdfController;
      if (!controller.isReady || controller.layout.pageLayouts.isEmpty) return;

      if (afterRotateRestore != null) {
        _beginRestoreState(
          afterRotateRestore.copyWith(rotationQuarterTurns: turns),
        );
        return;
      }

      final clampedPage = preservedPage.clamp(1, controller.pageCount);
      final targetZoom = _isManualZoom
          ? clampManualZoom(_manualZoom ?? controller.currentZoom)
          : _computeFitZoomForPage(
              controller: controller,
              fitMode: _fitMode,
              pageNumber: clampedPage,
            );

      _jumpToPageTop(
        controller: controller,
        pageNumber: clampedPage,
        zoom: targetZoom,
      );
      _pageInfoNotifier.value = PdfToolbarPageState(
        currentPage: clampedPage,
        pageCount: controller.pageCount,
      );
      _zoomInfoNotifier.value = PdfToolbarZoomState(
        zoom: targetZoom,
        isManualZoom: _isManualZoom,
      );
      _scheduleStateSync();
    });
  }

  void _onRotateClockwise() {
    _cancelRestoreOnUserGesture();
    _applyRotationToDocument(_rotationQuarterTurns + 1);
    _pdfController.requestFocus();
  }

  void _onToggleFit() {
    _cancelRestoreOnUserGesture();
    final PdfFitMode nextMode;
    if (_isManualZoom) {
      // Clicking Fit while in manual zoom restores the remembered mode first.
      nextMode = _fitMode;
    } else {
      nextMode = _fitMode == PdfFitMode.fitPage
          ? PdfFitMode.fitWidth
          : PdfFitMode.fitPage;
    }
    _fitMode = nextMode;
    _isManualZoom = false;
    _updateFitNotifier();
    if (_pdfController.isReady) {
      _applyAutoFitZoom(
        controller: _pdfController,
        fitMode: nextMode,
        anchorPage: _currentPageNumber(),
        preserveTop: true,
      );
    }
    _scheduleStateSync();
    _pdfController.requestFocus();
  }

  void _restoreRememberedFitMode() {
    _cancelRestoreOnUserGesture();
    _isManualZoom = false;
    _updateFitNotifier();
    if (_pdfController.isReady) {
      _applyAutoFitZoom(
        controller: _pdfController,
        fitMode: _fitMode,
        anchorPage: _currentPageNumber(),
        preserveTop: true,
      );
    }
    _scheduleStateSync();
  }

  double _computeFitZoomForPage({
    required PdfViewerController controller,
    required PdfFitMode fitMode,
    required int pageNumber,
  }) {
    final layouts = controller.layout.pageLayouts;
    if (layouts.isEmpty) return controller.coverScale;
    final index = (pageNumber - 1).clamp(0, layouts.length - 1);
    final pageRect = layouts[index];
    final viewport = _effectiveViewportSize();
    return computeAutoFitZoom(
      fitMode: fitMode,
      viewportSize: viewport,
      pageSize: pageRect.size,
      margin: _kDefaultViewerPageMargin,
      // pageRects from pdfrx already reflect rotated dimensions.
      rotationQuarterTurns: 0,
    );
  }

  void _applyAutoFitZoom({
    required PdfViewerController controller,
    required PdfFitMode fitMode,
    required int anchorPage,
    required bool preserveTop,
  }) {
    final fitZoom = _computeFitZoomForPage(
      controller: controller,
      fitMode: fitMode,
      pageNumber: anchorPage,
    );
    if (preserveTop) {
      _jumpToPageTop(
        controller: controller,
        pageNumber: anchorPage,
        zoom: fitZoom,
      );
    } else {
      final center = controller.centerPosition;
      final viewport = _effectiveViewportSize();
      _applyZoomAtAnchor(
        controller: controller,
        targetZoom: fitZoom,
        anchorDoc: center,
        anchorLocal: Offset(viewport.width / 2.0, viewport.height / 2.0),
      );
    }
    _zoomInfoNotifier.value = PdfToolbarZoomState(
      zoom: fitZoom,
      isManualZoom: false,
    );
  }

  void _zoomInStepped() {
    if (!_pdfController.isReady) return;
    final target = nextZoomStep(_pdfController.currentZoom);
    _applySteppedManualZoom(target, showPopup: true);
  }

  void _zoomOutStepped() {
    if (!_pdfController.isReady) return;
    final target = previousZoomStep(_pdfController.currentZoom);
    _applySteppedManualZoom(target, showPopup: true);
  }

  void _resetZoomTo100() {
    if (!_pdfController.isReady) return;
    _dismissZoomPopup();
    _applySteppedManualZoom(1.0, showPopup: false);
    _pdfController.requestFocus();
  }

  void _applySteppedManualZoom(double targetZoom, {required bool showPopup}) {
    _cancelRestoreOnUserGesture();
    final controller = _pdfController;
    final clamped = clampManualZoom(targetZoom);
    final viewport = _effectiveViewportSize();
    final anchorLocal = Offset(viewport.width / 2.0, viewport.height / 2.0);
    final anchorDoc = controller.centerPosition;

    _isManualZoom = true;
    _manualZoom = clamped;
    _updateFitNotifier();

    _applyZoomAtAnchor(
      controller: controller,
      targetZoom: clamped,
      anchorDoc: anchorDoc,
      anchorLocal: anchorLocal,
    );

    _zoomInfoNotifier.value = PdfToolbarZoomState(
      zoom: clamped,
      isManualZoom: true,
    );
    if (showPopup) {
      _showZoomPopup(clamped);
    }
    _scheduleStateSync();
    controller.requestFocus();
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (!_useDesktopToolbar || !_pdfController.isReady) return;
    if (event is! PointerScrollEvent) return;
    final keyboard = HardwareKeyboard.instance;
    if (!keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return;
    }
    if (_isDialogOrPopupOpen()) return;
    if (event.scrollDelta.dy == 0) return;

    // Focus the pane under the cursor before zooming so Ctrl+wheel always
    // targets and activates the hovered pane.
    if (!widget.isActivePane) {
      widget.onPaneFocused?.call();
    }

    _cancelRestoreOnUserGesture();
    final controller = _pdfController;
    final currentZoom = controller.currentZoom;
    if (!currentZoom.isFinite || currentZoom <= 0) return;

    final scaleFactor = math.exp(-event.scrollDelta.dy * 0.0015);
    final targetZoom = clampManualZoom(currentZoom * scaleFactor);
    final anchorDoc = controller.localToDocument(event.localPosition);

    _isManualZoom = true;
    _manualZoom = targetZoom;
    _updateFitNotifier();

    _applyZoomAtAnchor(
      controller: controller,
      targetZoom: targetZoom,
      anchorDoc: anchorDoc,
      anchorLocal: event.localPosition,
    );

    _zoomInfoNotifier.value = PdfToolbarZoomState(
      zoom: targetZoom,
      isManualZoom: true,
    );
    // Explicitly no zoom popup for Ctrl+mouse wheel.
    _scheduleStateSync();
  }

  void _applyZoomAtAnchor({
    required PdfViewerController controller,
    required double targetZoom,
    required Offset anchorDoc,
    required Offset anchorLocal,
  }) {
    if (!targetZoom.isFinite || targetZoom <= 0) return;
    final matrix = Matrix4.diagonal3Values(targetZoom, targetZoom, 1.0)
      ..setTranslationRaw(
        anchorLocal.dx - anchorDoc.dx * targetZoom,
        anchorLocal.dy - anchorDoc.dy * targetZoom,
        0.0,
      );
    controller.value = matrix;
  }

  void _applyMatrixForDocOffset({
    required PdfViewerController controller,
    required double zoom,
    required double docX,
    required double docY,
  }) {
    if (!zoom.isFinite || zoom <= 0) return;
    final matrix = Matrix4.diagonal3Values(zoom, zoom, 1.0)
      ..setTranslationRaw(-docX * zoom, -docY * zoom, 0.0);
    controller.value = matrix;
  }

  void _jumpToPageTop({
    required PdfViewerController controller,
    required int pageNumber,
    required double zoom,
  }) {
    final layouts = controller.layout.pageLayouts;
    if (layouts.isEmpty || !zoom.isFinite || zoom <= 0) return;
    final index = (pageNumber - 1).clamp(0, layouts.length - 1);
    final pageRect = layouts[index];
    final viewport = _effectiveViewportSize();
    final docWidthScaled = controller.documentSize.width * zoom;
    final double tx;
    if (docWidthScaled <= viewport.width) {
      tx = (viewport.width - docWidthScaled) / 2.0;
    } else {
      tx = -pageRect.left * zoom;
    }
    final matrix = Matrix4.diagonal3Values(zoom, zoom, 1.0)
      ..setTranslationRaw(tx, -pageRect.top * zoom, 0.0);
    controller.value = matrix;
  }

  void _jumpToPage(int pageNumber) {
    if (!_pdfController.isReady || _pdfController.pageCount <= 0) return;
    _cancelRestoreOnUserGesture();
    final clamped = pageNumber.clamp(1, _pdfController.pageCount);
    _jumpToPageTop(
      controller: _pdfController,
      pageNumber: clamped,
      zoom: _pdfController.currentZoom,
    );
    _pageInfoNotifier.value = PdfToolbarPageState(
      currentPage: clamped,
      pageCount: _pdfController.pageCount,
    );
    _scheduleStateSync();
    _pdfController.requestFocus();
  }

  void _scrollByViewportPixels(double deltaY) {
    if (!_pdfController.isReady) return;
    _cancelRestoreOnUserGesture();
    final m = _pdfController.value.clone();
    m.setTranslationRaw(
      m.storage[12],
      m.storage[13] - deltaY,
      m.storage[14],
    );
    _pdfController.value = m;
    _scheduleStateSync();
  }

  void _updateFitNotifier() {
    _fitStateNotifier.value = PdfToolbarFitState(
      fitMode: _fitMode,
      isManualZoom: _isManualZoom,
      rotationQuarterTurns: _rotationQuarterTurns,
    );
  }

  void _showZoomPopup(double zoom) {
    _zoomPopupTimer?.cancel();
    _zoomPopupNotifier.value = PdfZoomPopupState(visible: true, zoom: zoom);
    _zoomPopupTimer = Timer(_kZoomPopupDuration, _dismissZoomPopup);
  }

  void _dismissZoomPopup() {
    _zoomPopupTimer?.cancel();
    _zoomPopupTimer = null;
    if (_zoomPopupNotifier.value.visible) {
      _zoomPopupNotifier.value = PdfZoomPopupState(
        visible: false,
        zoom: _zoomPopupNotifier.value.zoom,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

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

    if (_useDesktopToolbar) {
      final hasReadyDoc =
          !_isLoading && _errorMessage == null && _cachedFile != null;
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyS, control: true):
              _handleDownloadShortcut,
          const SingleActivator(LogicalKeyboardKey.keyP, control: true):
              _handlePrintShortcut,
        },
        child: ColoredBox(
          color: context.colors.background,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              widget.splitHeader ?? const SizedBox.shrink(),
              DesktopPdfToolbar(
                pageStateListenable: _pageInfoNotifier,
                zoomStateListenable: _zoomInfoNotifier,
                fitStateListenable: _fitStateNotifier,
                controlsEnabled: hasReadyDoc,
                documentActionsEnabled: _cachedFile != null,
                onJumpToPage: _jumpToPage,
                onZoomIn: _zoomInStepped,
                onZoomOut: _zoomOutStepped,
                onToggleFit: _onToggleFit,
                onRotateClockwise: _onRotateClockwise,
                onPrint: _print,
                onDownload: _download,
                splitAction: widget.splitToolbarAction,
                showDisabledSplitInOverflow: widget.showDisabledSplitInOverflow,
              ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _buildBody(),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: AppSpacing.md,
                      child: Center(
                        child: PdfZoomPopup(
                          stateListenable: _zoomPopupNotifier,
                          onReset: _resetZoomTo100,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget child = _buildBody();
    if (isDesktop) {
      child = Focus(
        autofocus: true,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyS, control: true):
                _handleDownloadShortcut,
            const SingleActivator(LogicalKeyboardKey.keyP, control: true):
                _handlePrintShortcut,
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
                style: context.textStyles
                    .body(context.colors)
                    .copyWith(color: context.colors.destructive),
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
                    style: context.textStyles
                        .buttonLabel(context.colors)
                        .copyWith(color: context.colors.onAccent),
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

    final viewerKey = ValueKey(
      '${widget.tabId ?? _document.id}_${_document.updatedAt.millisecondsSinceEpoch}_$_viewerRevision',
    );

    if (_useDesktopToolbar) {
      return Listener(
        onPointerSignal: _handlePointerSignal,
        child: PdfViewer(
          _ensureDocumentRef(),
          key: viewerKey,
          controller: _pdfController,
          initialPageNumber: _initialPageNumber,
          params: _ensureDesktopParams(context.colors.background),
        ),
      );
    }

    // Android & standalone (non-tabbed) path — kept intentionally unchanged.
    return PdfViewer.file(
      _cachedFile!.path,
      key: viewerKey,
      controller: _pdfController,
      params: _ensureAndroidParams(),
    );
  }
}

Widget? _buildNullContextMenu(
  BuildContext context,
  PdfViewerContextMenuBuilderParams params,
) {
  return null;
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
    final double targetZoom =
        (fitZoom * kDoubleTapZoomFactor).clamp(fitZoom, metrics.maxScale);
    final stops = <double>[fitZoom];
    if (targetZoom > fitZoom + 0.01) {
      stops.add(targetZoom);
    }
    return stops;
  }
}
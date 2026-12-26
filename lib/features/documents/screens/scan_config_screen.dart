import 'package:flutter/material.dart';


import '../../../core/widgets/app_scaffold.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/shelf_colors.dart';
import '../../../core/widgets/tactile.dart';
import '../../../core/services/haptic_service.dart';
import '../../../core/services/library_refresh.dart';
import '../../documents/services/scan_service.dart';
import '../../chapters/models/chapter.dart';
import '../../documents/models/document.dart';
import '../../../core/widgets/hierarchy_picker_sheet.dart';

/// Configuration screen shown after the native scanner returns image paths.
/// Allows the user to either create a new document or add pages to an
/// existing document.
class ScanConfigScreen extends StatefulWidget {
  const ScanConfigScreen({
    super.key,
    required this.imagePaths,
  });

  /// List of image file paths returned by the scanner.
  final List<String> imagePaths;

  @override
  State<ScanConfigScreen> createState() => _ScanConfigScreenState();
}

enum _ConfigMode { newDocument, addToExisting }

class _ScanConfigScreenState extends State<ScanConfigScreen> {
  _ConfigMode _mode = _ConfigMode.newDocument;
  String? _title;
  String? _selectedRoomId;
  String? _selectedSubjectId;
  Chapter? _selectedChapter;
  Document? _selectedDocument;
  bool _isSaving = false;
  String? _progressLabel;

void _selectChapter() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => HierarchyPickerSheet(
        mode: HierarchyPickerMode.pickChapter,
        onSelectionContext: (room, subject) {
          _selectedRoomId = room?.id;
          _selectedSubjectId = subject?.id;
        },
        onChapterPicked: (chapter) {
          setState(() {
            _selectedChapter = chapter;
          });
        },
      ),
    );
  }

void _selectDocument() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => HierarchyPickerSheet(
        mode: HierarchyPickerMode.pickDocument,
        onSelectionContext: (room, subject) {
          _selectedRoomId = room?.id;
          _selectedSubjectId = subject?.id;
        },
        onChapterPicked: (_) {}, // not used in document mode
        onDocumentPicked: (doc) {
          setState(() {
            _selectedDocument = doc;
          });
        },
      ),
    );
  }

  Future<void> _save() async {
    setState(() {
      _isSaving = true;
      _progressLabel = 'Processing page 1 of ${widget.imagePaths.length}';
    });
    try {
      final LibraryChangeEvent event;
      if (_mode == _ConfigMode.newDocument) {
        if (_title == null || _title!.isEmpty || _selectedChapter == null) {
          throw Exception('Title and chapter required');
        }
        final chapterId = _selectedChapter!.id;
        final roomId = _selectedRoomId;
        final subjectId = _selectedSubjectId;
        final documentId = await ScanService.uploadNewDocument(
          imagePaths: widget.imagePaths,
          title: _title!,
          chapterId: chapterId,
          onProgress: (current, total) {
            if (mounted) {
              setState(() => _progressLabel = 'Processing page $current of $total');
            }
          },
        );
        event = LibraryChangeEvent.documentCreated(
          roomId: roomId,
          subjectId: subjectId,
          chapterId: chapterId,
          documentId: documentId,
        );
      } else {
        if (_selectedDocument == null) {
          throw Exception('Document required');
        }
        final doc = _selectedDocument!;
        final roomId = _selectedRoomId;
        final subjectId = _selectedSubjectId;
        final result = await ScanService.uploadToExistingDocument(
          imagePaths: widget.imagePaths,
          documentId: doc.id,
          onProgress: (current, total) {
            if (mounted) {
              setState(() => _progressLabel = 'Processing page $current of $total');
            }
          },
        );
        event = LibraryChangeEvent.documentUpdated(
          roomId: roomId,
          subjectId: subjectId,
          chapterId: doc.chapterId,
          documentId: result.documentId,
          updatedAt: result.updatedAt,
          pageCount: result.pageCount,
          fileSize: result.fileSize,
          filePath: result.filePath,
        );
      }
      if (!mounted) {
        // Upload already succeeded remotely; still notify mounted screens.
        LibraryRefreshBus.instance.notify(event);
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Save successful')),
      );
      Navigator.of(context).pop(event);
    } catch (e) {
      if (!mounted) return;

      debugPrint('Scan save failed: $e');

      final text = e.toString();
      final isStorageFailure =
          RegExp(r'Worker PUT failed (5\d\d|429)').hasMatch(text) ||
          text.contains('SocketException') ||
          text.contains('HttpException') ||
          text.contains('TimeoutException');

      final message = isStorageFailure
          ? "Couldn't reach storage. Nothing was saved. Please try again."
          : 'Save failed: $e';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _progressLabel = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool canSave = _mode == _ConfigMode.newDocument
        ? (_title?.isNotEmpty == true && _selectedChapter != null)
        : (_selectedDocument != null);
    final bool isButtonActive = canSave && !_isSaving;
    final Color buttonBg =
        isButtonActive ? context.colors.accent : context.colors.surfaceSubtle;
    final Color buttonFg = isButtonActive
        ? context.colors.onAccent
        : context.colors.textSecondary;

    return AppScaffold(
      title: 'Scan Config',
      body: Column(
        children: [
          // Mode selector
          Padding(
            padding: const EdgeInsets.all(AppSpacing.containerMargin),
            child: ToggleButtons(
              isSelected: [_mode == _ConfigMode.newDocument, _mode == _ConfigMode.addToExisting],
              onPressed: (index) {
                setState(() {
                  _mode = index == 0 ? _ConfigMode.newDocument : _ConfigMode.addToExisting;
                });
              },
              borderRadius: BorderRadius.circular(AppRadius.md),
              fillColor: context.colors.accent,
              selectedColor: context.colors.onAccent,
              color: context.colors.textPrimary,
              borderColor: context.colors.border,
              selectedBorderColor: context.colors.accent,
              children: const [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text('New Document'),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text('Add to Existing'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.containerMargin),
              child: _mode == _ConfigMode.newDocument
                  ? _buildNewDocumentForm()
                  : _buildAddToExistingForm(),
            ),
          ),
          // Save button
          Padding(
            padding: const EdgeInsets.all(AppSpacing.containerMargin),
            child: Tactile(
              onTap: isButtonActive
                  ? () {
                      HapticService.instance.action();
                      _save();
                    }
                  : null,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: buttonBg,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: _isSaving
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: buttonFg,
                            ),
                          ),
                          if (_progressLabel != null) ...[
                            const SizedBox(width: AppSpacing.md),
                            Text(
                              _progressLabel!,
                              style: context.textStyles.buttonLabel(context.colors).copyWith(color: buttonFg),
                            ),
                          ],
                        ],
                      )
                    : Text(
                        'Save',
                        style: context.textStyles.buttonLabel(context.colors).copyWith(color: buttonFg),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNewDocumentForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          decoration: const InputDecoration(
            labelText: 'Document Title',
          ),
          onChanged: (v) => setState(() => _title = v),
        ),
        const SizedBox(height: AppSpacing.lg),
        Tactile(
          onTap: _selectChapter,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            decoration: BoxDecoration(
              border: Border.all(color: context.colors.border),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                  child: Text(_selectedChapter?.name ?? 'Choose location'),
                ),
                Icon(Icons.chevron_right, color: context.colors.textSecondary),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAddToExistingForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Tactile(
          onTap: _selectDocument,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            decoration: BoxDecoration(
              border: Border.all(color: context.colors.border),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                  child: Text(_selectedDocument?.title ?? 'Choose document'),
                ),
                Icon(Icons.chevron_right, color: context.colors.textSecondary),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/shelf_colors.dart';
import '../utils/pdf_view_math.dart';

/// Immutable visibility/value payload for [PdfZoomPopup].
@immutable
class PdfZoomPopupState {
  const PdfZoomPopupState({
    this.visible = false,
    this.zoom = 1.0,
  });

  final bool visible;
  final double zoom;

  @override
  bool operator ==(Object other) =>
      other is PdfZoomPopupState &&
      other.visible == visible &&
      other.zoom == zoom;

  @override
  int get hashCode => Object.hash(visible, zoom);
}

/// Temporary bottom-center zoom indicator shown only for stepped zoom actions
/// (toolbar `+`/`-` and `Ctrl++`/`Ctrl+=`/`Ctrl+-`).
///
/// Shows the rounded zoom percentage and a **Reset** button that applies `100%`
/// manual zoom anchored at the viewport center while preserving the remembered
/// fit mode.
class PdfZoomPopup extends StatelessWidget {
  const PdfZoomPopup({
    super.key,
    required this.stateListenable,
    required this.onReset,
  });

  final ValueListenable<PdfZoomPopupState> stateListenable;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final percentStyle = context.textStyles.metadata(c).copyWith(
          color: c.textPrimary,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    final resetStyle = context.textStyles.metadata(c).copyWith(
          color: c.accent,
          fontWeight: FontWeight.w600,
        );

    return ValueListenableBuilder<PdfZoomPopupState>(
      valueListenable: stateListenable,
      builder: (context, state, _) {
        return IgnorePointer(
          ignoring: !state.visible,
          child: AnimatedOpacity(
            opacity: state.visible ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 140),
            child: Semantics(
              liveRegion: true,
              child: Container(
                key: const ValueKey('pdf-zoom-popup'),
                padding: const EdgeInsets.only(
                  left: AppSpacing.md,
                  right: AppSpacing.xs,
                  top: AppSpacing.xs,
                  bottom: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: c.border, width: 1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      formatZoomPercent(state.zoom),
                      key: const ValueKey('pdf-zoom-popup-percent'),
                      style: percentStyle,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    SizedBox(
                      width: 1,
                      height: 18,
                      child: ColoredBox(color: c.divider),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    TextButton(
                      key: const ValueKey('pdf-zoom-popup-reset'),
                      onPressed: onReset,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: 4,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                      ),
                      child: Text('Reset', style: resetStyle),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

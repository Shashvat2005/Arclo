import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/shadows.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/services/export/export_service.dart';
import 'package:car_tracker/services/trip/trip_management_service.dart';
import 'package:flutter/material.dart';

/// Save supports both formats at once; Share stays deliberately single-format,
/// because a share sheet handing two files to Messages or Mail is more
/// confusing than useful.
enum SaveFormatChoice {
  gpx('GPX', {TripExportFormat.gpx}),
  json('JSON', {TripExportFormat.json}),
  all('All', {TripExportFormat.gpx, TripExportFormat.json});

  const SaveFormatChoice(this.label, this.formats);

  final String label;
  final Set<TripExportFormat> formats;
}

/// Share and Save for a single trip, each with its own format choice.
Future<void> showTripExportSheet(
  BuildContext context, {
  required Trip trip,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (sheetContext) => _TripExportSheet(trip: trip),
  );
}

class _TripExportSheet extends StatefulWidget {
  const _TripExportSheet({required this.trip});

  final Trip trip;

  @override
  State<_TripExportSheet> createState() => _TripExportSheetState();
}

class _TripExportSheetState extends State<_TripExportSheet> {
  TripExportFormat _shareFormat = TripExportFormat.gpx;
  SaveFormatChoice _saveChoice = SaveFormatChoice.all;
  bool _busy = false;

  /// Anchors the iPad share popover to the tapped control.
  Rect? _originOf(BuildContext buttonContext) {
    final box = buttonContext.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _run(
    BuildContext buttonContext,
    Set<TripExportFormat> formats,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final origin = _originOf(buttonContext);

    try {
      await TripManagementService.instance.shareTripFiles(
        widget.trip,
        formats,
        sharePositionOrigin: origin,
      );
      if (mounted) navigator.pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e is StateError ? e.message : 'Could not prepare the trip: $e',
            style: AppTypography.bodyMedium,
          ),
          behavior: SnackBarBehavior.floating,
          shape: const RoundedRectangleBorder(
            borderRadius: AppRadii.buttonBR,
          ),
          margin: const EdgeInsets.all(AppSpacing.md),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return TranslucentSurface(
      material: TranslucentMaterial.thick,
      borderRadius: AppRadii.sheetBR,
      child: Container(
        color: colors.surfaceOverlay.withValues(alpha: 0.92),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(top: AppSpacing.buttonCardGap),
                  decoration: BoxDecoration(
                    color: colors.borderStrong,
                    borderRadius: BorderRadius.circular(AppRadii.sheetHandle),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    AppSpacing.tight,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Export Trip',
                        style: AppTypography.headlineMedium.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
                _ExportTile(
                  icon: Icons.ios_share_rounded,
                  title: 'Share Trip',
                  subtitle: 'Send this trip to another app',
                  // Share stays one file: a single format is what a recipient
                  // actually wants.
                  options: const ['GPX', 'JSON'],
                  selectedIndex: _shareFormat.index,
                  onSelected: (index) => setState(
                    () => _shareFormat = TripExportFormat.values[index],
                  ),
                  actionLabel: 'Share',
                  enabled: !_busy,
                  onAction: (buttonContext) =>
                      _run(buttonContext, {_shareFormat}),
                ),
                _ExportTile(
                  icon: Icons.download_rounded,
                  title: 'Save Trip',
                  subtitle: 'Save this trip to your device',
                  options: SaveFormatChoice.values
                      .map((choice) => choice.label)
                      .toList(),
                  selectedIndex: _saveChoice.index,
                  onSelected: (index) => setState(
                    () => _saveChoice = SaveFormatChoice.values[index],
                  ),
                  actionLabel: 'Save',
                  helper: _saveChoice == SaveFormatChoice.all
                      ? 'Saves both files in one step. Choose Save to Files.'
                      : 'Choose Save to Files in the sheet that appears.',
                  enabled: !_busy,
                  onAction: (buttonContext) =>
                      _run(buttonContext, _saveChoice.formats),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One grouped tile: identity, a full-width format selector, then the action.
///
/// The selector sits on its own row rather than beside the title, so three
/// segments stay legible at large text sizes instead of being squeezed into
/// whatever width the title leaves behind.
class _ExportTile extends StatelessWidget {
  const _ExportTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.options,
    required this.selectedIndex,
    required this.onSelected,
    required this.actionLabel,
    required this.onAction,
    required this.enabled,
    this.helper,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<String> options;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final String actionLabel;
  final void Function(BuildContext buttonContext) onAction;
  final bool enabled;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.tight,
        AppSpacing.md,
        0,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: colors.surfaceBase,
          borderRadius: AppRadii.cardBR,
          border: Border.all(color: colors.border),
          boxShadow: AppShadows.level1,
        ),
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: AppSpacing.avatarMd,
                  height: AppSpacing.avatarMd,
                  decoration: BoxDecoration(
                    color: colors.brandSoft,
                    borderRadius: AppRadii.mdBR,
                  ),
                  child: Icon(
                    icon,
                    size: AppSpacing.iconSm,
                    color: colors.brand,
                  ),
                ),
                const SizedBox(width: AppSpacing.buttonCardGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: AppTypography.labelLarge.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: AppTypography.bodySmall.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.buttonCardGap),
            Semantics(
              label: '$title format',
              container: true,
              child: _FormatSelector(
                options: options,
                selectedIndex: selectedIndex,
                onSelected: onSelected,
              ),
            ),
            if (helper != null) ...[
              const SizedBox(height: AppSpacing.tight),
              Text(
                helper!,
                style: AppTypography.bodySmall.copyWith(
                  color: colors.textTertiary,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.buttonCardGap),
            Builder(
              builder: (buttonContext) => SpringButton(
                onPressed: () => onAction(buttonContext),
                label: actionLabel,
                enabled: enabled,
                fullWidth: true,
                semanticLabel:
                    '$actionLabel trip as ${options[selectedIndex]}',
                hapticType: HapticType.mediumImpact,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Segmented format picker matching the controls used by the charts and map.
class _FormatSelector extends StatelessWidget {
  const _FormatSelector({
    required this.options,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<String> options;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: colors.surfaceHover,
        borderRadius: AppRadii.smBR,
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          for (var i = 0; i < options.length; i++)
            Expanded(
              child: _FormatSegment(
                label: options[i],
                isSelected: i == selectedIndex,
                onTap: () {
                  triggerHaptic(HapticType.selectionClick);
                  onSelected(i);
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _FormatSegment extends StatelessWidget {
  const _FormatSegment({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: AppRadii.xsBR,
          onTap: onTap,
          child: Container(
            // Comfortably above the 44pt target, and it grows with text.
            constraints: const BoxConstraints(minHeight: 36),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.tight),
            decoration: BoxDecoration(
              color: isSelected ? colors.brand : Colors.transparent,
              borderRadius: AppRadii.xsBR,
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.labelMedium.copyWith(
                color: isSelected ? colors.textOnBrand : colors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

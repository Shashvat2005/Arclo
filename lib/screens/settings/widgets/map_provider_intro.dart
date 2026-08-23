import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/design/brand/arclo_brand.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/screens/settings/widgets/maptiler_key_dialog.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:flutter/material.dart';

/// Offers MapTiler once, on the first launch, and never insists.
///
/// The app already has a working map by the time this appears — that is the
/// whole point of defaulting to OpenStreetMap — so this is an offer of extra
/// styles, not a setup step. It blocks nothing: dismissing it leaves the map
/// exactly as it was, and Settings › Maps can do the same job later.
///
/// Returns without showing anything if the offer has already been made.
Future<void> showMapProviderIntro(
  BuildContext context, {
  MapSettingsService? settings,
}) async {
  final service = settings ?? MapSettingsService.instance;

  if (service.hasSeenProviderIntro) return;

  // Marked before the sheet opens, not after it is answered. A prompt that was
  // swiped away, backgrounded, or interrupted has still been seen, and showing
  // it again next launch is precisely the behaviour being avoided.
  await service.markProviderIntroSeen();

  if (!context.mounted) return;

  final wantsKey = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    isScrollControlled: true,
    builder: (_) => const MapProviderIntroSheet(),
  );

  if (wantsKey != true || !context.mounted) return;

  final saved = await showMapTilerKeyDialog(context, service);

  // Only switches provider once a key actually exists. Selecting MapTiler
  // without one would trade a working map for an explanation of why there
  // isn't one.
  if (saved == true) await service.setKind(MapProviderKind.maptiler);
}

/// The first-launch offer itself.
class MapProviderIntroSheet extends StatelessWidget {
  const MapProviderIntroSheet({super.key});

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
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.buttonCardGap,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.borderStrong,
                      borderRadius: BorderRadius.circular(AppRadii.sheetHandle),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Semantics(
                  header: true,
                  child: Text(
                    'Your maps are ready',
                    style: AppTypography.headlineMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.tight),
                Text(
                  '${Arclo.name} draws maps with OpenStreetMap, which works '
                  'straight away and needs no account or API key.',
                  style: AppTypography.bodyMedium.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.buttonCardGap),
                Text(
                  'MapTiler is optional. A free key adds more map styles, '
                  'including satellite and topographic. You can add one now '
                  'or later in Settings › Maps.',
                  style: AppTypography.bodyMedium.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                _Reassurance(
                  text: 'Recording your drives works the same either way.',
                ),
                const SizedBox(height: AppSpacing.lg),
                SpringButton(
                  onPressed: () => Navigator.pop(context, true),
                  label: 'Add a MapTiler Key',
                  fullWidth: true,
                  hapticType: HapticType.mediumImpact,
                ),
                const SizedBox(height: AppSpacing.tight),
                SpringButton(
                  onPressed: () => Navigator.pop(context, false),
                  label: 'Not Now',
                  variant: SpringButtonVariant.secondary,
                  fullWidth: true,
                  hapticType: HapticType.lightImpact,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Reassurance extends StatelessWidget {
  const _Reassurance({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.buttonCardGap),
      decoration: BoxDecoration(
        color: colors.surfaceHover,
        borderRadius: AppRadii.mdBR,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.check_circle_outline_rounded,
            size: AppSpacing.iconSm,
            color: colors.textTertiary,
          ),
          const SizedBox(width: AppSpacing.tight),
          Expanded(
            child: Text(
              text,
              style: AppTypography.bodySmall.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

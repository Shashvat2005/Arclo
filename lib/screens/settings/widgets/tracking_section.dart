import 'package:car_tracker/core/location/accuracy_mode.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/screens/settings/widgets/settings_section.dart';
import 'package:car_tracker/screens/settings/widgets/settings_tile.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:flutter/material.dart';

/// Settings that change how a trip is recorded.
class TrackingSection extends StatefulWidget {
  const TrackingSection({super.key});

  @override
  State<TrackingSection> createState() => _TrackingSectionState();
}

class _TrackingSectionState extends State<TrackingSection> {
  final _settings = TrackingSettingsService.instance;

  late Duration _threshold = _settings.cachedStopThreshold;
  late LocationAccuracyMode _accuracy = _settings.cachedAccuracyMode;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final threshold = await _settings.loadStopThreshold();
    final accuracy = await _settings.loadAccuracyMode();

    if (!mounted) return;
    setState(() {
      _threshold = threshold;
      _accuracy = accuracy;
      _loading = false;
    });
  }

  /// Slides without touching the database; the value is written once the
  /// gesture ends, so a drag across the range is one write, not thirty.
  void _previewThreshold(double index) {
    final option = TrackingSettingsService.options[index.round()];
    if (option == _threshold) return;
    setState(() => _threshold = option);
  }

  Future<void> _commitThreshold(double index) async {
    await _settings.saveStopThreshold(
      TrackingSettingsService.options[index.round()],
    );
  }

  Future<void> _editAccuracy() async {
    final chosen = await showModalBottomSheet<LocationAccuracyMode>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      isScrollControlled: true,
      builder: (_) => _AccuracySheet(selected: _accuracy),
    );

    if (chosen == null || !mounted) return;

    await _settings.saveAccuracyMode(chosen);
    if (!mounted) return;
    setState(() => _accuracy = chosen);
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      title: 'Tracking',
      children: [
        // One control, so the row and its slider stay in a single Column
        // rather than being split by a divider.
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsTile(
              icon: Icons.local_parking_rounded,
              title: 'Automatic Stops',
              subtitle:
                  'Stationary periods longer than this are recorded as stops.',
              trailing: _Value(
                showChevron: false,
                text: _loading
                    ? '—'
                    : TrackingSettingsService.describe(_threshold),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.md,
              ),
              child: _ThresholdSlider(
                threshold: _threshold,
                enabled: !_loading,
                onChanged: _previewThreshold,
                onChangeEnd: _commitThreshold,
              ),
            ),
          ],
        ),
        SettingsTile(
          icon: Icons.satellite_alt_rounded,
          title: 'Location Accuracy',
          subtitle: 'How hard the app works the GPS while recording',
          trailing: _Value(text: _loading ? '—' : _accuracy.label),
          onTap: _loading ? null : _editAccuracy,
        ),
      ],
    );
  }
}

/// The stop threshold, as a slider over [TrackingSettingsService.options].
///
/// Index-based rather than seconds-based: the steps are deliberately uneven,
/// so a linear slider over seconds would give a third of its travel to the
/// half-minute that matters and squeeze the rest.
class _ThresholdSlider extends StatelessWidget {
  const _ThresholdSlider({
    required this.threshold,
    required this.enabled,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final Duration threshold;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final options = TrackingSettingsService.options;
    final index = TrackingSettingsService.indexOf(threshold).toDouble();

    final boundStyle = AppTypography.labelSmall.copyWith(
      color: colors.textTertiary,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: colors.brand,
            inactiveTrackColor: colors.brand.withValues(alpha: 0.18),
            thumbColor: Colors.white,
            overlayColor: colors.brand.withValues(alpha: 0.12),
            // The steps are close together; tick marks would read as noise.
            showValueIndicator: ShowValueIndicator.never,
            trackHeight: 4,
          ),
          child: Slider(
            value: index,
            min: 0,
            max: (options.length - 1).toDouble(),
            divisions: options.length - 1,
            onChanged: enabled ? onChanged : null,
            onChangeEnd: enabled ? onChangeEnd : null,
            semanticFormatterCallback: (value) =>
                'Automatic stop threshold, '
                '${TrackingSettingsService.describe(options[value.round()])}',
          ),
        ),
        // The ends of the range, so the slider says what it spans without a
        // tick under every step.
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              TrackingSettingsService.describe(options.first),
              style: boundStyle,
            ),
            Text(
              TrackingSettingsService.describe(options.last),
              style: boundStyle,
            ),
          ],
        ),
      ],
    );
  }
}

/// The current value, with the chevron a tappable row would have shown.
///
/// The stops row sets [showChevron] false: its control is the slider directly
/// underneath, so a chevron would promise a screen that does not exist.
class _Value extends StatelessWidget {
  const _Value({required this.text, this.showChevron = true});

  final String text;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text,
          style: AppTypography.labelMedium.copyWith(color: colors.textPrimary),
        ),
        if (showChevron) ...[
          const SizedBox(width: AppSpacing.xs),
          Icon(
            Icons.chevron_right_rounded,
            size: AppSpacing.iconSm,
            color: colors.textTertiary,
          ),
        ],
      ],
    );
  }
}

class _SheetShell extends StatelessWidget {
  const _SheetShell({
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;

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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(
                      top: AppSpacing.buttonCardGap,
                    ),
                    decoration: BoxDecoration(
                      color: colors.borderStrong,
                      borderRadius: BorderRadius.circular(
                        AppRadii.sheetHandle,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    AppSpacing.tight,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: AppTypography.headlineMedium.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        subtitle,
                        style: AppTypography.bodySmall.copyWith(
                          color: colors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                ...children,
                const SizedBox(height: AppSpacing.md),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AccuracySheet extends StatelessWidget {
  const _AccuracySheet({required this.selected});

  final LocationAccuracyMode selected;

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      title: 'Location Accuracy',
      subtitle:
          'Controls the accuracy the app requests, how often it updates, and '
          'how strictly it filters. It cannot choose satellite systems — iOS '
          'decides that itself.',
      children: [
        for (final mode in LocationAccuracyMode.values)
          _OptionRow(
            title: mode.label,
            subtitle: mode.summary,
            isSelected: mode == selected,
            onTap: () => Navigator.pop(context, mode),
          ),
      ],
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.title,
    required this.isSelected,
    required this.onTap,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      label: subtitle == null ? title : '$title. $subtitle',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.buttonCardGap,
              ),
              child: Row(
                children: [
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
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            style: AppTypography.bodySmall.copyWith(
                              color: colors.textTertiary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (isSelected) ...[
                    const SizedBox(width: AppSpacing.buttonCardGap),
                    Icon(
                      Icons.check_rounded,
                      size: AppSpacing.iconSm,
                      color: colors.brand,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

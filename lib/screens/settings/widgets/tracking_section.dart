import 'package:car_tracker/core/location/accuracy_mode.dart';
import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/design/widgets/value_wheel.dart';
import 'package:car_tracker/screens/settings/search/settings_search_entry.dart';
import 'package:car_tracker/screens/settings/widgets/settings_section.dart';
import 'package:car_tracker/screens/settings/widgets/tracking_tuning_screen.dart';
import 'package:car_tracker/screens/settings/widgets/settings_tile.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:flutter/material.dart';

/// Settings that change how a trip is recorded.
class TrackingSection extends StatefulWidget {
  const TrackingSection({super.key, this.searchAnchors = const {}});

  final Map<SettingsSearchEntry, GlobalKey> searchAnchors;

  /// Keys for the three wheels in this section, so a test can address one
  /// without depending on the order they happen to be built in.
  static const Key stopThresholdSliderKey = ValueKey('stop-threshold-slider');
  static const Key maxAccuracySliderKey = ValueKey(
    'filter-max-accuracy-slider',
  );
  static const Key minMovementSliderKey = ValueKey(
    'filter-min-movement-slider',
  );

  @override
  State<TrackingSection> createState() => _TrackingSectionState();
}

class _TrackingSectionState extends State<TrackingSection> {
  final _settings = TrackingSettingsService.instance;

  late Duration _threshold = _settings.cachedStopThreshold;
  late LocationAccuracyMode _accuracy = _settings.cachedAccuracyMode;
  late FilterSettings _filter = _settings.cachedFilterSettings;

  /// Only true when the values on screen would be placeholders.
  ///
  /// The services cache what they have read, and Home warms them at launch,
  /// so by the time Settings is opened the answers are usually already here.
  /// Starting at `true` regardless meant showing an em-dash and a dead row
  /// for a frame while re-reading something already known.
  late bool _loading = !_settings.isLoaded;

  @override
  void initState() {
    super.initState();
    _settings.addListener(_syncFromSettings);
    if (_loading) _load();
  }

  @override
  void dispose() {
    _settings.removeListener(_syncFromSettings);
    super.dispose();
  }

  void _syncFromSettings() {
    setState(() {
      _threshold = _settings.cachedStopThreshold;
      _accuracy = _settings.cachedAccuracyMode;
      _filter = _settings.cachedFilterSettings;
    });
  }

  Future<void> _load() async {
    await Future.wait([
      _settings.loadStopThreshold(),
      _settings.loadAccuracyMode(),
      _settings.loadFilterSettings(),
    ]);
    if (!mounted) return;
    _loading = false;
    _syncFromSettings();
  }

  /// Slides without touching the database; the value is written once the
  /// gesture ends, so a drag across the range is one write, not thirty.
  void _previewThreshold(double index) {
    final option = TrackingSettingsService.options[index.round()];
    if (option == _threshold) return;
    setState(() => _threshold = option);
  }

  Future<void> _commitThreshold(double index) => _settings.saveStopThreshold(
    TrackingSettingsService.options[index.round()],
  );

  Future<void> _editPreset() async {
    final selected = _settings.cachedPreset;
    final chosen = await showModalBottomSheet<TrackingPreset>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      isScrollControlled: true,
      builder: (sheetContext) => _SheetShell(
        title: 'Tracking Preset',
        subtitle:
            'Applies GPS accuracy, automatic stops, route filtering, and advanced tracking settings.',
        children: [
          for (final preset in TrackingPreset.values)
            _OptionRow(
              title: preset.label,
              subtitle: preset.description,
              isSelected: preset == selected,
              onTap: () => Navigator.pop(sheetContext, preset),
            ),
        ],
      ),
    );

    if (chosen == null || !mounted) return;
    await _settings.applyPreset(chosen);
  }

  Future<void> _commitMinimumMovement(double value) =>
      _settings.saveFilterSettings(minMovementDistance: value);

  Future<void> _commitMaxAccuracy(double value) =>
      _settings.saveFilterSettings(maxAccuracy: value);

  Future<void> _openAdvancedTracking() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const TrackingTuningScreen()),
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
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final preset = _settings.cachedPreset;
    final presetLabel = preset.label;
    return SettingsSection(
      title: 'Tracking',
      children: [
        SettingsTile(
          key: widget.searchAnchors[SettingsSearchEntry.preset],
          icon: switch (preset) {
            TrackingPreset.walk => Icons.directions_walk_rounded,
            TrackingPreset.car => Icons.directions_car_rounded,
            TrackingPreset.custom => Icons.tune_rounded,
          },
          iconColor: switch (preset) {
            TrackingPreset.walk => colors.success,
            TrackingPreset.car => colors.brand,
            TrackingPreset.custom => colors.warning,
          },
          title: 'Tracking Preset',
          subtitle: 'Choose Walk, Car, or your own settings',
          semanticValue: _loading ? null : presetLabel,
          trailing: _Value(text: _loading ? '—' : presetLabel),
          onTap: _loading ? null : _editPreset,
        ),
        // One control, so the row and its wheel stay in a single Column
        // rather than being split by a divider.
        Column(
          key: widget.searchAnchors[SettingsSearchEntry.stops],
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
              child: _ThresholdWheel(
                threshold: _threshold,
                enabled: !_loading,
                onChanged: _previewThreshold,
                onChangeEnd: _commitThreshold,
              ),
            ),
          ],
        ),
        SettingsTile(
          key: widget.searchAnchors[SettingsSearchEntry.accuracy],
          icon: _accuracy == LocationAccuracyMode.batterySaving
              ? Icons.battery_saver_rounded
              : Icons.satellite_alt_rounded,
          iconColor: switch (_accuracy) {
            LocationAccuracyMode.batterySaving => colors.success,
            LocationAccuracyMode.maximum => colors.warning,
            _ => colors.brand,
          },
          title: 'Location Accuracy',
          subtitle: 'GPS precision and battery use',
          semanticValue: _loading ? null : _accuracy.label,
          trailing: _Value(text: _loading ? '—' : _accuracy.label),
          onTap: _loading ? null : _editAccuracy,
        ),
        // The route filter. Every usable fix is recorded whatever these say —
        // they decide which of them are joined up into the drawn route, and
        // so which are measured for distance and speed.
        Column(
          key: widget.searchAnchors[SettingsSearchEntry.routeFilter],
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsTile(
              icon: Icons.filter_alt_rounded,
              title: 'Route Filter',
              subtitle: 'Set which GPS fixes contribute to the filtered route.',
              trailing: _Value(
                showChevron: false,
                text: _loading ? '—' : '${_filter.maxAccuracy.round()} m',
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.md,
              ),
              child: Column(
                children: [
                  _FilterWheel(
                    key: widget.searchAnchors[SettingsSearchEntry.maxAccuracy],
                    wheelKey: TrackingSection.maxAccuracySliderKey,
                    label: 'Ignore fixes less accurate than',
                    value: _filter.maxAccuracy,
                    min: TrackingParameter.maxAccuracy.minimum,
                    max: TrackingParameter.maxAccuracy.maximum,
                    enabled: !_loading,
                    onChanged: (value) => setState(
                      () => _filter = _filter.copyWith(maxAccuracy: value),
                    ),
                    onChangeEnd: _commitMaxAccuracy,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _FilterWheel(
                    key: widget.searchAnchors[SettingsSearchEntry.minMovement],
                    wheelKey: TrackingSection.minMovementSliderKey,
                    label: 'Minimum movement between points',
                    value: _filter.minMovementDistance,
                    min: TrackingParameter.minMovement.minimum,
                    max: TrackingParameter.minMovement.maximum,
                    enabled: !_loading,
                    onChanged: (value) => setState(
                      () => _filter = _filter.copyWith(
                        minMovementDistance: value,
                      ),
                    ),
                    onChangeEnd: _commitMinimumMovement,
                  ),
                ],
              ),
            ),
          ],
        ),
        SettingsTile(
          key: widget.searchAnchors[SettingsSearchEntry.advanced],
          icon: Icons.tune_rounded,
          title: 'Advanced Tracking',
          subtitle: 'Speed limits, stop sensitivity, and GPS heading',
          onTap: _loading ? null : _openAdvancedTracking,
        ),
      ],
    );
  }
}

/// The stop threshold, as a wheel over [TrackingSettingsService.options].
///
/// Index-based rather than seconds-based: the steps are deliberately uneven,
/// so a linear slider over seconds would give a third of its travel to the
/// half-minute that matters and squeeze the rest.
class _ThresholdWheel extends StatelessWidget {
  const _ThresholdWheel({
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
        ValueWheel(
          key: TrackingSection.stopThresholdSliderKey,
          value: index,
          min: 0,
          max: (options.length - 1).toDouble(),
          divisions: options.length - 1,
          label: 'Automatic stop threshold',
          formatValue: (value) =>
              TrackingSettingsService.describe(options[value.round()]),
          onChanged: enabled ? onChanged : null,
          onChangeEnd: enabled ? onChangeEnd : null,
        ),
        const SizedBox(height: AppSpacing.xs),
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
/// The stops row sets [showChevron] false: its control is the wheel directly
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
        // Bounded and ellipsised. Unconstrained, a value like "Navigation" is
        // 262pt wide at 2.0x text scale — wider than the row has left once the
        // icon and the title are placed, which squeezed the title to zero and
        // overflowed by 24pt. It went unnoticed because the section could
        // never reach its loaded state in a widget test, so no test ever saw a
        // real value here.
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 140),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.labelMedium.copyWith(
              color: colors.textPrimary,
            ),
          ),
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
                      borderRadius: BorderRadius.circular(AppRadii.sheetHandle),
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
      onTap: onTap,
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

/// One route-filter knob, in metres.
class _FilterWheel extends StatelessWidget {
  const _FilterWheel({
    super.key,
    required this.wheelKey,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.enabled,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final Key wheelKey;
  final String label;
  final double value;
  final double min;
  final double max;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.labelSmall.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AppSpacing.tight),
        ValueWheel(
          key: wheelKey,
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: (max - min).round(),
          label: label,
          formatValue: (value) => '${value.round()} m',
          onChanged: enabled ? onChanged : null,
          onChangeEnd: enabled ? onChangeEnd : null,
        ),
      ],
    );
  }
}

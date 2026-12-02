import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets/value_wheel.dart';
import 'package:car_tracker/screens/settings/search/settings_search_entry.dart';
import 'package:car_tracker/screens/settings/widgets/settings_section.dart';
import 'package:car_tracker/screens/settings/widgets/settings_tile.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

class TrackingTuningScreen extends StatefulWidget {
  const TrackingTuningScreen({super.key, this.initialSetting});

  final SettingsSearchEntry? initialSetting;

  @override
  State<TrackingTuningScreen> createState() => _TrackingTuningScreenState();
}

class _TrackingTuningScreenState extends State<TrackingTuningScreen> {
  final _initialAnchor = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.initialSetting == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _initialAnchor.currentContext;
      if (target != null) Scrollable.ensureVisible(target);
    });
  }

  Widget _target(SettingsSearchEntry entry, Widget child) {
    if (entry != widget.initialSetting) return child;
    return DecoratedBox(
      key: _initialAnchor,
      decoration: BoxDecoration(
        color: context.colors.brandSoft,
        borderRadius: AppRadii.mdBR,
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Advanced Tracking')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                    child: Text(
                      'Settings apply when recording starts.',
                      style: AppTypography.bodyMedium.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  SettingsSection(
                    title: 'Route Filter',
                    children: [
                      _target(
                        SettingsSearchEntry.maxSpeed,
                        const _TuningWheel(
                          parameter: TrackingParameter.maxSpeed,
                          title: 'Maximum Plausible Speed',
                          description:
                              'Exclude fixes that imply a speed above this limit.',
                          speed: true,
                        ),
                      ),
                      _target(
                        SettingsSearchEntry.jumpTolerance,
                        const _TuningWheel(
                          parameter: TrackingParameter.jumpTolerance,
                          title: 'GPS Jump Tolerance',
                          description:
                              'Allow for differences between reported speed and the speed between fixes.',
                          speed: true,
                        ),
                      ),
                    ],
                  ),
                  SettingsSection(
                    title: 'Stop Detection',
                    children: [
                      _target(
                        SettingsSearchEntry.stationarySpeed,
                        const _TuningWheel(
                          parameter: TrackingParameter.stationarySpeed,
                          title: 'Stationary Speed',
                          description:
                              'A fix at or below this speed can start a stop.',
                          speed: true,
                        ),
                      ),
                      _target(
                        SettingsSearchEntry.movingSpeed,
                        const _TuningWheel(
                          parameter: TrackingParameter.movingSpeed,
                          title: 'Moving Speed',
                          description: 'A fix above this speed ends a stop.',
                          speed: true,
                        ),
                      ),
                      _target(
                        SettingsSearchEntry.stopDrift,
                        const _TuningWheel(
                          parameter: TrackingParameter.stopDrift,
                          title: 'Minimum Drift Tolerance',
                          description:
                              'Allow this much GPS drift before treating it as movement. Larger GPS error can increase this allowance.',
                        ),
                      ),
                    ],
                  ),
                  SettingsSection(
                    title: 'Map Heading',
                    children: [
                      _target(
                        SettingsSearchEntry.courseSpeed,
                        const _TuningWheel(
                          parameter: TrackingParameter.courseSpeed,
                          title: 'Minimum Heading Speed',
                          description:
                              'Use GPS direction once movement reaches this speed.',
                          speed: true,
                        ),
                      ),
                    ],
                  ),
                  if (Theme.of(context).platform == TargetPlatform.iOS)
                    SettingsSection(
                      title: 'Core Location',
                      children: [
                        _target(
                          SettingsSearchEntry.gpsActivity,
                          const _ActivityPicker(),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TuningWheel extends StatefulWidget {
  const _TuningWheel({
    required this.parameter,
    required this.title,
    required this.description,
    this.speed = false,
  });

  final TrackingParameter parameter;
  final String title;
  final String description;
  final bool speed;

  @override
  State<_TuningWheel> createState() => _TuningWheelState();
}

class _TuningWheelState extends State<_TuningWheel> {
  final _settings = TrackingSettingsService.instance;
  late double _value = _settings.cachedTuning(widget.parameter);

  @override
  void initState() {
    super.initState();
    _settings.addListener(_syncValue);
  }

  @override
  void dispose() {
    _settings.removeListener(_syncValue);
    super.dispose();
  }

  void _syncValue() {
    final value = _settings.cachedTuning(widget.parameter);
    if (_value != value) setState(() => _value = value);
  }

  String _format(double value) {
    final locale = MaterialLocalizations.of(context);
    if (!widget.speed) return '${locale.formatDecimal(value.round())} m';
    final kmh = value * 3.6;
    return kmh >= 10 && widget.parameter.step * 3.6 >= 1
        ? '${locale.formatDecimal(kmh.round())} km/h'
        : '${kmh.toStringAsFixed(1)} km/h';
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final parameter = widget.parameter;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title, style: AppTypography.labelLarge),
          const SizedBox(height: AppSpacing.xs),
          Text(
            widget.description,
            style: AppTypography.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.tight),
          ValueWheel(
            key: ValueKey(parameter.key),
            value: _value,
            min: parameter.minimum,
            max: parameter.maximum,
            divisions:
                ((parameter.maximum - parameter.minimum) / parameter.step)
                    .round(),
            label: widget.title,
            formatValue: _format,
            onChanged: (value) => setState(() => _value = value),
            onChangeEnd: (value) => _settings.saveTuning(parameter, value),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
      ),
    );
  }
}

class _ActivityPicker extends StatelessWidget {
  const _ActivityPicker();

  static final _settings = TrackingSettingsService.instance;
  static const _labels = {
    ActivityType.automotiveNavigation: 'Automotive Navigation',
    ActivityType.fitness: 'Fitness',
    ActivityType.otherNavigation: 'Other Navigation',
    ActivityType.other: 'General',
    ActivityType.airborne: 'Airborne',
  };

  Future<void> _chooseActivity(BuildContext context) async {
    final selected = await showDialog<ActivityType>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('GPS Activity Hint'),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: Text('Helps iOS manage location updates during recording.'),
          ),
          RadioGroup<ActivityType>(
            groupValue: _settings.cachedActivityType,
            onChanged: (type) => Navigator.pop(context, type),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in _labels.entries)
                  RadioListTile<ActivityType>(
                    value: entry.key,
                    title: Text(entry.value),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    if (!context.mounted || selected == null) return;
    await _settings.saveActivityType(selected);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _settings,
      builder: (context, _) {
        final selected = _labels[_settings.cachedActivityType]!;
        return SettingsTile(
          icon: Icons.gps_fixed_rounded,
          title: 'GPS Activity Hint',
          subtitle: selected,
          semanticValue: selected,
          onTap: () => _chooseActivity(context),
        );
      },
    );
  }
}

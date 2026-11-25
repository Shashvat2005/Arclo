import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/screens/settings/widgets/settings_section.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

class TrackingTuningScreen extends StatelessWidget {
  const TrackingTuningScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Advanced Tracking')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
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
                const SettingsSection(
                  title: 'Route Filter',
                  children: [
                    _TuningSlider(
                      parameter: TrackingParameter.maxSpeed,
                      title: 'Maximum Plausible Speed',
                      description:
                          'Exclude fixes that imply a speed above this limit.',
                      speed: true,
                    ),
                    _TuningSlider(
                      parameter: TrackingParameter.jumpTolerance,
                      title: 'GPS Jump Tolerance',
                      description:
                          'Allow for differences between reported speed and the speed between fixes.',
                      speed: true,
                    ),
                  ],
                ),
                const SettingsSection(
                  title: 'Stop Detection',
                  children: [
                    _TuningSlider(
                      parameter: TrackingParameter.stationarySpeed,
                      title: 'Stationary Speed',
                      description:
                          'A fix at or below this speed can start a stop.',
                      speed: true,
                    ),
                    _TuningSlider(
                      parameter: TrackingParameter.movingSpeed,
                      title: 'Moving Speed',
                      description: 'A fix above this speed ends a stop.',
                      speed: true,
                    ),
                    _TuningSlider(
                      parameter: TrackingParameter.stopDrift,
                      title: 'Minimum Drift Tolerance',
                      description:
                          'Allow this much GPS drift before treating it as movement. Larger GPS error can increase this allowance.',
                    ),
                  ],
                ),
                const SettingsSection(
                  title: 'Map Heading',
                  children: [
                    _TuningSlider(
                      parameter: TrackingParameter.courseSpeed,
                      title: 'Minimum Heading Speed',
                      description:
                          'Use GPS direction once movement reaches this speed.',
                      speed: true,
                    ),
                  ],
                ),
                if (Theme.of(context).platform == TargetPlatform.iOS)
                  const SettingsSection(
                    title: 'Core Location',
                    children: [_ActivityPicker()],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TuningSlider extends StatefulWidget {
  const _TuningSlider({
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
  State<_TuningSlider> createState() => _TuningSliderState();
}

class _TuningSliderState extends State<_TuningSlider> {
  final _settings = TrackingSettingsService.instance;
  late double _value = _settings.cachedTuning(widget.parameter);

  String _format(double value) {
    final locale = MaterialLocalizations.of(context);
    if (!widget.speed) return '${locale.formatDecimal(value.round())} m';
    final kmh = value * 3.6;
    return kmh >= 10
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
          Slider(
            key: ValueKey(parameter.key),
            value: _value,
            min: parameter.minimum,
            max: parameter.maximum,
            divisions:
                ((parameter.maximum - parameter.minimum) / parameter.step)
                    .round(),
            label: _format(_value),
            semanticFormatterCallback: (value) =>
                '${widget.title}, ${_format(value)}',
            onChanged: (value) => setState(() => _value = value),
            onChangeEnd: (value) => _settings.saveTuning(parameter, value),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: ExcludeSemantics(
              child: Text(
                _format(_value),
                style: AppTypography.labelMedium.copyWith(color: colors.brand),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
      ),
    );
  }
}

class _ActivityPicker extends StatelessWidget {
  const _ActivityPicker();

  static const _labels = {
    ActivityType.automotiveNavigation: 'Automotive Navigation',
    ActivityType.fitness: 'Fitness',
    ActivityType.otherNavigation: 'Other Navigation',
    ActivityType.other: 'General',
    ActivityType.airborne: 'Airborne',
  };

  @override
  Widget build(BuildContext context) {
    final settings = TrackingSettingsService.instance;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: DropdownButtonFormField<ActivityType>(
        initialValue: settings.cachedActivityType,
        isExpanded: true,
        itemHeight: null,
        decoration: const InputDecoration(
          labelText: 'GPS Activity Hint',
          helperText: 'Helps iOS manage location updates during recording.',
          helperMaxLines: 3,
        ),
        items: [
          for (final entry in _labels.entries)
            DropdownMenuItem(
              value: entry.key,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Text(entry.value),
              ),
            ),
        ],
        onChanged: (type) {
          if (type != null) settings.saveActivityType(type);
        },
      ),
    );
  }
}

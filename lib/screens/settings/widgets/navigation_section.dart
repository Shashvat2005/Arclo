import 'package:car_tracker/core/navigation/route_preferences.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/screens/settings/widgets/settings_section.dart';
import 'package:car_tracker/screens/settings/widgets/settings_tile.dart';
import 'package:car_tracker/services/navigation/navigation_services.dart';
import 'package:car_tracker/services/navigation/routing_settings_service.dart';
import 'package:flutter/material.dart';

/// Where routes come from, and how the user wants to be routed.
///
/// Deliberately its own section, next to Maps rather than inside it. The map
/// is what you look at and routing is what you follow; they are separate
/// services with separate keys and separate failure modes, and merging their
/// settings would suggest that choosing one constrains the other.
///
/// Nothing here touches recording. A routing service that is down, or absent,
/// produces a Navigation screen that cannot plan a route and a map that still
/// draws and a recorder that still records.
class NavigationSection extends StatefulWidget {
  const NavigationSection({super.key, this.settings, this.services});

  final RoutingSettingsService? settings;
  final NavigationServices? services;

  @override
  State<NavigationSection> createState() => _NavigationSectionState();
}

class _NavigationSectionState extends State<NavigationSection> {
  RoutingSettingsService get _settings =>
      widget.settings ?? RoutingSettingsService.instance;

  /// Built from the *injected* settings, not the singleton.
  ///
  /// Otherwise the capabilities shown — which avoidances exist, which
  /// priorities are offered — would come from whatever the app happens to be
  /// configured with rather than from the settings this section is editing.
  late final NavigationServices _services =
      widget.services ?? NavigationServices(routing: _settings);

  @override
  void initState() {
    super.initState();
    if (!_settings.isLoaded) _settings.load();
  }

  @override
  void dispose() {
    if (widget.services == null) _services.dispose();
    super.dispose();
  }

  Future<void> _chooseProvider() async {
    final chosen = await showModalBottomSheet<RoutingProviderKind>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      isScrollControlled: true,
      builder: (_) => _OptionSheet<RoutingProviderKind>(
        title: 'Routing Provider',
        subtitle:
            'Where routes are planned. Independent of the map you are '
            'looking at — any provider works with any map, online or offline.',
        options: [
          for (final kind in RoutingProviderKind.values)
            (
              label: kind.label,
              detail: kind.description,
              isSelected: kind == _settings.kind,
              value: kind,
            ),
        ],
      ),
    );

    if (chosen == null) return;
    await _settings.setKind(chosen);
  }

  Future<void> _editEndpoint() async {
    final updated = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      isScrollControlled: true,
      builder: (_) => _EndpointSheet(initial: _settings.endpoint),
    );

    if (updated == null) return;
    await _settings.setEndpoint(updated);
  }

  Future<void> _choosePriority() async {
    final capabilities = _services.routing.capabilities;

    final chosen = await showModalBottomSheet<RoutePriority>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      isScrollControlled: true,
      builder: (_) => _OptionSheet<RoutePriority>(
        title: 'Route Preference',
        subtitle: 'What the router should optimise for.',
        options: [
          // Only what this backend actually honours. A preference that sent
          // identical parameters would be a control that does nothing, and
          // the user would rightly conclude the app is broken.
          for (final priority in RoutePriority.values)
            if (capabilities.supportsPriority(priority))
              (
                label: priority.label,
                detail: priority.description,
                isSelected: priority == _settings.preferences.priority,
                value: priority,
              ),
        ],
      ),
    );

    if (chosen == null) return;
    await _settings.setPriority(chosen);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _settings,
      builder: (context, _) {
        final capabilities = _services.routing.capabilities;
        final problem = _settings.problem;
        final colors = AppColors.of(context);

        final avoidances = RoadAvoidance.values
            .where(capabilities.supportsAvoidance)
            .toList();

        return SettingsSection(
          title: 'Navigation',
          children: [
            SettingsTile(
              icon: Icons.alt_route_rounded,
              title: 'Routing Provider',
              subtitle: problem ?? 'Routes are planned by ${_settings.kind.label}',
              trailing: _Value(text: _settings.kind.label),
              onTap: _chooseProvider,
            ),

            if (_settings.kind.requiresEndpoint)
              SettingsTile(
                icon: Icons.dns_outlined,
                title: 'Server',
                subtitle: _settings.endpoint.isEmpty
                    ? 'Required before routes can be planned'
                    : _settings.endpoint,
                trailing: _Value(
                  text: _settings.endpoint.isEmpty ? 'Set up' : 'Edit',
                ),
                onTap: _editEndpoint,
              ),

            // Preferences only where there is a backend to honour them.
            if (capabilities.priorities.length > 1)
              SettingsTile(
                icon: Icons.tune_rounded,
                title: 'Route Preference',
                subtitle: _settings.preferences.priority.description,
                trailing: _Value(text: _settings.preferences.priority.label),
                onTap: _choosePriority,
              ),

            for (final avoidance in avoidances)
              _AvoidanceRow(
                avoidance: avoidance,
                value: _settings.preferences.avoid.contains(avoidance),
                onChanged: (value) => _settings.setAvoidance(avoidance, value),
              ),

            if (_settings.isConfigured)
              _Note(
                text:
                    '${_settings.kind.label} plans for '
                    '${_describeModes(capabilities)}. '
                    '${capabilities.supportsTransit ? '' : 'Train journeys are '
                          'not available with this provider. '}'
                    'Routing always needs a connection: an offline map is not '
                    'an offline routing graph.',
                colour: colors.textTertiary,
              )
            else
              _Note(
                text:
                    'Navigation still shows the map and still records your '
                    'drive with no routing provider — you simply cannot plan '
                    'a route.',
                colour: colors.textTertiary,
              ),
          ],
        );
      },
    );
  }

  String _describeModes(capabilities) {
    final modes = capabilities.travelModes
        .map((m) => m.label.toLowerCase())
        .toList()
      ..sort();

    if (modes.isEmpty) return 'nothing yet';
    if (modes.length == 1) return modes.single;
    return '${modes.take(modes.length - 1).join(', ')} and ${modes.last}';
  }
}

class _AvoidanceRow extends StatelessWidget {
  const _AvoidanceRow({
    required this.avoidance,
    required this.value,
    required this.onChanged,
  });

  final RoadAvoidance avoidance;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    // Built rather than a SwitchListTile: the settings sections paint their
    // own decorated container, and a ListTile inside one paints its ink onto
    // the wrong Material — which Flutter asserts about in debug.
    return Semantics(
      toggled: value,
      label: avoidance.label,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => onChanged(!value),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      avoidance.label,
                      style: AppTypography.labelLarge.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.buttonCardGap),
                  Switch.adaptive(value: value, onChanged: onChanged),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text, required this.colour});

  final String text;
  final Color colour;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.buttonCardGap,
      ),
      child: Text(
        text,
        style: AppTypography.bodySmall.copyWith(color: colour),
      ),
    );
  }
}

class _Value extends StatelessWidget {
  const _Value({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 120),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.labelMedium.copyWith(
              color: colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Icon(
          Icons.chevron_right_rounded,
          size: AppSpacing.iconSm,
          color: colors.textTertiary,
        ),
      ],
    );
  }
}

typedef _Option<T> = ({String label, String? detail, bool isSelected, T value});

class _OptionSheet<T> extends StatelessWidget {
  const _OptionSheet({
    required this.title,
    required this.subtitle,
    required this.options,
  });

  final String title;
  final String subtitle;
  final List<_Option<T>> options;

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
                for (final option in options)
                  Semantics(
                    button: true,
                    selected: option.isSelected,
                    inMutuallyExclusiveGroup: true,
                    label: '${option.label}. ${option.detail ?? ''}',
                    excludeSemantics: true,
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: () => Navigator.pop(context, option.value),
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        option.label,
                                        style: AppTypography.labelLarge
                                            .copyWith(
                                              color: colors.textPrimary,
                                            ),
                                      ),
                                      if (option.detail != null) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          option.detail!,
                                          style: AppTypography.bodySmall
                                              .copyWith(
                                                color: colors.textTertiary,
                                              ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                if (option.isSelected) ...[
                                  const SizedBox(width: AppSpacing.tight),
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

/// The routing server address.
class _EndpointSheet extends StatefulWidget {
  const _EndpointSheet({required this.initial});

  final String initial;

  @override
  State<_EndpointSheet> createState() => _EndpointSheetState();
}

class _EndpointSheetState extends State<_EndpointSheet> {
  late final TextEditingController _url = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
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
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.md,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Routing Server',
                      style: AppTypography.headlineMedium.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'The base address of a Valhalla server, without a path.',
                    style: AppTypography.bodySmall.copyWith(
                      color: colors.textTertiary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _url,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Server address',
                      hintText: 'https://valhalla.example.com',
                      border: OutlineInputBorder(
                        borderRadius: AppRadii.inputBR,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // Offered, and honestly labelled. A public demo server is a
                  // courtesy: it rate limits, it changes, and it can vanish.
                  // Wiring one in as the default would make every user of
                  // this app a load problem for someone else's project.
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.buttonCardGap),
                    decoration: BoxDecoration(
                      color: colors.warning.withValues(alpha: 0.10),
                      borderRadius: AppRadii.mdBR,
                      border: Border.all(
                        color: colors.warning.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Public demo server',
                          style: AppTypography.labelMedium.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'OpenStreetMap runs one for testing. It is rate '
                          'limited, offers no guarantees, and is not intended '
                          'for an app in daily use. Run your own for anything '
                          'more than trying this out.',
                          style: AppTypography.bodySmall.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.tight),
                        TextButton(
                          onPressed: () => setState(
                            () => _url.text =
                                RoutingSettingsService.publicDemoEndpoint,
                          ),
                          child: Text(
                            'Use it anyway',
                            style: AppTypography.labelMedium.copyWith(
                              color: colors.brand,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      Expanded(
                        child: SpringButton(
                          onPressed: () => Navigator.pop(context),
                          label: 'Cancel',
                          variant: SpringButtonVariant.secondary,
                          fullWidth: true,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.buttonCardGap),
                      Expanded(
                        child: SpringButton(
                          onPressed: () =>
                              Navigator.pop(context, _url.text.trim()),
                          label: 'Save',
                          fullWidth: true,
                          hapticType: HapticType.mediumImpact,
                        ),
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

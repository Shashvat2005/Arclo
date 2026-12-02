import 'dart:async';

import 'package:car_tracker/core/navigation/coordinate_parser.dart';
import 'package:car_tracker/core/navigation/geocoding_provider.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

/// The collapsed search field that sits at the top of Navigation.
class NavigationSearchField extends StatelessWidget {
  const NavigationSearchField({
    super.key,
    required this.onTap,
    this.destination,
    this.onClear,
  });

  final VoidCallback onTap;

  /// What is currently set, if anything.
  final GeoPlace? destination;

  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final palette = MapControlPalette.of(context);
    final place = destination;

    return Semantics(
      button: true,
      label: place == null
          ? 'Search destination'
          : 'Destination, ${place.title}. Tap to change',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadii.cardBR,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.tight,
            ),
            decoration: BoxDecoration(
              color: palette.background,
              borderRadius: AppRadii.cardBR,
              border: Border.all(color: palette.border),
              boxShadow: [
                BoxShadow(
                  color: palette.shadow,
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                Icon(
                  Icons.search_rounded,
                  size: AppSpacing.iconMd,
                  color: palette.foregroundMuted,
                ),
                const SizedBox(width: AppSpacing.buttonCardGap),
                Expanded(
                  child: Text(
                    place?.title ?? 'Search destination',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodyMedium.copyWith(
                      color: place == null
                          ? palette.foregroundMuted
                          : palette.foreground,
                    ),
                  ),
                ),
                if (place != null && onClear != null)
                  IconButton(
                    onPressed: onClear,
                    icon: Icon(
                      Icons.close_rounded,
                      size: AppSpacing.iconSm,
                      color: palette.foregroundMuted,
                    ),
                    tooltip: 'Clear destination',
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The expanded destination search.
///
/// A coordinate typed here is resolved before anything is sent anywhere — see
/// [CoordinateParser] — so somebody navigating to a pair of numbers needs no
/// key, no network and no account.
class NavigationSearchOverlay extends StatefulWidget {
  const NavigationSearchOverlay({
    super.key,
    required this.geocoding,
    this.near,
    this.recents = const [],
    this.onChooseOnMap,
    this.emptyHint,
  });

  final GeocodingProvider geocoding;

  /// Biases results towards the vehicle. Optional: the app works before the
  /// first fix.
  final LatLng? near;

  /// Recently chosen destinations, newest first. Bounded and held in memory
  /// by the caller — no new persistence layer for this.
  final List<GeoPlace> recents;

  final VoidCallback? onChooseOnMap;
  final String? emptyHint;

  @override
  State<NavigationSearchOverlay> createState() =>
      _NavigationSearchOverlayState();
}

class _NavigationSearchOverlayState extends State<NavigationSearchOverlay> {
  final TextEditingController _query = TextEditingController();
  final FocusNode _focus = FocusNode();

  Timer? _debounce;
  List<GeoPlace> _results = const [];
  GeocodingFailure? _failure;
  bool _searching = false;

  /// Bumped per keystroke, so a slow answer for an old query is dropped
  /// rather than replacing the results for the current one.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _generation++;

    final coordinate = CoordinateParser.parse(value);
    if (coordinate != null) {
      // Answered without a request, and without waiting: the string already
      // said exactly where it means.
      setState(() {
        _failure = null;
        _searching = false;
        _results = [
          GeoPlace(
            title: CoordinateParser.format(coordinate),
            subtitle: 'Go to these coordinates',
            coordinate: coordinate,
            kind: PlaceKind.coordinate,
          ),
        ];
      });
      return;
    }

    if (value.trim().length < 2) {
      setState(() {
        _results = const [];
        _failure = null;
        _searching = false;
      });
      return;
    }

    // Typing is faster than the network. Waiting for a pause turns a
    // seven-letter place name into one request instead of six.
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(value));
  }

  Future<void> _search(String value) async {
    final generation = ++_generation;
    setState(() {
      _searching = true;
      _failure = null;
    });

    try {
      final places = await widget.geocoding.search(value, near: widget.near);
      if (!mounted || generation != _generation) return;

      setState(() {
        _results = places;
        _searching = false;
      });
    } on GeocodingFailure catch (failure) {
      if (!mounted || generation != _generation) return;

      // Search failing is a nuisance. It never touches the recording, and the
      // map behind this overlay carries on exactly as it was.
      setState(() {
        _failure = failure;
        _results = const [];
        _searching = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final showRecents = _query.text.trim().isEmpty && widget.recents.isNotEmpty;

    return Material(
      color: colors.background,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.buttonCardGap,
                AppSpacing.md,
                AppSpacing.tight,
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                    tooltip: 'Close search',
                  ),
                  Expanded(
                    child: TextField(
                      controller: _query,
                      focusNode: _focus,
                      autocorrect: false,
                      textInputAction: TextInputAction.search,
                      onChanged: _onChanged,
                      onSubmitted: _search,
                      decoration: InputDecoration(
                        hintText: 'Place, address or coordinates',
                        border: const OutlineInputBorder(
                          borderRadius: AppRadii.inputBR,
                        ),
                        isDense: true,
                        suffixIcon: _query.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close_rounded),
                                tooltip: 'Clear',
                                onPressed: () {
                                  _query.clear();
                                  _onChanged('');
                                },
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (widget.onChooseOnMap != null)
              _Row(
                icon: Icons.touch_app_outlined,
                title: 'Choose on map',
                subtitle: 'Tap anywhere to set a destination',
                onTap: widget.onChooseOnMap!,
              ),

            if (_searching) const LinearProgressIndicator(),
            if (_query.text.trim().isEmpty && widget.emptyHint != null)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(widget.emptyHint!),
              ),

            Expanded(
              child: _failure != null
                  ? _Message(
                      icon: Icons.search_off_rounded,
                      title: 'Search unavailable',
                      body: _failure!.message,
                    )
                  : ListView(
                      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                      children: [
                        if (showRecents)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.md,
                              AppSpacing.buttonCardGap,
                              AppSpacing.md,
                              AppSpacing.xs,
                            ),
                            child: Text(
                              'Recent',
                              style: AppTypography.labelSmall.copyWith(
                                color: colors.textTertiary,
                              ),
                            ),
                          ),
                        for (final place
                            in showRecents ? widget.recents : _results)
                          _PlaceRow(place: place),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaceRow extends StatelessWidget {
  const _PlaceRow({required this.place});

  final GeoPlace place;

  @override
  Widget build(BuildContext context) {
    return _Row(
      icon: switch (place.kind) {
        PlaceKind.coordinate => Icons.my_location_rounded,
        PlaceKind.address => Icons.home_outlined,
        PlaceKind.street => Icons.route_outlined,
        PlaceKind.city ||
        PlaceKind.region ||
        PlaceKind.country => Icons.location_city_rounded,
        PlaceKind.business => Icons.storefront_outlined,
        PlaceKind.landmark => Icons.account_balance_outlined,
        _ => Icons.place_outlined,
      },
      title: place.title,
      subtitle: place.subtitle.isEmpty ? place.kind.label : place.subtitle,
      onTap: () => Navigator.of(context).pop(place),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      label: '$title. $subtitle',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.tight,
              ),
              child: Row(
                children: [
                  Icon(icon, size: AppSpacing.iconMd, color: colors.brand),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.labelLarge.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                        if (subtitle.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodySmall.copyWith(
                              color: colors.textTertiary,
                            ),
                          ),
                        ],
                      ],
                    ),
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

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.section),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: AppSpacing.iconXxl, color: colors.textTertiary),
          const SizedBox(height: AppSpacing.buttonCardGap),
          Text(
            title,
            style: AppTypography.labelLarge.copyWith(color: colors.textPrimary),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            body,
            style: AppTypography.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

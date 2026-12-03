import 'dart:async';
import 'dart:math';

import 'package:car_tracker/core/location/recording_timestamp.dart';
import 'package:car_tracker/core/location/route_segments.dart';
import 'package:car_tracker/core/orientation/map_orientation.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/brand/arclo_brand.dart';
import 'package:car_tracker/design/brand/trace_mark.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/design/widgets/liquid_glass_surface.dart';
import 'package:car_tracker/core/location/route_view.dart';
import 'package:car_tracker/screens/home/widgets/route_view_selector.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/screens/home/home_mode.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/screens/home/widgets/home_bottom_card.dart';
import 'package:car_tracker/screens/home/widgets/home_mode_selector.dart';
import 'package:car_tracker/screens/home/widgets/home_map.dart';
import 'package:car_tracker/screens/home/widgets/record_button.dart';
import 'package:car_tracker/screens/home/widgets/save_trip_dialog.dart';
import 'package:car_tracker/screens/home/widgets/trip_recovery_sheet.dart';
import 'package:car_tracker/screens/home/widgets/vehicle/vehicle_select_dialog.dart';
import 'package:car_tracker/services/location_service.dart';
import 'package:car_tracker/services/permission_service.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/core/navigation/coordinate_parser.dart';
import 'package:car_tracker/core/navigation/geocoding_provider.dart';
import 'package:car_tracker/core/navigation/navigation_state.dart';
import 'package:car_tracker/core/navigation/trip_type.dart';
import 'package:car_tracker/models/navigation_metadata.dart';
import 'package:car_tracker/screens/home/navigation/navigation_card.dart';
import 'package:car_tracker/screens/home/navigation/navigation_route_layer.dart';
import 'package:car_tracker/screens/home/navigation/navigation_search.dart';
import 'package:car_tracker/screens/home/navigation/route_preview_sheet.dart';
import 'package:car_tracker/screens/home/navigation/speed_limit_badge.dart';
import 'package:car_tracker/services/navigation/navigation_controller.dart';
import 'package:car_tracker/services/navigation/navigation_services.dart';
import 'package:car_tracker/services/navigation/routing_settings_service.dart';
import 'package:car_tracker/utils/finite_value.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:car_tracker/services/compass_service.dart';
import 'package:car_tracker/models/trip_leg.dart';
import 'package:car_tracker/screens/home/widgets/travel_mode_picker.dart';
import 'package:car_tracker/screens/saved_places/saved_places_screen.dart';
import 'package:car_tracker/services/saved_places_service.dart';

enum _RecordingGps { waiting, receiving, stale, interrupted }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

/// Home is also the live tracking screen: it owns the single GPS subscription
/// and drives [TripService] for the whole recording.
///
/// That makes staying mounted a correctness requirement, not an optimisation.
/// The shell is a [PageView], which destroys the page you swipe away from, and
/// destroying this one cancels the location subscription and closes the
/// location stream — ending an active recording without telling anyone.
/// [AutomaticKeepAliveClientMixin] pins it so switching to Trips or Settings
/// mid-drive leaves the recording running.
class _HomeScreenState extends State<HomeScreen>
    with
        AutomaticKeepAliveClientMixin,
        TickerProviderStateMixin,
        WidgetsBindingObserver {
  @override
  bool get wantKeepAlive => true;

  /// Drives the recentre glide. Null whenever the camera is at rest.
  AnimationController? _cameraAnimation;

  final _displayedHeading = ValueNotifier<double?>(null);
  late final AnimationController _headingAnimation;
  double? _headingTarget;
  bool _reduceMotion = false;

  final MapController _mapController = MapController();

  final LocationService _locationService = LocationService();
  final PermissionService _permissionService = PermissionService();

  /// Map and marker orientation. One object holds the compass link, the
  /// movement bearing, and the precedence between them, so the screen never
  /// has to work out which one wins.
  final MapOrientationController _orientation = MapOrientationController();

  StreamSubscription<LocationPoint>? _subscription;

  LocationPoint? _currentLocation;
  LocationPoint? _currentPoint;

  final List<LocationPoint> _rawPoints = [];
  final List<LocationPoint> _filteredPoints = [];
  List<List<LatLng>>? _filteredSegmentsCache;
  LocationPoint? _lastDistancePoint;
  double _liveTripDistance = 0;

  bool _tracking = false;
  bool _starting = false;
  bool _paused = false;
  bool _stopping = false;
  bool _choosingSaveRoute = false;
  bool _choosingTravelMode = false;
  TravelMode _nextTravelMode = TravelMode.car;

  DateTime? _tripStartTime;

  String _statusMessage = 'Ready';
  static const _gpsTimeout = Duration(seconds: 30);
  Timer? _gpsTimer;
  _RecordingGps _gps = _RecordingGps.waiting;
  int? _gpsTripId;
  DateTime? _lastGpsFixAt;
  bool _reconnectingGps = false;

  /// Tracker or Navigation. Presentation only — see [HomeMode].
  HomeMode _mode = HomeMode.tracker;

  /// Which version of the route the live map draws.
  RouteView _routeView = RouteView.defaultView;

  StreamSubscription<double>? _compassSubscription;

  /// Routing and search, built from Settings. Deliberately unrelated to the
  /// map provider: the visible map and the routing engine are two systems,
  /// and neither reads the other's configuration.
  final NavigationServices _navigationServices = NavigationServices();

  /// The navigation session. Owns the state machine, the route, the progress
  /// and the reroute policy — and no location stream of its own.
  late final NavigationController _navigation = NavigationController(
    routingProvider: () => _navigationServices.routing,
  );

  final RoutingSettingsService _routingSettings =
      RoutingSettingsService.instance;

  /// Recently chosen destinations, newest first.
  ///
  /// Held in memory and capped. A destination history worth persisting is its
  /// own feature with its own privacy questions; a short list that survives
  /// until the app closes is genuinely useful and costs nothing.
  final List<GeoPlace> _recentDestinations = [];
  static const int _maxRecents = 5;

  /// Set while the user is picking a destination by tapping the map.
  bool _choosingOnMap = false;
  LatLng? _chosenPoint;

  /// Whether the map has laid out yet.
  ///
  /// [MapController.camera] throws before the first frame, and headings do not
  /// wait for it: a compass reading made while the
  /// map is still coming up, would otherwise take the screen down.
  bool _mapReady = false;

  @override
  void initState() {
    super.initState();
    TripService.instance.routeSaveHealth.addListener(_onRecordingSaveChanged);
    TripService.instance.stopSaveFailed.addListener(_onRecordingSaveChanged);
    unawaited(SavedPlacesService.instance.load().catchError((Object _) {}));

    _headingAnimation = AnimationController.unbounded(vsync: this)
      ..addListener(_onHeadingFrame);
    WidgetsBinding.instance.addObserver(this);
    _orientation.addListener(_onOrientationChanged);
    _loadCurrentLocation();
    // The marker keeps up with the user whether or not a trip is running. See
    // [_startLiveLocation].
    _startLiveLocation();
    _startCompass();
    // Cached so the recorder can read the user's thresholds without waiting
    // on SQLite once a trip is under way.
    TrackingSettingsService.instance.loadStopThreshold();
    TrackingSettingsService.instance.loadAccuracyMode();
    _orientation.setMinimumBearingSpeed(
      TrackingSettingsService.instance.cachedTuning(
        TrackingParameter.courseSpeed,
      ),
    );

    _navigation.addListener(_onNavigationChanged);
    _routingSettings.addListener(_onRoutingSettingsChanged);
    if (!_routingSettings.isLoaded) {
      _routingSettings.load().then((_) => _onRoutingSettingsChanged());
    } else {
      _onRoutingSettingsChanged();
    }

    // A recording the app never got to finish is offered back to the user
    // before anything else can start a new one on top of it.
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerRecovery());
  }

  /// Reconciles the UI with the recorder when the app comes back.
  ///
  /// Recording does not depend on this screen: [TripService] owns the trip and
  /// the location subscription outlives a backgrounded app. Coming back is
  /// therefore a matter of catching the UI up, never of restarting anything —
  /// no new stream, no new trip, no cleared route.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (state == AppLifecycleState.resumed) {
      _reconcileWithRecorder();
      // Idle updates are not held while the app is away, so they are picked
      // back up here. A recording is untouched: it has its own reason to keep
      // the sensor open and its own permission to do so.
      if (!TripService.instance.isRecording) _startLiveLocation();
      return;
    }

    // Leaving the foreground with no trip to record. Keeping a position
    // stream open for a marker nobody is looking at is exactly the background
    // drain the idle configuration exists to avoid.
    if (state == AppLifecycleState.paused &&
        !TripService.instance.isRecording) {
      _locationService.stopTracking();
    }
  }

  /// Corrects local flags against the service that actually owns the trip.
  ///
  /// [TripService.isRecording] is the authority; `_tracking` is only a mirror
  /// of it for the widgets to read. Where they disagree, the service wins.
  void _reconcileWithRecorder() {
    if (!mounted) return;

    final recording = TripService.instance.isRecording;
    final paused = TripService.instance.isPaused;

    if (recording == _tracking && paused == _paused) return;

    _orientation.setTracking(recording);

    setState(() {
      _tracking = recording;
      _paused = paused;

      if (!recording) {
        _gpsTimer?.cancel();
        // The recorder has no trip, so neither has the screen.
        _starting = false;
        _stopping = false;
        _tripStartTime = null;
        _clearLiveRoute();
        _statusMessage = 'Ready';
      } else {
        _statusMessage = paused ? 'Paused' : 'Tracking';
        if (paused) {
          _gpsTimer?.cancel();
        } else {
          _waitForGps();
        }
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void dispose() {
    TripService.instance.routeSaveHealth.removeListener(
      _onRecordingSaveChanged,
    );
    TripService.instance.stopSaveFailed.removeListener(_onRecordingSaveChanged);
    WidgetsBinding.instance.removeObserver(this);
    _gpsTimer?.cancel();
    _subscription?.cancel();
    _compassSubscription?.cancel();
    _cameraAnimation?.dispose();
    _headingAnimation.dispose();
    _displayedHeading.dispose();

    _orientation.removeListener(_onOrientationChanged);
    _orientation.dispose();

    _navigation.removeListener(_onNavigationChanged);
    _navigation.dispose();
    _routingSettings.removeListener(_onRoutingSettingsChanged);
    _navigationServices.dispose();

    _locationService.dispose();
    super.dispose();
  }

  void _onNavigationChanged() {
    if (mounted) setState(() {});
  }

  /// Keeps the session routing with the preferences the user last chose.
  void _onRoutingSettingsChanged() {
    if (!mounted) return;
    _navigation.preferences = _routingSettings.preferencesFor(
      _navigationServices.routing.capabilities,
    );
    setState(() {});
  }

  //----------------------------------------------------------------------
  // Navigation
  //----------------------------------------------------------------------

  /// Opens the destination search.
  Future<void> _openSearch() async {
    _navigation.beginSearch();

    final chosen = await Navigator.of(context).push<GeoPlace>(
      MaterialPageRoute<GeoPlace>(
        fullscreenDialog: true,
        builder: (_) => NavigationSearchOverlay(
          geocoding: _navigationServices.geocoding,
          near: _safeLatLng(_currentPoint ?? _currentLocation),
          recents: _recentDestinations,
          onChooseOnMap: () {
            Navigator.of(context).pop();
            _beginChooseOnMap();
          },
        ),
      ),
    );

    if (!mounted) return;

    if (chosen == null) {
      _navigation.cancelSearch();
      return;
    }

    await _setDestination(chosen);
  }

  /// Lets the user tap the map instead of typing.
  void _beginChooseOnMap() {
    _navigation.cancelSearch();
    setState(() {
      _choosingOnMap = true;
      _chosenPoint = null;
    });
  }

  void _onMapTapped(LatLng point) {
    if (!_choosingOnMap) return;
    setState(() => _chosenPoint = point);
  }

  /// Confirms a tapped point as the destination.
  ///
  /// No reverse lookup is required to route there — a point is a point. The
  /// name is decoration, fetched only if a key happens to be configured, and
  /// its absence never blocks anything.
  Future<void> _confirmChosenPoint() async {
    final point = _chosenPoint;
    if (point == null) return;

    setState(() {
      _choosingOnMap = false;
      _chosenPoint = null;
    });

    final named = await _navigationServices.geocoding.describe(point);
    if (!mounted) return;

    await _setDestination(
      named ??
          GeoPlace(
            title: CoordinateParser.format(point),
            subtitle: 'Dropped pin',
            coordinate: point,
            kind: PlaceKind.coordinate,
          ),
    );
  }

  Future<void> _setDestination(GeoPlace place) async {
    _recentDestinations
      ..removeWhere((p) => p == place)
      ..insert(0, place);
    if (_recentDestinations.length > _maxRecents) {
      _recentDestinations.removeRange(_maxRecents, _recentDestinations.length);
    }

    await _navigation.setDestination(
      place,
      origin: _safeLatLng(_currentPoint ?? _currentLocation),
    );

    if (!mounted) return;
    if (_navigation.phase == NavigationPhase.routePreview) {
      await _showRoutePreview();
    }
  }

  Future<void> _searchSavedPlace() async {
    final place = await Navigator.of(context).push<GeoPlace>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          body: NavigationSearchOverlay(
            geocoding: _navigationServices.geocoding,
            near: _mapReady ? _mapController.camera.center : null,
            emptyHint:
                'Search a place to save it. You can also press and hold on the map to save a pin.',
          ),
        ),
      ),
    );
    if (!mounted || place == null) return;
    if (_mapReady) {
      _orientation.stopFollowing();
      _mapController.move(place.coordinate, 16);
    }
    await _savePlace(place.coordinate, name: place.title);
  }

  Future<void> _savePlace(LatLng coordinate, {String? name}) async {
    try {
      await showPlaceEditor(
        context,
        coordinate: coordinate,
        name: name ?? CoordinateParser.format(coordinate),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open saved places.')),
        );
      }
    }
  }

  Future<void> _showRoutePreview() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.25),
      isScrollControlled: true,
      builder: (sheetContext) => AnimatedBuilder(
        animation: _navigation,
        builder: (_, _) => RoutePreviewSheet(
          session: _navigation.session,
          preferences: _routingSettings.preferences,
          now: DateTime.now(),
          onSelect: _navigation.selectRoute,
          onStart: () {
            Navigator.pop(sheetContext);
            _startNavigation();
          },
          onCancel: () {
            Navigator.pop(sheetContext);
            _navigation.reset();
          },
        ),
      ),
    );
  }

  /// Begins following the selected route.
  ///
  /// Recording starts first and guidance second, in that order and through
  /// the ordinary trip lifecycle. There is no navigation-specific recording
  /// path: TripService starts the trip exactly as Tracker does, and only the
  /// trip's type differs.
  Future<void> _startNavigation() async {
    if (_navigation.session.route == null) return;

    if (!_tracking) {
      await _startTracking(type: TripType.navigation);
      if (!mounted) return;
      if (!_tracking) return; // Cancelled, or permission refused.
    }

    _navigation.start();
  }

  /// Ends guidance, and asks what to do with the drive.
  Future<void> _stopNavigation() async {
    final choice = await showDialog<_NavigationEnding>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.dialogBR),
        title: Text('End navigation?', style: AppTypography.headlineSmall),
        content: Text(
          'The drive has been recorded. Saving keeps it in Trips; discarding '
          'removes it.',
          style: AppTypography.bodyMedium,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('Cancel', style: AppTypography.labelLarge),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, _NavigationEnding.discard),
            child: Text(
              'Discard Trip',
              style: AppTypography.labelLarge.copyWith(
                color: AppColors.of(dialogContext).error,
              ),
            ),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, _NavigationEnding.save),
            child: Text('Save Trip', style: AppTypography.labelLarge),
          ),
        ],
      ),
    );

    if (!mounted || choice == null) return;

    if (choice == _NavigationEnding.save) {
      await _stopAndSaveTracking(navigation: _navigation.outcome.toMetadata());
      if (TripService.instance.isRecording) return;
    } else {
      // Straight through the existing lifecycle. Navigation has no discard
      // logic of its own: a trip is a trip, and duplicating the deletion path
      // is how the two drift apart.
      await _discardCurrentTrip();
    }

    if (!mounted) return;
    _navigation.reset();
  }

  /// Applies the orientation to the map, and repaints the compass.
  ///
  /// A null rotation means the user has panned away and the camera is theirs;
  /// turning it under them would fight the gesture.
  void _onOrientationChanged() {
    if (!mounted) return;

    final target = _orientation.markerBearing;
    if (target != _headingTarget) {
      _headingTarget = target;
      final displayed = _displayedHeading.value;
      if (target == null) {
        _headingAnimation.stop();
        _displayedHeading.value = null;
      } else if (displayed == null ||
          _reduceMotion ||
          !_orientation.usesMovementHeading) {
        _headingAnimation.value = target;
      } else {
        // Retarget from the rendered angle, including during an in-flight turn.
        _headingAnimation.animateTo(
          _headingAnimation.value +
              MapOrientationController.angleDelta(displayed, target),
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
        );
      }
    }

    _rotateToDisplayedHeading();
    setState(() {});
  }

  void _onHeadingFrame() {
    _displayedHeading.value = MapOrientationController.normalizeDegrees(
      _headingAnimation.value,
    );
    _rotateToDisplayedHeading();
  }

  void _rotateToDisplayedHeading() {
    if (!_mapReady || !_orientation.isFollowing) return;
    final rotation = MapOrientationController.normalizeDegrees(
      -(_displayedHeading.value ?? 0),
    );
    if (_mapController.camera.rotation != rotation) {
      _mapController.rotate(rotation);
    }
  }

  /// Switches what the map is for.
  ///
  /// Nothing about the recording changes: no trip is started or stopped, no
  /// location stream is opened or closed, and TripService is not consulted.
  /// The only effect is which heading the map prefers and what the controls
  /// below it offer.
  void _setMode(HomeMode mode) {
    if (_mode == mode) return;
    // Second line of defence behind the selector, which does not offer a mode
    // this build has frozen. Nothing should be able to route the user into
    // Navigation in V1.0, including a stale callback.
    if (!HomeMode.selectable.contains(mode)) return;

    setState(() => _mode = mode);
    _orientation.setUseMode(
      mode == HomeMode.navigation ? MapUseMode.navigation : MapUseMode.tracker,
    );
  }

  void _onRecordingSaveChanged() {
    if (mounted && _tracking) setState(() {});
  }

  String get _gpsStatus {
    if (!_tracking || _paused || _stopping) return _statusMessage;
    if (_reconnectingGps) return 'Reconnecting GPS';
    return switch (_gps) {
      _RecordingGps.waiting => 'Waiting for GPS',
      _RecordingGps.receiving =>
        TripService.instance.isStationary ? 'Stationary' : 'Recording',
      _RecordingGps.stale => 'No recent GPS fix',
      _RecordingGps.interrupted => 'GPS connection lost',
    };
  }

  void _watchForGps({DateTime? fixAt}) {
    _gpsTimer?.cancel();
    final age = fixAt == null
        ? Duration.zero
        : DateTime.now().difference(fixAt);
    final remaining = age.isNegative ? _gpsTimeout : _gpsTimeout - age;
    _gpsTimer = Timer(remaining, () {
      if (mounted && _tracking && !_paused && !_stopping) {
        setState(() => _gps = _RecordingGps.stale);
      }
    });
  }

  void _waitForGps() {
    final tripId = TripService.instance.currentTripId;
    if (_gpsTripId != tripId) {
      _gpsTripId = tripId;
      _lastGpsFixAt = null;
    }
    _gps = _RecordingGps.waiting;
    _watchForGps();
  }

  Future<void> _reconnectGps() async {
    if (_reconnectingGps || !_tracking || _paused || _stopping) return;
    setState(() {
      _reconnectingGps = true;
      _waitForGps();
    });
    try {
      final granted = await _permissionService.prepareForTracking();
      if (!mounted || !_tracking || _stopping) return;
      if (!granted) throw StateError('Location permission unavailable');
      await _locationService.reconnectTracking(
        mode: TripService.instance.activeLeg?.mode,
      );
    } catch (_) {
      _gpsTimer?.cancel();
      _gps = _RecordingGps.interrupted;
    } finally {
      if (mounted) setState(() => _reconnectingGps = false);
    }
  }

  /// The user took hold of the map, so the camera stops chasing the vehicle
  /// until they tap recentre.
  void _onUserMovedMap() {
    if (!_orientation.isFollowing) return;
    _orientation.stopFollowing();
  }

  /// Puts the camera back on the vehicle and resumes following.
  ///
  /// Orientation resumes on its own: [MapOrientationController] picks the
  /// movement bearing while a trip is running and the phone heading otherwise,
  /// so there is nothing to choose here.
  void _recenterOnVehicle() {
    final target = _safeLatLng(_currentPoint) ?? _safeLatLng(_currentLocation);

    _orientation.recenter();
    if (target == null) return;

    _animateCameraTo(target);
  }

  /// Glides the camera to [target].
  ///
  /// flutter_map only offers an instant `move`, and a jump is exactly what a
  /// recentre should not feel like, so the interpolation is driven here. Every
  /// frame is a programmatic move, which does not count as a user gesture and
  /// so cannot cancel the follow mode it was called to restore.
  void _animateCameraTo(LatLng target) {
    // Nothing to animate from before the map has laid out.
    if (!_mapReady) return;

    _cameraAnimation?.dispose();
    _cameraAnimation = null;

    final camera = _mapController.camera;

    if (MediaQuery.of(context).disableAnimations) {
      _mapController.move(target, camera.zoom);
      return;
    }

    final startLatitude = camera.center.latitude;
    final startLongitude = camera.center.longitude;
    final zoom = camera.zoom;

    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _cameraAnimation = controller;

    final eased = CurvedAnimation(
      parent: controller,
      curve: Curves.easeOutCubic,
    );

    eased.addListener(() {
      final t = eased.value;
      _mapController.move(
        LatLng(
          startLatitude + (target.latitude - startLatitude) * t,
          startLongitude + (target.longitude - startLongitude) * t,
        ),
        zoom,
      );
    });

    controller.forward().whenComplete(() {
      eased.dispose();
      if (identical(_cameraAnimation, controller)) _cameraAnimation = null;
      controller.dispose();
    });
  }

  void _startCompass() {
    _compassSubscription = CompassService.instance.headingStream.listen((
      heading,
    ) {
      if (!mounted) return;
      _orientation.updateCompass(heading);
    });
  }

  Future<LocationPoint?> _getCurrentLocation() async {
    final fix = await _locationService.getCurrentLocation();
    return fix == null
        ? null
        : RecordingTimestamp.normalize(fix, DateTime.now());
  }

  Future<void> _loadCurrentLocation() async {
    final point = await _getCurrentLocation();

    if (!mounted || point == null) return;

    setState(() {
      _currentLocation = point;
      _currentPoint = point;
    });

    final latLng = _safeLatLng(point);
    if (latLng != null && _orientation.isFollowing) {
      _mapController.move(latLng, 16);
    }
  }

  /// Subscribes to the one location stream, if it is not already subscribed.
  ///
  /// Idempotent because the stream now outlives any single trip: starting,
  /// pausing, resuming and stopping change what the *sensor* is asked for,
  /// never who is listening. Subscribing twice would deliver every fix twice
  /// and record the journey at double weight.
  void _listenForLocationUpdates() {
    if (_subscription != null) return;

    _subscription = _locationService.stream.listen(
      _onLocationReceived,
      onError: (_) {
        if (!mounted) return;
        _gpsTimer?.cancel();
        setState(() {
          _gps = _RecordingGps.interrupted;
          if (!_tracking) _statusMessage = 'GPS connection lost';
        });
      },
    );
  }

  /// Keeps the marker current while nothing is being recorded.
  ///
  /// Without this the map showed wherever the user happened to be when Home
  /// was built and stayed there until they pressed record, so the one thing
  /// the screen is for — where am I — was wrong for as long as they stood
  /// still. The idle configuration is deliberately cheaper than the recording
  /// one; see [LocationAccuracyMode.liveSettings].
  Future<void> _startLiveLocation() async {
    if (TripService.instance.isRecording) return;

    // Asked for, never demanded: the splash has already prompted, and a
    // refusal here simply leaves the marker where it was.
    final granted = await _permissionService.prepareForTracking();
    if (!mounted || !granted) return;

    // Re-checked after the await. The user can start a recording while the
    // permission dialog is up, and downgrading the sensor under a live trip
    // would quietly coarsen it.
    if (TripService.instance.isRecording) return;

    _listenForLocationUpdates();
    await _startIdleGps();
  }

  Future<void> _startIdleGps() async {
    try {
      await _locationService.startLiveUpdates();
    } catch (e) {
      debugPrint('Could not start live location: $e');
    }
  }

  Future<void> _onLocationReceived(LocationPoint fix) async {
    if (!mounted) return;

    // The stream runs whether or not a trip is being recorded, so every step
    // below that belongs to a recording is gated on this rather than on the
    // stream existing. A paused trip is not observing anything either: the
    // user has said so, and its own time is already being counted as paused.
    final recorder = TripService.instance;
    final tripId = recorder.currentTripId;
    final leg = recorder.activeLeg;
    final recording = tripId != null && !_paused && !_stopping;
    final receivedAt = DateTime.now();
    final point = RecordingTimestamp.normalize(fix, receivedAt);
    if (point == null) return;

    final freshFix =
        recording &&
        _locationService.purpose == LocationPurpose.recording &&
        _safeLatLng(point) != null &&
        point.accuracy.isFinite &&
        point.accuracy >= 0 &&
        (_lastGpsFixAt == null || point.timestamp.isAfter(_lastGpsFixAt!)) &&
        receivedAt.difference(point.timestamp) < _gpsTimeout;
    if (freshFix) _watchForGps(fixAt: point.timestamp);

    //----------------------------------------------------------
    // Update UI with raw point
    //----------------------------------------------------------

    setState(() {
      if (freshFix) {
        _gps = _RecordingGps.receiving;
        _lastGpsFixAt = point.timestamp;
      }
      _currentPoint = point;
      // Kept in step so the recentre control and the map's fallback centre
      // follow the user rather than the position Home was built at.
      _currentLocation = point;
      if (recording) _rawPoints.add(point);
    });

    //----------------------------------------------------------
    // Direction of travel, for the marker and for map follow mode
    //----------------------------------------------------------

    _orientation.updateMovement(
      bearingDegrees: point.bearing,
      speed: point.speed,
      at: point.timestamp,
      bearingAccuracy: point.bearingAccuracy,
      position: point.latLng,
      horizontalAccuracy: point.accuracy,
    );
    // An idle navigation course can expire even when this fix has no new heading.
    if (_orientation.markerBearing != _headingTarget) {
      _onOrientationChanged();
    }

    //----------------------------------------------------------
    // Filtering, route storage and stop detection all live in TripService:
    // the screen feeds it the fix and reflects what came back.
    //----------------------------------------------------------

    if (recording) {
      try {
        final update = await recorder.recordPoint(
          point,
          receivedAt: receivedAt,
        );

        if (!mounted || recorder.currentTripId != tripId) return;

        final refreshStatus =
            freshFix &&
            !_paused &&
            !_stopping &&
            identical(leg, recorder.activeLeg) &&
            _gps == _RecordingGps.receiving &&
            _lastGpsFixAt == point.timestamp;
        if (update.savedPoint != null || refreshStatus) {
          setState(() {
            final routePoint = update.savedPoint;
            if (routePoint != null) _appendFilteredPoint(routePoint);
          });
        }
      } catch (e) {
        debugPrint('Failed to record point: $e');
      }
    }

    //----------------------------------------------------------
    // Follow current location, unless the user has panned elsewhere
    //----------------------------------------------------------

    final latLng = _safeLatLng(point);

    // Coverage is checked against where the map is looking, so an archive of
    // Dubai is not offered on a drive through Salalah. Presentation only: the
    // settings service is told, and never asked.
    if (latLng != null) MapSettingsService.instance.setLocation(latLng);

    //----------------------------------------------------------
    // Guidance, from the same fix the recorder just saw.
    //
    // Pushed in rather than subscribed to. There is one location stream in
    // this app and this is not it: a navigation controller with its own
    // subscription would double the GPS load and give two slightly different
    // answers about where the vehicle is.
    //----------------------------------------------------------

    _navigation.onLocation(point);

    if (_mapReady && latLng != null && _orientation.isFollowing) {
      _mapController.move(latLng, _mapController.camera.zoom);
    }
  }

  /// Throws the current recording away, through the ordinary lifecycle.
  Future<void> _discardCurrentTrip() async {
    setState(() {
      _stopping = true;
      _statusMessage = 'Discarding trip';
    });

    try {
      await TripService.instance.discardCurrentTrip();
    } catch (e) {
      debugPrint('Failed to discard trip: $e');
    }

    await _startIdleGps();

    if (!mounted) return;
    _orientation.setTracking(false);
    setState(() {
      _tracking = false;
      _stopping = false;
      _paused = false;
      _tripStartTime = null;
      _clearLiveRoute();
      _statusMessage = 'Ready';
    });
  }

  Future<void> _startTracking({TripType type = TripType.tracking}) async {
    if (_tracking || _starting || _stopping || _choosingTravelMode) return;

    // Claimed before the first await, not after it. The vehicle selector is
    // asynchronous, so a guard set afterwards leaves the whole dialog open as
    // a re-entry window: a second tap would raise a second selector and, once
    // both were confirmed, start two trips.
    _starting = true;

    //----------------------------------------------------------
    // Select vehicle first
    //----------------------------------------------------------

    final mode = type == TripType.navigation ? TravelMode.car : _nextTravelMode;
    final vehicle = mode == TravelMode.car
        ? await _showVehicleSelectionDialog()
        : null;
    if (!mounted || (mode == TravelMode.car && vehicle == null)) {
      // Cancelled: no trip, no tracking, still on Home.
      _starting = false;
      if (mounted) setState(() => _statusMessage = 'Ready');
      return;
    }

    setState(() {
      _statusMessage = 'Preparing GPS';

      _clearLiveRoute();

      _paused = false;
    });

    //----------------------------------------------------------
    // Check permissions
    //----------------------------------------------------------

    final granted = await _permissionService.prepareForTracking();

    if (!mounted) return;

    if (!granted) {
      setState(() {
        _starting = false;
        _statusMessage = 'Location permission required';
      });
      return;
    }
    await _permissionService.requestRecordingNotifications();
    if (!mounted) return;

    //----------------------------------------------------------
    // Get current location
    //----------------------------------------------------------

    final startPoint = await _getCurrentLocation();

    if (!mounted) return;
    if (startPoint == null) {
      setState(() {
        _starting = false;
        _statusMessage = 'Unable to get current location';
      });
      return;
    }

    //----------------------------------------------------------
    // Create trip with selected vehicle
    //----------------------------------------------------------

    try {
      await TripService.instance.startTrip(
        name: '',
        startPoint: startPoint,
        vehicleId: vehicle?.id,
        mode: mode,
        // Recorded at the start, not inferred at the end: a drive begun under
        // navigation is a navigation trip even if the driver abandoned the
        // route halfway.
        type: type,
      );
    } catch (e) {
      debugPrint('Failed to create trip: $e');

      if (!mounted) return;

      setState(() {
        _starting = false;
        _statusMessage = 'Unable to create trip';
      });

      return;
    }

    //----------------------------------------------------------
    // Listen for GPS updates
    //----------------------------------------------------------

    _listenForLocationUpdates();

    _waitForGps();
    try {
      await _startRecordingGps();
    } catch (e) {
      debugPrint('Failed to start tracking: $e');
      _gpsTimer?.cancel();
      _gps = _RecordingGps.interrupted;
    }

    //----------------------------------------------------------
    // Update UI
    //----------------------------------------------------------

    if (!mounted) return;

    _orientation.setTracking(true);

    setState(() {
      _tracking = true;
      _starting = false;
      _statusMessage = 'Tracking';
      _tripStartTime = DateTime.now();

      _currentPoint = startPoint;
      _currentLocation = startPoint;
    });
  }

  Future<void> _startRecordingGps() {
    final mode = TripService.instance.activeLeg?.mode;
    _orientation.setMinimumBearingSpeed(
      TrackingSettingsService.instance.profileFor(mode).courseSpeed,
    );
    return _locationService.startTracking(mode: mode);
  }

  Future<void> _chooseTravelMode() async {
    if (_choosingTravelMode || _starting || _stopping || _reconnectingGps) {
      return;
    }
    _choosingTravelMode = true;
    final service = TripService.instance;
    final active = _tracking;
    final tripId = service.currentTripId;
    try {
      final selected = await showTravelModePicker(
        context,
        current: active
            ? service.activeLeg?.mode ?? TravelMode.car
            : _nextTravelMode,
        changing: active,
      );
      if (!mounted || selected == null) return;
      if (!active) {
        setState(() => _nextTravelMode = selected);
        return;
      }
      if (service.activeLeg?.mode == selected && selected != TravelMode.car) {
        return;
      }
      final vehicle = selected == TravelMode.car
          ? await _showVehicleSelectionDialog()
          : null;
      if (!mounted ||
          service.currentTripId != tripId ||
          (selected == TravelMode.car && vehicle == null)) {
        return;
      }
      final previous = service.activeLeg;
      await service.changeMode(selected, vehicleId: vehicle?.id);
      if (!mounted || identical(previous, service.activeLeg)) return;
      setState(() {
        if (!_paused) _waitForGps();
      });
      if (!_paused) {
        try {
          await _startRecordingGps();
        } catch (_) {
          if (mounted) {
            _gpsTimer?.cancel();
            setState(() => _gps = _RecordingGps.interrupted);
          }
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not change travel mode. Try again.'),
          ),
        );
      }
    } finally {
      _choosingTravelMode = false;
    }
  }

  /// Offers back any recording the app never finished.
  ///
  /// Handled one at a time and newest first. Nothing is decided on the user's
  /// behalf: an interrupted trip holds real distance the driver covered, so it
  /// is neither finished nor deleted without them saying so.
  Future<void> _offerRecovery() async {
    if (!mounted || _tracking || _starting) return;

    List<Trip> interrupted;
    try {
      interrupted = await TripService.instance.interruptedTrips();
    } catch (e) {
      debugPrint('Could not check for interrupted trips: $e');
      return;
    }

    for (final trip in interrupted) {
      if (!mounted || TripService.instance.isRecording) return;

      final route = await TripService.instance.getRoute(trip.id!);
      if (!mounted) return;

      final choice = await showTripRecoverySheet(
        context,
        trip: trip,
        route: route,
      );
      if (!mounted) return;

      switch (choice) {
        case TripRecoveryChoice.resume:
          await _resumeInterrupted(trip, route);
          return;
        case TripRecoveryChoice.finish:
          final selection = await showSaveTripDialog(
            context,
            allowNaming: false,
          );
          if (!mounted || selection == null) return;
          try {
            await TripService.instance.finishInterruptedTrip(
              trip,
              savedRoute: selection.route,
            );
          } catch (_) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Unable to save recovered trip')),
            );
            return;
          }
        case TripRecoveryChoice.discard:
          await TripService.instance.discardInterruptedTrip(trip.id!);
        case null:
          // Dismissed without choosing: the trip stays exactly as it is and
          // is offered again next launch. Silence is not consent to delete.
          return;
      }
    }
  }

  /// Picks an interrupted trip back up as the live recording.
  Future<void> _resumeInterrupted(Trip trip, List<LocationPoint> route) async {
    final granted = await _permissionService.prepareForTracking();
    if (!mounted || !granted) return;
    await _permissionService.requestRecordingNotifications();
    if (!mounted) return;

    try {
      await TripService.instance.resumeInterruptedTrip(trip);
    } catch (e) {
      debugPrint('Could not resume trip: $e');
      return;
    }

    _listenForLocationUpdates();
    _waitForGps();
    try {
      await _startRecordingGps();
    } catch (e) {
      _gpsTimer?.cancel();
      _gps = _RecordingGps.interrupted;
    }

    if (!mounted) return;

    _orientation.setTracking(true);

    setState(() {
      // The route recorded before the interruption is part of this trip and
      // stays on the map; the gap is drawn as a gap, not bridged.
      _clearLiveRoute();
      _rawPoints.addAll(route);
      _currentPoint ??= route.lastOrNull;
      for (final point in route.where((point) => point.isOnRoute)) {
        _appendFilteredPoint(point);
      }

      _tracking = true;
      _paused = false;
      _starting = false;
      _stopping = false;
      _tripStartTime = trip.startTime ?? trip.createdAt;
      _statusMessage = 'Tracking';
    });
  }

  /// Asks which vehicle to record with.
  ///
  /// Returns null when the user cancels, which [_startTracking] already treats
  /// as "do not start". The sheet pre-selects the default vehicle so the usual
  /// case is a single confirming tap.
  Future<Vehicle?> _showVehicleSelectionDialog() async {
    final service = VehicleService.instance;
    final vehicles = await service.getVehicles();
    final suggested = await service.suggestedVehicle();

    if (!mounted) return null;

    return showVehicleSelector(
      context,
      vehicles: vehicles,
      initialSelection: suggested,
    );
  }

  Future<void> _pauseOrResumeTracking() async {
    if (!_tracking || _stopping || _choosingTravelMode) return;

    if (!_paused) {
      // Recorded before the stream is torn down, so the paused interval
      // covers exactly the time the user was paused.
      TripService.instance.pauseTrip();
      _gpsTimer?.cancel();
      setState(() {
        _paused = true;
        _statusMessage = 'Paused';
      });
      // Dropped to the idle configuration rather than closed. Nothing is
      // recorded while paused — `_onLocationReceived` gates on it — but the
      // user can still see where they are, which is the whole reason a pause
      // is not a stop.
      await _startIdleGps();
      return;
    }

    setState(() => _statusMessage = 'Resuming GPS');
    _listenForLocationUpdates();
    try {
      await _startRecordingGps();
    } catch (_) {
      if (!mounted) return;
      // Still paused: the pause stays open so its time keeps accruing.
      setState(() => _statusMessage = 'Unable to resume GPS');
      return;
    }

    TripService.instance.resumeTrip();

    if (!mounted) return;
    setState(() {
      _paused = false;
      _waitForGps();
      _statusMessage = 'Tracking';
    });
  }

  Future<void> _stopAndSaveTracking({NavigationMetadata? navigation}) async {
    if (!_tracking || _stopping || _choosingSaveRoute || _choosingTravelMode) {
      return;
    }

    // Keep recording while the dialog is open so Cancel leaves a continuous
    // track. Once Save is confirmed, stop accepting fixes before flushing.
    _choosingSaveRoute = true;
    final selection = await showSaveTripDialog(context).whenComplete(() {
      _choosingSaveRoute = false;
    });
    if (!mounted || selection == null) return;

    final end = _currentPoint ?? _currentLocation;
    if (end == null) return;

    setState(() {
      _stopping = true;
      _statusMessage = 'Saving trip';
    });

    try {
      await TripService.instance.finishTrip(
        endPoint: end,
        tripName: selection.name,
        navigation: navigation,
        savedRoute: selection.route,
      );
    } catch (_) {
      if (!mounted) return;
      // The trip is still open in TripService and still holds its points, so
      // the honest state is "still recording, not yet saved". Staying in the
      // tracking state leaves Stop available to retry the save; claiming the
      // trip had finished would lose it.
      setState(() {
        _stopping = false;
        _statusMessage = 'Trip save failed — tap stop to retry';
      });
      return;
    }

    // Back to idle updates rather than no updates. The trip is saved; the
    // user is still somewhere, and the marker goes on saying where.
    await _startIdleGps();

    if (!mounted) return;
    _orientation.setTracking(false);
    // Only now that the write has succeeded: Home goes back to the state it
    // was in before Start was pressed, so nothing from the saved trip is left
    // on screen to be mistaken for a live one.
    setState(_resetToReady);
  }

  /// Returns Home to its idle state.
  ///
  /// Called after a trip is safely persisted, never before — the route on
  /// screen is the only copy of the recording until the database has it.
  void _resetToReady() {
    _gpsTimer?.cancel();
    _tracking = false;
    _starting = false;
    _paused = false;
    _stopping = false;
    _tripStartTime = null;

    // The finished trip's outline, and the start and end markers drawn from
    // it, belong to Trip History now.
    _clearLiveRoute();

    _statusMessage = 'Ready';
  }

  void _clearLiveRoute() {
    _rawPoints.clear();
    _filteredPoints.clear();
    _filteredSegmentsCache = null;
    _lastDistancePoint = null;
    _liveTripDistance = 0;
  }

  void _appendFilteredPoint(LocationPoint point) {
    _filteredPoints.add(point);
    _filteredSegmentsCache = null;

    final coordinate = _safeLatLng(point);
    if (coordinate == null) return;
    final previous = _lastDistancePoint;
    if (previous != null &&
        (TripService.instance.activeLeg == null ||
            !RouteGap.isGap(previous, point))) {
      _liveTripDistance += _distanceBetween(_safeLatLng(previous)!, coordinate);
    }
    _lastDistancePoint = point;
  }

  double _distanceBetween(LatLng a, LatLng b) {
    const double earthRadius = 6371000.0;
    final lat1 = _toRadians(a.latitude);
    final lat2 = _toRadians(b.latitude);
    final deltaLat = _toRadians(b.latitude - a.latitude);
    final deltaLon = _toRadians(b.longitude - a.longitude);

    final sinDeltaLat = sin(deltaLat / 2);
    final sinDeltaLon = sin(deltaLon / 2);
    final aVal =
        sinDeltaLat * sinDeltaLat +
        cos(lat1) * cos(lat2) * sinDeltaLon * sinDeltaLon;
    final c = 2 * atan2(sqrt(aVal), sqrt(1 - aVal));

    return earthRadius * c;
  }

  double _toRadians(double degrees) => degrees * 3.141592653589793 / 180;

  List<List<LatLng>> get _filteredSegments =>
      _filteredSegmentsCache ??= splitRouteAtGaps(_filteredPoints);

  LatLng? _safeLatLng(LocationPoint? point) {
    if (point == null ||
        !FiniteValue.isFiniteNumber(point.latitude) ||
        !FiniteValue.isFiniteNumber(point.longitude)) {
      return null;
    }

    return LatLng(point.latitude, point.longitude);
  }

  String _formatWholeNumber(num? value, {String fallback = '—'}) {
    if (!FiniteValue.isFiniteNumber(value)) return fallback;
    return FiniteValue.doubleValue(value).toStringAsFixed(0);
  }

  String _formatCoordinate(LocationPoint? point) {
    if (point == null) return 'Waiting';
    final lat = point.latitude;
    final lng = point.longitude;
    if (!FiniteValue.isFiniteNumber(lat) || !FiniteValue.isFiniteNumber(lng)) {
      return 'Waiting';
    }
    return '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}';
  }

  Widget? _buildActionButtons(AppColorsData colors) {
    if (_isTrackingActionHidden) return null;

    final travelMode = _tracking
        ? TripService.instance.activeLeg?.mode ?? TravelMode.car
        : _nextTravelMode;
    final modeButton = TextButton.icon(
      onPressed: _stopping || _reconnectingGps || _mode == HomeMode.navigation
          ? null
          : _chooseTravelMode,
      icon: Icon(travelModeIcon(travelMode)),
      label: Text('${travelMode.label} · Change mode'),
    );
    if (!_tracking) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          modeButton,
          TrackingActionButton(
            label: travelMode == TravelMode.car
                ? 'Start drive tracking'
                : 'Start ${travelMode.label.toLowerCase()} tracking',
            title: switch (travelMode) {
              TravelMode.car => 'Start Drive',
              TravelMode.train => 'Start Train Trip',
              TravelMode.walk => 'Start Walk',
            },
            icon: Icons.play_arrow_rounded,
            background: colors.brand,
            foreground: colors.textOnBrand,
            onTap: _startTracking,
          ),
        ],
      );
    }

    final actions = Row(
      children: [
        Expanded(
          child: TrackingActionButton(
            label: _paused ? 'Resume drive tracking' : 'Pause drive tracking',
            title: _paused ? 'Resume' : 'Pause',
            icon: _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
            background: colors.brandSoft,
            foreground: colors.brand,
            onTap: _stopping || _reconnectingGps
                ? null
                : _pauseOrResumeTracking,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: TrackingActionButton(
            label: 'Stop and save drive tracking',
            title: 'Stop & Save',
            icon: Icons.stop_rounded,
            background: colors.errorSoft,
            foreground: colors.error,
            onTap: _stopping ? null : _stopAndSaveTracking,
          ),
        ),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_mode != HomeMode.navigation) modeButton,
        if (!_paused &&
            !_stopping &&
            (_gps == _RecordingGps.stale || _gps == _RecordingGps.interrupted))
          TextButton.icon(
            onPressed: _reconnectingGps ? null : _reconnectGps,
            icon: const Icon(Icons.gps_fixed_rounded),
            label: const Text('Reconnect GPS'),
          ),
        actions,
      ],
    );
  }

  bool get _isTrackingActionHidden =>
      _starting || (_mode == HomeMode.navigation && !_tracking);

  @override
  Widget build(BuildContext context) {
    // Required by AutomaticKeepAliveClientMixin.
    super.build(context);
    final routeSave = TripService.instance.routeSaveHealth.value;
    final saveFailed = _tracking && routeSave.failed;
    final stopSaveFailed =
        _tracking && TripService.instance.stopSaveFailed.value;
    final recordingStatus = switch ((saveFailed, stopSaveFailed)) {
      (true, true) => 'Route and stop saves failed',
      (true, false) => 'Save failed',
      (false, true) => 'Stop save failed',
      (false, false) => _gpsStatus,
    };

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    final mediaQuery = MediaQuery.of(context);
    final navTop =
        mediaQuery.padding.bottom +
        AppSpacing.navBarBottomInset +
        AppSpacing.navBarHeight;
    final bottomInset = navTop + AppSpacing.lg;
    final isLandscape = mediaQuery.orientation == Orientation.landscape;
    final currentPoint = _currentPoint;
    final safeAccuracy = FiniteValue.doubleValue(
      currentPoint?.accuracy,
      min: 0,
    );
    final safeAltitude = _formatWholeNumber(currentPoint?.altitude);
    final safeSpeed = FiniteValue.doubleValue(currentPoint?.speed, min: 0);
    final safeBearing = FiniteValue.doubleValue(currentPoint?.bearing, min: 0);
    final safeCoordinates = _formatCoordinate(currentPoint);
    final safeGpsAccuracy = currentPoint == null
        ? 'Waiting'
        : '${_formatWholeNumber(currentPoint.accuracy, fallback: '0')} m';
    final safeAltitudeText = currentPoint == null ? '—' : '$safeAltitude m';

    // The guidance surfaces replace the tracker ones only while a route is
    // actually being followed. Navigation mode with no destination is still
    // just a map.
    final isNavigating =
        _mode == HomeMode.navigation && _navigation.session.isActive;

    return Scaffold(
      // Everything floating over the map takes its colours from what the map
      // is drawing. Wrapping the whole stack rather than each control means
      // switching to Satellite in Settings re-tints all of them at once, and
      // no widget below here has to know a tile URL exists.
      body: MapContrastScope(
        child: Stack(
          children: [
            Positioned.fill(
              child: HomeMap(
                mapController: _mapController,
                routeView: _routeView,
                rawSegments: _routeView.showsOriginal
                    ? splitRouteAtGaps(_rawPoints)
                    : const [],
                attributionBottomInset: navTop + AppSpacing.xs,
                filteredSegments: _filteredSegments,
                currentPoint: currentPoint,
                initialLocation: _currentLocation,
                isTracking: _tracking,
                accuracy: safeAccuracy,
                markerBearingUpdates: _displayedHeading,
                onUserMovedMap: _onUserMovedMap,
                onMapReady: () {
                  if (!mounted) return;
                  setState(() => _mapReady = true);
                  _rotateToDisplayedHeading();
                },
                // The planned route, as its own layer under the recorded
                // track. Two different claims — where a router said to go,
                // and where the vehicle actually went — and drawing them as
                // one line would hide every deviation.
                navigationLayer: isNavigating
                    ? NavigationRouteLayer(session: _navigation.session)
                    : null,
                chosenPoint: _chosenPoint,
                onMapTap: _choosingOnMap ? _onMapTapped : null,
                onMapLongPress: _choosingOnMap ? null : _savePlace,
              ),
            ),
            // What the map is for, then which route it is drawing.
            // Right-bounded so scaled-up labels cannot run off a narrow phone.
            Positioned(
              top: AppSpacing.md,
              left: AppSpacing.md,
              right: _mode == HomeMode.tracker
                  ? AppSpacing.md + 52
                  : AppSpacing.md,
              child: SafeArea(
                bottom: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!HomeMode.hasChoice) const _MapWordmark(),
                    if (!HomeMode.hasChoice &&
                        (_rawPoints.isNotEmpty || _filteredPoints.isNotEmpty))
                      const SizedBox(height: AppSpacing.sm),
                    // Navigation is frozen for V1.0, leaving one mode and
                    // so nothing to choose between; a one-segment control
                    // would be a dead button dressed as a choice. The
                    // selector returns with Navigation — see
                    // NavigationAvailability.
                    if (HomeMode.hasChoice) ...[
                      HomeModeSelector(mode: _mode, onChanged: _setMode),
                      const SizedBox(height: AppSpacing.tight),
                    ],
                    if (_mode == HomeMode.navigation)
                      NavigationSearchField(
                        onTap: _openSearch,
                        destination: _navigation.session.destination,
                        onClear: _navigation.session.hasDestination
                            ? _navigation.reset
                            : null,
                      )
                    // Only once there is a route to look at. Before that this
                    // would be a control over nothing.
                    else if (_rawPoints.isNotEmpty ||
                        _filteredPoints.isNotEmpty)
                      RouteViewSelector(
                        view: _routeView,
                        onChanged: (view) => setState(() => _routeView = view),
                      ),
                  ],
                ),
              ),
            ),
            if (_mode == HomeMode.tracker)
              Positioned(
                top: AppSpacing.md,
                right: AppSpacing.md,
                child: SafeArea(
                  bottom: false,
                  child: MapFloatButton(
                    icon: const Icon(Icons.search_rounded),
                    tooltip: 'Search places',
                    onPressed: _searchSavedPlace,
                  ),
                ),
              ),
            // Anchored above the nav bar. The column is bottom-aligned and sized
            // to its children, so the card grows upward as it expands and the
            // action buttons ride along with a constant gap.
            Positioned(
              bottom: bottomInset,
              left: AppSpacing.md + mediaQuery.padding.left,
              right: AppSpacing.md + mediaQuery.padding.right,
              child: Align(
                alignment: isLandscape
                    ? Alignment.bottomRight
                    : Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: isLandscape ? 370 : 560,
                    maxHeight: max(
                      0,
                      mediaQuery.size.height -
                          bottomInset -
                          mediaQuery.padding.top -
                          AppSpacing.md,
                    ),
                  ),
                  child: SingleChildScrollView(
                    reverse: true,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_choosingOnMap) ...[
                          _ChooseOnMapBar(
                            hasPoint: _chosenPoint != null,
                            onConfirm: _confirmChosenPoint,
                            onCancel: () => setState(() {
                              _choosingOnMap = false;
                              _chosenPoint = null;
                            }),
                          ),
                          const SizedBox(height: AppSpacing.buttonCardGap),
                        ],
                        if (isNavigating)
                          NavigationCard(
                            session: _navigation.session,
                            now: DateTime.now(),
                            onStop: _stopNavigation,
                          )
                        else ...[
                          // Sits directly above the start/stop row rather than up in
                          // the corner: it is a control the thumb reaches for while
                          // driving, and the top of the screen is the one place a
                          // thumb cannot get to one-handed.
                          Align(
                            alignment: Alignment.centerRight,
                            child: MapFloatButton(
                              icon: Icon(
                                _orientation.isFollowing
                                    ? Icons.my_location_rounded
                                    : Icons.location_searching_rounded,
                              ),
                              tooltip: 'Recentre',
                              semanticLabel: _orientation.isFollowing
                                  ? 'Map is following your vehicle'
                                  : 'Recentre map on your vehicle',
                              selected: _orientation.isFollowing,
                              onPressed: _recenterOnVehicle,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.buttonCardGap),
                          HomeBottomCard(
                            footer: _buildActionButtons(colors),
                            isDark: isDark,
                            status: recordingStatus,
                            recordingDetails: _tracking
                                ? (
                                    gpsStatus: saveFailed || stopSaveFailed
                                        ? _gpsStatus
                                        : null,
                                    lastFixAt: _lastGpsFixAt,
                                    lastSavedAt: routeSave.lastSavedAt,
                                  )
                                : null,
                            gpsAccuracy: safeGpsAccuracy,
                            altitude: safeAltitudeText,
                            coordinates: safeCoordinates,
                            currentSpeed: safeSpeed,
                            tripDuration: _tracking && _tripStartTime != null
                                ? DateTime.now().difference(_tripStartTime!)
                                : Duration.zero,
                            tripDistance: _liveTripDistance,
                            bearing: safeBearing,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // The speed limit, only where the routing data carried one. Its
            // own control rather than a line in the card: a driver glances at
            // it, and it has to be findable in the same place every time.
            if (isNavigating)
              Positioned(
                top: 50 + AppSpacing.floatButtonSize + AppSpacing.md,
                right: 16,
                child: SafeArea(
                  bottom: false,
                  child: SpeedLimitBadge(
                    currentSpeed: safeSpeed,
                    speedLimit: _navigation.progress?.speedLimit,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MapWordmark extends StatelessWidget {
  const _MapWordmark();

  @override
  Widget build(BuildContext context) {
    final palette = MapControlPalette.of(context);
    return LiquidGlassSurface(
      borderRadius: AppRadii.pillBR,
      tint: palette.background,
      showShadow: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TraceMark(
              size: 24,
              trackColor: palette.foreground,
              nodeColor: palette.foreground,
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(
              Arclo.name,
              style: AppTypography.labelLarge.copyWith(
                color: palette.foreground,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
          ],
        ),
      ),
    );
  }
}

/// The bar shown while the user is picking a destination on the map.
class _ChooseOnMapBar extends StatelessWidget {
  const _ChooseOnMapBar({
    required this.hasPoint,
    required this.onConfirm,
    required this.onCancel,
  });

  final bool hasPoint;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final palette = MapControlPalette.of(context);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.buttonCardGap),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: AppRadii.cardBR,
        border: Border.all(color: palette.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            hasPoint
                ? 'Tap again to move the pin'
                : 'Tap the map to choose a destination',
            style: AppTypography.bodySmall.copyWith(
              color: palette.foregroundMuted,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.tight),
          Row(
            children: [
              Expanded(
                child: SpringButton(
                  onPressed: onCancel,
                  label: 'Cancel',
                  variant: SpringButtonVariant.secondary,
                  fullWidth: true,
                ),
              ),
              const SizedBox(width: AppSpacing.buttonCardGap),
              Expanded(
                child: SpringButton(
                  onPressed: hasPoint ? onConfirm : null,
                  label: 'Set destination',
                  fullWidth: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What the user chose when ending navigation.
enum _NavigationEnding { save, discard }

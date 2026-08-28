import 'dart:async';
import 'dart:math';

import 'package:car_tracker/core/location/route_segments.dart';
import 'package:car_tracker/core/orientation/map_orientation.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/screens/home/home_mode.dart';
import 'package:car_tracker/screens/home/widgets/travel_mode_selector.dart';
import 'package:car_tracker/screens/home/widgets/travel_mode_sheet.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/travel_mode_service.dart';
import 'package:car_tracker/screens/home/widgets/home_bottom_card.dart';
import 'package:car_tracker/screens/home/widgets/home_mode_selector.dart';
import 'package:car_tracker/screens/home/widgets/home_map.dart';
import 'package:car_tracker/screens/home/widgets/record_button.dart';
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

  bool _tracking = false;
  bool _starting = false;
  bool _paused = false;
  bool _stopping = false;

  DateTime? _tripStartTime;

  String _statusMessage = 'Ready';

  /// Tracker or Navigation. Presentation only — see [HomeMode].
  HomeMode _mode = HomeMode.tracker;

  /// How the user is travelling. Independent of [_mode]: all eight
  /// combinations are meaningful, and neither selector constrains the other.
  final TravelModeService _travel = TravelModeService.instance;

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
  /// wait for it: a compass reading, or a travel-mode change made while the
  /// map is still coming up, would otherwise take the screen down.
  bool _mapReady = false;

  @override
  void initState() {
    super.initState();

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
    _travel.addListener(_onTravelModeChanged);
    if (!_travel.isLoaded) _travel.load();
    _orientation.setTravelMode(_travel.current);

    _navigation.addListener(_onNavigationChanged);
    _navigation.setTravelMode(_travel.current);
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

    // The orientation controller is part of what has to agree with the
    // recorder, not a separate opinion about it: while a trip is running the
    // map is course-up and the marker shows the vehicle's heading, and a
    // controller left on the wrong side of that reads the phone's compass
    // into a drive.
    _orientation.setTracking(recording);

    setState(() {
      _tracking = recording;
      _paused = paused;

      if (!recording) {
        // The recorder has no trip, so neither has the screen.
        _starting = false;
        _stopping = false;
        _tripStartTime = null;
        _rawPoints.clear();
        _filteredPoints.clear();
        _statusMessage = 'Ready';
      } else {
        _statusMessage = paused ? 'Paused' : 'Tracking';
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    _compassSubscription?.cancel();
    _cameraAnimation?.dispose();

    _travel.removeListener(_onTravelModeChanged);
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

    final rotation = _orientation.mapRotation;
    if (_mapReady &&
        rotation != null &&
        (rotation != 0 || _mapController.camera.rotation != 0)) {
      _mapController.rotate(rotation);
    }

    setState(() {});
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

  /// Changes how the user is travelling.
  ///
  /// Before recording this only moves the selector, which decides what the
  /// next trip will start as. During a recording it also asks TripService to
  /// close the open segment and open the next one — the same journey, the same
  /// route, interpreted differently from here on — and then re-points the
  /// sensor at the new kind of motion.
  ///
  /// Not refused mid-trip any more, and deliberately not confirmed either.
  /// The user tapped a mode because they have just got off a train; asking
  /// them whether they meant it is the wrong thing to do to someone standing
  /// on a platform.
  Future<void> _setTravelMode(TravelMode mode) async {
    // Mid-start and mid-save are still no: the pipeline is being built or torn
    // down, and a change landing in that window has nothing coherent to do.
    if (_starting || _stopping) return;
    if (mode == _travel.current) return;

    _travel.setCurrent(mode);

    if (!TripService.instance.isRecording) return;

    try {
      await TripService.instance.changeTravelMode(mode);
    } catch (e) {
      debugPrint('Failed to change travel mode: $e');
      if (!mounted) return;
      // The recording is unharmed — the segment write failed, not the trip —
      // but the selector would otherwise show a mode that is not in force.
      final active = TripService.instance.activeTravelMode;
      if (active != null) _travel.setCurrent(active);
      _announceMode('Could not switch to ${mode.label}');
      return;
    }

    // The segment is committed. Now the one part of a travel profile that does
    // not live in this process: Core Location's activity hint, which tells the
    // platform what kind of motion to expect and is the difference between a
    // drive treated as a drive and a drive treated as a walk.
    //
    // The recorder cannot do this itself — it holds no reference to
    // LocationService at all, which is what keeps the recording pipeline
    // independent of the sensor. So it is the screen's, and it happens *after*
    // the segment is written: a sensor that refuses to reopen must not cost us
    // the record of what the user said.
    //
    // This cancels and reopens the platform stream, because there is no other
    // way — `geolocator` refuses a second concurrent stream, so the old one has
    // to go first. On iOS that is stop/start on a single retained
    // CLLocationManager, exactly what pause and resume already do, so it costs
    // about one fix. And people change travel mode while standing still, which
    // is where that fix costs least.
    try {
      await _locationService.startTracking(travelMode: mode);
    } catch (e) {
      debugPrint('Failed to re-open GPS for ${mode.name}: $e');
      if (!mounted) return;
      // Both halves, because both are true: the mode did change, and the
      // recording now has nothing feeding it. Saying only the first would be
      // the worst of the two. [_recordingStatus] keeps saying so after the
      // line has gone, and pause-then-resume is the way back.
      setState(() {});
      _announceMode('${mode.label} mode active — GPS did not restart');
      return;
    }

    if (!mounted) return;
    _announceMode('${mode.label} mode active');
  }

  /// What the card's Status field says.
  ///
  /// While a journey is recording this is the live travel mode rather than the
  /// word "Tracking": now that a journey can be a walk, then a train, then a
  /// drive, which of those is in force is the more useful fact, and it is the
  /// one the user needs to see before deciding to change it.
  String get _recordingStatus {
    if (!_tracking || _paused || _stopping) return _statusMessage;

    // A recording with no sensor behind it must not present as healthy. This
    // field is the only place the state shows during a trip — it displaces
    // `_statusMessage` — so without this guard a journey whose stream failed
    // to reopen would go on cheerfully reading "Car". Pause and resume is the
    // way back, and both call startTracking again.
    if (_locationService.purpose == null) return 'GPS unavailable';

    return (TripService.instance.activeTravelMode ?? _travel.current).label;
  }

  /// Confirms a mode change without interrupting anyone.
  ///
  /// A line that appears and goes. The alternative — a dialog — would make
  /// every mode change a two-step negotiation, which is exactly wrong for a
  /// control whose whole purpose is to be usable while getting off a train.
  void _announceMode(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(milliseconds: 1800),
        ),
      );
  }

  /// Opens the four choices while a journey is recording.
  Future<void> _pickTravelMode() async {
    final chosen = await showTravelModeSheet(
      context,
      selected: _travel.current,
      title: 'Travel Mode',
      subtitle:
          'Changes how the rest of this journey is recorded. The trip, the '
          'route and the GPS keep running — only the filtering changes.',
    );

    if (chosen == null || !mounted) return;
    await _setTravelMode(chosen);
  }

  /// Keeps the map's bearing gate in step with the travel mode.
  ///
  /// Nothing else reacts: the mode only reaches the recording pipeline when a
  /// trip starts, which is exactly why it cannot be changed while one is
  /// running.
  void _onTravelModeChanged() {
    if (!mounted) return;
    _orientation.setTravelMode(_travel.current);
    setState(() {});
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

  Future<void> _loadCurrentLocation() async {
    final point = await _locationService.getCurrentLocation();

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
        if (mounted) setState(() => _statusMessage = 'GPS connection lost');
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
    try {
      await _locationService.startLiveUpdates(travelMode: _travel.current);
    } catch (e) {
      debugPrint('Could not start live location: $e');
    }
  }

  Future<void> _onLocationReceived(LocationPoint point) async {
    if (!mounted) return;

    // The stream runs whether or not a trip is being recorded, so every step
    // below that belongs to a recording is gated on this rather than on the
    // stream existing. A paused trip is not observing anything either: the
    // user has said so, and its own time is already being counted as paused.
    final recording =
        TripService.instance.isRecording && !_paused && !_stopping;

    //----------------------------------------------------------
    // Update UI with raw point
    //----------------------------------------------------------

    setState(() {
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
    );

    //----------------------------------------------------------
    // Filtering, route storage and stop detection all live in TripService:
    // the screen feeds it the fix and reflects what came back.
    //----------------------------------------------------------

    if (recording) {
      try {
        final update = await TripService.instance.recordPoint(point);

        if (!mounted) return;

        if (update.savedPoint != null) {
          setState(() {
            _filteredPoints.add(update.savedPoint!);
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

    await _locationService.startLiveUpdates(travelMode: _travel.current);

    _orientation.setTracking(false);

    if (!mounted) return;
    setState(() {
      _tracking = false;
      _stopping = false;
      _paused = false;
      _tripStartTime = null;
      _rawPoints.clear();
      _filteredPoints.clear();
      _statusMessage = 'Ready';
    });
  }

  Future<void> _startTracking({TripType type = TripType.tracking}) async {
    if (_tracking || _starting || _stopping) return;

    // Claimed before the first await, not after it. The vehicle selector is
    // asynchronous, so a guard set afterwards leaves the whole dialog open as
    // a re-entry window: a second tap would raise a second selector and, once
    // both were confirmed, start two trips.
    _starting = true;

    //----------------------------------------------------------
    // Select vehicle first
    //----------------------------------------------------------

    final vehicle = await _showVehicleSelectionDialog();
    if (vehicle == null || !mounted) {
      // Cancelled: no trip, no tracking, still on Home.
      _starting = false;
      if (mounted) setState(() => _statusMessage = 'Ready');
      return;
    }

    setState(() {
      _statusMessage = 'Preparing GPS';

      _rawPoints.clear();
      _filteredPoints.clear();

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

    //----------------------------------------------------------
    // Get current location
    //----------------------------------------------------------

    final startPoint = await _locationService.getCurrentLocation();

    if (!mounted || startPoint == null) {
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
        vehicleId: vehicle.id!,
        // Captured once, here. From this point the trip owns the mode and the
        // selector is locked.
        travelMode: _travel.current,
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

    try {
      await _locationService.startTracking(travelMode: _travel.current);
    } catch (e) {
      debugPrint('Failed to start tracking: $e');

      await _subscription?.cancel();
      _subscription = null;

      if (!mounted) return;

      setState(() {
        _starting = false;
        _statusMessage = 'Unable to start GPS';
      });

      return;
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
          await TripService.instance.finishInterruptedTrip(trip);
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

    try {
      await TripService.instance.resumeInterruptedTrip(trip);
    } catch (e) {
      debugPrint('Could not resume trip: $e');
      return;
    }

    // The mode of the segment that was open when the app died — not the mode
    // the journey started in, which for a walk-then-train is a different
    // answer entirely.
    //
    // `TravelModeService.current` is deliberately not persisted, so a walk
    // recorded yesterday comes back as a car today, and TripService has
    // already resumed the filter and the stop detector under the open
    // segment's mode. Setting it here puts the other three consumers of the
    // same fact on the same footing: the GPS activity hint, the map's bearing
    // gate, and the control the user is looking at. Left unset, a resumed walk
    // was gated at the car's 2 m/s, so no course was ever believed and the
    // vehicle marker never turned.
    final mode =
        TripService.instance.activeTravelMode ?? trip.resolvedTravelMode;
    _travel.setCurrent(mode);

    _listenForLocationUpdates();
    try {
      await _locationService.startTracking(travelMode: mode);
    } catch (e) {
      await _subscription?.cancel();
      _subscription = null;
      if (!mounted) return;
      setState(() => _statusMessage = 'Unable to start GPS');
      return;
    }

    if (!mounted) return;

    _orientation.setTracking(true);

    setState(() {
      // The route recorded before the interruption is part of this trip and
      // stays on the map; the gap is drawn as a gap, not bridged.
      _rawPoints
        ..clear()
        ..addAll(route);
      _filteredPoints
        ..clear()
        ..addAll(route);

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
    if (!_tracking || _stopping) return;

    if (!_paused) {
      // Recorded before the stream is torn down, so the paused interval
      // covers exactly the time the user was paused.
      TripService.instance.pauseTrip();
      // Dropped to the idle configuration rather than closed. Nothing is
      // recorded while paused — `_onLocationReceived` gates on it — but the
      // user can still see where they are, which is the whole reason a pause
      // is not a stop.
      await _locationService.startLiveUpdates(travelMode: _travel.current);
      if (!mounted) return;
      setState(() {
        _paused = true;
        _statusMessage = 'Paused';
      });
      return;
    }

    setState(() => _statusMessage = 'Resuming GPS');
    _listenForLocationUpdates();
    try {
      await _locationService.startTracking(
        // The trip's mode, for the same reason it is used on recovery: the
        // pipeline was configured with it and the sensor has to match.
        travelMode: TripService.instance.activeTravelMode ?? _travel.current,
      );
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
      _statusMessage = 'Tracking';
    });
  }

  Future<void> _stopAndSaveTracking({NavigationMetadata? navigation}) async {
    if (!_tracking || _stopping) return;

    // The trip ends when STOP is pressed, not when the naming dialog is
    // dismissed. Capture the end fix now; the stream stays live behind the
    // dialog and would otherwise push the end time minutes later.
    final endPoint = _currentPoint;

    // Show dialog to get trip name before saving
    final tripName = await _showTripNameDialog();
    if (!mounted) return;

    setState(() {
      _stopping = true;
      _statusMessage = 'Saving trip';
    });

    // Fall back to the opening fix rather than skipping the save: leaving the
    // trip unfinished would strand it in the database with no end time and
    // leave TripService holding it, which then refuses the next start.
    final end = endPoint ?? _currentLocation;

    try {
      if (end != null) {
        await TripService.instance.finishTrip(
          endPoint: end,
          tripName: tripName,
          navigation: navigation,
        );
      }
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

    // Movement bearing is gone, so the map returns to the phone heading.
    _orientation.setTracking(false);

    // Back to idle updates rather than no updates. The trip is saved; the
    // user is still somewhere, and the marker goes on saying where.
    await _locationService.startLiveUpdates(travelMode: _travel.current);

    if (!mounted) return;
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
    _tracking = false;
    _starting = false;
    _paused = false;
    _stopping = false;
    _tripStartTime = null;

    // The finished trip's outline, and the start and end markers drawn from
    // it, belong to Trip History now.
    _rawPoints.clear();
    _filteredPoints.clear();

    _statusMessage = 'Ready';
  }

  double _calculateDistance(List<LatLng> points) {
    if (points.length < 2) return 0.0;
    double distance = 0.0;
    for (int i = 1; i < points.length; i++) {
      distance += _distanceBetween(points[i - 1], points[i]);
    }
    return distance;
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

  Future<String?> _showTripNameDialog() async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Save Trip'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Trip Name (optional)',
            hintText: 'e.g., Morning commute, Road trip...',
          ),
          autofocus: true,
          textCapitalization: TextCapitalization.words,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('Skip'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  List<LatLng> get _filteredPolyline =>
      _filteredPoints.map(_safeLatLng).whereType<LatLng>().toList();

  List<List<LatLng>> get _rawSegments => splitRouteAtGaps(_rawPoints);

  List<List<LatLng>> get _filteredSegments => splitRouteAtGaps(_filteredPoints);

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

  Widget _buildActionButtons(bool isDark) {
    // Navigation mode does not offer to begin a recording — that is what
    // Tracker mode is for. A recording already under way keeps its controls in
    // both modes, though: a trip that could not be stopped from the mode the
    // driver happens to be looking at would be a trap.
    if (_mode == HomeMode.navigation && !_tracking && !_starting) {
      return const SizedBox.shrink();
    }

    if (!_tracking && !_starting) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TrackingActionButton(
            label: "Start drive tracking",
            icon: Icons.play_arrow,
            color: const Color(0xFF2563EB).withAlpha(200),
            onTap: _startTracking,
          ),
        ],
      );
    }

    if (_tracking) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (!_starting)
            TrackingActionButton(
              label: _paused ? 'Resume drive tracking' : 'Pause drive tracking',
              icon: _paused ? Icons.play_arrow : Icons.pause,
              color: const Color(0xFFF59E0B),
              onTap: _pauseOrResumeTracking,
            ),
          if (!_starting) const SizedBox(width: 46),
          TrackingActionButton(
            label: 'Stop and save drive tracking',
            icon: Icons.close,
            color: Colors.red,
            onTap: _stopAndSaveTracking,
          ),
        ],
      );
    }

    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    // Required by AutomaticKeepAliveClientMixin.
    super.build(context);

    final isDark = Theme.of(context).brightness == Brightness.dark;

    final mediaQuery = MediaQuery.of(context);
    final systemBottomInset = mediaQuery.padding.bottom;
    final bottomInset =
        systemBottomInset +
        AppSpacing.navBarBottomInset +
        AppSpacing.navBarHeight +
        AppSpacing.comfortable;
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

    // Not `_tracking`: a recording is exactly when the mode may need to
    // change. Only the two windows where the pipeline is being built or torn
    // down are closed to it.
    final modeLocked = _starting || _stopping;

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
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: HomeMap(
                  mapController: _mapController,
                  rawSegments: _rawSegments,
                  filteredSegments: _filteredSegments,
                  currentPoint: currentPoint,
                  initialLocation: _currentLocation,
                  isTracking: _tracking,
                  accuracy: safeAccuracy,
                  markerBearing: _orientation.markerBearing,
                  onUserMovedMap: _onUserMovedMap,
                  onMapReady: () {
                    if (mounted) setState(() => _mapReady = true);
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
                ),
              ),
            ),
            // The compass dial has moved to its own tab. What the map needs is
            // a recentre control, and one glyph could not honestly mean both
            // "which way is north" and "put the camera back on my vehicle".
            Positioned(
              top: 50,
              right: 16,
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
            // Both selectors in one column: what the map is for, then how the
            // user is travelling. Right-bounded so four scaled-up travel labels
            // cannot run under the recentre button on a narrow phone.
            Positioned(
              top: 50,
              left: 16,
              right: 16 + AppSpacing.floatButtonSize + AppSpacing.tight,
              child: SafeArea(
                bottom: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Navigation is frozen for V1.0, leaving one mode and
                    // so nothing to choose between; a one-segment control
                    // would be a dead button dressed as a choice. The
                    // selector returns with Navigation — see
                    // NavigationAvailability.
                    if (HomeMode.hasChoice) ...[
                      HomeModeSelector(mode: _mode, onChanged: _setMode),
                      const SizedBox(height: AppSpacing.tight),
                    ],
                    // Navigation swaps the travel selector for a destination
                    // field. The mode still applies — it is what routes are
                    // planned for — but choosing it mid-journey belongs to
                    // Settings, not to a control over the map a driver is
                    // following.
                    if (_mode == HomeMode.navigation)
                      NavigationSearchField(
                        onTap: _openSearch,
                        destination: _navigation.session.destination,
                        onClear: _navigation.session.hasDestination
                            ? _navigation.reset
                            : null,
                      )
                    else if (_tracking)
                      // Recording: one chip saying which mode is live, which
                      // opens the same four choices. The segmented control is
                      // for choosing where to begin; this is for changing
                      // part-way, and it has to say what is in force.
                      ActiveTravelModeChip(
                        mode: _travel.current,
                        onTap: _pickTravelMode,
                        enabled: !modeLocked,
                      )
                    else
                      TravelModeSelector(
                        mode: _travel.current,
                        onChanged: _setTravelMode,
                        enabled: !modeLocked,
                      ),
                  ],
                ),
              ),
            ),
            // Anchored above the nav bar. The column is bottom-aligned and sized
            // to its children, so the card grows upward as it expands and the
            // action buttons ride along with a constant gap.
            Positioned(
              bottom: bottomInset,
              left: AppSpacing.screenTight,
              right: AppSpacing.screenTight,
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
                    _buildActionButtons(isDark),
                    const SizedBox(height: AppSpacing.buttonCardGap),
                    HomeBottomCard(
                      isDark: isDark,
                      status: _recordingStatus,
                      isPaused: _paused,
                      gpsAccuracy: safeGpsAccuracy,
                      altitude: safeAltitudeText,
                      coordinates: safeCoordinates,
                      currentSpeed: safeSpeed,
                      tripDuration: _tracking && _tripStartTime != null
                          ? DateTime.now().difference(_tripStartTime!)
                          : Duration.zero,
                      tripDistance: _filteredPolyline.length >= 2
                          ? _calculateDistance(_filteredPolyline)
                          : 0.0,
                      bearing: safeBearing,
                    ),
                  ],
                ],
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

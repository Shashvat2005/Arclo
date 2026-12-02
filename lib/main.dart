import 'dart:async';

import 'package:car_tracker/database/database_helper.dart';
import 'package:car_tracker/design/app_theme.dart';
import 'package:car_tracker/design/brand/arclo_brand.dart';
import 'package:car_tracker/design/glass_accessibility.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:car_tracker/services/navigation/routing_settings_service.dart';
import 'package:car_tracker/providers/theme_provider.dart';
import 'package:car_tracker/screens/landing/landing.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await DatabaseHelper.instance.database;

  // Loaded before the first frame so the first map draws the provider the user
  // chose rather than flashing an unconfigured one.
  await MapSettingsService.instance.load();

  // The offline registry, so a map imported last week is available on the
  // first frame. Deliberately after the database and deliberately not awaited
  // by anything in the recording path.
  await OfflineMapService.instance.load();
  MapSettingsService.instance.setOfflineMaps(OfflineMapService.instance.maps);

  // Files move and volumes unmount between launches. The re-check runs behind
  // the first frame rather than in front of it, and its result is pushed to
  // the resolver when it lands so a map that disappeared stops being offered.
  unawaited(
    OfflineMapService.instance.verifyAll().then(
      (_) => MapSettingsService.instance.setOfflineMaps(
        OfflineMapService.instance.maps,
      ),
    ),
  );

  // Where routes come from, and how the user wants to be routed. Loaded
  // before the first frame so Navigation can say whether routing is available
  // rather than flickering through "not configured".
  await RoutingSettingsService.instance.load();

  // How hard the sensor works, when a pause counts as a stop, and which fixes
  // join the drawn route. All three apply to everything recorded, so they are
  // read before the first trip can start.
  await TrackingSettingsService.instance.loadAccuracyMode();
  await TrackingSettingsService.instance.loadStopThreshold();
  await TrackingSettingsService.instance.loadFilterSettings();
  final themeProvider = await ThemeProvider.load();

  runApp(
    ChangeNotifierProvider(create: (_) => themeProvider, child: const MyApp()),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, _) {
        return MaterialApp(
          title: Arclo.name,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: themeProvider.themeMode,
          builder: (context, child) => GlassAccessibility(child: child!),
          home: const SplashScreen(),
        );
      },
    );
  }
}

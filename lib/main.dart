import 'dart:io';

import 'package:car_tracker/database/database_helper.dart';
import 'package:car_tracker/screens/tracking/tracking_screen.dart';
import 'package:flutter/material.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  print("Running on: ${Platform.operatingSystem}");

  try {
    final db = await DatabaseHelper.instance.database;
    print("Database opened successfully: ${db.path}");
  } catch (e, st) {
    print("Database initialization failed:");
    print(e);
    print(st);
  }

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter Demo',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
      ),
      home: const TrackingScreen(),
    );
  }
}

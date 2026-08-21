// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:car_tracker/providers/theme_provider.dart';
import 'package:car_tracker/screens/home/home_screen.dart';

import 'support/stub_tile_cache.dart';

void main() {
  // Lets a map actually build: the default provider now draws, and
  // flutter_map's tile cache asks path_provider for a directory.
  stubTileCache('widget');

  testWidgets('home screen renders without errors', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ThemeProvider(),
        child: const MaterialApp(home: HomeScreen()),
      ),
    );

    // Verify the screen renders without crashing
    expect(find.byType(HomeScreen), findsOneWidget);
  });
}

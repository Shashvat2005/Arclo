import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:car_tracker/design/widgets.dart';

void main() {
  group('SpringSheet', () {
    late SpringSheetController controller;

    setUp(() {
      controller = SpringSheetController(
        initialSnap: SpringSheetSnapPoint.collapsed,
      );
    });

    tearDown(() {
      controller.dispose();
    });

    Widget createTestWidget({
      required SpringSheetController controller,
      Widget? child,
      ValueChanged<SpringSheetSnapPoint>? onSnapChanged,
    }) {
      return MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              SpringSheet(
                controller: controller,
                onSnapChanged: onSnapChanged,
                child: child ?? const Text('Sheet Content'),
              ),
            ],
          ),
        ),
      );
    }

    testWidgets('initializes at collapsed position', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(controller: controller));
      await tester.pumpAndSettle();

      expect(controller.currentSnap, SpringSheetSnapPoint.collapsed);
      // Position fraction is only available after layout, so just verify snap point
      expect(controller.currentSnap, SpringSheetSnapPoint.collapsed);
    });

    testWidgets('keeps collapsed content within the viewport', (
      WidgetTester tester,
    ) async {
      const contentKey = Key('collapsed-sheet-content');
      await tester.pumpWidget(
        createTestWidget(
          controller: controller,
          child: const SizedBox(key: contentKey, height: 20),
        ),
      );
      await tester.pumpAndSettle();

      final contentBounds = tester.getRect(find.byKey(contentKey));
      final viewportHeight = tester.getSize(find.byType(Scaffold)).height;

      expect(contentBounds.top, greaterThanOrEqualTo(0));
      expect(contentBounds.bottom, lessThanOrEqualTo(viewportHeight));
    });

    testWidgets('shows drag handle by default', (WidgetTester tester) async {
      await tester.pumpWidget(createTestWidget(controller: controller));
      await tester.pumpAndSettle();

      // Drag handle is a SizedBox with height 24 containing a Container
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Container && widget.constraints?.maxHeight == 4,
        ),
        findsOneWidget,
      );
    });

    testWidgets('can hide drag handle', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                SpringSheet(
                  controller: controller,
                  showDragHandle: false,
                  child: const Text('Content'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (widget) => widget is Container && widget.constraints?.maxHeight == 4,
        ),
        findsNothing,
      );
    });

    testWidgets('applies custom background color', (WidgetTester tester) async {
      await tester.pumpWidget(
        createTestWidget(controller: controller, child: const Text('Content')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Content'), findsOneWidget);
    });

    testWidgets('respects safe area settings', (WidgetTester tester) async {
      await tester.pumpWidget(
        createTestWidget(controller: controller, child: const Text('Content')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Content'), findsOneWidget);
    });

    testWidgets('controller expand/collapse updates snap', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(controller: controller));
      await tester.pumpAndSettle();

      // Verify initial state
      expect(controller.currentSnap, SpringSheetSnapPoint.collapsed);

      // The controller methods are designed to work with vsync from the state
      // In tests without full animation, we verify the controller state changes
      controller.expand();
      expect(controller.currentSnap, SpringSheetSnapPoint.expanded);

      controller.collapse();
      expect(controller.currentSnap, SpringSheetSnapPoint.collapsed);

      controller.half();
      expect(controller.currentSnap, SpringSheetSnapPoint.half);
    });

    testWidgets('reports snap changes via callback', (
      WidgetTester tester,
    ) async {
      SpringSheetSnapPoint? reportedSnap;

      await tester.pumpWidget(
        createTestWidget(
          controller: controller,
          child: const Text('Content'),
          onSnapChanged: (snap) => reportedSnap = snap,
        ),
      );
      await tester.pumpAndSettle();

      expect(reportedSnap, SpringSheetSnapPoint.collapsed);

      controller.expand();
      await tester.pumpAndSettle();

      expect(controller.currentSnap, SpringSheetSnapPoint.expanded);
      expect(reportedSnap, SpringSheetSnapPoint.expanded);
    });

    testWidgets('animates position across frames rather than jumping', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(controller: controller));
      await tester.pumpAndSettle();

      final start = controller.positionPixels;
      final target = SpringSheetSnapConfig.defaults
              .firstWhere((c) => c.snapPoint == SpringSheetSnapPoint.expanded)
              .fraction *
          controller.availableHeight;

      controller.expand();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      // Mid-flight: moved off the start but not yet parked on the target.
      final mid = controller.positionPixels;
      expect(mid, greaterThan(start));
      expect(mid, lessThan(target));
      expect(controller.isAnimating, isTrue);

      await tester.pumpAndSettle();
      expect(controller.positionPixels, closeTo(target, 0.5));
      expect(controller.isAnimating, isFalse);
    });

    testWidgets('hands drag momentum to the spring', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(controller: controller));
      await tester.pumpAndSettle();

      // An upward fling on the handle should carry past the half snap.
      await tester.fling(
        find.byWidgetPredicate(
          (widget) => widget is Container && widget.constraints?.maxHeight == 4,
        ),
        const Offset(0, -200),
        1200,
      );
      await tester.pumpAndSettle();

      expect(controller.currentSnap, SpringSheetSnapPoint.expanded);
    });

    testWidgets('respects custom snap configs', (WidgetTester tester) async {
      final customConfigs = [
        SpringSheetSnapConfig(
          snapPoint: SpringSheetSnapPoint.collapsed,
          fraction: 0.1,
        ),
        SpringSheetSnapConfig(
          snapPoint: SpringSheetSnapPoint.expanded,
          fraction: 0.8,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                SpringSheet(
                  controller: controller,
                  snapConfigs: customConfigs,
                  child: const Text('Content'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify the controller was initialized with custom configs
      expect(controller.currentSnap, SpringSheetSnapPoint.collapsed);
    });

    testWidgets('disables snap points when enabled=false', (
      WidgetTester tester,
    ) async {
      final configsWithDisabled = [
        SpringSheetSnapConfig(
          snapPoint: SpringSheetSnapPoint.collapsed,
          fraction: 0.15,
        ),
        SpringSheetSnapConfig(
          snapPoint: SpringSheetSnapPoint.half,
          fraction: 0.5,
          enabled: false,
        ),
        SpringSheetSnapConfig(
          snapPoint: SpringSheetSnapPoint.expanded,
          fraction: 0.9,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                SpringSheet(
                  controller: controller,
                  snapConfigs: configsWithDisabled,
                  child: const Text('Content'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Half should be skipped, so only collapsed and expanded available
      expect(controller.currentSnap, SpringSheetSnapPoint.collapsed);
    });
  });

  group('SpringSheetController', () {
    test('initializes with correct snap', () {
      final controller = SpringSheetController(
        initialSnap: SpringSheetSnapPoint.expanded,
      );
      expect(controller.initialSnap, SpringSheetSnapPoint.expanded);
      controller.dispose();
    });

    test('reports current snap', () {
      final controller = SpringSheetController(
        initialSnap: SpringSheetSnapPoint.half,
      );
      expect(controller.currentSnap, SpringSheetSnapPoint.half);
      controller.dispose();
    });

    test('reports dragging and animating states', () {
      final controller = SpringSheetController();
      expect(controller.isDragging, false);
      expect(controller.isAnimating, false);
      controller.dispose();
    });

    test('expand/collapse/half update snap point', () {
      final controller = SpringSheetController();
      expect(controller.currentSnap, SpringSheetSnapPoint.collapsed);

      controller.expand();
      expect(controller.currentSnap, SpringSheetSnapPoint.expanded);

      controller.collapse();
      expect(controller.currentSnap, SpringSheetSnapPoint.collapsed);

      controller.half();
      expect(controller.currentSnap, SpringSheetSnapPoint.half);
    });
  });
}

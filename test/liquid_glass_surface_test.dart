import 'package:car_tracker/design/glass_accessibility.dart';
import 'package:car_tracker/design/widgets/liquid_glass_surface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('increased contrast removes the backdrop and keeps taps', (
    tester,
  ) async {
    var taps = 0;
    Widget app({required bool highContrast}) => MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(highContrast: highContrast, disableAnimations: true),
        child: child!,
      ),
      home: Scaffold(
        body: LiquidGlassSurface(
          borderRadius: BorderRadius.circular(20),
          child: TextButton(onPressed: () => taps++, child: const Text('Open')),
        ),
      ),
    );

    await tester.pumpWidget(app(highContrast: false));
    expect(find.byType(BackdropFilter), findsOneWidget);

    await tester.pumpWidget(app(highContrast: true));
    expect(find.byType(BackdropFilter), findsNothing);
    await tester.tap(find.text('Open'));
    expect(taps, 1);
  });

  testWidgets('live iOS transparency changes switch the material', (
    tester,
  ) async {
    const channel = EventChannel('arclo/reduce_transparency');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late MockStreamHandlerEventSink events;
    messenger.setMockStreamHandler(
      channel,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          events = sink;
          sink.success(false);
        },
      ),
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => GlassAccessibility(child: child!),
          home: Scaffold(
            body: LiquidGlassSurface(
              borderRadius: BorderRadius.circular(20),
              child: const Text('Map controls'),
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsOneWidget);

      events.success(true);
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsNothing);

      events.success(false);
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsOneWidget);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockStreamHandler(channel, null);
    }
  });
}

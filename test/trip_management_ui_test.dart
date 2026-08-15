import 'package:car_tracker/models/collection.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/screens/trip_history/widgets/collections_view.dart';
import 'package:car_tracker/screens/trip_history/widgets/trip_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Trip trip({
  int id = 1,
  String name = 'Morning commute',
  bool favorite = false,
}) {
  return Trip(
    id: id,
    name: name,
    vehicleId: 1,
    startTime: DateTime.utc(2026, 1, 1, 8),
    endTime: DateTime.utc(2026, 1, 1, 9),
    createdAt: DateTime.utc(2026, 1, 1),
    startLatitude: 0,
    startLongitude: 0,
    totalDistance: 12000,
    totalDuration: 3600,
    averageSpeed: 10,
    isFavorite: favorite,
  );
}

Collection collection({int id = 1, String name = 'Oman Road Trip', int count = 3}) {
  return Collection(
    id: id,
    name: name,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
    tripCount: count,
  );
}

Widget host(Widget child) =>
    MaterialApp(home: Scaffold(body: child));

void main() {
  group('favorite indicator', () {
    testWidgets('a favorite trip shows a star and announces it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(TripCard(trip: trip(favorite: true))));

      expect(find.byIcon(Icons.star_rounded), findsOneWidget);
      // Read the merged node, since the card's label combines with its content.
      expect(
        tester.getSemantics(find.byType(TripCard)).label,
        contains('favorite'),
      );
      handle.dispose();
    });

    testWidgets('a normal trip shows no star', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(TripCard(trip: trip())));

      expect(find.byIcon(Icons.star_rounded), findsNothing);
      expect(
        tester.getSemantics(find.byType(TripCard)).label,
        isNot(contains('favorite')),
      );
      handle.dispose();
    });

    testWidgets('a renamed trip renders its new name', (tester) async {
      await tester.pumpWidget(
        host(TripCard(trip: trip(name: 'Oman road trip'))),
      );

      expect(find.text('Oman road trip'), findsOneWidget);
    });
  });

  group('scope selector', () {
    testWidgets('offers all three scopes and reports selection', (
      tester,
    ) async {
      TripScope? chosen;

      await tester.pumpWidget(
        host(
          TripScopeSelector(
            scope: TripScope.all,
            onChanged: (value) => chosen = value,
          ),
        ),
      );

      expect(find.text('All'), findsOneWidget);
      expect(find.text('Favorites'), findsOneWidget);
      expect(find.text('Collections'), findsOneWidget);

      await tester.tap(find.text('Favorites'));
      await tester.pump();

      expect(chosen, TripScope.favorites);
    });
  });

  group('collections list', () {
    testWidgets('renders a collection with its trip count', (tester) async {
      await tester.pumpWidget(
        host(
          CollectionsList(
            collections: [collection(count: 8)],
            bottomInset: 0,
            onChanged: () {},
          ),
        ),
      );

      expect(find.text('Oman Road Trip'), findsOneWidget);
      expect(find.text('8 trips'), findsOneWidget);
    });

    testWidgets('singular wording for one trip', (tester) async {
      await tester.pumpWidget(
        host(
          CollectionsList(
            collections: [collection(count: 1)],
            bottomInset: 0,
            onChanged: () {},
          ),
        ),
      );

      expect(find.text('1 trip'), findsOneWidget);
    });

    testWidgets('an empty collection reads as zero trips, not broken', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          CollectionsList(
            collections: [collection(count: 0)],
            bottomInset: 0,
            onChanged: () {},
          ),
        ),
      );

      expect(find.text('0 trips'), findsOneWidget);
    });

    testWidgets('shows an empty state with no collections', (tester) async {
      await tester.pumpWidget(
        host(
          CollectionsList(
            collections: const [],
            bottomInset: 0,
            onChanged: () {},
          ),
        ),
      );

      expect(find.text('No Collections'), findsOneWidget);
      expect(find.text('New Collection'), findsOneWidget);
    });

    testWidgets('exposes rename and delete affordances per collection', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          CollectionsList(
            collections: [collection()],
            bottomInset: 0,
            onChanged: () {},
          ),
        ),
      );

      expect(find.byTooltip('Rename collection'), findsOneWidget);
      expect(find.byTooltip('Delete collection'), findsOneWidget);
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
    });
  });
}

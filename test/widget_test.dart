import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:testlocalapp/main.dart';
import 'package:testlocalapp/storage/visit_store.dart';
import 'package:testlocalapp/sync/connectivity_monitor.dart';
import 'package:testlocalapp/sync/sync_coordinator.dart';
import 'package:testlocalapp/sync/sync_gateway.dart';
import 'package:testlocalapp/widgets/sync_status_badge.dart';

void main() {
  testWidgets('logs a visit offline as Pending and syncs when back online',
      (WidgetTester tester) async {
    final store = InMemoryVisitStore();
    final connectivity = FakeConnectivityMonitor(initialOnline: true);
    final gateway = SimulatedSyncGateway(latency: Duration.zero);
    final coordinator = SyncCoordinator(
      store: store,
      gateway: gateway,
      connectivityMonitor: connectivity,
    );
    addTearDown(() async {
      coordinator.dispose();
      await connectivity.dispose();
    });

    await tester.pumpWidget(FieldVisitApp(coordinator: coordinator));
    await tester.pumpAndSettle();

    expect(find.text('No visits logged today'), findsOneWidget);

    // Switch simulator to Offline before logging.
    await tester.tap(find.text('Offline'));
    await tester.pumpAndSettle();

    // Open Log Visit screen.
    await tester.tap(find.byKey(const Key('log_visit_fab')));
    await tester.pumpAndSettle();

    // Validate empty shop name error guard.
    await tester.ensureVisible(find.byKey(const Key('save_visit_button')));
    await tester.tap(find.byKey(const Key('save_visit_button')));
    await tester.pumpAndSettle();
    expect(find.text('Enter the shop name'), findsOneWidget);

    // Fill out form and save offline.
    await tester.enterText(
      find.byKey(const Key('shop_name_field')),
      'Patel General Store',
    );
    await tester.tap(find.text('Follow-up Needed'));
    await tester.enterText(
      find.byKey(const Key('note_field')),
      'Needs price sheet tomorrow',
    );
    await tester.ensureVisible(find.byKey(const Key('save_visit_button')));
    await tester.tap(find.byKey(const Key('save_visit_button')));
    await tester.pumpAndSettle();

    // Back on Today's Visits: saved locally as Pending.
    expect(find.text('Patel General Store'), findsOneWidget);
    expect(find.text('Follow-up Needed'), findsOneWidget);
    expect(find.text('Needs price sheet tomorrow'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SyncStatusBadge),
        matching: find.text('Pending'),
      ),
      findsOneWidget,
    );
    expect(gateway.uploadCallCount, 0);

    // Restore signal -> automatically syncs to Synced.
    await tester.tap(find.text('Live'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(SyncStatusBadge),
        matching: find.text('Synced'),
      ),
      findsOneWidget,
    );
    expect(find.text("All today's visits safely synced."), findsOneWidget);
    expect(gateway.remoteRecords.length, 1);
  });

  testWidgets('displays Failed status with Retry button on upload error',
      (WidgetTester tester) async {
    final store = InMemoryVisitStore();
    final connectivity = FakeConnectivityMonitor(initialOnline: true);
    var shouldFail = true;
    final gateway = SimulatedSyncGateway(
      latency: Duration.zero,
      failurePredicate: (_, _) => shouldFail,
    );
    final coordinator = SyncCoordinator(
      store: store,
      gateway: gateway,
      connectivityMonitor: connectivity,
      maxAutoRetries: 0,
    );
    addTearDown(() async {
      coordinator.dispose();
      await connectivity.dispose();
    });

    await tester.pumpWidget(FieldVisitApp(coordinator: coordinator));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('log_visit_fab')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('shop_name_field')),
      'Bazaar Mart',
    );
    await tester.ensureVisible(find.byKey(const Key('save_visit_button')));
    await tester.tap(find.byKey(const Key('save_visit_button')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(SyncStatusBadge),
        matching: find.text('Failed (#1)'),
      ),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);

    shouldFail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(SyncStatusBadge),
        matching: find.text('Synced'),
      ),
      findsOneWidget,
    );
    expect(gateway.remoteRecords.length, 1);
  });

  testWidgets('keeps visits unsynced in Flaky mode when device is offline',
      (WidgetTester tester) async {
    final store = InMemoryVisitStore();
    final connectivity = FakeConnectivityMonitor(initialOnline: false);
    final gateway = SimulatedSyncGateway(latency: Duration.zero);
    final coordinator = SyncCoordinator(
      store: store,
      gateway: gateway,
      connectivityMonitor: connectivity,
    );
    addTearDown(() async {
      coordinator.dispose();
      await connectivity.dispose();
    });

    await tester.pumpWidget(FieldVisitApp(coordinator: coordinator));
    await tester.pumpAndSettle();

    expect(find.text('No Signal'), findsOneWidget);

    await tester.tap(find.text('Flaky'));
    await tester.pumpAndSettle();
    expect(find.text('No Signal'), findsOneWidget);

    await tester.tap(find.byKey(const Key('log_visit_fab')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('shop_name_field')),
      'Offline Flaky Shop',
    );
    await tester.ensureVisible(find.byKey(const Key('save_visit_button')));
    await tester.tap(find.byKey(const Key('save_visit_button')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(SyncStatusBadge),
        matching: find.text('Pending'),
      ),
      findsOneWidget,
    );
    expect(gateway.uploadCallCount, 0);
  });
}

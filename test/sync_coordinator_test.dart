import 'package:flutter_test/flutter_test.dart';
import 'package:testlocalapp/models/visit.dart';
import 'package:testlocalapp/storage/visit_store.dart';
import 'package:testlocalapp/sync/connectivity_monitor.dart';
import 'package:testlocalapp/sync/sync_coordinator.dart';
import 'package:testlocalapp/sync/sync_gateway.dart';

void main() {
  group('SyncCoordinator', () {
    test('saves offline visits locally and auto-syncs when signal returns',
        () async {
      final store = InMemoryVisitStore();
      final connectivity = FakeConnectivityMonitor(initialOnline: false);
      final gateway = SimulatedSyncGateway(latency: Duration.zero);
      final coordinator = SyncCoordinator(
        store: store,
        gateway: gateway,
        connectivityMonitor: connectivity,
        backoffStrategy: (_) => const Duration(milliseconds: 10),
      );
      addTearDown(() async {
        coordinator.dispose();
        await connectivity.dispose();
      });

      await coordinator.initialize();
      final logged = await coordinator.logVisit(
        shopName: 'Sunrise Grocers',
        outcome: VisitOutcome.orderPlaced,
        note: 'Restocked 12 cartons',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(coordinator.todayVisits.length, 1);
      expect(coordinator.todayVisits.first.syncStatus, SyncStatus.pending);
      expect(gateway.uploadCallCount, 0);

      connectivity.setOnline(true);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final persisted = await store.getById(logged.id);
      expect(persisted?.syncStatus, SyncStatus.synced);
      expect(gateway.hasSynced(logged.id), isTrue);
      expect(gateway.remoteRecords.length, 1);
    });

    test('retries failed uploads with backoff and stays idempotent', () async {
      final store = InMemoryVisitStore();
      final connectivity = FakeConnectivityMonitor(initialOnline: true);
      var attempts = 0;
      final gateway = SimulatedSyncGateway(
        latency: Duration.zero,
        failurePredicate: (_, attempt) {
          attempts = attempt;
          return attempt <= 2; // Fail first 2 attempts, succeed on 3rd.
        },
      );
      final coordinator = SyncCoordinator(
        store: store,
        gateway: gateway,
        connectivityMonitor: connectivity,
        backoffStrategy: (_) => const Duration(milliseconds: 15),
      );
      addTearDown(() async {
        coordinator.dispose();
        await connectivity.dispose();
      });

      await coordinator.initialize();
      final visit = await coordinator.logVisit(
        shopName: 'Corner Pharmacy',
        outcome: VisitOutcome.followUp,
        note: 'Owner back at 4pm',
      );

      // First failure happens immediately.
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect((await store.getById(visit.id))?.syncStatus, SyncStatus.failed);
      expect((await store.getById(visit.id))?.retryCount, 1);

      // Wait for two fast backoff retries (15ms + 15ms + margin).
      await Future<void>.delayed(const Duration(milliseconds: 120));

      final finalRecord = await store.getById(visit.id);
      expect(attempts, 3);
      expect(finalRecord?.syncStatus, SyncStatus.synced);
      expect(finalRecord?.retryCount, 2);
      expect(finalRecord?.lastError, isNull);
      expect(gateway.remoteRecords.length, 1);
      expect(gateway.hasSynced(visit.id), isTrue);
    });

    test('stops auto-retries after maxAutoRetries and allows manual retry',
        () async {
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
        maxAutoRetries: 2,
        backoffStrategy: (_) => const Duration(milliseconds: 10),
      );
      addTearDown(() async {
        coordinator.dispose();
        await connectivity.dispose();
      });

      await coordinator.initialize();
      final visit = await coordinator.logVisit(
        shopName: 'Metro Mart',
        outcome: VisitOutcome.shopClosed,
        note: 'Shutter down',
      );

      await Future<void>.delayed(const Duration(milliseconds: 120));

      // Initial attempt + 2 automatic retries = 3 failed attempts, then stops.
      final exhausted = await store.getById(visit.id);
      expect(exhausted?.syncStatus, SyncStatus.failed);
      expect(exhausted?.retryCount, 3);
      expect(gateway.uploadCallCount, 3);

      // Confirm no extra auto-retries keep firing.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(gateway.uploadCallCount, 3);

      // Manual retry once server recovers succeeds cleanly.
      shouldFail = false;
      await coordinator.retryVisit(visit.id);

      final recovered = await store.getById(visit.id);
      expect(recovered?.syncStatus, SyncStatus.synced);
      expect(gateway.hasSynced(visit.id), isTrue);
    });

    test('recovers visits left in syncing state across app restarts',
        () async {
      final store = InMemoryVisitStore();
      final stuckVisit = Visit(
        id: 'stuck-uuid-1',
        shopName: 'Hardware Depot',
        outcome: VisitOutcome.noInterest,
        note: 'Crash mid upload',
        createdAt: DateTime(2026, 12, 17, 10, 0),
        syncStatus: SyncStatus.syncing,
      );
      await store.upsert(stuckVisit);

      final connectivity = FakeConnectivityMonitor(initialOnline: true);
      final gateway = SimulatedSyncGateway(latency: Duration.zero);
      final coordinator = SyncCoordinator(
        store: store,
        gateway: gateway,
        connectivityMonitor: connectivity,
        clock: () => DateTime(2026, 12, 17, 11, 0),
      );
      addTearDown(() async {
        coordinator.dispose();
        await connectivity.dispose();
      });

      await coordinator.initialize();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final synced = await store.getById('stuck-uuid-1');
      expect(synced?.syncStatus, SyncStatus.synced);
      expect(gateway.hasSynced('stuck-uuid-1'), isTrue);
    });

    test('todayVisits shows only current local day while retaining history',
        () async {
      final store = InMemoryVisitStore();
      await store.upsert(
        Visit(
          id: 'yesterday-1',
          shopName: 'Old Bakery',
          outcome: VisitOutcome.orderPlaced,
          note: 'Yesterday order',
          createdAt: DateTime(2026, 12, 16, 23, 59),
          syncStatus: SyncStatus.synced,
        ),
      );
      await store.upsert(
        Visit(
          id: 'today-1',
          shopName: 'Fresh Mart',
          outcome: VisitOutcome.followUp,
          note: 'Today check-in',
          createdAt: DateTime(2026, 12, 17, 9, 15),
          syncStatus: SyncStatus.synced,
        ),
      );

      final connectivity = FakeConnectivityMonitor(initialOnline: true);
      final gateway = SimulatedSyncGateway(latency: Duration.zero);
      final coordinator = SyncCoordinator(
        store: store,
        gateway: gateway,
        connectivityMonitor: connectivity,
        clock: () => DateTime(2026, 12, 17, 14, 0),
      );
      addTearDown(() async {
        coordinator.dispose();
        await connectivity.dispose();
      });

      await coordinator.initialize();

      expect(coordinator.todayVisits.map((v) => v.id), ['today-1']);
      expect(await store.getById('yesterday-1'), isNotNull);
    });

    test('serializes concurrent syncs and picks up visits logged mid-flight',
        () async {
      final store = InMemoryVisitStore();
      final connectivity = FakeConnectivityMonitor(initialOnline: true);
      final gateway = SimulatedSyncGateway(
        latency: const Duration(milliseconds: 40),
      );
      final coordinator = SyncCoordinator(
        store: store,
        gateway: gateway,
        connectivityMonitor: connectivity,
      );
      addTearDown(() async {
        coordinator.dispose();
        await connectivity.dispose();
      });

      await coordinator.initialize();
      final first = await coordinator.logVisit(
        shopName: 'Shop One',
        outcome: VisitOutcome.orderPlaced,
        note: 'First',
      );
      // Log second visit while first upload is still in flight.
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final second = await coordinator.logVisit(
        shopName: 'Shop Two',
        outcome: VisitOutcome.followUp,
        note: 'Second',
      );

      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect((await store.getById(first.id))?.syncStatus, SyncStatus.synced);
      expect((await store.getById(second.id))?.syncStatus, SyncStatus.synced);
      expect(gateway.remoteRecords.length, 2);
      expect(gateway.uploadCallCount, 2);
    });

    test('never syncs in flaky mode while device internet is off', () async {
      final store = InMemoryVisitStore();
      final connectivity = FakeConnectivityMonitor(initialOnline: false);
      final gateway = SimulatedSyncGateway(latency: Duration.zero);
      final coordinator = SyncCoordinator(
        store: store,
        gateway: gateway,
        connectivityMonitor: connectivity,
        backoffStrategy: (_) => const Duration(milliseconds: 10),
      );
      addTearDown(() async {
        coordinator.dispose();
        await connectivity.dispose();
      });

      await coordinator.initialize();
      await coordinator.setNetworkMode(NetworkMode.flaky);

      final visit = await coordinator.logVisit(
        shopName: 'Hilltop Store',
        outcome: VisitOutcome.orderPlaced,
        note: 'Device has no internet',
      );
      await coordinator.syncPending(includeExhausted: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(coordinator.hasUsableSignal, isFalse);
      expect((await store.getById(visit.id))?.syncStatus, SyncStatus.pending);
      expect(gateway.uploadCallCount, 0);

      // Even if a visit had previously failed, tapping retry while offline
      // must not mark it synced.
      await store.upsert(
        visit.copyWith(
          syncStatus: SyncStatus.failed,
          retryCount: 1,
          lastError: 'Weak signal',
        ),
      );
      await coordinator.reloadTodayVisits();
      await coordinator.retryVisit(visit.id);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect((await store.getById(visit.id))?.syncStatus, SyncStatus.failed);
      expect(gateway.uploadCallCount, 0);

      // Restoring internet in flaky mode retries and eventually syncs.
      connectivity.setOnline(true);
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect((await store.getById(visit.id))?.syncStatus, SyncStatus.synced);
      expect(gateway.hasSynced(visit.id), isTrue);
    });
  });
}


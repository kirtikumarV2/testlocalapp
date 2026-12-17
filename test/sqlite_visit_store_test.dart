import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:testlocalapp/models/visit.dart';
import 'package:testlocalapp/storage/sqlite_visit_store.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  test('persists visits across store close/reopen and recovers syncing rows',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('visit_store_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });
    final dbPath = p.join(tempDir.path, 'visits.db');

    final store1 = SqliteVisitStore(
      factory: databaseFactoryFfi,
      dbPath: dbPath,
    );
    await store1.init();

    final yesterday = Visit(
      id: 'v-yesterday',
      shopName: 'Yesterday Shop',
      outcome: VisitOutcome.noInterest,
      note: 'Prior day',
      createdAt: DateTime(2026, 12, 16, 23, 59, 59),
      syncStatus: SyncStatus.synced,
    );
    final pendingToday = Visit(
      id: 'v-today-1',
      shopName: 'Alpha Traders',
      outcome: VisitOutcome.orderPlaced,
      note: '2 boxes',
      createdAt: DateTime(2026, 12, 17, 9, 0),
      syncStatus: SyncStatus.pending,
    );
    final interruptedToday = Visit(
      id: 'v-today-2',
      shopName: 'Beta Grocers',
      outcome: VisitOutcome.followUp,
      note: 'App killed mid-sync',
      createdAt: DateTime(2026, 12, 17, 10, 30),
      syncStatus: SyncStatus.syncing,
    );

    await store1.upsert(yesterday);
    await store1.upsert(pendingToday);
    await store1.upsert(interruptedToday);
    await store1.close();

    // Simulate cold app restart with a fresh SqliteVisitStore instance.
    final store2 = SqliteVisitStore(
      factory: databaseFactoryFfi,
      dbPath: dbPath,
    );
    await store2.init();
    addTearDown(store2.close);

    final recoveredCount = await store2.recoverStuckSyncingVisits();
    expect(recoveredCount, 1);

    final today = await store2.listVisitsForDay(DateTime(2026, 12, 17, 15, 0));
    expect(today.map((v) => v.id), ['v-today-2', 'v-today-1']);

    final unsynced = await store2.listUnsyncedVisits();
    expect(unsynced.map((v) => v.id), ['v-today-1', 'v-today-2']);
    expect(unsynced.last.syncStatus, SyncStatus.pending);
  });
}


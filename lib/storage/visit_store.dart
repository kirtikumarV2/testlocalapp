import '../models/visit.dart';

/// Persistence contract for locally stored shop visits.
abstract class VisitStore {
  Future<void> init();

  /// Inserts or replaces a visit record durably on disk.
  Future<void> upsert(Visit visit);

  /// Returns visits recorded on [day] (local calendar day), newest first.
  Future<List<Visit>> listVisitsForDay(DateTime day);

  /// Returns visits awaiting sync (`pending` or `failed`), oldest first (FIFO).
  Future<List<Visit>> listUnsyncedVisits();

  /// Resets any visits left in `syncing` after a crash or OS kill back to `pending`.
  Future<int> recoverStuckSyncingVisits();

  Future<Visit?> getById(String id);

  Future<void> close();
}

/// Shared query helpers for map-backed [VisitStore] implementations.
List<Visit> filterVisitsForDay(Iterable<Visit> visits, DateTime day) {
  final start = DateTime(day.year, day.month, day.day);
  final end = start.add(const Duration(days: 1));
  return visits.where((v) {
    return !v.createdAt.isBefore(start) && v.createdAt.isBefore(end);
  }).toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
}

List<Visit> filterUnsyncedVisits(Iterable<Visit> visits) {
  return visits.where((v) => v.needsSync).toList()
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
}

int resetSyncingVisitsInMap(Map<String, Visit> cache) {
  var recovered = 0;
  for (final entry in cache.entries.toList()) {
    if (entry.value.syncStatus == SyncStatus.syncing) {
      cache[entry.key] = entry.value.copyWith(
        syncStatus: SyncStatus.pending,
        clearLastError: true,
      );
      recovered++;
    }
  }
  return recovered;
}

/// Simple in-memory store used on web fallback and lightweight unit tests.
class InMemoryVisitStore implements VisitStore {
  final Map<String, Visit> _items = {};

  @override
  Future<void> init() async {}

  @override
  Future<void> upsert(Visit visit) async {
    _items[visit.id] = visit;
  }

  @override
  Future<List<Visit>> listVisitsForDay(DateTime day) async =>
      filterVisitsForDay(_items.values, day);

  @override
  Future<List<Visit>> listUnsyncedVisits() async =>
      filterUnsyncedVisits(_items.values);

  @override
  Future<int> recoverStuckSyncingVisits() async =>
      resetSyncingVisitsInMap(_items);

  @override
  Future<Visit?> getById(String id) async => _items[id];

  @override
  Future<void> close() async {}
}

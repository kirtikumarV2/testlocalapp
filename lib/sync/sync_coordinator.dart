import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/visit.dart';
import '../storage/photo_storage.dart';
import '../storage/visit_store.dart';
import 'connectivity_monitor.dart';
import 'sync_gateway.dart';

typedef Clock = DateTime Function();
typedef BackoffStrategy = Duration Function(int retryCount);

/// Coordinates local-first persistence, sync state transitions, and retry backoff.
class SyncCoordinator extends ChangeNotifier {
  SyncCoordinator({
    required this.store,
    required this.gateway,
    required this.connectivityMonitor,
    PhotoStorage? photoStorage,
    Clock? clock,
    BackoffStrategy? backoffStrategy,
    this.maxAutoRetries = 3,
  })  : _photoStorage = photoStorage,
        _clock = clock ?? DateTime.now,
        _backoffStrategy = backoffStrategy ?? defaultBackoff {
    if (gateway is SimulatedSyncGateway) {
      (gateway as SimulatedSyncGateway).bindDeviceOnlineCheck(
        () => _deviceOnline,
      );
    }
  }

  static Duration defaultBackoff(int retryCount) {
    final exponent = (retryCount - 1).clamp(0, 4);
    return Duration(seconds: 1 << exponent);
  }

  final VisitStore store;
  final SyncGateway gateway;
  final ConnectivityMonitor connectivityMonitor;
  final PhotoStorage? _photoStorage;
  final Clock _clock;
  final BackoffStrategy _backoffStrategy;
  final int maxAutoRetries;

  List<Visit> _todayVisits = const [];
  bool _deviceOnline = true;
  NetworkMode _networkMode = NetworkMode.auto;
  bool _isSyncing = false;
  bool _rerunRequested = false;
  bool _rerunIncludeExhausted = false;
  Future<void>? _activeSyncFuture;
  Timer? _retryTimer;
  StreamSubscription<bool>? _connectivitySub;
  DateTime? _lastSyncAt;
  bool _disposed = false;

  List<Visit> get todayVisits => _todayVisits;
  bool get deviceOnline => _deviceOnline;
  NetworkMode get networkMode => _networkMode;
  bool get isSyncing => _isSyncing;
  DateTime? get lastSyncAt => _lastSyncAt;

  /// Whether network attempts are currently expected to be possible.
  bool get hasUsableSignal {
    return switch (_networkMode) {
      NetworkMode.offline => false,
      NetworkMode.flaky => _deviceOnline,
      NetworkMode.auto => _deviceOnline,
    };
  }

  int get pendingCount =>
      _todayVisits.where((v) => v.syncStatus == SyncStatus.pending).length;

  int get failedCount =>
      _todayVisits.where((v) => v.syncStatus == SyncStatus.failed).length;

  int get syncedCount =>
      _todayVisits.where((v) => v.syncStatus == SyncStatus.synced).length;

  int get unsyncedCount =>
      _todayVisits.where((v) => v.syncStatus != SyncStatus.synced).length;

  Future<void> initialize() async {
    await store.init();
    await store.recoverStuckSyncingVisits();

    _deviceOnline = await connectivityMonitor.hasConnection();
    _connectivitySub = connectivityMonitor.onConnectivityChanged.listen(
      _handleDeviceConnectivityChange,
    );

    await reloadTodayVisits();

    if (hasUsableSignal) {
      unawaited(syncPending(includeExhausted: true));
    }
  }

  void _handleDeviceConnectivityChange(bool online) {
    final transitionedOnline = !_deviceOnline && online;
    _deviceOnline = online;
    _safeNotify();

    if (!online) {
      _retryTimer?.cancel();
      _retryTimer = null;
    }

    if (transitionedOnline && hasUsableSignal) {
      unawaited(syncPending(includeExhausted: true));
    }
  }

  Future<void> reloadTodayVisits() async {
    _todayVisits = await store.listVisitsForDay(_clock());
    _safeNotify();
  }

  /// Persists the visit locally first so zero data is lost offline, then triggers sync.
  Future<Visit> logVisit({
    required String shopName,
    required VisitOutcome outcome,
    required String note,
    String? tempPhotoPath,
  }) async {
    final id = generateVisitId();
    String? savedPhotoPath = tempPhotoPath;
    if (tempPhotoPath != null && _photoStorage != null) {
      try {
        savedPhotoPath = await _photoStorage.persistVisitPhoto(id, tempPhotoPath);
      } catch (_) {
        savedPhotoPath = tempPhotoPath;
      }
    }

    final visit = Visit(
      id: id,
      shopName: shopName.trim(),
      outcome: outcome,
      note: note.trim(),
      photoPath: savedPhotoPath,
      createdAt: _clock(),
      syncStatus: SyncStatus.pending,
    );

    await store.upsert(visit);
    await reloadTodayVisits();

    unawaited(syncPending(includeExhausted: false));
    return visit;
  }

  Future<void> setNetworkMode(NetworkMode mode) async {
    if (_networkMode == mode) return;
    _networkMode = mode;
    if (gateway is SimulatedSyncGateway) {
      (gateway as SimulatedSyncGateway).mode = mode;
    }
    _retryTimer?.cancel();
    _retryTimer = null;
    _safeNotify();

    if (hasUsableSignal) {
      await syncPending(includeExhausted: true);
    }
  }

  Future<void> retryVisit(String visitId) async {
    if (!hasUsableSignal) return;
    final existing = await store.getById(visitId);
    if (existing == null ||
        existing.syncStatus == SyncStatus.synced ||
        existing.syncStatus == SyncStatus.syncing) {
      return;
    }

    await store.upsert(
      existing.copyWith(
        syncStatus: SyncStatus.pending,
        clearLastError: true,
      ),
    );
    await reloadTodayVisits();
    await syncPending(includeExhausted: true);
  }

  Future<void> syncPending({bool includeExhausted = true}) {
    if (_activeSyncFuture != null) {
      _rerunRequested = true;
      _rerunIncludeExhausted |= includeExhausted;
      return _activeSyncFuture!;
    }

    final future = _runSyncLoop(includeExhausted: includeExhausted);
    _activeSyncFuture = future;
    return future;
  }

  Future<void> _runSyncLoop({required bool includeExhausted}) async {
    _retryTimer?.cancel();
    _retryTimer = null;
    _isSyncing = true;
    _safeNotify();

    var currentIncludeExhausted = includeExhausted;
    var needsAutoRetry = false;
    var maxRetrySeenForBackoff = 1;

    try {
      while (true) {
        _rerunRequested = false;
        _rerunIncludeExhausted = false;
        needsAutoRetry = false;
        maxRetrySeenForBackoff = 1;

        final candidates = await store.listUnsyncedVisits();
        final queue = candidates.where((visit) {
          if (visit.syncStatus == SyncStatus.pending) return true;
          return currentIncludeExhausted || visit.retryCount <= maxAutoRetries;
        }).toList();

        for (final item in queue) {
          if (_disposed) return;

          if (!hasUsableSignal) {
            final offlineMsg = _networkMode == NetworkMode.offline
                ? 'Offline mode active — saved on device'
                : 'Waiting for signal';
            if (item.syncStatus == SyncStatus.pending) {
              // Keep pending visits pending when offline instead of marking failed.
              continue;
            }
            await store.upsert(
              item.copyWith(
                lastError: offlineMsg,
              ),
            );
            await reloadTodayVisits();
            continue;
          }

          final syncingVisit = item.copyWith(
            syncStatus: SyncStatus.syncing,
            clearLastError: true,
            lastAttemptAt: _clock(),
          );
          await store.upsert(syncingVisit);
          if (_disposed) return;
          await reloadTodayVisits();

          try {
            await gateway.uploadVisit(syncingVisit);
            if (_disposed) return;
            final now = _clock();
            await store.upsert(
              syncingVisit.copyWith(
                syncStatus: SyncStatus.synced,
                clearLastError: true,
                syncedAt: now,
              ),
            );
            _lastSyncAt = now;
          } catch (error) {
            if (_disposed) return;
            final nextRetryCount = syncingVisit.retryCount + 1;
            final isRetryable =
                error is SyncException ? error.isRetryable : true;
            await store.upsert(
              syncingVisit.copyWith(
                syncStatus: SyncStatus.failed,
                retryCount: nextRetryCount,
                lastError: error.toString(),
                lastAttemptAt: _clock(),
              ),
            );

            if (isRetryable && nextRetryCount <= maxAutoRetries) {
              needsAutoRetry = true;
              if (nextRetryCount > maxRetrySeenForBackoff) {
                maxRetrySeenForBackoff = nextRetryCount;
              }
            }
          }

          if (_disposed) return;
          await reloadTodayVisits();
        }

        if (!_rerunRequested) break;
        currentIncludeExhausted = _rerunIncludeExhausted;
      }
    } finally {
      _isSyncing = false;
      _activeSyncFuture = null;
      if (needsAutoRetry && hasUsableSignal && !_disposed) {
        final delay = _backoffStrategy(maxRetrySeenForBackoff);
        _retryTimer = Timer(delay, () {
          if (!_disposed && hasUsableSignal) {
            unawaited(syncPending(includeExhausted: false));
          }
        });
      }
      _safeNotify();
    }
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    _connectivitySub?.cancel();
    unawaited(store.close());
    super.dispose();
  }
}

import '../models/visit.dart';

/// Network condition selector surfaced in the UI for easy field testing.
enum NetworkMode {
  auto('Live Signal'),
  flaky('Flaky Signal'),
  offline('Offline');

  const NetworkMode(this.label);

  final String label;
}

class SyncException implements Exception {
  const SyncException(this.message, {this.isRetryable = true});

  final String message;
  final bool isRetryable;

  @override
  String toString() => message;
}

/// Remote endpoint contract for uploading a locally saved shop visit.
abstract class SyncGateway {
  Future<void> uploadVisit(Visit visit);
}

typedef FailurePredicate = bool Function(Visit visit, int attemptNumber);

/// Local stub endpoint simulating real latency, signal drops, and idempotent writes.
class SimulatedSyncGateway implements SyncGateway {
  SimulatedSyncGateway({
    this.latency = const Duration(milliseconds: 450),
    this.mode = NetworkMode.auto,
    bool Function()? isDeviceOnline,
    FailurePredicate? failurePredicate,
  })  : _isDeviceOnline = isDeviceOnline ?? (() => true),
        _failurePredicate = failurePredicate;

  final Duration latency;
  NetworkMode mode;
  bool Function() _isDeviceOnline;
  final FailurePredicate? _failurePredicate;

  int _attemptCounter = 0;
  final Map<String, Visit> _remoteRecords = {};
  int uploadCallCount = 0;

  void bindDeviceOnlineCheck(bool Function() check) {
    _isDeviceOnline = check;
  }

  /// Idempotent remote store keyed by client-generated visit UUID.
  Map<String, Visit> get remoteRecords => Map.unmodifiable(_remoteRecords);

  bool hasSynced(String visitId) => _remoteRecords.containsKey(visitId);

  @override
  Future<void> uploadVisit(Visit visit) async {
    uploadCallCount++;
    _attemptCounter++;

    if (latency > Duration.zero) {
      await Future<void>.delayed(latency);
    }

    if (mode == NetworkMode.offline) {
      throw const SyncException('Simulated offline mode — queued locally');
    }

    if (!_isDeviceOnline()) {
      throw const SyncException('No mobile or Wi-Fi signal on device');
    }

    if (_failurePredicate != null &&
        _failurePredicate(visit, _attemptCounter)) {
      throw const SyncException('503 Service Unavailable — transient timeout');
    }

    if (mode == NetworkMode.flaky && _attemptCounter.isOdd) {
      throw const SyncException('Weak signal — request timed out');
    }

    // Idempotent upsert keyed by visit.id prevents duplicate server rows on retry.
    _remoteRecords[visit.id] = visit;
  }
}


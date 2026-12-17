import 'dart:math';

/// Field visit outcome selected by the agent at the shop.
enum VisitOutcome {
  orderPlaced('Order Placed'),
  followUp('Follow-up Needed'),
  shopClosed('Shop Closed'),
  noInterest('No Interest');

  const VisitOutcome(this.label);

  final String label;

  static VisitOutcome fromKey(String? key) {
    for (final value in values) {
      if (value.name == key) return value;
    }
    return VisitOutcome.followUp;
  }
}

/// Local-first synchronization lifecycle of a logged visit.
enum SyncStatus {
  pending('Pending'),
  syncing('Syncing'),
  failed('Failed'),
  synced('Synced');

  const SyncStatus(this.label);

  final String label;

  static SyncStatus fromKey(String? key) {
    for (final value in values) {
      if (value.name == key) return value;
    }
    return SyncStatus.pending;
  }
}

/// Immutable record of a single shop visit stored locally first and synced later.
class Visit {
  const Visit({
    required this.id,
    required this.shopName,
    required this.outcome,
    required this.note,
    required this.createdAt,
    required this.syncStatus,
    this.photoPath,
    this.retryCount = 0,
    this.lastError,
    this.lastAttemptAt,
    this.syncedAt,
  });

  /// Client-generated UUID used both as primary key and server idempotency key.
  final String id;
  final String shopName;
  final VisitOutcome outcome;
  final String note;
  final String? photoPath;
  final DateTime createdAt;
  final SyncStatus syncStatus;
  final int retryCount;
  final String? lastError;
  final DateTime? lastAttemptAt;
  final DateTime? syncedAt;

  bool get needsSync =>
      syncStatus == SyncStatus.pending || syncStatus == SyncStatus.failed;

  Visit copyWith({
    String? id,
    String? shopName,
    VisitOutcome? outcome,
    String? note,
    String? photoPath,
    bool clearPhotoPath = false,
    DateTime? createdAt,
    SyncStatus? syncStatus,
    int? retryCount,
    String? lastError,
    bool clearLastError = false,
    DateTime? lastAttemptAt,
    DateTime? syncedAt,
  }) {
    return Visit(
      id: id ?? this.id,
      shopName: shopName ?? this.shopName,
      outcome: outcome ?? this.outcome,
      note: note ?? this.note,
      photoPath: clearPhotoPath ? null : (photoPath ?? this.photoPath),
      createdAt: createdAt ?? this.createdAt,
      syncStatus: syncStatus ?? this.syncStatus,
      retryCount: retryCount ?? this.retryCount,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
      syncedAt: syncedAt ?? this.syncedAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'shop_name': shopName,
      'outcome': outcome.name,
      'note': note,
      'photo_path': photoPath,
      'created_at': createdAt.millisecondsSinceEpoch,
      'sync_status': syncStatus.name,
      'retry_count': retryCount,
      'last_error': lastError,
      'last_attempt_at': lastAttemptAt?.millisecondsSinceEpoch,
      'synced_at': syncedAt?.millisecondsSinceEpoch,
    };
  }

  factory Visit.fromMap(Map<String, Object?> map) {
    final lastAttemptMs = map['last_attempt_at'] as int?;
    final syncedMs = map['synced_at'] as int?;
    return Visit(
      id: map['id'] as String,
      shopName: map['shop_name'] as String,
      outcome: VisitOutcome.fromKey(map['outcome'] as String?),
      note: (map['note'] as String?) ?? '',
      photoPath: map['photo_path'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      syncStatus: SyncStatus.fromKey(map['sync_status'] as String?),
      retryCount: (map['retry_count'] as int?) ?? 0,
      lastError: map['last_error'] as String?,
      lastAttemptAt: lastAttemptMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastAttemptMs),
      syncedAt: syncedMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(syncedMs),
    );
  }
}

final Random _secureRandom = _createRandom();

Random _createRandom() {
  try {
    return Random.secure();
  } catch (_) {
    return Random();
  }
}

/// Generates an RFC-4122 v4 UUID suitable as a client-side idempotency key.
String generateVisitId() {
  final bytes = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;

  String hex(int b) => b.toRadixString(16).padLeft(2, '0');
  final h = bytes.map(hex).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
      '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
}


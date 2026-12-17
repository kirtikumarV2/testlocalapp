import 'package:flutter/material.dart';

import '../models/visit.dart';

/// Compact pill communicating each visit's current sync state and retry status.
class SyncStatusBadge extends StatelessWidget {
  const SyncStatusBadge({
    super.key,
    required this.status,
    required this.retryCount,
  });

  final SyncStatus status;
  final int retryCount;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon, String label) = switch (status) {
      SyncStatus.synced => (
          const Color(0xFFE6F4EA),
          const Color(0xFF137333),
          Icons.cloud_done_outlined,
          'Synced',
        ),
      SyncStatus.syncing => (
          const Color(0xFFE8F0FE),
          const Color(0xFF1967D2),
          Icons.sync,
          'Syncing…',
        ),
      SyncStatus.pending => (
          const Color(0xFFFEF7E0),
          const Color(0xFFB06000),
          Icons.schedule,
          'Pending',
        ),
      SyncStatus.failed => (
          const Color(0xFFFCE8E6),
          const Color(0xFFC5221F),
          Icons.error_outline,
          retryCount > 0 ? 'Failed (#$retryCount)' : 'Failed',
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (status == SyncStatus.syncing)
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: fg,
              ),
            )
          else
            Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}


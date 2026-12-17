import 'package:flutter/material.dart';

import '../models/visit.dart';
import '../sync/sync_coordinator.dart';
import '../sync/sync_gateway.dart';
import '../ui/visit_presentation.dart';
import '../widgets/sync_status_badge.dart';
import '../widgets/visit_photo.dart';
import 'log_visit_screen.dart';

/// Primary screen displaying today's shop visits, sync status, and signal controls.
class TodayVisitsScreen extends StatelessWidget {
  const TodayVisitsScreen({
    super.key,
    required this.coordinator,
    this.clock = DateTime.now,
  });

  final SyncCoordinator coordinator;
  final DateTime Function() clock;

  Future<void> _openLogVisit(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LogVisitScreen(coordinator: coordinator),
      ),
    );
  }

  void _showOfflineNotice(BuildContext context) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'No internet signal — visits stay saved locally until signal returns.',
          ),
        ),
      );
  }

  Future<void> _handleSyncPressed(BuildContext context) async {
    if (!coordinator.hasUsableSignal) {
      _showOfflineNotice(context);
      return;
    }
    await coordinator.syncPending(includeExhausted: true);
  }

  Future<void> _handleRetryPressed(
    BuildContext context,
    String visitId,
  ) async {
    if (!coordinator.hasUsableSignal) {
      _showOfflineNotice(context);
      return;
    }
    await coordinator.retryVisit(visitId);
  }

  void _showPhotoDialog(BuildContext context, Visit visit) {
    final photoPath = visit.photoPath;
    if (photoPath == null) return;

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppBar(
              title: Text(visit.shopName),
              automaticallyImplyLeading: false,
              actions: [
                IconButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: VisitPhotoImage(path: photoPath, fit: BoxFit.contain),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: coordinator,
      builder: (context, _) {
        final visits = coordinator.todayVisits;
        final scheme = Theme.of(context).colorScheme;
        final todayLabel = formatDayHeader(clock());

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("Today's Visits"),
                Text(
                  todayLabel,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilledButton.tonalIcon(
                  key: const Key('sync_now_button'),
                  onPressed: coordinator.isSyncing
                      ? null
                      : () => _handleSyncPressed(context),
                  icon: coordinator.isSyncing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          coordinator.hasUsableSignal
                              ? Icons.sync
                              : Icons.cloud_off_outlined,
                          size: 18,
                        ),
                  label: Text(
                    coordinator.isSyncing
                        ? 'Syncing'
                        : (coordinator.hasUsableSignal
                            ? 'Sync Now'
                            : 'No Signal'),
                  ),
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              _SignalAndSummaryPanel(coordinator: coordinator),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () => _handleSyncPressed(context),
                  child: visits.isEmpty
                      ? _EmptyVisitsView(
                          onLogTap: () => _openLogVisit(context),
                        )
                      : ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                          itemCount: visits.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final visit = visits[index];
                            return _VisitCard(
                              visit: visit,
                              onRetry: visit.syncStatus == SyncStatus.failed
                                  ? () => _handleRetryPressed(context, visit.id)
                                  : null,
                              onPhotoTap: visit.photoPath != null
                                  ? () => _showPhotoDialog(context, visit)
                                  : null,
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            key: const Key('log_visit_fab'),
            onPressed: () => _openLogVisit(context),
            icon: const Icon(Icons.add_business_outlined),
            label: const Text('Log Visit'),
          ),
        );
      },
    );
  }
}

class _SignalAndSummaryPanel extends StatelessWidget {
  const _SignalAndSummaryPanel({required this.coordinator});

  final SyncCoordinator coordinator;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final offline = !coordinator.hasUsableSignal;
    final flaky = coordinator.networkMode == NetworkMode.flaky;

    final Color bannerBg;
    final Color bannerFg;
    final IconData bannerIcon;
    final String bannerText;

    if (offline) {
      bannerBg = const Color(0xFFFFF4E5);
      bannerFg = const Color(0xFF9A3412);
      bannerIcon = Icons.cloud_off_outlined;
      bannerText = coordinator.networkMode == NetworkMode.offline
          ? 'Offline mode active — visits save locally and sync when signal returns.'
          : coordinator.networkMode == NetworkMode.flaky
              ? 'No device internet (Flaky paused) — visits save locally and wait for signal.'
              : 'No device signal — visits are saved on phone and will sync automatically.';
    } else if (flaky) {
      bannerBg = const Color(0xFFFEF7E0);
      bannerFg = const Color(0xFF92400E);
      bannerIcon = Icons.signal_cellular_alt_2_bar;
      bannerText =
          'Flaky signal simulation — transient failures auto-retry with backoff.';
    } else if (coordinator.unsyncedCount > 0) {
      bannerBg = const Color(0xFFE8F0FE);
      bannerFg = const Color(0xFF1967D2);
      bannerIcon = Icons.cloud_upload_outlined;
      bannerText =
          '${coordinator.unsyncedCount} visit(s) waiting to sync with server.';
    } else {
      bannerBg = const Color(0xFFE6F4EA);
      bannerFg = const Color(0xFF137333);
      bannerIcon = Icons.verified_outlined;
      bannerText = coordinator.todayVisits.isEmpty
          ? 'Online and ready — all visits save locally first.'
          : "All today's visits safely synced.";
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<NetworkMode>(
            key: const Key('network_mode_selector'),
            showSelectedIcon: false,
            segments: NetworkMode.values
                .map(
                  (mode) => ButtonSegment<NetworkMode>(
                    value: mode,
                    icon: Icon(mode.icon, size: 16),
                    label: Text(mode.shortLabel),
                  ),
                )
                .toList(),
            selected: {coordinator.networkMode},
            onSelectionChanged: (selection) {
              if (selection.isNotEmpty) {
                coordinator.setNetworkMode(selection.first);
              }
            },
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: bannerBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(bannerIcon, size: 18, color: bannerFg),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    bannerText,
                    style: TextStyle(
                      color: bannerFg,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _CountPill(
                label: 'Logged',
                count: coordinator.todayVisits.length,
                color: scheme.primary,
              ),
              const SizedBox(width: 8),
              _CountPill(
                label: 'Synced',
                count: coordinator.syncedCount,
                color: const Color(0xFF137333),
              ),
              const SizedBox(width: 8),
              _CountPill(
                label: 'Pending / Retry',
                count: coordinator.unsyncedCount,
                color: coordinator.unsyncedCount > 0
                    ? const Color(0xFFB45309)
                    : scheme.outline,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$count',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VisitCard extends StatelessWidget {
  const _VisitCard({
    required this.visit,
    this.onRetry,
    this.onPhotoTap,
  });

  final Visit visit;
  final VoidCallback? onRetry;
  final VoidCallback? onPhotoTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final outcomeColor = visit.outcome.color(scheme);

    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (visit.photoPath != null) ...[
                  GestureDetector(
                    onTap: onPhotoTap,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: VisitPhotoImage(
                        path: visit.photoPath!,
                        width: 54,
                        height: 54,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        visit.shopName,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            visit.outcome.icon,
                            size: 14,
                            color: outcomeColor,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              visit.outcome.label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: outcomeColor,
                              ),
                            ),
                          ),
                          Text(
                            ' · ${formatTime(visit.createdAt)}',
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SyncStatusBadge(
                  status: visit.syncStatus,
                  retryCount: visit.retryCount,
                ),
              ],
            ),
            if (visit.note.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                visit.note,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurface,
                    ),
              ),
            ],
            if (visit.syncStatus == SyncStatus.failed) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFFCE8E6),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        visit.lastError ?? 'Upload failed — tap retry',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFC5221F),
                        ),
                      ),
                    ),
                    if (onRetry != null)
                      TextButton.icon(
                        key: Key('retry_visit_${visit.id}'),
                        onPressed: onRetry,
                        icon: const Icon(Icons.refresh, size: 16),
                        label: const Text('Retry'),
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFFC5221F),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyVisitsView extends StatelessWidget {
  const _EmptyVisitsView({required this.onLogTap});

  final VoidCallback onLogTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(height: MediaQuery.sizeOf(context).height * 0.16),
        Icon(
          Icons.storefront_outlined,
          size: 56,
          color: scheme.primary.withValues(alpha: 0.7),
        ),
        const SizedBox(height: 14),
        Text(
          'No visits logged today',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36),
          child: Text(
            'Tap "Log Visit" after each shop stop. Visits save directly to the phone even without signal.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
        ),
        const SizedBox(height: 18),
        Center(
          child: OutlinedButton.icon(
            onPressed: onLogTap,
            icon: const Icon(Icons.add),
            label: const Text('Log First Visit'),
          ),
        ),
      ],
    );
  }
}


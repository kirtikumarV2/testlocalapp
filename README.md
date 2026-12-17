# Works Without Signal — Field Visit Log

An offline-first Flutter app for field agents logging shop visits in areas with unreliable mobile signal. Every visit is persisted locally on the phone first and automatically synchronized when connectivity returns.

## Quick Start (One Command)

Prerequisites: Flutter SDK (`>= 3.10`) and a connected Android/iOS device, emulator, or desktop target.

```bash
flutter run
```

Run static analysis and the test suite:

```bash
flutter analyze
flutter test
```

## Demo Walkthrough

- **[Watch screen recording (Google Drive)](https://drive.google.com/file/d/1QOjebhZN-KUcQqA34xbYXhrLitY7d4_o/view?usp=sharing)**

Steps demonstrated in the app:
1. Switch the signal bar at the top to **Offline** (or turn on Airplane Mode).
2. Tap **Log Visit**, enter a shop name, select an outcome, add a note (and optionally attach a shop-front photo), and tap **Save Visit**.
3. Confirm the visit appears immediately under **Today's Visits** as **Pending**.
4. Force-close and reopen the app — confirm the visit is still there as **Pending**.
5. Switch the signal bar to **Flaky** to observe transient failures + automatic exponential backoff retries, or tap **Retry** / switch back to **Live** to watch it settle to **Synced**.

## Architecture & Offline Guarantees

```
lib/
├── main.dart                       # App entry + dependency wiring
├── models/
│   └── visit.dart                  # Immutable Visit model, VisitOutcome, SyncStatus, UUID v4 generator
├── storage/
│   ├── visit_store.dart            # VisitStore contract + shared day/queue helpers
│   ├── sqlite_visit_store.dart     # Durable SQLite storage (Android/iOS + FFI tests)
│   ├── json_file_visit_store.dart  # Atomic JSON persistence fallback (desktop)
│   ├── store_factory*.dart         # Platform store selector
│   └── photo_storage*.dart         # Copies shop photos out of OS temp caches into app documents
├── sync/
│   ├── connectivity_monitor.dart   # Device radio listener via connectivity_plus
│   ├── sync_gateway.dart           # SyncGateway contract + SimulatedSyncGateway local stub
│   └── sync_coordinator.dart       # Single-flight queue, backoff retry loop, crash recovery
├── ui/
│   └── visit_presentation.dart     # Outcome colors/icons + date/time formatting
├── widgets/
│   ├── sync_status_badge.dart      # Pending / Syncing / Failed / Synced status pills
│   └── visit_photo*.dart           # Thumbnail & full-screen photo preview
└── screens/
    ├── today_visits_screen.dart    # Screen 1: today's visits, signal controls, sync & retry
    └── log_visit_screen.dart       # Screen 2: shop name, outcome, note, optional photo
```

Key reliability choices:
- **Local-first writes:** `SyncCoordinator.logVisit` writes to SQLite with a client-generated UUID (`id`) before triggering sync asynchronously, so saving never blocks on the network.
- **Crash-safe startup recovery:** On launch, `recoverStuckSyncingVisits()` resets any row left in `syncing` (from an OS kill mid-request) back to `pending`.
- **Single-flight sync & idempotency:** Concurrent triggers (e.g., logging a second visit while an upload is running) serialize cleanly without double-uploading, and the stub endpoint keys records by `visit.id`.
- **Bounded exponential backoff:** Transient failures auto-retry (`1s → 2s → 4s`, up to 3 automatic retries), pause cleanly when offline, and allow one-tap manual **Retry** / **Sync Now** at any time.
- **Durable photo copies:** Selected/captured shop-front photos are copied into `<AppDocuments>/visit_photos/` so OS cache cleanup does not break saved thumbnails after restart.

## Tests Included

- `test/sync_coordinator_test.dart`: offline queuing and auto-sync on signal restore, backoff retries with idempotency, max auto-retry cap with manual recovery, startup recovery of stuck `syncing` rows, local calendar-day filtering, and concurrent sync serialization.
- `test/sqlite_visit_store_test.dart`: real SQLite persistence across database close/reopen and `syncing` row recovery.
- `test/widget_test.dart`: UI flow for offline logging → `Pending` → online sync → `Synced`, form validation, and failed upload → inline `Retry`.

## One Thing I'd Change

Retry scheduling currently relies on an in-memory Dart `Timer` inside `SyncCoordinator`, so automatic retries only fire while the app process remains active. In production, I would pair the SQLite table with an OS-level background scheduler (`workmanager` on Android / `BGTaskScheduler` on iOS) acting as a durable outbox worker so pending visits still finish uploading after the agent puts the phone away and the OS suspends the app.

## What I'd Do Next

1. **Real HTTP endpoint + auth resilience:** Swap `SimulatedSyncGateway` for an HTTP implementation sending `Idempotency-Key: <visit.id>`, handling expired auth tokens cleanly without losing queued visits.
2. **Two-phase photo upload:** Upload lightweight visit metadata first over weak 2G/3G, then upload compressed shop-front images separately via presigned URLs so large photos never block text logs.
3. **Multi-day history & conflict handling:** Add a route-history view beyond today and surface server-side reconciliation timestamps (`syncedAt` / `serverVersion`).
4. **Device integration tests:** Add `integration_test` coverage on an Android emulator to automate full cold-kill persistence checks.

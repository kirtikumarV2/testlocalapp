import 'package:flutter/material.dart';

import 'screens/today_visits_screen.dart';
import 'storage/photo_storage.dart';
import 'storage/store_factory.dart';
import 'sync/connectivity_monitor.dart';
import 'sync/sync_coordinator.dart';
import 'sync/sync_gateway.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FieldVisitApp());
}

/// Root widget for the offline-first Field Visit Log application.
class FieldVisitApp extends StatefulWidget {
  const FieldVisitApp({
    super.key,
    this.coordinator,
    this.clock = DateTime.now,
  });

  final SyncCoordinator? coordinator;
  final DateTime Function() clock;

  @override
  State<FieldVisitApp> createState() => _FieldVisitAppState();
}

class _FieldVisitAppState extends State<FieldVisitApp> {
  late final SyncCoordinator _coordinator;
  late final bool _ownsCoordinator;
  late final Future<void> _initFuture;

  @override
  void initState() {
    super.initState();
    _ownsCoordinator = widget.coordinator == null;
    _coordinator = widget.coordinator ??
        SyncCoordinator(
          store: createDefaultVisitStore(),
          gateway: SimulatedSyncGateway(),
          connectivityMonitor: DeviceConnectivityMonitor(),
          photoStorage: createPhotoStorage(),
          clock: widget.clock,
        );
    _initFuture = _coordinator.initialize();
  }

  @override
  void dispose() {
    if (_ownsCoordinator) {
      _coordinator.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Field Visits',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0F766E),
        ),
      ),
      home: FutureBuilder<void>(
        future: _initFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          if (snapshot.hasError) {
            return Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Unable to open local visit database:\n${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            );
          }
          return TodayVisitsScreen(
            coordinator: _coordinator,
            clock: widget.clock,
          );
        },
      ),
    );
  }
}

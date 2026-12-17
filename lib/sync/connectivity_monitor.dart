import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

/// Abstraction over device network interface status for testable sync logic.
abstract class ConnectivityMonitor {
  Future<bool> hasConnection();
  Stream<bool> get onConnectivityChanged;
}

/// Live connectivity monitor backed by `connectivity_plus`.
class DeviceConnectivityMonitor implements ConnectivityMonitor {
  DeviceConnectivityMonitor({Connectivity? connectivity})
      : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  bool _isConnected(List<ConnectivityResult> results) {
    return results.any((result) => result != ConnectivityResult.none);
  }

  @override
  Future<bool> hasConnection() async {
    try {
      final results = await _connectivity.checkConnectivity();
      return _isConnected(results);
    } catch (_) {
      // Fall back to assuming connected if platform channel is unavailable.
      return true;
    }
  }

  @override
  Stream<bool> get onConnectivityChanged {
    try {
      return _connectivity.onConnectivityChanged.map(_isConnected).distinct();
    } catch (_) {
      return const Stream<bool>.empty();
    }
  }
}

/// Mutable connectivity monitor for deterministic unit and widget tests.
class FakeConnectivityMonitor implements ConnectivityMonitor {
  FakeConnectivityMonitor({bool initialOnline = true})
      : _online = initialOnline;

  final StreamController<bool> _controller = StreamController<bool>.broadcast();
  bool _online;

  bool get isOnline => _online;

  void setOnline(bool online) {
    if (_online == online) return;
    _online = online;
    if (!_controller.isClosed) {
      _controller.add(online);
    }
  }

  @override
  Future<bool> hasConnection() async => _online;

  @override
  Stream<bool> get onConnectivityChanged => _controller.stream;

  Future<void> dispose() async {
    await _controller.close();
  }
}


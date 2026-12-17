import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/visit.dart';
import 'visit_store.dart';

/// Atomic JSON-file store used on desktop platforms without native sqlite3 FFI.
class JsonFileVisitStore implements VisitStore {
  JsonFileVisitStore({String? filePath}) : _customPath = filePath;

  final String? _customPath;
  late File _file;
  final Map<String, Visit> _cache = {};

  @override
  Future<void> init() async {
    if (_customPath != null) {
      _file = File(_customPath);
    } else {
      final dir = await getApplicationDocumentsDirectory();
      _file = File(p.join(dir.path, 'field_visits.json'));
    }

    if (await _file.exists()) {
      final raw = await _file.readAsString();
      if (raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        _cache.clear();
        for (final item in decoded) {
          final visit = Visit.fromMap(Map<String, Object?>.from(item as Map));
          _cache[visit.id] = visit;
        }
      }
    }
  }

  Future<void> _flush() async {
    await _file.parent.create(recursive: true);
    final payload = jsonEncode(_cache.values.map((v) => v.toMap()).toList());
    final tmpFile = File('${_file.path}.tmp');
    await tmpFile.writeAsString(payload, flush: true);
    if (await _file.exists()) {
      await _file.delete();
    }
    await tmpFile.rename(_file.path);
  }

  @override
  Future<void> upsert(Visit visit) async {
    _cache[visit.id] = visit;
    await _flush();
  }

  @override
  Future<List<Visit>> listVisitsForDay(DateTime day) async =>
      filterVisitsForDay(_cache.values, day);

  @override
  Future<List<Visit>> listUnsyncedVisits() async =>
      filterUnsyncedVisits(_cache.values);

  @override
  Future<int> recoverStuckSyncingVisits() async {
    final recovered = resetSyncingVisitsInMap(_cache);
    if (recovered > 0) {
      await _flush();
    }
    return recovered;
  }

  @override
  Future<Visit?> getById(String id) async => _cache[id];

  @override
  Future<void> close() async {}
}

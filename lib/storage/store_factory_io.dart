import 'dart:io';

import 'json_file_visit_store.dart';
import 'sqlite_visit_store.dart';
import 'visit_store.dart';

/// Selects native SQLite on Android/iOS and atomic JSON persistence on desktop.
VisitStore createDefaultVisitStore() {
  if (Platform.isAndroid || Platform.isIOS) {
    return SqliteVisitStore();
  }
  return JsonFileVisitStore();
}


import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Persists picked/captured shop-front images outside OS temp caches.
abstract class PhotoStorage {
  Future<String?> persistVisitPhoto(String visitId, String sourcePath);
}

class LocalPhotoStorage implements PhotoStorage {
  @override
  Future<String?> persistVisitPhoto(String visitId, String sourcePath) async {
    final source = File(sourcePath);
    if (!await source.exists()) return null;

    final docsDir = await getApplicationDocumentsDirectory();
    final photosDir = Directory(p.join(docsDir.path, 'visit_photos'));
    await photosDir.create(recursive: true);

    final ext = p.extension(sourcePath).isEmpty ? '.jpg' : p.extension(sourcePath);
    final destinationPath = p.join(photosDir.path, '$visitId$ext');
    await source.copy(destinationPath);
    return destinationPath;
  }
}

PhotoStorage createPhotoStorage() => LocalPhotoStorage();


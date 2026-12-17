abstract class PhotoStorage {
  Future<String?> persistVisitPhoto(String visitId, String sourcePath);
}

class NoopPhotoStorage implements PhotoStorage {
  @override
  Future<String?> persistVisitPhoto(String visitId, String sourcePath) async =>
      sourcePath;
}

PhotoStorage createPhotoStorage() => NoopPhotoStorage();


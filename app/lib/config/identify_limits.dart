/// Client-side mirror of the backend's default Identify upload limits.
///
/// The backend enforces these values and remains authoritative; the app validates before upload
/// only to avoid a wasted request. If `AI_MAX_IMAGE_BYTES` or `AI_MAX_IMAGE_PIXELS` is changed on the
/// backend, update this file too.
abstract final class IdentifyLimits {
  static const int maxImageBytes = 8 * 1024 * 1024;

  static const Set<String> allowedContentTypes = <String>{
    'image/jpeg',
    'image/png',
    'image/webp',
  };

  static const String supportedFormatsLabel = 'JPEG, PNG, or WebP';

  static String? contentTypeForFileName(String fileName) {
    final name = fileName.toLowerCase();
    if (name.endsWith('.jpg') || name.endsWith('.jpeg')) {
      return 'image/jpeg';
    }
    if (name.endsWith('.png')) {
      return 'image/png';
    }
    if (name.endsWith('.webp')) {
      return 'image/webp';
    }
    return null;
  }
}

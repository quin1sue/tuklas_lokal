import 'package:image_picker/image_picker.dart';

import '../config/identify_limits.dart';

/// A local image chosen for identification.
///
/// Only metadata and a temporary file path are held. Bytes are streamed from the file when the
/// user submits, and the app never persists the image itself.
class PickedPlaceImage {
  const PickedPlaceImage({
    required this.path,
    required this.fileName,
    required this.contentType,
    required this.sizeBytes,
  });

  final String path;
  final String fileName;

  /// A backend-supported MIME type, or empty when the file type is unsupported.
  final String contentType;
  final int sizeBytes;

  bool get hasSupportedType =>
      IdentifyLimits.allowedContentTypes.contains(contentType);
}

/// Image selection boundary so the screen can be tested without a camera or gallery.
abstract interface class PlaceImagePicker {
  /// Returns `null` when the user cancels. Platform/permission failures may throw.
  Future<PickedPlaceImage?> pick(ImageSource source);
}

/// Device camera/gallery picker backed by `image_picker`.
///
/// The plugin delegates to the system camera app and Android Photo Picker, so the app declares no
/// camera or storage permission. Camera images live in the app cache only.
class DevicePlaceImagePicker implements PlaceImagePicker {
  DevicePlaceImagePicker({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<PickedPlaceImage?> pick(ImageSource source) async {
    final XFile? file = await _picker.pickImage(
      source: source,
      maxWidth: 2048,
      maxHeight: 2048,
      imageQuality: 85,
    );
    if (file == null) {
      return null;
    }

    final String contentType = _resolveContentType(file);
    return PickedPlaceImage(
      path: file.path,
      fileName: file.name,
      contentType: contentType,
      sizeBytes: await file.length(),
    );
  }

  static String _resolveContentType(XFile file) {
    final String? declared = file.mimeType?.toLowerCase();
    if (declared != null &&
        IdentifyLimits.allowedContentTypes.contains(declared)) {
      return declared;
    }
    return IdentifyLimits.contentTypeForFileName(file.name) ?? '';
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// A 1×1 transparent PNG used by offline image tests.
final Uint8List transparentImageBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
  '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

/// Never completes, so a widget test can observe the loading state without a timer.
class PendingImageProvider extends ImageProvider<PendingImageProvider> {
  final Completer<ImageInfo> _completer = Completer<ImageInfo>();

  @override
  Future<PendingImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<PendingImageProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    PendingImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(_completer.future);
  }
}

/// Always fails, so a widget test can observe the image error fallback.
class FailingTestImageProvider extends ImageProvider<FailingTestImageProvider> {
  @override
  Future<FailingTestImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<FailingTestImageProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    FailingTestImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(
      Future<ImageInfo>.error(Exception('Synthetic image failure')),
    );
  }
}

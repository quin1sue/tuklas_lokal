import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

/// A 1×1 transparent PNG used by an offline tile provider.
final Uint8List transparentTileBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
  '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

/// Returns an in-memory tile so map widget tests never touch the network.
class TestTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(transparentTileBytes);
  }
}

/// Always fails to decode, so the map can exercise its tile error callback.
class FailingTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return const _FailingTileImage();
  }
}

class _FailingTileImage extends ImageProvider<_FailingTileImage> {
  const _FailingTileImage();

  @override
  Future<_FailingTileImage> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<_FailingTileImage>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    _FailingTileImage key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(
      Future<ImageInfo>.error(Exception('Synthetic tile failure')),
    );
  }
}

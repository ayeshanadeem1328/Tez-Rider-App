
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

class CompressedImage {
  final Uint8List bytes;
  final String ext;
  final String mime;

  final bool changed;
  const CompressedImage(this.bytes, this.ext, this.mime, this.changed);
}

const int _kMaxSide = 900;
const int _kSkipBelowBytes = 150 * 1024;

Future<CompressedImage> compressProductImage(
  Uint8List original,
  String fallbackExt,
  String fallbackMime,
) async {
  CompressedImage keep() =>
      CompressedImage(original, fallbackExt, fallbackMime, false);
  if (original.lengthInBytes <= _kSkipBelowBytes) return keep();
  try {
    final out = await compute(_compressIsolate, original);
    final bytes = out['bytes'] as Uint8List?;
    if (bytes == null || bytes.isEmpty || bytes.lengthInBytes >= original.lengthInBytes) {
      return keep();
    }
    final isPng = out['png'] == true;
    return CompressedImage(
      bytes,
      isPng ? 'png' : 'jpg',
      isPng ? 'image/png' : 'image/jpeg',
      true,
    );
  } catch (e) {
    debugPrint('compressProductImage failed, uploading original: $e');
    return keep();
  }
}

Map<String, dynamic> _compressIsolate(Uint8List input) {
  final decoded = img.decodeImage(input);
  if (decoded == null) return {'bytes': null};
  var image = img.bakeOrientation(decoded);
  if (image.width > _kMaxSide || image.height > _kMaxSide) {
    image = image.width >= image.height
        ? img.copyResize(image, width: _kMaxSide, interpolation: img.Interpolation.average)
        : img.copyResize(image, height: _kMaxSide, interpolation: img.Interpolation.average);
  }
  // Screenshots and many exports carry an alpha channel that is fully
  // opaque; those compress ~5-10x smaller as JPEG with no visible change.
  if (decoded.hasAlpha && !_isFullyOpaque(image)) {
    return {'bytes': Uint8List.fromList(img.encodePng(image)), 'png': true};
  }
  return {'bytes': Uint8List.fromList(img.encodeJpg(image, quality: 78)), 'png': false};
}

bool _isFullyOpaque(img.Image image) {
  for (final p in image) {
    if (p.a < p.maxChannelValue) return false;
  }
  return true;
}

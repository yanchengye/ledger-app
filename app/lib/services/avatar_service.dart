import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

/// Result of picking and encoding an avatar.
class AvatarPickResult {
  const AvatarPickResult({this.avatarBase64, this.canceled = false});

  /// Base64 JPEG (no data-URI prefix), or null when the user cancelled.
  final String? avatarBase64;
  final bool canceled;
}

/// Maximum raw image size accepted before decoding (bytes).
const int kAvatarMaxInputBytes = 15 * 1024 * 1024;

/// Target size of the stored avatar in pixels (square, centre-cropped).
const int kAvatarDisplaySize = 256;

/// Decodes an image, applies EXIF orientation, centre-crops to a square,
/// resizes to [kAvatarDisplaySize] and encodes as JPEG, returned as base64.
///
/// Returns null when the bytes are not a supported image.
String? encodeAvatarBase64(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  // Apply EXIF orientation so phone photos do not appear rotated.
  var image = img.bakeOrientation(decoded);
  // Limit huge inputs before doing the heavy resampling work.
  if (image.width > 2048 || image.height > 2048) {
    image = image.width >= image.height
        ? img.copyResize(image, width: 2048, interpolation: img.Interpolation.average)
        : img.copyResize(image, height: 2048, interpolation: img.Interpolation.average);
  }
  final side = image.width < image.height ? image.width : image.height;
  final sx = (image.width - side) ~/ 2;
  final sy = (image.height - side) ~/ 2;
  image = img.copyCrop(image, x: sx, y: sy, width: side, height: side);
  if (side != kAvatarDisplaySize) {
    image = img.copyResize(image, width: kAvatarDisplaySize, height: kAvatarDisplaySize,
        interpolation: img.Interpolation.average);
  }
  // Flatten transparent pixels onto a light background so JPEG has no black
  // patches where the PNG was transparent.
  if (image.hasAlpha) {
    final background = img.Image(width: image.width, height: image.height);
    img.fill(background, color: img.ColorRgb8(248, 244, 238));
    image = img.compositeImage(background, image);
  }
  final jpeg = img.encodeJpg(image, quality: 82);
  return base64Encode(jpeg);
}

/// Opens the system image picker (gallery on Android, file dialog on
/// Windows), then encodes the chosen image as base64 JPEG.
class AvatarPicker {
  static Future<AvatarPickResult> pick() async {
    final picker = ImagePicker();
    final XFile? file = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 4096,
      maxHeight: 4096,
      imageQuality: 95,
      requestFullMetadata: false,
    );
    if (file == null) return const AvatarPickResult(canceled: true);
    final bytes = await file.readAsBytes();
    if (bytes.length > kAvatarMaxInputBytes) {
      throw const FormatException('图片太大（超过 15 MB），请换一张小一点的图片');
    }
    final encoded = encodeAvatarBase64(bytes);
    if (encoded == null) {
      throw const FormatException('无法识别这张图片，请选择 JPG、PNG、WebP 等常见格式');
    }
    return AvatarPickResult(avatarBase64: encoded);
  }
}

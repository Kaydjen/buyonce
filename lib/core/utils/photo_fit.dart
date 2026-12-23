import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// The long side and quality a product photo is taken at, and the most bytes one may
/// keep (the Firestore document holds 1 MiB; the rules cap it at 900,000).
const productPhotoSide = 1280.0;
const productPhotoQuality = 85;
const productPhotoMaxBytes = 700 * 1024;

/// The photo as it is stored: unchanged when it is small enough, else decoded and
/// encoded again smaller (quality 75, 65, 55, then a shorter side) in an isolate. Null
/// when it is not an image or cannot be made small enough.
Future<Uint8List?> fitProductPhoto(
  Uint8List bytes, {
  int maxBytes = productPhotoMaxBytes,
}) async {
  if (bytes.isEmpty) return null;
  if (bytes.length <= maxBytes) return bytes;
  return compute(_shrink, (bytes, maxBytes));
}

Uint8List? _shrink((Uint8List, int) job) {
  final (bytes, maxBytes) = job;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  var side = math.max(decoded.width, decoded.height);
  for (final target in [side, 1024, 800, 640]) {
    if (target > side) continue;
    side = target;
    final scaled = decoded.width >= decoded.height
        ? (decoded.width > side
              ? img.copyResize(decoded, width: side)
              : decoded)
        : (decoded.height > side
              ? img.copyResize(decoded, height: side)
              : decoded);
    for (final quality in [75, 65, 55]) {
      final out = Uint8List.fromList(img.encodeJpg(scaled, quality: quality));
      if (out.length <= maxBytes) return out;
    }
  }
  return null;
}

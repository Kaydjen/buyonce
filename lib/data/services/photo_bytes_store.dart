import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Where the bytes of product photos wait on this phone (local mode, and tests). A key
/// is `groupId/productId`.
abstract interface class PhotoBytesStore {
  Future<Uint8List?> read(String groupId, String productId);

  Future<void> write(String groupId, String productId, Uint8List bytes);

  Future<void> delete(String groupId, String productId);
}

class MemoryPhotoBytesStore implements PhotoBytesStore {
  final _bytes = <String, Uint8List>{};

  @override
  Future<Uint8List?> read(String groupId, String productId) async =>
      _bytes['$groupId/$productId'];

  @override
  Future<void> write(String groupId, String productId, Uint8List bytes) async =>
      _bytes['$groupId/$productId'] = bytes;

  @override
  Future<void> delete(String groupId, String productId) async =>
      _bytes.remove('$groupId/$productId');
}

/// Files in the app's documents folder (`local_photos/<group>_<product>.jpg`), written
/// through a temporary file so a killed app never leaves half a photo.
class FilePhotoBytesStore implements PhotoBytesStore {
  FilePhotoBytesStore({Future<Directory> Function()? root})
    : _root = root ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _root;

  Future<File> _file(String groupId, String productId) async {
    final dir = Directory('${(await _root()).path}/local_photos');
    await dir.create(recursive: true);
    final name = '${groupId}_$productId'.replaceAll(
      RegExp(r'[^A-Za-z0-9_-]'),
      '_',
    );
    return File('${dir.path}/$name.jpg');
  }

  @override
  Future<Uint8List?> read(String groupId, String productId) async {
    try {
      final file = await _file(groupId, productId);
      return await file.exists() ? await file.readAsBytes() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String groupId, String productId, Uint8List bytes) async {
    final file = await _file(groupId, productId);
    final temp = File('${file.path}.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(file.path);
  }

  @override
  Future<void> delete(String groupId, String productId) async {
    try {
      final file = await _file(groupId, productId);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}

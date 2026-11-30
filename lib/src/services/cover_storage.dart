import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class CoverStorage {
  static const _androidChannel = MethodChannel(
    'com.velora.harmony/cover_storage',
  );

  static Future<String> save({
    required String title,
    required String extension,
    required Uint8List bytes,
  }) async {
    final safeTitle = title.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final safeExtension = extension.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final fileName =
        '.harmony_cover_${safeTitle.isEmpty ? 'cover' : safeTitle}.'
        '${safeExtension.isEmpty ? 'img' : safeExtension}';

    if (Platform.isAndroid) {
      final path = await _androidChannel.invokeMethod<String>('saveCover', {
        'name': fileName,
        'bytes': bytes,
      });
      if (path == null || path.isEmpty) {
        throw StateError('Could not save the cover.');
      }
      return path;
    }

    final directory = await getApplicationSupportDirectory();
    final coversDirectory = Directory(
      p.join(directory.path, 'playlist_covers'),
    );
    await coversDirectory.create(recursive: true);
    final destination = File(p.join(coversDirectory.path, fileName));
    await destination.writeAsBytes(bytes, flush: true);
    return destination.path;
  }
}

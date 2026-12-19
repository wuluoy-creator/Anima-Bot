// ignore_for_file: file_names

import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:share_plus/share_plus.dart';

/// Shares generated files through the local system share sheet.
class FileShareService {
  FileShareService._();

  static Future<void> shareBytes({
    required Uint8List bytes,
    required String name,
    required String mimeType,
    required Rect sharePositionOrigin,
  }) async {
    final file = XFile.fromData(bytes, name: name, mimeType: mimeType);
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[file],
        fileNameOverrides: <String>[name],
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }
}

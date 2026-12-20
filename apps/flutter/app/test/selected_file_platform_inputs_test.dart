import 'dart:convert';

import 'package:animabot_folder_access/animabot_folder_access.dart'
    show FolderMountSource, AnimaBotFolderAccessPlatform;

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:animabot/core/host/SelectedFileInput.dart';

/// A read without an explicit range would allocate the whole file.
class RangeOnlyFile extends XFile {
  RangeOnlyFile(this.size, {String path = '/not-read/large.apk'}) : super(path);
  final int size;
  final ranges = <(int, int)>[];
  @override
  Future<int> length() async => size;
  @override
  Stream<Uint8List> openRead([int? start, int? end]) async* {
    if (start == null || end == null) throw StateError('Unbounded source read');
    ranges.add((start, end));
    if (end - start > selectedFileChunkBytes) {
      throw StateError('Oversized read');
    }
    final bytes = Uint8List(end - start);
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = (start + i) % 251;
    }
    yield bytes;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final originalFileAccess = AnimaBotFolderAccessPlatform.instance;
  tearDown(() => AnimaBotFolderAccessPlatform.instance = originalFileAccess);

  test('143 MB input is read lazily in bounded source ranges', () async {
    final source = RangeOnlyFile(143388128);
    final file = await SelectedFileInput.fromXFile(source);
    expect(source.ranges, isEmpty);
    var offset = 0;
    await for (final bytes in file.chunks()) {
      expect(bytes.length, lessThanOrEqualTo(selectedFileChunkBytes));
      expect(bytes.first, offset % 251);
      expect(bytes.last, (offset + bytes.length - 1) % 251);
      offset += bytes.length;
    }
    expect(offset, source.size);
    expect(source.ranges.length, (source.size / selectedFileChunkBytes).ceil());
    await file.close();
  });

  test(
    'Windows native sources retain their exact path without an eager read',
    () async {
      final source = RangeOnlyFile(143388128, path: r'D:\Downloads\large.apk');
      final input = await SelectedFileInput.fromXFile(
        source,
        name: 'large.apk',
      );
      expect(source.ranges, isEmpty);
      expect(jsonDecode(input.sourceJson!), {
        'backend': 'native',
        'root': source.path,
        'namespace': '/virtual/local/attachments',
        'name': 'large.apk',
      });
      await input.close();
      expect(source.ranges, isEmpty);
    },
  );

  test('unused and cancelled inputs never read the remaining file', () async {
    final unusedSource = RangeOnlyFile(143388128);
    final unused = await SelectedFileInput.fromXFile(unusedSource);
    await unused.close();
    expect(unusedSource.ranges, isEmpty);
    final source = RangeOnlyFile(143388128);
    final file = await SelectedFileInput.fromXFile(source);
    await file.readChunk();
    await file.close();
    expect(source.ranges, [(0, selectedFileChunkBytes)]);
  });

  test(
    'registered adapter supplies sources without app platform selection',
    () async {
      final adapter = _CustomFileAccess();
      AnimaBotFolderAccessPlatform.instance = adapter;
      final source = RangeOnlyFile(143388128);
      final input = await SelectedFileInput.fromXFile(
        source,
        name: 'selected.apk',
      );
      expect(source.ranges, isEmpty);
      expect(jsonDecode(input.sourceJson!), {
        'backend': 'custom-resource',
        'root': 'authorized-resource',
        'namespace': '/virtual/custom/attachments',
        'name': 'selected.apk',
      });
      expect(adapter.files, [source]);
      await input.close();
      expect(source.ranges, isEmpty);
    },
  );


}

class _CustomFileAccess extends AnimaBotFolderAccessPlatform {
  final files = <XFile>[];
  @override
  Future<FolderMountSource?> fileSource(XFile file, {String? name}) async {
    files.add(file);
    return FolderMountSource(
      backend: 'custom-resource',
      root: 'authorized-resource',
      namespace: '/virtual/custom/attachments',
      name: name ?? file.name,
    );
  }

  @override
  Future<String?> pickDirectory({String? initialDirectory}) async => null;
  @override
  Future<List<String>> pickDirectories({String? initialDirectory}) async => [];
}

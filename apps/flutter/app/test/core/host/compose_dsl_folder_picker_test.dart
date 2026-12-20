import 'dart:convert';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:animabot/core/host/ComposeDslFilePickerService.dart';

import 'support/MemoryFilePickerStorage.dart';

void main() {
  final original = FileSelectorPlatform.instance;
  late _FolderSelector selector;
  late MemoryFilePickerStorage storage;

  setUp(() {
    selector = _FolderSelector();
    storage = MemoryFilePickerStorage();
    FileSelectorPlatform.instance = selector;
  });
  tearDown(() => FileSelectorPlatform.instance = original);

  Future<Map<String, dynamic>> open({required bool multiple}) async {
    return jsonDecode(
          await ComposeDslFilePickerService.open(
            jsonEncode({
              'picker': 'directory',
              'allowMultiple': multiple,
              'mimeTypes': <String>[],
            }),
            storage: storage,
          ),
        )
        as Map<String, dynamic>;
  }

  test('single native directory keeps its path', () async {
    const path = r'C:\Work\One';
    selector.paths = [path];
    final result = await open(multiple: false);
    expect(result['cancelled'], false);
    expect(storage.directories.single.root, path);
    expect(
      (result['files'] as List).single['path'],
      '/virtual/local/folders/selected-1',
    );
  });

  test('multiple native directories keep their paths', () async {
    selector.paths = [r'C:\Work\One', r'C:\Work\Two'];
    final result = await open(multiple: true);
    expect(result['cancelled'], false);
    expect(storage.directories.map((source) => source.root), selector.paths);
    expect((result['files'] as List).map((file) => file['path']), [
      '/virtual/local/folders/selected-1',
      '/virtual/local/folders/selected-2',
    ]);
  });

  for (final multiple in [false, true]) {
    test('cancellation with multiple=$multiple', () async {
      expect(await open(multiple: multiple), {'cancelled': true, 'files': []});
    });

    test('permission failures with multiple=$multiple', () async {
      selector.error = PlatformException(code: 'FOLDER_ACCESS_ERROR');
      await expectLater(
        open(multiple: multiple),
        throwsA(isA<PlatformException>()),
      );
    });
  }
}

class _FolderSelector extends FileSelectorPlatform {
  List<String> paths = [];
  PlatformException? error;

  @override
  Future<String?> getDirectoryPath({
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    if (error case final failure?) throw failure;
    return paths.firstOrNull;
  }

  @override
  Future<List<String>> getDirectoryPaths({
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    if (error case final failure?) throw failure;
    return paths;
  }
}

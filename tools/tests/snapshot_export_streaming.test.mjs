import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const root = new URL('../../', import.meta.url);

/** Reads one production source file without evaluating its application bootstrap. */
function source(path) {
  return readFileSync(new URL(path, root), 'utf8');
}

/** Extracts one exact documented source section for isolated contract checks. */
function section(text, start, end) {
  const from = text.indexOf(start);
  assert.notEqual(from, -1, `Missing section: ${start}`);
  const to = text.indexOf(end, from + start.length);
  assert.notEqual(to, -1, `Missing section end: ${end}`);
  return text.slice(from, to);
}

test('Android and Windows stage snapshot exports in native files', () => {
  for (const platform of ['android', 'windows']) {
    const host = source(`hosts/${platform}/src/lib.rs`);
    assert.match(host, /NativeArchiveStagingHost::new\(/);
    assert.match(host, /\.withArchiveStagingHost\(archiveStagingHost\)/);
  }
  const transfer = source('core/crates/runtime/application/src/services/ArchiveTransferManager.rs');
  const exportCode = section(transfer, 'pub(crate) fn exportArchive', 'pub(crate) fn');
  assert.match(exportCode, /\.createExportArchive\([\s\S]*?BufWriter::with_capacity\(\s*ARCHIVE_TRANSFER_MAX_CHUNK_BYTES/);
  assert.match(exportCode, /writer\.flush\(\)[\s\S]*?\.sealArchive\(&archiveId\)[\s\S]*?\.archiveFileReference\(&archiveId\)/);
  assert.match(exportCode, /if let Err\(exportError\) = &result[\s\S]*?\.removeArchive\(&archiveId\)/);

  const storage = source('hosts/common/animabot-host-native-storage/src/lib.rs');
  const write = section(storage, 'fn writeExportArchive(', 'fn archiveFileReference(');
  assert.match(write, /chunk\.len\(\) > 64 \* 1024/);
  assert.match(write, /file\.seek\(SeekFrom::Start\(offset\)\)[\s\S]*?file\.write_all\(chunk\)/);
});

/** Prevents the raw snapshot path from reintroducing full ZIP payloads in Rust or Flutter. */
test('snapshot export uses host files throughout generation and saving', () => {
  const backup = source('core/crates/runtime/application/src/data/backup/RawSnapshotBackupManager.rs');
  const exportCode = section(backup, 'pub(crate) fn exportSnapshot', '/// Replaces runtime storage contents');
  const archive = source('core/crates/persistence/rescue/src/archive.rs');
  const writer = section(archive, 'pub fn write_archive', 'fn archive_names');
  assert.match(exportCode, /archive::write_archive_with_skips\(\s*output,/);
  assert.match(writer, /ZipWriter::new\(output\)/);
  assert.match(writer, /large_file\(true\)/);
  assert.doesNotMatch(exportCode, /Cursor|into_inner|to_string_pretty/);
  const ui = section(source('apps/flutter/app/lib/ui/features/settings/data/DataSettingsPanel.dart'), 'Future<void> _exportRawSnapshot()', 'Future<void> _importRawSnapshot()');
  assert.match(ui, /saveGeneratedFile/);
  assert.match(ui, /XFile\(\s*file\.fileReference,/);
  assert.match(ui, /discardArchiveUpload/);
  assert.doesNotMatch(ui, /saveBytes|Uint8List|readAsBytes/);
  const selector = source('apps/flutter/thirdparty/file_selector_platform_interface/lib/src/platform_interface/file_selector_interface.dart');
  assert.match(section(selector, 'Future<FileSaveLocation?> saveGeneratedFile(', 'Future<String?> getDirectoryPath('), /saveFileReference\(\s*file: await generate\(\)/);
  assert.match(section(selector, 'Future<FileSaveLocation?> saveFileReference(', 'Future<XFile?> openFileWithProgress('), /await file\.saveTo\(location\.path\)/);
});

/** Checks that Android's selected-file input and the shared runtime accept the same bounded chunks. */
test('snapshot upload uses 1 MiB chunks while exports keep their existing bound', () => {
  const dart = source('apps/flutter/thirdparty/animabot_folder_access/lib/src/selected_file_input.dart');
  const runtime = source('core/crates/runtime/application/src/services/ArchiveTransferManager.rs');
  const android = source('apps/flutter/app/android/app/src/main/kotlin/com/animabot/DocumentInputChannel.kt');
  assert.match(dart, /selectedFileChunkBytes = 1024 \* 1024/);
  assert.match(runtime, /ARCHIVE_UPLOAD_MAX_CHUNK_BYTES: usize = 1024 \* 1024/);
  assert.match(runtime, /ARCHIVE_TRANSFER_MAX_CHUNK_BYTES: usize = 64 \* 1024/);
  assert.match(android, /MAX_CHUNK_SIZE = 1024 \* 1024/);
});

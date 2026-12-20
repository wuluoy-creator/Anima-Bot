import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
const source = path => readFileSync(new URL('../../' + path, import.meta.url), 'utf8');
const android = 'apps/flutter/app/android/app/src/main/';

test('Android open_file reaches the JNI owner for native paths and document capabilities', () => {
  const rust = source('hosts/android/src/filesystem.rs');
  const open = rust.slice(rust.indexOf('fn openFile'), rust.indexOf('fn shareFile'));
  assert.match(open, /validatePath/);
  assert.match(open, /document_filesystem::call/);
  assert.match(open, /"operation": "openFile"/);
  assert.doesNotMatch(open, /requires the Flutter/);
  const backend = source(android + 'kotlin/com/animabot/AndroidDocumentFileSystem.kt');
  assert.match(backend, /"openFile", "shareFile" ->/);
  assert.match(backend, /target\.input\(\)\.use/);
  assert.match(backend, /opener\(target\.file, target\.tree, id\)/);
});

test('Android presents original files or granted SAF documents through read-only URIs', () => {
  const owner = source(android + 'kotlin/com/animabot/AndroidFileOpener.kt');
  for (const api of ['AnimaBotOpenFileProvider.uriForFile', 'buildDocumentUriUsingTree', 'FLAG_GRANT_READ_URI_PERMISSION', 'ClipData.newRawUri', 'Intent.ACTION_VIEW', 'contentResolver.getType', 'context.startActivity(launch)'])
    assert.ok(owner.includes(api), api);
  assert.doesNotMatch(owner, /Uri\.fromFile|FLAG_GRANT_WRITE_URI_PERMISSION|resolveActivity|copyTo|cacheDir/);
  const provider = source(android + 'kotlin/com/animabot/AnimaBotOpenFileProvider.kt');
  assert.match(provider, /class AnimaBotOpenFileProvider : ContentProvider\(\)/);
  assert.match(provider, /checkUriPermission/);
  assert.match(provider, /ParcelFileDescriptor\.MODE_READ_ONLY/);
  assert.match(provider, /Os\.fstat/);
  const manifest = source(android + 'AndroidManifest.xml');
  assert.match(manifest, /AnimaBotOpenFileProvider"[\s\S]*?android:exported="false"[\s\S]*?grantUriPermissions="true"/);
});

test('Windows opens files through ShellExecute with literal paths', () => {
  const windows = source('hosts/windows/src/tools/fs/mod.rs');
  const open = windows.slice(windows.indexOf('fn openFile'), windows.indexOf('fn shareFile'));
  assert.match(open, /ShellExecuteW/);
  assert.doesNotMatch(open, /Command::new\("cmd"\)/);
});

test('opening a file is a presentation side effect, not a write to its read-only mount', () => {
  const executor = source('core/crates/tool/services/src/tools/defaultTool/standard/StandardFileSystemTools.rs');
  assert.match(executor, /FileSystemToolOperation::OpenFile => ToolAccessSpec \{\s*effect: ToolEffect::WRITE,\s*boundary: ToolBoundary::FilePath \{\s*effect: ToolEffect::READ/);
});

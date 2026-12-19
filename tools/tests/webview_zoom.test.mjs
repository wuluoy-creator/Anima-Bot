import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const source = path => readFileSync(new URL(`../../apps/flutter/thirdparty/${path}`, import.meta.url), 'utf8');

test('embedded WebView zoom delegates to the registered host controller', () => {
  const controller = source('webview_all/lib/src/webview_controller.dart');
  assert.match(controller, /Future<void> setZoomFactor\(double zoomFactor\) \{\s*return platform\.setZoomFactor\(zoomFactor\)/);
});

test('Android WebView converts an absolute zoom factor to a ratio of the current scale', () => {
  const controller = source('webview_flutter_android/lib/src/android_webview_controller.dart');
  assert.match(controller, /Future<void> setZoomFactor\(double zoomFactor\) async \{\s*final currentScale = await _webView\.getScale\(\);[\s\S]*?await _webView\.zoomBy\(zoomFactor \/ currentScale\)/);
});

test('Windows WebView2 sets the zoom factor after initializing the controller', () => {
  const controller = source('webview_all_windows/lib/src/windows_webview_controller.dart');
  assert.match(controller, /Future<void> setZoomFactor\(double zoomFactor\) async \{\s*await _ensureInitialized\(\);\s*await _webviewController\.setZoomFactor\(zoomFactor\)/);
});

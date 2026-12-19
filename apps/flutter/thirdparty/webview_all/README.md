# WebView All

[Documentation](https://abandoft.github.io/webview_all) | [中文文档](https://abandoft.github.io/webview_all/zh)

A WebView component for Android and Windows that implements the
[webview_flutter platform interface](https://pub.dev/packages/webview_flutter_platform_interface).

|     Platform     | **Support** | **Implementation** |
|-------------|--------------|--------------|
|Android|API 24+|[WebView](https://developer.android.com/reference/android/webkit/WebView)|
|Windows|Win10 1809+|[WebView2](https://developer.microsoft.com/microsoft-edge/webview2)|

## Quick Start

1. Instantiate a `WebViewController`:

```dart
controller = WebViewController()
  ..setJavaScriptMode(JavaScriptMode.unrestricted)
  ..loadRequest(Uri.parse('https://flutter.dev'));
```

2. Pass `controller` to `WebViewWidget`:

```dart
@override
Widget build(BuildContext context) {
  return Scaffold(
    appBar: AppBar(title: const Text('Flutter Simple Example')),
    body: WebViewWidget(controller: controller),
  );
}
```

For detailed usage, API coverage, and platform limits, see the [Documentation](https://abandoft.github.io/webview_all).

## Browser lifetime

`WebViewWidget` owns the lifetime of its mounted platform controller through all
three constructors. Removing the final surface automatically releases the
browser. Rebuilds, offstage views, and transfers between surfaces in the same
frame retain the controller. A disposed controller cannot be mounted again;
create a new controller when opening a new page.

Use `onBeforeDispose` for asynchronous page resource cleanup that must finish
before the browser closes. The widget releases the browser even when this
callback fails and reports cleanup errors through `FlutterError.reportError`.

Controllers used entirely without a widget belong to their offscreen owner,
which must call `dispose()` when the work ends.

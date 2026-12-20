import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:animabot/ui/common/layout/ApplicationZoom.dart';
import 'package:webview_all/webview_all.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

void main() {
  for (final target in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets(
      '$target retains existing WebView application scaling',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(900, 600);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final zoom = ValueNotifier<double>(1.5);
        addTearDown(zoom.dispose);
        final probeKey = GlobalKey();
        await tester.pumpWidget(
          _zoomApp(
            zoom,
            _ProbePlatformView(probeKey: probeKey, onPointerDown: (_) {}),
          ),
        );
        await tester.pumpAndSettle();
        final box = probeKey.currentContext!.findRenderObject()! as RenderBox;
        expect(box.size, const Size(240, 160));
        final transform = box.getTransformTo(null);
        expect(transform.entry(0, 0), closeTo(1.5, 0.000001));
        expect(transform.entry(1, 1), closeTo(1.5, 0.000001));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant.only(target),
    );
  }

}

Widget _zoomApp(ValueNotifier<double> zoom, PlatformWebViewWidget platform) {
  return MaterialApp(
    builder: (context, navigator) => ValueListenableBuilder<double>(
      valueListenable: zoom,
      child: navigator,
      builder: (context, value, navigator) => ApplicationZoomHost(
        zoom: value,
        onZoomChanged: (value) => zoom.value = value,
        child: navigator!,
      ),
    ),
    home: Stack(
      children: <Widget>[
        Positioned(
          left: 90,
          top: 80,
          width: 240,
          height: 160,
          child: WebViewWidget.fromPlatform(platform: platform),
        ),
      ],
    ),
  );
}

class _ProbeController extends PlatformWebViewController {
  _ProbeController()
    : super.implementation(const PlatformWebViewControllerCreationParams());
}

class _ProbePlatformView extends PlatformWebViewWidget {
  _ProbePlatformView({required this.probeKey, required this.onPointerDown})
    : super.implementation(
        PlatformWebViewWidgetCreationParams(controller: _ProbeController()),
      );

  final GlobalKey probeKey;
  final PointerDownEventListener onPointerDown;

  @override
  Widget build(BuildContext context) =>
      _NativeProbe(key: probeKey, onPointerDown: onPointerDown);
}

class _NativeProbe extends StatefulWidget {
  const _NativeProbe({super.key, required this.onPointerDown});

  final PointerDownEventListener onPointerDown;

  @override
  State<_NativeProbe> createState() => _NativeProbeState();
}

class _NativeProbeState extends State<_NativeProbe> {
  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: widget.onPointerDown,
    child: const ColoredBox(color: Colors.blue),
  );
}

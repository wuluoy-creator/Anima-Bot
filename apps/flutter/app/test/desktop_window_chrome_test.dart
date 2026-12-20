import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:animabot/ui/common/layout/ApplicationZoom.dart';
import 'package:animabot/l10n/generated/app_localizations.dart';
import 'package:animabot/ui/window/DesktopWindowChrome.dart';
import 'package:animabot_ui/animabot_ui.dart';

const _channel = MethodChannel('animabot/window_chrome');
const _contentKey = ValueKey('content');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          calls.add(call);
          if (call.method != 'configure') return null;
          return switch (defaultTargetPlatform) {
            TargetPlatform.windows => 32.0,
            _ => 0.0,
          };
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  testWidgets('caption clearance stays in native points when zoom changes', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    for (final zoom in [0.8, 1.0, 1.5]) {
      await tester.pumpWidget(_app(zoom: zoom));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byKey(_contentKey)).dy,
        closeTo(32 + 7 * zoom, 0.01),
      );
    }
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });

  for (final platform in [TargetPlatform.windows]) {
    testWidgets(
      '${platform.name} keeps native caption space and follows the app theme',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        await tester.pumpWidget(_app());
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.byKey(_contentKey)).dy,
          39,
        );
        expect(find.byType(ThemeGlassSurface), findsNothing);
        expect(
          tester.getBottomRight(find.byKey(_contentKey)),
          const Offset(791, 591),
        );
        expect(calls.last.arguments['dark'], false);
        expect(
          calls.last.arguments['foregroundColor'],
          _lightScheme.onSurface.toARGB32(),
        );

        await tester.pumpWidget(_app(mode: ThemeMode.dark));
        await tester.pumpAndSettle();
        expect(calls.last.arguments['dark'], true);
        expect(
          calls.last.arguments['backgroundColor'],
          _darkScheme.surfaceContainerLow.toARGB32(),
        );
        expect(
          calls.last.arguments['foregroundColor'],
          _darkScheme.onSurface.toARGB32(),
        );
        expect(tester.takeException(), isNull);
        await _finish(tester);
      },
    );
  }

  testWidgets('Windows caption dispatches accessible native window actions', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    for (final action in ['minimize', 'toggleMaximize', 'close']) {
      final button = find.byKey(ValueKey('window-caption-$action'));
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pump();
      expect(calls.last.method, action);
    }
    final title = find.text('Anima-Bot Debug');
    expect(title, findsOneWidget);
    await tester.tap(title);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(calls.last.method, 'toggleMaximize');
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });

  for (final platform in [TargetPlatform.windows]) {
    testWidgets(
      '${platform.name} system appearance changes update the native caption',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        tester.platformDispatcher.platformBrightnessTestValue =
            Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        await tester.pumpWidget(_app(mode: ThemeMode.system));
        await tester.pumpAndSettle();
        expect(calls.last.arguments['dark'], false);
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        await tester.pumpAndSettle();
        expect(calls.last.arguments['dark'], true);
        await _finish(tester);
      },
    );
  }

  testWidgets('full screen preserves the display safe area', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.view.padding = FakeViewPadding(
      top: 24 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.resetPadding);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(
      MediaQuery.paddingOf(tester.element(find.byKey(_contentKey))).top,
      0,
    );
    await _nativeInset(tester, 0);
    expect(
      MediaQuery.paddingOf(tester.element(find.byKey(_contentKey))).top,
      24,
    );
    await _finish(tester);
  });

  testWidgets('mobile keeps its existing geometry and system safe area', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    expect(find.byType(ClipRRect), findsNothing);
    expect(find.byType(ThemeGlassSurface), findsNothing);
    expect(
      tester.getRect(find.byKey(_contentKey)),
      const Rect.fromLTWH(0, 0, 800, 600),
    );
    await _finish(tester);
  });

  testWidgets('Windows frame does not overflow when shorter than caption inset', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.view.physicalSize = const Size(800, 27.2);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });
}

final _lightScheme = ColorScheme.fromSeed(seedColor: Colors.blue);
final _darkScheme = ColorScheme.fromSeed(
  seedColor: Colors.blue,
  brightness: Brightness.dark,
);

Widget _app({double zoom = 1, ThemeMode mode = ThemeMode.light}) =>
    DesktopWindowChrome(
      themeMode: mode,
      lightColorScheme: _lightScheme,
      darkColorScheme: _darkScheme,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(colorScheme: _lightScheme),
        darkTheme: ThemeData(colorScheme: _darkScheme),
        themeMode: mode,
        home: ApplicationZoomHost(
          zoom: zoom,
          onZoomChanged: (_) {},
          child: DesktopWindowFrame(
            zoom: zoom,
            child: DesktopContentPanel(
              child: ColoredBox(
                key: _contentKey,
                color: Colors.white,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );

Future<void> _nativeInset(WidgetTester tester, double inset) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    _channel.name,
    _channel.codec.encodeMethodCall(MethodCall('topInsetChanged', inset)),
    (_) {},
  );
  await tester.pumpAndSettle();
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  debugDefaultTargetPlatformOverride = null;
}

/// Represents native content in the scene without requiring an OS WebView.

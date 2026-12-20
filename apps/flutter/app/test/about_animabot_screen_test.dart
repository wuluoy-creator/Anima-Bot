import 'package:animabot/data/preferences/UserPreferencesManager.dart';
import 'package:animabot/ui/features/settings/about/AboutAnimaBotScreen.dart';
import 'package:animabot/ui/theme/AnimaBotTheme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _Browser extends UrlLauncherPlatform {
  final urls = <String>[];

  @override
  Null get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    expect(options.mode, PreferredLaunchMode.externalApplication);
    urls.add(url);
    return true;
  }
}

/// Exercises installed package metadata, About page details, and licenses.
void main() {
  testWidgets('about page displays project details and licenses', (
    tester,
  ) async {
    _setPackageMetadata(version: '2.0.0', buildNumber: '15');
    final previousBrowser = UrlLauncherPlatform.instance;
    final browser = _Browser();
    UrlLauncherPlatform.instance = browser;
    addTearDown(() => UrlLauncherPlatform.instance = previousBrowser);
    await _pumpAbout(tester);
    await tester.pumpAndSettle();

    expect(find.text('Anima-Bot Debug'), findsWidgets);
    expect(find.text('版本 2.0.0+15'), findsOneWidget);
    expect(
      find.text('Anima-Bot 是连接手机、桌面与终端的开源跨设备 AI 助手项目。'),
      findsOneWidget,
    );
    expect(find.text('github.com/wuluoy-creator/Anima-Bot'), findsOneWidget);
    expect(find.textContaining('2026-12-19'), findsOneWidget);

    for (final title in ['Anima-Bot 源码', '使用文档', '用户协议与隐私政策']) {
      final link = find.text(title);
      expect(link, findsOneWidget);
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();
    }

    await tester.ensureVisible(find.text('开源许可证'));
    await tester.tap(find.text('开源许可证'));
    await tester.pumpAndSettle();

    expect(find.text('Anima-Bot'), findsOneWidget);
    expect(find.text('flutter_math_fork'), findsOneWidget);
    expect(find.text('AGPL-3.0'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('HarmonyOS Sans SC'),
      150,
      scrollable: find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('HarmonyOS Sans SC'), findsOneWidget);

    await tester.tap(find.text('查看项目许可证'));
    await tester.pumpAndSettle();
    const repo = 'https://github.com/wuluoy-creator/Anima-Bot';
    expect(browser.urls, <String>[
      repo,
      '$repo/blob/main/docs/README.md',
      '$repo/blob/main/docs/privacy-policy-zh.md',
      '$repo/blob/main/LICENSE',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('about page preserves the exact installed build number', (
    tester,
  ) async {
    _setPackageMetadata(version: '2.0.0', buildNumber: '2015');
    await _pumpAbout(tester);
    await tester.pumpAndSettle();

    expect(find.text('版本 2.0.0+2015'), findsOneWidget);
    expect(find.text('版本 2.0.0+15'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final metadata in <({String version, String buildNumber})>[
    (version: '', buildNumber: '15'),
    (version: '2.0.0', buildNumber: ''),
    (version: '2.0.0', buildNumber: '   '),
  ]) {
    testWidgets('about page rejects incomplete package metadata: $metadata', (
      tester,
    ) async {
      _setPackageMetadata(
        version: metadata.version,
        buildNumber: metadata.buildNumber,
      );
      await _pumpAbout(tester);
      await tester.pumpAndSettle();

      expect(
        find.text(
          '版本信息读取失败：Bad state: '
          'Application package version or build number is empty.',
        ),
        findsOneWidget,
      );
      expect(find.text('版本 2.0.0+6'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}

/// Supplies installed package metadata without accessing a native test host.
void _setPackageMetadata({
  required String version,
  required String buildNumber,
}) {
  PackageInfo.setMockInitialValues(
    appName: 'Anima-Bot',
    packageName: 'com.animabot',
    version: version,
    buildNumber: buildNumber,
    buildSignature: '',
  );
}

/// Renders the About page inside the application theme scope.
Future<void> _pumpAbout(WidgetTester tester) {
  final dispatcher = tester.binding.platformDispatcher;
  dispatcher.localesTestValue = const [Locale('zh')];
  addTearDown(dispatcher.clearLocalesTestValue);
  return tester.pumpWidget(
    AnimaBotTheme(
      initialThemePreferenceSnapshot:
          UserPreferencesManager.defaultThemePreferenceSnapshot,
      initialThemeIsReady: false,
      unconfiguredChildEnabled: true,
      hostInteractionHostsEnabled: false,
      child: const Scaffold(body: AboutAnimaBotScreen()),
    ),
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:operit2/data/preferences/UserPreferencesManager.dart';
import 'package:operit2/ui/features/settings/about/AboutOperitScreen.dart';
import 'package:operit2/ui/theme/OperitTheme.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Exercises installed package metadata, About page details, and licenses.
void main() {
  testWidgets('about page displays project details and licenses', (
    tester,
  ) async {
    _setPackageMetadata(version: '2.0.0', buildNumber: '15');
    await _pumpAbout(tester);
    await tester.pumpAndSettle();

    expect(find.text('Anima-Bot Debug'), findsWidgets);
    expect(find.text('版本 2.0.0+15'), findsOneWidget);
    expect(
      find.text(
        'Anima-Bot 是基于 Operit2 独立维护的开源跨设备 Agent 项目。'
        '其 Agent Core 由 AAswordman 及 Operit2 贡献者开发，连接手机、桌面与终端。',
      ),
      findsOneWidget,
    );
    expect(find.text('上游官网'), findsOneWidget);
    expect(find.text('operit.app'), findsOneWidget);
    expect(find.text('上游 Wiki'), findsOneWidget);
    expect(find.text('luojiaping.github.io/Operit2-wiki'), findsOneWidget);
    expect(find.text('Anima-Bot 源码'), findsOneWidget);
    expect(find.text('github.com/wuluoy-creator/Anima-Bot'), findsOneWidget);
    expect(find.text('上游项目'), findsOneWidget);
    expect(find.text('github.com/AAswordman/Operit2'), findsOneWidget);
    expect(find.textContaining('2026-12-19'), findsOneWidget);
    expect(find.text('aaswordsman@operit.app'), findsOneWidget);
    expect(find.text('QQ 频道'), findsOneWidget);
    expect(find.text('#腾讯频道：OperitAI2025'), findsOneWidget);
    expect(find.text('X'), findsOneWidget);
    expect(find.byTooltip('@OperitAI'), findsOneWidget);
    expect(find.text('Discord'), findsOneWidget);
    expect(find.byTooltip('discord.gg/sWWErVxpD7'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('AAswordman'));
    await tester.pumpAndSettle();
    expect(find.text('致谢 Operit2 上游维护者与贡献者'), findsOneWidget);
    expect(find.text('@AAswordman'), findsOneWidget);
    expect(find.text('1379 次提交'), findsNothing);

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
    packageName: 'app.operit',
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
    OperitTheme(
      initialThemePreferenceSnapshot:
          UserPreferencesManager.defaultThemePreferenceSnapshot,
      initialThemeIsReady: false,
      unconfiguredChildEnabled: true,
      hostInteractionHostsEnabled: false,
      child: const Scaffold(body: AboutOperitScreen()),
    ),
  );
}

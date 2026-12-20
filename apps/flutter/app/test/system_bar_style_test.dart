import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:animabot/data/preferences/UserPreferencesManager.dart';
import 'package:animabot/ui/theme/AnimaBotTheme.dart';

/// Verifies inset surfaces stay visible beneath both themed system bars.
void main() {
  for (final themeMode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
    testWidgets('system bars remain transparent in ${themeMode.name} mode', (
      tester,
    ) async {
      await tester.pumpWidget(
        AnimaBotTheme(
          initialThemePreferenceSnapshot:
              UserPreferencesManager.defaultThemePreferenceSnapshot,
          initialThemeMode: themeMode,
          initialThemeIsReady: false,
          unconfiguredChildEnabled: true,
          hostInteractionHostsEnabled: false,
          child: const Scaffold(body: SizedBox.expand()),
        ),
      );
      await tester.pumpAndSettle();
      final style = tester
          .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
            find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          )
          .value;
      final iconBrightness = themeMode == ThemeMode.dark
          ? Brightness.light
          : Brightness.dark;
      expect(style.statusBarColor, Colors.transparent);
      expect(style.systemNavigationBarColor, Colors.transparent);
      expect(style.systemNavigationBarDividerColor, Colors.transparent);
      expect(style.systemStatusBarContrastEnforced, isFalse);
      expect(style.systemNavigationBarContrastEnforced, isFalse);
      expect(style.statusBarIconBrightness, iconBrightness);
      expect(style.systemNavigationBarIconBrightness, iconBrightness);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

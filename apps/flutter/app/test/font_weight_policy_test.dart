import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:animabot_ui/animabot_ui.dart';
import 'package:flutter/material.dart';

/// Keeps application typography on the shared three-tier weight scale.
void main() {
  test('application UI declares raw font weights only in the shared scale', () {
    final rawWeight = RegExp(r'\bFontWeight\.(w[1-9]00|normal|bold|values)\b');
    final violations = <String>[];
    for (final root in ['lib', '../packages/animabot_ui/lib']) {
      for (final file in Directory(
        root,
      ).listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart') ||
            file.uri.pathSegments.last == 'animabot_font_weight.dart') {
          continue;
        }
        if (rawWeight.hasMatch(file.readAsStringSync())) {
          violations.add(file.path);
        }
      }
    }
    expect(violations, isEmpty, reason: 'Use AnimaBotFontWeight constants.');
  });

  test('every inherited text role uses a shared weight', () {
    final theme = AnimaBotFontWeight.applyTo(
      Typography.material2021().englishLike,
    );
    expect(theme.bodyMedium!.fontWeight, AnimaBotFontWeight.regular);
    expect(theme.titleSmall!.fontWeight, AnimaBotFontWeight.medium);
    expect(
      AnimaBotFontWeight.regular.value,
      lessThan(AnimaBotFontWeight.medium.value),
    );
    expect(
      AnimaBotFontWeight.medium.value,
      lessThan(AnimaBotFontWeight.bold.value),
    );
  });
}

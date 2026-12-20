// ignore_for_file: file_names

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';

import '../../core/host/HostInteractionProfile.dart';
import 'AnimaBotWindowArguments.dart';

/// Identifies desktop interaction independently of window size.
bool get animabotUsesDesktopLayout => HostInteraction.usesDesktopInteraction;

/// Indicates whether the host implements the desktop multi-window plugin.
bool get animabotSupportsDesktopMultiWindow =>
    defaultTargetPlatform == TargetPlatform.windows;

/// Reads the arguments associated with the current desktop window.
Future<AnimaBotWindowArguments> readAnimaBotWindowArguments() async {
  if (!animabotSupportsDesktopMultiWindow) {
    return const MainWindowArguments();
  }
  final windowController = await WindowController.fromCurrentEngine();
  return AnimaBotWindowArguments.parse(windowController.arguments);
}

// ignore_for_file: file_names

import 'package:flutter/foundation.dart';

/// Describes the device's interaction model independently of its window size.
enum HostInteractionProfile { touch, desktop }

/// Dispatches device classification through the local Flutter host.
class HostInteraction {
  @visibleForTesting
  static HostInteractionProfile? debugProfile;

  /// Exposes one device classification to workspace and input consumers.
  static HostInteractionProfile get profile {
    if (debugProfile case final override?) return override;
    return defaultTargetPlatform == TargetPlatform.windows
        ? HostInteractionProfile.desktop
        : HostInteractionProfile.touch;
  }

  /// Indicates whether the device uses desktop workspace and keyboard defaults.
  static bool get usesDesktopInteraction =>
      profile == HostInteractionProfile.desktop;
}

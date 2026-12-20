import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:animabot/core/host/HostInteractionProfile.dart';
import 'package:animabot/ui/common/components/AdaptiveSidePanel.dart';
import 'package:animabot/ui/features/chat/components/workspace/WorkspaceLayoutMetrics.dart';
import 'package:animabot/ui/window/AnimaBotWindowArguments.dart';
import 'package:animabot/ui/window/AnimaBotWindowPlatform.dart';

void main() {
  testWidgets(
    'Android uses touch layout in a single engine',
    (tester) async {
      expect(HostInteraction.profile, HostInteractionProfile.touch);
      expect(workspaceSidePanelLayout, SidePanelLayout.overlay);
      expect(animabotSupportsDesktopMultiWindow, isFalse);
      expect(await readAnimaBotWindowArguments(), isA<MainWindowArguments>());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Windows uses desktop layout and multi-window support',
    (tester) async {
      expect(HostInteraction.profile, HostInteractionProfile.desktop);
      expect(workspaceSidePanelLayout, SidePanelLayout.split);
      expect(animabotSupportsDesktopMultiWindow, isTrue);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}

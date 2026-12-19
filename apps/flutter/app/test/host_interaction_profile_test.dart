import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:operit2/core/host/HostInteractionProfile.dart';
import 'package:operit2/ui/common/components/AdaptiveSidePanel.dart';
import 'package:operit2/ui/features/chat/components/workspace/WorkspaceLayoutMetrics.dart';
import 'package:operit2/ui/window/OperitWindowArguments.dart';
import 'package:operit2/ui/window/OperitWindowPlatform.dart';

void main() {
  testWidgets(
    'Android uses touch layout in a single engine',
    (tester) async {
      expect(HostInteraction.profile, HostInteractionProfile.touch);
      expect(workspaceSidePanelLayout, SidePanelLayout.overlay);
      expect(operitSupportsDesktopMultiWindow, isFalse);
      expect(await readOperitWindowArguments(), isA<MainWindowArguments>());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Windows uses desktop layout and multi-window support',
    (tester) async {
      expect(HostInteraction.profile, HostInteractionProfile.desktop);
      expect(workspaceSidePanelLayout, SidePanelLayout.split);
      expect(operitSupportsDesktopMultiWindow, isTrue);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}

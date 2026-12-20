// ignore_for_file: file_names

import '../../../main/navigation/AppNavigationModels.dart';
import '../../../main/screens/AnimaBotScreens.dart';
import '../../../main/screens/ScreenRouteRegistry.dart';

/// Opens a shell route, keeping the sidebar and the shared back stack.
void openExtensionScreen(AnimaBotScreen screen) {
  final entry = ScreenRouteRegistry.toEntry(screen: screen);
  AppRouterGateway.navigate(
    routeId: entry.routeId,
    args: entry.args,
    source: entry.source,
  );
}

void openExtensionDetail({required String kind, required String id}) {
  openExtensionScreen(ExtensionDetailScreenRoute(kind: kind, id: id));
}

void openOfficialExtensions() {
  openExtensionScreen(const OfficialExtensionsScreenRoute());
}

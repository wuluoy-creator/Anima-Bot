import 'package:flutter_test/flutter_test.dart';
import 'package:animabot/l10n/AppLocalization.dart';
import 'package:animabot/ui/main/navigation/AppNavigationModels.dart';
import 'package:animabot/ui/main/navigation/AppRouteCatalog.dart';
import 'package:animabot/ui/main/screens/AnimaBotScreens.dart';
import 'package:animabot/ui/main/screens/ScreenRouteRegistry.dart';

/// Pins which navigations land on the page already on screen. The shell keeps
/// that page's top bar and layout attachment, because the page stays current
/// and never claims them again.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final chat = ScreenRouteRegistry.routeIdOf(ScreenRouteRegistry.aiChat);
  final packages = ScreenRouteRegistry.routeIdOf(
    ScreenRouteRegistry.packageManager,
  );
  final official = ScreenRouteRegistry.routeIdOf(
    const OfficialExtensionsScreenRoute(),
  );
  final detail = ScreenRouteRegistry.routeIdOf(
    const ExtensionDetailScreenRoute(kind: '', id: ''),
  );
  final model = AppNavigationModel(
    routes: <RouteSpec>[
      for (final routeId in <String>[chat, packages, official, detail])
        RouteSpec(routeId: routeId, runtime: RouteRuntime.native),
    ],
    navigationEntries: const <NavigationEntrySpec>[],
  );

  // The page the shell shows for a route opened with these arguments.
  String page(String routeId, [Map<String, Object?> args = const {}]) {
    final entry = RouteEntry(routeId: routeId, args: args);
    return AppRouteCatalog.resolveScreen(model, entry).pageKey(entry);
  }

  test('the sidebar links to the library and the official list is separate', () {
    final l10n = AppLocalizationContext.current;
    expect(
      ScreenRouteRegistry.mainSidebarEntries(l10n).map((entry) => entry.routeId),
      [chat, packages, 'native.settings'],
    );
    expect(
      ScreenRouteRegistry.hostRouteSpecs(l10n).map((route) => route.routeId),
      unorderedEquals([chat, packages, official, detail, 'native.settings']),
    );
    final libraryEntry = ScreenRouteRegistry.toEntry(
      screen: ScreenRouteRegistry.packageManager,
    );
    expect(page(packages), page(libraryEntry.routeId, libraryEntry.args));
    expect(page(official), isNot(page(packages)));
  });

  test('activating another conversation keeps the single chat page', () {
    expect(
      page(chat, {'conversationActivatedAt': 1}),
      page(chat, {'conversationActivatedAt': 2}),
    );
  });

  test('reopening a detail keeps its page; another extension gets its own', () {
    final opened = page(detail, {'kind': 'toolpkg', 'id': 'a'});
    expect(page(detail, {'kind': 'toolpkg', 'id': 'a'}), opened);
    expect(page(detail, {'kind': 'toolpkg', 'id': 'b'}), isNot(opened));
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:animabot_ui/animabot_ui.dart';
import 'package:animabot/ui/main/design/SoftwareDesignCatalog.dart';
import 'package:animabot/ui/main/navigation/AppNavigationModels.dart';
import 'package:animabot/ui/main/screens/AnimaBotScreens.dart';
import 'package:animabot/ui/main/screens/ScreenRouteRegistry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'catalog covers host pages, settings categories and registered plugin routes',
    () async {
      final initial = RouteEntry(routeId: 'native.ai_chat');
      final router = AppRouterState(initial);
      final detailRouteId = ScreenRouteRegistry.routeIdOf(
        const ExtensionDetailScreenRoute(kind: '', id: ''),
      );
      final routes = [
        const RouteSpec(
          routeId: 'native.ai_chat',
          runtime: RouteRuntime.native,
        ),
        RouteSpec(
          routeId: ScreenRouteRegistry.routeIdOf(const SettingsScreenRoute()),
          runtime: RouteRuntime.native,
        ),
        RouteSpec(
          routeId: ScreenRouteRegistry.routeIdOf(
            const PackageManagerScreenRoute(),
          ),
          runtime: RouteRuntime.native,
        ),
        RouteSpec(
          routeId: ScreenRouteRegistry.routeIdOf(
            const OfficialExtensionsScreenRoute(),
          ),
          runtime: RouteRuntime.native,
        ),
        RouteSpec(routeId: detailRouteId, runtime: RouteRuntime.native),
        const RouteSpec(
          routeId: 'plugin.settings',
          runtime: RouteRuntime.toolPkgComposeDsl,
          ownerPackageName: 'demo',
          toolPkgUiModuleId: 'settings',
        ),
      ];
      final navigated = <Map<String, Object?>>[];
      final catalog = SoftwareDesignCatalog(
        router: router,
        routes: () => routes,
        navigate: (id, args, source) {
          navigated.add({'route': id, 'args': args});
          router.navigate(routeId: id, args: args, source: source);
        },
      );
      final scenarios = catalog.scenarios();
      expect(scenarios.map((s) => s.id).toSet().length, scenarios.length);
      expect(scenarios.where((s) => s.group == 'settings').length, 12);
      expect(
        scenarios.where((s) => s.group == 'packages').map((s) => s.id),
        ['native.package_manager', 'native.official_extensions'],
      );
      // A detail route needs a concrete extension, so it has no scenario.
      expect(
        scenarios.where((s) => s.source['routeId'] == detailRouteId),
        isEmpty,
      );
      expect(
        scenarios.singleWhere((s) => s.group == 'plugins').source['package'],
        'demo',
      );
      await scenarios.singleWhere((s) => s.id.endsWith('/about')).open();
      expect(navigated.single['args'], {'category': 'about'});
      expect(router.currentEntry.routeId, 'native.settings');
      catalog.restore();
      expect(identical(router.currentEntry, initial), isTrue);
      expect(router.backStack.length, 1);
      router.dispose();
    },
  );
  test(
    'scenario registry restores temporary navigation and rejects ambiguous ids',
    () async {
      final owner = Object();
      var opened = 0, restored = 0;
      AnimaBotDesignScenarios.install(
        owner: owner,
        list: () => [
          AnimaBotDesignScenario(
            id: 'settings',
            name: 'Settings',
            group: 'settings',
            open: () {
              opened++;
            },
          ),
        ],
        restore: () {
          restored++;
        },
      );
      expect(AnimaBotDesignScenarios.list().single['group'], 'settings');
      await AnimaBotDesignScenarios.open('settings');
      expect(opened, 1);
      expect(restored, 1);
      await expectLater(
        AnimaBotDesignScenarios.open('unknown'),
        throwsStateError,
      );
      AnimaBotDesignScenarios.uninstall(Object());
      expect(AnimaBotDesignScenarios.list().length, 1);
      AnimaBotDesignScenarios.uninstall(owner);
      expect(AnimaBotDesignScenarios.list, throwsStateError);
    },
  );
}

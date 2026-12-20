import 'package:animabot/l10n/AppLocalization.dart';
// ignore_for_file: file_names

import 'package:animabot_ui/animabot_ui.dart';

import '../../features/settings/models/SettingsModels.dart';
import '../navigation/AppNavigationModels.dart';
import '../screens/AnimaBotScreens.dart';
import '../screens/ScreenRouteRegistry.dart';

/// Enumerates production routes instead of maintaining a theme-only mock UI.
/// Opening a scenario pushes a temporary route; restoring keeps the original
/// route instances, back stack and selected conversation intact.
class SoftwareDesignCatalog {
  SoftwareDesignCatalog({
    required this.router,
    required this.routes,
    required this.navigate,
  });

  final AppRouterState router;
  final List<RouteSpec> Function() routes;
  final void Function(String, Map<String, Object?>, RouteEntrySource) navigate;
  RouteEntry? _returnEntry;

  void install() {
    if (!animabotDesignBridgeEnabled) return;
    AnimaBotDesignScenarios.install(
      owner: this,
      list: scenarios,
      restore: restore,
    );
  }

  void dispose() => AnimaBotDesignScenarios.uninstall(this);

  void restore() {
    final entry = _returnEntry;
    if (entry == null) return;
    if (!router.backStack.any((candidate) => identical(entry, candidate))) {
      throw StateError(
        'Navigation changed during capture; original stack is no longer available',
      );
    }
    while (!identical(router.currentEntry, entry)) {
      router.pop();
    }
    _returnEntry = null;
  }

  List<AnimaBotDesignScenario> scenarios() {
    final result = <AnimaBotDesignScenario>[];
    final packageManagerRouteId = ScreenRouteRegistry.routeIdOf(
      const PackageManagerScreenRoute(),
    );
    final officialExtensionsRouteId = ScreenRouteRegistry.routeIdOf(
      const OfficialExtensionsScreenRoute(),
    );
    void add(
      RouteSpec route,
      String suffix,
      String name,
      Map<String, Object?> args,
      String file, {
      String? widget,
    }) {
      result.add(
        AnimaBotDesignScenario(
          id: '${route.routeId}$suffix',
          name: name,
          group: route.runtime == RouteRuntime.toolPkgComposeDsl
              ? 'plugins'
              : route.routeId.contains('settings')
              ? 'settings'
              : route.routeId == packageManagerRouteId ||
                    route.routeId == officialExtensionsRouteId
              ? 'packages'
              : 'chat',
          source: {
            'kind': 'application-route',
            'routeId': route.routeId,
            'args': args,
            if (file.isNotEmpty) 'file': file,
            if (widget != null) 'widget': widget,
            if (route.ownerPackageName != null)
              'package': route.ownerPackageName,
            if (route.toolPkgUiModuleId != null)
              'uiModuleId': route.toolPkgUiModuleId,
          },
          open: () {
            _returnEntry = router.currentEntry;
            navigate(route.routeId, args, RouteEntrySource.script);
          },
        ),
      );
    }

    for (final route in routes()) {
      // Detail routes exist only for concrete extensions.
      if (ScreenRouteRegistry.requiresArguments(route.routeId)) {
        continue;
      }
      if (route.routeId ==
          ScreenRouteRegistry.routeIdOf(const SettingsScreenRoute())) {
        add(
          route,
          '',
          AppLocalizationContext.current.uiSoftwareDesignCatalogScenarios,
          {},
          'ui/features/settings/screens/SettingsScreen.dart',
          widget: 'SettingsScreen',
        );
        for (final category in SettingsCategory.values) {
          add(
            route,
            '/${category.name}',
            AppLocalizationContext.current.uiSoftwareDesignCatalogScenarios2(
              (category.name).toString(),
            ),
            {'category': category.name},
            'ui/features/settings/screens/SettingsScreen.dart',
            widget: 'SettingsScreen',
          );
        }
      } else if (route.routeId == packageManagerRouteId) {
        add(
          route,
          '',
          AppLocalizationContext.current.packageManager,
          {},
          'ui/features/packages/screens/PackageManagerScreen.dart',
          widget: 'PackageManagerScreen',
        );
      } else if (route.routeId == officialExtensionsRouteId) {
        add(
          route,
          '',
          AppLocalizationContext.current.officialExtensionsTitle,
          {},
          'ui/features/packages/screens/OfficialExtensionsScreen.dart',
          widget: 'OfficialExtensionsScreen',
        );
      } else {
        add(
          route,
          '',
          route.title ?? route.routeId,
          {},
          route.runtime == RouteRuntime.native
              ? 'ui/features/chat/screens/AIChatScreen.dart'
              : '',
          widget: route.runtime == RouteRuntime.native
              ? 'AIChatScreen'
              : 'ToolPkgUiLauncherScreen',
        );
      }
    }
    return result;
  }
}

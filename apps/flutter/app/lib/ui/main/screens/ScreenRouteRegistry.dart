// ignore_for_file: file_names

import 'package:flutter/material.dart';

import 'package:animabot/l10n/AppLocalization.dart';
import '../../features/settings/models/SettingsModels.dart';
import '../navigation/AppNavigationModels.dart';
import 'AnimaBotScreens.dart';

const String _internalNativeScreenKey = '__native_screen';

typedef _ScreenFactory = AnimaBotScreen Function(Map<String, Object?> args);

class _HostScreenDefinition {
  const _HostScreenDefinition({required this.screen, this.factory})
    : requiresArgs = false;

  /// A route that only exists for concrete arguments; [prototype] supplies
  /// its route id and title but is never shown.
  const _HostScreenDefinition.parameterized({
    required AnimaBotScreen prototype,
    required _ScreenFactory this.factory,
  }) : screen = prototype,
       requiresArgs = true;

  final AnimaBotScreen screen;
  final _ScreenFactory? factory;
  final bool requiresArgs;
}

class ScreenRouteRegistry {
  const ScreenRouteRegistry._();

  static const AnimaBotScreen aiChat = AiChatScreenRoute();
  static const AnimaBotScreen packageManager = PackageManagerScreenRoute();
  static const AnimaBotScreen settings = SettingsScreenRoute();
  static final List<_HostScreenDefinition> _hostEntryDefinitions =
      <_HostScreenDefinition>[
        const _HostScreenDefinition(screen: aiChat),
        const _HostScreenDefinition(screen: packageManager),
        _HostScreenDefinition(screen: settings, factory: _buildSettingsScreen),
        const _HostScreenDefinition(screen: OfficialExtensionsScreenRoute()),
        _HostScreenDefinition.parameterized(
          prototype: const ExtensionDetailScreenRoute(kind: '', id: ''),
          factory: _buildExtensionDetailScreen,
        ),
      ];

  static final Map<String, _HostScreenDefinition> _definitionsByRouteId =
      <String, _HostScreenDefinition>{
        for (final definition in _hostEntryDefinitions)
          routeIdOf(definition.screen): definition,
      };

  static List<RouteSpec> hostRouteSpecs(AppLocalizations l10n) {
    return _hostEntryDefinitions
        .map((definition) => _hostSpec(definition.screen, l10n))
        .toList(growable: false);
  }

  static List<NavigationEntrySpec> mainSidebarEntries(AppLocalizations l10n) {
    return <NavigationEntrySpec>[
      NavigationEntrySpec(
        entryId: 'main.ai_chat',
        routeId: routeIdOf(aiChat),
        surface: NavigationSurface.mainSidebarAi,
        title: l10n.aiChat,
        icon: Icons.chat_bubble_outline,
        order: 10,
      ),
      NavigationEntrySpec(
        entryId: 'main.package_manager',
        routeId: routeIdOf(packageManager),
        surface: NavigationSurface.mainSidebarAi,
        title: l10n.packageManager,
        icon: Icons.extension_outlined,
        order: 20,
      ),
      NavigationEntrySpec(
        entryId: 'main.settings',
        routeId: routeIdOf(settings),
        surface: NavigationSurface.mainSidebarAi,
        title: l10n.settings,
        icon: Icons.settings_outlined,
        order: 40,
      ),
    ];
  }

  static RouteEntry initialEntry() {
    return toEntry(screen: aiChat);
  }

  static String routeIdOf(AnimaBotScreen screen) {
    return _nativeRouteIdForTypeName(screen.routeTypeName);
  }

  static RouteEntry toEntry({
    required AnimaBotScreen screen,
    RouteEntrySource source = RouteEntrySource.defaultSource,
  }) {
    return RouteEntry(
      routeId: routeIdOf(screen),
      args: <String, Object?>{
        _internalNativeScreenKey: screen,
        ...screen.routeArgs(),
      },
      source: source,
    );
  }

  static AnimaBotScreen screenFromEntry(RouteEntry entry) {
    final directScreen = entry.args[_internalNativeScreenKey];
    if (directScreen is AnimaBotScreen) {
      return directScreen;
    }
    final definition = _definitionsByRouteId[entry.routeId];
    if (definition == null) {
      throw StateError('Unknown native screen routeId: ${entry.routeId}');
    }
    if (entry.args.isEmpty) {
      if (definition.requiresArgs) {
        throw StateError('Native route ${entry.routeId} needs arguments');
      }
      return definition.screen;
    }
    final factory = definition.factory;
    if (factory == null) {
      return definition.screen;
    }
    return factory(entry.args);
  }

  /// Whether [routeId] can only be opened with arguments, like a detail page.
  static bool requiresArguments(String routeId) {
    return _definitionsByRouteId[routeId]?.requiresArgs ?? false;
  }

  static RouteSpec _hostSpec(AnimaBotScreen screen, AppLocalizations l10n) {
    return RouteSpec(
      routeId: routeIdOf(screen),
      runtime: RouteRuntime.native,
      title: screen is AiChatScreenRoute ? 'Anima-Bot' : screen.title,
      keepAlive: screen.keepAlive,
    );
  }

  static String _nativeRouteIdForTypeName(String typeName) {
    return 'native.${_camelToSnakeCase(typeName)}';
  }

  static AnimaBotScreen _buildExtensionDetailScreen(Map<String, Object?> args) {
    return ExtensionDetailScreenRoute(
      kind: _requiredString(args, 'kind'),
      id: _requiredString(args, 'id'),
    );
  }

  static String _requiredString(Map<String, Object?> args, String key) {
    final value = args[key];
    if (value is! String || value.trim().isEmpty) {
      throw StateError('Route argument $key must be a non-empty string');
    }
    return value;
  }

  static AnimaBotScreen _buildSettingsScreen(Map<String, Object?> args) {
    final category = args['category'];
    if (category == null) {
      return const SettingsScreenRoute();
    }
    if (category is! String) {
      throw StateError('Invalid Settings.category: $category');
    }
    return SettingsScreenRoute(
      category: _enumByName(SettingsCategory.values, category),
    );
  }

  static T _enumByName<T extends Enum>(List<T> values, String name) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    throw StateError('Unknown enum value: $name');
  }

  static String _camelToSnakeCase(String name) {
    return name
        .replaceAllMapped(
          RegExp('([A-Z]+)([A-Z][a-z])'),
          (match) => '${match.group(1)}_${match.group(2)}',
        )
        .replaceAllMapped(
          RegExp(r'([a-z\d])([A-Z])'),
          (match) => '${match.group(1)}_${match.group(2)}',
        )
        .toLowerCase();
  }
}

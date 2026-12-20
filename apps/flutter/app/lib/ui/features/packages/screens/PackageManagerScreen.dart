// ignore_for_file: file_names

import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:animabot_ui/animabot_ui.dart' show AnimaBotFontWeight;

import '../../../../core/bridge/ProxyCoreRuntimeBridge.dart';
import '../../../../core/host/AppToastController.dart';
import '../../../../core/proxy/generated/CoreProxyClients.g.dart';
import 'package:animabot/l10n/AppLocalization.dart';
import '../../../common/components/PageActivityMixin.dart';
import '../../../common/device/DeviceSpaceState.dart';
import '../../../main/navigation/AppNavigationModels.dart';
import '../../../main/screens/AnimaBotScreens.dart';
import '../../../main/screens/ScreenRouteRegistry.dart';
import '../../chat/PendingChatDraftHandler.dart';
import '../../settings/components/SettingsControlStyles.dart';
import '../components/ExtensionMotion.dart';
import '../components/ExtensionNavigation.dart';
import '../components/ExtensionTopBar.dart';
import '../components/StoreDetailKit.dart';
import '../components/StoreVisuals.dart';
import '../dialogs/A2AImportDialog.dart';
import '../dialogs/MCPImportDialog.dart';
import '../dialogs/PackageEnvironmentVariablesDialog.dart';
import '../dialogs/QuickPluginCreatorDialog.dart';
import '../dialogs/SkillImportDialog.dart';
import '../model/ExtensionCatalogController.dart';
import '../model/PluginCreationIntent.dart';
import 'ExtensionsPane.dart';

/// Package files that can be imported by dropping them on the page.
const _importableExtensions = ExtensionCatalogController.packageExtensions;

class PackageManagerScreen extends StatefulWidget {
  const PackageManagerScreen({
    super.key,
    GeneratedCoreProxyClients? clients,
  }) : clients =
           clients ?? const GeneratedCoreProxyClients(ProxyCoreRuntimeBridge());

  final GeneratedCoreProxyClients clients;

  @override
  State<PackageManagerScreen> createState() => _PackageManagerScreenState();
}

enum _AddAction { toolpkg, script, skill, mcp, a2a, create }

enum _MoreAction { add, officialExtensions, checkUpdates, environment, refresh }

class _PackageManagerScreenState extends State<PackageManagerScreen>
    with PageActivityMixin<PackageManagerScreen> {
  late final ExtensionCatalogController _controller =
      ExtensionCatalogController.of(widget.clients);
  late final DeviceSpaceState _space = DeviceSpaceState.of(widget.clients);
  final ValueNotifier<bool> _searchOpen = ValueNotifier<bool>(false);
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _query = '';
  bool _active = false;
  bool _dragging = false;
  StreamSubscription<void>? _syncCompletions;
  Timer? _syncReport;

  /// Observes text and IME composition commits through the same editing value.
  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void onPageActivityChanged(bool active) {
    if (active == _active) {
      return;
    }
    _active = active;
    if (active) {
      _controller.attach();
      _space.attach();
      HardwareKeyboard.instance.addHandler(_onKey);
      _syncCompletions = _space.syncCompletions.listen((_) {
        // Synced records reach the catalog through its revision flow; read
        // what changed once that refresh has had time to land.
        _syncReport?.cancel();
        _syncReport = Timer(
          const Duration(milliseconds: 1500),
          _reportSyncedChanges,
        );
      });
    } else {
      _controller.detach();
      _space.detach();
      HardwareKeyboard.instance.removeHandler(_onKey);
      _syncCompletions?.cancel();
      _syncCompletions = null;
      _syncReport?.cancel();
      _syncReport = null;
    }
  }

  @override
  void dispose() {
    if (_active) {
      _controller.detach();
      _space.detach();
      HardwareKeyboard.instance.removeHandler(_onKey);
    }
    _syncCompletions?.cancel();
    _syncReport?.cancel();
    _searchOpen.dispose();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _reportSyncedChanges() {
    final snapshot = _controller.snapshot;
    if (!mounted || snapshot == null) {
      return;
    }
    final changed = snapshot.installed
        .where(
          (entry) => _controller.isRecentlyChanged(
            ExtensionCatalogController.entryKey(entry),
          ),
        )
        .length;
    if (changed == 0) {
      return;
    }
    AppToastController.instance.show(
      context.l10n.extensionsSyncChanged(changed),
    );
  }

  /// Page shortcuts; they never fire while the user types elsewhere.
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) {
      return false;
    }
    final keyboard = HardwareKeyboard.instance;
    final command = keyboard.isControlPressed || keyboard.isMetaPressed;
    final key = event.logicalKey;
    if (command && key == LogicalKeyboardKey.keyF) {
      _openSearch();
      return true;
    }
    if (key == LogicalKeyboardKey.escape && _searchOpen.value) {
      _closeSearch();
      return true;
    }
    if (event.character == '/' && !command && !_typing()) {
      _openSearch();
      return true;
    }
    return false;
  }

  bool _typing() {
    final focus = FocusManager.instance.primaryFocus?.context;
    return focus != null &&
        (focus.widget is EditableText ||
            focus.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  void _openSearch() {
    if (!_searchOpen.value) {
      setState(() => _searchOpen.value = true);
    }
    _searchFocus.requestFocus();
  }

  void _closeSearch() {
    _searchController.clear();
    setState(() {
      _query = '';
      _searchOpen.value = false;
    });
  }

  /// Applies committed input even when only the composing range has changed.
  void _onSearchChanged() {
    final value = _searchController.value;
    if (value.composing.isValid && !value.composing.isCollapsed) return;
    if (_query == value.text) return;
    setState(() => _query = value.text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final motion = ExtensionMotion.of(context);
    return ExtensionTopBar(
      title: (context) => _TopBarTitle(
        searchOpen: _searchOpen,
        controller: _controller,
        searchController: _searchController,
        searchFocus: _searchFocus,
      ),
      actions: (context) {
        final narrow = MediaQuery.sizeOf(context).width < 600;
        return <Widget>[
          ValueListenableBuilder<bool>(
            valueListenable: _searchOpen,
            builder: (context, open, child) => IconButton(
              tooltip: open
                  ? l10n.extensionsCloseSearch
                  : l10n.extensionsSearchShortcut,
              onPressed: open ? _closeSearch : _openSearch,
              icon: Icon(open ? Icons.close_rounded : Icons.search_rounded),
            ),
          ),
          if (!narrow)
            IconButton(
              tooltip: l10n.extensionsAdd,
              onPressed: _showAddSheet,
              icon: const Icon(Icons.add_rounded),
            ),
          PopupMenuButton<_MoreAction>(
            tooltip: l10n.extensionsMore,
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: _onMoreSelected,
            itemBuilder: (context) => <PopupMenuEntry<_MoreAction>>[
              if (narrow)
                PopupMenuItem<_MoreAction>(
                  value: _MoreAction.add,
                  child: ListTile(
                    leading: const Icon(Icons.add_rounded),
                    title: Text(l10n.extensionsAdd),
                  ),
                ),
              PopupMenuItem<_MoreAction>(
                value: _MoreAction.officialExtensions,
                child: ListTile(
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: Text(l10n.officialExtensionsTitle),
                ),
              ),
              PopupMenuItem<_MoreAction>(
                value: _MoreAction.checkUpdates,
                child: ListTile(
                  leading: const Icon(Icons.system_update_alt_rounded),
                  title: Text(l10n.extensionsCheckUpdates),
                ),
              ),
              PopupMenuItem<_MoreAction>(
                value: _MoreAction.environment,
                child: ListTile(
                  leading: const Icon(Icons.key_outlined),
                  title: Text(l10n.extensionsEnvironment),
                ),
              ),
              PopupMenuItem<_MoreAction>(
                value: _MoreAction.refresh,
                child: ListTile(
                  leading: const Icon(Icons.refresh_rounded),
                  title: Text(l10n.extensionsReload),
                ),
              ),
            ],
          ),
        ];
      },
      child: Material(
        type: MaterialType.transparency,
        child: DropTarget(
          onDragEntered: (_) => setState(() => _dragging = true),
          onDragExited: (_) => setState(() => _dragging = false),
          onDragDone: (details) {
            setState(() => _dragging = false);
            unawaited(
              _importDropped(
                details.files.map((file) => file.path).toList(growable: false),
              ),
            );
          },
          child: Stack(
            children: <Widget>[
              ExtensionsPane(
                controller: _controller,
                query: _query,
                onAdd: _showAddSheet,
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _dragging ? 1 : 0,
                    duration: motion.fast,
                    child: const _DropOverlay(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _onMoreSelected(_MoreAction action) async {
    switch (action) {
      case _MoreAction.add:
        await _showAddSheet();
      case _MoreAction.officialExtensions:
        openOfficialExtensions();
      case _MoreAction.checkUpdates:
        await _runAction(_controller.checkUpdates);
      case _MoreAction.environment:
        await PackageEnvironmentVariablesDialog.show(
          context: context,
          clients: widget.clients,
        );
      case _MoreAction.refresh:
        await _controller.refresh();
    }
  }

  /// Runs an action and reports a failure in a SnackBar.
  Future<void> _runAction(Future<void> Function() action) async {
    try {
      await action();
    } catch (error, stackTrace) {
      debugPrint('Extension operation failed: $error\n$stackTrace');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$error'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  /// Imports dropped files while ToolPkg updates keep their installation scope.
  Future<void> _importDropped(List<String> paths) async {
    final l10n = context.l10n;
    final rejected = <String>[];
    for (final path in paths) {
      final dot = path.lastIndexOf('.');
      final extension = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
      if (!_importableExtensions.contains(extension)) {
        rejected.add(path.split(RegExp(r'[\\/]')).last);
        continue;
      }
      await _runAction(
        () => _controller.importPackageFile(
          path,
          scope: defaultExtensionInstallScope,
          requireToolPkg: false,
        ),
      );
    }
    if (!mounted) return;
    if (rejected.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.extensionsDropRejected(rejected.join(', '))),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _showAddSheet() async {
    final action = await showModalBottomSheet<_AddAction>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 680),
      builder: (context) => const _AddExtensionSheet(),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case _AddAction.toolpkg:
        await _importFile(
          const XTypeGroup(label: 'ToolPkg', extensions: <String>['toolpkg']),
          requireToolPkg: true,
        );
      case _AddAction.script:
        await _importFile(
          const XTypeGroup(
            label: 'Anima-Bot package',
            extensions: _importableExtensions,
          ),
          requireToolPkg: false,
        );
      case _AddAction.skill:
        await _showSkillImportDialog();
      case _AddAction.mcp:
        await _showMcpImportDialog();
      case _AddAction.a2a:
        final added = await showDialog<bool>(
          context: context,
          builder: (context) => A2AImportDialog(clients: widget.clients),
        );
        if (added == true) await _controller.refresh();
      case _AddAction.create:
        await _openQuickPluginCreator();
    }
  }

  /// Imports a picked package using Core's ToolPkg installation scope.
  Future<void> _importFile(
    XTypeGroup typeGroup, {
    required bool requireToolPkg,
  }) async {
    final file = await openFile(acceptedTypeGroups: <XTypeGroup>[typeGroup]);
    if (!mounted || file == null) return;
    await _runAction(
      () => _controller.importPackageFile(
        file.path,
        scope: defaultExtensionInstallScope,
        requireToolPkg: requireToolPkg,
      ),
    );
  }

  Future<void> _showMcpImportDialog() async {
    final result = await showDialog<MCPImportResult>(
      context: context,
      builder: (context) => MCPImportDialog(clients: widget.clients),
    );
    if (result == null || !mounted) return;
    await _controller.refresh();
  }

  Future<void> _showSkillImportDialog() async {
    final result = await showDialog<SkillImportResult>(
      context: context,
      builder: (context) => SkillImportDialog(clients: widget.clients),
    );
    if (result == null || !mounted) return;
    await _controller.refresh();
  }

  Future<void> _openQuickPluginCreator() async {
    final requirement = await QuickPluginCreatorDialog.show(
      context: context,
      clients: widget.clients,
    );
    if (requirement == null || !mounted) {
      return;
    }
    PendingChatDraftHandler.setPendingDraft(
      FreshPluginCreationIntent(requirement: requirement).toPrompt(),
    );
    final chatEntry = ScreenRouteRegistry.toEntry(
      screen: const AiChatScreenRoute(),
    );
    AppRouterGateway.resetTo(
      routeId: chatEntry.routeId,
      args: chatEntry.args,
      source: chatEntry.source,
    );
  }
}

class _TopBarTitle extends StatelessWidget {
  const _TopBarTitle({
    required this.searchOpen,
    required this.controller,
    required this.searchController,
    required this.searchFocus,
  });

  final ValueNotifier<bool> searchOpen;
  final ExtensionCatalogController controller;
  final TextEditingController searchController;
  final FocusNode searchFocus;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final motion = ExtensionMotion.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[searchOpen, controller]),
      builder: (context, child) {
        final Widget content;
        if (searchOpen.value) {
          content = _SearchField(
            key: const ValueKey<String>('search'),
            controller: searchController,
            focusNode: searchFocus,
            hintText: l10n.extensionsSearch,
          );
        } else {
          final snapshot = controller.snapshot;
          final attention = snapshot == null
              ? 0
              : snapshot.installed
                        .where(ExtensionCatalogController.hasProblem)
                        .length +
                    controller.updatableEntries().length +
                    snapshot.diagnostics.length;
          content = Align(
            key: const ValueKey<String>('extensions-title'),
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _LibraryTitle(
                label: l10n.extensionsTab,
                count: snapshot?.installed.length,
                alert: attention > 0,
              ),
            ),
          );
        }
        return AnimatedSwitcher(
          duration: motion.standard,
          switchInCurve: ExtensionMotion.enter,
          switchOutCurve: ExtensionMotion.exit,
          transitionBuilder: (child, animation) => SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.25),
              end: Offset.zero,
            ).animate(animation),
            child: FadeTransition(opacity: animation, child: child),
          ),
          child: content,
        );
      },
    );
  }
}

class _LibraryTitle extends StatelessWidget {
  const _LibraryTitle({required this.label, this.count, this.alert = false});

  final String label;
  final int? count;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final motion = ExtensionMotion.of(context);
    final count = this.count;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Icon(Icons.extension_outlined, size: 18),
        const SizedBox(width: 6),
        Text(label),
        if (count != null) ...<Widget>[
          const SizedBox(width: 4),
          TweenAnimationBuilder<double>(
            key: ValueKey<int>(count),
            tween: Tween<double>(begin: 1.35, end: 1),
            duration: motion.emphasized,
            curve: ExtensionMotion.spring,
            builder: (context, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: 11,
                fontWeight: AnimaBotFontWeight.bold,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
        if (alert) ...<Widget>[
          const SizedBox(width: 4),
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: colorScheme.error,
              shape: BoxShape.circle,
            ),
          ),
        ],
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hintText,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hintText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final contentColor = theme.colorScheme.onSurface;
    return TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: true,
      maxLines: 1,
      textInputAction: TextInputAction.search,
      cursorColor: contentColor,
      style: theme.textTheme.bodyMedium?.copyWith(color: contentColor),
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: theme.textTheme.bodyMedium?.copyWith(
          color: contentColor.withValues(alpha: 0.6),
        ),
        prefixIcon: Icon(
          Icons.search_rounded,
          color: contentColor.withValues(alpha: 0.8),
        ),
        border: InputBorder.none,
        focusedBorder: InputBorder.none,
        enabledBorder: InputBorder.none,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
      ),
    );
  }
}

class _DropOverlay extends StatelessWidget {
  const _DropOverlay();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.primary.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: colorScheme.primary.withValues(alpha: 0.55),
            width: 1.4,
          ),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.file_download_outlined,
                size: 36,
                color: colorScheme.primary,
              ),
              const SizedBox(height: 8),
              Text(
                l10n.extensionsDrop,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: AnimaBotFontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                l10n.extensionsDropTypes,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet with every way to add an extension.
class _AddExtensionSheet extends StatelessWidget {
  const _AddExtensionSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final options = <_AddOption>[
      _AddOption(
        kind: StoreKind.toolpkg,
        title: l10n.extensionsImportPlugin,
        subtitle: l10n.extensionsSelectToolPkg,
        action: _AddAction.toolpkg,
      ),
      _AddOption(
        kind: StoreKind.script,
        title: l10n.extensionsImportScript,
        subtitle: l10n.extensionsScriptTypes,
        action: _AddAction.script,
      ),
      _AddOption(
        kind: StoreKind.skill,
        title: l10n.extensionsAddSkill,
        subtitle: l10n.extensionsSkillSources,
        action: _AddAction.skill,
      ),
      _AddOption(
        kind: StoreKind.mcp,
        title: l10n.extensionsAddMcp,
        subtitle: l10n.extensionsMcpSources,
        action: _AddAction.mcp,
      ),
      _AddOption(
        kind: StoreKind.a2a,
        title: l10n.extensionsAddA2a,
        subtitle: l10n.extensionsA2aSources,
        action: _AddAction.a2a,
      ),
    ];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              l10n.extensionsAdd,
              style: SettingsControlStyles.sectionTitleTextStyle(context),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.extensionsAddHelp,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 520 ? 2 : 1;
                final itemWidth =
                    (constraints.maxWidth - (columns - 1) * 10) / columns;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: <Widget>[
                    for (final option in options)
                      SizedBox(width: itemWidth, child: option),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            StorePressable(
              onTap: () => Navigator.of(context).pop(_AddAction.create),
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.6),
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              child: Row(
                children: <Widget>[
                  StoreRowGlyph(
                    icon: Icons.auto_awesome_rounded,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          l10n.extensionsAiCreate,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: AnimaBotFontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.extensionsAiCreateHelp,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.arrow_forward_rounded,
                    color: theme.colorScheme.primary,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddOption extends StatelessWidget {
  const _AddOption({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.action,
  });

  final StoreKind kind;
  final String title;
  final String subtitle;
  final _AddAction action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StorePressable(
      onTap: () => Navigator.of(context).pop(action),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: <Widget>[
          StoreRowGlyph(icon: kind.icon),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: AnimaBotFontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

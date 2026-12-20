// ignore_for_file: file_names

import 'package:flutter/material.dart';
import 'package:animabot_ui/animabot_ui.dart' show AnimaBotFontWeight;

import '../../../../core/runtime/RuntimeBootstrapManager.dart';
import 'package:animabot/l10n/AppLocalization.dart';
import '../../../theme/AnimaBotGlassSurface.dart';
import '../../../theme/AnimaBotTheme.dart';
import '../../../theme/AnimaBotThemeAssets.dart';

class UserProfileSummaryTile extends StatefulWidget {
  const UserProfileSummaryTile({
    super.key,
    required this.selected,
    required this.onTap,
  });

  final bool selected;
  final VoidCallback onTap;

  @override
  State<UserProfileSummaryTile> createState() => _UserProfileSummaryTileState();
}

class _UserProfileSummaryTileState extends State<UserProfileSummaryTile> {
  @override
  void initState() {
    super.initState();
    RuntimeBootstrapManager.instance.addListener(_handleIdentityChanged);
  }

  /// Stops observing bootstrap identity metadata.
  @override
  void dispose() {
    RuntimeBootstrapManager.instance.removeListener(_handleIdentityChanged);
    super.dispose();
  }

  /// Builds the compact profile entry shown above all settings categories.
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final identity = RuntimeBootstrapManager.instance.activeIdentity;
    final profileName = runtimeIdentityDisplayName(identity, l10n);
    final avatarUri = AnimaBotTheme.of(
      context,
    ).themePreferenceSnapshot.customUserAvatarUri;
    final foreground = widget.selected
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSurface;
    final background = widget.selected
        ? colorScheme.primaryContainer
        : colorScheme.surfaceContainerHighest.withValues(alpha: 0.46);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 12),
      child: AnimaBotGlassSurface(
        color: background,
        layer: AnimaBotGlassSurfaceLayer.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: widget.selected
              ? colorScheme.primary.withValues(alpha: 0.28)
              : colorScheme.outlineVariant.withValues(alpha: 0.2),
        ),
        material: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
            child: Row(
              children: <Widget>[
                UserProfileAvatar(storagePath: avatarUri, size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    profileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: foreground,
                      fontWeight: AnimaBotFontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.chevron_right, color: foreground, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Rebuilds the summary after an identity is created or renamed.
  void _handleIdentityChanged() {
    if (mounted) {
      setState(() {});
    }
  }
}

class UserProfileAvatar extends StatelessWidget {
  const UserProfileAvatar({
    super.key,
    required this.storagePath,
    required this.size,
  });

  final String? storagePath;
  final double size;

  /// Builds either the configured user image or an empty profile placeholder.
  @override
  Widget build(BuildContext context) {
    final normalizedPath = storagePath?.trim();
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colorScheme.surfaceContainerHighest,
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: normalizedPath == null || normalizedPath.isEmpty
          ? Icon(
              Icons.person_outline,
              size: size * 0.54,
              color: colorScheme.onSurfaceVariant,
            )
          : ThemeAssetImage(storagePath: normalizedPath, fit: BoxFit.cover),
    );
  }
}

/// Returns the configured identity name or the localized unconfigured label.
String runtimeIdentityDisplayName(
  RuntimeIdentity identity,
  AppLocalizations l10n,
) {
  final name = identity.name.trim();
  return name.isEmpty ? l10n.settingsUserProfileUnnamed : name;
}

// ignore_for_file: file_names

import 'dart:math' as math;

import 'package:animabot/l10n/AppLocalization.dart';
import 'package:animabot_ui/animabot_ui.dart' show AnimaBotFontWeight;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/application/AnimaBotBuildIdentity.dart';
import '../../../../core/update/AppUpdateController.dart';
import '../../../../core/update/AppUpdateModels.dart';
import '../../../common/AnimaBotLogoMark.dart';
import '../../../theme/AnimaBotGlassSurface.dart';
import '../../update/AppUpdateBadge.dart';
import '../../update/AppUpdateDialog.dart';
import '../components/SettingsSatinControls.dart';

final Uri _projectUri = Uri.parse('https://github.com/wuluoy-creator/Anima-Bot');
final Uri _docsUri = Uri.parse('$_projectUri/blob/main/docs/README.md');
final Uri _agreementUri = Uri.parse(
  '$_projectUri/blob/main/docs/privacy-policy-zh.md',
);
final Uri _licenseUri = Uri.parse('$_projectUri/blob/main/LICENSE');

class AboutAnimaBotScreen extends StatelessWidget {
  const AboutAnimaBotScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final updates =
        AppUpdateScope.maybeOf(context) ?? AppUpdateController.instance;
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 1280,
                minHeight: math.max(0.0, constraints.maxHeight - 32),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const _AboutHero(),
                  const SizedBox(height: 10),
                  if (updates.enabled)
                    SatinSectionCard(
                      title: l10n.aboutUpdateSection,
                      icon: Icons.system_update_alt_rounded,
                      children: const <Widget>[_AboutUpdateAction()],
                    ),
                  const _ProjectLinksSection(),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AboutHero extends StatefulWidget {
  const _AboutHero();

  @override
  State<_AboutHero> createState() => _AboutHeroState();
}

class _AboutHeroState extends State<_AboutHero> {
  late final Future<String> _appVersion;

  @override
  void initState() {
    super.initState();
    _appVersion = _readAppVersion();
  }

  Future<String> _readAppVersion() async {
    final packageInfo = await PackageInfo.fromPlatform();
    if (packageInfo.version.trim().isEmpty ||
        packageInfo.buildNumber.trim().isEmpty) {
      throw StateError('Application package version or build number is empty.');
    }
    return '${packageInfo.version}+${packageInfo.buildNumber}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final l10n = context.l10n;
    final radius = BorderRadius.circular(18);

    return AnimaBotGlassSurface(
      color: scheme.surfaceContainerHigh.withValues(
        alpha: isDark ? 0.30 : 0.64,
      ),
      borderRadius: radius,
      border: Border.all(
        color: scheme.onSurface.withValues(alpha: isDark ? 0.085 : 0.09),
        width: 0.9,
      ),
      material: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const <double>[0.0, 0.36, 1.0],
            colors: <Color>[
              Colors.white.withValues(alpha: isDark ? 0.045 : 0.42),
              Colors.transparent,
              scheme.primary.withValues(alpha: isDark ? 0.025 : 0.015),
            ],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Center(child: _LogoMedallion()),
              const SizedBox(height: 12),
              _IdentityVersionRow(appVersionFuture: _appVersion),
              const SizedBox(height: 10),
              _MissionStatementText(description: l10n.aboutAppDescription),
            ],
          ),
        ),
      ),
    );
  }
}

class _LogoMedallion extends StatelessWidget {
  const _LogoMedallion();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: <Color>[
            scheme.primaryContainer.withValues(alpha: isDark ? 0.86 : 0.96),
            Color.alphaBlend(
              scheme.primary.withValues(alpha: isDark ? 0.24 : 0.14),
              isDark ? scheme.surfaceContainerHigh : scheme.surface,
            ),
          ],
        ),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.34)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: scheme.primary.withValues(alpha: isDark ? 0.14 : 0.08),
            blurRadius: 14,
          ),
        ],
      ),
      child: const Center(child: AnimaBotLogoMark(size: 42)),
    );
  }
}

class _IdentityVersionRow extends StatelessWidget {
  const _IdentityVersionRow({required this.appVersionFuture});

  final Future<String> appVersionFuture;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final satin = SettingsSatinPalette.of(theme);
    final l10n = context.l10n;

    return FutureBuilder<String>(
      future: appVersionFuture,
      builder: (context, snapshot) {
        final hasError = snapshot.hasError;
        final versionText = hasError
            ? l10n.aboutReadVersionFailed(snapshot.error.toString())
            : snapshot.connectionState != ConnectionState.done
            ? l10n.aboutReadingVersion
            : l10n.aboutVersion(snapshot.requireData);

        return Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 6,
          children: <Widget>[
            Text(
              animabotAppDisplayName,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: AnimaBotFontWeight.bold,
                letterSpacing: -0.25,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: hasError
                    ? scheme.errorContainer.withValues(alpha: 0.45)
                    : _aboutSurfaceFill(theme, satin, hovered: false),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: hasError
                      ? scheme.error.withValues(alpha: 0.5)
                      : satin.trackBorder,
                  width: 0.8,
                ),
              ),
              child: Text(
                versionText,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: hasError ? scheme.error : scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  fontSize: 11.5,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MissionStatementText extends StatelessWidget {
  const _MissionStatementText({required this.description});

  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Text(
          description,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurface.withValues(alpha: 0.78),
            fontSize: 13.5,
            height: 1.68,
          ),
        ),
      ),
    );
  }
}

/// Presents update discovery and progress using the shared Satin tile language.
class _AboutUpdateAction extends StatelessWidget {
  const _AboutUpdateAction();

  Future<void> _openUpdates(
    BuildContext context,
    AppUpdateController controller,
  ) async {
    if (!controller.visible) await controller.check(force: true);
    if (!context.mounted) return;
    final l10n = context.l10n;
    if (controller.visible) {
      await showAppUpdateDialog(context, controller: controller);
    } else if (controller.error == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.aboutUpToDate)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final controller =
        AppUpdateScope.maybeOf(context) ?? AppUpdateController.instance;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final satin = SettingsSatinPalette.of(theme);
        final isDark = theme.brightness == Brightness.dark;
        final checking = controller.phase == AppUpdatePhase.checking;
        final subtitle = checking
            ? l10n.aboutCheckingUpdates
            : controller.visible
            ? controller.busy
                  ? l10n.aboutUpdatingTo(controller.release!.version)
                  : l10n.appUpdateAvailableVersion(controller.release!.version)
            : controller.error != null
            ? l10n.aboutRetryCheck
            : l10n.aboutCheckHint;

        final highlighted = controller.visible;

        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: checking ? null : () => _openUpdates(context, controller),
            borderRadius: BorderRadius.circular(11),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              decoration: BoxDecoration(
                color: _aboutSurfaceFill(theme, satin, hovered: highlighted),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: highlighted ? satin.primaryBorder : satin.trackBorder,
                  width: 0.85,
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(
                        alpha: isDark ? 0.16 : 0.11,
                      ),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      Icons.system_update_alt_rounded,
                      size: 17,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          l10n.extensionsCheckUpdates,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: controller.error != null
                                ? scheme.error
                                : scheme.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  checking
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: highlighted
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProjectLinksSection extends StatelessWidget {
  const _ProjectLinksSection();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SatinSectionCard(
      title: l10n.aboutProject,
      icon: Icons.hub_outlined,
      margin: EdgeInsets.zero,
      children: <Widget>[
        _MergedSourceLicenseBar(
          sourceTitle: l10n.aboutSource,
          sourceSubtitle: '${_projectUri.host}${_projectUri.path}',
          licenseTitle: l10n.aboutLicenses,
          licenseTag: 'AGPL-3.0',
          onOpenSource: () => _launchExternalUri(context, _projectUri),
          onOpenLicenses: () => _showOpenSourceLicenses(context),
        ),
        const SizedBox(height: 10),
        _SatinExternalTile(
          icon: Icons.menu_book_rounded,
          title: l10n.aboutDocs,
          subtitle: l10n.aboutDocsSubtitle,
          onTap: () => _launchExternalUri(context, _docsUri),
        ),
        const SizedBox(height: 10),
        _SatinExternalTile(
          icon: Icons.description_outlined,
          title: l10n.onboardingAgreementTitle,
          subtitle: l10n.aboutAgreementSubtitle,
          onTap: () => _launchExternalUri(context, _agreementUri),
        ),
        const SizedBox(height: 10),
        Text(
          l10n.aboutModificationNotice,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

Color _aboutSurfaceFill(
  ThemeData theme,
  SettingsSatinPalette satin, {
  required bool hovered,
}) {
  if (hovered) return satin.primaryFill;
  final scheme = theme.colorScheme;
  final isDark = theme.brightness == Brightness.dark;
  return isDark
      ? Color.alphaBlend(
          scheme.onSurface.withValues(alpha: 0.025),
          scheme.surfaceContainer.withValues(alpha: 0.72),
        )
      : satin.secondaryFill;
}

class _SatinExternalTile extends StatefulWidget {
  const _SatinExternalTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  State<_SatinExternalTile> createState() => _SatinExternalTileState();
}

class _SatinExternalTileState extends State<_SatinExternalTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final satin = SettingsSatinPalette.of(theme);
    final isDark = theme.brightness == Brightness.dark;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(11),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 170),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: _aboutSurfaceFill(theme, satin, hovered: _hovered),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: _hovered ? satin.primaryBorder : satin.trackBorder,
                width: 0.85,
              ),
            ),
            padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
            child: Row(
              children: <Widget>[
                AnimatedContainer(
                  duration: const Duration(milliseconds: 170),
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(
                      alpha: _hovered
                          ? (isDark ? 0.24 : 0.16)
                          : (isDark ? 0.15 : 0.10),
                    ),
                    borderRadius: BorderRadius.circular(8.5),
                    border: Border.all(
                      color: scheme.primary.withValues(
                        alpha: _hovered
                            ? (isDark ? 0.34 : 0.24)
                            : (isDark ? 0.18 : 0.14),
                      ),
                      width: 0.75,
                    ),
                  ),
                  child: Center(
                    child: Icon(widget.icon, size: 16, color: scheme.primary),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                AnimatedSlide(
                  duration: const Duration(milliseconds: 170),
                  curve: Curves.easeOutCubic,
                  offset: _hovered ? const Offset(0.12, -0.12) : Offset.zero,
                  child: Icon(
                    Icons.north_east_rounded,
                    size: 15,
                    color: _hovered ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MergedSourceLicenseBar extends StatefulWidget {
  const _MergedSourceLicenseBar({
    required this.sourceTitle,
    required this.sourceSubtitle,
    required this.licenseTitle,
    required this.licenseTag,
    required this.onOpenSource,
    required this.onOpenLicenses,
  });

  final String sourceTitle;
  final String sourceSubtitle;
  final String licenseTitle;
  final String licenseTag;
  final VoidCallback onOpenSource;
  final VoidCallback onOpenLicenses;

  @override
  State<_MergedSourceLicenseBar> createState() =>
      _MergedSourceLicenseBarState();
}

class _MergedSourceLicenseBarState extends State<_MergedSourceLicenseBar> {
  bool _sourceHovered = false;
  bool _licenseHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final satin = SettingsSatinPalette.of(theme);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: _aboutSurfaceFill(theme, satin, hovered: false),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: satin.trackBorder, width: 0.85),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _sourceHovered = true),
              onExit: (_) => setState(() => _sourceHovered = false),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: widget.onOpenSource,
                  borderRadius: BorderRadius.circular(8),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 170),
                    decoration: BoxDecoration(
                      color: _sourceHovered
                          ? satin.primaryFill.withValues(alpha: 0.72)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 7,
                    ),
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(
                              alpha: isDark ? 0.16 : 0.10,
                            ),
                            borderRadius: BorderRadius.circular(7.5),
                            border: Border.all(
                              color: scheme.primary.withValues(
                                alpha: isDark ? 0.20 : 0.14,
                              ),
                              width: 0.75,
                            ),
                          ),
                          child: Center(
                            child: _GitHubGlyph(
                              size: 15,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                widget.sourceTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                widget.sourceSubtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        AnimatedSlide(
                          duration: const Duration(milliseconds: 170),
                          offset: _sourceHovered
                              ? const Offset(0.12, -0.12)
                              : Offset.zero,
                          child: Icon(
                            Icons.north_east_rounded,
                            size: 14.5,
                            color: _sourceHovered
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Container(
            width: 1,
            height: 28,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            color: satin.trackBorder,
          ),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _licenseHovered = true),
            onExit: (_) => setState(() => _licenseHovered = false),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: widget.onOpenLicenses,
                borderRadius: BorderRadius.circular(8),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 170),
                  decoration: BoxDecoration(
                    color: _licenseHovered
                        ? satin.primaryFill
                        : satin.secondaryFill.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _licenseHovered
                          ? satin.primaryBorder
                          : satin.secondaryBorder,
                      width: 0.75,
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.verified_user_outlined,
                        size: 15,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            widget.licenseTitle,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w700,
                              fontSize: 11.5,
                            ),
                          ),
                          Text(
                            widget.licenseTag,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700,
                              fontSize: 10.5,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GitHubGlyph extends StatelessWidget {
  const _GitHubGlyph({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _GitHubGlyphPainter(color)),
    );
  }
}

class _GitHubGlyphPainter extends CustomPainter {
  const _GitHubGlyphPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 24.0;
    canvas.save();
    canvas.scale(s, s);
    final path = Path()
      ..moveTo(12, 1.5)
      ..cubicTo(6.2, 1.5, 1.5, 6.2, 1.5, 12)
      ..cubicTo(1.5, 16.65, 4.52, 20.58, 8.71, 21.98)
      ..cubicTo(9.23, 22.07, 9.42, 21.75, 9.42, 21.48)
      ..lineTo(9.42, 19.72)
      ..cubicTo(6.48, 20.36, 5.86, 18.3, 5.86, 18.3)
      ..cubicTo(5.38, 17.08, 4.69, 16.76, 4.69, 16.76)
      ..cubicTo(3.73, 16.1, 4.76, 16.12, 4.76, 16.12)
      ..cubicTo(5.82, 16.19, 6.38, 17.21, 6.38, 17.21)
      ..cubicTo(7.32, 18.82, 8.85, 18.35, 9.46, 18.08)
      ..cubicTo(9.55, 17.4, 9.83, 16.94, 10.13, 16.68)
      ..cubicTo(7.78, 16.41, 5.31, 15.5, 5.31, 11.45)
      ..cubicTo(5.31, 10.3, 5.72, 9.35, 6.4, 8.61)
      ..cubicTo(6.29, 8.34, 5.93, 7.27, 6.5, 5.82)
      ..cubicTo(6.5, 5.82, 7.39, 5.53, 9.42, 6.9)
      ..cubicTo(10.26, 6.67, 11.17, 6.55, 12.06, 6.55)
      ..cubicTo(12.95, 6.55, 13.86, 6.67, 14.7, 6.9)
      ..cubicTo(16.73, 5.53, 17.61, 5.82, 17.61, 5.82)
      ..cubicTo(18.18, 7.27, 17.82, 8.34, 17.71, 8.61)
      ..cubicTo(18.39, 9.35, 18.8, 10.3, 18.8, 11.45)
      ..cubicTo(18.8, 15.51, 16.33, 16.41, 13.97, 16.67)
      ..cubicTo(14.35, 17, 14.69, 17.65, 14.69, 18.64)
      ..lineTo(14.69, 21.48)
      ..cubicTo(14.69, 21.76, 14.88, 22.08, 15.41, 21.98)
      ..cubicTo(19.59, 20.58, 22.6, 16.65, 22.6, 12)
      ..cubicTo(22.6, 6.2, 17.85, 1.5, 12, 1.5)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GitHubGlyphPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}

class _OpenSourceComponent {
  const _OpenSourceComponent({
    required this.name,
    required this.license,
    required this.description,
  });

  final String name;
  final String license;
  final String description;
}

const List<_OpenSourceComponent> _openSourceComponents = <_OpenSourceComponent>[
  _OpenSourceComponent(
    name: 'Anima-Bot',
    license: 'AGPL-3.0',
    description: 'AI workspace application and runtime.',
  ),
  _OpenSourceComponent(
    name: 'Flutter',
    license: 'BSD-3-Clause',
    description: 'Cross-platform application framework.',
  ),
  _OpenSourceComponent(
    name: 'xterm',
    license: 'MIT',
    description: 'Embedded terminal widget.',
  ),
  _OpenSourceComponent(
    name: 'flutter_math_fork',
    license: 'Apache-2.0',
    description: 'LaTeX and mathematical expression rendering.',
  ),
  _OpenSourceComponent(
    name: 'liquid_glass_widgets',
    license: 'MIT',
    description: 'Glass surface widgets used by the app theme.',
  ),
  _OpenSourceComponent(
    name: 'webview_all',
    license: 'MIT',
    description: 'Cross-platform WebView integration.',
  ),
  _OpenSourceComponent(
    name: 'HarmonyOS Sans SC',
    license: 'HarmonyOS Sans',
    description:
        'Default UI font, used under the HarmonyOS Sans Fonts License Agreement. Copyright 2021 Huawei Device Co., Ltd.',
  ),
];

/// Opens the address externally or copies it when no browser can handle it.
Future<void> _launchExternalUri(BuildContext context, Uri uri) async {
  final l10n = context.l10n;
  try {
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched) {
      throw StateError('Unable to open $uri');
    }
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: uri.toString()));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.aboutLinkCopied(uri.toString()))),
      );
    }
  }
}

/// Opens the bundled component license list.
Future<void> _showOpenSourceLicenses(BuildContext context) {
  final l10n = context.l10n;
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      final scheme = theme.colorScheme;
      final satin = SettingsSatinPalette.of(theme);

      return AlertDialog(
        title: Row(
          children: <Widget>[
            Icon(Icons.verified_user_outlined, size: 20, color: scheme.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(l10n.aboutLicenses)),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: _openSourceComponents.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final component = _openSourceComponents[index];
              return Container(
                decoration: BoxDecoration(
                  color: satin.trackFill,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: satin.trackBorder, width: 0.8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            component.name,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            component.description,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: satin.primaryFill,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: satin.primaryBorder,
                          width: 0.75,
                        ),
                      ),
                      child: Text(
                        component.license,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: satin.primaryLabelColor,
                          fontWeight: AnimaBotFontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => _launchExternalUri(dialogContext, _licenseUri),
            child: Text(l10n.aboutLicenseText),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.close),
          ),
        ],
      );
    },
  );
}

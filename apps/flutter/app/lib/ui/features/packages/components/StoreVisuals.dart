import 'package:animabot/l10n/AppLocalization.dart';
// ignore_for_file: file_names

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:animabot_ui/animabot_ui.dart' show AnimaBotFontWeight;

import '../../../theme/AnimaBotGlassSurface.dart';
import '../../../theme/AnimaBotTheme.dart';
import '../../settings/components/SettingsControlStyles.dart';
import 'ExtensionMotion.dart';

/// Label and icon for each extension catalog kind.
class StoreKind {
  const StoreKind._({required this.id, required this.icon});

  final String id;

  /// Localizes catalog kinds from their stable identity.
  String get label => switch (id) {
    'toolpkg' => AppLocalizationContext.current.settingsToolsPlugins,
    'script' => AppLocalizationContext.current.uiStoreVisualsLabel,
    'skill' => AppLocalizationContext.current.attachmentPackageKindSkill,
    'mcp' => 'MCP',
    'a2a' => 'A2A',
    _ => throw StateError('Unsupported extension kind: $id'),
  };
  final IconData icon;

  static const StoreKind toolpkg = StoreKind._(
    id: 'toolpkg',
    icon: Icons.extension_rounded,
  );
  static const StoreKind script = StoreKind._(
    id: 'script',
    icon: Icons.code_rounded,
  );
  static const StoreKind skill = StoreKind._(
    id: 'skill',
    icon: Icons.auto_awesome_rounded,
  );
  static const StoreKind mcp = StoreKind._(
    id: 'mcp',
    icon: Icons.cable_rounded,
  );

  static const StoreKind a2a = StoreKind._(id: 'a2a', icon: Icons.hub_outlined);

  static const List<StoreKind> values = <StoreKind>[
    toolpkg,
    script,
    skill,
    mcp,
    a2a,
  ];

  static StoreKind of(String kind) => switch (kind) {
    'toolpkg' => toolpkg,
    'script' => script,
    'skill' => skill,
    'mcp' => mcp,
    'a2a' => a2a,
    _ => throw StateError('Unsupported extension kind: $kind'),
  };
}

/// How much larger store text renders than its design size, never below 1.
///
/// Fixed-height shelves and grid rows multiply by this so the theme font scale
/// and the system text scale cannot push their text out of bounds.
double storeTextScale(BuildContext context) {
  final fontScale = AnimaBotTheme.of(context).themePreferenceSnapshot.fontScale;
  return math.max(1.0, fontScale * MediaQuery.textScalerOf(context).scale(1));
}

/// Corner radius of cards, matching the settings cards.
const BorderRadius storeCardRadius = BorderRadius.all(Radius.circular(12));

/// Card fill used by the settings cards.
Color storeCardColor(ColorScheme colorScheme) =>
    colorScheme.surfaceContainerHighest.withValues(alpha: 0.36);

/// Hairline around cards.
Color storeCardBorderColor(ColorScheme colorScheme) =>
    colorScheme.outlineVariant.withValues(alpha: 0.18);

String storeScopeLabel(String scope) => switch (scope) {
  'device' => AppLocalizationContext.current.settingsUsageDeviceScopeLocal,
  'space' => AppLocalizationContext.current.settingsCategoryAccessLinksTitle,
  'localOnly' => AppLocalizationContext.current.uiStoreVisualsMessage,
  _ => throw StateError('Unknown extension scope: $scope'),
};

IconData storeScopeIcon(String scope) => switch (scope) {
  'device' => Icons.my_location_rounded,
  'space' => Icons.hub_outlined,
  'localOnly' => Icons.terminal_rounded,
  _ => throw StateError('Unknown extension scope: $scope'),
};

String storeSourceLabel(String source) => switch (source) {
  'builtin' => AppLocalizationContext.current.uiStoreVisualsMessage2,
  'bundled' => AppLocalizationContext.current.uiStoreVisualsMessage3,
  'manual' || 'market' => AppLocalizationContext.current.uiStoreVisualsMessage5,
  _ => throw StateError('Unknown extension source: $source'),
};

/// Settings-style card that lifts on hover, sinks on press and can flash
/// after a live change.
///
/// The glass surface itself only moves and scales; it never fades, because
/// fading a backdrop blur makes the blur drop out.
class StorePressable extends StatefulWidget {
  const StorePressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTapUp,
    this.padding = EdgeInsets.zero,
    this.borderRadius = storeCardRadius,
    this.color,
    this.highlight = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final GestureTapUpCallback? onSecondaryTapUp;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;
  final Color? color;

  /// Tints the card while it shows a change that just arrived.
  final bool highlight;

  @override
  State<StorePressable> createState() => _StorePressableState();
}

class _StorePressableState extends State<StorePressable> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final motion = ExtensionMotion.of(context);
    final dark = theme.brightness == Brightness.dark;
    final interactive = widget.onTap != null;
    final fill = widget.color ?? storeCardColor(colorScheme);
    return AnimatedScale(
      scale: _pressed ? 0.98 : 1,
      duration: motion.fast,
      curve: ExtensionMotion.enter,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: _hovered && interactive ? 1 : 0),
        duration: motion.fast,
        curve: ExtensionMotion.enter,
        builder: (context, lift, child) => TweenAnimationBuilder<double>(
          tween: Tween<double>(end: widget.highlight ? 1 : 0),
          duration: widget.highlight ? motion.standard : motion.emphasized * 3,
          curve: ExtensionMotion.enter,
          child: child,
          builder: (context, glow, child) => Transform.translate(
            offset: Offset(0, -2 * lift),
            child: AnimaBotGlassSurface(
              color: Color.alphaBlend(
                colorScheme.primary.withValues(alpha: 0.10 * glow),
                fill,
              ),
              layer: AnimaBotGlassSurfaceLayer.card,
              borderRadius: widget.borderRadius,
              border: Border.all(
                color: Color.lerp(
                  Color.lerp(
                    storeCardBorderColor(colorScheme),
                    colorScheme.outline.withValues(alpha: 0.42),
                    lift,
                  ),
                  colorScheme.primary.withValues(alpha: 0.6),
                  glow,
                )!,
              ),
              shadows: <BoxShadow>[
                if (lift > 0)
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: (dark ? 0.32 : 0.08) * lift,
                    ),
                    blurRadius: 16,
                    offset: Offset(0, 6 * lift),
                  ),
              ],
              material: true,
              enableBackdropFilter: false,
              child: child!,
            ),
          ),
        ),
        child: InkWell(
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onSecondaryTapUp: widget.onSecondaryTapUp,
          onHover: interactive
              ? (value) => setState(() => _hovered = value)
              : null,
          onHighlightChanged: interactive
              ? (value) => setState(() => _pressed = value)
              : null,
          borderRadius: widget.borderRadius,
          child: Padding(padding: widget.padding, child: widget.child),
        ),
      ),
    );
  }
}

/// Action pill that morphs between its label, progress and done state.
class StoreGetButton extends StatelessWidget {
  const StoreGetButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.done = false,
    this.doneLabel,
    this.compact = false,
    this.prominent = false,
    this.large = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;
  final bool done;
  final String? doneLabel;
  final bool compact;
  final bool prominent;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final motion = ExtensionMotion.of(context);
    final (background, foreground) = done
        ? (colorScheme.surfaceContainerHighest, colorScheme.onSurfaceVariant)
        : prominent
        ? (colorScheme.primary, colorScheme.onPrimary)
        : (colorScheme.secondaryContainer, colorScheme.onSecondaryContainer);
    final glyphSize = large ? 18.0 : 16.0;
    final Widget content;
    if (busy) {
      content = SizedBox.square(
        key: const ValueKey<String>('busy'),
        dimension: glyphSize,
        child: CircularProgressIndicator(strokeWidth: 2, color: foreground),
      );
    } else if (done) {
      content = Row(
        key: ValueKey<String>('done:$doneLabel'),
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.check_rounded, size: glyphSize, color: foreground),
          const SizedBox(width: 6),
          if (compact)
            Flexible(
              child: Tooltip(
                message: doneLabel ?? context.l10n.localModelsFilterInstalled,
                child: Text(
                  doneLabel ?? context.l10n.localModelsFilterInstalled,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
          else
            Text((doneLabel ?? context.l10n.localModelsFilterInstalled)),
        ],
      );
    } else {
      content = Row(
        key: ValueKey<String>('label:$label'),
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: glyphSize, color: foreground),
            const SizedBox(width: 6),
          ],
          if (compact)
            Flexible(
              child: Tooltip(
                message: label,
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
          else
            Text(label),
        ],
      );
    }
    final enabled = onPressed != null && !busy && !done;
    return AnimatedContainer(
      duration: motion.standard,
      curve: ExtensionMotion.enter,
      height: large ? 38 : 32,
      constraints: BoxConstraints(minWidth: large ? 104 : 68),
      decoration: ShapeDecoration(
        color: onPressed == null && !busy && !done
            ? background.withValues(alpha: 0.5)
            : background,
        shape: const StadiumBorder(),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: enabled ? onPressed : null,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: large ? 18 : 14),
            child: DefaultTextStyle.merge(
              style: textTheme.labelLarge?.copyWith(
                color: foreground,
                fontWeight: AnimaBotFontWeight.bold,
              ),
              child: Center(
                widthFactor: 1,
                child: AnimatedSize(
                  duration: motion.standard,
                  curve: ExtensionMotion.enter,
                  child: AnimatedSwitcher(
                    duration: motion.standard,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween<double>(
                          begin: 0.8,
                          end: 1,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: content,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Section title in the settings style, with an optional count and action.
class StoreSectionHeader extends StatelessWidget {
  const StoreSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.count,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final int? count;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final subtitle = this.subtitle;
    final icon = this.icon;
    final count = this.count;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 20, color: colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text.rich(
                  TextSpan(
                    text: title,
                    children: <InlineSpan>[
                      if (count != null)
                        TextSpan(
                          text: '  $count',
                          style: TextStyle(
                            color: colorScheme.onSurfaceVariant,
                            fontWeight: AnimaBotFontWeight.medium,
                          ),
                        ),
                    ],
                  ),
                  style: SettingsControlStyles.sectionTitleTextStyle(context),
                ),
                if (subtitle != null && subtitle.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Rise-in entrance played once; [animate] false shows the child at rest.
///
/// It slides and scales but never fades, so glass cards keep their blur.
class StoreEntrance extends StatefulWidget {
  const StoreEntrance({
    super.key,
    required this.child,
    this.index = 0,
    this.animate = true,
  });

  final Widget child;
  final int index;
  final bool animate;

  @override
  State<StoreEntrance> createState() => _StoreEntranceState();
}

class _StoreEntranceState extends State<StoreEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
    value: widget.animate ? 0 : 1,
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _controller,
    curve: ExtensionMotion.enter,
  );
  Timer? _delay;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.animate || _controller.value > 0 || _delay != null) {
      return;
    }
    final motion = ExtensionMotion.of(context);
    if (motion.reduced) {
      _controller.value = 1;
      return;
    }
    _delay = Timer(motion.stagger(widget.index), () {
      if (mounted) {
        _controller.forward();
      }
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) {
        final value = _curve.value;
        if (value >= 1) {
          return child!;
        }
        return Transform.translate(
          offset: Offset(0, (1 - value) * 10),
          child: Transform.scale(scale: 0.98 + 0.02 * value, child: child),
        );
      },
    );
  }
}

/// Sweeping highlight painted over skeleton placeholders.
class StoreShimmer extends StatefulWidget {
  const StoreShimmer({super.key, required this.child});

  final Widget child;

  @override
  State<StoreShimmer> createState() => _StoreShimmerState();
}

class _StoreShimmerState extends State<StoreShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ExtensionMotion.of(context).ambient) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final base = colorScheme.surfaceContainerHighest;
    final highlight = Color.lerp(base, colorScheme.onSurface, 0.08)!;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (bounds) => LinearGradient(
          colors: <Color>[base, highlight, base],
          stops: const <double>[0.35, 0.5, 0.65],
          transform: _ShimmerSlide(_controller.value * 2 - 1),
        ).createShader(bounds),
        child: child,
      ),
    );
  }
}

class _ShimmerSlide extends GradientTransform {
  const _ShimmerSlide(this.percent);

  final double percent;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    return Matrix4.translationValues(bounds.width * percent, 0, 0);
  }
}

/// Placeholder block shown inside [StoreShimmer].
class StoreSkeletonBox extends StatelessWidget {
  const StoreSkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = 6,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// Small label used for kind, version and status badges.
class StoreBadge extends StatelessWidget {
  const StoreBadge({
    super.key,
    required this.label,
    this.icon,
    this.color,
    this.foreground,
  });

  final String label;
  final IconData? icon;
  final Color? color;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final fg = foreground ?? colorScheme.onSurfaceVariant;
    return DecoratedBox(
      decoration: BoxDecoration(
        color:
            color ?? colorScheme.surfaceContainerHighest.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: 13, color: fg),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: fg,
                fontWeight: AnimaBotFontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Centers page content and caps its width on wide windows.
class StoreContentWidth extends StatelessWidget {
  const StoreContentWidth({
    super.key,
    required this.child,
    this.maxWidth = 1120,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// Horizontal padding that keeps sliver content inside [maxWidth] and centered.
EdgeInsets storeSliverPadding(
  double crossAxisExtent, {
  double maxWidth = 1120,
  double gutter = 24,
  double top = 0,
  double bottom = 0,
}) {
  final side = math.max(gutter, (crossAxisExtent - maxWidth) / 2);
  return EdgeInsets.fromLTRB(side, top, side, bottom);
}

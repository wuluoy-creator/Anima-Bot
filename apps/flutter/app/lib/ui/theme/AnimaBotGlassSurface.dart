// ignore_for_file: file_names

import 'package:flutter/material.dart';
import 'package:animabot_ui/animabot_ui.dart';

import 'AnimaBotTheme.dart';

typedef AnimaBotGlassSurfaceLayer = ThemeGlassSurfaceLayer;

class AnimaBotGlassSurface extends StatelessWidget {
  const AnimaBotGlassSurface({
    super.key,
    required this.child,
    required this.color,
    this.borderRadius = BorderRadius.zero,
    this.border,
    this.shadows = const <BoxShadow>[],
    this.layer = AnimaBotGlassSurfaceLayer.card,
    this.region,
    this.transparentAlpha,
    this.material = false,
    this.enableBackdropFilter = true,
    this.clip = true,
  });

  final Widget child;
  final Color color;
  final BorderRadius borderRadius;
  final BoxBorder? border;
  final List<BoxShadow> shadows;
  final AnimaBotGlassSurfaceLayer layer;
  final ThemeSurfaceRegion? region;
  final double? transparentAlpha;
  final bool material;

  /// Keeps translucent styling without paying for a per-surface blur pass.
  final bool enableBackdropFilter;
  final bool clip;

  /// Resolves the independently configured material for this surface region.
  @override
  Widget build(BuildContext context) {
    final snapshot = AnimaBotTheme.of(context).themePreferenceSnapshot;
    final surfaceRegion =
        region ??
        switch (layer) {
          AnimaBotGlassSurfaceLayer.panel => ThemeSurfaceRegion.panel,
          AnimaBotGlassSurfaceLayer.card => ThemeSurfaceRegion.card,
          AnimaBotGlassSurfaceLayer.control => ThemeSurfaceRegion.control,
        };
    return ThemeGlassSurface(
      surfaceStyle: snapshot.surfaceStyleFor(surfaceRegion),
      color: color,
      borderRadius: borderRadius,
      border: border,
      shadows: shadows,
      layer: layer,
      transparentAlpha: transparentAlpha,
      material: material,
      enableBackdropFilter: enableBackdropFilter,
      clip: clip,
      child: child,
    );
  }
}

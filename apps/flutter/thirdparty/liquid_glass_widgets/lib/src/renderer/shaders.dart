// ignore_for_file: public_member_api_docs

import 'package:meta/meta.dart';

import '_env_io.dart';

final String _shadersRoot =
    isTestEnvironment ? '' : 'packages/liquid_glass_widgets/';

@internal
abstract class ShaderKeys {
  const ShaderKeys._();

  static final blendedGeometry =
      '${_shadersRoot}shaders/liquid_glass_geometry_blended.frag';

  static final liquidGlassRender =
      '${_shadersRoot}shaders/liquid_glass_final_render.frag';
}

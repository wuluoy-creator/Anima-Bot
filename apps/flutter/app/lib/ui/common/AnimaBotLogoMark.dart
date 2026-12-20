// ignore_for_file: file_names

import 'package:flutter/material.dart';

class AnimaBotLogoMark extends StatelessWidget {
  const AnimaBotLogoMark({
    super.key,
    this.size = 32,
    this.contentScale = 0.88,
  });

  static const image = AssetImage('assets/images/anima_bot_mark.png');

  final double size;
  final double contentScale;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: Image(
          image: image,
          width: size * contentScale,
          height: size * contentScale,
          filterQuality: FilterQuality.high,
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}

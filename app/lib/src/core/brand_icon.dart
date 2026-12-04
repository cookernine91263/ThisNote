import 'package:flutter/material.dart';

class BrandIcon extends StatelessWidget {
  const BrandIcon({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Image.asset(
      dark ? 'assets/brand/icon_dark_256.png' : 'assets/brand/icon_256.png',
      width: size,
      height: size,
      gaplessPlayback: true,
      excludeFromSemantics: true,
    );
  }
}

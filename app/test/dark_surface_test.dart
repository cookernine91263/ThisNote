import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:this_note/src/core/theme.dart';

void main() {
  test('深色模式下提示是深色底浅色字，不再是一块浅色标签', () {
    final theme = AppTheme.build(Brightness.dark, 1.0);
    final c = theme.extension<AppPalette>()!;
    final decoration = theme.tooltipTheme.decoration! as BoxDecoration;
    expect(decoration.color, c.inverseSurface);
    expect(
      decoration.color!.computeLuminance(),
      lessThan(0.2),
      reason: '深色主题里提示底色必须是深色',
    );
    expect(theme.tooltipTheme.textStyle!.color, c.onInverseSurface);
    expect(theme.tooltipTheme.textStyle!.color!.computeLuminance(), greaterThan(0.5));
  });

  test('浅色模式下提示仍是墨底纸字', () {
    final theme = AppTheme.build(Brightness.light, 1.0);
    final c = theme.extension<AppPalette>()!;
    final decoration = theme.tooltipTheme.decoration! as BoxDecoration;
    expect(decoration.color, c.ink);
    expect(theme.tooltipTheme.textStyle!.color, c.paper);
  });
}

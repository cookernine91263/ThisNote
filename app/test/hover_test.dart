import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:this_note/src/core/ui.dart';

void main() {
  testWidgets('悬停状态跟着指针立刻翻转，不等动画过半', (tester) async {
    final hovered = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: HoverBuilder(
            builder: (context, isHovered, t) {
              hovered.add(isHovered);
              return const SizedBox(width: 120, height: 120);
            },
          ),
        ),
      ),
    );

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: const Offset(5, 5));
    await tester.pump();
    expect(hovered.last, isFalse);

    // 移入：最多两帧就该是悬停态。
    await gesture.moveTo(tester.getCenter(find.byType(SizedBox)));
    for (var i = 0; i < 2; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(hovered.last, isTrue, reason: '移入后立刻进入悬停态');

    // 移开：同样立刻退出。旧实现要等动画过半（80ms）才翻转，
    // 于是被离开的按钮和刚移入的按钮会在同一时刻一起跳变。
    await gesture.moveTo(const Offset(400, 400));
    for (var i = 0; i < 2; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(hovered.last, isFalse, reason: '移开后立刻退出悬停态');
  });
}

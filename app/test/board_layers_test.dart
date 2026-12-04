import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:this_note/src/app.dart';
import 'package:this_note/src/data/repository.dart';
import 'package:this_note/src/features/board/board_page.dart';
import 'package:this_note/src/state/app_state.dart';

/// 白板的层级是硬规则：连线压在卡片下面，墨迹与草稿连线浮在卡片上面。
/// 渲染顺序 = Stack 里的先后顺序，所以直接按树序断言。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const windowChannel = MethodChannel('window_manager');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, (call) async {
      if (call.method == 'isMaximized') return false;
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, null);
  });

  testWidgets('白板分层：连线 < 卡片 < 墨迹，且墨迹层不拦截手势', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final temp = Directory.systemTemp.createTempSync('thisnote-layers-');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });

    late AppState state;
    await tester.runAsync(() async {
      state = AppState(store: NoteStore(rootOverride: temp.path));
      await state.init();
      await state.updateSettings((s) => s.onboardingDone = true);
      state.setView('board');
    });

    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: state, child: const ThisNoteApp()),
    );
    await tester.pump(const Duration(milliseconds: 600));

    final order = <Element>[];
    void walk(Element element) {
      order.add(element);
      element.visitChildren(walk);
    }

    walk(tester.element(find.byType(BoardPage)));

    int indexOfKey(String key) =>
        order.indexWhere((e) => e.widget.key == ValueKey(key));

    final links = indexOfKey('board-links-layer');
    final cards = indexOfKey('board-cards-layer');
    final ink = indexOfKey('board-ink-layer');

    expect(links, greaterThanOrEqualTo(0), reason: '连线层存在');
    expect(cards, greaterThanOrEqualTo(0), reason: '卡片层存在');
    expect(ink, greaterThanOrEqualTo(0), reason: '墨迹层存在');
    expect(links, lessThan(cards), reason: '连线必须画在卡片下面');
    expect(cards, lessThan(ink), reason: '墨迹必须画在卡片上面');

    // 墨迹层浮在卡片上，但不能把卡片的拖动和点击吃掉。
    final ignoring = tester.widget<IgnorePointer>(
      find.descendant(
        of: find.byKey(const ValueKey('board-ink-layer')),
        matching: find.byType(IgnorePointer),
      ),
    );
    expect(ignoring.ignoring, isTrue);

    state.dispose();
  });
}

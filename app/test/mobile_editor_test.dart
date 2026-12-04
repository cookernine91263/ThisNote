import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:this_note/src/core/theme.dart';
import 'package:this_note/src/data/repository.dart';
import 'package:this_note/src/features/editor/editor_page.dart';
import 'package:this_note/src/features/editor/ink_palette.dart';
import 'package:this_note/src/state/app_state.dart';

/// 手机窄屏上的编辑器：不能再出现 release 里的灰色错误块。
/// 曾经 mobile 分支 decoration 为 null 却仍要求 clip，安卓上直接断言失败。
void main() {
  testWidgets('mobile editor renders at 360dp without a gray error box',
      (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    final temp = Directory.systemTemp.createTempSync('thisnote-mobile-');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });

    late AppState state;
    await tester.runAsync(() async {
      state = AppState(store: NoteStore(rootOverride: temp.path));
      await state.init();
      await state.openNote('seed-welcome', autofocus: false);
    });

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: MaterialApp(
          theme: AppTheme.build(Brightness.dark, 1.0),
          home: EditorPage(mobile: true, onBack: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'editor build');

    expect(find.byTooltip('加粗 · Ctrl B'), findsOneWidget);
    await tester.tap(find.byTooltip('更多格式'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('手写批注'),
      150,
      scrollable: find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Scrollable),
      ).first,
    );
    expect(find.text('手写批注').hitTestable(), findsOneWidget);
    Navigator.of(tester.element(find.text('手写批注'))).pop();
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(1600, 720);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'landscape editor');
    expect(find.byTooltip('更多格式'), findsOneWidget);
    tester.view.physicalSize = const Size(720, 1600);
    await tester.pumpAndSettle();

    state.session!.toggleInkMode(true);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'ink palette at 360dp');
    expect(find.byType(InkPalette), findsOneWidget);
    state.session!.toggleInkMode(false);
    await tester.pumpAndSettle();

    await tester.runAsync(() => state.trashNote('seed-welcome'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'after trash');

    state.dispose();
  });
}

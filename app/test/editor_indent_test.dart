import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:this_note/src/core/theme.dart';
import 'package:this_note/src/data/repository.dart';
import 'package:this_note/src/features/editor/editor_page.dart';
import 'package:this_note/src/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Tab 增加缩进，Shift + Tab 减少缩进', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    late Directory temp;
    late AppState state;
    await tester.runAsync(() async {
      temp = Directory.systemTemp.createTempSync('thisnote_indent_');
      state = AppState(store: NoteStore(rootOverride: temp.path));
      await state.init();
      for (final note in state.notes.toList()) {
        await state.purgeNote(note.id);
      }
      await state.createNote(title: '缩进测试');
      state.session!.controller.replaceText(
        0,
        0,
        '第一段\n第二段\n',
        const TextSelection.collapsed(offset: 2),
      );
      await state.session!.flush();
    });
    addTearDown(() {
      state.dispose();
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: AppTheme.build(Brightness.light, 1.0, accent: 'vermilion'),
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const Scaffold(
            body: SizedBox(width: 1000, height: 700, child: EditorPage()),
          ),
        ),
      ),
    );
    await tester.pump();

    state.session!.editorFocus.requestFocus();
    await tester.pump();

    // 块级属性挂在行尾换行符上，取光标所在行所属 Block 的样式最直接。
    int? indentAt(int offset) =>
        state.session!.controller.document
                .queryChild(offset)
                .node
                ?.parent
                ?.style
                .attributes[Attribute.indent.key]
                ?.value
            as int?;

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(indentAt(2), 1);
    expect(indentAt(6), isNull);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(indentAt(2), isNull);
  });
}

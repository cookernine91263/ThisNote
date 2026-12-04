import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';

/// 长文编辑器为了性能会缓存未改动的段落 widget。
/// 这组测试确保缓存不会把旧文字留在屏幕上。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget harness(QuillController controller) => MaterialApp(
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Scaffold(
      body: SizedBox(
        width: 900,
        height: 700,
        child: QuillEditor.basic(
          controller: controller,
          config: const QuillEditorConfig(scrollable: true, expands: true),
        ),
      ),
    ),
  );

  String rendered(WidgetTester tester) {
    final buffer = StringBuffer();
    for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
      buffer.write(rich.text.toPlainText());
    }
    return buffer.toString();
  }

  testWidgets('插入、删除与换行后屏幕上的文字会更新', (tester) async {
    final controller = QuillController(
      document: Document.fromJson([
        {'insert': '第一段文字\n第二段文字\n'},
      ]),
      selection: const TextSelection.collapsed(offset: 0),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(harness(controller));
    await tester.pumpAndSettle();
    expect(rendered(tester), contains('第一段文字'));

    // 在开头插入，后续段落也会被复用；它们的位置变了但内容没变。
    controller.replaceText(
      0,
      0,
      '新的开头',
      const TextSelection.collapsed(offset: 4),
    );
    await tester.pump();
    expect(rendered(tester), contains('新的开头第一段文字'));

    // 删除中间一段的一部分。
    final text = controller.document.toPlainText();
    final at = text.indexOf('第二段');
    controller.replaceText(
      at,
      3,
      '改过',
      TextSelection.collapsed(offset: at + 2),
    );
    await tester.pump();
    expect(rendered(tester), contains('改过文字'));
    expect(rendered(tester), isNot(contains('第二段文字')));

    // 拆行后再合并，缓存的段落对象会变化，不能留下旧行。
    controller.replaceText(
      3,
      0,
      '\n',
      const TextSelection.collapsed(offset: 4),
    );
    await tester.pump();
    controller.replaceText(3, 1, '', const TextSelection.collapsed(offset: 3));
    await tester.pump();
    expect(rendered(tester), contains('新的开头第一段文字'));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('加粗等行内格式会重新渲染对应段落', (tester) async {
    final controller = QuillController(
      document: Document.fromJson([
        {'insert': '普通文字\n第二行\n'},
      ]),
      selection: const TextSelection(baseOffset: 0, extentOffset: 4),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(harness(controller));
    await tester.pumpAndSettle();
    controller.formatSelection(Attribute.bold);
    await tester.pump();

    var bold = false;
    for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
      rich.text.visitChildren((span) {
        if (span is TextSpan && span.text == '普通文字') {
          if (span.style?.fontWeight == FontWeight.bold) bold = true;
        }
        return true;
      });
    }
    expect(bold, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:this_note/src/data/models.dart';
import 'package:this_note/src/features/editor/ink_overlay.dart';
import 'package:this_note/src/features/editor/note_image.dart';
import 'package:this_note/src/ink/ink_controller.dart';
import 'package:this_note/src/ink/ink_engine.dart';
import 'package:this_note/src/ink/ink_models.dart';

InkStroke _stroke(int anchor, {int points = 3}) => InkStroke(
  anchor: anchor,
  color: 0xFF211E19,
  brush: InkBrush.pen,
  points: [for (var i = 0; i < points; i++) InkPoint(0.1 * i, 0.2, 0.05)],
);

void main() {
  test('墨迹能完整序列化再读回来', () {
    final stroke = InkStroke(
      anchor: 42,
      color: 0xFFA84637,
      brush: InkBrush.marker,
      points: const [InkPoint(1.23456, 0.5, 0.1234), InkPoint(2, 0.7, 0.2)],
    );
    final restored = InkStroke.fromJson(stroke.toJson())!;
    expect(restored.anchor, 42);
    expect(restored.color, 0xFFA84637);
    expect(restored.brush, InkBrush.marker);
    expect(restored.points.length, 2);
    expect(restored.points.first.x, closeTo(1.2346, 0.00001));
    expect(restored.points.last.w, closeTo(0.2, 0.00001));
  });

  test('正文增删时墨迹落点跟着挪', () {
    final controller = InkController(
      strokes: [_stroke(2), _stroke(5), _stroke(12)],
    );
    controller.shiftAnchors(4, 0, 3);
    expect(controller.strokes.map((s) => s.anchor), [2, 8, 15]);

    controller.shiftAnchors(0, 0, 1);
    expect(controller.strokes.map((s) => s.anchor), [3, 9, 16]);

    // 删除 [9, 11)：落在里面的墨迹回到删除点。
    controller.shiftAnchors(9, 2, 0);
    expect(controller.strokes.map((s) => s.anchor), [3, 9, 14]);
  });

  test('橡皮把一笔擦成两段，撤销能还原', () {
    final controller = InkController(
      strokes: [
        InkStroke(
          anchor: 0,
          color: 0xFF211E19,
          brush: InkBrush.pen,
          points: [for (var i = 0; i < 11; i++) InkPoint(i / 100, 0.2, 0.05)],
        ),
      ],
    );
    const frame = InkFrame(Offset.zero, 1000, 100);
    final stroke = controller.strokes.first;

    controller.beginErase();
    final segments = splitInkPointsAt(stroke, frame, const Offset(30, 20), 5);
    expect(segments, isNotNull);
    expect(segments!.length, 2);
    expect(segments.first.length, 3);
    expect(segments.last.length, 7);
    controller.replaceStrokeAt(0, segments);
    controller.commitErase();

    expect(controller.strokes.length, 2);
    expect(controller.canUndo, isTrue);
    controller.undo();
    expect(controller.strokes.length, 1);
    expect(controller.strokes.first.points.length, 11);
  });

  test('笔记存档带上墨迹', () {
    final note = Note(
      id: 'ink-note',
      title: '页边',
      delta: [
        {'insert': '写一点东西'},
        {'insert': '\n'},
      ],
      text: '写一点东西\n',
      kind: NoteKind.note,
      createdAt: DateTime(2026, 12, 4),
      updatedAt: DateTime(2026, 12, 4),
      day: '2026-12-04',
      ink: [_stroke(0)],
    );
    final restored = Note.fromJson(note.toJson());
    expect(restored.ink.length, 1);
    expect(restored.ink.first.anchor, 0);
    expect(restored.ink.first.brush, InkBrush.pen);
  });

  testWidgets('长图卡片把墨迹画进 PNG', (tester) async {
    final note = Note(
      id: 'ink-png',
      title: '在文章上画圈',
      delta: [
        {'insert': '这一行有一段被圈出来的话。'},
        {'insert': '\n'},
      ],
      text: '这一行有一段被圈出来的话。\n',
      kind: NoteKind.note,
      createdAt: DateTime(2026, 12, 4),
      updatedAt: DateTime(2026, 12, 4),
      day: '2026-12-04',
      ink: [
        InkStroke(
          anchor: 2,
          color: 0xFFA84637,
          brush: InkBrush.pen,
          points: const [
            InkPoint(0.02, 0.8, 0.09),
            InkPoint(0.10, 0.9, 0.09),
            InkPoint(0.20, 0.8, 0.09),
          ],
        ),
      ],
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: key,
              child: NoteImageCard(
                note: note,
                theme: NoteImageTheme.paper,
                width: 520,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final result = await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data;
    });
    expect(result, isNotNull);
    expect(result!.lengthInBytes, greaterThan(8000));
  });

  testWidgets('在正文上画一笔会锚到落笔那一行', (tester) async {
    final controller = QuillController.basic();
    controller.document = Document()..insert(0, '第一行写点字\n第二行也写点字\n');
    final editorKey = GlobalKey<EditorState>();
    final focus = FocusNode();
    final scroll = ScrollController();
    final ink = InkController();
    addTearDown(() {
      focus.dispose();
      scroll.dispose();
      ink.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: QuillEditor.basic(
                  controller: controller,
                  focusNode: focus,
                  scrollController: scroll,
                  config: QuillEditorConfig(
                    editorKey: editorKey,
                    padding: const EdgeInsets.all(16),
                    scrollable: true,
                    expands: true,
                  ),
                ),
              ),
              Positioned.fill(
                child: InkOverlay(
                  ink: ink,
                  controller: controller,
                  editorKey: editorKey,
                  scrollController: scroll,
                  enabled: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final editorTopLeft = tester.getTopLeft(find.byType(QuillEditor));
    final gesture = await tester.startGesture(
      editorTopLeft + const Offset(60, 60),
    );
    await gesture.moveBy(const Offset(50, 8));
    await tester.pump();
    await gesture.moveBy(const Offset(50, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(ink.strokes.length, 1);
    final stroke = ink.strokes.first;
    expect(stroke.points.length, greaterThanOrEqualTo(2));
    expect(stroke.anchor, greaterThanOrEqualTo(0));
    expect(stroke.anchor, lessThan(controller.document.length));
    expect(ink.canUndo, isTrue);

    // 落点应该正好还原到手指按下的位置。
    final render = editorKey.currentState!.renderEditor;
    final caret = render.getLocalRectForCaret(
      TextPosition(offset: stroke.anchor),
    );
    final origin = render.localToGlobal(caret.topLeft);
    final height = caret.height > 0.5 ? caret.height : 20.0;
    final restored =
        origin +
        Offset(
          stroke.points.first.x * render.size.width,
          stroke.points.first.y * height,
        );
    expect(restored.dx, closeTo(60, 2));
    expect(restored.dy, closeTo(60, 2));
  });
}

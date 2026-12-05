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
      frame: const InkFrame(Offset(18, 96), 480, 26),
      points: const [InkPoint(1.23456, 0.5, 0.1234), InkPoint(2, 0.7, 0.2)],
    );
    final restored = InkStroke.fromJson(stroke.toJson())!;
    expect(restored.anchor, 42);
    expect(restored.color, 0xFFA84637);
    expect(restored.brush, InkBrush.marker);
    expect(restored.points.length, 2);
    expect(restored.points.first.x, closeTo(1.2346, 0.00001));
    expect(restored.points.last.w, closeTo(0.2, 0.00001));
    expect(restored.frame!.origin, const Offset(18, 96));
    expect(restored.frame!.width, 480);
    expect(restored.frame!.height, 26);
  });

  test('旧存档没有版面坐标，首次打开时冻结到当前位置', () {
    final controller = InkController(strokes: [_stroke(2)]);
    expect(controller.strokes.first.frame, isNull);

    final changed = controller.freezeFrames(
      (_) => const InkFrame(Offset(20, 30), 480, 22),
    );
    expect(changed, isTrue);
    final frozen = controller.strokes.first.frame;
    expect(frozen!.origin, const Offset(20, 30));

    // 之后正文增删只挪导出用的字符锚点，版面坐标不再变化。
    controller.shiftAnchors(0, 0, 5);
    expect(controller.strokes.first.anchor, 7);
    expect(controller.strokes.first.frame, same(frozen));

    // 已经冻结的墨迹不会被第二次冻结覆盖。
    expect(
      controller.freezeFrames((_) => const InkFrame(Offset(99, 99), 1, 1)),
      isFalse,
    );
    expect(controller.strokes.first.frame, same(frozen));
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

  testWidgets('在正文前插入文字不会推动已经画好的墨迹', (tester) async {
    final controller = QuillController.basic();
    controller.document = Document()..insert(0, '第一行写点字\n第二行也写点字\n');
    final editorKey = GlobalKey<EditorState>();
    final focus = FocusNode();
    final scroll = ScrollController();
    final ink = InkController();
    final boundaryKey = GlobalKey();
    addTearDown(() {
      focus.dispose();
      scroll.dispose();
      ink.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 520,
              height: 360,
              child: RepaintBoundary(
                key: boundaryKey,
                child: Stack(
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
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 用朱砂色画，方便在导出的像素里把它和黑字区分开。
    ink.selectColor(0xFFD2392B);
    final overlayTopLeft = tester.getTopLeft(find.byType(InkOverlay));
    final gesture = await tester.startGesture(
      overlayTopLeft + const Offset(280, 260),
    );
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(ink.strokes, hasLength(1));

    Future<({int count, double y})> redCentroid() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()
              as RenderRepaintBoundary;
      final result = await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        final width = image.width;
        final height = image.height;
        image.dispose();
        if (bytes == null) return (count: 0, y: -1.0);
        var count = 0;
        var sum = 0.0;
        for (var y = 0; y < height; y++) {
          for (var x = 0; x < width; x++) {
            final i = (y * width + x) * 4;
            final r = bytes.getUint8(i);
            final g = bytes.getUint8(i + 1);
            final b = bytes.getUint8(i + 2);
            if (r > 100 && r > g + 25 && r > b + 25) {
              count++;
              sum += y;
            }
          }
        }
        return (count: count, y: count == 0 ? -1.0 : sum / count);
      });
      return result!;
    }

    final before = await redCentroid();
    expect(before.count, greaterThan(8));
    expect(before.y, closeTo(260, 6));

    // 在最前面补两行：文字整体下移，墨迹必须原地不动。
    controller.replaceText(0, 0, '前面补一行\n再补一行\n', null);
    await tester.pumpAndSettle();
    final after = await redCentroid();
    expect(after.count, greaterThan(8));
    expect(after.y, closeTo(before.y, 1.5));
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

    // 落笔时就把版面坐标冻结下来了。
    expect(stroke.frame, isNotNull);
    final frozen = stroke.frame!;

    // 落点应该正好还原到手指按下的位置。
    final render = editorKey.currentState!.renderEditor;
    final origin = render.localToGlobal(frozen.origin);
    final restored =
        origin +
        Offset(
          stroke.points.first.x * frozen.width,
          stroke.points.first.y * frozen.height,
        );
    expect(restored.dx, closeTo(60, 2));
    expect(restored.dy, closeTo(60, 2));

    // 在最前面插入一段文字，墨迹的版面坐标和屏幕位置都不动。
    controller.replaceText(0, 0, '前面补一段话\n', null);
    await tester.pumpAndSettle();
    expect(stroke.frame, same(frozen));
    final after = render.localToGlobal(frozen.origin);
    expect(after, origin);
  });
}

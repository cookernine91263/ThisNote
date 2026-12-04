import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:this_note/src/data/models.dart';
import 'package:this_note/src/data/repository.dart';
import 'package:this_note/src/features/editor/paragraph_focus.dart';
import 'package:this_note/src/features/editor/typewriter.dart';
import 'package:this_note/src/state/app_state.dart';

const _viewport = Size(300, 400);
const _paper = Color(0xff211e1a);

void main() {
  EditorSession sessionFor(String text) {
    final app = AppState(store: NoteStore());
    final now = DateTime(2026, 1, 1);
    final session = EditorSession(
      app: app,
      note: Note(
        id: 'focus-test',
        title: '',
        delta: [
          {'insert': text},
        ],
        text: text,
        kind: NoteKind.note,
        createdAt: now,
        updatedAt: now,
        day: '2026-01-01',
      ),
    );
    addTearDown(app.dispose);
    return session;
  }

  Widget editor(
    EditorSession session, {
    EditorFocusMode mode = EditorFocusMode.off,
    bool typewriter = false,
    bool reduceMotion = false,
  }) => MaterialApp(
    localizationsDelegates: FlutterQuillLocalizations.localizationsDelegates,
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: SizedBox.fromSize(
          size: _viewport,
          child: Stack(
            fit: StackFit.expand,
            children: [
              TypewriterScroll(
                session: session,
                enabled: typewriter,
                child: QuillEditor.basic(
                  controller: session.controller,
                  focusNode: session.editorFocus,
                  scrollController: session.scrollController,
                  config: QuillEditorConfig(
                    editorKey: session.editorKey,
                    expands: true,
                    padding: typewriter
                        ? const EdgeInsets.symmetric(vertical: 200)
                        : EdgeInsets.zero,
                  ),
                ),
              ),
              EditorFocusOverlay(session: session, mode: mode, paper: _paper),
            ],
          ),
        ),
      ),
    ),
  );

  Rect caretAt(EditorSession session, int offset) => session
      .editorKey
      .currentState!
      .renderEditor
      .getLocalRectForCaret(TextPosition(offset: offset));

  Finder mask() => find.descendant(
    of: find.byType(EditorFocusOverlay),
    matching: find.byType(CustomPaint),
  );

  (double, double) bandBounds(WidgetTester tester) {
    final maskWidget = tester.widget<CustomPaint>(mask());
    final canvas = TestRecordingCanvas();
    maskWidget.painter!.paint(canvas, _viewport);
    final rectangles = canvas.invocations
        .map((record) => record.invocation)
        .where((call) => call.memberName == #drawRect)
        .map((call) => call.positionalArguments.first as Rect)
        .toList();
    expect(rectangles, hasLength(2));
    return (rectangles.first.bottom, rectangles.last.top);
  }

  void expectBand(WidgetTester tester, Rect band) {
    final (top, bottom) = bandBounds(tester);
    expect(top, closeTo(band.top, 0.01));
    expect(bottom, closeTo(band.bottom, 0.01));
  }

  test('focus mode restores legacy settings and persists line focus', () {
    expect(
      AppSettings.fromJson({'paragraphFocus': true}).editorFocusMode,
      EditorFocusMode.paragraph,
    );
    final settings = AppSettings(editorFocusMode: EditorFocusMode.line);
    expect(
      AppSettings.fromJson(settings.toJson()).editorFocusMode,
      EditorFocusMode.line,
    );
  });

  testWidgets('paragraph focus follows Enter into the trailing empty line', (
    tester,
  ) async {
    const text = 'First\nSecond\n';
    final session = sessionFor(text);
    final end = text.length - 1;
    session.controller.updateSelection(
      TextSelection.collapsed(offset: end),
      ChangeSource.local,
    );
    await tester.pumpWidget(editor(session, mode: EditorFocusMode.paragraph));
    await tester.pumpAndSettle();
    final oldBand = caretAt(session, end);
    expectBand(tester, oldBand);

    session.controller.replaceText(
      end,
      0,
      '\n',
      TextSelection.collapsed(offset: end + 1),
    );
    await tester.pump();
    await tester.pump();
    expectBand(tester, oldBand);
    final emptyBand = caretAt(session, end + 1);
    await tester.pump(const Duration(milliseconds: 60));
    expect(bandBounds(tester).$1, inExclusiveRange(oldBand.top, emptyBand.top));
    await tester.pumpAndSettle();
    expectBand(tester, emptyBand);
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });

  testWidgets('line focus follows a visual wrap within the same paragraph', (
    tester,
  ) async {
    final text = '${List.filled(16, 'wrapped').join(' ')}\n';
    final session = sessionFor(text);
    await tester.pumpWidget(editor(session, mode: EditorFocusMode.paragraph));
    await tester.pumpAndSettle();
    final first = caretAt(session, 0);
    final last = caretAt(session, text.length - 1);
    expect(last.top, greaterThan(first.top));
    expectBand(tester, first.expandToInclude(last));

    final offset = (text.length / 2).floor();
    session.controller.updateSelection(
      TextSelection.collapsed(offset: offset),
      ChangeSource.local,
    );
    await tester.pumpWidget(editor(session, mode: EditorFocusMode.line));
    await tester.pumpAndSettle();
    final current = caretAt(session, offset);
    expect(current.top, inExclusiveRange(first.top, last.top));
    expectBand(tester, current);
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });

  for (final reduceMotion in [false, true]) {
    testWidgets(
      'typewriter follows the caret (reduced motion: $reduceMotion)',
      (tester) async {
        final text = List.filled(15, 'A line\n').join();
        final session = sessionFor(text);
        await tester.pumpWidget(
          editor(session, typewriter: true, reduceMotion: reduceMotion),
        );
        session.editorFocus.requestFocus();
        await tester.pumpAndSettle();

        final scroll = session.scrollController;
        final before = scroll.offset;
        const nextLine = 'A line\n'.length;
        session.controller.updateSelection(
          const TextSelection.collapsed(offset: nextLine),
          ChangeSource.local,
        );
        await tester.pump();
        final target =
            caretAt(session, nextLine).center.dy - _viewport.height / 2;
        if (reduceMotion) {
          expect(scroll.offset, closeTo(target, 0.1));
        } else {
          expect(scroll.offset, closeTo(before, 0.1));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 60));
          expect(scroll.offset, inExclusiveRange(before, target));
          await tester.pumpAndSettle();
          expect(scroll.offset, closeTo(target, 0.1));
        }
        await tester.pumpWidget(const SizedBox.shrink());
        session.dispose();
      },
    );
  }
}

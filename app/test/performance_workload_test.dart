import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:this_note/src/core/theme.dart';
import 'package:this_note/src/data/models.dart';
import 'package:this_note/src/data/repository.dart';
import 'package:this_note/src/features/editor/editor_page.dart';
import 'package:this_note/src/features/note_list.dart';
import 'package:this_note/src/state/app_state.dart';

class _LibraryFixture extends NoteStore {
  _LibraryFixture(String path) : super(rootOverride: path);

  @override
  Future<List<Folder>> loadFolders() async => [
    for (var i = 0; i < 100; i++)
      Folder(
        id: 'f$i',
        name: 'Folder $i',
        parentId: i < 50 ? null : 'f${i - 50}',
      ),
  ];

  @override
  Future<List<NoteMeta>> loadLibrary() async {
    final date = DateTime(2026, 1, 1);
    return [
      for (var i = 0; i < 5000; i++)
        NoteMeta(
          id: 'n$i',
          title: 'Note $i',
          text: '',
          preview: 'Preview $i',
          kind: NoteKind.note,
          createdAt: date,
          updatedAt: date.add(Duration(seconds: i)),
          words: 100,
          day: '2026-01-01',
          folderId: 'f${i % 100}',
        ),
    ];
  }

  @override
  Future<Map<String, String>> loadIndexTexts() async => {
    for (var i = 0; i < 5000; i++)
      'n$i': 'Search needle-${i % 100} text ${'indexed content ' * 80}',
  };

  @override
  Future<void> saveSettings(
    AppSettings settings, {
    bool includeSecrets = true,
  }) async {}
}

void main() {
  const enabled = bool.fromEnvironment('THISNOTE_BENCHMARK');
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget harness(AppState state, Widget child) => ChangeNotifierProvider.value(
    value: state,
    child: MaterialApp(
      theme: AppTheme.build(Brightness.light, 1.0),
      home: Scaffold(body: child),
    ),
  );

  Future<void> sample(
    WidgetTester tester,
    String name,
    void Function(int frame) update,
    String trackedWidget,
  ) async {
    final microseconds = <int>[];
    var rebuilds = 0;
    debugOnRebuildDirtyWidget = (element, builtBefore) {
      if (element.widget.runtimeType.toString() == trackedWidget) rebuilds++;
    };
    try {
      for (var i = 0; i < 32; i++) {
        if (i == 8) rebuilds = 0;
        final watch = Stopwatch()..start();
        update(i);
        await tester.pump(const Duration(milliseconds: 16));
        if (i >= 8) microseconds.add(watch.elapsedMicroseconds);
      }
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    microseconds.sort();
    final p95 = microseconds[(microseconds.length * .95).ceil() - 1] / 1000;
    debugPrint(
      'WORKLOAD $name p95_ui_ms=${p95.toStringAsFixed(2)} '
      '$trackedWidget-builds=$rebuilds frames=${microseconds.length}',
    );
    expect(tester.takeException(), isNull);
  }

  testWidgets('2,000 rich-text paragraphs under local edits', (tester) async {
    final dir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('thisnote-perf-editor-'),
    );
    final state = AppState(store: NoteStore(rootOverride: dir!.path));
    addTearDown(() async {
      state.dispose();
      await state.store.flushWrites();
      await dir.delete(recursive: true);
    });
    await tester.runAsync(() async {
      await state.init();
      final note = await state.createNote(title: 'Long document');
      final text = List.generate(
        2000,
        (i) => '第 $i 段，每一行都有相同长度的中文和 Latin words。',
      ).join('\n');
      state.session!.controller.replaceText(
        0,
        0,
        text,
        const TextSelection.collapsed(offset: 0),
      );
      await state.session!.flush();
      expect(state.current!.id, note.id);
    });
    await tester.pumpWidget(harness(state, const EditorPage(mobile: false)));
    await tester.pump(const Duration(milliseconds: 400));
    final editor = state.session!.controller;
    await sample(tester, 'editor-2000', (frame) {
      editor.replaceText(
        0,
        frame == 0 ? 0 : 1,
        frame.isEven ? '甲' : '乙',
        const TextSelection.collapsed(offset: 1),
      );
    }, 'TextLine');
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !enabled);

  testWidgets('5,000-note search and folder switches', (tester) async {
    final dir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('thisnote-perf-list-'),
    );
    final state = AppState(store: _LibraryFixture(dir!.path));
    addTearDown(() async {
      state.dispose();
      await state.store.flushWrites();
      await dir.delete(recursive: true);
    });
    await tester.runAsync(state.init);
    await tester.pumpWidget(harness(state, const NoteListPanel()));
    await tester.pumpAndSettle();
    await sample(tester, 'search-5000', (frame) {
      state.setQuery('needle-${frame + 40} text');
    }, 'NoteCard');
    state.setView('all');
    await tester.pumpAndSettle();
    await sample(tester, 'folders-5000', (frame) {
      state.setFolderFilter(frame.isEven ? null : 'f${frame % 50}');
    }, 'FolderCard');
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !enabled);
}

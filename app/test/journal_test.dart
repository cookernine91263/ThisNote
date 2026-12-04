import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:this_note/src/data/models.dart';
import 'package:this_note/src/data/repository.dart';
import 'package:this_note/src/state/app_state.dart';
import 'package:this_note/src/ink/ink_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('崩溃草稿会被发现并可恢复', () async {
    final temp = Directory.systemTemp.createTempSync('thisnote-journal-');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final store = NoteStore(rootOverride: temp.path);
    await store.init();
    final note = Note(
      id: 'journal-note',
      title: '旧标题',
      kind: NoteKind.note,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
      day: '2026-01-01',
      text: '磁盘上的正文\n',
      delta: [
        {'insert': '磁盘上的正文\n'},
      ],
    );
    await store.saveNote(note);
    await store.saveTemplates(const []);

    final entry = JournalEntry(
      id: note.id,
      title: '恢复后的标题',
      delta: [
        {'insert': '崩溃前写下的最后一句\n'},
      ],
      text: '崩溃前写下的最后一句\n',
      savedAt: DateTime(2026, 1, 2),
    );
    await store.saveJournal(note.id, entry.toJson());

    final state = AppState(store: NoteStore(rootOverride: temp.path));
    addTearDown(state.dispose);
    await state.init();
    expect(state.pendingRecovery, hasLength(1));

    await state.recoverJournal(state.pendingRecovery.first);
    expect(state.pendingRecovery, isEmpty);
    final restored = await state.store.loadNote(note.id);
    expect(restored?.title, '恢复后的标题');
    expect(restored?.text, contains('崩溃前写下的最后一句'));
    expect(state.current?.id, note.id);
  });

  test('recovering explicit empty ink erases previous strokes', () async {
    final dir = await Directory.systemTemp.createTemp('thisnote-ink-recovery-');
    final store = NoteStore(rootOverride: dir.path);
    final state = AppState(store: store);
    addTearDown(() async {
      state.dispose();
      await store.flushWrites();
      await dir.delete(recursive: true);
    });
    await state.init();
    final note = await state.createNote(title: 'Ink');
    note.ink = [
      InkStroke(
        anchor: 0,
        color: 0xff221b16,
        brush: InkBrush.pen,
        points: [InkPoint(0.1, 0.2, 0.05), InkPoint(0.15, 0.2, 0.05)],
      ),
    ];
    expect(await state.closeEditor(), isTrue);
    await store.saveNote(note);
    final entry = JournalEntry(
      id: note.id,
      title: note.title,
      delta: note.delta,
      text: note.text,
      savedAt: note.updatedAt.add(const Duration(seconds: 1)),
    );
    final legacy = JournalEntry.fromJson(entry.toJson()..remove('ink'));
    expect(legacy.hasInk, isFalse);
    await state.recoverJournal(JournalEntry.fromJson(entry.toJson()));
    expect((await store.loadNote(note.id))!.ink, isEmpty);
  });

}
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:this_note/src/data/models.dart';
import 'package:this_note/src/data/repository.dart';
import 'package:this_note/src/state/app_state.dart';

class _ControlledStore extends NoteStore {
  _ControlledStore(String root) : super(rootOverride: root);

  String? failingId;
  String? delayedId;
  final entered = Completer<void>();
  final release = Completer<void>();
  final settingsStarted = Completer<void>();
  final releaseSettings = Completer<void>();
  bool blockSettings = false;
  int libraryFlushes = 0;

  String? blockedReadId;
  Completer<void> readStarted = Completer<void>();
  Completer<void> releaseRead = Completer<void>();

  @override
  Future<Note?> loadNote(String id) async {
    if (blockedReadId == id) {
      blockedReadId = null;
      readStarted.complete();
      await releaseRead.future;
    }
    return super.loadNote(id);
  }

  @override
  Future<void> saveNote(Note note) async {
    if (note.id == failingId) throw const FileSystemException('Disk full');
    if (note.id == delayedId) {
      delayedId = null;
      entered.complete();
      await release.future;
    }
    await super.saveNote(note);
  }

  @override
  Future<void> persistLibrary(List<NoteMeta> metas) {
    libraryFlushes++;
    return super.persistLibrary(metas);
  }

  @override
  Future<void> saveSettings(
    AppSettings settings, {
    bool includeSecrets = true,
  }) async {
    if (blockSettings) {
      blockSettings = false;
      settingsStarted.complete();
      await releaseSettings.future;
    }
    await super.saveSettings(settings, includeSecrets: includeSecrets);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late _ControlledStore store;
  late AppState state;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('thisnote-save-');
    store = _ControlledStore(temp.path);
    state = AppState(store: store);
    await state.init();
  });

  tearDown(() async {
    state.dispose();
    await store.flushWrites();
    await temp.delete(recursive: true);
  });

  void insert(EditorSession editor, String text) {
    editor.controller.replaceText(
      0,
      0,
      text,
      TextSelection.collapsed(offset: text.length),
    );
  }

  test('explicit close and reselect cancel delayed primary loads', () async {
    final target = await state.createNote(title: 'Target');
    final current = await state.createNote(title: 'Current');
    store.blockedReadId = target.id;
    final stale = state.openNote(target.id, autofocus: false);
    await store.readStarted.future;
    await state.openNote(current.id, autofocus: false);
    store.releaseRead.complete();
    await stale;
    expect(state.current?.id, current.id);

    store
      ..readStarted = Completer<void>()
      ..releaseRead = Completer<void>()
      ..blockedReadId = target.id;
    final second = state.openNote(target.id, autofocus: false);
    await store.readStarted.future;
    expect(await state.closeEditor(), isTrue);
    store.releaseRead.complete();
    await second;
    expect(state.current, isNull);
  });

  test('latest primary and secondary cannot own the same draft', () async {
    final target = await state.createNote(title: 'Target');
    await state.createNote(title: 'Current');
    store.blockedReadId = target.id;
    final primary = state.openNote(target.id, autofocus: false);
    await store.readStarted.future;
    await state.openSecondaryNote(target.id);
    insert(state.secondarySession!, 'new draft');
    store.releaseRead.complete();
    await primary;
    expect(state.current?.id, target.id);
    expect(state.session?.plainText, 'new draft');
    expect(state.secondarySession, isNull);
  });

  test('close secondary cancels a pending secondary open', () async {
    final target = await state.createNote(title: 'Target');
    await state.createNote(title: 'Current');
    store.blockedReadId = target.id;
    final pending = state.openSecondaryNote(target.id);
    await store.readStarted.future;
    expect(await state.closeSecondary(), isTrue);
    store.releaseRead.complete();
    await pending;
    expect(state.secondarySession, isNull);
  });

  test('failed writes preserve the tab and allow a real retry', () async {
    final first = await state.createNote(title: 'First');
    final second = await state.createNote(title: 'Second');
    await state.openNote(first.id);
    final editor = state.session!;
    insert(editor, 'keep this');
    store.failingId = first.id;

    expect(await editor.flush(), isFalse);
    expect(editor.lastSaved, isNull);
    expect(editor.dirty, isTrue);
    expect(editor.saveStatus, SaveStatus.error);
    await state.openNote(second.id);
    await state.closeTab(first.id);
    expect(state.session, same(editor));
    expect(state.openTabs, contains(first.id));
    expect(await state.closeApp(), isFalse);

    store.failingId = null;
    expect(await editor.flush(), isTrue);
    expect(editor.dirty, isFalse);
    expect(editor.saveStatus, SaveStatus.saved);
    expect((await store.loadNote(first.id))!.text, 'keep this');
  });

  test('edits typed while a write is pending are persisted in order', () async {
    final note = await state.createNote(title: 'Draft');
    final editor = state.session!;
    insert(editor, 'one');
    store.delayedId = note.id;
    final saving = editor.flush();
    await store.entered.future;

    insert(editor, 'two ');
    final closing = state.closeEditor();
    store.release.complete();
    expect(await saving, isTrue);
    expect(await closing, isTrue);
    expect((await store.loadNote(note.id))!.text, 'two one');
  });

  test(
    'close shares an in-flight background save and flushes the library once',
    () async {
      final note = await state.createNote(title: 'Draft');
      insert(state.session!, 'last edit');
      final previousFlushes = store.libraryFlushes;
      store.delayedId = note.id;
      final background = state.saveOnDeactivate();
      await store.entered.future;
      final closing = state.closeApp();
      store.release.complete();

      expect(await closing, isTrue);
      await background;
      expect(store.libraryFlushes - previousFlushes, 1);
      expect((await store.loadNote(note.id))!.text, 'last edit');
    },
  );

  test('close catches editor and board changes during settings I/O', () async {
    final note = await state.createNote(title: 'Draft');
    final editor = state.session!;
    store.blockSettings = true;
    final closing = state.closeApp();
    await store.settingsStarted.future;
    insert(editor, 'last edit');
    editor.controller.formatText(0, 4, Attribute.bold);
    final board = state.boards.createBoard('Last-minute board');
    store.releaseSettings.complete();

    expect(await closing, isTrue);
    final saved = (await store.loadNote(note.id))!;
    expect(saved.text, 'last edit');
    expect(saved.delta.first['attributes']['bold'], isTrue);
    final boards = await store.loadBoards();
    expect(boards.map((item) => item.id), contains(board.id));
  });

  test(
    'unchanged library keeps its backup and a fallback read repairs it',
    () async {
      final backup = File('${temp.path}/library.json.bak');
      final library = File('${temp.path}/library.json');
      final original = await library.readAsString();
      await backup.writeAsString(original);
      final reloaded = NoteStore(rootOverride: temp.path);
      await reloaded.init();
      final notes = await reloaded.loadLibrary();
      final marker = DateTime.utc(2000);
      await backup.setLastModified(marker);

      await reloaded.persistLibrary(notes);
      expect((await backup.lastModified()).toUtc(), marker);

      await library.writeAsString('{');
      final recovered = await reloaded.loadLibrary();
      expect(recovered.map((meta) => meta.id), notes.map((meta) => meta.id));
      await reloaded.persistLibrary(recovered);
      expect(await library.readAsString(), startsWith('[{'));
    },
  );

  test(
    'secondary drafts save, restore rich text, and cannot reappear after purge',
    () async {
      final first = await state.createNote(title: 'Left');
      final second = await state.createNote(title: 'Right');
      await state.openNote(first.id);
      await state.openSecondaryNote(second.id);
      final right = state.secondarySession!;
      insert(right, 'one');
      expect(await state.saveNow(), isTrue);
      expect((await store.loadNote(second.id))!.text, 'one');

      final previous = Snapshot(
        title: 'Right',
        text: 'two',
        words: 1,
        savedAt: DateTime.now(),
        delta: [
          {'insert': 'two\n'},
        ],
      );
      expect(await state.restoreSnapshot(previous, editor: right), isTrue);
      right.controller.replaceText(
        0,
        3,
        'new',
        const TextSelection.collapsed(offset: 3),
      );
      right.controller.formatText(0, 3, Attribute.bold);
      expect(await right.flush(), isTrue);
      final saved = (await store.loadNote(second.id))!;
      expect(saved.text, 'new');
      expect(saved.delta.first['attributes']['bold'], isTrue);
      expect(state.current!.id, first.id);

      expect(await state.trashNote(second.id), isTrue);
      expect(state.secondarySession, isNull);
      await state.purgeNote(second.id);
      expect(await store.loadNote(second.id), isNull);
      expect(state.metaById(second.id), isNull);
    },
  );

  test(
    'active drafts can be exported without saving or switching notes',
    () async {
      final first = await state.createNote(title: 'Left');
      final second = await state.createNote(title: 'Right');
      await state.openNote(first.id);
      await state.openSecondaryNote(second.id);
      final editor = state.secondarySession!;
      editor.titleController.text = 'Right, unsaved';
      insert(editor, 'unsaved');
      final snapshot = await state.noteForExport(second.id);
      expect(snapshot?.title, 'Right, unsaved');
      expect(snapshot?.text, 'unsaved');
      expect(state.current!.id, first.id);
      expect((await store.loadNote(second.id))!.text, isEmpty);
      insert(editor, 'more ');
      expect(snapshot?.text, 'unsaved');
    },
  );

  test(
    'backup restore replaces saved data after closing both editors',
    () async {
      final first = await state.createNote(title: 'From backup');
      insert(state.session!, 'backed up');
      final path = await state.createBackup();
      final second = await state.createNote(title: 'After backup');
      await state.openSecondaryNote(first.id);
      insert(state.secondarySession!, 'after backup ');
      await state.restoreBackup(path);
      expect(state.session, isNull);
      expect(state.secondarySession, isNull);
      expect(state.metaById(second.id), isNull);
      expect(await store.loadNote(second.id), isNull);
      expect((await store.loadNote(first.id))!.text, 'backed up');
    },
  );

  test('invalid backup leaves the existing notes readable', () async {
    final note = await state.createNote(title: 'Keep');
    insert(state.session!, 'keep me');
    final file = File('${temp.path}/invalid.zip');
    await file.writeAsString('invalid');
    await expectLater(state.restoreBackup(file.path), throwsA(anything));
    expect(state.session?.plainText, 'keep me');
    expect(state.session?.dirty, isTrue);
    expect((await store.loadNote(note.id))!.text, isEmpty);
    expect(state.metaById(note.id), isNotNull);
  });
}

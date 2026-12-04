import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:this_note/src/data/board_models.dart';
import 'package:this_note/src/data/models.dart';
import 'package:this_note/src/data/repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('备份包含 manifest，恢复后笔记仍在', () async {
    final temp = Directory.systemTemp.createTempSync('thisnote-backup-');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final store = NoteStore(rootOverride: temp.path);
    await store.init();
    await store.seedIfEmpty([]);
    final before = await store.loadLibrary();
    expect(before, isNotEmpty);

    final path = await store.createBackup();
    final archive = ZipDecoder().decodeBytes(await File(path).readAsBytes());
    final manifests = archive.files
        .where((file) => file.name == 'backup-manifest.json')
        .toList();
    expect(manifests, isNotEmpty);
    final json = jsonDecode(
      utf8.decode(manifests.first.content as List<int>),
    ) as Map<String, dynamic>;
    expect(json['app'], 'ThisNote');
    expect((json['files'] as List), isNotEmpty);

    final restored = await store.restoreBackup(path);
    expect(restored, greaterThan(0));
    final after = await store.loadLibrary();
    expect(
      after.map((meta) => meta.id).toSet(),
      before.map((meta) => meta.id).toSet(),
    );
  });

  test('a partially installed restore rolls back managed files', () async {
    final temp = await Directory.systemTemp.createTemp('thisnote-rollback-');
    addTearDown(() => temp.delete(recursive: true));
    final store = NoteStore(rootOverride: temp.path);
    await store.init();
    await store.seedIfEmpty([]);
    final before = await store.loadLibrary();
    final backup = await store.createBackup();
    await File('${store.assetsDir.path}/new.txt').writeAsString('after backup');

    await expectLater(
      store.restoreBackup(
        backup,
        beforeCommit: () async {
          final stage = temp.listSync().whereType<Directory>().singleWhere(
            (dir) => dir.path
                .split(Platform.pathSeparator)
                .last
                .startsWith('.restore-'),
          );
          // Force the install to fail after the live data and notes have moved.
          await Directory('${stage.path}/incoming/assets').delete();
        },
      ),
      throwsA(isA<FileSystemException>()),
    );
    final after = await store.loadLibrary();
    expect(after.map((note) => note.id), before.map((note) => note.id));
    expect(
      await File('${store.assetsDir.path}/new.txt').readAsString(),
      'after backup',
    );
  });

  test(
    'board backups restore cards and preserve boards only for legacy ZIPs',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'thisnote-board-backup-',
      );
      addTearDown(() => temp.delete(recursive: true));
      final store = NoteStore(rootOverride: temp.path);
      await store.init();
      await store.seedIfEmpty([]);
      final note = (await store.loadLibrary()).first;

      final emptyBackup = await store.createBackup();
      final emptyArchive = ZipDecoder().decodeBytes(
        await File(emptyBackup).readAsBytes(),
      );
      final legacyArchive = Archive();
      for (final entry in emptyArchive.files) {
        if (entry.name == 'boards.json' || entry.name == 'backup-manifest.json') {
          continue;
        }
        legacyArchive.addFile(entry);
      }
      final legacy = await File('${temp.path}/legacy.zip')
          .writeAsBytes(ZipEncoder().encode(legacyArchive));

      final board = Board(
        id: 'writing',
        name: 'Writing',
        cards: {note.id: BoardCard(noteId: note.id, x: 25, y: 50)},
      );
      await store.persistBoards([board]);
      final withBoard = await store.createBackup();
      await store.persistBoards([Board(id: 'other', name: 'Other')]);

      await store.restoreBackup(withBoard);
      expect((await store.loadBoards()).single.toJson(), board.toJson());
      await store.restoreBackup(legacy.path);
      expect((await store.loadBoards()).single.toJson(), board.toJson());
      await store.restoreBackup(emptyBackup);
      expect(await store.loadBoards(), isEmpty);
    },
  );

  test(
    'a readable but truncated JSON primary falls back to its backup',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'thisnote-json-backup-',
      );
      addTearDown(() => temp.delete(recursive: true));
      final store = NoteStore(rootOverride: temp.path);
      await store.init();
      await store.saveSettings(AppSettings()..language = 'en');
      await store.saveSettings(AppSettings()..language = 'zh');
      await store.persistBoards([Board(id: 'writing', name: 'Writing')]);
      await store.persistBoards([]);
      await store.saveConversation(
        AiConversation(noteId: 'note', system: 'Keep'),
      );
      await store.saveConversation(AiConversation(noteId: 'note'));

      await File('${temp.path}/settings.json').writeAsString('{');
      await File('${temp.path}/boards.json').writeAsString('[');
      await File('${store.conversationsDir.path}/note.json').writeAsString('{');

      expect((await store.loadSettings()).language, 'en');
      expect((await store.loadBoards()).single.id, 'writing');
      expect((await store.loadConversation('note'))?.system, 'Keep');
    },
  );
}

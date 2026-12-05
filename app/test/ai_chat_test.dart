import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:this_note/src/data/models.dart';
import 'package:this_note/src/data/repository.dart';
import 'package:this_note/src/state/ai_chat.dart';

class _SlowConversationStore extends NoteStore {
  _SlowConversationStore(String path) : super(rootOverride: path);

  final loadGate = Completer<void>();
  final writeStarted = Completer<void>();
  final writeGate = Completer<void>();
  int loads = 0;

  @override
  Future<AiConversation?> loadConversation(String noteId) async {
    loads++;
    await loadGate.future;
    return super.loadConversation(noteId);
  }

  @override
  Future<void> saveConversation(AiConversation conversation) async {
    if (!writeStarted.isCompleted) {
      writeStarted.complete();
      await writeGate.future;
    }
    await super.saveConversation(conversation);
  }
}

void main() {
  late HttpServer server;
  final bodies = <Map<String, dynamic>>[];
  Completer<void>? responseGate;
  late Completer<void> requestReceived;

  setUp(() async {
    bodies.clear();
    responseGate = null;
    requestReceived = Completer<void>();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final raw = await utf8.decoder.bind(request).join();
      bodies.add(jsonDecode(raw) as Map<String, dynamic>);
      if (!requestReceived.isCompleted) requestReceived.complete();
      await responseGate?.future;
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: {"choices":[{"delta":{"content":"你"}}]}\n\n',
      );
      request.response.write(
        'data: {"choices":[{"delta":{"content":"好"}}]}\n\n',
      );
      request.response.write('data: [DONE]\n\n');
      try {
        await request.response.close();
      } on HttpException {
        // A clear action may disconnect the client mid-stream.
      }
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  AiSettings settingsFor() => AiSettings(
    enabled: true,
    baseUrl: 'http://127.0.0.1:${server.port}/v1',
    apiKey: 'test-key',
    model: 'test-model',
    thinking: 'fast',
  );

  test('AI conversation persists and sends multi-turn history', () async {
    final temp = Directory.systemTemp.createTempSync('thisnote-ai-chat-');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final store = NoteStore(rootOverride: temp.path);
    await store.init();

    final first = AiChatController(
      store: store,
      noteId: 'note-1',
      settings: settingsFor(),
    );
    await first.load();
    expect(first.messages, isEmpty);

    await first.send(prompt: '第一句', system: '你是一位编辑。');
    expect(first.messages.length, 2);
    expect(first.messages.last.role, AiRole.assistant);
    expect(first.messages.last.text, '你好');

    final persisted = await store.loadConversation('note-1');
    expect(persisted, isNotNull);
    expect(persisted!.messages.length, 2);

    final backupPath = await store.createBackup();
    final archive = ZipDecoder().decodeBytes(
      await File(backupPath).readAsBytes(),
    );
    expect(archive.findFile('conversations/note-1.json'), isNotNull);

    await first.send(prompt: '第二句');
    expect(bodies.length, 2);
    final messages = (bodies[1]['messages'] as List).cast<Map>();
    expect(messages.length, 4);
    expect(messages[0]['role'], 'system');
    expect(messages[1]['role'], 'user');
    expect(messages[2]['role'], 'assistant');
    expect(messages[3]['role'], 'user');

    first.dispose();
    final second = AiChatController(
      store: store,
      noteId: 'note-1',
      settings: settingsFor(),
    );
    await second.load();
    expect(second.messages.length, 4);
    expect(second.messages.first.text, '第一句');
    second.dispose();

    final reloaded = AiChatController(
      store: store,
      noteId: 'note-1',
      settings: settingsFor(),
    );
    await reloaded.load();
    await reloaded.clear();
    expect(reloaded.messages, isEmpty);
    expect(await store.loadConversation('note-1'), isNull);
    reloaded.dispose();
  });

  test(
    'quoted messages keep the displayed text and the request prompt apart',
    () async {
      final temp = Directory.systemTemp.createTempSync('thisnote-ai-quote-');
      addTearDown(() {
        try {
          temp.deleteSync(recursive: true);
        } catch (_) {}
      });
      final store = NoteStore(rootOverride: temp.path);
      await store.init();
      final chat = AiChatController(
        store: store,
        noteId: 'note-quote',
        settings: settingsFor(),
      );
      addTearDown(chat.dispose);
      await chat.load();

      await chat.send(
        prompt: '选中的文字：\n原文\n\n我的问题：\n怎么改？',
        display: '怎么改？',
        quote: '原文',
        quoteStart: 0,
        quoteEnd: 2,
      );
      final user = chat.messages.first;
      expect(user.text, '怎么改？');
      expect(user.prompt, contains('原文'));
      expect(bodies.single['messages'].last['content'], contains('原文'));
      expect(bodies.single['messages'].last['content'], contains('怎么改？'));

      await chat.send(prompt: '整篇正文', display: '', action: 'continueWriting');
      expect(chat.messages[2].text, '');
      expect(chat.messages[2].prompt, '整篇正文');

      final reloaded = AiChatController(
        store: store,
        noteId: 'note-quote',
        settings: settingsFor(),
      );
      addTearDown(reloaded.dispose);
      await reloaded.load();
      expect(reloaded.messages.first.text, '怎么改？');
      expect(reloaded.messages.first.prompt, contains('原文'));
      expect(reloaded.messages[2].text, '');
      expect(reloaded.messages[2].prompt, '整篇正文');
    },
  );

  test(
    'legacy quoted messages split the protocol text from the bubble text',
    () {
      final chat = AiMessage.fromJson({
        'id': 'old',
        'role': 'user',
        'text': '选中的文字：\n原文\n\n我的问题：\n怎么改？',
        'at': DateTime.now().toIso8601String(),
        'quote': '原文',
        'quoteStart': 0,
        'quoteEnd': 2,
      });
      expect(chat.text, '怎么改？');
      expect(chat.prompt, contains('原文'));

      final action = AiMessage.fromJson({
        'id': 'old-action',
        'role': 'user',
        'text': '原文',
        'at': DateTime.now().toIso8601String(),
        'action': 'polish',
        'quote': '原文',
        'quoteStart': 0,
        'quoteEnd': 2,
      });
      expect(action.text, '');
      expect(action.prompt, '原文');

      final whole = AiMessage.fromJson({
        'id': 'old-whole',
        'role': 'user',
        'text': '整篇正文',
        'at': DateTime.now().toIso8601String(),
        'action': 'continueWriting',
      });
      expect(whole.text, '');
      expect(whole.prompt, '整篇正文');
    },
  );

  test(
    'send shares the in-flight load and clear drains pending writes',
    () async {
      final temp = await Directory.systemTemp.createTemp('thisnote-ai-clear-');
      final store = _SlowConversationStore(temp.path);
      await store.init();
      final chat = AiChatController(
        store: store,
        noteId: 'loading',
        settings: settingsFor(),
      );
      addTearDown(() async {
        chat.dispose();
        await store.flushWrites();
        await temp.delete(recursive: true);
      });

      responseGate = Completer<void>();
      final loading = chat.load();
      final sending = chat.send(prompt: 'one request');
      expect(store.loads, 1);
      store.loadGate.complete();
      await loading;
      await requestReceived.future;
      await store.writeStarted.future;

      final clearing = chat.clear();
      expect(chat.messages, isEmpty);
      store.writeGate.complete();
      responseGate!.complete();
      await clearing;
      await sending;
      expect(bodies, hasLength(1));
      expect(chat.messages, isEmpty);
      expect(await store.loadConversation(chat.noteId), isNull);
    },
  );
}

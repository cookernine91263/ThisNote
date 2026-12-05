import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:this_note/src/core/theme.dart';
import 'package:this_note/src/data/models.dart';
import 'package:this_note/src/data/repository.dart';
import 'package:this_note/src/features/ai_chat/ai_chat_panel.dart';
import 'package:this_note/src/state/app_state.dart';

void main() {
  testWidgets('AI chat panel renders on a phone width', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final temp = Directory.systemTemp.createTempSync('thisnote-ai-panel-');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });

    late AppState state;
    await tester.runAsync(() async {
      state = AppState(store: NoteStore(rootOverride: temp.path));
      await state.init();
      await state.updateSettings((s) {
        s.aiSettings.enabled = true;
        s.aiSettings.baseUrl = 'http://127.0.0.1:1/v1';
        s.aiSettings.apiKey = 'test-key';
        s.aiSettings.model = 'test-model';
      });
      await state.openNote('seed-welcome', autofocus: false);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Brightness.light, 1),
        home: Scaffold(
          body: AiChatPanel(
            session: state.session!,
            docked: true,
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    expect(find.text('AI 助手'), findsOneWidget);
    expect(find.text('有什么想一起写的？'), findsOneWidget);

    state.dispose();
  });

  testWidgets('a stale AI quote cannot replace an unrelated selection', (tester) async {
    final temp = Directory.systemTemp.createTempSync('thisnote-ai-stale-');
    final store = NoteStore(rootOverride: temp.path);
    final state = AppState(store: store);
    addTearDown(() async {
      state.dispose();
      await store.flushWrites();
      await temp.delete(recursive: true);
    });
    late EditorSession session;
    await tester.runAsync(() async {
      await state.init();
      final note = await state.createNote(title: 'Draft');
      await state.closeEditor();
      await store.saveConversation(
        AiConversation(
          noteId: note.id,
          messages: [
            AiMessage(
              id: 'assistant',
              role: AiRole.assistant,
              text: 'replacement',
              action: 'polish',
              quote: 'original',
              quoteStart: 0,
              quoteEnd: 8,
              revision: 1,
              at: DateTime.now(),
            ),
          ],
        ),
      );
      await state.openNote(note.id, autofocus: false);
      session = state.session!;
      await session.aiChat.load();
      session.controller.replaceText(
        0,
        0,
        'unrelated',
        const TextSelection(baseOffset: 0, extentOffset: 8),
      );
      await Future<void>.value();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Brightness.light, 1),
        home: Scaffold(body: AiChatPanel(session: session)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('替换引用'));
    await tester.pump();
    expect(session.plainText, 'unrelated');
    expect(find.text('引用的原文已改动，无法替换。可以改用「插入」。'), findsOneWidget);
    expect(find.text('插入'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a moved quote is found again and replaced in place', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('thisnote-ai-moved-');
    final store = NoteStore(rootOverride: temp.path);
    final state = AppState(store: store);
    addTearDown(() async {
      state.dispose();
      await store.flushWrites();
      await temp.delete(recursive: true);
    });
    late EditorSession session;
    await tester.runAsync(() async {
      await state.init();
      final note = await state.createNote(title: 'Draft');
      await state.closeEditor();
      await store.saveConversation(
        AiConversation(
          noteId: note.id,
          messages: [
            AiMessage(
              id: 'assistant',
              role: AiRole.assistant,
              text: 'replacement',
              action: 'polish',
              quote: 'original',
              // 发送时引用在第 0 位，后来前面插入了一段，偏移已经不对了。
              quoteStart: 0,
              quoteEnd: 8,
              revision: 1,
              at: DateTime.now(),
            ),
          ],
        ),
      );
      await state.openNote(note.id, autofocus: false);
      session = state.session!;
      await session.aiChat.load();
      session.controller.replaceText(
        0,
        0,
        'prefix original',
        const TextSelection.collapsed(offset: 15),
      );
      await Future<void>.value();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Brightness.light, 1),
        home: Scaffold(body: AiChatPanel(session: session)),
      ),
    );
    await tester.pumpAndSettle();
    // immediate 保存会真的写盘；放进 runAsync 里等它写完，避免 teardown
    // 一直等 fake async 里的文件写入。
    await tester.runAsync(() async {
      await tester.tap(find.text('替换引用'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(session.plainText, 'prefix replacement');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('quotes and questions are rendered as separate blocks', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('thisnote-ai-quote-');
    final store = NoteStore(rootOverride: temp.path);
    final state = AppState(store: store);
    addTearDown(() async {
      state.dispose();
      await store.flushWrites();
      await temp.delete(recursive: true);
    });
    late EditorSession session;
    await tester.runAsync(() async {
      await state.init();
      final note = await state.createNote(title: 'Draft');
      await state.closeEditor();
      await store.saveConversation(
        AiConversation(
          noteId: note.id,
          messages: [
            AiMessage(
              id: 'user',
              role: AiRole.user,
              text: '怎么改？',
              prompt: '选中的文字：\n原文\n\n我的问题：\n怎么改？',
              quote: '原文',
              quoteStart: 0,
              quoteEnd: 2,
              at: DateTime.now(),
            ),
            AiMessage(
              id: 'action',
              role: AiRole.user,
              text: '',
              prompt: '整篇正文',
              action: 'continueWriting',
              at: DateTime.now(),
            ),
          ],
        ),
      );
      await state.openNote(note.id, autofocus: false);
      session = state.session!;
      await session.aiChat.load();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Brightness.light, 1),
        home: Scaffold(body: AiChatPanel(session: session)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('原文'), findsOneWidget);
    expect(find.text('怎么改？'), findsOneWidget);
    expect(find.textContaining('选中的文字：'), findsNothing);
    // 动作条里有一个「接着写」，消息气泡里的动作名也是它。
    expect(find.text('接着写'), findsNWidgets(2));
    expect(find.text('整篇正文'), findsNothing);
    expect(find.text('基于整篇正文'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

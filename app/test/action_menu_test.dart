import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:this_note/src/core/i18n.dart';
import 'package:this_note/src/core/theme.dart';
import 'package:this_note/src/data/repository.dart';
import 'package:this_note/src/features/editor/editor_page.dart';
import 'package:this_note/src/features/export_sheet.dart';
import 'package:this_note/src/state/app_state.dart';

void main() {
  Future<AppState> open(WidgetTester tester, {required AppLang lang}) async {
    final temp = Directory.systemTemp.createTempSync('thisnote-menus-');
    final state = AppState(store: NoteStore(rootOverride: temp.path));
    final original = I18n.lang;
    addTearDown(() async {
      I18n.lang = original;
      state.dispose();
      await state.store.flushWrites();
      await temp.delete(recursive: true);
    });
    await tester.runAsync(() async {
      await state.init();
      I18n.lang = lang;
      await state.openNote('seed-welcome', autofocus: false);
    });
    return state;
  }

  Widget harness(AppState state, Widget home, {bool reduceMotion = false}) =>
      ChangeNotifierProvider.value(
        value: state,
        child: MaterialApp(
          theme: AppTheme.build(Brightness.light, 1.0),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(1.3),
              disableAnimations: reduceMotion,
            ),
            child: child!,
          ),
          home: home,
        ),
      );

  testWidgets('phone menus stay in one sheet and back returns to the group', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await open(tester, lang: AppLang.en);
    await tester.pumpWidget(
      harness(
        state,
        EditorPage(mobile: true, onBack: () {}),
        reduceMotion: true,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Writing tools'), findsOneWidget);
    expect(find.text('Export…'), findsNothing);
    await tester.tap(find.text('Writing tools'));
    await tester.pumpAndSettle();
    expect(find.text('Style check'), findsOneWidget);
    expect(find.text('Manage note'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Manage note'), findsOneWidget);
    final tile = tester.widget<ListTile>(
      find.ancestor(
        of: find.text('Writing tools'),
        matching: find.byType(ListTile),
      ),
    );
    expect(tile.focusNode?.hasFocus, isTrue);

    tester.view.physicalSize = const Size(640, 320);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Writing tools'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Tidy typography'),
      120,
      scrollable: find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tidy typography').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Writing tools'), findsNothing);
  });

  testWidgets('desktop More uses anchored submenus with keyboard dismissal', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await open(tester, lang: AppLang.zh);
    await tester.pumpWidget(
      harness(state, const Scaffold(body: EditorPage(mobile: false))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.byType(SubmenuButton), findsNWidgets(4));
    await tester.tap(find.text('复制为'));
    await tester.pumpAndSettle();
    expect(find.text('Markdown'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Markdown'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('exporting a list target leaves the current editor selected', (
    tester,
  ) async {
    final state = await open(tester, lang: AppLang.en);
    late String other;
    await tester.runAsync(() async {
      other = (await state.createNote(title: 'List target')).id;
      await state.openNote('seed-welcome', autofocus: false);
      await state.openSecondaryNote(other);
    });
    final editor = state.session;
    await tester.pumpWidget(
      harness(
        state,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showExportSheet(context, noteId: other),
              child: const Text('Export target'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Export target'));
    await tester.pumpAndSettle();
    expect(find.text('Export this piece'), findsOneWidget);
    expect(state.session, same(editor));
    expect(state.current!.id, 'seed-welcome');
  });
}

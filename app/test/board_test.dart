import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart'
    show PointerScaleEvent, PointerScrollEvent, kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:this_note/src/app.dart';
import 'package:this_note/src/core/theme.dart';
import 'package:this_note/src/data/board_models.dart';
import 'package:this_note/src/data/models.dart';
import 'package:this_note/src/data/repository.dart';
import 'package:this_note/src/data/templates.dart';
import 'package:this_note/src/features/board/board_card.dart';
import 'package:this_note/src/features/board/board_chrome.dart';
import 'package:this_note/src/features/board/board_minimap.dart';
import 'package:this_note/src/features/board/board_page.dart';
import 'package:this_note/src/state/app_state.dart';
import 'package:this_note/src/state/board_controller.dart';

class _PausedBoardStore extends NoteStore {
  _PausedBoardStore(String path, {this.failFirstWrite = false})
    : super(rootOverride: path);

  final bool failFirstWrite;
  final firstWrite = Completer<void>();
  final resume = Completer<void>();
  int writes = 0;

  @override
  Future<void> persistBoards(List<Board> boards) async {
    final snapshot = boards
        .map((board) => Board.fromJson(board.toJson()))
        .toList();
    if (++writes == 1) {
      firstWrite.complete();
      await resume.future;
      if (failFirstWrite) throw const FileSystemException('Board write failed');
    }
    await super.persistBoards(snapshot);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const windowChannel = MethodChannel('window_manager');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, (call) async {
          if (call.method == 'isMaximized') return false;
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, null);
  });

  test('白板位置、连线、涂鸦都会落盘并在重启后恢复', () async {
    final temp = Directory.systemTemp.createTempSync('thisnote-board-');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });

    final store = NoteStore(rootOverride: temp.path);
    await store.init();

    final controller = BoardController(store);
    await controller.load();
    expect(controller.allBoard.isAll, isTrue);
    expect(controller.zones, isEmpty);

    final zone = controller.createBoard('小说');
    controller.addNotes(zone.id, ['a', 'b']);
    expect(zone.cards.keys, containsAll(['a', 'b']));
    // 自动排布不重叠。
    expect(zone.cards['a']!.rect.overlaps(zone.cards['b']!.rect), isFalse);

    expect(controller.addLink(zone.id, 'a', 'b'), isNotNull);
    // 同一对卡片不重复连线，也不允许连自己。
    expect(controller.addLink(zone.id, 'b', 'a'), isNull);
    expect(controller.addLink(zone.id, 'a', 'a'), isNull);

    controller.moveCard(zone.id, 'a', const Offset(120, 40));
    controller.setTint(zone.id, 'a', 'sage');
    controller.addStroke(
      zone.id,
      BoardStroke(
        id: 's1',
        color: 0xFF211E19,
        width: 2,
        points: const [Offset(0, 0), Offset(10, 10)],
      ),
    );
    await controller.flush();

    final reopened = BoardController(store);
    await reopened.load();
    final restored = reopened.byId(zone.id)!;
    expect(restored.name, '小说');
    expect(restored.cards['a']!.x, closeTo(120, 0.01));
    expect(restored.cards['a']!.tint, 'sage');
    expect(restored.links, hasLength(1));
    expect(restored.strokes, hasLength(1));

    // 笔记被彻底删除后，白板上不留孤儿卡片。
    reopened.pruneMissing({'b'});
    expect(restored.cards.keys, ['b']);
    expect(restored.links, isEmpty);

    controller.dispose();
    reopened.dispose();
  });

  test(
    'board flush joins an in-flight write and drains newer changes',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'thisnote-board-queue-',
      );
      final store = _PausedBoardStore(temp.path);
      final controller = BoardController(store);
      addTearDown(() async {
        controller.dispose();
        await temp.delete(recursive: true);
      });
      await store.init();
      await controller.load();
      final zone = controller.createBoard('First');
      final first = controller.flush();
      await store.firstWrite.future;
      controller.renameBoard(zone.id, 'Latest');
      final joined = controller.flush();
      expect(joined, same(first));
      store.resume.complete();

      expect(await joined, isTrue);
      expect(store.writes, 2);
      expect((await store.loadBoards()).last.name, 'Latest');
    },
  );

  test('a failed board flush reports failure and can be retried', () async {
    final temp = await Directory.systemTemp.createTemp('thisnote-board-retry-');
    final store = _PausedBoardStore(temp.path, failFirstWrite: true);
    final controller = BoardController(store);
    addTearDown(() async {
      controller.dispose();
      await temp.delete(recursive: true);
    });
    await store.init();
    await controller.load();
    controller.createBoard('Keep');
    final failed = controller.flush();
    await store.firstWrite.future;
    store.resume.complete();

    expect(await failed, isFalse);
    expect(await controller.flush(), isTrue);
    expect((await store.loadBoards()).last.name, 'Keep');
  });

  test('bulk board placement respects the padded grid and existing cards', () {
    final controller = BoardController(NoteStore());
    addTearDown(controller.dispose);
    final board = controller.createBoard('Placement');
    controller.addNotes(board.id, ['edge'], at: const Offset(222, -20));
    controller.addNotes(board.id, ['cross'], at: const Offset(490, 120));
    final ids = List.generate(2000, (i) => 'note-$i');
    controller.ensureCards(board.id, ids);

    expect(board.cards['edge']!.x, 222);
    expect(board.cards['cross']!.y, 120);
    expect(board.cards[ids[0]]!.rect.topLeft, Offset.zero);
    expect(board.cards[ids[1]]!.rect.topLeft, const Offset(0, 164));
    final placed = ids.map((id) => board.cards[id]!.rect).toSet();
    expect(placed, hasLength(ids.length));
    for (final rect in placed) {
      expect(rect.inflate(14).overlaps(board.cards['edge']!.rect), isFalse);
      expect(rect.inflate(14).overlaps(board.cards['cross']!.rect), isFalse);
    }
  });

  test('整理排布把卡片按顺序摆回无重叠的网格', () {
    final controller = BoardController(NoteStore());
    addTearDown(controller.dispose);
    final board = controller.createBoard('Arrange');
    const ids = ['a', 'b', 'c', 'd', 'e'];
    controller.addNotes(board.id, ids);
    for (final (index, id) in ids.indexed) {
      controller.moveCard(
        board.id,
        id,
        Offset(520.0 - index * 37, 900.0 - index * 53),
      );
    }
    controller.arrangeCards(board.id, ids);
    final rects = [for (final id in ids) board.cards[id]!.rect];
    // 原点取原来的左上角，5 张排成 3 列。
    expect(rects.first.topLeft, const Offset(372, 688));
    expect(rects[1].left - rects.first.left, closeTo(236, 0.01));
    expect(rects[3].top - rects.first.top, closeTo(164, 0.01));
    for (var i = 0; i < rects.length; i++) {
      for (var j = i + 1; j < rects.length; j++) {
        expect(rects[i].overlaps(rects[j]), isFalse);
      }
    }
  });

  testWidgets('新建区之后可以勾选文章加进白板', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final temp = Directory.systemTemp.createTempSync('thisnote-board-zone-');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });

    late AppState state;
    await tester.runAsync(() async {
      state = AppState(store: NoteStore(rootOverride: temp.path));
      await state.init();
      await state.updateSettings((s) => s.onboardingDone = true);
      state.setView('board');
    });

    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: state, child: const ThisNoteApp()),
    );
    await tester.pump(const Duration(milliseconds: 600));

    await tester.tap(find.text('新区'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField), '测试');
    await tester.pump();
    await tester.tap(find.text('创建'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('这个世界还是空的'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(BoardZonesBar),
        matching: find.text('添加文章'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(
      find.descendant(
        of: find.byType(BoardLibraryPanel),
        matching: find.text('此记，从一页纸开始'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('加入 1 篇'), findsOneWidget);

    await tester.tap(find.text('加入 1 篇'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(BoardLibraryPanel), findsNothing);
    expect(find.byType(BoardCardView), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 加入白板会写设置；先等写盘结束，避免测试收尾删目录时撞上异步写入。
    await tester.runAsync(state.persistSettingsNow);
    state.dispose();
  });

  testWidgets('点击卡片展开展区，再点一次进入编辑器', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final temp = Directory.systemTemp.createTempSync('thisnote-board-ui-');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });

    late AppState state;
    await tester.runAsync(() async {
      state = AppState(store: NoteStore(rootOverride: temp.path));
      await state.init();
      await state.updateSettings((s) => s.onboardingDone = true);
      state.setView('board');
    });

    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: state, child: const ThisNoteApp()),
    );
    await tester.pump(const Duration(milliseconds: 600));

    final cards = find.byType(BoardCardView);
    expect(cards, findsWidgets);
    expect(tester.takeException(), isNull, reason: 'board renders');

    await tester.tap(cards.first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(BoardShowcase), findsOneWidget);
    expect(state.current, isNull, reason: '第一次点击只展开展区');

    await tester.tap(find.text('再点一次，进入编辑'));
    await tester.pump();
    expect(find.byType(BoardShowcase), findsNothing, reason: '第二次点击收掉展区');

    // 读盘要走真实事件循环：反复让出时间，直到编辑器真的打开。
    for (var i = 0; i < 12 && state.current == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(state.current, isNotNull, reason: '第二次点击进入编辑器');

    state.dispose();
  });

  testWidgets('连线逐帧落墨，删除分段收束，快速重连和撤销互不干扰', (tester) async {
    final fixture = await _openBoard(tester);
    final from = fixture.cardCenter(fixture.from);
    final to = fixture.cardCenter(fixture.to);
    await _tool(tester, '连线：从一张卡片拖到另一张 (L)');
    final pen = await _dragPen(tester, from, to, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 110));
    expect(_inkPaths(tester, _preview), isNotEmpty);
    expect(
      tester.widget<BoardCardView>(fixture.card(fixture.to)).selected,
      isTrue,
    );
    await pen.up();
    await tester.pump();
    expect(fixture.board.links, hasLength(1));
    expect(_inkPaths(tester, _links), isEmpty);
    expect(_inkPaths(tester, _preview), isNotEmpty);

    await tester.pump(const Duration(milliseconds: 90));
    final writing = _inkPaths(tester, _links).first;
    await tester.pump(const Duration(milliseconds: 280));
    final written = _inkPaths(tester, _links).first;
    expect(writing.length, greaterThan(0));
    expect(writing.length, lessThan(written.length));
    expect(_inkPaths(tester, _preview), isEmpty);

    await _tool(tester, '选择与移动 (V)');
    final midpoint = fixture.canvasToGlobal(written.midpoint);
    await tester.tapAt(midpoint);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 170));
    final unlink = find.byTooltip('删除连线');
    expect(tester.getSize(unlink).width, greaterThanOrEqualTo(44));
    expect((tester.getCenter(unlink) - midpoint).distance, lessThan(1));
    await tester.tap(unlink);
    await tester.pump();
    expect(fixture.board.links, isEmpty);
    expect(_inkPaths(tester, _links), hasLength(2));
    await tester.pump(const Duration(milliseconds: 70));
    final split = _inkPaths(tester, _links);
    expect(split, hasLength(2));
    expect(split.first.length + split.last.length, lessThan(written.length));

    await _tool(tester, '连线：从一张卡片拖到另一张 (L)');
    final newPen = await _dragPen(tester, from, to);
    await newPen.up();
    await tester.pump();
    expect(fixture.board.links, hasLength(1), reason: '旧线退场时可立即重连');
    await tester.pump(const Duration(milliseconds: 370));
    expect(_inkPaths(tester, _links).first.length, closeTo(written.length, 1));

    await _tool(tester, '撤销');
    expect(fixture.board.links, isEmpty);
    await tester.pump(const Duration(milliseconds: 85));
    expect(_inkPaths(tester, _links).first.length, lessThan(written.length));
    await tester.pump(const Duration(milliseconds: 185));
    expect(_inkPaths(tester, _links), isEmpty);

    fixture.state.boards.addLink(fixture.board.id, fixture.from, fixture.to);
    await tester.pump();
    await _tool(tester, '橡皮：擦掉笔迹和连线 (E)');
    await tester.tapAt(midpoint - const Offset(30, 0));
    await tester.pump();
    expect(fixture.board.links, isEmpty);
    final erased = _inkPaths(tester, _links);
    expect(erased, hasLength(2));
    expect(erased.first.length, lessThan(erased.last.length));

    await tester.tap(find.text('手稿区'));
    await tester.pump();
    expect(_inkPaths(tester, _links), isEmpty, reason: '白板之间不会继承退场动画');
    await tester.runAsync(fixture.state.boards.flush);
    expect(tester.takeException(), isNull);
  });

  testWidgets('拖线磁吸避开重复连线，无效松手与指针取消都会收回草稿', (tester) async {
    final fixture = await _openBoard(tester);
    final from = fixture.cardCenter(fixture.from);
    final target = fixture.card(fixture.to);
    final to = tester.getTopLeft(target) - const Offset(8, -65);
    await _tool(tester, '连线：从一张卡片拖到另一张 (L)');
    final pen = await _dragPen(tester, from, to);
    final approach = _inkPaths(tester, _preview).first;
    await tester.pump(const Duration(milliseconds: 100));
    final snapped = _inkPaths(tester, _preview).first;
    expect(tester.widget<BoardCardView>(target).selected, isTrue);
    expect((snapped.end - approach.end).distance, greaterThan(10));
    await pen.cancel();
    await tester.pump();
    final fullDraft = _inkPaths(tester, _preview).first.length;
    await tester.pump(const Duration(milliseconds: 80));
    expect(_inkPaths(tester, _preview).first.length, lessThan(fullDraft));
    await tester.pump(const Duration(milliseconds: 110));
    expect(_inkPaths(tester, _preview), isEmpty);
    expect(fixture.board.links, isEmpty);

    final far = await _dragPen(tester, from, from + const Offset(235, 190));
    await far.up();
    await tester.pump();
    expect(_inkPaths(tester, _preview), isNotEmpty);
    await tester.pump(const Duration(milliseconds: 190));
    expect(_inkPaths(tester, _preview), isEmpty);
    expect(fixture.board.links, isEmpty);

    final loop = await _dragPen(tester, from, from);
    await loop.up();
    await tester.pump();
    expect(fixture.board.links, isEmpty);
    expect(_inkPaths(tester, _preview), isNotEmpty);
    await tester.pump(const Duration(milliseconds: 190));

    fixture.state.boards.addLink(fixture.board.id, fixture.from, fixture.to);
    await tester.pump();
    final duplicate = await _dragPen(
      tester,
      from,
      fixture.cardCenter(fixture.to),
    );
    expect(tester.widget<BoardCardView>(target).selected, isFalse);
    await duplicate.up();
    await tester.pump();
    expect(fixture.board.links, hasLength(1));
    expect(_inkPaths(tester, _preview), isNotEmpty);
    await tester.pump(const Duration(milliseconds: 190));

    fixture.state.boards.moveCard(
      fixture.board.id,
      fixture.overlap,
      fixture.board.cards[fixture.to]!.rect.topLeft,
    );
    fixture.state.boards.bringToFront(fixture.board.id, fixture.overlap);
    await tester.pump();
    final overlap = await _dragPen(
      tester,
      from,
      fixture.cardCenter(fixture.to),
    );
    expect(
      tester.widget<BoardCardView>(fixture.card(fixture.overlap)).selected,
      isTrue,
    );
    await overlap.up();
    await tester.pump();
    expect(
      fixture.board.links.map((link) => link.toId),
      contains(fixture.overlap),
    );
    await tester.runAsync(fixture.state.boards.flush);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏深色墨夜画布可拖动、缩放、点选，并遵循纸纹与减少动画设置', (tester) async {
    final fixture = await _openBoard(
      tester,
      size: const Size(390, 820),
      dark: true,
      reducedMotion: true,
    );
    final source = fixture.card(fixture.from);
    expect(tester.widget<BoardCardView>(source).paperTexture, isTrue);
    final paperGrain = find.descendant(
      of: source,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image == const AssetImage('assets/board/white-paper.webp'),
      ),
    );
    expect(paperGrain, findsOneWidget);
    expect(
      tester.widget<Text>(find.text('第一张手稿')).style!.color,
      AppPalette.light.ink,
    );
    final start = fixture.cardCenter(fixture.from);
    await tester.dragFrom(start, const Offset(12, 60));
    await tester.pump();
    expect(
      (fixture.cardCenter(fixture.from) - (start + const Offset(12, 60)))
          .distance,
      lessThan(1),
    );
    await tester.runAsync(
      () => fixture.state.updateSettings(
        (settings) => settings.paperTexture = false,
      ),
    );
    await tester.pump();
    expect(tester.widget<BoardCardView>(source).paperTexture, isFalse);
    expect(paperGrain, findsNothing);
    await _tool(tester, '连线：从一张卡片拖到另一张 (L)');
    final pen = await _dragPen(
      tester,
      fixture.cardCenter(fixture.from),
      fixture.cardCenter(fixture.to),
    );
    await pen.up();
    await tester.pump();
    expect(fixture.board.links, hasLength(1));
    expect(_inkPaths(tester, _preview), isEmpty);
    expect(_inkPaths(tester, _links), isNotEmpty);

    await _tool(tester, '选择与移动 (V)');
    await _tool(tester, '放大');
    final midpoint = fixture.canvasToGlobal(
      _inkPaths(tester, _links).first.midpoint,
    );
    await tester.tapAt(midpoint);
    await tester.pump();
    await tester.tap(find.byTooltip('删除连线'));
    await tester.pump();
    expect(fixture.board.links, isEmpty);
    expect(_inkPaths(tester, _links), isEmpty);
    await tester.runAsync(fixture.state.boards.flush);
    expect(tester.takeException(), isNull);
  });

  testWidgets('移出手稿时立即保存，纸张和关联线保留退场画面', (tester) async {
    final fixture = await _openBoard(tester);
    await tester.tap(find.text('手稿区'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    final zone = fixture.state.boards.zones.single;
    fixture.state.boards.addLink(zone.id, fixture.from, fixture.to);
    await tester.pump();
    await tester.tap(fixture.card(fixture.from));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 270));
    await tester.tap(find.text('移出白板'));
    await tester.pump();
    expect(zone.cards.containsKey(fixture.from), isFalse);
    expect(zone.links, isEmpty);
    expect(find.byType(BoardShowcase), findsOneWidget);
    expect(_inkPaths(tester, _links), isNotEmpty);
    await tester.pump(const Duration(milliseconds: 270));
    expect(find.byType(BoardShowcase), findsNothing);
    expect(_inkPaths(tester, _links), isEmpty);
    await tester.runAsync(fixture.state.boards.flush);
    expect(tester.takeException(), isNull);
  });

  testWidgets('鼠标点击带轻微手抖仍然展开展区，不会误挪卡片', (tester) async {
    final fixture = await _openBoard(tester);
    final card = fixture.card(fixture.from);
    final center = tester.getCenter(card);
    final before = fixture.board.cards[fixture.from]!.rect.topLeft;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: center);
    await mouse.down(center);
    await mouse.moveBy(const Offset(1, 1));
    await mouse.moveBy(const Offset(1, -1));
    await mouse.up();
    await mouse.removePointer();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));

    expect(find.byType(BoardShowcase), findsOneWidget);
    expect(fixture.board.cards[fixture.from]!.rect.topLeft, before);
    await tester.runAsync(fixture.state.boards.flush);
    expect(tester.takeException(), isNull);
  });

  testWidgets('白纸悬停抬起，拖动结束后回到落点', (tester) async {
    final fixture = await _openBoard(tester);
    final card = fixture.card(fixture.from);
    final face = find.descendant(
      of: card,
      matching: find.byType(BoardCardBody),
    );
    final rest = tester.getCenter(face);
    final outside = rest + const Offset(-150, -100);
    const delta = Offset(0, 40);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: outside);
    await mouse.moveTo(rest);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    final hover = tester.getCenter(face);
    expect(hover.dy, lessThan(rest.dy));

    await mouse.down(rest);
    await mouse.moveBy(delta);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 210));
    expect(tester.widget<BoardCardView>(card).dragging, isTrue);
    expect(tester.getCenter(face).dy, lessThan(hover.dy + delta.dy));

    await mouse.up();
    await mouse.moveTo(outside);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(tester.widget<BoardCardView>(card).dragging, isFalse);
    expect((tester.getCenter(face) - rest - delta).distance, lessThan(1));
    await mouse.removePointer();
    await tester.runAsync(fixture.state.boards.flush);
  });

  testWidgets('白板快拖后轻滑，按住画布立即停下，慢停也不会甩动', (tester) async {
    final fixture = await _openBoard(tester);
    final card = fixture.card(fixture.from);
    final start =
        tester.getTopLeft(find.byKey(const ValueKey(_links))) +
        const Offset(360, 90);
    final drag = await _moveCanvas(tester, start);
    final beforeRelease = tester.getCenter(card);
    await drag.up(timeStamp: const Duration(milliseconds: 104));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 70));
    final gliding = tester.getCenter(card);
    expect(gliding.dx, greaterThan(beforeRelease.dx + 5));

    final grab = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getCenter(card), gliding);
    await grab.up();
    final saved = fixture.canvasToGlobal(
      fixture.board.cards[fixture.from]!.rect.center,
    );
    expect(saved, gliding);

    final slowRelease = await _moveCanvas(tester, start);
    final atRest = tester.getCenter(card);
    await slowRelease.up(timeStamp: const Duration(milliseconds: 260));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.getCenter(card), atRest);
    await tester.runAsync(fixture.state.boards.flush);
  });

  testWidgets('滚轮缩放连续累积并锁住光标位置', (tester) async {
    final fixture = await _openBoard(tester);
    final card = fixture.card(fixture.from);
    final before = tester.getRect(card);
    final anchor =
        tester.getTopLeft(find.byKey(const ValueKey(_links))) +
        const Offset(315, 90);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    for (final dy in [-70.0, -70.0, 30.0]) {
      await tester.sendEventToBinding(
        PointerScrollEvent(
          kind: PointerDeviceKind.mouse,
          position: anchor,
          scrollDelta: Offset(0, dy),
        ),
      );
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    final halfway = tester.getRect(card);
    final factor = math.exp(110 * 0.0016);
    expect(halfway.width, greaterThan(before.width));
    expect(halfway.width, lessThan(before.width * factor));
    _expectAnchored(before, halfway, anchor);

    await tester.pump(const Duration(milliseconds: 160));
    final after = tester.getRect(card);
    expect(after.width, closeTo(before.width * factor, 0.1));
    _expectAnchored(before, after, anchor);
    expect(fixture.board.viewScale, closeTo(factor, 0.001));
    await tester.runAsync(fixture.state.boards.flush);
  });

  testWidgets('触屏捏合直到最后一指离开才滑动收尾', (tester) async {
    final fixture = await _openBoard(tester);
    final card = fixture.card(fixture.from);
    final anchor =
        tester.getTopLeft(find.byKey(const ValueKey(_links))) +
        const Offset(335, 130);
    final left = await tester.startGesture(anchor - const Offset(30, 0));
    final right = await tester.startGesture(anchor + const Offset(30, 0));
    for (var i = 1; i <= 12; i++) {
      await left.moveTo(
        anchor - Offset(30.0 + 3.0 * i, 0),
        timeStamp: Duration(milliseconds: 16 * i - 3),
      );
      await right.moveTo(
        anchor + Offset(30.0 + 3.0 * i, 0),
        timeStamp: Duration(milliseconds: 16 * i),
      );
    }
    await tester.pump();
    final beforeRelease = tester.getRect(card);
    await left.up(timeStamp: const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 38));
    expect(tester.getRect(card), beforeRelease);

    await right.up(timeStamp: const Duration(milliseconds: 236));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    final gliding = tester.getRect(card);
    expect(gliding.width, greaterThan(beforeRelease.width));
    _expectAnchored(beforeRelease, gliding, anchor);
    await tester.pump(const Duration(milliseconds: 220));
    final settled = tester.getRect(card);
    expect(
      settled.width,
      inInclusiveRange(gliding.width, beforeRelease.width * 1.10),
    );
    _expectAnchored(beforeRelease, settled, anchor);
    await tester.runAsync(fixture.state.boards.flush);
  });

  testWidgets('减少动画时平移直接停稳，缩放立即生效并守住上下限', (tester) async {
    final fixture = await _openBoard(tester, reducedMotion: true);
    final card = fixture.card(fixture.from);
    final start =
        tester.getTopLeft(find.byKey(const ValueKey(_links))) +
        const Offset(360, 90);
    final drag = await _moveCanvas(tester, start);
    final beforeRelease = tester.getCenter(card);
    await drag.up(timeStamp: const Duration(milliseconds: 104));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getCenter(card), beforeRelease);

    for (final (factor, limit) in [(9.0, 2.6), (0.01, 0.25)]) {
      await tester.sendEventToBinding(
        PointerScaleEvent(
          kind: PointerDeviceKind.trackpad,
          position: start,
          scale: factor,
        ),
      );
      await tester.pump();
      expect(fixture.board.viewScale, closeTo(limit, 0.001));
    }
    await tester.runAsync(fixture.state.boards.flush);
  });

  testWidgets('触控板缩小的尾段沿原焦点减速', (tester) async {
    final fixture = await _openBoard(tester);
    final card = fixture.card(fixture.from);
    final anchor =
        tester.getTopLeft(find.byKey(const ValueKey(_links))) +
        const Offset(335, 130);
    final trackpad = await tester.startGesture(
      anchor,
      kind: PointerDeviceKind.trackpad,
    );
    for (var i = 1; i <= 10; i++) {
      await trackpad.panZoomUpdate(
        anchor,
        scale: 1 - 0.035 * i,
        timeStamp: Duration(milliseconds: 16 * i),
      );
    }
    await tester.pump();
    final beforeRelease = tester.getRect(card);
    await trackpad.panZoomEnd(timeStamp: const Duration(milliseconds: 168));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 68));
    final gliding = tester.getRect(card);
    expect(gliding.width, lessThan(beforeRelease.width));
    _expectAnchored(beforeRelease, gliding, anchor);
    await tester.pump(const Duration(milliseconds: 220));
    await tester.runAsync(fixture.state.boards.flush);
  });
  testWidgets('拖动靠近另一张纸会吸附，参考线可见，撤销/重做还原位置', (tester) async {
    final fixture = await _openBoard(tester);
    final center = fixture.cardCenter(fixture.from);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: center);
    await mouse.down(center);
    await mouse.moveBy(const Offset(0, 19));
    await tester.pump();
    expect(_guideLines(tester), isNotEmpty, reason: '吸附时画出参考线');
    await mouse.up();
    await tester.pump();
    expect(fixture.board.cards[fixture.from]!.y, closeTo(156, 0.01));
    expect(fixture.board.cards[fixture.from]!.x, closeTo(38, 0.01));

    await tester.tap(find.byTooltip('撤销'));
    await tester.pump();
    expect(fixture.board.cards[fixture.from]!.y, closeTo(135, 0.01));
    await tester.tap(find.byTooltip('重做'));
    await tester.pump();
    expect(fixture.board.cards[fixture.from]!.y, closeTo(156, 0.01));
    await tester.runAsync(fixture.state.boards.flush);
    expect(tester.takeException(), isNull);
  });

  testWidgets('橡皮擦掉的笔迹可以撤销', (tester) async {
    final fixture = await _openBoard(tester);
    const world = Offset(280, 560);
    fixture.state.boards.addStroke(
      fixture.board.id,
      BoardStroke(
        id: 's1',
        color: 0xFF211E19,
        width: 4,
        points: const [Offset(280, 560), Offset(300, 560), Offset(320, 560)],
      ),
    );
    await tester.pump();
    await _tool(tester, '橡皮：擦掉笔迹和连线 (E)');
    expect(
      tester.widget<BoardToolbar>(find.byType(BoardToolbar)).tool,
      BoardTool.erase,
    );
    await tester.tapAt(fixture.canvasToGlobal(world));
    await tester.pump();
    expect(fixture.board.strokes, isEmpty);

    await tester.tap(find.byTooltip('撤销'));
    await tester.pump();
    expect(fixture.board.strokes.map((s) => s.id), ['s1']);
    await tester.runAsync(fixture.state.boards.flush);
  });

  testWidgets('右键菜单换纸色，并能撤销', (tester) async {
    final fixture = await _openBoard(tester);
    await tester.tapAt(
      fixture.cardCenter(fixture.from),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('换纸色…'), findsOneWidget);
    await tester.tap(find.text('换纸色…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('竹青'));
    await tester.pumpAndSettle();
    expect(fixture.board.cards[fixture.from]!.tint, 'sage');

    await tester.tap(find.byTooltip('撤销'));
    await tester.pump();
    expect(fixture.board.cards[fixture.from]!.tint, 'paper');
    await tester.runAsync(fixture.state.boards.flush);
  });

  testWidgets('键盘：Delete 删掉选中连线，撤销找回，V/L/P/E 切换工具', (tester) async {
    final fixture = await _openBoard(tester);
    fixture.state.boards.addLink(fixture.board.id, fixture.from, fixture.to);
    await tester.pump();
    final midpoint = fixture.canvasToGlobal(
      _inkPaths(tester, _links).first.midpoint,
    );
    await tester.tapAt(midpoint);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(fixture.board.links, isEmpty);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(fixture.board.links, hasLength(1));

    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pump();
    expect(
      tester.widget<BoardToolbar>(find.byType(BoardToolbar)).tool,
      BoardTool.link,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pump();
    expect(
      tester.widget<BoardToolbar>(find.byType(BoardToolbar)).tool,
      BoardTool.draw,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.pump();
    expect(
      tester.widget<BoardToolbar>(find.byType(BoardToolbar)).tool,
      BoardTool.select,
    );
    await tester.runAsync(fixture.state.boards.flush);
  });

  testWidgets('小地图可开关，拖动它移动视野', (tester) async {
    final fixture = await _openBoard(tester);
    // 内容范围很大时小地图默认出现：先关掉，再验证开关。
    if (find.byType(BoardMinimap).evaluate().isNotEmpty) {
      await tester.tap(find.byTooltip('小地图'));
      await tester.pump();
    }
    expect(find.byType(BoardMinimap), findsNothing);
    await tester.tap(find.byTooltip('小地图'));
    await tester.pump();
    expect(find.byType(BoardMinimap), findsOneWidget);
    final before = fixture.board.viewX;
    await tester.drag(find.byType(BoardMinimap), const Offset(60, 0));
    await tester.pump();
    expect(fixture.board.viewX, isNot(before));
    await tester.runAsync(fixture.state.boards.flush);
  });

  testWidgets('导出图片会排版并尝试保存', (tester) async {
    final fixture = await _openBoard(tester);
    await tester.tap(find.byTooltip('白板菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导出图片'));
    await tester.pump();
    expect(find.text('正在排版白板…'), findsOneWidget);
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    // 测试环境没有文件选择器插件，失败要被接住并提示，而不是留下进度层。
    expect(find.text('正在排版白板…'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.runAsync(fixture.state.boards.flush);
  });

  testWidgets('长按卡片在手机上打开底部菜单', (tester) async {
    final fixture = await _openBoard(tester, size: const Size(390, 820));
    final center = fixture.cardCenter(fixture.from);
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('移到最上层'), findsOneWidget);
    await tester.tap(find.text('移到最上层'));
    await tester.pumpAndSettle();
    expect(fixture.board.cards[fixture.from]!.z, 1);
    await tester.runAsync(fixture.state.boards.flush);
  });
}

Future<TestGesture> _moveCanvas(WidgetTester tester, Offset start) async {
  final drag = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
  for (var i = 1; i <= 6; i++) {
    await drag.moveTo(
      start + Offset(13.0 * i, 0),
      timeStamp: Duration(milliseconds: i * 16),
    );
  }
  await tester.pump();
  return drag;
}

void _expectAnchored(Rect before, Rect after, Offset anchor) {
  final factor = after.width / before.width;
  final expected = anchor + (before.center - anchor) * factor;
  expect((after.center - expected).distance, lessThan(0.5));
}

const _links = 'board-links-layer';
const _preview = 'board-link-preview';

class _BoardFixture {
  _BoardFixture(this.tester, this.state, this.from, this.to, this.overlap);

  final WidgetTester tester;
  final AppState state;
  final String from;
  final String to;
  final String overlap;

  Board get board => state.boards.allBoard;

  Finder card(String id) => find.byWidgetPredicate(
    (widget) => widget is BoardCardView && widget.note.id == id,
  );

  Offset cardCenter(String id) => tester.getCenter(card(id));

  Offset canvasToGlobal(Offset world) =>
      tester.getTopLeft(find.byKey(const ValueKey(_links))) +
      world * board.viewScale +
      Offset(board.viewX, board.viewY);
}

Future<_BoardFixture> _openBoard(
  WidgetTester tester, {
  Size size = const Size(1040, 740),
  bool dark = false,
  bool reducedMotion = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final temp = Directory.systemTemp.createTempSync('thisnote-board-motion-');
  late _BoardFixture fixture;
  await tester.runAsync(() async {
    final state = AppState(store: NoteStore(rootOverride: temp.path));
    await state.init();
    addTearDown(() async {
      await state.boards.flush();
      state.dispose();
      temp.deleteSync(recursive: true);
    });
    const template = NoteTemplate(
      id: 'manuscript',
      name: '手稿',
      description: '',
      kind: NoteKind.note,
      title: '手稿',
      delta: [
        {'insert': '暮色沿街慢慢落下，窗边还留着一点光。\n'},
      ],
    );
    final from = (await state.createNote(
      title: '第一张手稿',
      template: template,
    )).id;
    final to = (await state.createNote(title: '第二张手稿', template: template)).id;
    final overlap = (await state.createNote(
      title: '另一张手稿',
      template: template,
    )).id;
    fixture = _BoardFixture(tester, state, from, to, overlap);
    final all = fixture.board;
    final zone = state.boards.createBoard('手稿区');
    final mobile = size.width < 600;
    for (final board in [all, zone]) {
      state.boards.addNotes(board.id, [from, to, overlap]);
      state.boards.moveCard(board.id, from, const Offset(38, 135));
      state.boards.moveCard(board.id, to, const Offset(430, 156));
      state.boards.moveCard(board.id, overlap, const Offset(430, 455));
      state.boards.setView(
        board.id,
        mobile ? const Offset(8, 36) : const Offset(16, 14),
        mobile ? 0.54 : 1,
        mobile: mobile,
      );
      if (dark) state.boards.setBackground(board.id, 'night');
    }
    // Put the built-in welcome note outside the interaction area.
    for (final note in state.activeNotes.where(
      (note) => !all.cards.containsKey(note.id),
    )) {
      state.boards.addNotes(all.id, [note.id], at: const Offset(2100, 2100));
    }
  });
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: fixture.state,
      child: MaterialApp(
        theme: ThemeData(
          brightness: dark ? Brightness.dark : Brightness.light,
          extensions: [dark ? AppPalette.dark : AppPalette.light],
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(disableAnimations: reducedMotion),
          child: child!,
        ),
        home: const Scaffold(body: BoardPage()),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 80));
  await tester.pump(const Duration(milliseconds: 500));
  return fixture;
}

Future<void> _tool(WidgetTester tester, String tooltip) async {
  await tester.tap(find.byTooltip(tooltip));
  await tester.pump();
}

Future<TestGesture> _dragPen(
  WidgetTester tester,
  Offset from,
  Offset to, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final gesture = await tester.startGesture(from, kind: kind);
  await gesture.moveBy(const Offset(24, 0));
  await tester.pump();
  await gesture.moveTo(to);
  await tester.pump();
  return gesture;
}

class _InkCanvas extends TestRecordingCanvas {
  final paths = <_InkPath>[];

  @override
  void drawPath(Path path, Paint paint) {
    if (paint.maskFilter != null) return;
    for (final metric in path.computeMetrics()) {
      paths.add((
        length: metric.length,
        midpoint: metric.getTangentForOffset(metric.length / 2)!.position,
        end: metric.getTangentForOffset(metric.length)!.position,
      ));
    }
  }
}

typedef _InkPath = ({double length, Offset midpoint, Offset end});

List<_InkPath> _inkPaths(WidgetTester tester, String layer) {
  final finder = find.descendant(
    of: find.byKey(ValueKey(layer)),
    matching: find.byType(CustomPaint),
  );
  final canvas = _InkCanvas();
  tester
      .widget<CustomPaint>(finder)
      .painter!
      .paint(canvas, tester.getSize(finder));
  return canvas.paths;
}

class _LineCanvas extends TestRecordingCanvas {
  final lines = <(Offset, Offset)>[];

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    lines.add((p1, p2));
  }
}

List<(Offset, Offset)> _guideLines(WidgetTester tester) {
  final finder = find.descendant(
    of: find.byKey(const ValueKey('board-guides-layer')),
    matching: find.byType(CustomPaint),
  );
  final paint = tester
      .widgetList<CustomPaint>(finder)
      .firstWhere((widget) => widget.painter != null);
  final canvas = _LineCanvas();
  paint.painter!.paint(canvas, tester.getSize(finder.first));
  return canvas.lines;
}

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../data/board_models.dart';
import '../data/repository.dart';

/// 白板（"世界"）的读写与排布。
///
/// 单独成一个 ChangeNotifier：白板拖动、涂鸦都会频繁改状态，
/// 不该让整个 AppState 跟着重建。
class BoardController extends ChangeNotifier {
  BoardController(this._store);

  final NoteStore _store;
  final Uuid _uuid = const Uuid();

  List<Board> boards = [];
  Timer? _timer;
  bool _disposed = false;
  bool _dirty = false;
  Future<bool>? _saving;
  bool get hasPendingWrites => _dirty || _saving != null;

  /// 「全部」白板永远存在，只是用户从没动过它时里面什么都没有。
  Board get allBoard => boards.firstWhere(
    (b) => b.id == Board.allId,
    orElse: () => Board(id: Board.allId, name: '全部'),
  );

  /// 用户自己建的区，按创建时间排序。
  List<Board> get zones =>
      boards.where((b) => !b.isAll).toList(growable: false);

  Board? byId(String id) {
    for (final board in boards) {
      if (board.id == id) return board;
    }
    return null;
  }

  Future<void> load() async {
    final loaded = await _store.loadBoards();
    boards = [
      if (loaded.any((b) => b.isAll))
        loaded.firstWhere((b) => b.isAll)
      else
        Board(id: Board.allId, name: '全部'),
      ...loaded.where((b) => !b.isAll),
    ];
    _notify();
  }

  // ---------------------------------------------------------------------------
  // 区
  // ---------------------------------------------------------------------------

  Board createBoard(String name, {String background = 'paper'}) {
    final board = Board(
      id: _uuid.v4(),
      name: name.trim().isEmpty ? '新的世界' : name.trim(),
      background: background,
    );
    boards = [...boards, board];
    _touch();
    return board;
  }

  void renameBoard(String id, String name) {
    final board = byId(id);
    if (board == null || board.isAll) return;
    final next = name.trim();
    if (next.isEmpty || next == board.name) return;
    board.name = next;
    _touch();
  }

  void setBackground(String id, String background) {
    final board = byId(id);
    if (board == null || board.background == background) return;
    board.background = background;
    _touch();
  }

  void deleteBoard(String id) {
    final board = byId(id);
    if (board == null || board.isAll) return;
    boards = boards.where((b) => b.id != id).toList();
    _touch();
  }

  // ---------------------------------------------------------------------------
  // 卡片
  // ---------------------------------------------------------------------------

  /// 给还没有位置的笔记补一个空位。区里新加入的文章会落在最近的位置。
  void ensureCards(String boardId, Iterable<String> noteIds) {
    final board = byId(boardId);
    if (board == null) return;
    final missing = noteIds.where((id) => !board.cards.containsKey(id));
    if (missing.isEmpty) return;
    final grid = _BoardGrid(board);
    for (final id in missing) {
      final at = grid.next();
      board.cards[id] = BoardCard(noteId: id, x: at.dx, y: at.dy);
    }
    _touch();
  }

  /// 把笔记加进区里。[at] 是拖进白板时的落点（世界坐标）。
  void addNotes(String boardId, Iterable<String> noteIds, {Offset? at}) {
    final board = byId(boardId);
    if (board == null) return;
    var anchor = at;
    var changed = false;
    for (final id in noteIds) {
      if (board.cards.containsKey(id)) continue;
      final pos = anchor ?? autoPlace(board);
      board.cards[id] = BoardCard(noteId: id, x: pos.dx, y: pos.dy);
      // 一次加多篇时沿着一行铺开，间距和自动排布一致。
      anchor = pos + const Offset(kBoardCardWidth + _gap, 0);
      changed = true;
    }
    if (changed) _touch();
  }

  void removeNote(String boardId, String noteId) {
    final board = byId(boardId);
    if (board == null || board.cards.remove(noteId) == null) return;
    board.links.removeWhere((l) => l.fromId == noteId || l.toId == noteId);
    _touch();
  }

  void moveCard(String boardId, String noteId, Offset world) {
    final board = byId(boardId);
    final card = board?.cards[noteId];
    if (card == null) return;
    card.x = world.dx;
    card.y = world.dy;
    board!.updatedAt = DateTime.now();
    _touch();
  }

  void bringToFront(String boardId, String noteId) {
    final board = byId(boardId);
    final card = board?.cards[noteId];
    if (board == null || card == null) return;
    var top = 0;
    for (final c in board.cards.values) {
      top = math.max(top, c.z);
    }
    if (card.z == top && top != 0) return;
    card.z = top + 1;
    _touch();
  }

  void sendToBack(String boardId, String noteId) {
    final board = byId(boardId);
    final card = board?.cards[noteId];
    if (board == null || card == null) return;
    var bottom = 0;
    for (final c in board.cards.values) {
      bottom = math.min(bottom, c.z);
    }
    if (card.z == bottom && bottom != 0) return;
    card.z = bottom - 1;
    _touch();
  }

  void setCardZ(String boardId, String noteId, int z) {
    final board = byId(boardId);
    final card = board?.cards[noteId];
    if (board == null || card == null || card.z == z) return;
    card.z = z;
    _touch();
  }

  void setTint(String boardId, String noteId, String tint) {
    final board = byId(boardId);
    final card = board?.cards[noteId];
    if (board == null || card == null || card.tint == tint) return;
    card.tint = tint;
    board.updatedAt = DateTime.now();
    _touch();
  }

  /// 撤销 / 重做用：把卡片按原样放回去，保留位置、叠放与纸色。
  void restoreCard(String boardId, BoardCard card) {
    final board = byId(boardId);
    if (board == null) return;
    final existing = board.cards[card.noteId];
    if (existing != null) {
      existing
        ..x = card.x
        ..y = card.y
        ..z = card.z
        ..rotation = card.rotation
        ..tint = card.tint;
    } else {
      board.cards[card.noteId] = BoardCard(
        noteId: card.noteId,
        x: card.x,
        y: card.y,
        z: card.z,
        rotation: card.rotation,
        tint: card.tint,
      );
    }
    board.updatedAt = DateTime.now();
    _touch();
  }

  void restoreLink(String boardId, BoardLink link) {
    final board = byId(boardId);
    if (board == null) return;
    if (!board.cards.containsKey(link.fromId) ||
        !board.cards.containsKey(link.toId)) {
      return;
    }
    if (board.links.any((l) => l.id == link.id)) return;
    if (hasLink(boardId, link.fromId, link.toId)) return;
    board.links.add(
      BoardLink(id: link.id, fromId: link.fromId, toId: link.toId),
    );
    board.updatedAt = DateTime.now();
    _touch();
  }

  void restoreStroke(String boardId, BoardStroke stroke) {
    final board = byId(boardId);
    if (board == null) return;
    if (board.strokes.any((s) => s.id == stroke.id)) return;
    board.strokes.add(stroke);
    board.updatedAt = DateTime.now();
    _touch();
  }

  /// 一次挪多张卡片（整理排布、批量撤销），只触发一次重建。
  void moveCards(String boardId, Map<String, Offset> positions) {
    final board = byId(boardId);
    if (board == null) return;
    var changed = false;
    for (final entry in positions.entries) {
      final card = board.cards[entry.key];
      if (card == null) continue;
      if (card.x == entry.value.dx && card.y == entry.value.dy) continue;
      card.x = entry.value.dx;
      card.y = entry.value.dy;
      changed = true;
    }
    if (!changed) return;
    board.updatedAt = DateTime.now();
    _touch();
  }

  /// 按阅读顺序把卡片摆回整齐的网格，原点取这批卡片原来的左上角。
  void arrangeCards(String boardId, List<String> orderedIds) {
    final board = byId(boardId);
    if (board == null) return;
    final ids = orderedIds
        .where((id) => board.cards.containsKey(id))
        .toList(growable: false);
    if (ids.isEmpty) return;
    final origin = contentBounds(boardId, ids)?.topLeft ?? Offset.zero;
    final columns = math.sqrt(ids.length).ceil().clamp(1, 4);
    var changed = false;
    for (final (index, id) in ids.indexed) {
      final card = board.cards[id]!;
      final x = origin.dx + (index % columns) * _stepX;
      final y = origin.dy + (index ~/ columns) * _stepY;
      if (card.x == x && card.y == y) continue;
      card.x = x;
      card.y = y;
      changed = true;
    }
    if (!changed) return;
    board.updatedAt = DateTime.now();
    _touch();
  }

  /// 清掉已经不存在的笔记留下的位置与连线。
  void pruneMissing(Set<String> existing) {
    var changed = false;
    for (final board in boards) {
      final gone = board.cards.keys.where((id) => !existing.contains(id));
      if (gone.isEmpty) continue;
      for (final id in gone.toList()) {
        board.cards.remove(id);
      }
      board.links.removeWhere(
        (l) =>
            !board.cards.containsKey(l.fromId) ||
            !board.cards.containsKey(l.toId),
      );
      changed = true;
    }
    if (changed) _touch();
  }

  // ---------------------------------------------------------------------------
  // 连线与涂鸦
  // ---------------------------------------------------------------------------

  bool hasLink(String boardId, String fromId, String toId) {
    final board = byId(boardId);
    if (board == null) return false;
    return board.links.any(
      (l) =>
          (l.fromId == fromId && l.toId == toId) ||
          (l.fromId == toId && l.toId == fromId),
    );
  }

  String? addLink(String boardId, String fromId, String toId) {
    final board = byId(boardId);
    if (board == null || fromId == toId) return null;
    if (!board.cards.containsKey(fromId) || !board.cards.containsKey(toId)) {
      return null;
    }
    if (hasLink(boardId, fromId, toId)) return null;
    final link = BoardLink(id: _uuid.v4(), fromId: fromId, toId: toId);
    board.links.add(link);
    _touch();
    return link.id;
  }

  void removeLink(String boardId, String linkId) {
    final board = byId(boardId);
    if (board == null) return;
    final before = board.links.length;
    board.links.removeWhere((l) => l.id == linkId);
    if (board.links.length != before) _touch();
  }

  void addStroke(String boardId, BoardStroke stroke) {
    final board = byId(boardId);
    if (board == null) return;
    board.strokes.add(stroke);
    _touch();
  }

  void removeStroke(String boardId, String strokeId) {
    final board = byId(boardId);
    if (board == null) return;
    final before = board.strokes.length;
    board.strokes.removeWhere((s) => s.id == strokeId);
    if (board.strokes.length != before) _touch();
  }

  void clearStrokes(String boardId) {
    final board = byId(boardId);
    if (board == null || board.strokes.isEmpty) return;
    board.strokes.clear();
    _touch();
  }

  void clearLinks(String boardId) {
    final board = byId(boardId);
    if (board == null || board.links.isEmpty) return;
    board.links.clear();
    _touch();
  }

  // ---------------------------------------------------------------------------
  // 视口
  // ---------------------------------------------------------------------------

  void setView(
    String boardId,
    Offset offset,
    double scale, {
    required bool mobile,
  }) {
    final board = byId(boardId);
    if (board == null) return;
    board.viewX = offset.dx;
    board.viewY = offset.dy;
    board.viewScale = scale;
    board.viewMobile = mobile;
    board.hasView = true;
    _dirty = true;
    _schedule();
  }

  // ---------------------------------------------------------------------------
  // 排布
  // ---------------------------------------------------------------------------

  static const double _gap = 28;
  static const double _stepX = kBoardCardWidth + _gap;
  static const double _stepY = kBoardCardHeight + _gap;

  /// 按阅读顺序找第一个没被占用的格子。已有的卡片不会被动。
  Offset autoPlace(Board board) => _BoardGrid(board).next();

  /// 所有卡片围成的范围，用来「适应屏幕」。
  Rect? contentBounds(String boardId, Iterable<String> noteIds) {
    final board = byId(boardId);
    if (board == null) return null;
    Rect? bounds;
    for (final id in noteIds) {
      final card = board.cards[id];
      if (card == null) continue;
      bounds = bounds == null ? card.rect : bounds.expandToInclude(card.rect);
    }
    return bounds;
  }

  // ---------------------------------------------------------------------------
  // 落盘
  // ---------------------------------------------------------------------------

  void _touch() {
    _dirty = true;
    _notify();
    _schedule();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 700), () {
      _timer = null;
      unawaited(flush());
    });
  }

  Future<bool> flush() {
    _timer?.cancel();
    _timer = null;
    return _saving ??= _flushChanges().whenComplete(() {
      _saving = null;
    });
  }

  Future<bool> _flushChanges() async {
    while (_dirty) {
      _dirty = false;
      try {
        await _store.persistBoards(boards);
      } catch (_) {
        _dirty = true;
        return false;
      }
    }
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

class _BoardGrid {
  _BoardGrid(Board board) {
    for (final card in board.cards.values) {
      final rect = card.rect;
      if (!rect.isFinite) continue;
      // Shift by half the gap so each padded placement cell is a grid tile.
      // The tile at an exact right or bottom edge does not overlap the card.
      final firstColumn = math.max(
        0,
        ((rect.left + _padding) / _stepX).floor(),
      );
      final lastColumn = math.min(
        _columns - 1,
        ((rect.right + _padding) / _stepX).ceil() - 1,
      );
      final firstRow = math.max(0, ((rect.top + _padding) / _stepY).floor());
      final lastRow = ((rect.bottom + _padding) / _stepY).ceil() - 1;
      for (var row = firstRow; row <= lastRow; row++) {
        for (var column = firstColumn; column <= lastColumn; column++) {
          _occupied.add(row * _columns + column);
        }
      }
    }
  }

  static const _columns = 4;
  static const _stepX = kBoardCardWidth + BoardController._gap;
  static const _stepY = kBoardCardHeight + BoardController._gap;
  static const _padding = BoardController._gap / 2;

  final Set<int> _occupied = {};
  int _next = 0;

  Offset next() {
    while (_occupied.contains(_next)) {
      _next++;
    }
    final index = _next++;
    return Offset(index % _columns * _stepX, index ~/ _columns * _stepY);
  }
}

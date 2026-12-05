import 'dart:ui';

/// 白板卡片的固定尺寸（世界坐标）。
const double kBoardCardWidth = 208;
const double kBoardCardHeight = 136;

/// 一篇文章在某个白板上的摆放位置。
class BoardCard {
  BoardCard({
    required this.noteId,
    required this.x,
    required this.y,
    this.rotation = 0,
    this.z = 0,
    this.tint = 'paper',
  });

  final String noteId;
  double x;
  double y;

  /// 轻微倾斜，让手摆的卡片有点纸片感；自动排布时为 0。
  double rotation;

  /// 叠放次序，大的在上。
  int z;

  /// 纸色：'paper' 素白 / 'cream' 米黄 / 'sage' 竹青 / 'rose' 藕荷 /
  /// 'blue' 黛蓝。只影响纸面底色，字始终是墨色。
  String tint;

  Rect get rect =>
      Rect.fromLTWH(x, y, kBoardCardWidth, kBoardCardHeight);

  Map<String, dynamic> toJson() => {
        'id': noteId,
        'x': double.parse(x.toStringAsFixed(2)),
        'y': double.parse(y.toStringAsFixed(2)),
        'r': double.parse(rotation.toStringAsFixed(3)),
        'z': z,
        if (tint != 'paper') 'tint': tint,
      };

  factory BoardCard.fromJson(Map<String, dynamic> j) => BoardCard(
        noteId: (j['id'] as String?) ?? '',
        x: ((j['x'] as num?) ?? 0).toDouble(),
        y: ((j['y'] as num?) ?? 0).toDouble(),
        rotation: ((j['r'] as num?) ?? 0).toDouble(),
        z: (j['z'] as num?)?.toInt() ?? 0,
        tint: (j['tint'] as String?) ?? 'paper',
      );
}

/// 卡片与卡片之间的一条连线。
class BoardLink {
  BoardLink({
    required this.id,
    required this.fromId,
    required this.toId,
  });

  final String id;
  final String fromId;
  final String toId;

  Map<String, dynamic> toJson() => {
        'id': id,
        'from': fromId,
        'to': toId,
      };

  factory BoardLink.fromJson(Map<String, dynamic> j) => BoardLink(
        id: (j['id'] as String?) ?? '',
        fromId: (j['from'] as String?) ?? '',
        toId: (j['to'] as String?) ?? '',
      );
}

/// 一笔涂鸦。
class BoardStroke {
  BoardStroke({
    required this.id,
    required this.color,
    required this.width,
    required this.points,
  });

  final String id;

  /// ARGB 整数，直接存颜色值，换主题时笔迹保持原样。
  final int color;
  final double width;
  final List<Offset> points;

  Map<String, dynamic> toJson() => {
        'id': id,
        'c': color,
        'w': width,
        'p': [
          for (final p in points) ...[p.dx, p.dy],
        ],
      };

  factory BoardStroke.fromJson(Map<String, dynamic> j) {
    final flat = (j['p'] as List?) ?? const [];
    final points = <Offset>[];
    for (var i = 0; i + 1 < flat.length; i += 2) {
      final x = flat[i];
      final y = flat[i + 1];
      if (x is num && y is num) {
        points.add(Offset(x.toDouble(), y.toDouble()));
      }
    }
    return BoardStroke(
      id: (j['id'] as String?) ?? '',
      color: (j['c'] as num?)?.toInt() ?? 0xFF211E19,
      width: ((j['w'] as num?) ?? 2).toDouble(),
      points: points,
    );
  }
}

/// 一个白板（"世界"）。
///
/// [Board.allId] 是隐式的「全部」白板：它的卡片集合永远等于当前所有未删除的
/// 笔记，这里只保存位置、连线、涂鸦和视口。
class Board {
  Board({
    required this.id,
    required this.name,
    this.background = 'paper',
    Map<String, BoardCard>? cards,
    List<BoardLink>? links,
    List<BoardStroke>? strokes,
    this.viewX = 0,
    this.viewY = 0,
    this.viewScale = 1,
    this.viewMobile = false,
    this.hasView = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : cards = cards ?? <String, BoardCard>{},
        links = links ?? <BoardLink>[],
        strokes = strokes ?? <BoardStroke>[],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  static const allId = '__all__';

  final String id;
  String name;

  /// 'paper' 宣纸 / 'night' 墨夜 / 'blank' 素白
  String background;
  final Map<String, BoardCard> cards;
  final List<BoardLink> links;
  final List<BoardStroke> strokes;

  double viewX;
  double viewY;
  double viewScale;

  /// 保存这个视口时是手机还是桌面界面。换一种界面打开时不要沿用它，
  /// 否则桌面上的缩放会把卡片挤出手机屏幕。
  bool viewMobile;

  /// 没有保存过视口时用默认的居中视图，不要覆盖它。
  bool hasView;

  final DateTime createdAt;
  DateTime updatedAt;

  bool get isAll => id == allId;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'background': background,
        'cards': cards.values.map((e) => e.toJson()).toList(),
        'links': links.map((e) => e.toJson()).toList(),
        'strokes': strokes.map((e) => e.toJson()).toList(),
        'view': hasView
            ? {
                'x': double.parse(viewX.toStringAsFixed(1)),
                'y': double.parse(viewY.toStringAsFixed(1)),
                's': double.parse(viewScale.toStringAsFixed(3)),
                'm': viewMobile,
              }
            : null,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory Board.fromJson(Map<String, dynamic> j) {
    final cards = <String, BoardCard>{};
    for (final raw in (j['cards'] as List?) ?? const []) {
      if (raw is! Map) continue;
      final card = BoardCard.fromJson(raw.cast<String, dynamic>());
      if (card.noteId.isEmpty) continue;
      cards[card.noteId] = card;
    }
    final view = j['view'];
    return Board(
      id: (j['id'] as String?) ?? '',
      name: (j['name'] as String?) ?? '',
      background: (j['background'] as String?) ?? 'paper',
      cards: cards,
      links: ((j['links'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => BoardLink.fromJson(e.cast<String, dynamic>()))
          .where((e) => e.id.isNotEmpty && e.fromId.isNotEmpty && e.toId.isNotEmpty)
          .toList(),
      strokes: ((j['strokes'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => BoardStroke.fromJson(e.cast<String, dynamic>()))
          .where((e) => e.id.isNotEmpty && e.points.isNotEmpty)
          .toList(),
      viewX: view is Map ? ((view['x'] as num?) ?? 0).toDouble() : 0,
      viewY: view is Map ? ((view['y'] as num?) ?? 0).toDouble() : 0,
      viewScale: view is Map ? ((view['s'] as num?) ?? 1).toDouble() : 1,
      viewMobile: view is Map && (view['m'] as bool?) == true,
      hasView: view is Map,
      createdAt: DateTime.tryParse(j['createdAt'] as String? ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}

/// 文章上的手写墨迹。
///
/// 每一笔落笔时会记下那一行在正文里的版面坐标（[InkFrame]），之后正文增删、
/// 换字号、改窗口宽度都不会再重算这个坐标——墨迹钉在纸面上，不会被文字
/// 推着走。点坐标仍然按落笔时的行框归一化，所以笔迹轮廓不依赖屏幕尺寸。
///
/// 导出长图没有编辑器版面可用，仍按 [InkStroke.anchor] 找回原来那一行，
/// 再按导出排版的行宽 / 行高缩放，批注继续贴着当初那句话。
library;

import 'dart:math' as math;
import 'dart:ui' show Offset;

enum InkBrush {
  pen('pen'),
  pencil('pencil'),
  marker('marker');

  const InkBrush(this.key);

  final String key;

  static InkBrush fromKey(Object? value) => values.firstWhere(
    (brush) => brush.key == value,
    orElse: () => InkBrush.pen,
  );
}

enum InkTool { hand, pen, pencil, marker, eraser }

class InkPoint {
  const InkPoint(this.x, this.y, this.w);

  /// 相对字头的横向偏移，单位为行宽。
  final double x;

  /// 相对行顶的纵向偏移，单位为行高。
  final double y;

  /// 笔宽，单位为行高。
  final double w;

  List<double> toJson() => [_r(x), _r(y), _r(w)];

  static InkPoint fromJson(Object? json) {
    if (json is! List || json.length < 3) return const InkPoint(0, 0, 0.1);
    return InkPoint(
      _d(json[0]),
      _d(json[1]),
      _d(json[2]).clamp(0.002, 3.0).toDouble(),
    );
  }
}

/// 落笔那一行在正文排版里的位置与尺度，使用正文内容坐标（不是屏幕坐标）。
class InkFrame {
  const InkFrame(this.origin, this.width, this.height);

  /// 字头左上角。
  final Offset origin;
  final double width;
  final double height;

  Offset point(InkPoint point) =>
      origin + Offset(point.x * width, point.y * height);

  double strokeWidth(InkPoint point) => math.max(0.5, point.w * height);

  List<double> toJson() => [
    _r(origin.dx),
    _r(origin.dy),
    _r(width),
    _r(height),
  ];

  static InkFrame? fromJson(Object? json) {
    if (json is! List || json.length < 4) return null;
    final x = _d(json[0]);
    final y = _d(json[1]);
    final width = _d(json[2]);
    final height = _d(json[3]);
    if (width <= 0 || height <= 0) return null;
    return InkFrame(Offset(x, y), width, height);
  }
}

class InkStroke {
  InkStroke({
    required this.anchor,
    required this.points,
    required this.color,
    required this.brush,
    this.frame,
  });

  /// 落笔处对应的文档字符偏移。只在导出长图时用来找回原句；
  /// 编辑器里的位置完全由 [frame] 决定。
  int anchor;
  final List<InkPoint> points;

  /// ARGB。
  final int color;
  final InkBrush brush;

  /// 落笔时的版面坐标。为空表示这是旧版存档，编辑器首次绘制时会补上。
  InkFrame? frame;

  Map<String, dynamic> toJson() => {
    'a': anchor,
    'c': color,
    'b': brush.key,
    'p': [for (final point in points) point.toJson()],
    if (frame != null) 'f': frame!.toJson(),
  };

  static InkStroke? fromJson(Object? json) {
    if (json is! Map) return null;
    final raw = json['p'];
    if (raw is! List || raw.isEmpty) return null;
    return InkStroke(
      anchor: json['a'] is int ? json['a'] as int : 0,
      color: json['c'] is int ? json['c'] as int : 0xFF211E19,
      brush: InkBrush.fromKey(json['b']),
      points: [for (final item in raw) InkPoint.fromJson(item)],
      frame: InkFrame.fromJson(json['f']),
    );
  }
}

List<InkStroke> inkStrokesFromJson(Object? json) {
  if (json is! List) return const [];
  return [for (final item in json) ?InkStroke.fromJson(item)];
}

/// 找到 [anchor] 落在哪一行。[starts] 是每行开头的文档偏移，升序。
int inkLineIndexFor(List<int> starts, int anchor) {
  if (starts.isEmpty) return -1;
  var index = 0;
  for (var i = 0; i < starts.length; i++) {
    if (starts[i] <= anchor) {
      index = i;
    } else {
      break;
    }
  }
  return index;
}

double _d(Object? value) => value is num ? value.toDouble() : 0;

double _r(double value) {
  final rounded = (value * 10000).round() / 10000;
  return rounded == 0 ? 0 : rounded;
}

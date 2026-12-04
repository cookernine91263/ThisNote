/// 文章上的手写墨迹。
///
/// 坐标不是固定像素，而是相对「落笔那一行的字头」归一化：
/// x 除以行宽，y 与笔宽除以行高。换字号、换版面（长图导出）时，
/// 墨迹会跟着那一行字一起缩放、移动，而不是钉死在某个像素坐标上。
library;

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

class InkStroke {
  InkStroke({
    required this.anchor,
    required this.points,
    required this.color,
    required this.brush,
  });

  /// 落笔处对应的文档字符偏移。文字增删时它会跟着内容一起挪。
  int anchor;
  final List<InkPoint> points;

  /// ARGB。
  final int color;
  final InkBrush brush;

  Map<String, dynamic> toJson() => {
    'a': anchor,
    'c': color,
    'b': brush.key,
    'p': [for (final point in points) point.toJson()],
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

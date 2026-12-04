import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'ink_models.dart';

/// 一笔墨迹落在这块版面上的位置与尺度。
class InkFrame {
  const InkFrame(this.origin, this.width, this.height);

  /// 落笔那一行「字头」的左上角，控件局部坐标。
  final Offset origin;
  final double width;
  final double height;

  Offset point(InkPoint point) =>
      origin + Offset(point.x * width, point.y * height);

  double strokeWidth(InkPoint point) => math.max(0.5, point.w * height);
}

void paintInkStrokes(
  Canvas canvas,
  Iterable<InkStroke> strokes,
  InkFrame? Function(int anchor) frameAt,
) {
  for (final stroke in strokes) {
    final frame = frameAt(stroke.anchor);
    if (frame == null) continue;
    paintInkStroke(canvas, stroke, frame);
  }
}

/// 把一笔画到画布上。钢笔是变宽实心轮廓，铅笔带一点颗粒，
/// 马克笔是等宽半透明。
void paintInkStroke(Canvas canvas, InkStroke stroke, InkFrame frame) {
  final points = stroke.points;
  if (points.isEmpty) return;
  final color = Color(stroke.color);
  if (stroke.brush == InkBrush.marker) {
    _paintMarker(canvas, stroke, frame, color);
    return;
  }
  final offsets = [for (final point in points) frame.point(point)];
  final widths = [for (final point in points) frame.strokeWidth(point)];
  if (points.length == 1) {
    canvas.drawCircle(offsets.first, widths.first / 2, Paint()..color = color);
    return;
  }
  final path = _outlinePath(offsets, widths);
  if (stroke.brush == InkBrush.pencil) {
    final paint = Paint()..color = color.withValues(alpha: 0.82);
    canvas.drawPath(path, paint);
    _paintGraphite(canvas, stroke, offsets, widths, color);
    return;
  }
  final paint = Paint()..color = color;
  canvas.drawPath(path, paint);
  // 两头的圆帽：轮廓两端是平的，补上就顺手了。
  canvas.drawCircle(offsets.first, widths.first / 2, paint);
  canvas.drawCircle(offsets.last, widths.last / 2, paint);
}

void _paintMarker(
  Canvas canvas,
  InkStroke stroke,
  InkFrame frame,
  Color color,
) {
  final points = stroke.points;
  final offsets = [for (final point in points) frame.point(point)];
  final width = frame.strokeWidth(points.first);
  final paint = Paint()
    ..color = color.withValues(alpha: 0.30)
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  if (offsets.length == 1) {
    canvas.drawCircle(offsets.first, width / 2, Paint()..color = paint.color);
    return;
  }
  canvas.drawPath(_centerlinePath(offsets), paint);
}

/// 沿笔迹左右各偏移半个笔宽，连成一条闭合轮廓。两侧都用二次曲线
/// 抹平折角，快速画圆时不会出现一格一格的切边。
Path _outlinePath(List<Offset> points, List<double> widths) {
  final count = points.length;
  final left = <Offset>[];
  final right = <Offset>[];
  var lastNormal = const Offset(0, 1);
  for (var i = 0; i < count; i++) {
    final prev = points[math.max(0, i - 1)];
    final next = points[math.min(count - 1, i + 1)];
    final dx = next.dx - prev.dx;
    final dy = next.dy - prev.dy;
    final length = math.sqrt(dx * dx + dy * dy);
    final normal = length < 1e-4
        ? lastNormal
        : Offset(-dy / length, dx / length);
    lastNormal = normal;
    final radius = widths[i] / 2;
    left.add(points[i] + normal * radius);
    right.add(points[i] - normal * radius);
  }
  final path = Path()..moveTo(left.first.dx, left.first.dy);
  _addSmoothSide(path, left);
  path.lineTo(right.last.dx, right.last.dy);
  _addSmoothSide(path, right.reversed.toList());
  path.close();
  return path;
}

void _addSmoothSide(Path path, List<Offset> side) {
  if (side.length < 2) return;
  for (var i = 1; i < side.length; i++) {
    final mid = Offset(
      (side[i - 1].dx + side[i].dx) / 2,
      (side[i - 1].dy + side[i].dy) / 2,
    );
    path.quadraticBezierTo(side[i - 1].dx, side[i - 1].dy, mid.dx, mid.dy);
  }
  final last = side.last;
  path.lineTo(last.dx, last.dy);
}

Path _centerlinePath(List<Offset> points) {
  final path = Path()..moveTo(points.first.dx, points.first.dy);
  if (points.length < 3) {
    path.lineTo(points.last.dx, points.last.dy);
    return path;
  }
  for (var i = 1; i < points.length - 1; i++) {
    final mid = Offset(
      (points[i].dx + points[i + 1].dx) / 2,
      (points[i].dy + points[i + 1].dy) / 2,
    );
    path.quadraticBezierTo(points[i].dx, points[i].dy, mid.dx, mid.dy);
  }
  path.lineTo(points.last.dx, points.last.dy);
  return path;
}

/// 铅笔的颗粒感：沿笔画稀疏地点一些深浅不一的小点，不要太多，
/// 否则低端机会掉帧。
void _paintGraphite(
  Canvas canvas,
  InkStroke stroke,
  List<Offset> points,
  List<double> widths,
  Color color,
) {
  var seed = 0x9E3779B9 ^ stroke.color;
  final paint = Paint();
  for (var i = 0; i < points.length; i += 3) {
    seed = (seed * 1664525 + 1013904223) & 0x7FFFFFFF;
    final jx = ((seed >> 8) & 0xFF) / 255 - 0.5;
    final jy = ((seed >> 16) & 0xFF) / 255 - 0.5;
    final width = widths[i].clamp(0.8, 40.0).toDouble();
    paint.color = color.withValues(alpha: 0.16);
    canvas.drawCircle(
      points[i] + Offset(jx * width * 0.55, jy * width * 0.55),
      math.max(0.35, width * 0.13),
      paint,
    );
  }
}

/// 橡皮：把一笔按圆擦头切开，返回保留下来的几段。没碰到时返回 null。
List<List<InkPoint>>? splitInkPointsAt(
  InkStroke stroke,
  InkFrame frame,
  Offset center,
  double radius,
) {
  final points = stroke.points;
  final hit = <bool>[];
  var touched = false;
  for (final point in points) {
    final width = frame.strokeWidth(point);
    final distance = (frame.point(point) - center).distance;
    final erased = distance <= radius + width / 2;
    hit.add(erased);
    touched |= erased;
  }
  if (!touched) return null;
  final segments = <List<InkPoint>>[];
  var run = <InkPoint>[];
  for (var i = 0; i < points.length; i++) {
    if (hit[i]) {
      if (run.isNotEmpty) {
        segments.add(run);
        run = <InkPoint>[];
      }
    } else {
      run.add(points[i]);
    }
  }
  if (run.isNotEmpty) segments.add(run);
  return segments;
}

/// 起笔后的采样器：One Euro 平滑 + 速度/压感定笔宽 + 交点插值 + 收笔渐细。
class InkStrokeBuilder {
  InkStrokeBuilder({
    required this.brush,
    required this.size,
    required this.anchor,
    required this.color,
    required this.frame,
  });

  final InkBrush brush;
  final double size;
  final int anchor;
  final int color;
  final InkFrame frame;

  final _filter = _OneEuroFilter();
  final List<Offset> _points = [];
  final List<double> _widths = [];
  Offset _last = Offset.zero;
  int _lastMs = 0;
  double _width = 0;
  bool _ready = false;

  bool get isEmpty => _points.isEmpty;

  void begin(
    Offset position,
    PointerDeviceKind kind,
    double pressure,
    Duration time,
  ) {
    _filter.reset(position);
    _last = position;
    _lastMs = time.inMilliseconds;
    final target = _targetWidth(0, pressure, kind);
    // 马克笔是等宽的，起笔不收细，否则整笔都会被按第一点画细。
    _width = brush == InkBrush.marker ? target : target * 0.55;
    _ready = true;
    _add(position, _width, force: true);
  }

  void extend(
    Offset position,
    PointerDeviceKind kind,
    double pressure,
    Duration time,
  ) {
    if (!_ready) return;
    final now = time.inMilliseconds;
    final dt = math.max(1, now - _lastMs);
    final filtered = _filter.filter(position, dt / 1000);
    final speed = (filtered - _last).distance / dt;
    final distance = (filtered - _last).distance;
    if (distance < 0.65) return;
    final target = _targetWidth(speed, pressure, kind);
    _width += (target - _width) * 0.32;
    _lastMs = now;
    if (distance > 7) {
      // 快速甩笔时事件之间会断开，补几段等距点，轮廓才连得上。
      final steps = (distance / 6).ceil();
      final start = _last;
      final startWidth = _widths.isEmpty ? _width : _widths.last;
      for (var i = 1; i < steps; i++) {
        final t = i / steps;
        _add(
          Offset.lerp(start, filtered, t)!,
          startWidth + (_width - startWidth) * t,
          force: true,
        );
      }
    }
    _add(filtered, _width, force: true);
    _last = filtered;
  }

  /// 当前草稿，画到屏幕上用。
  InkStroke? draft() {
    if (_points.isEmpty) return null;
    return InkStroke(
      anchor: anchor,
      color: color,
      brush: brush,
      points: [
        for (var i = 0; i < _points.length; i++)
          InkPoint(
            _points[i].dx / _safe(frame.width),
            _points[i].dy / _safe(frame.height),
            _widths[i] / _safe(frame.height),
          ),
      ],
    );
  }

  InkStroke? finish() {
    if (_points.isEmpty) return null;
    _taper();
    final stroke = InkStroke(
      anchor: anchor,
      color: color,
      brush: brush,
      points: [
        for (var i = 0; i < _points.length; i++)
          InkPoint(
            _points[i].dx / _safe(frame.width),
            _points[i].dy / _safe(frame.height),
            _widths[i] / _safe(frame.height),
          ),
      ],
    );
    _ready = false;
    return stroke;
  }

  void _add(Offset position, double width, {bool force = false}) {
    if (!force &&
        _points.isNotEmpty &&
        (position - _points.last).distance < 0.3) {
      return;
    }
    _points.add(position - frame.origin);
    _widths.add(width);
  }

  void _taper() {
    if (brush == InkBrush.marker || _points.length < 4) return;
    final span = math.min(math.min(7, _points.length ~/ 3), _points.length - 1);
    if (span <= 0) return;
    for (var i = 0; i < span; i++) {
      _widths[i] *= 0.32 + 0.68 * i / span;
      final tail = _widths.length - 1 - i;
      _widths[tail] *= 0.26 + 0.74 * i / span;
    }
  }

  double _targetWidth(double speed, double pressure, PointerDeviceKind kind) {
    if (brush == InkBrush.marker) return size * 2.7;
    final influence = _pressure01(speed, pressure, kind);
    final factor = brush == InkBrush.pencil
        ? 0.45 + 0.55 * influence
        : 0.30 + 1.05 * influence;
    return math.max(0.6, size * factor);
  }

  double _pressure01(double speed, double pressure, PointerDeviceKind kind) {
    final hasPressure =
        kind == PointerDeviceKind.stylus ||
        (pressure > 0.001 && (pressure - 1).abs() > 0.015);
    if (hasPressure) return pressure.clamp(0.12, 1.0).toDouble();
    // 鼠标和手指没有压感：慢一点就粗一点，快一点就细一点。
    return (1 - speed / 2.0).clamp(0.34, 1.0).toDouble();
  }
}

double _safe(double value) => value < 1 ? 1 : value;

/// One Euro：慢速时重滤波（稳），快速时轻滤波（跟手）。
class _OneEuroFilter {
  static const double _minCutoff = 1.0;
  static const double _beta = 0.007;
  static const double _dCutoff = 1.0;

  double _x = 0;
  double _y = 0;
  double _dx = 0;
  double _dy = 0;
  bool _has = false;

  void reset(Offset value) {
    _x = value.dx;
    _y = value.dy;
    _dx = 0;
    _dy = 0;
    _has = true;
  }

  Offset filter(Offset value, double dtSeconds) {
    if (!_has) {
      reset(value);
      return value;
    }
    final dt = dtSeconds.clamp(0.001, 0.05).toDouble();
    final alphaD = _alpha(_dCutoff, dt);
    final rawDx = (value.dx - _x) / dt;
    final rawDy = (value.dy - _y) / dt;
    _dx = alphaD * rawDx + (1 - alphaD) * _dx;
    _dy = alphaD * rawDy + (1 - alphaD) * _dy;
    final speed = math.sqrt(_dx * _dx + _dy * _dy);
    final cutoff = _minCutoff + _beta * speed;
    final alpha = _alpha(cutoff, dt);
    _x = alpha * value.dx + (1 - alpha) * _x;
    _y = alpha * value.dy + (1 - alpha) * _y;
    return Offset(_x, _y);
  }

  double _alpha(double cutoff, double dt) {
    final tau = 1 / (2 * math.pi * cutoff);
    return 1 / (1 + tau / dt);
  }
}

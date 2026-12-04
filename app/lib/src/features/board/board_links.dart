part of 'board_page.dart';

/// Geometry shared by the ink, the snap preview, and the link's hit target.
class _LinkCurve {
  _LinkCurve(this.path);

  final Path path;
  late final Rect bounds = path.getBounds();
  late final PathMetric metric = path.computeMetrics().first;

  static _LinkCurve between(Rect from, Rect to, {bool preview = false}) {
    if (from.overlaps(to) && !preview) {
      // Adjacent sheets can overlap. Route their link around the top edges.
      final start = Offset(from.center.dx + from.width * 0.24, from.top - 4);
      final end = Offset(to.center.dx - to.width * 0.24, to.top - 4);
      final crest = math.min(start.dy, end.dy) - 34;
      return _LinkCurve(
        Path()
          ..moveTo(start.dx, start.dy)
          ..cubicTo(start.dx + 15, crest, end.dx - 15, crest, end.dx, end.dy),
      );
    }

    final start = _edge(from, to.center);
    final end = _edge(to, from.center);
    final span = end - start;
    final distance = span.distance;
    final direction = to.center == from.center
        ? const Offset(1, 0)
        : (to.center - from.center) / (to.center - from.center).distance;
    if ((preview && to.isEmpty && from.contains(to.center)) || distance < 1) {
      final pin = start + direction * 4;
      return _LinkCurve(Path()..addPolygon([pin, pin + direction], false));
    }

    final gap = math.min(4.5, distance * 0.24);
    final a = start + direction * gap;
    final b = to.isEmpty ? end : end - direction * gap;
    final delta = b - a;
    final normal = Offset(-direction.dy, direction.dx);
    final bow = normal * math.min(24.0, distance * 0.12);
    final handle = delta * 0.35;
    final c1 = a + handle + bow;
    final c2 = b - handle + bow;
    return _LinkCurve(
      Path()
        ..moveTo(a.dx, a.dy)
        ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, b.dx, b.dy),
    );
  }

  static Offset _edge(Rect rect, Offset towards) {
    if (rect.isEmpty) return rect.center;
    final delta = towards - rect.center;
    if (delta == Offset.zero) return rect.centerRight;
    final factor = math.min(
      delta.dx == 0 ? double.infinity : rect.width / (2 * delta.dx.abs()),
      delta.dy == 0 ? double.infinity : rect.height / (2 * delta.dy.abs()),
    );
    return rect.center + delta * factor;
  }

  Tangent tangent(double fraction) =>
      metric.getTangentForOffset(metric.length * fraction.clamp(0, 1))!;

  Offset position(double fraction) => tangent(fraction).position;

  Path segment(double start, double end) =>
      metric.extractPath(metric.length * start, metric.length * end);

  ({double fraction, double distance})? hit(
    Offset point,
    double radius,
    double end,
  ) {
    if (end <= 0 || !bounds.inflate(radius).contains(point)) return null;
    final steps = (metric.length * end / (radius * 0.55)).ceil().clamp(4, 256);
    var nearest = radius * radius;
    double? fraction;
    var start = position(0);
    for (var i = 1; i <= steps; i++) {
      final next = position(end * i / steps);
      final span = next - start;
      final relative = point - start;
      final projection = span == Offset.zero
          ? 0.0
          : ((relative.dx * span.dx + relative.dy * span.dy) /
                    span.distanceSquared)
                .clamp(0.0, 1.0);
      final distance = (relative - span * projection).distanceSquared;
      if (distance < nearest) {
        nearest = distance;
        fraction = end * (i - 1 + projection) / steps;
      }
      start = next;
    }
    return fraction == null
        ? null
        : (fraction: fraction, distance: math.sqrt(nearest));
  }
}

class _RetiringLink {
  const _RetiringLink({
    required this.curve,
    required this.motion,
    required this.end,
    required this.splitAt,
    required this.highlight,
  });

  final _LinkCurve curve;
  final AnimationController motion;
  final double end;
  final double? splitAt;
  final double highlight;
}

Paint _linkStroke(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

void _inkRing(Canvas canvas, Offset at, double phase, Color color) {
  if (phase <= 0 || phase >= 1) return;
  final t = Motion.enter.transform(phase);
  canvas.drawCircle(
    at,
    3 + t * 8,
    _linkStroke(color.withValues(alpha: 0.65 * (1 - t)), 1.1),
  );
}

class _LinkPainter extends CustomPainter {
  _LinkPainter({
    required Listenable repaint,
    required this.scale,
    required this.offset,
    required this.curves,
    required this.entering,
    required this.retiring,
    required this.highlight,
    required this.ink,
    required this.accent,
    required this.darkCanvas,
  }) : super(repaint: repaint);

  final double scale;
  final Offset offset;
  final Map<String, _LinkCurve> curves;
  final Map<String, AnimationController> entering;
  final Map<String, _RetiringLink> retiring;
  final double Function(String) highlight;
  final Color ink;
  final Color accent;
  final bool darkCanvas;

  @override
  void paint(Canvas canvas, Size size) {
    final visible =
        ((Offset.zero - offset) / scale &
                Size(size.width / scale, size.height / scale))
            .inflate(20);
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.scale(scale);

    for (final link in retiring.values) {
      if (!visible.overlaps(link.curve.bounds.inflate(1))) continue;
      _paintRetiring(canvas, link);
    }
    for (final entry in curves.entries) {
      final curve = entry.value;
      if (!visible.overlaps(curve.bounds.inflate(1))) continue;
      final raw = entering[entry.key]?.value ?? 1;
      if (raw <= 0) continue;
      final end = Motion.enter.transform(raw);
      final emphasis = highlight(entry.key);
      final bright = math.max(emphasis, (1 - raw) * 0.8);
      final color = _inkColor(bright);
      final width = (1.65 + bright * 0.75) / math.sqrt(scale);
      final stroke = curve.segment(0, end);
      final shadow = _linkStroke(
        const Color(0xFF211B16).withValues(alpha: darkCanvas ? 0.54 : 0.22),
        width + 0.35,
      )..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.8);
      canvas.drawPath(stroke.shift(const Offset(0.8, 1.45)), shadow);
      canvas.drawPath(stroke, _linkStroke(color, width));
      canvas.drawCircle(
        curve.position(0),
        2.7 + 0.6 * emphasis,
        _linkStroke(color, width * 0.75),
      );

      final tip = curve.tangent(end);
      if (raw < 1) {
        final wetStart = math.max(0.0, end - 15 / curve.metric.length);
        canvas.drawPath(
          curve.segment(wetStart, end),
          _linkStroke(accent, width * 1.15),
        );
        final wet = 1 - const Interval(0.76, 1).transform(raw);
        canvas.drawCircle(
          tip.position,
          width * 1.15 * wet,
          Paint()..color = accent.withValues(alpha: wet),
        );
        _inkRing(canvas, curve.position(0), (raw / 0.66).clamp(0, 1), accent);
        _inkRing(
          canvas,
          curve.position(1),
          ((raw - 0.66) / 0.34).clamp(0, 1),
          accent,
        );
      }
      final arrowAlpha = const Interval(0.63, 0.92).transform(raw);
      if (arrowAlpha > 0) {
        _arrow(
          canvas,
          tip,
          color.withValues(alpha: color.a * arrowAlpha),
          width,
        );
      }
    }
    canvas.restore();
  }

  Color _inkColor(double emphasis) => Color.lerp(
    ink,
    accent,
    emphasis,
  )!.withValues(alpha: 0.75 + emphasis * 0.25);

  void _paintRetiring(Canvas canvas, _RetiringLink link) {
    final curve = link.curve;
    final t = Motion.enter.transform(link.motion.value);
    final alpha = 1 - link.motion.value;
    final color = _inkColor(link.highlight);
    final stroke = _linkStroke(
      color.withValues(alpha: color.a * alpha),
      (1.65 + link.highlight * 0.75) / math.sqrt(scale),
    );
    final splitAt = link.splitAt;
    if (splitAt == null) {
      final end = link.end * (1 - t);
      canvas.drawPath(curve.segment(0, end), stroke);
      canvas.drawCircle(curve.position(end), stroke.strokeWidth, stroke);
    } else {
      final gap = math.min(5 / curve.metric.length, 0.06) * t;
      final left = math.max(0.0, splitAt * (1 - t) - gap);
      final right = math.min(link.end, lerpDouble(splitAt, link.end, t)! + gap);
      canvas.drawPath(curve.segment(0, left), stroke);
      canvas.drawPath(curve.segment(right, link.end), stroke);
      _inkRing(canvas, curve.position(splitAt), link.motion.value, accent);
    }
  }

  void _arrow(Canvas canvas, Tangent tip, Color color, double width) {
    final direction = tip.vector.direction;
    final at = tip.position;
    final first = at - Offset.fromDirection(direction - 0.53, 7);
    final second = at - Offset.fromDirection(direction + 0.53, 7);
    canvas.drawPath(
      Path()..addPolygon([first, at, second], false),
      _linkStroke(color, width),
    );
  }

  @override
  bool shouldRepaint(covariant _LinkPainter oldDelegate) => true;
}

class _LinkPreviewPainter extends CustomPainter {
  _LinkPreviewPainter({
    required Listenable repaint,
    required this.scale,
    required this.offset,
    required this.current,
    required this.snapped,
    required this.exiting,
    required this.exitProgress,
    required this.committed,
    required this.accent,
  }) : super(repaint: repaint);

  final double scale;
  final Offset offset;
  final _LinkCurve? Function() current;
  final bool Function() snapped;
  final _LinkCurve? Function() exiting;
  final Animation<double> exitProgress;
  final bool Function() committed;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.scale(scale);
    final exit = exitProgress.value;
    if (exiting() case final curve? when exit < 1) {
      final tail = committed() ? 1.0 : 1 - Motion.enter.transform(exit);
      _draw(canvas, curve, tail, 0.8 * (1 - exit), false);
    }
    if (current() case final curve?) {
      _draw(canvas, curve, 1, 0.87, snapped());
    }
    canvas.restore();
  }

  void _draw(
    Canvas canvas,
    _LinkCurve curve,
    double end,
    double alpha,
    bool attached,
  ) {
    final ink = accent.withValues(alpha: alpha);
    final width = (attached ? 2.0 : 1.55) / math.sqrt(scale);
    final tip = curve.position(end);
    canvas.drawPath(curve.segment(0, end), _linkStroke(ink, width));
    canvas.drawCircle(curve.position(0), 2.8, Paint()..color = ink);
    if (curve.metric.length * end > 2) {
      canvas.drawCircle(tip, attached ? 4.7 : 3.4, _linkStroke(ink, width));
      canvas.drawCircle(tip, 1.6, Paint()..color = ink);
    }
  }

  @override
  bool shouldRepaint(covariant _LinkPreviewPainter oldDelegate) => true;
}

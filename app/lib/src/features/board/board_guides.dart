part of 'board_page.dart';

/// 一条对齐参考线。[vertical] 为真时是竖线，[value] 是它的世界 x；
/// 否则是横线，[value] 是世界 y。
class _Guide {
  const _Guide({required this.vertical, required this.value});

  final bool vertical;
  final double value;

  @override
  bool operator ==(Object other) =>
      other is _Guide && other.vertical == vertical && other.value == value;

  @override
  int get hashCode => Object.hash(vertical, value);
}

/// 吸附后的位置，以及需要画出来的参考线。
class _SnapResult {
  const _SnapResult(this.position, this.guides);

  final Offset position;
  final List<_Guide> guides;
}

/// 把拖动中的卡片吸到其它卡片的边或中线上，每根轴各取最近的一条。
_SnapResult _snapCardPosition(
  Rect dragged,
  Iterable<Rect> others,
  double tolerance,
) {
  if (tolerance <= 0) return _SnapResult(dragged.topLeft, const []);
  final listX = <(double, double)>[];
  final listY = <(double, double)>[];
  for (final other in others) {
    if (other == dragged) continue;
    for (final (from, to) in [
      (dragged.left, other.left),
      (dragged.left, other.center.dx),
      (dragged.left, other.right),
      (dragged.center.dx, other.left),
      (dragged.center.dx, other.center.dx),
      (dragged.center.dx, other.right),
      (dragged.right, other.left),
      (dragged.right, other.center.dx),
      (dragged.right, other.right),
    ]) {
      final delta = to - from;
      if (delta.abs() <= tolerance) listX.add((delta, to));
    }
    for (final (from, to) in [
      (dragged.top, other.top),
      (dragged.top, other.center.dy),
      (dragged.top, other.bottom),
      (dragged.center.dy, other.top),
      (dragged.center.dy, other.center.dy),
      (dragged.center.dy, other.bottom),
      (dragged.bottom, other.top),
      (dragged.bottom, other.center.dy),
      (dragged.bottom, other.bottom),
    ]) {
      final delta = to - from;
      if (delta.abs() <= tolerance) listY.add((delta, to));
    }
  }

  var dx = 0.0;
  var dy = 0.0;
  final guides = <_Guide>{};
  if (listX.isNotEmpty) {
    listX.sort((a, b) => a.$1.abs().compareTo(b.$1.abs()));
    dx = listX.first.$1;
    guides.add(_Guide(vertical: true, value: listX.first.$2));
  }
  if (listY.isNotEmpty) {
    listY.sort((a, b) => a.$1.abs().compareTo(b.$1.abs()));
    dy = listY.first.$1;
    guides.add(_Guide(vertical: false, value: listY.first.$2));
  }
  return _SnapResult(dragged.topLeft + Offset(dx, dy), guides.toList());
}

/// 吸附参考线：像铅笔打的辅助线，细、淡，只在线真正对齐时出现。
class _GuidePainter extends CustomPainter {
  _GuidePainter({
    required this.scale,
    required this.offset,
    required this.guides,
    required this.color,
  });

  final double scale;
  final Offset offset;
  final List<_Guide> guides;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (guides.isEmpty) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    for (final guide in guides) {
      if (guide.vertical) {
        final x = guide.value * scale + offset.dx;
        if (x < -1 || x > size.width + 1) continue;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      } else {
        final y = guide.value * scale + offset.dy;
        if (y < -1 || y > size.height + 1) continue;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GuidePainter old) =>
      old.scale != scale ||
      old.offset != offset ||
      old.color != color ||
      !_sameGuides(old.guides, guides);

  static bool _sameGuides(List<_Guide> a, List<_Guide> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

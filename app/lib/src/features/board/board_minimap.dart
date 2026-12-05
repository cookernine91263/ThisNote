import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'board_chrome.dart' show boardFloatingBar;

/// 白板左下角的小地图：卡片是一枚枚纸色小方块，朱砂框是当前视野。
/// 点按或拖动它，就把视野移到那一片。
class BoardMinimap extends StatelessWidget {
  const BoardMinimap({
    super.key,
    required this.bounds,
    required this.cards,
    required this.links,
    required this.viewport,
    required this.onCenter,
    this.width = 156,
    this.height = 104,
  });

  /// 内容与视野合起来的世界范围。
  final Rect bounds;
  final List<({Rect rect, Color color})> cards;
  final List<(Rect from, Rect to)> links;
  final Rect viewport;
  final ValueChanged<Offset> onCenter;
  final double width;
  final double height;

  static const _padding = 7.0;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final size = Size(width, height);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) => _move(details.localPosition, size),
        onPanStart: (details) => _move(details.localPosition, size),
        onPanUpdate: (details) => _move(details.localPosition, size),
        child: Container(
          width: width,
          height: height,
          decoration: boardFloatingBar(c, 12),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: CustomPaint(
              painter: _MinimapPainter(
                bounds: bounds,
                cards: cards,
                links: links,
                viewport: viewport,
                accent: c.accent,
                ink: c.inkMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _move(Offset local, Size size) {
    if (bounds.width <= 0 || bounds.height <= 0) return;
    final inner = Rect.fromLTWH(
      _padding,
      _padding,
      size.width - _padding * 2,
      size.height - _padding * 2,
    );
    if (inner.width <= 0 || inner.height <= 0) return;
    final scale = math.min(
      inner.width / bounds.width,
      inner.height / bounds.height,
    );
    if (!scale.isFinite || scale <= 0) return;
    final origin =
        inner.center -
        Offset(bounds.center.dx * scale, bounds.center.dy * scale);
    onCenter(
      Offset((local.dx - origin.dx) / scale, (local.dy - origin.dy) / scale),
    );
  }
}

class _MinimapPainter extends CustomPainter {
  _MinimapPainter({
    required this.bounds,
    required this.cards,
    required this.links,
    required this.viewport,
    required this.accent,
    required this.ink,
  });

  final Rect bounds;
  final List<({Rect rect, Color color})> cards;
  final List<(Rect from, Rect to)> links;
  final Rect viewport;
  final Color accent;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    if (bounds.width <= 0 || bounds.height <= 0) return;
    const padding = BoardMinimap._padding;
    final inner = Rect.fromLTWH(
      padding,
      padding,
      size.width - padding * 2,
      size.height - padding * 2,
    );
    if (inner.width <= 0 || inner.height <= 0) return;
    final scale = math.min(
      inner.width / bounds.width,
      inner.height / bounds.height,
    );
    if (!scale.isFinite || scale <= 0) return;
    final origin =
        inner.center -
        Offset(bounds.center.dx * scale, bounds.center.dy * scale);
    Offset map(Offset world) =>
        origin + Offset(world.dx * scale, world.dy * scale);

    final linkPaint = Paint()
      ..color = ink.withValues(alpha: 0.38)
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;
    for (final link in links) {
      canvas.drawLine(map(link.$1.center), map(link.$2.center), linkPaint);
    }

    final cardPaint = Paint()..color = Colors.white;
    final borderPaint = Paint()
      ..color = ink.withValues(alpha: 0.34)
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;
    for (final card in cards) {
      final rect = Rect.fromPoints(
        map(card.rect.topLeft),
        map(card.rect.bottomRight),
      );
      final scaled = Rect.fromLTWH(
        rect.left,
        rect.top,
        math.max(2, rect.width),
        math.max(2, rect.height),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(scaled, const Radius.circular(1.6)),
        cardPaint..color = card.color,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(scaled, const Radius.circular(1.6)),
        borderPaint,
      );
    }

    final frame = Rect.fromPoints(
      map(viewport.topLeft),
      map(viewport.bottomRight),
    );
    canvas.drawRect(frame, Paint()..color = accent.withValues(alpha: 0.08));
    canvas.drawRect(
      frame,
      Paint()
        ..color = accent.withValues(alpha: 0.72)
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke,
    );
    // 视野缩到最小时仍然留一个能看见的点。
    if (frame.width < 4 || frame.height < 4) {
      canvas.drawCircle(frame.center, 2, Paint()..color = accent);
    }
  }

  @override
  bool shouldRepaint(covariant _MinimapPainter old) => true;
}

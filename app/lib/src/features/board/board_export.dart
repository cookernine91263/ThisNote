part of 'board_page.dart';

/// 和画布同一套「斜照在纸上的光」。
BoxDecoration _boardCanvasDecoration(Color base) {
  final dark = base.computeLuminance() < 0.23;
  return BoxDecoration(
    gradient: RadialGradient(
      center: const Alignment(-0.72, -0.92),
      radius: 1.46,
      colors: [
        Color.lerp(
          base,
          dark ? const Color(0xFFA89B87) : Colors.white,
          dark ? 0.20 : 0.50,
        )!,
        base,
        Color.lerp(
          base,
          dark ? Colors.black : const Color(0xFF302820),
          dark ? 0.20 : 0.13,
        )!,
      ],
      stops: const [0, 0.55, 1],
    ),
  );
}

/// 把当前区的所有卡片排成一张可以收藏的 PNG。
///
/// 不走截屏：离屏重新排版一遍，内容多宽就排多宽，滚出视野的卡片也在。
Future<void> _exportBoardFrom(
  BuildContext context, {
  required Board board,
  required List<NoteMeta> notes,
  required Color background,
  required bool paperTexture,
}) async {
  final result = await showGeneralDialog<({Uint8List? bytes, Object? error})>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Board PNG',
    barrierColor: Colors.black.withValues(alpha: 0.35),
    pageBuilder: (context, _, _) => _BoardExportPage(
      board: board,
      notes: notes,
      background: background,
      paperTexture: paperTexture,
    ),
  );
  if (!context.mounted) return;
  if (result == null) return;
  if (result.error case final error?) {
    showToast(context, _t('导出图片失败：{e}', {'e': error}));
    return;
  }
  final bytes = result.bytes;
  if (bytes == null) return;
  try {
    await _deliverBoardPng(context, bytes, board);
  } catch (error) {
    if (context.mounted) {
      showToast(context, _t('导出图片失败：{e}', {'e': error}));
    }
  }
}

Future<void> _deliverBoardPng(
  BuildContext context,
  Uint8List bytes,
  Board board,
) async {
  final name = board.isAll ? _t('全部') : board.name;
  final fileName = _boardFileName(name);
  if (Platform.isAndroid) {
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, fileName));
    await file.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: _t('白板图片 · {name}', {'name': name}),
      ),
    );
    return;
  }
  final location = await getSaveLocation(
    suggestedName: fileName,
    acceptedTypeGroups: [
      XTypeGroup(label: _t('PNG 图片'), extensions: const ['png']),
    ],
  );
  if (location == null || !context.mounted) return;
  await File(location.path).writeAsBytes(bytes, flush: true);
  if (!context.mounted) return;
  showToast(
    context,
    _t('已保存白板图片到 {name}', {'name': p.basename(location.path)}),
    icon: LucideIcons.check,
  );
}

String _boardFileName(String name) {
  final base = name.trim().isEmpty ? _t('全部') : name.trim();
  final clean = base.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  final short = clean.length > 40 ? clean.substring(0, 40) : clean;
  final now = DateTime.now();
  final stamp =
      '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
  final prefix = I18n.isEn ? 'ThisNote' : '此记';
  return '$prefix-$short-$stamp.png';
}

class _BoardExportPage extends StatefulWidget {
  const _BoardExportPage({
    required this.board,
    required this.notes,
    required this.background,
    required this.paperTexture,
  });

  final Board board;
  final List<NoteMeta> notes;
  final Color background;
  final bool paperTexture;

  @override
  State<_BoardExportPage> createState() => _BoardExportPageState();
}

class _BoardExportPageState extends State<_BoardExportPage> {
  final GlobalKey _stageKey = GlobalKey();
  bool _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    if (_started) return;
    _started = true;
    try {
      // 等两帧：一帧完成布局，一帧让纸纹真正画上去。
      await WidgetsBinding.instance.endOfFrame;
      await WidgetsBinding.instance.endOfFrame;
      final object = _stageKey.currentContext?.findRenderObject();
      if (object is! RenderRepaintBoundary || !object.hasSize) {
        throw StateError('board stage is not ready');
      }
      final size = object.size;
      if (size.width <= 1 || size.height <= 1) {
        throw StateError('board is empty');
      }
      // 长边和总像素都要有上限：超大画布缩成一张仍然清楚的图，而不是撞显存。
      final ratio = math
          .min(
            2.0,
            math.min(
              12000 / math.max(size.width, size.height),
              math.sqrt(24000000 / (size.width * size.height)),
            ),
          )
          .clamp(0.5, 2.0);
      final image = await object.toImage(pixelRatio: ratio);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) throw StateError('could not encode PNG');
      if (!mounted) return;
      Navigator.of(context)
          .pop((bytes: data.buffer.asUint8List(), error: null));
    } catch (error) {
      if (!mounted) return;
      Navigator.of(context).pop((bytes: null, error: error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final layout = _BoardPrintLayout.of(widget.board, widget.notes);
    return Material(
      color: c.paper,
      child: Stack(
        children: [
          if (layout != null)
            Positioned(
              left: 0,
              top: 0,
              width: layout.size.width,
              child: RepaintBoundary(
                key: _stageKey,
                child: SizedBox(
                  width: layout.size.width,
                  height: layout.size.height,
                  child: Transform.scale(
                    scale: layout.fit,
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: layout.size.width / layout.fit,
                      height: layout.size.height / layout.fit,
                      child: _BoardPrintCanvas(
                        board: widget.board,
                        notes: widget.notes,
                        layout: layout,
                        background: widget.background,
                        paperTexture: widget.paperTexture,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: ColoredBox(
              color: c.paper,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 20,
                  ),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: c.line),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: c.accent,
                        ),
                      ),
                      const SizedBox(width: 13),
                      Text(
                        _t('正在排版白板…'),
                        style: TextStyle(
                          fontFamily: AppTypography.ui,
                          fontSize: 12,
                          color: c.inkSoft,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 导出画面的尺寸与缩放，纯计算，方便单独验证。
class _BoardPrintLayout {
  const _BoardPrintLayout({
    required this.content,
    required this.size,
    required this.fit,
    required this.footer,
  });

  static const padding = 72.0;
  static const footerHeight = 48.0;
  static const maxSide = 8000.0;

  /// 包含留白的内容范围（世界坐标）。
  final Rect content;
  final Size size;
  final double fit;
  final double footer;

  static _BoardPrintLayout? of(Board board, List<NoteMeta> notes) {
    Rect? bounds;
    for (final note in notes) {
      final card = board.cards[note.id];
      if (card == null) continue;
      bounds = bounds?.expandToInclude(card.rect) ?? card.rect;
    }
    if (bounds == null) return null;
    var area = bounds;
    for (final stroke in board.strokes) {
      for (final point in stroke.points) {
        final dot = Rect.fromCircle(center: point, radius: stroke.width + 6);
        area = area.expandToInclude(dot);
      }
    }
    final content = area.inflate(padding);
    final width = content.width;
    final height = content.height + footerHeight;
    final fit = math.min(1.0, maxSide / math.max(width, height));
    return _BoardPrintLayout(
      content: content,
      size: Size(width * fit, height * fit),
      fit: fit,
      footer: footerHeight,
    );
  }

  Offset get offset => Offset(-content.left, -content.top);
  double get width => size.width / fit;
  double get height => size.height / fit;
}

class _BoardPrintCanvas extends StatelessWidget {
  const _BoardPrintCanvas({
    required this.board,
    required this.notes,
    required this.layout,
    required this.background,
    required this.paperTexture,
  });

  final Board board;
  final List<NoteMeta> notes;
  final _BoardPrintLayout layout;
  final Color background;
  final bool paperTexture;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final dark = background.computeLuminance() < 0.23;
    final byId = <String, NoteMeta>{for (final note in notes) note.id: note};
    final offset = layout.offset;
    final cards = <(BoardCard, NoteMeta)>[];
    for (final entry in board.cards.entries) {
      final note = byId[entry.key];
      if (note != null) cards.add((entry.value, note));
    }
    cards.sort((a, b) {
      final z = a.$1.z.compareTo(b.$1.z);
      return z == 0 ? a.$2.id.compareTo(b.$2.id) : z;
    });
    final curves = <_LinkCurve>[];
    for (final link in board.links) {
      final from = board.cards[link.fromId];
      final to = board.cards[link.toId];
      if (from == null || to == null) continue;
      if (!byId.containsKey(link.fromId) || !byId.containsKey(link.toId)) {
        continue;
      }
      curves.add(_LinkCurve.between(from.rect, to.rect));
    }
    final ink = dark ? const Color(0xFFB3A18C) : const Color(0xFF735E4C);
    final accent = dark ? const Color(0xFFF0A28B) : c.accent;
    final footerInk = dark ? const Color(0xFFB7AFA0) : const Color(0xFF8D8576);
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned.fill(
          child: DecoratedBox(decoration: _boardCanvasDecoration(background)),
        ),
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _GridPainter(
                scale: 1,
                offset: offset,
                color: c.inkMuted,
                dark: dark,
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _PrintLinkPainter(
                curves: curves,
                offset: offset,
                ink: ink,
                accent: accent,
              ),
            ),
          ),
        ),
        for (final (card, note) in cards)
          Positioned.fromRect(
            rect: card.rect.shift(offset),
            child: RepaintBoundary(
              child: BoardCardPrint(
                note: note,
                tint: card.tint,
                paperTexture: paperTexture,
                dark: dark,
              ),
            ),
          ),
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _InkPainter(
                scale: 1,
                offset: offset,
                strokes: board.strokes,
                draft: null,
              ),
            ),
          ),
        ),
        Positioned(
          left: _BoardPrintLayout.padding,
          right: _BoardPrintLayout.padding,
          bottom: 16,
          child: Row(
            children: [
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                _t('此记 · {name}', {
                  'name': board.isAll ? _t('全部') : board.name,
                }),
                style: TextStyle(
                  fontFamily: I18n.isEn ? AppTypography.ui : 'WenKai',
                  fontSize: 11,
                  letterSpacing: 0.8,
                  color: footerInk.withValues(alpha: 0.9),
                ),
              ),
              const Spacer(),
              Text(
                dateLabel(DateTime.now()),
                style: TextStyle(
                  fontFamily: AppTypography.ui,
                  fontSize: 10,
                  color: footerInk.withValues(alpha: 0.75),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PrintLinkPainter extends CustomPainter {
  _PrintLinkPainter({
    required this.curves,
    required this.offset,
    required this.ink,
    required this.accent,
  });

  final List<_LinkCurve> curves;
  final Offset offset;
  final Color ink;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (curves.isEmpty) return;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    for (final curve in curves) {
      final shadow = Paint()
        ..color = const Color(0xFF211B16).withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.7);
      final stroke = Paint()
        ..color = ink.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.75
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(curve.path.shift(const Offset(0.8, 1.4)), shadow);
      canvas.drawPath(curve.path, stroke);
      canvas.drawCircle(
        curve.position(0),
        2.4,
        Paint()..color = ink.withValues(alpha: 0.9),
      );
      final tip = curve.tangent(1);
      final direction = tip.vector.direction;
      final at = tip.position;
      canvas.drawPath(
        Path()..addPolygon([
          at - Offset.fromDirection(direction - 0.53, 7),
          at,
          at - Offset.fromDirection(direction + 0.53, 7),
        ], false),
        stroke,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PrintLinkPainter old) =>
      old.curves != curves || old.offset != offset || old.ink != ink;
}

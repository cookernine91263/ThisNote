import 'dart:async';

import 'package:flutter/gestures.dart' show DragStartBehavior, kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/board_models.dart';
import '../../data/models.dart';
import 'board_tints.dart';

/// 白板上的一张小卡片。
///
/// 尺寸固定在世界坐标里（[kBoardCardWidth] × [kBoardCardHeight]），
/// 缩放由外层的画布变换负责，这里只管自己的悬停、拖拽和入场。
class BoardCardView extends StatelessWidget {
  const BoardCardView({
    super.key,
    required this.note,
    this.selected = false,
    this.dragging = false,
    this.linkSource = false,
    this.paperTexture = true,
    this.darkCanvas = false,
    this.tint = 'paper',
    this.onTap,
    this.onPanStart,
    this.onPanUpdate,
    this.onPanEnd,
    this.onPanCancel,
    this.onMenu,
  });

  final NoteMeta note;
  final bool selected;
  final bool dragging;

  /// 连线模式下，这张卡是当前连线的起点。
  final bool linkSource;

  final bool paperTexture;
  final bool darkCanvas;

  /// 纸色 id，见 [boardTints]。
  final String tint;

  final VoidCallback? onTap;
  final GestureDragStartCallback? onPanStart;
  final GestureDragUpdateCallback? onPanUpdate;
  final GestureDragEndCallback? onPanEnd;
  final VoidCallback? onPanCancel;

  /// 右键、长按或右上角「⋯」唤起卡片菜单；参数是指针的全局位置。
  final ValueChanged<Offset>? onMenu;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final paper = boardTintColor(tint);
    return HoverBuilder(
      cursor: onPanStart != null && onTap == null
          ? SystemMouseCursors.precise
          : dragging
          ? SystemMouseCursors.grabbing
          : SystemMouseCursors.click,
      builder: (context, hovered, t) {
        final hover = reduceMotion ? 0.0 : t;
        return TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: dragging && !reduceMotion ? 1 : 0),
          duration: const Duration(milliseconds: 200),
          curve: Motion.spring,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: selected || linkSource ? 1 : 0),
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 100),
            curve: Motion.enter,
            builder: (context, glow, child) => _PaperFace(
              texture: paperTexture,
              tint: paper,
              glow: glow,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ?child,
                  if (onMenu != null && !dragging)
                    Positioned(
                      top: 5,
                      right: 5,
                      child: IgnorePointer(
                        ignoring: !hovered,
                        child: AnimatedOpacity(
                          opacity: hovered ? 1 : 0,
                          duration: reduceMotion ? Duration.zero : Motion.fast,
                          curve: Motion.enter,
                          child: _CardMenuButton(onTapDown: onMenu!),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            child: _CardLongPress(
              onMenu: onMenu,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down,
                onTap: onTap,
                onPanStart: onPanStart,
                onPanUpdate: onPanUpdate,
                onPanEnd: onPanEnd,
                onPanCancel: onPanCancel,
                onSecondaryTapDown: onMenu == null
                    ? null
                    : (details) => onMenu!(details.globalPosition),
                child: BoardCardBody(note: note),
              ),
            ),
          ),
          builder: (context, drag, child) {
            final lift = hover * (1 - drag) * 0.46 + drag;
            return CustomPaint(
              painter: _PaperShadow(lift: lift, dark: darkCanvas),
              child: Transform(
                alignment: Alignment.center,
                transform: lift == 0
                    ? Matrix4.identity()
                    : (Matrix4.identity()
                        ..setEntry(3, 2, 0.0013)
                        ..translateByDouble(-1.5 * lift, -5 * lift, 0, 1)
                        ..rotateX(-0.075 * lift)
                        ..rotateY(0.052 * lift)
                        ..rotateZ(-0.026 * drag)),
                transformHitTests: false,
                child: child,
              ),
            );
          },
        );
      },
    );
  }
}

/// 长按卡片打开菜单。用原始指针计时，不注册 LongPress 手势识别器，
/// 免得和拖动手势抢手势竞技场。
class _CardLongPress extends StatefulWidget {
  const _CardLongPress({required this.onMenu, required this.child});

  final ValueChanged<Offset>? onMenu;
  final Widget child;

  @override
  State<_CardLongPress> createState() => _CardLongPressState();
}

class _CardLongPressState extends State<_CardLongPress> {
  Timer? _timer;
  Offset? _origin;

  void _cancel() {
    _timer?.cancel();
    _timer = null;
    _origin = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final menu = widget.onMenu;
    if (menu == null) return widget.child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (event.buttons != kPrimaryButton) return;
        _cancel();
        _origin = event.position;
        _timer = Timer(const Duration(milliseconds: 520), () {
          if (!mounted || _origin == null) return;
          HapticFeedback.mediumImpact();
          menu(_origin!);
          _cancel();
        });
      },
      onPointerMove: (event) {
        final origin = _origin;
        if (origin == null) return;
        if ((event.position - origin).distance > 8) _cancel();
      },
      onPointerUp: (_) => _cancel(),
      onPointerCancel: (_) => _cancel(),
      child: widget.child,
    );
  }
}

/// 悬停时出现在纸角的「⋯」。只在桌面出现，点它打开卡片菜单。
class _CardMenuButton extends StatelessWidget {
  const _CardMenuButton({required this.onTapDown});

  final ValueChanged<Offset> onTapDown;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Tooltip(
      message: _t('卡片操作'),
      waitDuration: const Duration(milliseconds: 500),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) => onTapDown(details.globalPosition),
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: c.surface,
            shape: BoxShape.circle,
            border: Border.all(color: c.lineStrong),
            boxShadow: [
              BoxShadow(
                color: c.shadow.withValues(alpha: 0.12),
                blurRadius: 4,
                offset: const Offset(1, 2),
              ),
            ],
          ),
          child: Icon(LucideIcons.ellipsis, size: 12, color: c.inkSoft),
        ),
      ),
    );
  }
}

/// 卡片的文字内容。展区展开时也用它做起点，展开过程中原样放大。
class BoardCardBody extends StatelessWidget {
  const BoardCardBody({super.key, required this.note, this.compact = true});

  final NoteMeta note;

  /// 展区里的小尺寸版本：不裁剪摘要，让它跟着卡片一起放大。
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final title = note.title.trim().isEmpty ? _t('无题') : note.title.trim();
    final mood = MoodX.fromScore(note.mood);
    return Padding(
      padding: const EdgeInsets.fromLTRB(15, 12, 15, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: _kindColor(c, note.kind),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                note.kind.label,
                style: TextStyle(
                  fontFamily: AppTypography.ui,
                  fontSize: 10,
                  letterSpacing: 0.6,
                  color: _paperMuted(c),
                ),
              ),
              const Spacer(),
              Text(
                shortDate(note.updatedAt),
                style: TextStyle(
                  fontFamily: AppTypography.ui,
                  fontSize: 10,
                  color: _paperMuted(c),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: I18n.isEn ? 'Georgia' : 'WenKai',
              fontFamilyFallback: AppTypography.fallback,
              fontSize: 16,
              height: 1.25,
              fontWeight: FontWeight.w500,
              color: c.ink,
            ),
          ),
          const SizedBox(height: 5),
          Expanded(
            child: Text(
              note.excerpt,
              maxLines: compact ? 3 : 8,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: I18n.isEn ? 'Georgia' : 'NotoSerifSC',
                fontFamilyFallback: AppTypography.fallback,
                fontSize: 11,
                height: 1.5,
                color: c.inkSoft,
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        I18n.count(note.words, '字', 'word'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTypography.ui,
                          fontSize: 10,
                          color: _paperMuted(c),
                        ),
                      ),
                    ),
                    if (mood != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        mood.emoji,
                        style: TextStyle(fontSize: 11, color: mood.color),
                      ),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          mood.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTypography.ui,
                            fontSize: 10,
                            color: _paperMuted(c),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (note.tags.isNotEmpty)
                Flexible(
                  child: Text(
                    '# ${note.tags.first}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTypography.ui,
                      fontSize: 10,
                      color: c.accent.withValues(alpha: 0.85),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

Color _kindColor(AppPalette c, NoteKind kind) => switch (kind) {
  NoteKind.diary => c.accent,
  NoteKind.essay => c.gold,
  NoteKind.note => c.sage,
};

Color _paperMuted(AppPalette palette) =>
    Color.lerp(palette.inkMuted, palette.inkSoft, 0.62)!;

/// Slightly uneven cuts and a lifted corner in the paper silhouette.
Path _paperOutline(Size size) {
  final w = size.width;
  final h = size.height;
  return Path()
    ..moveTo(1, 3)
    ..quadraticBezierTo(1, 1, 4, 1)
    ..cubicTo(w * 0.32, 0, w * 0.75, 1.8, w - 4, 0.8)
    ..quadraticBezierTo(w - 1, 0.6, w - 1, 4)
    ..cubicTo(w - 1.6, h * 0.32, w + 0.5, h * 0.72, w - 1, h - 5)
    ..quadraticBezierTo(w - 2, h - 1, w - 8, h - 1.2)
    ..cubicTo(w * 0.68, h - 2.2, w * 0.28, h + 0.2, 4, h - 1)
    ..quadraticBezierTo(0.8, h - 1, 0.8, h - 4)
    ..cubicTo(0, h * 0.67, 1.6, h * 0.27, 1, 3)
    ..close();
}

class _PaperClipper extends CustomClipper<Path> {
  const _PaperClipper();

  @override
  Path getClip(Size size) => _paperOutline(size);

  @override
  bool shouldReclip(covariant _PaperClipper oldClipper) => false;
}

class _PaperFace extends StatelessWidget {
  const _PaperFace({
    required this.texture,
    required this.child,
    this.glow = 0,
    this.tint = const Color(0xFFFEFEFE),
  });

  final bool texture;
  final double glow;
  final Widget child;
  final Color tint;

  static const _stock = AssetImage('assets/board/white-paper.webp');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = AppPalette.of(context).accent;
    // 纸纹本身是暖白实色，乘上纸色才看得出米黄 / 竹青；素白不套滤镜，
    // 免得多一层离屏合成。
    final grain = Image(
      image: _stock,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    );
    // The notebook keeps dark ink on white paper under either canvas theme.
    return ClipPath(
      clipper: const _PaperClipper(),
      child: CustomPaint(
        foregroundPainter: _PaperEdge(accent, glow),
        child: ColoredBox(
          color: tint,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (texture)
                IgnorePointer(
                  child: tint == const Color(0xFFFEFEFE)
                      ? grain
                      : ColorFiltered(
                          colorFilter: ColorFilter.mode(
                            tint,
                            BlendMode.multiply,
                          ),
                          child: grain,
                        ),
                ),
              const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0x55FFFFFF),
                        Color(0x00FFFFFF),
                        Color(0x0C32323C),
                      ],
                      stops: [0, 0.52, 1],
                    ),
                  ),
                ),
              ),
              Theme(
                data: theme.copyWith(
                  extensions: [
                    for (final extension in theme.extensions.values)
                      if (extension is! AppPalette) extension,
                    AppPalette.light,
                  ],
                ),
                child: child,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaperEdge extends CustomPainter {
  const _PaperEdge(this.accent, this.glow);

  final Color accent;
  final double glow;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = _paperOutline(size);
    final bounds = Offset.zero & size;
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFFFFF), Color(0x21FFFFFF), Color(0x99858D93)],
        stops: [0, 0.52, 1],
      ).createShader(bounds);
    canvas.drawPath(outline, edge);

    if (glow > 0) {
      canvas.drawPath(
        outline,
        Paint()
          ..color = accent.withValues(alpha: glow * 0.8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.7,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PaperEdge old) =>
      old.accent != accent || old.glow != glow;
}

class _PaperShadow extends CustomPainter {
  const _PaperShadow({required this.lift, required this.dark});

  final double lift;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final sheet = _paperOutline(size);
    final shadow = dark ? Colors.black : const Color(0xFF232019);
    final cast = Offset(3.2 + 10 * lift, 5.8 + 13 * lift);
    // The shadow stays in the plane of the board as the paper face tilts.
    canvas.drawPath(
      sheet.shift(cast),
      Paint()
        ..color = shadow.withValues(alpha: dark ? 0.72 : 0.24)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3.8 + 7 * lift),
    );
    canvas.drawPath(
      sheet.shift(Offset(0.6 + 2 * lift, 1.5 + 3 * lift)),
      Paint()
        ..color = shadow.withValues(
          alpha: (dark ? 0.78 : 0.32) * (1 - 0.88 * lift),
        )
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 0.9 + 2 * lift),
    );
    final curl = Rect.fromLTWH(
      size.width * 0.68 + cast.dx,
      size.height + cast.dy - 3,
      size.width * 0.28,
      4 + 4 * lift,
    );
    canvas.drawOval(
      curl,
      Paint()
        ..color = shadow.withValues(alpha: dark ? 0.4 : 0.13)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2.6 + 3 * lift),
    );
  }

  @override
  bool shouldRepaint(covariant _PaperShadow old) =>
      old.lift != lift || old.dark != dark;
}

/// 导出白板时用的静态纸卡：没有悬停、拖动和入场动画，只有纸本身。
class BoardCardPrint extends StatelessWidget {
  const BoardCardPrint({
    super.key,
    required this.note,
    this.tint = 'paper',
    this.paperTexture = true,
    this.dark = false,
  });

  final NoteMeta note;
  final String tint;
  final bool paperTexture;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _PaperShadow(lift: 0, dark: dark),
      child: _PaperFace(
        texture: paperTexture,
        tint: boardTintColor(tint),
        child: BoardCardBody(note: note),
      ),
    );
  }
}

/// 卡片入场：淡入 + 轻微上浮 + 放大，错开时间让一整片卡片依次落位。
class BoardAppear extends StatefulWidget {
  const BoardAppear({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.animateOnMount = true,
  });

  final Widget child;
  final Duration delay;
  final bool animateOnMount;

  @override
  State<BoardAppear> createState() => _BoardAppearState();
}

class _BoardAppearState extends State<BoardAppear>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.slow,
  );
  Timer? _timer;
  late final bool _animate = widget.animateOnMount;

  @override
  void initState() {
    super.initState();
    if (!_animate) {
      _c.value = 1;
    } else if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      _timer = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && _c.value < 1) {
      _timer?.cancel();
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_animate) return widget.child;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = Motion.spring.transform(_c.value);
        return Opacity(
          opacity: _c.value.clamp(0, 1),
          child: Transform.translate(
            offset: Offset(0, -12 * (1 - t)),
            transformHitTests: false,
            child: Transform.rotate(
              angle: 0.025 * (1 - t),
              transformHitTests: false,
              child: child,
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// 点击卡片后展开的展区。
///
/// 从卡片所在的位置放大到屏幕中央：小卡片原样放大淡出，详情淡入。
/// 再点一次进入编辑器。
class BoardShowcase extends StatelessWidget {
  const BoardShowcase({
    super.key,
    required this.note,
    required this.text,
    required this.animation,
    required this.from,
    required this.to,
    required this.onOpen,
    required this.onClose,
    this.onRemove,
    this.paperTexture = true,
    this.tint = 'paper',
    this.removing = false,
  });

  final NoteMeta note;
  final String text;
  final Animation<double> animation;

  /// 卡片在画布里的矩形，以及展区展开后的目标矩形。
  final Rect from;
  final Rect to;
  final VoidCallback onOpen;
  final VoidCallback onClose;
  final VoidCallback? onRemove;
  final bool paperTexture;
  final String tint;
  final bool removing;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final raw = animation.value;
        final t = Motion.spring.transform(raw.clamp(0, 1));
        final rect = Rect.lerp(
          from,
          to,
          t,
        )!.shift(Offset(0, removing ? 10 * (1 - raw) : 0));
        final small = (1 - t * 2.4).clamp(0.0, 1.0);
        final big = ((t - 0.35) / 0.65).clamp(0.0, 1.0);
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onClose,
                child: ColoredBox(color: c.shadow.withValues(alpha: 0.34 * t)),
              ),
            ),
            Positioned.fromRect(
              rect: rect,
              child: IgnorePointer(
                ignoring: raw < 0.6 || removing,
                child: Material(
                  color: Colors.transparent,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onOpen,
                    child: Opacity(
                      opacity: removing ? raw : 1,
                      child: Transform.rotate(
                        angle: removing ? 0.06 * (1 - raw) : 0,
                        child: CustomPaint(
                          painter: _PaperShadow(lift: t, dark: c.isDark),
                          child: _PaperFace(
                            texture: paperTexture,
                            tint: boardTintColor(tint),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (small > 0.01)
                                  Opacity(
                                    opacity: small,
                                    child: FittedBox(
                                      fit: BoxFit.fill,
                                      child: SizedBox(
                                        width: kBoardCardWidth,
                                        height: kBoardCardHeight,
                                        child: BoardCardBody(note: note),
                                      ),
                                    ),
                                  ),
                                if (big > 0.01)
                                  Opacity(
                                    opacity: big,
                                    child: _ShowcaseBody(
                                      note: note,
                                      text: text,
                                      onOpen: onOpen,
                                      onClose: onClose,
                                      onRemove: onRemove,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ShowcaseBody extends StatelessWidget {
  const _ShowcaseBody({
    required this.note,
    required this.text,
    required this.onOpen,
    required this.onClose,
    this.onRemove,
  });

  final NoteMeta note;
  final String text;
  final VoidCallback onOpen;
  final VoidCallback onClose;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final title = note.title.trim().isEmpty ? _t('无题') : note.title.trim();
    final mood = MoodX.fromScore(note.mood);
    final weather = WeatherX.fromKey(note.weather);
    final body = text.trim().isEmpty ? note.excerpt : text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 12, 0),
          child: Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: _kindColor(c, note.kind),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                note.kind.label,
                style: TextStyle(
                  fontFamily: AppTypography.ui,
                  fontSize: 11,
                  letterSpacing: 0.8,
                  color: _paperMuted(c),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                dateLabel(note.updatedAt),
                style: TextStyle(
                  fontFamily: AppTypography.ui,
                  fontSize: 11,
                  color: _paperMuted(c),
                ),
              ),
              const Spacer(),
              SoftIconButton(
                icon: LucideIcons.x,
                tooltip: _t('关闭'),
                onPressed: onClose,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 0),
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: I18n.isEn ? AppTypography.ui : 'WenKai',
              fontSize: 24,
              height: 1.3,
              fontWeight: FontWeight.w500,
              color: c.ink,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              _MetaBit(text: I18n.count(note.words, '字', 'word')),
              _MetaBit(text: readingTime(note.words)),
              if (mood != null) _MetaBit(text: '${mood.emoji} ${mood.label}'),
              if (weather != null) _MetaBit(text: weather.label),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(height: 1, color: c.line),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 12),
            child: Text(
              body,
              style: TextStyle(
                fontFamily: AppTypography.ui,
                fontSize: 14,
                height: 1.85,
                color: c.inkSoft,
              ),
            ),
          ),
        ),
        if (note.tags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in note.tags.take(6))
                  TagChip(label: tag, onTap: onOpen),
              ],
            ),
          ),
        Container(height: 1, color: c.line),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 16, 14),
          child: Row(
            children: [
              Icon(LucideIcons.penLine, size: 13, color: c.accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  _t('再点一次，进入编辑'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTypography.ui,
                    fontSize: 12,
                    color: _paperMuted(c),
                  ),
                ),
              ),
              if (onRemove != null)
                SoftButton(
                  label: _t('移出白板'),
                  icon: LucideIcons.minus,
                  dense: true,
                  onPressed: onRemove,
                ),
              const SizedBox(width: 8),
              SoftButton(
                label: _t('编辑'),
                icon: LucideIcons.arrowRight,
                dense: true,
                primary: true,
                onPressed: onOpen,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MetaBit extends StatelessWidget {
  const _MetaBit({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Text(
      text,
      style: TextStyle(
        fontFamily: AppTypography.ui,
        fontSize: 11.5,
        color: _paperMuted(c),
      ),
    );
  }
}

const Map<String, String> _en = <String, String>{
  '再点一次，进入编辑': 'Tap again to edit',
  '移出白板': 'Remove from board',
  '卡片操作': 'Card actions',
};

String _t(String zh, [Map<String, Object?>? args]) => tr(zh, args, _en);

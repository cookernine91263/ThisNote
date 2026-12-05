import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';

import '../../ink/ink_controller.dart';
import '../../ink/ink_engine.dart';
import '../../ink/ink_models.dart';

/// 盖在正文上的一层墨迹。
///
/// 墨迹使用「正文内容坐标」绘制：每一笔落笔时就把所在行的版面坐标冻结
/// 下来（[InkStroke.frame]），之后正文增删、换字号、改窗口宽度都不会
/// 重新计算它的位置。滚动只是整层平移，墨迹和文字一起走，但不会被文字的
/// 排版推着走。
class InkOverlay extends StatefulWidget {
  const InkOverlay({
    required this.ink,
    required this.controller,
    required this.editorKey,
    required this.scrollController,
    required this.enabled,
    this.onExit,
    super.key,
  });

  final InkController ink;
  final QuillController controller;
  final GlobalKey<EditorState> editorKey;
  final ScrollController scrollController;
  final bool enabled;
  final VoidCallback? onExit;

  @override
  State<InkOverlay> createState() => _InkOverlayState();
}

class _InkOverlayState extends State<InkOverlay> {
  final _boxKey = GlobalKey();
  final _focus = FocusNode(debugLabel: 'ink-mode');

  /// 滚动、正文变化只触发重绘，不重建整棵覆盖层。
  final _repaint = _InkRepaint();

  /// 已完成的笔画录成 Picture：继续画、滚动画布时直接复用，
  /// 不用每帧重建轮廓与铅笔颗粒。
  final Map<InkStroke, _CachedInk> _cached = {};

  final Map<int, Offset> _pointers = {};

  InkStrokeBuilder? _builder;
  InkStroke? _draft;

  Offset? _cursor;
  bool _erasing = false;
  bool _panning = false;
  Offset _panLast = Offset.zero;
  bool _blockDraw = false;
  bool _stylusDown = false;
  bool _freezeScheduled = false;

  static const double _eraserRadius = 15;

  @override
  void initState() {
    super.initState();
    widget.ink.addListener(_onInkChanged);
    widget.controller.addListener(_repaint.bump);
    widget.scrollController.addListener(_repaint.bump);
    if (widget.enabled) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _focus.requestFocus(),
      );
    }
  }

  @override
  void didUpdateWidget(covariant InkOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.ink, widget.ink)) {
      oldWidget.ink.removeListener(_onInkChanged);
      _disposeCached();
      widget.ink.addListener(_onInkChanged);
    }
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_repaint.bump);
      widget.controller.addListener(_repaint.bump);
    }
    if (!identical(oldWidget.scrollController, widget.scrollController)) {
      oldWidget.scrollController.removeListener(_repaint.bump);
      widget.scrollController.addListener(_repaint.bump);
    }
    if (widget.enabled && !oldWidget.enabled) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _focus.requestFocus(),
      );
    }
    if (!widget.enabled) {
      _endErase();
      _cancelDraft();
    }
  }

  @override
  void dispose() {
    widget.ink.removeListener(_onInkChanged);
    widget.controller.removeListener(_repaint.bump);
    widget.scrollController.removeListener(_repaint.bump);
    _disposeCached();
    _repaint.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// 墨迹增删、撤销重做后清掉失效的笔画缓存。撤销回来的还是原来那些
  /// 笔画对象，缓存若被清掉会按需重录，不会画错。
  void _onInkChanged() {
    if (_cached.isNotEmpty) {
      final live = widget.ink.strokes.toSet();
      final stale = [
        for (final stroke in _cached.keys)
          if (!live.contains(stroke)) stroke,
      ];
      for (final stroke in stale) {
        _cached.remove(stroke)?.dispose();
      }
    }
    _repaint.bump();
  }

  void _disposeCached() {
    for (final cached in _cached.values) {
      cached.dispose();
    }
    _cached.clear();
  }

  _CachedInk _cachedInk(InkStroke stroke, InkFrame frame) {
    final existing = _cached[stroke];
    if (existing != null) return existing;
    final recorder = ui.PictureRecorder();
    paintInkStroke(Canvas(recorder), stroke, frame);
    final cached = _CachedInk(
      recorder.endRecording(),
      _inkBounds(stroke, frame),
    );
    _cached[stroke] = cached;
    return cached;
  }

  RenderEditor? get _renderEditor =>
      widget.editorKey.currentState?.renderEditor;

  RenderBox? get _box {
    final object = _boxKey.currentContext?.findRenderObject();
    return object is RenderBox && object.hasSize ? object : null;
  }

  /// 屏幕坐标 → 正文内容坐标。滚动不会改变这个坐标，所以墨迹只要记住
  /// 它，就与正文排版脱钩了。
  Offset? _toDocument(Offset local) {
    final render = _renderEditor;
    final box = _box;
    if (render == null || box == null) return null;
    return render.globalToLocal(box.localToGlobal(local));
  }

  /// 正文内容坐标原点在覆盖层里的位置。绘制时用画布平移一次，之后所有
  /// 墨迹都按内容坐标落笔；滚动时重新取一次即可。
  Offset? _documentOrigin() {
    final render = _renderEditor;
    final box = _box;
    if (render == null || box == null) return null;
    return box.globalToLocal(render.localToGlobal(Offset.zero));
  }

  int? _anchorAt(Offset local) {
    final render = _renderEditor;
    final box = _box;
    if (render == null || box == null || !render.hasSize) return null;
    final position = render.getPositionForOffset(box.localToGlobal(local));
    final limit = math.max(0, widget.controller.document.length - 1);
    return position.offset.clamp(0, limit);
  }

  /// 按字符锚点问正文「这一行在哪」。只给旧版存档补冻结坐标用。
  InkFrame? _anchorFrame(int anchor) {
    final render = _renderEditor;
    if (render == null || !render.hasSize) return null;
    final limit = math.max(0, widget.controller.document.length - 1);
    final position = TextPosition(offset: anchor.clamp(0, limit));
    try {
      final rect = render.getLocalRectForCaret(position);
      final height = rect.height > 0.5
          ? rect.height
          : render.preferredLineHeight(position);
      return InkFrame(
        rect.topLeft,
        math.max(1, render.size.width),
        math.max(1, height),
      );
    } catch (_) {
      return null;
    }
  }

  InkFrame? _frameFor(InkStroke stroke) =>
      stroke.frame ?? _anchorFrame(stroke.anchor);

  void _scheduleFreezeIfNeeded() {
    if (_freezeScheduled) return;
    if (!widget.ink.strokes.any((stroke) => stroke.frame == null)) return;
    _freezeScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _freezeScheduled = false;
      if (!mounted) return;
      // 第一次排版完成后把旧墨迹钉在当前位置；之后它们就不受正文影响了。
      if (widget.ink.freezeFrames(_anchorFrame)) _repaint.bump();
    });
  }

  void _refreshDraft() {
    _draft = _builder?.draft();
    _repaint.bump();
  }

  void _endErase() {
    if (!_erasing) return;
    _erasing = false;
    widget.ink.commitErase();
  }

  void _cancelDraft() {
    _builder = null;
    _draft = null;
    _repaint.bump();
  }

  void _onDown(PointerDownEvent event) {
    final stylus =
        event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus;
    if (stylus) {
      _stylusDown = true;
    } else if (_stylusDown) {
      // 压感笔在写时手掌压上来，不要留下一个点。
      return;
    }
    _focus.requestFocus();
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length >= 2) {
      _endErase();
      _cancelDraft();
      _blockDraw = true;
      _panLast = _centroid();
      return;
    }
    if (_blockDraw) return;
    if (widget.ink.tool == InkTool.hand) {
      _panLast = event.localPosition;
      _panning = true;
      return;
    }
    if (widget.ink.tool == InkTool.eraser) {
      widget.ink.beginErase();
      _erasing = true;
      _eraseAt(event.localPosition);
      return;
    }
    final anchor = _anchorAt(event.localPosition);
    if (anchor == null) return;
    final frame = _anchorFrame(anchor);
    final document = _toDocument(event.localPosition);
    if (frame == null || document == null) return;
    _builder = InkStrokeBuilder(
      brush: widget.ink.brush,
      size: widget.ink.size,
      anchor: anchor,
      color: widget.ink.color,
      frame: frame,
    )..begin(document, event.kind, event.pressure, event.timeStamp);
    _refreshDraft();
  }

  void _onMove(PointerMoveEvent event) {
    _pointers[event.pointer] = event.localPosition;
    _cursor = event.localPosition;
    if (_pointers.length >= 2) {
      final center = _centroid();
      final delta = center - _panLast;
      _panLast = center;
      _panBy(delta);
      return;
    }
    if (_blockDraw) return;
    if (_panning) {
      final delta = event.localPosition - _panLast;
      _panLast = event.localPosition;
      _panBy(delta);
      return;
    }
    if (_erasing) {
      _eraseAt(event.localPosition);
      return;
    }
    final builder = _builder;
    final document = _toDocument(event.localPosition);
    if (builder == null || document == null) return;
    builder.extend(document, event.kind, event.pressure, event.timeStamp);
    _refreshDraft();
  }

  void _onUp(PointerEvent event) {
    if (event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus) {
      _stylusDown = false;
    }
    _pointers.remove(event.pointer);
    if (_panning && _pointers.isEmpty) _panning = false;
    if (_blockDraw && _pointers.isEmpty) _blockDraw = false;
    if (_pointers.isNotEmpty) return;
    _endErase();
    final builder = _builder;
    if (builder != null) {
      final stroke = builder.finish();
      _builder = null;
      _draft = null;
      if (stroke != null) widget.ink.addStroke(stroke);
      _repaint.bump();
    }
  }

  Offset _centroid() {
    if (_pointers.isEmpty) return Offset.zero;
    var sum = Offset.zero;
    for (final point in _pointers.values) {
      sum += point;
    }
    return sum / _pointers.length.toDouble();
  }

  void _panBy(Offset delta) {
    if (!widget.scrollController.hasClients) return;
    final position = widget.scrollController.position;
    if (!position.hasContentDimensions) return;
    final next = (position.pixels - delta.dy).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (next != position.pixels) widget.scrollController.jumpTo(next);
  }

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (!widget.scrollController.hasClients) return;
    final position = widget.scrollController.position;
    if (!position.hasContentDimensions) return;
    final next = (position.pixels + event.scrollDelta.dy).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (next != position.pixels) widget.scrollController.jumpTo(next);
  }

  void _eraseAt(Offset local) {
    final document = _toDocument(local);
    if (document == null) return;
    for (var i = widget.ink.strokes.length - 1; i >= 0; i--) {
      final stroke = widget.ink.strokes[i];
      final frame = _frameFor(stroke);
      if (frame == null) continue;
      final segments = splitInkPointsAt(stroke, frame, document, _eraserRadius);
      if (segments == null) continue;
      widget.ink.replaceStrokeAt(i, segments);
    }
    _repaint.bump();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final command = keys.isControlPressed || keys.isMetaPressed;
    if (command && event.logicalKey == LogicalKeyboardKey.keyZ) {
      if (keys.isShiftPressed) {
        widget.ink.redo();
      } else {
        widget.ink.undo();
      }
      return KeyEventResult.handled;
    }
    if (command && event.logicalKey == LogicalKeyboardKey.keyY) {
      widget.ink.redo();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      widget.onExit?.call();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    _scheduleFreezeIfNeeded();
    final tool = widget.ink.tool;
    final cursor = !widget.enabled || tool == InkTool.hand
        ? MouseCursor.defer
        : SystemMouseCursors.precise;
    return IgnorePointer(
      ignoring: !widget.enabled,
      child: Focus(
        focusNode: _focus,
        onKeyEvent: _onKey,
        child: MouseRegion(
          cursor: cursor,
          onHover: (event) {
            if (!widget.enabled) return;
            _cursor = event.localPosition;
            _repaint.bump();
          },
          onExit: (_) {
            if (_cursor == null) return;
            _cursor = null;
            _repaint.bump();
          },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _onDown,
            onPointerMove: _onMove,
            onPointerUp: _onUp,
            onPointerCancel: _onUp,
            onPointerSignal: _onSignal,
            onPointerPanZoomStart: (_) => _cancelDraft(),
            onPointerPanZoomUpdate: (event) => _panBy(event.panDelta),
            child: SizedBox.expand(
              key: _boxKey,
              child: ClipRect(
                child: CustomPaint(
                  painter: _InkPainter(state: this, repaint: _repaint),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InkRepaint extends ChangeNotifier {
  void bump() => notifyListeners();
}

class _CachedInk {
  _CachedInk(this.picture, this.bounds);

  final ui.Picture picture;
  final Rect bounds;

  void dispose() => picture.dispose();
}

/// 一笔墨迹在正文内容坐标里的包围盒，用来跳过视口外的笔画。
Rect _inkBounds(InkStroke stroke, InkFrame frame) {
  var left = double.infinity;
  var top = double.infinity;
  var right = double.negativeInfinity;
  var bottom = double.negativeInfinity;
  for (final point in stroke.points) {
    final at = frame.point(point);
    final pad = frame.strokeWidth(point) / 2 + 1;
    left = math.min(left, at.dx - pad);
    top = math.min(top, at.dy - pad);
    right = math.max(right, at.dx + pad);
    bottom = math.max(bottom, at.dy + pad);
  }
  if (!left.isFinite) return Rect.zero;
  return Rect.fromLTRB(left, top, right, bottom);
}

class _InkPainter extends CustomPainter {
  _InkPainter({required this.state, required Listenable repaint})
    : super(repaint: repaint);

  final _InkOverlayState state;

  @override
  void paint(Canvas canvas, Size size) {
    final origin = state._documentOrigin();
    if (origin != null) {
      // 视口对应的正文坐标范围，滚动时只画落在里面的笔画。
      final visible = Rect.fromLTWH(
        -origin.dx,
        -origin.dy,
        size.width,
        size.height,
      );
      canvas.save();
      canvas.translate(origin.dx, origin.dy);
      for (final stroke in state.widget.ink.strokes) {
        final frame = state._frameFor(stroke);
        if (frame == null) continue;
        if (stroke.frame == null) {
          // 旧存档还没冻结坐标，先直接画；冻结后就会进缓存。
          paintInkStroke(canvas, stroke, frame);
          continue;
        }
        final cached = state._cachedInk(stroke, frame);
        if (!cached.bounds.overlaps(visible)) continue;
        canvas.drawPicture(cached.picture);
      }
      final draft = state._draft;
      if (draft != null) {
        final frame = state._frameFor(draft);
        if (frame != null) paintInkStroke(canvas, draft, frame);
      }
      canvas.restore();
    }
    final at = state._cursor;
    if (at == null || !state.widget.enabled) return;
    final tool = state.widget.ink.tool;
    if (tool == InkTool.eraser) {
      final radius = _InkOverlayState._eraserRadius;
      canvas.drawCircle(
        at,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = const Color(0x88000000),
      );
      canvas.drawCircle(at, radius, Paint()..color = const Color(0x14FFFFFF));
    } else {
      final radius =
          state.widget.ink.size *
          (state.widget.ink.brush == InkBrush.marker ? 1.35 : 0.6);
      canvas.drawCircle(
        at,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = const Color(0x66000000),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _InkPainter old) => true;
}

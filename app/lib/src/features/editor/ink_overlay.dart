import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';

import '../../ink/ink_controller.dart';
import '../../ink/ink_engine.dart';
import '../../ink/ink_models.dart';

/// 盖在正文上的一层墨迹。打开批注模式时接管手势，其余时候只负责把
/// 已经存在的墨迹画出来（不挡选择、不挡点击）。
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
  final Map<int, Offset> _pointers = {};

  InkStrokeBuilder? _builder;
  InkStroke? _draft;
  int? _draftAnchor;

  Offset? _cursor;
  bool _erasing = false;
  bool _panning = false;
  Offset _panLast = Offset.zero;
  bool _blockDraw = false;
  bool _stylusDown = false;

  static const double _eraserRadius = 15;

  @override
  void initState() {
    super.initState();
    widget.ink.addListener(_repaint);
    widget.controller.addListener(_repaint);
    widget.scrollController.addListener(_repaint);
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
      oldWidget.ink.removeListener(_repaint);
      widget.ink.addListener(_repaint);
    }
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_repaint);
      widget.controller.addListener(_repaint);
    }
    if (!identical(oldWidget.scrollController, widget.scrollController)) {
      oldWidget.scrollController.removeListener(_repaint);
      widget.scrollController.addListener(_repaint);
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
    widget.ink.removeListener(_repaint);
    widget.controller.removeListener(_repaint);
    widget.scrollController.removeListener(_repaint);
    _focus.dispose();
    super.dispose();
  }

  void _repaint() {
    if (mounted) setState(() {});
  }

  RenderEditor? get _renderEditor =>
      widget.editorKey.currentState?.renderEditor;

  RenderBox? get _box {
    final object = _boxKey.currentContext?.findRenderObject();
    return object is RenderBox && object.hasSize ? object : null;
  }

  int? _anchorAt(Offset local) {
    final render = _renderEditor;
    final box = _box;
    if (render == null || box == null || !render.hasSize) return null;
    final position = render.getPositionForOffset(box.localToGlobal(local));
    final limit = math.max(0, widget.controller.document.length - 1);
    return position.offset.clamp(0, limit);
  }

  InkFrame? _frameAt(int anchor) {
    final render = _renderEditor;
    final box = _box;
    if (render == null || box == null || !render.hasSize) return null;
    final limit = math.max(0, widget.controller.document.length - 1);
    final position = TextPosition(offset: anchor.clamp(0, limit));
    try {
      final rect = render.getLocalRectForCaret(position);
      final origin = box.globalToLocal(render.localToGlobal(rect.topLeft));
      final height = rect.height > 0.5
          ? rect.height
          : render.preferredLineHeight(position);
      return InkFrame(
        origin,
        math.max(1, render.size.width),
        math.max(1, height),
      );
    } catch (_) {
      return null;
    }
  }

  void _refreshDraft() {
    _draft = _builder?.draft();
    setState(() {});
  }

  void _endErase() {
    if (!_erasing) return;
    _erasing = false;
    widget.ink.commitErase();
  }

  void _cancelDraft() {
    _builder = null;
    _draft = null;
    _draftAnchor = null;
    if (mounted) setState(() {});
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
    final frame = _frameAt(anchor);
    if (frame == null) return;
    _draftAnchor = anchor;
    _builder = InkStrokeBuilder(
      brush: widget.ink.brush,
      size: widget.ink.size,
      anchor: anchor,
      color: widget.ink.color,
      frame: frame,
    )..begin(event.localPosition, event.kind, event.pressure, event.timeStamp);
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
    if (builder == null) return;
    builder.extend(
      event.localPosition,
      event.kind,
      event.pressure,
      event.timeStamp,
    );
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
      _draftAnchor = null;
      if (stroke != null) widget.ink.addStroke(stroke);
      setState(() {});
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
    for (var i = widget.ink.strokes.length - 1; i >= 0; i--) {
      final stroke = widget.ink.strokes[i];
      final frame = _frameAt(stroke.anchor);
      if (frame == null) continue;
      final segments = splitInkPointsAt(stroke, frame, local, _eraserRadius);
      if (segments == null) continue;
      widget.ink.replaceStrokeAt(i, segments);
    }
    setState(() {});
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
            setState(() {});
          },
          onExit: (_) {
            if (_cursor == null) return;
            _cursor = null;
            setState(() {});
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
                  painter: _InkPainter(
                    strokes: widget.ink.strokes,
                    draft: _draft,
                    draftAnchor: _draftAnchor,
                    frameAt: _frameAt,
                    cursor: widget.enabled && _cursor != null ? _cursor : null,
                    eraser: widget.enabled && tool == InkTool.eraser,
                    eraserRadius: _eraserRadius,
                    brushRadius:
                        widget.ink.size *
                        (widget.ink.brush == InkBrush.marker ? 1.35 : 0.6),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InkPainter extends CustomPainter {
  _InkPainter({
    required this.strokes,
    required this.draft,
    required this.draftAnchor,
    required this.frameAt,
    required this.cursor,
    required this.eraser,
    required this.eraserRadius,
    required this.brushRadius,
  });

  final List<InkStroke> strokes;
  final InkStroke? draft;
  final int? draftAnchor;
  final InkFrame? Function(int anchor) frameAt;
  final Offset? cursor;
  final bool eraser;
  final double eraserRadius;
  final double brushRadius;

  @override
  void paint(Canvas canvas, Size size) {
    paintInkStrokes(canvas, strokes, frameAt);
    final strokeDraft = draft;
    if (strokeDraft != null && draftAnchor != null) {
      final frame = frameAt(draftAnchor!);
      if (frame != null) paintInkStroke(canvas, strokeDraft, frame);
    }
    final at = cursor;
    if (at == null) return;
    if (eraser) {
      canvas.drawCircle(
        at,
        eraserRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = const Color(0x88000000),
      );
      canvas.drawCircle(
        at,
        eraserRadius,
        Paint()..color = const Color(0x14FFFFFF),
      );
    } else {
      canvas.drawCircle(
        at,
        brushRadius,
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

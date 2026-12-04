import 'dart:math' as math;
import 'dart:ui' show PathMetric, Tangent, lerpDouble;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/responsive.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/board_models.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/board_controller.dart';
import 'board_card.dart';
import 'board_chrome.dart';

part 'board_links.dart';

const double _zonesBarHeight = 52;
const double _minScale = 0.25;
const double _maxScale = 2.6;
const _flickPause = Duration(milliseconds: 80);

class BoardPage extends StatefulWidget {
  const BoardPage({super.key});

  @override
  State<BoardPage> createState() => _BoardPageState();
}

class _BoardPageState extends State<BoardPage> with TickerProviderStateMixin {
  final GlobalKey _canvasKey = GlobalKey();
  final Uuid _uuid = const Uuid();

  String _boardId = Board.allId;
  BoardTool _tool = BoardTool.select;

  /// 世界 → 画布：screen = world * scale + offset
  double _scale = 1;
  Offset _offset = const Offset(24, 24);
  bool _viewRestored = false;
  Size _viewport = Size.zero;

  late final AnimationController _viewC = AnimationController(
    vsync: this,
    duration: Motion.slow,
  )..addListener(_onViewTick);
  double _viewFromScale = 1;
  double _viewToScale = 1;
  Offset _viewFromOffset = Offset.zero;
  Offset _viewToOffset = Offset.zero;
  Curve _viewCurve = Motion.spring;
  bool _viewZooming = false;

  late final AnimationController _showcaseC = AnimationController(
    vsync: this,
    duration: Motion.base,
  );

  final ValueNotifier<int> _linkTick = ValueNotifier(0);
  final Map<String, AnimationController> _linkAnim = {};
  final Map<String, _RetiringLink> _retiringLinks = {};
  late final AnimationController _snapC = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 100),
    value: 1,
  )..addListener(_tickLinks);
  late final AnimationController _draftExitC = AnimationController(
    vsync: this,
    value: 1,
  )..addListener(_tickLinks);
  late final AnimationController _selectionC = AnimationController(
    vsync: this,
    duration: Motion.fast,
    value: 1,
  )..addListener(_tickLinks);
  Map<String, double> _selectionFrom = {};

  String? _showcaseId;
  ({NoteMeta note, String text, Rect rect})? _removedShowcase;
  String? _selectedLinkId;
  Offset _chipAnchor = Offset.zero;

  String? _dragId;
  Offset? _dragPos;
  Offset _dragOrigin = Offset.zero;
  Offset _dragStartGlobal = Offset.zero;

  String? _linkFrom;
  String? _linkTarget;
  Offset _linkPointer = Offset.zero;
  Rect? _snapFrom;
  _LinkCurve? _exitingDraft;
  String? _draftCommittedLinkId;

  BoardStroke? _draft;
  int _pointers = 0;

  double _baseScale = 1;
  Offset _gestureWorldOrigin = Offset.zero;
  Offset _gestureFocal = Offset.zero;
  Duration? _gestureMoveAt;
  Duration? _viewReleasedAt;
  bool _gestureZoomed = false;
  ({Offset focal, double factor, Duration time})? _pendingPinch;

  Color? _brushColor;
  double _brushWidth = 2;

  final List<_Undo> _undo = [];
  bool _panelOpen = false;
  String _panelQuery = '';
  final Set<String> _panelSelected = {};
  bool _syncScheduled = false;
  bool _pruneScheduled = false;
  bool? _lastMobile;

  @override
  void dispose() {
    _viewC.dispose();
    _showcaseC.dispose();
    _snapC.dispose();
    _draftExitC.dispose();
    _selectionC.dispose();
    _clearLinkAnimations();
    _linkTick.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // 坐标换算
  // ---------------------------------------------------------------------------

  Offset _toWorld(Offset global) {
    final box = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    final local = box == null ? global : box.globalToLocal(global);
    return (local - _offset) / _scale;
  }

  Offset _toWorldLocal(Offset local) => (local - _offset) / _scale;

  Rect _cardScreenRect(BoardCard card) => Rect.fromLTWH(
    card.x * _scale + _offset.dx,
    card.y * _scale + _offset.dy,
    kBoardCardWidth * _scale,
    kBoardCardHeight * _scale,
  );

  // ---------------------------------------------------------------------------
  // 视口
  // ---------------------------------------------------------------------------

  void _onViewTick() {
    final t = _viewCurve.transform(_viewC.value);
    setState(() {
      _scale = lerpDouble(_viewFromScale, _viewToScale, t)!;
      _offset = Offset.lerp(_viewFromOffset, _viewToOffset, t)!;
    });
  }

  void _animateView(
    double scale,
    Offset offset, {
    Duration duration = Motion.slow,
    Curve curve = Motion.spring,
    bool zooming = false,
  }) {
    _viewFromScale = _scale;
    _viewFromOffset = _offset;
    _viewToScale = scale;
    _viewToOffset = offset;
    _viewCurve = curve;
    _viewZooming = zooming;
    if (MediaQuery.disableAnimationsOf(context)) {
      _viewC.value = 1;
    } else {
      _viewC.duration = duration;
      _viewC.forward(from: 0);
    }
    // Keep the destination if the user leaves the whiteboard before settling.
    _persistView(scale: scale, offset: offset);
  }

  void _persistView({double? scale, Offset? offset}) {
    context.read<AppState>().boards.setView(
      _boardId,
      offset ?? _offset,
      scale ?? _scale,
      mobile: Breakpoints.isMobile(MediaQuery.sizeOf(context).width),
    );
  }

  void _stopView() {
    if (!_viewC.isAnimating) return;
    _viewC.stop();
    _persistView();
  }

  double get _zoomBaseScale =>
      _viewC.isAnimating && _viewZooming ? _viewToScale : _scale;

  void _zoomAt(Offset local, double factor, Duration duration) {
    if (!factor.isFinite || factor <= 0) return;
    final base = _zoomBaseScale;
    final next = (base * factor).clamp(_minScale, _maxScale);
    if (next == base) return;
    _animateView(
      next,
      local - _toWorldLocal(local) * next,
      duration: duration,
      curve: Motion.enter,
      zooming: true,
    );
  }

  void _zoomBy(double factor) =>
      _zoomAt(_viewport.center(Offset.zero), factor, Motion.base);

  void _resetZoom() => _zoomBy(1 / _zoomBaseScale);

  void _fitToContent() {
    final controller = context.read<AppState>().boards;
    final board = controller.byId(_boardId) ?? controller.allBoard;
    final ids = _notesFor(board).map((n) => n.id);
    final bounds = controller.contentBounds(_boardId, ids);
    if (bounds == null || _viewport == Size.zero) {
      _animateView(1, const Offset(24, 24));
      return;
    }
    final padded = bounds.inflate(64);
    final mobile = Breakpoints.isMobile(MediaQuery.sizeOf(context).width);
    // 手机上把整片内容缩进屏幕会让卡片小到读不了：给一个可读的下限，
    // 放不下的部分让用户自己平移。
    final floor = mobile ? 0.72 : 0.4;
    final fit = math.min(
      _viewport.width / padded.width,
      _viewport.height / padded.height,
    );
    final next = fit.clamp(math.max(_minScale, floor), 1.0).toDouble();
    final fitsX = padded.width * next <= _viewport.width;
    final fitsY = padded.height * next <= _viewport.height;
    _animateView(
      next,
      Offset(
        fitsX
            ? _viewport.width / 2 - padded.center.dx * next
            : 20 - padded.left * next,
        fitsY
            ? _viewport.height / 2 - padded.center.dy * next
            : 20 - padded.top * next,
      ),
    );
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScaleEvent) {
      _zoomAt(event.localPosition, event.scale, Motion.fast);
      return;
    }
    if (event is! PointerScrollEvent) return;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed || keyboard.isMetaPressed) {
      final factor = math.exp(-event.scrollDelta.dy * 0.0016);
      _zoomAt(event.localPosition, factor, Motion.fast);
    } else {
      _stopView();
      setState(() {
        _offset -= Offset(event.scrollDelta.dx, event.scrollDelta.dy);
      });
      _persistView();
    }
  }

  void _onScaleStart(ScaleStartDetails details) {
    _stopView();
    _pendingPinch = null;
    _gestureMoveAt = null;
    _viewReleasedAt = null;
    _gestureZoomed = false;
    _baseScale = _scale;
    _gestureWorldOrigin = _toWorldLocal(details.localFocalPoint);
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    // 画笔 / 橡皮下单指用来画，两指才缩放。
    if ((_tool == BoardTool.draw || _tool == BoardTool.erase) &&
        details.pointerCount < 2) {
      return;
    }
    final next = (_baseScale * details.scale).clamp(_minScale, _maxScale);
    final focal = details.localFocalPoint;
    final offset = focal - _gestureWorldOrigin * next;
    if (next == _scale && offset == _offset) return;
    _gestureMoveAt = details.sourceTimeStamp;
    _gestureFocal = focal;
    _gestureZoomed |=
        details.pointerCount >= 2 && (next - _scale).abs() > 0.001;
    setState(() {
      _scale = next;
      _offset = offset;
    });
  }

  void _onScaleEnd(ScaleEndDetails details) {
    final movedAt = _gestureMoveAt;
    _gestureMoveAt = null;
    if (movedAt == null) return;
    _persistView();
    final releaseAt = _viewReleasedAt;
    if (MediaQuery.disableAnimationsOf(context) ||
        releaseAt == null ||
        releaseAt < movedAt ||
        releaseAt - movedAt > _flickPause) {
      return;
    }

    if (_gestureZoomed) {
      final velocity = details.scaleVelocity * _baseScale / _scale;
      if (velocity.abs() < 0.30) return;
      final factor = math.exp((velocity * 0.058).clamp(-0.095, 0.095));
      if (details.pointerCount == 0) {
        _zoomAt(_gestureFocal, factor, const Duration(milliseconds: 205));
      } else if (details.pointerCount == 1) {
        // Reserve the pinch tail until the last finger leaves the board.
        _pendingPinch = (focal: _gestureFocal, factor: factor, time: releaseAt);
      }
      return;
    }

    if (details.pointerCount != 0) return;
    final velocity = details.velocity.pixelsPerSecond;
    final speed = velocity.distance;
    if (speed < 160) return;
    final distance = math.min(speed * 0.095, 118.0);
    _animateView(
      _scale,
      _offset + velocity / speed * distance,
      duration: const Duration(milliseconds: 285),
      curve: Motion.enter,
    );
  }

  void _onBackgroundTap(Offset global) {
    if (_showcaseId != null) {
      _closeShowcase();
      return;
    }
    if (_tool != BoardTool.select) return;
    final board = context.read<AppState>().boards.byId(_boardId);
    final hit = board == null ? null : _linkAt(board, _toWorld(global));
    _selectLink(hit?.id);
  }

  ({String id, double fraction})? _linkAt(Board board, Offset world) {
    ({String id, double fraction})? hit;
    var best = 14 / _scale;
    for (final link in board.links) {
      final curve = _curveFor(board, link);
      if (curve == null) continue;
      final nearest = curve.hit(world, best, _linkProgress(link.id));
      if (nearest != null) {
        best = nearest.distance;
        hit = (id: link.id, fraction: nearest.fraction);
      }
    }
    return hit;
  }

  void _deleteSelectedLink() {
    final id = _selectedLinkId;
    final board = context.read<AppState>().boards.byId(_boardId);
    if (id != null && board != null) _removeLink(board, id, splitAt: 0.5);
  }

  // ---------------------------------------------------------------------------
  // 卡片
  // ---------------------------------------------------------------------------

  List<NoteMeta> _notesFor(Board board) {
    final active = context.read<AppState>().activeNotes;
    if (board.isAll) return active;
    final ids = board.cards.keys.toSet();
    return active.where((n) => ids.contains(n.id)).toList(growable: false);
  }

  String? _targetAt(Board board, Offset world) {
    final from = _linkFrom;
    if (from == null) return null;
    final app = context.read<AppState>();
    final connected = <String>{
      for (final link in board.links)
        if (link.fromId == from)
          link.toId
        else if (link.toId == from)
          link.fromId,
    };
    String? hit;
    var topZ = -double.infinity;
    var inside = false;
    for (final entry in board.cards.entries) {
      final exact = entry.value.rect.contains(world);
      if (entry.key == from || connected.contains(entry.key)) continue;
      if (!entry.value.rect.inflate(12 / _scale).contains(world)) continue;
      if (app.metaById(entry.key)?.isTrashed != false) continue;
      if ((inside && !exact) || (inside == exact && entry.value.z < topZ)) {
        continue;
      }
      hit = entry.key;
      topZ = entry.value.z.toDouble();
      inside = exact;
    }
    // Dropping on the source or an already connected sheet must not snap
    // through to the halo of a neighbouring sheet.
    if (!inside &&
        [
          from,
          ...connected,
        ].any((id) => board.cards[id]?.rect.contains(world) ?? false)) {
      return null;
    }
    return hit;
  }

  void _onCardPanStart(Board board, String id, DragStartDetails details) {
    final card = board.cards[id];
    if (board.id != _boardId || card == null || _pointers > 1) return;
    _dragStartGlobal = details.globalPosition;
    if (_tool == BoardTool.link) {
      setState(() {
        _linkFrom = id;
        _linkPointer = _toWorld(details.globalPosition);
        _linkTarget = null;
        _snapFrom = null;
      });
      return;
    }
    _dragOrigin = Offset(card.x, card.y);
    setState(() {
      _dragId = id;
      _dragPos = _dragOrigin;
    });
    context.read<AppState>().boards.bringToFront(_boardId, id);
  }

  void _onCardPanUpdate(Board board, String id, DragUpdateDetails details) {
    if (_tool == BoardTool.link && _linkFrom == id) {
      _updateDraft(board, _toWorld(details.globalPosition));
      return;
    }
    if (_dragId != id) return;
    setState(() {
      _dragPos =
          _dragOrigin + (details.globalPosition - _dragStartGlobal) / _scale;
    });
  }

  void _onCardPanEnd(Board board, String id) {
    if (board.id != _boardId) return;
    if (_linkFrom == id) {
      _finishDraft(board, commit: true);
      return;
    }
    if (_dragId != id || _dragPos == null) return;
    context.read<AppState>().boards.moveCard(_boardId, id, _dragPos!);
    setState(() {
      _dragId = null;
      _dragPos = null;
    });
  }

  void _onCardPanCancel(Board board, String id) {
    if (_linkFrom == id) _finishDraft(board);
    if (_dragId == id) {
      setState(() {
        _dragId = null;
        _dragPos = null;
      });
    }
  }

  void _cancelCardGesture() {
    final id = _linkFrom ?? _dragId;
    if (id == null) return;
    final board = context.read<AppState>().boards.byId(_boardId);
    if (board != null) _onCardPanCancel(board, id);
  }

  void _openShowcase(String id) {
    if (_showcaseId != null) return;
    setState(() => _showcaseId = id);
    if (MediaQuery.disableAnimationsOf(context)) {
      _showcaseC.value = 1;
    } else {
      _showcaseC.forward(from: 0);
    }
  }

  void _closeShowcase() {
    if (_showcaseId == null) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _showcaseC.value = 0;
      setState(_clearShowcase);
      return;
    }
    _showcaseC.reverse().whenComplete(() {
      if (mounted && _showcaseC.value == 0) {
        setState(_clearShowcase);
      }
    });
  }

  void _clearShowcase() {
    _showcaseId = null;
    _removedShowcase = null;
  }

  void _removeShowcaseCard(Board board, NoteMeta note, String body, Rect rect) {
    if (_removedShowcase != null) return;
    setState(() => _removedShowcase = (note: note, text: body, rect: rect));
    for (final link in board.links.toList()) {
      if (link.fromId == note.id || link.toId == note.id) {
        _retireLink(board, link);
        _forgetLink(link.id);
      }
    }
    context.read<AppState>().boards.removeNote(board.id, note.id);
    _closeShowcase();
  }

  Future<void> _openNote(String id) async {
    if (_removedShowcase != null) return;
    setState(_clearShowcase);
    _showcaseC.value = 0;
    await context.read<AppState>().openNote(id);
  }

  // ---------------------------------------------------------------------------
  // 连线
  // ---------------------------------------------------------------------------

  void _tickLinks() => _linkTick.value++;

  Rect? _cardRect(Board board, String id) {
    final rect = board.cards[id]?.rect;
    return rect != null && _dragId == id && _dragPos != null
        ? _dragPos! & rect.size
        : rect;
  }

  _LinkCurve? _curveFor(Board board, BoardLink link) {
    final a = _cardRect(board, link.fromId);
    final b = _cardRect(board, link.toId);
    return a == null || b == null ? null : _LinkCurve.between(a, b);
  }

  Rect _draftEnd(Board board) {
    final to = board.cards[_linkTarget]?.rect ?? (_linkPointer & Size.zero);
    final from = _snapFrom;
    return from == null
        ? to
        : Rect.lerp(from, to, Motion.enter.transform(_snapC.value))!;
  }

  _LinkCurve? _draftCurve(Board board) {
    final from = board.cards[_linkFrom]?.rect;
    if (from == null) return null;
    final end = _draftEnd(board);
    return _LinkCurve.between(from, end, preview: _linkTarget == null);
  }

  void _updateDraft(Board board, Offset pointer) {
    final previousEnd = _draftEnd(board);
    _linkPointer = pointer;
    final target = _targetAt(board, pointer);
    if (target == _linkTarget) {
      _tickLinks();
      return;
    }
    setState(() {
      _linkTarget = target;
      _snapFrom = previousEnd;
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _snapC.value = 1;
    } else {
      _snapC.forward(from: 0);
    }
  }

  void _finishDraft(Board board, {bool commit = false}) {
    final from = _linkFrom;
    if (from == null || board.id != _boardId) return;
    final target = commit ? _targetAt(board, _linkPointer) : null;
    final curve = _draftCurve(board);
    final id = target == null
        ? null
        : context.read<AppState>().boards.addLink(board.id, from, target);
    final animate = !MediaQuery.disableAnimationsOf(context);
    setState(() {
      _linkFrom = null;
      _linkTarget = null;
      _snapFrom = null;
      _exitingDraft = animate ? curve : null;
      _draftCommittedLinkId = id;
      if (id != null) _undo.add(_Undo.link(id));
    });
    _snapC.stop();
    if (animate && curve != null) {
      _draftExitC.duration = Duration(milliseconds: id == null ? 180 : 110);
      _draftExitC.forward(from: 0);
    } else {
      _draftExitC.value = 1;
    }
    if (animate && id != null) {
      final motion = _newLinkMotion(360);
      _linkAnim[id] = motion;
      motion.forward().whenComplete(() {
        _linkAnim.remove(id)?.dispose();
        _tickLinks();
      });
    }
  }

  AnimationController _newLinkMotion(int milliseconds) => AnimationController(
    vsync: this,
    duration: Duration(milliseconds: milliseconds),
  )..addListener(_tickLinks);

  double _linkProgress(String id) =>
      Motion.enter.transform(_linkAnim[id]?.value ?? 1);

  double _highlight(String id) => lerpDouble(
    _selectionFrom[id] ?? 0,
    id == _selectedLinkId ? 1 : 0,
    Motion.enter.transform(_selectionC.value),
  )!;

  void _selectLink(String? id) {
    if (id == _selectedLinkId) return;
    final selected = _selectedLinkId;
    final from = <String, double>{
      for (final key in _selectionFrom.keys) key: _highlight(key),
    };
    if (selected != null) from[selected] = _highlight(selected);
    from.removeWhere((_, value) => value < 0.01);
    setState(() {
      _selectionFrom = from;
      _selectedLinkId = id;
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _selectionC.value = 1;
    } else {
      _selectionC.forward(from: 0);
    }
  }

  void _removeLink(Board board, String id, {double? splitAt}) {
    final link = board.links.where((link) => link.id == id).firstOrNull;
    if (link == null) return;
    _retireLink(board, link, splitAt: splitAt);
    _forgetLink(id);
    context.read<AppState>().boards.removeLink(board.id, id);
  }

  void _forgetLink(String id) {
    _undo.removeWhere((entry) => entry.isLink && entry.id == id);
    if (_selectedLinkId == id) _selectLink(null);
    if (_draftCommittedLinkId == id) {
      _exitingDraft = null;
      _draftCommittedLinkId = null;
    }
    _linkAnim.remove(id)?.dispose();
  }

  void _retireLink(Board board, BoardLink link, {double? splitAt}) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    final curve = _curveFor(board, link);
    final end = _linkProgress(link.id);
    if (curve == null || end <= 0) return;
    final motion = _newLinkMotion(260);
    _retiringLinks[link.id] = _RetiringLink(
      curve: curve,
      motion: motion,
      end: end,
      splitAt: splitAt?.clamp(0, end),
      highlight: _highlight(link.id),
    );
    motion.forward().whenComplete(() {
      _retiringLinks.remove(link.id)?.motion.dispose();
      _tickLinks();
    });
  }

  void _clearLinkAnimations() {
    for (final motion in _linkAnim.values) {
      motion.dispose();
    }
    for (final link in _retiringLinks.values) {
      link.motion.dispose();
    }
    _linkAnim.clear();
    _retiringLinks.clear();
  }

  // ---------------------------------------------------------------------------
  // 涂鸦与橡皮
  // ---------------------------------------------------------------------------

  void _onPointerDown(PointerDownEvent event) {
    _stopView();
    _pendingPinch = null;
    _pointers++;
    if (_pointers > 1) {
      // 第二根手指落下：这一笔作废，交给缩放。
      if (_draft != null) setState(() => _draft = null);
      _cancelCardGesture();
      return;
    }
    final world = _toWorld(event.position);
    if (_tool == BoardTool.draw) {
      setState(() {
        _draft = BoardStroke(
          id: 'draft',
          color: (_brushColor ?? AppPalette.of(context).ink).toARGB32(),
          width: _brushWidth,
          points: [world],
        );
      });
    } else if (_tool == BoardTool.erase) {
      _eraseAt(world);
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_pointers != 1) return;
    final world = _toWorld(event.position);
    if (_tool == BoardTool.draw) {
      final draft = _draft;
      if (draft == null) return;
      final last = draft.points.last;
      if ((world - last).distance < 1.2 / _scale) return;
      setState(() => draft.points.add(world));
    } else if (_tool == BoardTool.erase) {
      _eraseAt(world);
    }
  }

  void _onPointerEnd(PointerEvent event) {
    _pointers = math.max(0, _pointers - 1);
    _viewReleasedAt = event.timeStamp;
    if (_pendingPinch case final release? when _pointers == 0) {
      _pendingPinch = null;
      if (event.timeStamp - release.time <= _flickPause &&
          !MediaQuery.disableAnimationsOf(context)) {
        _zoomAt(
          release.focal,
          release.factor,
          const Duration(milliseconds: 205),
        );
      }
    }
    final draft = _draft;
    if (draft == null) return;
    _draft = null;
    if (draft.points.length > 1) {
      final stroke = BoardStroke(
        id: _uuid.v4(),
        color: draft.color,
        width: draft.width,
        points: draft.points,
      );
      context.read<AppState>().boards.addStroke(_boardId, stroke);
      _undo.add(_Undo.stroke(stroke.id));
    }
    setState(() {});
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _pointers = math.max(0, _pointers - 1);
    _pendingPinch = null;
    if (_gestureMoveAt != null) _persistView();
    _gestureMoveAt = null;
    // An accepted Flutter drag may fire onPanEnd on pointer cancellation.
    _cancelCardGesture();
    if (_draft != null) setState(() => _draft = null);
  }

  void _eraseAt(Offset world) {
    final controller = context.read<AppState>().boards;
    final board = controller.byId(_boardId);
    if (board == null) return;
    final radius = 14 / _scale;
    for (final stroke in board.strokes.toList()) {
      final hit = stroke.points.any(
        (p) => (p - world).distance < radius + stroke.width,
      );
      if (!hit) continue;
      controller.removeStroke(_boardId, stroke.id);
      _undo.removeWhere((u) => !u.isLink && u.id == stroke.id);
    }
    for (final link in board.links.toList()) {
      final curve = _curveFor(board, link);
      final hit = curve?.hit(world, radius, _linkProgress(link.id));
      if (hit != null) _removeLink(board, link.id, splitAt: hit.fraction);
    }
  }

  void _undoLast() {
    if (_undo.isEmpty) return;
    final last = _undo.removeLast();
    final controller = context.read<AppState>().boards;
    final board = controller.byId(_boardId);
    if (last.isLink && board != null) {
      _removeLink(board, last.id);
    } else {
      controller.removeStroke(_boardId, last.id);
    }
    setState(() {});
  }

  // ---------------------------------------------------------------------------
  // 区
  // ---------------------------------------------------------------------------

  void _selectBoard(String id) {
    if (id == _boardId) return;
    _stopView();
    if (_gestureMoveAt != null) _persistView();
    _gestureMoveAt = null;
    _pendingPinch = null;
    _clearLinkAnimations();
    _snapC.stop();
    _draftExitC.value = 1;
    _selectionC.value = 1;
    setState(() {
      _boardId = id;
      _viewRestored = false;
      _clearShowcase();
      _selectedLinkId = null;
      _selectionFrom = {};
      _showcaseC.value = 0;
      _dragId = null;
      _dragPos = null;
      _linkFrom = null;
      _linkTarget = null;
      _snapFrom = null;
      _exitingDraft = null;
      _draftCommittedLinkId = null;
      _draft = null;
      _undo.clear();
      _panelSelected.clear();
      _panelQuery = '';
    });
  }

  void _selectTool(Board board, BoardTool tool) {
    if (_tool == tool) return;
    if (_linkFrom != null) _finishDraft(board);
    if (_dragId case final id?) _onCardPanCancel(board, id);
    _selectLink(null);
    setState(() {
      _tool = tool;
      _draft = null;
    });
  }

  Future<void> _createBoard() async {
    final name = await showBoardNameDialog(
      context,
      title: _t('新建一个区'),
      hint: _t('给这个世界起个名字'),
      confirmLabel: _t('创建'),
    );
    if (name == null || !mounted) return;
    final board = context.read<AppState>().boards.createBoard(name);
    _selectBoard(board.id);
  }

  Future<void> _manageBoard(Board board) async {
    final c = AppPalette.of(context);
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: c.lineStrong,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 10),
            ListTile(
              leading: Icon(LucideIcons.pencil, size: 18, color: c.inkSoft),
              title: Text(
                _t('改名'),
                style: TextStyle(color: c.ink, fontSize: 14),
              ),
              onTap: () => Navigator.of(context).pop('rename'),
            ),
            ListTile(
              leading: Icon(LucideIcons.palette, size: 18, color: c.inkSoft),
              title: Text(
                _t('换底色'),
                style: TextStyle(color: c.ink, fontSize: 14),
              ),
              onTap: () => Navigator.of(context).pop('background'),
            ),
            ListTile(
              leading: Icon(LucideIcons.trash2, size: 18, color: c.danger),
              title: Text(
                _t('删除这个区'),
                style: TextStyle(color: c.danger, fontSize: 14),
              ),
              onTap: () => Navigator.of(context).pop('delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    final controller = context.read<AppState>().boards;
    switch (action) {
      case 'rename':
        final name = await showBoardNameDialog(
          context,
          title: _t('改名'),
          initial: board.name,
        );
        if (name != null && mounted) controller.renameBoard(board.id, name);
      case 'background':
        final picked = await _pickBackground();
        if (picked != null && mounted) {
          controller.setBackground(board.id, picked);
        }
      case 'delete':
        final ok = await showConfirm(
          context,
          title: _t('删除这个区'),
          message: _t('文章本身不会被删除，只是这个白板上的摆放、连线和涂鸦会一起消失。'),
          confirmLabel: _t('删除'),
          danger: true,
        );
        if (!ok || !mounted) return;
        controller.deleteBoard(board.id);
        _selectBoard(Board.allId);
    }
  }

  Future<String?> _pickBackground() {
    final c = AppPalette.of(context);
    final options = <(String, String)>[
      ('paper', _t('宣纸')),
      ('night', _t('墨夜')),
      ('blank', _t('素白')),
    ];
    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 14),
            for (final option in options)
              ListTile(
                leading: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: _backgroundColor(option.$1),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: c.lineStrong),
                  ),
                ),
                title: Text(
                  option.$2,
                  style: TextStyle(color: c.ink, fontSize: 14),
                ),
                onTap: () => Navigator.of(context).pop(option.$1),
              ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Color _backgroundColor(String kind) {
    final c = AppPalette.of(context);
    return switch (kind) {
      'night' => c.isDark ? const Color(0xFF0E0D0B) : const Color(0xFF24211C),
      'blank' => c.isDark ? c.surfaceAlt : const Color(0xFFFCFAF5),
      _ => c.paper,
    };
  }

  BoxDecoration _litCanvas(Color base) {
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

  // ---------------------------------------------------------------------------
  // 构建
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    // 白板自己的改动（拖动、涂鸦、连线）只重建这一页，不惊动整个应用。
    return ListenableBuilder(
      listenable: state.boards,
      builder: (context, _) => _buildPage(state, state.boards),
    );
  }

  Widget _buildPage(AppState state, BoardController controller) {
    final board = controller.byId(_boardId) ?? controller.allBoard;
    final notes = board.isAll
        ? state.activeNotes
        : state.activeNotes
              .where((n) => board.cards.containsKey(n.id))
              .toList(growable: false);
    final byId = <String, NoteMeta>{for (final n in notes) n.id: n};

    _scheduleSync(controller, board, notes);
    _schedulePrune(controller, state);
    final mobile = Breakpoints.isMobile(MediaQuery.sizeOf(context).width);
    if (!_viewRestored) _restoreView(board, mobile);
    _handleFormFactor(mobile);

    final c = AppPalette.of(context);
    final brushColors = <Color>[c.ink, c.accent, c.gold, c.sage, c.blue];
    final showcaseNote = _removedShowcase?.note ?? byId[_showcaseId];
    final showcaseText = showcaseNote == null
        ? ''
        : _removedShowcase?.text ?? state.noteText(showcaseNote.id);
    final showcaseCard = board.cards[_showcaseId];
    final showcaseFrom =
        _removedShowcase?.rect ??
        (showcaseCard == null ? null : _cardScreenRect(showcaseCard));
    final paperTexture = state.settings.paperTexture;

    return LayoutBuilder(
      builder: (context, constraints) {
        // 画布从顶栏下面开始：视口按画布算，缩放、适应屏幕和展区才不会偏。
        _viewport = Size(
          constraints.maxWidth,
          math.max(0, constraints.maxHeight - _zonesBarHeight),
        );
        return Stack(
          children: [
            Column(
              children: [
                BoardZonesBar(
                  boards: controller.boards,
                  activeId: board.id,
                  counts: {
                    for (final b in controller.boards)
                      b.id: b.isAll
                          ? state.activeNotes.length
                          : state.activeNotes
                                .where((n) => b.cards.containsKey(n.id))
                                .length,
                  },
                  onSelect: _selectBoard,
                  onCreate: _createBoard,
                  onMore: board.isAll ? null : () => _manageBoard(board),
                  trailing: board.isAll
                      ? null
                      : mobile
                      ? SoftIconButton(
                          icon: LucideIcons.plus,
                          tooltip: _t('添加文章'),
                          active: _panelOpen,
                          onPressed: () =>
                              setState(() => _panelOpen = !_panelOpen),
                        )
                      : SoftButton(
                          label: _t('添加文章'),
                          icon: LucideIcons.plus,
                          dense: true,
                          active: _panelOpen,
                          onPressed: () =>
                              setState(() => _panelOpen = !_panelOpen),
                        ),
                ),
                Expanded(
                  child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : Motion.base,
                    decoration: _litCanvas(_backgroundColor(board.background)),
                    // 画布里的卡片可以平移到视口之外：不裁剪的话它们会画到
                    // 顶栏和工具条上面去。
                    child: ClipRect(child: _canvas(board, byId, paperTexture)),
                  ),
                ),
              ],
            ),
            if (notes.isEmpty) _emptyHint(board),
            Positioned(
              left: 0,
              right: 0,
              bottom: mobile ? 16 : 22,
              child: Center(
                child: BoardToolbar(
                  tool: _tool,
                  onTool: (tool) => _selectTool(board, tool),
                  onUndo: _undoLast,
                  canUndo: _undo.isNotEmpty,
                  brushColor: _brushColor ?? c.ink,
                  onBrushColor: (color) => setState(() => _brushColor = color),
                  brushWidth: _brushWidth,
                  onBrushWidth: (w) => setState(() => _brushWidth = w),
                  colors: brushColors,
                ),
              ),
            ),
            Positioned(
              right: 16,
              top: mobile ? 64 : null,
              bottom: mobile ? null : 24,
              child: BoardZoomBar(
                scale: _scale,
                onZoomIn: () => _zoomBy(1.25),
                onZoomOut: () => _zoomBy(0.8),
                onFit: _fitToContent,
                onReset: _resetZoom,
              ),
            ),
            _linkChip(board),
            if (_panelOpen && !board.isAll) _libraryPanel(board, state, mobile),
            if (showcaseNote != null)
              Positioned(
                top: _zonesBarHeight,
                left: 0,
                right: 0,
                bottom: 0,
                child: BoardShowcase(
                  note: showcaseNote,
                  text: showcaseText,
                  animation: _showcaseC,
                  from: showcaseFrom ?? _showcaseTarget(),
                  to: _showcaseTarget(),
                  paperTexture: paperTexture,
                  removing: _removedShowcase != null,
                  onOpen: () => _openNote(showcaseNote.id),
                  onClose: _closeShowcase,
                  onRemove: board.isAll || showcaseFrom == null
                      ? null
                      : () => _removeShowcaseCard(
                          board,
                          showcaseNote,
                          showcaseText,
                          showcaseFrom,
                        ),
                ),
              ),
          ],
        );
      },
    );
  }

  Rect _showcaseTarget() {
    final width = math.min(580.0, math.max(260.0, _viewport.width - 28));
    final height = math.min(470.0, math.max(240.0, _viewport.height - 96));
    return Rect.fromCenter(
      center: Offset(_viewport.width / 2, _viewport.height / 2),
      width: width,
      height: height,
    );
  }

  /// 窗口在手机和桌面宽度之间来回切换时，重新适应内容：
  /// 桌面上的缩放放到手机里会把卡片挤出屏幕。
  void _handleFormFactor(bool mobile) {
    final first = _lastMobile == null;
    if (_lastMobile == mobile) return;
    _lastMobile = mobile;
    if (first) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitToContent();
    });
  }

  void _restoreView(Board board, bool mobile) {
    _viewRestored = true;
    if (board.hasView && board.viewMobile == mobile) {
      _scale = board.viewScale.clamp(_minScale, _maxScale);
      _offset = Offset(board.viewX, board.viewY);
      return;
    }
    // 第一次打开，或者视口是在另一种界面下存的：先给个稳妥的默认值，
    // 布局出来后再把内容适应到屏幕里。
    _scale = mobile ? 0.78 : 1;
    _offset = const Offset(24, 24);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitToContent();
    });
  }

  void _scheduleSync(
    BoardController controller,
    Board board,
    List<NoteMeta> notes,
  ) {
    if (_syncScheduled) return;
    if (notes.every((n) => board.cards.containsKey(n.id))) return;
    _syncScheduled = true;
    final id = board.id;
    final ids = notes.map((n) => n.id).toList(growable: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (!mounted) return;
      controller.ensureCards(id, ids);
    });
  }

  void _schedulePrune(BoardController controller, AppState state) {
    if (_pruneScheduled) return;
    final existing = state.notes.map((n) => n.id).toSet();
    final hasStale = controller.boards.any(
      (b) => b.cards.keys.any((id) => !existing.contains(id)),
    );
    if (!hasStale) return;
    _pruneScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pruneScheduled = false;
      if (!mounted) return;
      controller.pruneMissing(existing);
    });
  }

  Widget _emptyHint(Board board) {
    final c = AppPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const InkEmpty(size: 110),
            const SizedBox(height: 14),
            Text(
              board.isAll ? _t('还没有文章') : _t('这个世界还是空的'),
              style: TextStyle(
                fontFamily: I18n.isEn ? AppTypography.ui : 'WenKai',
                fontSize: 17,
                color: c.ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              board.isAll
                  ? _t('写下第一篇，它就会出现在这块白板上。')
                  : _t('点「添加文章」挑几篇进来，或者把右侧的条目直接拖进来。'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppTypography.ui,
                fontSize: 12.5,
                height: 1.7,
                color: c.inkMuted,
              ),
            ),
            const SizedBox(height: 16),
            SoftButton(
              label: board.isAll ? _t('开始写') : _t('添加文章'),
              icon: board.isAll ? LucideIcons.penLine : LucideIcons.plus,
              primary: true,
              onPressed: board.isAll
                  ? () => context.read<AppState>().createNote()
                  : () => setState(() => _panelOpen = true),
            ),
          ],
        ),
      ),
    );
  }

  Widget _linkChip(Board board) {
    final link = board.links.where((l) => l.id == _selectedLinkId).firstOrNull;
    final curve = link == null ? null : _curveFor(board, link);
    const radius = 22.0;
    if (curve != null) {
      final screen = curve.position(0.5) * _scale + _offset;
      if (!(Offset.zero & _viewport).contains(screen)) {
        return const SizedBox.shrink();
      }
      _chipAnchor = Offset(
        screen.dx.clamp(radius, math.max(radius, _viewport.width - radius)),
        screen.dy.clamp(radius, math.max(radius, _viewport.height - radius)),
      );
    }
    final c = AppPalette.of(context);
    return Positioned(
      left: _chipAnchor.dx - radius,
      top: _chipAnchor.dy - radius + _zonesBarHeight,
      width: radius * 2,
      height: radius * 2,
      child: AnimatedSwitcher(
        key: ValueKey(board.id),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : Motion.fast,
        switchInCurve: Motion.spring,
        switchOutCurve: Motion.exit,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.center,
          fit: StackFit.expand,
          children: [
            for (final child in previous)
              ExcludeFocus(
                child: ExcludeSemantics(child: IgnorePointer(child: child)),
              ),
            ?current,
          ],
        ),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween(begin: 0.72, end: 1.0).animate(animation),
            child: child,
          ),
        ),
        child: curve == null
            ? null
            : Material(
                key: ValueKey(link!.id),
                type: MaterialType.transparency,
                child: IconButton(
                  tooltip: _t('删除连线'),
                  onPressed: _deleteSelectedLink,
                  padding: EdgeInsets.zero,
                  icon: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: c.surface,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: c.accent.withValues(alpha: 0.65),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: c.shadow.withValues(
                            alpha: c.isDark ? 0.5 : 0.18,
                          ),
                          blurRadius: 9,
                          offset: const Offset(2, 4),
                        ),
                      ],
                    ),
                    child: Icon(LucideIcons.unlink, size: 14, color: c.accent),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _libraryPanel(Board board, AppState state, bool mobile) {
    final query = _panelQuery.trim().toLowerCase();
    final candidates = state.activeNotes
        .where((n) => !board.cards.containsKey(n.id))
        .where(
          (n) =>
              query.isEmpty ||
              n.title.toLowerCase().contains(query) ||
              n.excerpt.toLowerCase().contains(query),
        )
        .toList(growable: false);
    final panel = BoardLibraryPanel(
      notes: candidates,
      selected: _panelSelected,
      query: _panelQuery,
      horizontal: mobile,
      onQuery: (value) => setState(() => _panelQuery = value),
      onToggle: (id) => setState(() {
        if (!_panelSelected.remove(id)) _panelSelected.add(id);
      }),
      onToggleAll: () => setState(() {
        if (_panelSelected.length >= candidates.length) {
          _panelSelected.clear();
        } else {
          _panelSelected.addAll(candidates.map((n) => n.id));
        }
      }),
      onAdd: () {
        context.read<AppState>().boards.addNotes(
          board.id,
          _panelSelected.toList(),
        );
        setState(() {
          _panelSelected.clear();
          _panelOpen = false;
        });
      },
      onClose: () => setState(() => _panelOpen = false),
    );
    if (mobile) {
      return Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        height: math.min(340.0, _viewport.height * 0.52),
        child: panel,
      );
    }
    return Positioned(right: 0, top: 52, bottom: 0, width: 320, child: panel);
  }

  final Map<String, Set<String>> _seenCards = {};

  Widget _canvas(Board board, Map<String, NoteMeta> byId, bool paperTexture) {
    final c = AppPalette.of(context);
    final darkCanvas =
        _backgroundColor(board.background).computeLuminance() < 0.23;
    final linkInk = darkCanvas
        ? const Color(0xFFB3A18C)
        : const Color(0xFF735E4C);
    final linkAccent = darkCanvas ? const Color(0xFFF0A28B) : c.accent;
    final interactive = _tool == BoardTool.select || _tool == BoardTool.link;
    final world = Rect.fromLTWH(
      -_offset.dx / _scale,
      -_offset.dy / _scale,
      _viewport.width / _scale,
      _viewport.height / _scale,
    ).inflate(360);
    final entries = <_CardEntry>[];
    for (final (order, entry) in board.cards.entries.indexed) {
      final note = byId[entry.key];
      if (note == null) continue;
      final rect = _cardRect(board, entry.key)!;
      if (!world.overlaps(rect)) continue;
      entries.add(
        _CardEntry(
          note: note,
          card: entry.value,
          rect: rect,
          order: order,
        ),
      );
    }
    entries.sort((a, b) {
      final z = a.card.z.compareTo(b.card.z);
      return z == 0 ? a.order.compareTo(b.order) : z;
    });

    final cards = <Widget>[];
    final seen = _seenCards.putIfAbsent(board.id, () => {});
    final moving = _gestureMoveAt != null || _viewC.isAnimating;
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final id = entry.note.id;
      final animateArrival = seen.add(id) && !moving;
      Widget card = BoardCardView(
        note: entry.note,
        selected: _linkTarget == id,
        dragging: _dragId == id,
        linkSource: _linkFrom == id,
        paperTexture: paperTexture,
        darkCanvas: darkCanvas,
        onTap: _tool == BoardTool.select ? () => _openShowcase(id) : null,
        onPanStart: interactive ? (d) => _onCardPanStart(board, id, d) : null,
        onPanUpdate: interactive ? (d) => _onCardPanUpdate(board, id, d) : null,
        onPanEnd: interactive ? (_) => _onCardPanEnd(board, id) : null,
        onPanCancel: interactive ? () => _onCardPanCancel(board, id) : null,
      );
      // Keep the card subtree in place so closing the preview cannot replay entry.
      card = FadeTransition(
        opacity: _showcaseId == id
            ? ReverseAnimation(_showcaseC)
            : const AlwaysStoppedAnimation(1),
        child: card,
      );
      cards.add(
        Positioned.fromRect(
          key: ValueKey((board.id, id)),
          rect: entry.rect,
          child: RepaintBoundary(
            child: BoardAppear(
              delay: Duration(milliseconds: 24 * math.min(i, 10)),
              animateOnMount: animateArrival,
              child: card,
            ),
          ),
        ),
      );
    }

    final curves = <String, _LinkCurve>{
      for (final link in board.links)
        if (byId.containsKey(link.fromId) && byId.containsKey(link.toId))
          link.id: ?_curveFor(board, link),
    };

    return DragTarget<NoteMeta>(
      onWillAcceptWithDetails: (_) => !board.isAll,
      onAcceptWithDetails: (details) {
        final box = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
        if (box == null) return;
        final local = box.globalToLocal(details.offset + const Offset(95, 22));
        final at =
            _toWorldLocal(local) -
            const Offset(kBoardCardWidth / 2, kBoardCardHeight / 2);
        context.read<AppState>().boards.addNotes(board.id, [
          details.data.id,
        ], at: at);
        setState(() => _panelOpen = false);
      },
      builder: (context, incoming, _) => Container(
        decoration: BoxDecoration(
          border: incoming.isEmpty
              ? null
              : Border.all(color: c.accent.withValues(alpha: 0.55), width: 2),
        ),
        child: Listener(
          key: _canvasKey,
          onPointerSignal: _onPointerSignal,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerEnd,
          onPointerCancel: _onPointerCancel,
          onPointerPanZoomStart: (_) => _stopView(),
          onPointerPanZoomEnd: (event) => _viewReleasedAt = event.timeStamp,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) => _onBackgroundTap(details.globalPosition),
            onScaleStart: _onScaleStart,
            onScaleUpdate: _onScaleUpdate,
            onScaleEnd: _onScaleEnd,
            child: Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _GridPainter(
                        scale: _scale,
                        offset: _offset,
                        color: c.inkMuted,
                        dark: darkCanvas,
                      ),
                    ),
                  ),
                ),
                // 第 2 层：连线。压在卡片下面，线从卡片边缘"长"出来，
                // 不会横穿卡片上的字。
                Positioned.fill(
                  key: const Key('board-links-layer'),
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _LinkPainter(
                        repaint: _linkTick,
                        scale: _scale,
                        offset: _offset,
                        curves: curves,
                        entering: _linkAnim,
                        retiring: _retiringLinks,
                        highlight: _highlight,
                        ink: linkInk,
                        accent: linkAccent,
                        darkCanvas: darkCanvas,
                      ),
                    ),
                  ),
                ),
                // 第 3 层：卡片。
                Transform(
                  key: const Key('board-cards-layer'),
                  transform: Matrix4.translationValues(
                    _offset.dx,
                    _offset.dy,
                    0,
                  )..scaleByDouble(_scale, _scale, 1, 1),
                  child: IgnorePointer(
                    ignoring: !interactive,
                    child: Stack(clipBehavior: Clip.none, children: cards),
                  ),
                ),
                // 第 4 层：墨迹与正在拖的草稿连线。必须在卡片上面，
                // 否则在卡片上涂鸦会看不见、连线时线会钻到卡片底下。
                // 不接收指针事件，卡片的拖动和点击照常穿透过去。
                Positioned.fill(
                  key: const Key('board-ink-layer'),
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _InkPainter(
                          scale: _scale,
                          offset: _offset,
                          strokes: board.strokes,
                          draft: _draft,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  key: const Key('board-link-preview'),
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _LinkPreviewPainter(
                          repaint: _linkTick,
                          scale: _scale,
                          offset: _offset,
                          current: () => _draftCurve(board),
                          snapped: () => _linkTarget != null,
                          exiting: () => _exitingDraft,
                          exitProgress: _draftExitC,
                          committed: () => _draftCommittedLinkId != null,
                          accent: linkAccent,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CardEntry {
  _CardEntry({
    required this.note,
    required this.card,
    required this.rect,
    required this.order,
  });

  final NoteMeta note;
  final BoardCard card;
  final Rect rect;
  final int order;
}

class _Undo {
  _Undo.link(this.id) : isLink = true;
  _Undo.stroke(this.id) : isLink = false;

  final String id;
  final bool isLink;
}

/// 白板底纹：跟着缩放和位移走的一层点阵。
class _GridPainter extends CustomPainter {
  _GridPainter({
    required this.scale,
    required this.offset,
    required this.color,
    required this.dark,
  });

  final double scale;
  final Offset offset;
  final Color color;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    var step = 32 * scale;
    while (step < 16) {
      step *= 2;
    }
    final pit = Paint()
      ..color = (dark ? Colors.black : color).withValues(
        alpha: dark ? 0.47 : 0.25,
      );
    final rim = Paint()
      ..color = Colors.white.withValues(alpha: dark ? 0.09 : 0.62);
    final startX = offset.dx % step;
    final startY = offset.dy % step;
    for (var x = startX - step; x < size.width + step; x += step) {
      for (var y = startY - step; y < size.height + step; y += step) {
        canvas.drawCircle(Offset(x + 0.45, y + 0.55), 1.15, rim);
        canvas.drawCircle(Offset(x, y), 0.95, pit);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter old) =>
      old.scale != scale ||
      old.offset != offset ||
      old.color != color ||
      old.dark != dark;
}

class _InkPainter extends CustomPainter {
  _InkPainter({
    required this.scale,
    required this.offset,
    required this.strokes,
    required this.draft,
  });

  final double scale;
  final Offset offset;
  final List<BoardStroke> strokes;
  final BoardStroke? draft;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.scale(scale, scale);

    for (final stroke in [...strokes, ?draft]) {
      if (stroke.points.length < 2) continue;
      final path = Path()
        ..moveTo(stroke.points.first.dx, stroke.points.first.dy);
      for (var i = 1; i < stroke.points.length - 1; i++) {
        final current = stroke.points[i];
        final next = stroke.points[i + 1];
        path.quadraticBezierTo(
          current.dx,
          current.dy,
          (current.dx + next.dx) / 2,
          (current.dy + next.dy) / 2,
        );
      }
      final last = stroke.points.last;
      path.lineTo(last.dx, last.dy);
      canvas.drawPath(
        path,
        Paint()
          ..color = Color(stroke.color)
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke.width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _InkPainter old) => true;
}

const Map<String, String> _en = <String, String>{
  '删除连线': 'Delete link',
  '还没有文章': 'No notes yet',
  '这个世界还是空的': 'This world is empty',
  '写下第一篇，它就会出现在这块白板上。': 'Write the first one and it will appear on this board.',
  '点「添加文章」挑几篇进来，或者把右侧的条目直接拖进来。':
      'Use "Add notes" to pick some, or drag items here.',
  '新建一个区': 'New zone',
  '给这个世界起个名字': 'Name this world',
  '创建': 'Create',
  '改名': 'Rename',
  '换底色': 'Background',
  '删除这个区': 'Delete this zone',
  '文章本身不会被删除，只是这个白板上的摆放、连线和涂鸦会一起消失。': 'Your notes stay. Only the layout, links and drawings on this board go away.',
  '宣纸': 'Paper',
  '墨夜': 'Ink night',
  '素白': 'Plain white',
};

String _t(String zh, [Map<String, Object?>? args]) => tr(zh, args, _en);

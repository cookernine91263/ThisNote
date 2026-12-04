import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../../core/motion.dart';
import '../../state/app_state.dart';

/// Keeps the caret near the center of the viewport while writing.
class TypewriterScroll extends StatefulWidget {
  const TypewriterScroll({
    required this.session,
    required this.enabled,
    required this.child,
    super.key,
  });

  final EditorSession session;
  final bool enabled;
  final Widget child;

  @override
  State<TypewriterScroll> createState() => _TypewriterScrollState();
}

class _TypewriterScrollState extends State<TypewriterScroll> {
  DateTime? _manualScrollAt;
  bool _userScrolling = false;
  bool _centerScheduled = false;
  double? _centeringTarget;
  Future<void>? _scrollAnimation;
  late Duration _duration;

  @override
  void initState() {
    super.initState();
    _listen(widget.session);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _duration = Motion.durationOf(context, Motion.base);
  }

  @override
  void didUpdateWidget(covariant TypewriterScroll oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      _unlisten(oldWidget.session);
      _listen(widget.session);
      _manualScrollAt = null;
      _userScrolling = false;
      _centeringTarget = null;
      _scrollAnimation = null;
    } else if (oldWidget.enabled &&
        !widget.enabled &&
        _scrollAnimation != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.enabled || _scrollAnimation == null) return;
        final scroll = widget.session.scrollController;
        if (scroll.hasClients) scroll.jumpTo(scroll.offset);
      });
    }
  }

  void _listen(EditorSession session) {
    session.addListener(_scheduleCenter);
    session.editorFocus.addListener(_scheduleCenter);
  }

  void _unlisten(EditorSession session) {
    session.removeListener(_scheduleCenter);
    session.editorFocus.removeListener(_scheduleCenter);
  }

  @override
  void dispose() {
    _unlisten(widget.session);
    super.dispose();
  }

  bool _onUserScroll(UserScrollNotification notification) {
    if (notification.depth != 0) return false;
    final scrolling = notification.direction != ScrollDirection.idle;
    if (scrolling || _userScrolling) _manualScrollAt = DateTime.now();
    _userScrolling = scrolling;
    return false;
  }

  void _scheduleCenter() {
    if (!widget.enabled || _centerScheduled) return;
    _centerScheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _centerScheduled = false;
      _center();
    });
    binding.ensureVisualUpdate();
  }

  void _center() {
    if (!mounted || !widget.enabled || !widget.session.editorFocus.hasFocus) {
      return;
    }
    final manualScrollAt = _manualScrollAt;
    if (_userScrolling ||
        (manualScrollAt != null &&
            DateTime.now().difference(manualScrollAt) <
                const Duration(milliseconds: 380))) {
      return;
    }

    final render = widget.session.editorKey.currentState?.renderEditor;
    final scroll = widget.session.scrollController;
    if (render == null || !render.hasSize || !scroll.hasClients) return;
    final selection = widget.session.controller.selection;
    if (!selection.isValid) return;
    final offset = selection.extentOffset.clamp(
      0,
      widget.session.controller.document.length - 1,
    );
    final caret = render.getLocalRectForCaret(
      TextPosition(offset: offset, affinity: selection.affinity),
    );
    final position = scroll.position;
    final target = (caret.center.dy - position.viewportDimension / 2).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (_duration == Duration.zero || (target - scroll.offset).abs() < 1) {
      if (target != scroll.offset || _scrollAnimation != null) {
        scroll.jumpTo(target);
      }
      return;
    }
    if (target == _centeringTarget) return;

    _centeringTarget = target;
    final animation = scroll.animateTo(
      target,
      duration: _duration,
      curve: Motion.enter,
    );
    _scrollAnimation = animation;
    animation.whenComplete(() {
      if (identical(_scrollAnimation, animation)) {
        _scrollAnimation = null;
        _centeringTarget = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    _scheduleCenter();
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) _scheduleCenter();
        return false;
      },
      child: NotificationListener<UserScrollNotification>(
        onNotification: _onUserScroll,
        child: widget.child,
      ),
    );
  }
}

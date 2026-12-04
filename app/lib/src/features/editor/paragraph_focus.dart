import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';

import '../../core/motion.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';

/// Dims the text outside the caret's paragraph or visual line.
class EditorFocusOverlay extends StatefulWidget {
  const EditorFocusOverlay({
    required this.session,
    required this.mode,
    required this.paper,
    super.key,
  });

  final EditorSession session;
  final EditorFocusMode mode;
  final Color paper;

  @override
  State<EditorFocusOverlay> createState() => _EditorFocusOverlayState();
}

class _EditorFocusOverlayState extends State<EditorFocusOverlay> {
  Rect? _band;
  bool _measureScheduled = false;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_scheduleMeasure);
    _scheduleMeasure();
  }

  @override
  void didUpdateWidget(covariant EditorFocusOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      oldWidget.session.removeListener(_scheduleMeasure);
      widget.session.addListener(_scheduleMeasure);
      _band = null;
    }
    // The editor can reflow when the viewport or typography settings change.
    _scheduleMeasure();
  }

  @override
  void dispose() {
    widget.session.removeListener(_scheduleMeasure);
    super.dispose();
  }

  void _scheduleMeasure() {
    if (widget.mode == EditorFocusMode.off || _measureScheduled) return;
    _measureScheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (mounted && widget.mode != EditorFocusMode.off) _measure();
    });
    binding.ensureVisualUpdate();
  }

  void _measure() {
    final session = widget.session;
    final render = session.editorKey.currentState?.renderEditor;
    final controller = session.controller;
    final selection = controller.selection;
    if (render == null || !render.hasSize || !selection.isValid) return;

    final document = controller.document;
    final position = TextPosition(
      offset: selection.extentOffset.clamp(0, document.length - 1),
      affinity: selection.affinity,
    );
    var band = render.getLocalRectForCaret(position);
    if (widget.mode == EditorFocusMode.paragraph) {
      // Use document offsets, including trailing empty paragraphs and embeds.
      final line = document.queryChild(position.offset).node as Line;
      final start = render.getLocalRectForCaret(
        TextPosition(offset: line.documentOffset),
      );
      final end = render.getLocalRectForCaret(
        TextPosition(
          offset: line.documentOffset + line.length - 1,
          affinity: TextAffinity.upstream,
        ),
      );
      band = band.expandToInclude(start).expandToInclude(end);
    }
    final verticalBand = Rect.fromLTRB(0, band.top, 0, band.bottom);
    if (verticalBand != _band) setState(() => _band = verticalBand);
  }

  @override
  Widget build(BuildContext context) {
    final band = _band;
    if (band == null) return const SizedBox.shrink();
    final duration = Motion.durationOf(context, Motion.base);
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: widget.mode == EditorFocusMode.off ? 0 : 1),
        duration: duration,
        curve: Motion.enter,
        builder: (context, opacity, child) => opacity == 0
            ? const SizedBox.shrink()
            : Opacity(opacity: opacity, child: child),
        child: TweenAnimationBuilder<Rect?>(
          tween: RectTween(begin: band, end: band),
          duration: duration,
          curve: Motion.enter,
          builder: (context, animatedBand, _) => RepaintBoundary(
            child: CustomPaint(
              painter: _EditorFocusPainter(
                scroll: widget.session.scrollController,
                band: animatedBand ?? band,
                paper: widget.paper,
              ),
              size: Size.infinite,
            ),
          ),
        ),
      ),
    );
  }
}

class _EditorFocusPainter extends CustomPainter {
  _EditorFocusPainter({
    required this.scroll,
    required this.band,
    required this.paper,
  }) : super(repaint: scroll);

  final ScrollController scroll;
  final Rect band;
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    final offset = scroll.hasClients ? scroll.offset : 0.0;
    final top = (band.top - offset).clamp(0.0, size.height);
    final bottom = (band.bottom - offset).clamp(0.0, size.height);
    final paint = Paint()..color = paper.withValues(alpha: 0.82);
    canvas.drawRect(Rect.fromLTRB(0, 0, size.width, top), paint);
    canvas.drawRect(Rect.fromLTRB(0, bottom, size.width, size.height), paint);
  }

  @override
  bool shouldRepaint(covariant _EditorFocusPainter old) =>
      old.band != band || old.paper != paper || old.scroll != scroll;
}

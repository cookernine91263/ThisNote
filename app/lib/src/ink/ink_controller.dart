import 'package:flutter/material.dart';

import 'ink_models.dart';

/// 一篇笔记上的墨迹层：笔、颜色、撤销重做都在这里。
class InkController extends ChangeNotifier {
  InkController({List<InkStroke> strokes = const [], this.onChanged})
    : _strokes = List.of(strokes);

  /// 用户真正改了墨迹时回调（撤销、擦除都算），用来触发保存。
  final VoidCallback? onChanged;

  final List<InkStroke> _strokes;
  final List<List<InkStroke>> _undo = [];
  final List<List<InkStroke>> _redo = [];
  static const int _historyLimit = 80;

  InkTool tool = InkTool.pen;
  InkBrush _lastBrush = InkBrush.pen;
  int color = 0xFF211E19;
  double size = 3.6;

  InkBrush get brush => switch (tool) {
    InkTool.pen => InkBrush.pen,
    InkTool.pencil => InkBrush.pencil,
    InkTool.marker => InkBrush.marker,
    _ => _lastBrush,
  };

  void selectTool(InkTool value) {
    if (tool == value) return;
    if (value == InkTool.pen ||
        value == InkTool.pencil ||
        value == InkTool.marker) {
      _lastBrush = brush;
    }
    tool = value;
    notifyListeners();
  }

  void setSize(double value) {
    if (size == value) return;
    size = value;
    notifyListeners();
  }

  void selectColor(int value) {
    color = value;
    if (tool == InkTool.hand || tool == InkTool.eraser) {
      tool = switch (_lastBrush) {
        InkBrush.pen => InkTool.pen,
        InkBrush.pencil => InkTool.pencil,
        InkBrush.marker => InkTool.marker,
      };
    }
    notifyListeners();
  }

  List<InkStroke> get strokes => _strokes;
  bool get isEmpty => _strokes.isEmpty;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void addStroke(InkStroke stroke) {
    if (stroke.points.isEmpty) return;
    _pushHistory();
    _strokes.add(stroke);
    _changed();
  }

  void clear() {
    if (_strokes.isEmpty) return;
    _pushHistory();
    _strokes.clear();
    _changed();
  }

  List<InkStroke>? _eraseBefore;

  void beginErase() => _eraseBefore = List.of(_strokes);

  /// 用一次擦除手势后的结果替换第 [index] 笔：0 段就是整笔擦掉。
  void replaceStrokeAt(int index, List<List<InkPoint>> segments) {
    if (index < 0 || index >= _strokes.length) return;
    final source = _strokes[index];
    if (segments.length == 1 && segments.first.length == source.points.length) {
      return;
    }
    _strokes.removeAt(index);
    for (var i = segments.length - 1; i >= 0; i--) {
      final points = segments[i];
      if (points.isEmpty) continue;
      _strokes.insert(
        index,
        InkStroke(
          anchor: source.anchor,
          points: points,
          color: source.color,
          brush: source.brush,
          frame: source.frame,
        ),
      );
    }
    notifyListeners();
  }

  void commitErase() {
    final before = _eraseBefore;
    _eraseBefore = null;
    if (before == null) return;
    if (before.length == _strokes.length) {
      var same = true;
      for (var i = 0; i < before.length; i++) {
        if (!identical(before[i], _strokes[i])) {
          same = false;
          break;
        }
      }
      if (same) return;
    }
    _undo.add(before);
    if (_undo.length > _historyLimit) _undo.removeAt(0);
    _redo.clear();
    onChanged?.call();
  }

  /// 旧版存档只有字符锚点，没有 freeze 过的版面坐标。编辑器第一次排版
  /// 完成后把它补上：从这一刻起墨迹就钉在纸面上了，正文再改也不会推它。
  bool freezeFrames(InkFrame? Function(int anchor) frameAt) {
    var changed = false;
    for (final stroke in _strokes) {
      if (stroke.frame != null) continue;
      final frame = frameAt(stroke.anchor);
      if (frame == null) continue;
      stroke.frame = frame;
      changed = true;
    }
    if (changed) _changed();
    return changed;
  }

  /// 文档增删文字后，把落点往后（或往前）挪，导出长图时继续贴着原来的字。
  /// 编辑器里的位置由冻结的版面坐标决定，所以这里不触发重绘——正在写的
  /// 长文不会因为正文变化把整层墨迹重画一遍。
  void shiftAnchors(int index, int removed, int inserted) {
    if (removed == 0 && inserted == 0) return;
    final delta = inserted - removed;
    final seen = <InkStroke>{};
    void shift(InkStroke stroke) {
      if (!seen.add(stroke)) return;
      if (stroke.anchor >= index + removed) {
        if (delta != 0) stroke.anchor += delta;
      } else if (stroke.anchor >= index) {
        stroke.anchor = index;
      }
    }

    for (final stroke in _strokes) {
      shift(stroke);
    }
    for (final entry in _undo) {
      for (final stroke in entry) {
        shift(stroke);
      }
    }
    for (final entry in _redo) {
      for (final stroke in entry) {
        shift(stroke);
      }
    }
  }

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(List.of(_strokes));
    _strokes
      ..clear()
      ..addAll(_undo.removeLast());
    _changed();
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(List.of(_strokes));
    _strokes
      ..clear()
      ..addAll(_redo.removeLast());
    _changed();
  }

  void _pushHistory() {
    _undo.add(List.of(_strokes));
    if (_undo.length > _historyLimit) _undo.removeAt(0);
    _redo.clear();
  }

  void _changed() {
    notifyListeners();
    onChanged?.call();
  }
}

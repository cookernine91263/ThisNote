import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/board_models.dart';
import '../../data/models.dart';

enum BoardTool { select, link, draw, erase }

/// 白板上的浮层（工具条、缩放条、小地图）共用的纸面。
BoxDecoration boardFloatingBar(AppPalette c, double radius) {
  return BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color.lerp(c.surface, Colors.white, c.isDark ? 0.09 : 0.47)!,
        c.surface,
        Color.lerp(c.surface, c.surfaceAlt, 0.55)!,
      ],
      stops: const [0, 0.48, 1],
    ),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: Color.lerp(c.lineStrong, Colors.white, c.isDark ? 0.13 : 0.24)!,
    ),
    boxShadow: [
      BoxShadow(
        color: c.shadow.withValues(alpha: c.isDark ? 0.60 : 0.20),
        blurRadius: 20,
        offset: const Offset(5, 10),
      ),
      BoxShadow(
        color: c.shadow.withValues(alpha: c.isDark ? 0.53 : 0.14),
        blurRadius: 3,
        offset: const Offset(1, 2),
      ),
    ],
  );
}

/// 白板顶栏：「全部」与用户自己建的「区」。
class BoardZonesBar extends StatelessWidget {
  const BoardZonesBar({
    super.key,
    required this.boards,
    required this.activeId,
    required this.onSelect,
    required this.onCreate,
    required this.onMore,
    this.counts = const {},
    this.trailing,
  });

  final List<Board> boards;
  final String activeId;
  final ValueChanged<String> onSelect;
  final VoidCallback onCreate;

  /// 当前区不是「全部」时才有：改名、换底色、删除。
  final VoidCallback? onMore;

  /// 当前区里的操作入口（添加文章）。
  final Widget? trailing;

  /// 每个白板上的文章数。
  final Map<String, int> counts;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final isAll = activeId == Board.allId;
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: c.paper.withValues(alpha: 0.92),
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.layoutGrid, size: 16, color: c.accent),
          const SizedBox(width: 8),
          Text(
            _t('白板'),
            style: TextStyle(
              fontFamily: I18n.isEn ? AppTypography.ui : 'WenKai',
              fontSize: 14,
              letterSpacing: 0.6,
              color: c.ink,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  for (final board in boards)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _ZoneChip(
                        label: board.isAll ? _t('全部') : board.name,
                        count: counts[board.id],
                        active: board.id == activeId,
                        onTap: () => onSelect(board.id),
                      ),
                    ),
                  _ZoneChip(
                    label: _t('新区'),
                    icon: LucideIcons.plus,
                    active: false,
                    dashed: true,
                    onTap: onCreate,
                  ),
                ],
              ),
            ),
          ),
          if (!isAll && trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
          if (onMore != null)
            SoftIconButton(
              icon: LucideIcons.ellipsis,
              tooltip: isAll ? _t('白板菜单') : _t('管理这个区'),
              onPressed: onMore,
            ),
        ],
      ),
    );
  }
}

class _ZoneChip extends StatelessWidget {
  const _ZoneChip({
    required this.label,
    required this.active,
    required this.onTap,
    this.count,
    this.icon,
    this.dashed = false,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;
  final int? count;
  final IconData? icon;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return HoverBuilder(
      builder: (context, hovered, t) {
        final bg = active
            ? c.accentSoft
            : Color.lerp(Colors.transparent, c.surfaceAlt, t)!;
        return GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: Motion.fast,
            curve: Motion.enter,
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: active
                    ? c.accent.withValues(alpha: 0.32)
                    : dashed
                    ? c.lineStrong
                    : hovered
                    ? c.line
                    : Colors.transparent,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 13, color: c.inkMuted),
                  const SizedBox(width: 5),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: AppTypography.ui,
                    fontSize: 12.5,
                    fontWeight: active ? FontWeight.w500 : FontWeight.w400,
                    color: active
                        ? c.accent
                        : dashed
                        ? c.inkMuted
                        : c.inkSoft,
                  ),
                ),
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    '$count',
                    style: TextStyle(
                      fontFamily: AppTypography.ui,
                      fontSize: 10.5,
                      color: active ? c.accent : c.inkMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 底部工具条：选择 / 连线 / 画笔 / 橡皮 / 撤销 / 重做。
class BoardToolbar extends StatelessWidget {
  const BoardToolbar({
    super.key,
    required this.tool,
    required this.onTool,
    required this.onUndo,
    required this.canUndo,
    required this.onRedo,
    required this.canRedo,
    required this.brushColor,
    required this.onBrushColor,
    required this.brushWidth,
    required this.onBrushWidth,
    this.colors = const [],
  });

  final BoardTool tool;
  final ValueChanged<BoardTool> onTool;
  final VoidCallback onUndo;
  final bool canUndo;
  final VoidCallback onRedo;
  final bool canRedo;
  final Color brushColor;
  final ValueChanged<Color> onBrushColor;
  final double brushWidth;
  final ValueChanged<double> onBrushWidth;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSize(
          duration: Motion.base,
          curve: Motion.spring,
          child: tool == BoardTool.draw
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _BrushBar(
                    colors: colors.isEmpty ? [c.ink, c.accent] : colors,
                    color: brushColor,
                    onColor: onBrushColor,
                    width: brushWidth,
                    onWidth: onBrushWidth,
                  ),
                )
              : const SizedBox.shrink(),
        ),
        Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: boardFloatingBar(c, 23),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ToolButton(
                icon: LucideIcons.mousePointer2,
                tooltip: _t('选择与移动 (V)'),
                active: tool == BoardTool.select,
                onTap: () => onTool(BoardTool.select),
              ),
              _ToolButton(
                icon: LucideIcons.gitBranch,
                tooltip: _t('连线：从一张卡片拖到另一张 (L)'),
                active: tool == BoardTool.link,
                onTap: () => onTool(BoardTool.link),
              ),
              _ToolButton(
                icon: LucideIcons.pencil,
                tooltip: _t('涂鸦 (P)'),
                active: tool == BoardTool.draw,
                onTap: () => onTool(BoardTool.draw),
              ),
              _ToolButton(
                icon: LucideIcons.eraser,
                tooltip: _t('橡皮：擦掉笔迹和连线 (E)'),
                active: tool == BoardTool.erase,
                onTap: () => onTool(BoardTool.erase),
              ),
              Container(
                width: 1,
                height: 20,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                color: c.line,
              ),
              _ToolButton(
                icon: LucideIcons.undo2,
                tooltip: _t('撤销'),
                active: false,
                enabled: canUndo,
                onTap: onUndo,
              ),
              _ToolButton(
                icon: LucideIcons.redo2,
                tooltip: _t('重做'),
                active: false,
                enabled: canRedo,
                onTap: onRedo,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.tooltip,
    required this.active,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Tooltip(
      message: tooltip,
      child: HoverBuilder(
        builder: (context, hovered, t) {
          final bg = active
              ? c.accentSoft
              : Color.lerp(Colors.transparent, c.surfaceAlt, t)!;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? onTap : null,
            child: AnimatedContainer(
              duration: Motion.fast,
              curve: Motion.enter,
              width: 38,
              height: 34,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(17),
              ),
              child: Icon(
                icon,
                size: 16,
                color: !enabled
                    ? c.inkMuted.withValues(alpha: 0.4)
                    : active
                    ? c.accent
                    : hovered
                    ? c.ink
                    : c.inkSoft,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BrushBar extends StatelessWidget {
  const _BrushBar({
    required this.colors,
    required this.color,
    required this.onColor,
    required this.width,
    required this.onWidth,
  });

  final List<Color> colors;
  final Color color;
  final ValueChanged<Color> onColor;
  final double width;
  final ValueChanged<double> onWidth;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: boardFloatingBar(c, 21),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final item in colors)
            GestureDetector(
              onTap: () => onColor(item),
              child: AnimatedContainer(
                duration: Motion.fast,
                curve: Motion.enter,
                width: 22,
                height: 22,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: item,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: item == color ? c.ink : c.line,
                    width: item == color ? 2 : 1,
                  ),
                ),
              ),
            ),
          Container(
            width: 1,
            height: 18,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            color: c.line,
          ),
          for (final w in const [2.0, 4.0, 8.0])
            GestureDetector(
              onTap: () => onWidth(w),
              child: SizedBox(
                width: 26,
                height: 30,
                child: Center(
                  child: AnimatedContainer(
                    duration: Motion.fast,
                    width: w + 6,
                    height: w + 6,
                    decoration: BoxDecoration(
                      color: width == w ? c.accent : c.inkMuted,
                      shape: BoxShape.circle,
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

/// 缩放控制：缩小、当前比例、放大、适应屏幕。
class BoardZoomBar extends StatelessWidget {
  const BoardZoomBar({
    super.key,
    required this.scale,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onFit,
    this.onReset,
    this.onMinimap,
    this.minimapActive = false,
  });

  final double scale;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onFit;
  final VoidCallback? onReset;

  /// 小地图开关；手机上不显示这个入口。
  final VoidCallback? onMinimap;
  final bool minimapActive;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: boardFloatingBar(c, 18),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SoftIconButton(
            icon: LucideIcons.minus,
            tooltip: _t('缩小'),
            size: 28,
            iconSize: 14,
            onPressed: onZoomOut,
          ),
          GestureDetector(
            onTap: onReset,
            child: SizedBox(
              width: 46,
              child: Text(
                '${(scale * 100).round()}%',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppTypography.ui,
                  fontSize: 11.5,
                  color: c.inkSoft,
                ),
              ),
            ),
          ),
          SoftIconButton(
            icon: LucideIcons.plus,
            tooltip: _t('放大'),
            size: 28,
            iconSize: 14,
            onPressed: onZoomIn,
          ),
          Container(
            width: 1,
            height: 16,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            color: c.line,
          ),
          SoftIconButton(
            icon: LucideIcons.scan,
            tooltip: _t('适应屏幕'),
            size: 28,
            iconSize: 14,
            onPressed: onFit,
          ),
          if (onMinimap != null) ...[
            Container(
              width: 1,
              height: 16,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              color: c.line,
            ),
            SoftIconButton(
              icon: LucideIcons.map,
              tooltip: _t('小地图'),
              size: 28,
              iconSize: 14,
              active: minimapActive,
              onPressed: onMinimap,
            ),
          ],
        ],
      ),
    );
  }
}

/// 右侧（手机上在底部）的文章库：勾选加入，或者直接把条目拖到白板上。
class BoardLibraryPanel extends StatelessWidget {
  const BoardLibraryPanel({
    super.key,
    required this.notes,
    required this.selected,
    required this.query,
    required this.onQuery,
    required this.onToggle,
    required this.onToggleAll,
    required this.onAdd,
    required this.onClose,
    this.horizontal = false,
  });

  final List<NoteMeta> notes;
  final Set<String> selected;
  final String query;
  final ValueChanged<String> onQuery;
  final ValueChanged<String> onToggle;
  final VoidCallback onToggleAll;
  final VoidCallback onAdd;
  final VoidCallback onClose;

  /// 手机上横着排在底部。
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final allSelected = notes.isNotEmpty && selected.length >= notes.length;
    final list = ListView.builder(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
      itemCount: notes.length,
      itemBuilder: (context, index) {
        final note = notes[index];
        return _LibraryTile(
          note: note,
          selected: selected.contains(note.id),
          onToggle: () => onToggle(note.id),
        );
      },
    );
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(
          left: horizontal ? BorderSide.none : BorderSide(color: c.line),
          top: horizontal ? BorderSide(color: c.line) : BorderSide.none,
        ),
        boxShadow: [
          BoxShadow(
            color: c.shadow.withValues(alpha: c.isDark ? 0.4 : 0.08),
            blurRadius: 30,
            offset: Offset(horizontal ? 0 : -8, horizontal ? -8 : 0),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
            child: Row(
              children: [
                Icon(LucideIcons.library, size: 15, color: c.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _t('加入文章'),
                    style: TextStyle(
                      fontFamily: AppTypography.ui,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: c.ink,
                    ),
                  ),
                ),
                SoftIconButton(
                  icon: LucideIcons.x,
                  tooltip: _t('关闭'),
                  onPressed: onClose,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: c.surfaceAlt,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(LucideIcons.search, size: 14, color: c.inkMuted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      onChanged: onQuery,
                      style: TextStyle(
                        fontFamily: AppTypography.ui,
                        fontSize: 13,
                        color: c.ink,
                      ),
                      decoration: InputDecoration(
                        hintText: _t('搜索文章'),
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                        hintStyle: TextStyle(
                          fontFamily: AppTypography.ui,
                          fontSize: 13,
                          color: c.inkMuted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 12, 4),
            child: Row(
              children: [
                GestureDetector(
                  onTap: onToggleAll,
                  child: Text(
                    allSelected ? _t('取消全选') : _t('全选'),
                    style: TextStyle(
                      fontFamily: AppTypography.ui,
                      fontSize: 11.5,
                      color: c.accent,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  I18n.count(notes.length, '篇可选', 'note', 'notes'),
                  style: TextStyle(
                    fontFamily: AppTypography.ui,
                    fontSize: 11,
                    color: c.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: notes.isEmpty
                ? Center(
                    child: Text(
                      _t('没有可加入的文章了'),
                      style: TextStyle(
                        fontFamily: AppTypography.ui,
                        fontSize: 12,
                        color: c.inkMuted,
                      ),
                    ),
                  )
                : list,
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              12,
              8,
              12,
              12 + MediaQuery.paddingOf(context).bottom,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _t('也可以把条目拖到白板上'),
                    style: TextStyle(
                      fontFamily: AppTypography.ui,
                      fontSize: 10.5,
                      color: c.inkMuted,
                    ),
                  ),
                ),
                SoftButton(
                  label: selected.isEmpty
                      ? _t('加入')
                      : _t('加入 {n} 篇', {'n': selected.length}),
                  icon: LucideIcons.plus,
                  primary: true,
                  dense: true,
                  onPressed: selected.isEmpty ? null : onAdd,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LibraryTile extends StatelessWidget {
  const _LibraryTile({
    required this.note,
    required this.selected,
    required this.onToggle,
  });

  final NoteMeta note;
  final bool selected;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final title = note.title.trim().isEmpty ? _t('无题') : note.title.trim();
    final tile = HoverBuilder(
      builder: (context, hovered, t) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onToggle,
          child: AnimatedContainer(
            duration: Motion.fast,
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
            decoration: BoxDecoration(
              color: selected
                  ? c.accentSoft
                  : Color.lerp(Colors.transparent, c.surfaceAlt, t)!,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected ? c.accent.withValues(alpha: 0.3) : c.line,
              ),
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: Motion.fast,
                  curve: Motion.enter,
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: selected ? c.accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: selected ? c.accent : c.lineStrong,
                    ),
                  ),
                  child: selected
                      ? Icon(LucideIcons.check, size: 11, color: c.onAccent)
                      : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTypography.ui,
                          fontSize: 13,
                          color: c.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        note.excerpt,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTypography.ui,
                          fontSize: 11,
                          color: c.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(LucideIcons.gripVertical, size: 14, color: c.inkMuted),
              ],
            ),
          ),
        );
      },
    );
    return Draggable<NoteMeta>(
      data: note,
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          width: 190,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.accent.withValues(alpha: 0.4)),
            boxShadow: [
              BoxShadow(
                color: c.shadow.withValues(alpha: 0.22),
                blurRadius: 30,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTypography.ui,
              fontSize: 13,
              color: c.ink,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.3, child: tile),
      child: tile,
    );
  }
}

/// 新建 / 改名时用的小对话框。
Future<String?> showBoardNameDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  String? hint,
  String? confirmLabel,
}) {
  final controller = TextEditingController(text: initial);
  final c = AppPalette.of(context);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: c.surface,
      title: Text(
        title,
        style: TextStyle(
          fontFamily: AppTypography.ui,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: c.ink,
        ),
      ),
      content: TextField(
        controller: controller,
        autofocus: true,
        style: TextStyle(
          fontFamily: AppTypography.ui,
          fontSize: 14,
          color: c.ink,
        ),
        decoration: InputDecoration(
          hintText: hint,
          filled: true,
          fillColor: c.surfaceAlt,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: c.accent.withValues(alpha: 0.5)),
          ),
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(_t('取消'), style: TextStyle(color: c.inkMuted)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: c.ink,
            foregroundColor: c.paper,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
          ),
          onPressed: () => Navigator.of(context).pop(controller.text.trim()),
          child: Text(confirmLabel ?? _t('确定')),
        ),
      ],
    ),
  );
}

const Map<String, String> _en = <String, String>{
  '白板': 'Board',
  '新区': 'New zone',
  '管理这个区': 'Manage this zone',
  '白板菜单': 'Board menu',
  '选择与移动 (V)': 'Select and move (V)',
  '连线：从一张卡片拖到另一张 (L)': 'Connect cards (L)',
  '涂鸦 (P)': 'Draw (P)',
  '橡皮：擦掉笔迹和连线 (E)': 'Eraser (E)',
  '撤销': 'Undo',
  '重做': 'Redo',
  '小地图': 'Minimap',
  '缩小': 'Zoom out',
  '放大': 'Zoom in',
  '适应屏幕': 'Fit to screen',
  '加入文章': 'Add notes',
  '搜索文章': 'Search notes',
  '全选': 'Select all',
  '取消全选': 'Clear selection',
  '没有可加入的文章了': 'Nothing left to add',
  '也可以把条目拖到白板上': 'Or drag an item onto the board',
  '加入': 'Add',
  '加入 {n} 篇': 'Add {n}',
};

String _t(String zh, [Map<String, Object?>? args]) => tr(zh, args, _en);

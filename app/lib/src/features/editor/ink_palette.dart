import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../ink/ink_controller.dart';
import '../../ink/ink_models.dart';

const Map<String, String> _en = <String, String>{
  '拖动页面': 'Pan the page',
  '钢笔：快细慢粗': 'Pen: slower is thicker',
  '铅笔：带一点纸面颗粒': 'Pencil: a little paper grain',
  '马克笔：半透明，不盖住字': 'Marker: translucent over text',
  '橡皮：擦掉笔画的一部分': 'Eraser: erase part of a stroke',
  '撤销': 'Undo',
  '重做': 'Redo',
  '清空': 'Clear',
  '完成': 'Done',
};

String _t(String zh) => tr(zh, null, _en);

class InkPalette extends StatelessWidget {
  const InkPalette({required this.ink, required this.onDone, super.key});

  final InkController ink;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 660;
    return AnimatedBuilder(
      animation: ink,
      builder: (context, _) {
        final colors = <Color>[c.ink, c.accent, c.gold, c.sage, c.blue];
        final tools = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Tool(
              icon: LucideIcons.hand,
              tooltip: _t('拖动页面'),
              active: ink.tool == InkTool.hand,
              onTap: () => ink.selectTool(InkTool.hand),
            ),
            _Tool(
              icon: LucideIcons.penTool,
              tooltip: _t('钢笔：快细慢粗'),
              active: ink.tool == InkTool.pen,
              onTap: () => ink.selectTool(InkTool.pen),
            ),
            _Tool(
              icon: LucideIcons.pencil,
              tooltip: _t('铅笔：带一点纸面颗粒'),
              active: ink.tool == InkTool.pencil,
              onTap: () => ink.selectTool(InkTool.pencil),
            ),
            _Tool(
              icon: LucideIcons.highlighter,
              tooltip: _t('马克笔：半透明，不盖住字'),
              active: ink.tool == InkTool.marker,
              onTap: () => ink.selectTool(InkTool.marker),
            ),
            _Tool(
              icon: LucideIcons.eraser,
              tooltip: _t('橡皮：擦掉笔画的一部分'),
              active: ink.tool == InkTool.eraser,
              onTap: () => ink.selectTool(InkTool.eraser),
            ),
          ],
        );
        final swatches = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final color in colors)
              GestureDetector(
                onTap: () => ink.selectColor(color.toARGB32()),
                child: AnimatedContainer(
                  duration: Motion.fast,
                  curve: Motion.enter,
                  width: 22,
                  height: 22,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: color.toARGB32() == ink.color ? c.ink : c.line,
                      width: color.toARGB32() == ink.color ? 2 : 1,
                    ),
                  ),
                ),
              ),
          ],
        );
        final sizes = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final value in const [2.0, 3.6, 6.5, 11.0])
              GestureDetector(
                onTap: () => ink.setSize(value),
                child: SizedBox(
                  width: 26,
                  height: 30,
                  child: Center(
                    child: AnimatedContainer(
                      duration: Motion.fast,
                      width: value + 5,
                      height: value + 5,
                      decoration: BoxDecoration(
                        color: ink.size == value ? c.accent : c.inkMuted,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
        final actions = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SoftIconButton(
              icon: LucideIcons.undo2,
              tooltip: _t('撤销'),
              size: 30,
              iconSize: 15,
              onPressed: ink.canUndo ? ink.undo : null,
            ),
            SoftIconButton(
              icon: LucideIcons.redo2,
              tooltip: _t('重做'),
              size: 30,
              iconSize: 15,
              onPressed: ink.canRedo ? ink.redo : null,
            ),
            SoftIconButton(
              icon: LucideIcons.trash2,
              tooltip: _t('清空'),
              size: 30,
              iconSize: 15,
              onPressed: ink.isEmpty ? null : ink.clear,
            ),
          ],
        );
        final done = SoftButton(
          label: _t('完成'),
          icon: LucideIcons.check,
          dense: true,
          primary: true,
          onPressed: onDone,
        );
        final content = narrow
            ? Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 6,
                children: [tools, swatches, sizes, actions, done],
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  tools,
                  const SizedBox(width: 14),
                  swatches,
                  const SizedBox(width: 14),
                  sizes,
                  const SizedBox(width: 10),
                  actions,
                  const SizedBox(width: 8),
                  done,
                ],
              );
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.line),
            boxShadow: [
              BoxShadow(
                color: c.shadow.withValues(alpha: c.isDark ? 0.36 : 0.10),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: content,
        );
      },
    );
  }
}

class _Tool extends StatelessWidget {
  const _Tool({
    required this.icon,
    required this.tooltip,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;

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
            onTap: onTap,
            child: AnimatedContainer(
              duration: Motion.fast,
              curve: Motion.enter,
              width: 36,
              height: 32,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(
                icon,
                size: 16,
                color: active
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

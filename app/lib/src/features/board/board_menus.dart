import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/action_sheet.dart';
import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/board_models.dart';
import '../../data/models.dart';
import 'board_tints.dart';

/// 卡片菜单返回的动作。'tint' 需要再开一次纸色选择。
enum BoardCardAction { open, bringFront, sendBack, tint, remove }

/// 白板 / 区的管理菜单返回的动作。
enum BoardMenuAction { rename, background, arrange, export, delete, help }

/// 卡片的就地菜单：桌面锚定在指针处，手机从底部升起。
Future<BoardCardAction?> showBoardCardMenu(
  BuildContext context, {
  required NoteMeta note,
  required Offset position,
  required bool mobile,
  required bool canRemove,
}) async {
  final c = AppPalette.of(context);
  final title = note.title.trim().isEmpty ? _t('无题') : note.title.trim();
  final actions = <(BoardCardAction, IconData, String)>[
    (BoardCardAction.open, LucideIcons.arrowUpRight, _t('打开')),
    (BoardCardAction.bringFront, LucideIcons.arrowUpToLine, _t('移到最上层')),
    (BoardCardAction.sendBack, LucideIcons.arrowDownToLine, _t('移到最下层')),
    (BoardCardAction.tint, LucideIcons.palette, _t('换纸色…')),
    if (canRemove) (BoardCardAction.remove, LucideIcons.minus, _t('移出白板')),
  ];

  if (mobile) {
    return showActionSheet<BoardCardAction>(
      context,
      builder: (context) => _SheetBody(
        title: title,
        subtitle: _t('长按打开的卡片菜单'),
        children: [
          for (final (action, icon, label) in actions)
            _MenuRow(
              icon: icon,
              label: label,
              danger: action == BoardCardAction.remove,
              onTap: () => Navigator.of(context).pop(action),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
  if (overlay == null) return null;
  final result = await showMenu<BoardCardAction>(
    context: context,
    color: c.surface,
    position: RelativeRect.fromRect(
      Rect.fromLTWH(position.dx, position.dy, 0, 0),
      Offset.zero & overlay.size,
    ),
    items: [
      for (final (action, icon, label) in actions)
        PopupMenuItem<BoardCardAction>(
          value: action,
          height: 38,
          child: Row(
            children: [
              Icon(
                icon,
                size: 15,
                color: action == BoardCardAction.remove ? c.danger : c.inkSoft,
              ),
              const SizedBox(width: 10),
              Text(
                label,
                style: TextStyle(
                  fontFamily: AppTypography.ui,
                  fontSize: 12.5,
                  color: action == BoardCardAction.remove ? c.danger : c.ink,
                ),
              ),
            ],
          ),
        ),
    ],
  );
  return result;
}

/// 纸色选择。桌面是一张小纸卡，手机是底部面板。
Future<String?> showBoardTintPicker(
  BuildContext context, {
  required String current,
  required bool mobile,
}) {
  final c = AppPalette.of(context);
  if (mobile) {
    return showActionSheet<String>(
      context,
      builder: (context) => _SheetBody(
        title: _t('换一张纸'),
        subtitle: _t('只是纸的颜色，字还是墨色'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final tint in boardTints)
                  _TintSwatch(
                    tint: tint,
                    active: tint.id == current,
                    onTap: () => Navigator.of(context).pop(tint.id),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  return showDialog<String>(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: Container(
        width: 344,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(Radii.lg),
          border: Border.all(color: c.line),
          boxShadow: [
            BoxShadow(
              color: c.shadow.withValues(alpha: c.isDark ? 0.5 : 0.18),
              blurRadius: 32,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _t('换一张纸'),
              style: TextStyle(
                fontFamily: I18n.isEn ? AppTypography.ui : 'WenKai',
                fontSize: 19,
                color: c.ink,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              _t('只是纸的颜色，字还是墨色'),
              style: TextStyle(
                fontFamily: AppTypography.ui,
                fontSize: 10.5,
                color: c.inkMuted,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final tint in boardTints)
                  _TintSwatch(
                    tint: tint,
                    active: tint.id == current,
                    onTap: () => Navigator.of(context).pop(tint.id),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// 区的管理菜单。「全部」白板也有：整理、导出、看手势。
Future<BoardMenuAction?> showBoardManageSheet(
  BuildContext context, {
  required Board board,
}) {
  final isAll = board.isAll;
  final items = <(BoardMenuAction, IconData, String, String?)>[
    if (!isAll) (BoardMenuAction.rename, LucideIcons.pencil, _t('改名'), null),
    if (!isAll)
      (BoardMenuAction.background, LucideIcons.palette, _t('换底色'), null),
    (
      BoardMenuAction.arrange,
      LucideIcons.layoutGrid,
      _t('整理排布'),
      _t('把卡片按阅读顺序摆回整齐的网格'),
    ),
    (
      BoardMenuAction.export,
      LucideIcons.imageDown,
      _t('导出图片'),
      _t('把整块白板排成一张 PNG'),
    ),
    (BoardMenuAction.help, LucideIcons.hand, _t('手势与快捷键'), null),
    if (!isAll) (BoardMenuAction.delete, LucideIcons.trash2, _t('删除这个区'), null),
  ];
  return showActionSheet<BoardMenuAction>(
    context,
    builder: (context) => _SheetBody(
      title: isAll ? _t('白板') : board.name,
      subtitle: isAll ? _t('全部文章的白板') : _t('这个区'),
      children: [
        for (final (action, icon, label, hint) in items)
          _MenuRow(
            icon: icon,
            label: label,
            hint: hint,
            danger: action == BoardMenuAction.delete,
            onTap: () => Navigator.of(context).pop(action),
          ),
        const SizedBox(height: 8),
      ],
    ),
  );
}

/// 手势与快捷键，和底部工具条的提示保持一致。
Future<void> showBoardHelpSheet(BuildContext context) async {
  await showActionSheet<void>(
    context,
    builder: (context) => _SheetBody(
      title: _t('手势与快捷键'),
      subtitle: _t('画布上的动作都有对应的按钮'),
      children: [
        _HelpGroup(
          title: _t('手势'),
          keyboard: false,
          rows: [
            (_t('拖动空白处'), _t('平移画布')),
            (_t('滚轮 / 双指'), _t('缩放，卡片靠近另一张会吸附')),
            (_t('按住 Alt 拖动'), _t('暂时关闭吸附')),
            (_t('右键 / 长按卡片'), _t('置顶、换纸色、移出白板')),
          ],
        ),
        _HelpGroup(
          title: _t('快捷键'),
          keyboard: true,
          rows: [
            ('V / L / P / E', _t('选择 / 连线 / 画笔 / 橡皮')),
            ('$_mod Z', _t('撤销')),
            ('$_mod ⇧Z', _t('重做')),
            ('Delete', _t('删除选中的连线')),
            ('+ / - / 0', _t('放大 / 缩小 / 适应屏幕')),
            ('Esc', _t('关闭展区或面板')),
          ],
        ),
        const SizedBox(height: 10),
      ],
    ),
  );
}

String get _mod => 'Ctrl/⌘';

class _SheetBody extends StatelessWidget {
  const _SheetBody({
    required this.title,
    required this.children,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: I18n.isEn ? AppTypography.ui : 'WenKai',
                  fontSize: 19,
                  color: c.ink,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontFamily: AppTypography.ui,
                    fontSize: 10.5,
                    color: c.inkMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ],
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.hint,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final String? hint;
  final bool danger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return HoverBuilder(
      builder: (context, hovered, t) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: Motion.fast,
          curve: Motion.enter,
          margin: const EdgeInsets.only(bottom: 2),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: Color.lerp(Colors.transparent, c.surfaceAlt, t),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(icon, size: 16, color: danger ? c.danger : c.inkSoft),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontFamily: AppTypography.ui,
                        fontSize: 13,
                        color: danger ? c.danger : c.ink,
                      ),
                    ),
                    if (hint != null) ...[
                      const SizedBox(height: 1),
                      Text(
                        hint!,
                        style: TextStyle(
                          fontFamily: AppTypography.ui,
                          fontSize: 10,
                          color: c.inkMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TintSwatch extends StatelessWidget {
  const _TintSwatch({
    required this.tint,
    required this.active,
    required this.onTap,
  });

  final BoardTint tint;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: Motion.fast,
            curve: Motion.enter,
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: tint.color,
              shape: BoxShape.circle,
              border: Border.all(
                color: active ? c.accent : c.lineStrong,
                width: active ? 2 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: c.shadow.withValues(alpha: 0.10),
                  blurRadius: 5,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: active
                ? Icon(LucideIcons.check, size: 14, color: c.ink)
                : null,
          ),
          const SizedBox(height: 5),
          Text(
            boardTintLabel(tint.id),
            style: TextStyle(
              fontFamily: AppTypography.ui,
              fontSize: 9.5,
              color: active ? c.ink : c.inkMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _HelpGroup extends StatelessWidget {
  const _HelpGroup({
    required this.title,
    required this.rows,
    this.keyboard = false,
  });

  final String title;
  final List<(String, String)> rows;
  final bool keyboard;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionLabel(title),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 132,
                    child: keyboard
                        ? Kbd(row.$1)
                        : Text(
                            row.$1,
                            style: TextStyle(
                              fontFamily: AppTypography.ui,
                              fontSize: 11,
                              color: c.ink,
                            ),
                          ),
                  ),
                  Expanded(
                    child: Text(
                      row.$2,
                      style: TextStyle(
                        fontFamily: AppTypography.ui,
                        fontSize: 11.5,
                        color: c.inkSoft,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

const Map<String, String> _en = <String, String>{
  '无题': 'Untitled',
  '打开': 'Open',
  '移到最上层': 'Bring to front',
  '移到最下层': 'Send to back',
  '换纸色…': 'Paper colour…',
  '换纸色': 'Paper colour',
  '换一张纸': 'Change the paper',
  '只是纸的颜色，字还是墨色': 'Only the paper changes — the ink stays ink',
  '移出白板': 'Remove from board',
  '长按打开的卡片菜单': 'Opened with a long press',
  '改名': 'Rename',
  '换底色': 'Background',
  '整理排布': 'Tidy up',
  '把卡片按阅读顺序摆回整齐的网格': 'Line the cards up in reading order',
  '导出图片': 'Export image',
  '把整块白板排成一张 PNG': 'Lay the whole board out as one PNG',
  '手势与快捷键': 'Gestures & shortcuts',
  '白板': 'Board',
  '全部文章的白板': 'Every note on one board',
  '这个区': 'This zone',
  '删除这个区': 'Delete this zone',
  '画布上的动作都有对应的按钮': 'Every gesture has a button too',
  '手势': 'Gestures',
  '拖动空白处': 'Drag empty space',
  '平移画布': 'Pan the canvas',
  '滚轮 / 双指': 'Wheel / two fingers',
  '缩放，卡片靠近另一张会吸附': 'Zoom; cards snap when near another',
  '按住 Alt 拖动': 'Hold Alt while dragging',
  '暂时关闭吸附': 'Turn snapping off for this drag',
  '右键 / 长按卡片': 'Right-click / long-press a card',
  '置顶、换纸色、移出白板': 'Front, paper colour, remove',
  '快捷键': 'Shortcuts',
  '选择 / 连线 / 画笔 / 橡皮': 'Select / link / draw / erase',
  '撤销 / 重做': 'Undo / redo',
  '撤销': 'Undo',
  '重做': 'Redo',
  '删除选中的连线': 'Delete the selected link',
  '放大 / 缩小 / 适应屏幕': 'Zoom in / out / fit',
  '关闭展区或面板': 'Close the preview or panel',
};

String _t(String zh, [Map<String, Object?>? args]) => tr(zh, args, _en);

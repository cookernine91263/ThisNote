import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/action_sheet.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/icons.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../export_sheet.dart';
import '../tag_editor.dart';
import '../ai_chat/ai_chat_panel.dart';
import '../../services/exporter.dart';
import 'backlinks_panel.dart';
import 'code_block.dart';
import 'editor_tabs.dart';
import 'editor_toolbar.dart';
import 'find_bar.dart';
import 'huazi.dart';
import 'image_embed.dart';
import 'ink_overlay.dart';
import 'ink_palette.dart';
import 'note_link_picker.dart';
import 'outline_panel.dart';
import 'paragraph_focus.dart';
import 'quill_theme.dart';
import 'style_check_panel.dart';
import 'table_embed.dart';
import 'typewriter.dart';
import 'version_diff_dialog.dart';

/// 文案以中文为源，英文放在 [_en] 里。
const Map<String, String> _en = <String, String>{
  '返回': 'Back',
  '{n} 字': '{n} words',
  '正在写…': 'Writing…',
  '正在保存': 'Saving',
  '保存失败': 'Save failed',
  '已保存': 'Saved',
  '已保存 {time}': 'Saved {time}',
  '查找 · Ctrl F': 'Find · Ctrl F',
  '目录': 'Outline',
  '导出 · 图片 / PDF / Word': 'Export · Image / PDF / Word',
  '历史版本': 'Version history',
  '专注模式 · Ctrl Shift F': 'Focus mode · Ctrl Shift F',
  '更多': 'More',
  '写作辅助': 'Writing tools',
  '笔记管理': 'Manage note',
  '版本与模板': 'Versions and templates',
  '复制为': 'Copy as',
  '公众号排版': 'WeChat-ready formatting',
  '操作失败：{error}': 'Action failed: {error}',
  '请先重试保存笔记': 'Retry saving the note first',
  '无法读取历史版本': 'Could not load version history',
  '打字机模式': 'Typewriter mode',
  '段落聚焦': 'Paragraph focus',
  '单行聚焦': 'Line focus',
  '文风检查': 'Style check',
  '双向链接': 'Backlinks',
  '分屏': 'Split view',
  '关闭分屏': 'Close split view',
  '插入笔记链接…': 'Insert note link…',
  '存一个版本': 'Save a version',
  '已存一个版本': 'Version saved',
  '存为模板…': 'Save as template…',
  '冲刺 25 分钟': '25-minute sprint',
  '结束冲刺': 'End sprint',
  '冲刺': 'Sprint',
  '复制为公众号排版': 'Copy WeChat-ready formatting',
  '已复制公众号排版': 'WeChat-ready HTML copied',
  '存为模板': 'Save as template',
  '模板名称': 'Template name',
  '已存为模板「{name}」': 'Saved as “{name}”',
  '我的模板': 'My template',
  '取消': 'Cancel',
  '已移到回收站': 'Moved to Trash',
  '对比': 'Diff',
  '本篇目标': 'Goal for this note',
  '本篇目标：{n} 字': 'Goal: {n} words',
  '设置本篇目标…': 'Set a goal for this note…',
  '清除目标': 'Clear goal',
  '保存': 'Save',
  '例如 500': 'e.g. 500',
  '选择': 'Select',
  '撤销': 'Undo',
  '这段文字已经很整齐了': 'This text is already tidy',
  '已整理 {count} 段排版，Ctrl Z 可撤销':
      'Tidied {count} paragraphs — press Ctrl Z to undo',
  '已复制为 Markdown': 'Copied as Markdown',
  '已复制为纯文本': 'Copied as plain text',
  '取消置顶': 'Unpin',
  '置顶': 'Pin',
  '固定': 'Fix in place',
  '取消固定': 'Unfix',
  '取消收藏': 'Remove favorite',
  '收藏': 'Favorite',
  '复制一份': 'Duplicate',
  '已复制一份': 'Duplicated',
  '导出…': 'Export…',
  '整理排版': 'Tidy typography',
  '复制为 Markdown': 'Copy as Markdown',
  '复制为纯文本': 'Copy as plain text',
  '移到回收站': 'Move to Trash',
  '退出专注模式': 'Exit focus mode',
  '此记 · 专注模式': 'ThisNote · Focus mode',
  '从这里开始写…': 'Start writing here…',
  '无题': 'Untitled',
  '标签': 'Tag',
  '切换类型': 'Change type',
  '心情': 'Mood',
  '天气': 'Weather',
  '不记录': 'None',
  '已选 {selected} 字 · 共 {words} 字':
      '{selected} words selected · {words} total',
  '保存失败：{detail}': 'Save failed: {detail}',
  '文件没有写进去，可能是磁盘空间或权限的问题。':
      'The file could not be written — check disk space or permissions.',
  '全文已复制，可以先粘到别处':
      'Everything copied — paste it somewhere safe for now',
  '纯文本': 'Plain text',
  '已另存为 {name}': 'Saved as {name}',
  '另存失败：{e}': 'Save as failed: {e}',
  '重试': 'Retry',
  '复制全文': 'Copy all',
  '另存为…': 'Save as…',
  '书写时每 5 分钟自动留存一次，最多保留 40 个版本。':
      'A version is kept every 5 minutes while you write, up to 40 versions.',
  '还没有历史版本。继续写一会儿，此记会替你留着。':
      'No versions yet. Keep writing — ThisNote will hold on to them.',
  ' · 最近': ' · latest',
  '回到这个版本？': 'Return to this version?',
  '当前内容会先存成一个新的历史版本，之后还能再回来。':
      'Your current text is saved as a new version first, so you can come back to it.',
  '回到这里': 'Go back here',
  '恢复': 'Restore',
  '按实际动笔时间累计，停顿超过一分钟不计入':
      'Counts actual writing time; pauses longer than a minute are skipped.',
};

String _t(String zh, [Map<String, Object?>? args]) => tr(zh, args, _en);

/// 英文下 1 word / 145 words 要跟着数量变，不能一律写 words。
String _wordCount(int n) => I18n.count(n, '字', 'word');

/// 编辑区内最后一次按下的全局坐标（右键 / 长按）。选择菜单构建时
/// 只有选区信息没有手势位置，Quill 会把菜单贴到行尾或屏幕边缘，
/// 这里记住按下的点，让菜单出现在手指/鼠标处。
Offset? _lastEditorPointerDown;

/// 从菜单直接开始选字：选中光标处的词；词边界为空（如空白处、
/// 中日文按字断行失败）时退化为整行，免得点了「选择」什么都没发生。
void _selectWordAtCursor(BuildContext context, QuillRawEditorState state) {
  final value = state.textEditingValue;
  final text = value.text;
  final offset = value.selection.extentOffset.clamp(0, text.length);
  final painter = TextPainter(
    text: TextSpan(text: text),
    textDirection: Directionality.of(context),
  )..layout();
  var range = painter.getWordBoundary(TextPosition(offset: offset));
  painter.dispose();
  if (range.start == range.end && text.isNotEmpty) {
    var start = offset;
    var end = offset;
    while (start > 0 && text[start - 1] != '\n') {
      start--;
    }
    while (end < text.length && text[end] != '\n') {
      end++;
    }
    range = TextRange(start: start, end: end);
  }
  // 只改选区，userUpdateTextEditingValue 会同步给 controller。
  state.userUpdateTextEditingValue(
    value.copyWith(
      selection: TextSelection(
        baseOffset: range.start,
        extentOffset: range.end,
      ),
    ),
    SelectionChangedCause.toolbar,
  );
  // 只收起菜单，保留两端手柄：选中一个词后还要能继续拖开。
  state.hideToolbar(false);
}

class EditorPage extends StatelessWidget {
  const EditorPage({
    super.key,
    this.mobile = false,
    this.zen = false,
    this.onToggleZen,
    this.onBack,
    this.sessionOverride,
    this.secondary = false,
    this.onCloseSecondary,
  });

  final bool mobile;
  final bool zen;
  final VoidCallback? onToggleZen;
  final VoidCallback? onBack;
  final EditorSession? sessionOverride;
  final bool secondary;
  final VoidCallback? onCloseSecondary;

  @override
  Widget build(BuildContext context) {
    // 只订阅「当前会话」。保存状态、统计、列表 revision 每 900ms 都会
    // 变一次，如果这里 watch 整个 AppState，Quill 的整篇长文档会被
    // 无谓地重建（导入长篇后尤其明显）。
    final state = context.read<AppState>();
    final session =
        sessionOverride ??
        context.select<AppState, EditorSession?>((value) => value.session);
    if (session == null) return const SizedBox.shrink();
    final c = AppPalette.of(context);

    final body = LayoutBuilder(
      builder: (context, constraints) {
        final floating = mobile || constraints.maxWidth < 720;
        final motion = MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : Motion.fast;
        return Column(
          key: ValueKey(session.note.id),
          children: [
            if (!zen && !mobile && !secondary) EditorTabs(state: state),
            if (!zen)
              _EditorTopBar(
                mobile: mobile,
                floating: floating,
                session: session,
                secondary: secondary,
                onBack: onBack,
                onToggleZen: onToggleZen,
                onCloseSecondary: onCloseSecondary,
              ),
            _SaveErrorSlot(session: session, mobile: mobile),
            if (!zen && !mobile)
              EditorToolbar(
                controller: session.controller,
                session: session,
                floatingPanels: floating,
              ),
            // 查找条占一行，不浮在纸面上盖住标题和日期。
            AnimatedBuilder(
              animation: session,
              builder: (context, _) {
                if (zen || !session.findOpen) return const SizedBox.shrink();
                return Padding(
                  padding: EdgeInsets.fromLTRB(
                    mobile ? 8 : 24,
                    8,
                    mobile ? 8 : 24,
                    0,
                  ),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FindBar(session: session, mobile: mobile),
                  ),
                );
              },
            ),
            Expanded(
              key: const ValueKey('editing-surface'),
              child: Row(
                children: [
                  Expanded(
                    child: _EditorCanvas(
                      mobile: mobile,
                      zen: zen,
                      session: session,
                      onToggleZen: onToggleZen,
                    ),
                  ),
                  if (!zen && !floating)
                    AnimatedBuilder(
                      animation: session,
                      builder: (context, _) {
                        final open = session.outlineOpen;
                        return ClipRect(
                          child: AnimatedContainer(
                            duration: motion,
                            curve: Motion.enter,
                            width: open ? 220 : 0,
                            child: open
                                ? OutlinePanel(session: session, docked: true)
                                : const SizedBox.shrink(),
                          ),
                        );
                      },
                    ),
                  if (!zen && !floating)
                    AnimatedBuilder(
                      animation: session,
                      builder: (context, _) {
                        final open = session.backlinksOpen;
                        return ClipRect(
                          child: AnimatedContainer(
                            duration: motion,
                            curve: Motion.enter,
                            width: open ? 260 : 0,
                            child: open
                                ? BacklinksPanel(
                                    session: session,
                                    onClose: session.toggleBacklinks,
                                  )
                                : const SizedBox.shrink(),
                          ),
                        );
                      },
                    ),
                  if (!zen && !floating)
                    AnimatedBuilder(
                      animation: session,
                      builder: (context, _) {
                        final open = session.styleCheckOpen;
                        return ClipRect(
                          child: AnimatedContainer(
                            duration: motion,
                            curve: Motion.enter,
                            width: open ? 260 : 0,
                            child: open
                                ? StyleCheckPanel(
                                    session: session,
                                    onClose: session.toggleStyleCheck,
                                  )
                                : const SizedBox.shrink(),
                          ),
                        );
                      },
                    ),
                  if (!zen && !floating)
                    AnimatedBuilder(
                      animation: session,
                      builder: (context, _) {
                        final open = session.aiOpen;
                        return ClipRect(
                          child: AnimatedContainer(
                            duration: motion,
                            curve: Motion.enter,
                            width: open ? 380 : 0,
                            child: open
                                ? AiChatPanel(
                                    session: session,
                                    docked: true,
                                    onClose: () => session.setAiOpen(false),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
            if (!zen && mobile)
              SafeArea(
                top: false,
                child: EditorToolbar(
                  controller: session.controller,
                  session: session,
                  mobile: true,
                  floatingPanels: true,
                ),
              ),
          ],
        );
      },
    );

    if (mobile) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) onBack?.call();
        },
        child: Scaffold(
          backgroundColor: c.paper,
          body: SafeArea(bottom: false, child: body),
        ),
      );
    }
    return ColoredBox(color: c.paper, child: body);
  }
}

class _EditorTopBar extends StatelessWidget {
  const _EditorTopBar({
    required this.mobile,
    required this.floating,
    required this.session,
    this.secondary = false,
    this.onBack,
    this.onToggleZen,
    this.onCloseSecondary,
  });

  final bool mobile;
  final bool floating;
  final EditorSession session;
  final bool secondary;
  final VoidCallback? onBack;
  final VoidCallback? onToggleZen;
  final VoidCallback? onCloseSecondary;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final state = context.read<AppState>();
    final note = session.note;
    final compact = floating && !mobile;

    void showPanel(Widget Function(VoidCallback close) builder) {
      showActionSheet<void>(
        context,
        builder: (sheetContext) => SizedBox(
          height: 440,
          child: builder(() => Navigator.of(sheetContext).pop()),
        ),
      );
    }

    void outline() {
      if (floating) {
        showPanel(
          (close) =>
              OutlinePanel(session: session, docked: true, onClose: close),
        );
      } else {
        session.toggleOutline();
      }
    }

    void backlinks() {
      if (floating) {
        showPanel((close) => BacklinksPanel(session: session, onClose: close));
      } else {
        session.toggleBacklinks();
      }
    }

    void styleCheck() {
      if (floating) {
        showPanel((close) => StyleCheckPanel(session: session, onClose: close));
      } else {
        session.toggleStyleCheck();
      }
    }

    void history() => _showHistory(context, state, session);

    return Container(
      height: mobile ? 50 : 52,
      padding: EdgeInsets.symmetric(horizontal: mobile ? 8 : 18),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          if (mobile)
            SoftIconButton(
              icon: LucideIcons.arrowLeft,
              tooltip: _t('返回'),
              onPressed: onBack,
            )
          else
            Expanded(
              child: AnimatedBuilder(
                animation: session,
                builder: (context, _) => Row(
                  children: [
                    Icon(kindIcon(note.kind), size: 14, color: c.inkMuted),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        note.kind.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: 11,
                          color: c.inkMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Dot(size: 2, color: c.lineStrong),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        shortDate(note.createdAt),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: 10.5,
                          color: c.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (!mobile && !compact) ...[
            AnimatedBuilder(
              animation: session.controller,
              builder: (context, _) => Text(
                _wordCount(session.words),
                style: TextStyle(
                  fontFamily: 'NotoSansSC',
                  fontSize: 10.5,
                  color: c.inkMuted,
                ),
              ),
            ),
            const SizedBox(width: 16),
          ],
          AnimatedBuilder(
            animation: session,
            builder: (context, _) {
              final status = session.saveStatus;
              final statusText = switch (status) {
                SaveStatus.saving => _t(session.isSaving ? '正在保存' : '正在写…'),
                SaveStatus.error => _t('保存失败'),
                SaveStatus.saved =>
                  session.lastSaved == null
                      ? _t('已保存')
                      : _t('已保存 {time}', {
                          'time': timeLabel(session.lastSaved!),
                        }),
                SaveStatus.idle => _t('已保存'),
              };
              final statusColor = switch (status) {
                SaveStatus.saving => c.gold,
                SaveStatus.error => c.danger,
                _ => c.sage,
              };
              return Semantics(
                liveRegion: status == SaveStatus.error,
                label: statusText,
                child: Tooltip(
                  message: statusText,
                  child: AnimatedSwitcher(
                    duration: Motion.durationOf(context, Motion.fast),
                    child: Row(
                      key: ValueKey(statusText),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        StatusDot(
                          color: statusColor,
                          active:
                              status == SaveStatus.saving &&
                              !MediaQuery.disableAnimationsOf(context),
                        ),
                        const SizedBox(width: 6),
                        if (!mobile && !compact)
                          Text(
                            statusText,
                            style: TextStyle(
                              fontFamily: 'NotoSansSC',
                              fontSize: 9.5,
                              color: c.inkMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 6),
          AnimatedBuilder(
            animation: session,
            builder: (context, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SoftIconButton(
                  icon: LucideIcons.search,
                  tooltip: _t('查找 · Ctrl F'),
                  active: session.findOpen,
                  onPressed: () => session.openFind(),
                ),
                SoftIconButton(
                  icon: LucideIcons.listTree,
                  tooltip: _t('目录'),
                  active: !floating && session.outlineOpen,
                  onPressed: outline,
                ),
              ],
            ),
          ),
          if (secondary)
            SoftIconButton(
              icon: LucideIcons.panelRightClose,
              tooltip: _t('关闭分屏'),
              onPressed: onCloseSecondary,
            ),
          if (!secondary && !mobile)
            SoftIconButton(
              icon: LucideIcons.columns2,
              tooltip: _t('分屏'),
              onPressed: () async {
                final target = await showNoteLinkPicker(
                  context,
                  state: state,
                  excludeId: note.id,
                );
                if (target != null) {
                  await state.openSecondaryNote(target.id);
                }
              },
            ),
          SoftIconButton(
            icon: LucideIcons.share2,
            tooltip: _t('导出 · 图片 / PDF / Word'),
            onPressed: () => showExportSheet(context, noteId: note.id),
          ),
          _MoreMenu(
            session: session,
            mobile: mobile,
            showBacklinks: backlinks,
            showStyleCheck: styleCheck,
            showHistory: history,
            toggleZen: onToggleZen,
          ),
          SizedBox(width: mobile ? 4 : 8),
        ],
      ),
    );
  }

  void _showHistory(
    BuildContext context,
    AppState state,
    EditorSession session,
  ) {
    final history = state.historyFor(session.note.id);
    showDialog<void>(
      context: context,
      builder: (context) {
        final c = AppPalette.of(context);
        return Dialog(
          backgroundColor: c.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: c.line),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, maxHeight: 520),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        _t('历史版本'),
                        style: TextStyle(
                          fontFamily: 'WenKai',
                          fontSize: 22,
                          color: c.ink,
                        ),
                      ),
                      const Spacer(),
                      SoftIconButton(
                        icon: LucideIcons.x,
                        size: 28,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _t('书写时每 5 分钟自动留存一次，最多保留 40 个版本。'),
                    style: TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 10,
                      color: c.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Flexible(
                    child: FutureBuilder<List<Snapshot>>(
                      future: history,
                      builder: (context, snap) {
                        if (snap.hasError) {
                          return Center(child: Text(_t('无法读取历史版本')));
                        }
                        if (!snap.hasData) {
                          return const Center(
                            child: Padding(
                              padding: EdgeInsets.all(30),
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          );
                        }
                        final list = snap.data!;
                        if (list.isEmpty) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 34),
                            child: Text(
                              _t('还没有历史版本。继续写一会儿，此记会替你留着。'),
                              style: TextStyle(
                                fontFamily: 'NotoSansSC',
                                fontSize: 11,
                                height: 1.7,
                                color: c.inkMuted,
                              ),
                            ),
                          );
                        }
                        return ListView.separated(
                          shrinkWrap: true,
                          itemCount: list.length,
                          separatorBuilder: (_, _) => Divider(color: c.line),
                          itemBuilder: (context, i) {
                            final s = list[i];
                            final latest = i == 0;
                            return Row(
                              children: [
                                Icon(
                                  LucideIcons.clock3,
                                  size: 13,
                                  color: latest ? c.accent : c.inkMuted,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        shortDate(s.savedAt),
                                        style: TextStyle(
                                          fontFamily: 'NotoSansSC',
                                          fontSize: 11.5,
                                          color: c.ink,
                                        ),
                                      ),
                                      Text(
                                        '${timeLabel(s.savedAt)} · '
                                        '${_wordCount(s.words)}'
                                        '${latest ? _t(' · 最近') : ''}',
                                        style: TextStyle(
                                          fontFamily: 'NotoSansSC',
                                          fontSize: 9.5,
                                          color: c.inkMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => showVersionDiff(
                                    context,
                                    snapshot: s,
                                    currentText: session.plainText,
                                  ),
                                  child: Text(
                                    _t('对比'),
                                    style: TextStyle(
                                      fontFamily: 'NotoSansSC',
                                      fontSize: 11,
                                      color: c.inkSoft,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () async {
                                    final ok = await showConfirm(
                                      context,
                                      title: _t('回到这个版本？'),
                                      message: _t('当前内容会先存成一个新的历史版本，之后还能再回来。'),
                                      confirmLabel: _t('回到这里'),
                                    );
                                    if (!ok || !context.mounted) return;
                                    final restored = await state
                                        .restoreSnapshot(s, editor: session);
                                    if (!context.mounted) return;
                                    if (restored) {
                                      Navigator.of(context).pop();
                                    } else {
                                      showToast(context, _t('请先重试保存笔记'));
                                    }
                                  },
                                  child: Text(
                                    _t('恢复'),
                                    style: TextStyle(
                                      fontFamily: 'NotoSansSC',
                                      fontSize: 11,
                                      color: c.accent,
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MoreMenu extends StatefulWidget {
  const _MoreMenu({
    required this.session,
    required this.mobile,
    this.showBacklinks,
    this.showStyleCheck,
    this.showHistory,
    this.toggleZen,
  });

  final EditorSession session;
  final bool mobile;
  final VoidCallback? showBacklinks;
  final VoidCallback? showStyleCheck;
  final VoidCallback? showHistory;
  final VoidCallback? toggleZen;

  @override
  State<_MoreMenu> createState() => _MoreMenuState();
}

class _MoreMenuState extends State<_MoreMenu> {
  final _menuFocus = FocusNode();

  @override
  void dispose() {
    _menuFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final mobile = widget.mobile;
    final showBacklinks = widget.showBacklinks;
    final showStyleCheck = widget.showStyleCheck;
    final showHistory = widget.showHistory;
    final toggleZen = widget.toggleZen;
    final state = context.read<AppState>();
    final id = session.note.id;
    final preferences = context
        .select<AppState, (bool, EditorFocusMode, bool, bool, bool)>((state) {
          final meta = state.metaById(id);
          return (
            state.settings.typewriter,
            state.settings.editorFocusMode,
            meta?.pinned ?? false,
            meta?.fixed ?? false,
            meta?.favorite ?? false,
          );
        });
    final palette = AppPalette.of(context);
    void toast(String message, IconData icon) {
      if (context.mounted) showToast(context, message, icon: icon);
    }

    Future<void> run(_NoteAction action) async {
      if (!context.mounted || !identical(state.editorFor(id), session)) return;
      try {
        await action.run();
      } catch (error) {
        toast(_t('操作失败：{error}', {'error': error}), LucideIcons.alertCircle);
      }
    }

    Future<void> copy(String format) async {
      final draft = session.draftSnapshot();
      final exporter = NoteExporter(state.store);
      final text = switch (format) {
        'md' => exporter.markdown(draft),
        'wechat' => await exporter.wechatHtml(draft),
        _ => draft.text,
      };
      await Clipboard.setData(ClipboardData(text: text));
      toast(
        _t(switch (format) {
          'md' => '已复制为 Markdown',
          'wechat' => '已复制公众号排版',
          _ => '已复制为纯文本',
        }),
        LucideIcons.check,
      );
    }

    _NoteAction metaAction(
      String label,
      IconData icon,
      Future<void> Function(NoteMeta) apply,
    ) => _NoteAction(label, icon, () async {
      final meta = state.metaById(id);
      if (meta != null) await apply(meta);
    });

    return AnimatedBuilder(
      animation: session,
      builder: (context, _) {
        final groups = [
          _ActionGroup(_t('写作辅助'), LucideIcons.penLine, [
            if (showStyleCheck != null)
              _NoteAction(_t('文风检查'), LucideIcons.spellCheck, showStyleCheck),
            if (toggleZen != null)
              _NoteAction(
                _t('专注模式 · Ctrl Shift F'),
                LucideIcons.focus,
                toggleZen,
              ),
            _NoteAction(
              _t('打字机模式'),
              LucideIcons.type,
              () => state.updateSettings((s) => s.typewriter = !s.typewriter),
              checked: preferences.$1,
            ),
            for (final (mode, label, icon) in [
              (EditorFocusMode.paragraph, '段落聚焦', LucideIcons.alignLeft),
              (EditorFocusMode.line, '单行聚焦', LucideIcons.scanLine),
            ])
              _NoteAction(
                _t(label),
                icon,
                () => state.updateSettings(
                  (s) => s.editorFocusMode = s.editorFocusMode == mode
                      ? EditorFocusMode.off
                      : mode,
                ),
                checked: preferences.$2 == mode,
              ),
            _NoteAction(
              session.note.goalWords > 0
                  ? _t('本篇目标：{n} 字', {'n': session.note.goalWords})
                  : _t('设置本篇目标…'),
              LucideIcons.target,
              () => _editGoal(context, state, session),
            ),
            _NoteAction(
              _t(session.sprintActive ? '结束冲刺' : '冲刺 25 分钟'),
              LucideIcons.timer,
              () => session.sprintActive
                  ? session.stopSprint()
                  : session.startSprint(25),
            ),
            _NoteAction(_t('整理排版'), LucideIcons.sparkles, () {
              final count = session.normalizeTypography();
              toast(
                count == 0
                    ? _t('这段文字已经很整齐了')
                    : _t('已整理 {count} 段排版，Ctrl Z 可撤销', {'count': count}),
                count == 0 ? LucideIcons.check : LucideIcons.sparkles,
              );
            }),
          ]),
          _ActionGroup(_t('笔记管理'), LucideIcons.notebook, [
            metaAction(
              _t(preferences.$3 ? '取消置顶' : '置顶'),
              LucideIcons.pin,
              state.togglePin,
            ),
            metaAction(
              _t(preferences.$4 ? '取消固定' : '固定'),
              LucideIcons.lock,
              state.toggleFixed,
            ),
            metaAction(
              _t(preferences.$5 ? '取消收藏' : '收藏'),
              LucideIcons.star,
              state.toggleFavorite,
            ),
            _NoteAction(_t('复制一份'), LucideIcons.copy, () async {
              if (await state.duplicateNote(id) != null) {
                toast(_t('已复制一份'), LucideIcons.copy);
              }
            }),
            if (showBacklinks != null)
              _NoteAction(_t('双向链接'), LucideIcons.link, showBacklinks),
            _NoteAction(_t('插入笔记链接…'), LucideIcons.link2, () async {
              final target = await showNoteLinkPicker(
                context,
                state: state,
                excludeId: id,
              );
              if (target != null && identical(state.editorFor(id), session)) {
                await state.insertNoteLink(session, target);
              }
            }),
          ]),
          _ActionGroup(_t('版本与模板'), LucideIcons.history, [
            if (showHistory != null)
              _NoteAction(_t('历史版本'), LucideIcons.history, showHistory),
            _NoteAction(_t('存一个版本'), LucideIcons.save, () async {
              if (await session.flush(snapshot: true)) {
                toast(_t('已存一个版本'), LucideIcons.history);
              }
            }),
            _NoteAction(
              _t('存为模板…'),
              LucideIcons.layoutTemplate,
              () => _saveCurrentAsTemplate(context, state, session),
            ),
          ]),
          _ActionGroup(_t('复制为'), LucideIcons.clipboard, [
            _NoteAction('Markdown', LucideIcons.fileCode, () => copy('md')),
            _NoteAction(_t('纯文本'), LucideIcons.fileText, () => copy('text')),
            _NoteAction(
              _t('公众号排版'),
              LucideIcons.newspaper,
              () => copy('wechat'),
            ),
          ]),
        ];
        final trash = _NoteAction(_t('移到回收站'), LucideIcons.trash2, () async {
          final navigator = Navigator.of(context, rootNavigator: true);
          final host = navigator.context;
          final removed = await state.trashNote(id, reopenTab: !mobile);
          if (!host.mounted) return;
          if (removed) {
            showToast(
              host,
              _t('已移到回收站'),
              actionLabel: _t('撤销'),
              targetOverlay: navigator.overlay,
              onAction: () => state.restoreNote(id),
            );
          } else {
            showToast(
              host,
              _t('请先重试保存笔记'),
              icon: LucideIcons.alertCircle,
              targetOverlay: navigator.overlay,
            );
          }
        }, danger: true);

        if (mobile) {
          return IconButton(
            focusNode: _menuFocus,
            tooltip: _t('更多'),
            icon: Icon(LucideIcons.ellipsis, size: 18, color: palette.inkSoft),
            onPressed: () async {
              final action = await showActionSheet<_NoteAction>(
                context,
                builder: (_) => _MobileEditorMenu(groups: groups, trash: trash),
              );
              if (action != null) await run(action);
            },
          );
        }
        final style = MenuStyle(
          backgroundColor: WidgetStatePropertyAll(palette.surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: palette.line),
            ),
          ),
        );
        Widget item(_NoteAction action) => MenuItemButton(
          leadingIcon: Icon(
            action.checked == true ? LucideIcons.check : action.icon,
            size: 16,
          ),
          onPressed: () => run(action),
          child: Text(
            action.label,
            style: TextStyle(
              color: action.danger ? palette.danger : palette.ink,
            ),
          ),
        );
        return MenuAnchor(
          childFocusNode: _menuFocus,
          style: style,
          builder: (context, controller, child) => IconButton(
            focusNode: _menuFocus,
            tooltip: _t('更多'),
            icon: Icon(LucideIcons.ellipsis, size: 18, color: palette.inkSoft),
            onPressed: () =>
                controller.isOpen ? controller.close() : controller.open(),
          ),
          menuChildren: [
            for (final group in groups)
              SubmenuButton(
                menuStyle: style,
                leadingIcon: Icon(
                  group.icon,
                  size: 16,
                  color: palette.inkMuted,
                ),
                menuChildren: [
                  for (final action in group.actions) item(action),
                ],
                child: Text(group.label),
              ),
            const Divider(height: 1),
            item(trash),
          ],
        );
      },
    );
  }
}

class _ActionGroup {
  const _ActionGroup(this.label, this.icon, this.actions);

  final String label;
  final IconData icon;
  final List<_NoteAction> actions;
}

class _NoteAction {
  const _NoteAction(
    this.label,
    this.icon,
    this.run, {
    this.checked,
    this.danger = false,
  });

  final String label;
  final IconData icon;
  final FutureOr<void> Function() run;
  final bool? checked;
  final bool danger;
}

class _MobileEditorMenu extends StatefulWidget {
  const _MobileEditorMenu({required this.groups, required this.trash});

  final List<_ActionGroup> groups;
  final _NoteAction trash;

  @override
  State<_MobileEditorMenu> createState() => _MobileEditorMenuState();
}

class _MobileEditorMenuState extends State<_MobileEditorMenu> {
  late final _groupFocus = [for (final _ in widget.groups) FocusNode()];
  int? _selected;

  void _back() {
    final previous = _selected;
    if (previous == null) return;
    setState(() => _selected = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _groupFocus[previous].requestFocus();
    });
  }

  @override
  void dispose() {
    for (final focus in _groupFocus) {
      focus.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final group = selected == null ? null : widget.groups[selected];
    final palette = AppPalette.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Motion.fast;
    Widget row(_NoteAction action) => ListTile(
      leading: Icon(action.checked == true ? LucideIcons.check : action.icon),
      title: Text(action.label),
      textColor: action.danger ? palette.danger : palette.ink,
      iconColor: action.danger ? palette.danger : palette.inkMuted,
      onTap: () => Navigator.of(context).pop(action),
    );
    return PopScope(
      canPop: selected == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: Motion.enter,
        layoutBuilder: (current, _) => current ?? const SizedBox.shrink(),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween(
              begin: Offset(group == null ? -0.035 : 0.035, 0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: ListView(
          key: ValueKey(selected),
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 8),
          children: [
            if (group == null) ...[
              for (final (index, entry) in widget.groups.indexed)
                ListTile(
                  focusNode: _groupFocus[index],
                  leading: Icon(entry.icon, color: palette.inkMuted),
                  title: Text(entry.label),
                  trailing: const Icon(LucideIcons.chevronRight, size: 16),
                  onTap: () => setState(() => _selected = index),
                ),
              const Divider(height: 1),
              row(widget.trash),
            ] else ...[
              ListTile(
                autofocus: true,
                leading: const Icon(LucideIcons.arrowLeft),
                title: Text(group.label),
                onTap: _back,
              ),
              for (final action in group.actions) row(action),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> _editGoal(
  BuildContext context,
  AppState state,
  EditorSession editor,
) async {
  final note = editor.note;
  final controller = TextEditingController(
    text: note.goalWords > 0 ? '${note.goalWords}' : '',
  );
  final result = await showDialog<int>(
    context: context,
    builder: (context) {
      final c = AppPalette.of(context);
      void quick(int value) => controller.text = '$value';
      return AlertDialog(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: c.line),
        ),
        title: Text(
          _t('本篇目标'),
          style: TextStyle(
            fontFamily: 'WenKai',
            fontSize: 21,
            color: c.ink,
          ),
        ),
        content: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: TextStyle(
                  fontFamily: 'NotoSansSC',
                  fontSize: 14,
                  color: c.ink,
                ),
                decoration: InputDecoration(
                  hintText: _t('例如 500'),
                  suffixText: _t('字'),
                  filled: true,
                  fillColor: c.paper,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: c.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: c.line),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(
                      color: c.accent.withValues(alpha: 0.6),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final value in const [300, 500, 1000, 2000])
                    ActionChip(
                      label: Text(
                        '$value',
                        style: TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: 10.5,
                          color: c.inkSoft,
                        ),
                      ),
                      onPressed: () => quick(value),
                      backgroundColor: c.paper,
                      side: BorderSide(color: c.line),
                    ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(0),
            child: Text(
              _t('清除目标'),
              style: TextStyle(
                fontFamily: 'NotoSansSC',
                fontSize: 12,
                color: c.inkMuted,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(
              int.tryParse(controller.text.trim()) ?? 0,
            ),
            child: Text(
              _t('保存'),
              style: TextStyle(
                fontFamily: 'NotoSansSC',
                fontSize: 12,
                color: c.accent,
              ),
            ),
          ),
        ],
      );
    },
  );
  controller.dispose();
  if (result != null) await state.setNoteGoal(result, editor: editor);
}

Future<void> _saveCurrentAsTemplate(
  BuildContext context,
  AppState state,
  EditorSession session,
) async {
  final controller = TextEditingController(
    text: session.note.title.trim().isEmpty
        ? _t('我的模板')
        : session.note.title.trim(),
  );
  final name = await showDialog<String>(
    context: context,
    builder: (context) {
      final c = AppPalette.of(context);
      return AlertDialog(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: c.line),
        ),
        title: Text(
          _t('存为模板'),
          style: TextStyle(
            fontFamily: 'WenKai',
            fontSize: 21,
            color: c.ink,
          ),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: TextStyle(
            fontFamily: 'NotoSansSC',
            fontSize: 13,
            color: c.ink,
          ),
          decoration: InputDecoration(
            hintText: _t('模板名称'),
            filled: true,
            fillColor: c.paper,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 11,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: c.line),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: c.line),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(
                color: c.accent.withValues(alpha: 0.6),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              _t('取消'),
              style: TextStyle(
                fontFamily: 'NotoSansSC',
                fontSize: 12,
                color: c.inkMuted,
              ),
            ),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(controller.text.trim()),
            child: Text(
              _t('保存'),
              style: TextStyle(
                fontFamily: 'NotoSansSC',
                fontSize: 12,
                color: c.accent,
              ),
            ),
          ),
        ],
      );
    },
  );
  controller.dispose();
  if (name != null && name.isNotEmpty) {
    await state.saveCurrentAsTemplate(name, editor: session);
    if (context.mounted) {
      showToast(
        context,
        _t('已存为模板「{name}」', {'name': name}),
        icon: LucideIcons.check,
      );
    }
  }
}

class _EditorCanvas extends StatelessWidget {
  const _EditorCanvas({
    required this.mobile,
    required this.zen,
    required this.session,
    this.onToggleZen,
  });

  final bool mobile;
  final bool zen;
  final EditorSession session;
  final VoidCallback? onToggleZen;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final state = context.read<AppState>();
    // Saving and list updates should not rebuild the document viewport.
    final config = context.select<AppState,
        (double, double, double, double, double, bool, EditorFocusMode)>(
      (value) => (
        value.settings.editorWidth,
        value.settings.editorScale,
        value.settings.lineHeight,
        value.settings.paragraphGap,
        value.settings.letterSpacing,
        value.settings.typewriter,
        value.settings.editorFocusMode,
      ),
    );
    final width = config.$1.clamp(560.0, 980.0);
    // 手机竖屏本来就比 560 窄，不受影响；横屏时把阅读列收在 620，
    // 避免一行铺到 40 个汉字、来回扫视。
    final readingWidth = mobile ? width.clamp(560.0, 620.0) : width;

    return Stack(
      children: [
        Positioned.fill(
          child: PaperGrain(color: c.ink, opacity: c.grain * 0.65),
        ),
        Positioned.fill(
          child: Center(
            child: ConstrainedBox(
              constraints:
                  BoxConstraints(maxWidth: readingWidth + (mobile ? 0 : 110)),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  mobile ? 0 : 26,
                  mobile ? 0 : 18,
                  mobile ? 0 : 26,
                  mobile ? 0 : 18,
                ),
                child: Container(
                  decoration: mobile
                      ? null
                      : BoxDecoration(
                          color: c.surface,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: c.line),
                          boxShadow: [
                            BoxShadow(
                              color: c.shadow.withValues(alpha: c.isDark ? 0.28 : 0.07),
                              blurRadius: 36,
                              offset: const Offset(0, 14),
                            ),
                          ],
                        ),
                  // 手机上不铺卡片纸（没有 decoration），此时不能再要求裁剪：
                  // Container 的断言是「有 decoration 才能 clip」，安卓 release
                  // 里会退化成一块灰色错误块。
                  clipBehavior: mobile ? Clip.none : Clip.antiAlias,
                  child: Column(
                    children: [
                      _TitleBlock(
                        mobile: mobile,
                        horizontalPadding: mobile ? 22 : 56,
                        session: session,
                      ),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final typewriter = config.$6;
                            final edge = constraints.maxHeight / 2;
                            return Stack(
                              children: [
                                Positioned.fill(
                                  child: TypewriterScroll(
                                    session: session,
                                    enabled: typewriter,
                                    child: Listener(
                                      onPointerDown: (event) =>
                                          _lastEditorPointerDown =
                                              event.position,
                                      child: QuillEditor.basic(
                                      key: ValueKey(
                                        '${session.note.id}-${session.renderEpoch}',
                                      ),
                                      controller: session.controller,
                                      focusNode: session.editorFocus,
                                      scrollController:
                                          session.scrollController,
                                      config: QuillEditorConfig(
                                        editorKey: session.editorKey,
                                        placeholder: _t('从这里开始写…'),
                                        padding: EdgeInsets.fromLTRB(
                                          mobile ? 22 : 56,
                                          typewriter ? edge : 2,
                                          mobile ? 22 : 56,
                                          typewriter ? edge : 96,
                                        ),
                                  scrollable: true,
                                  expands: true,
                                  autoFocus: false,
                                  // Tab 增加一级缩进，Shift + Tab 退回一级。
                                  // 默认会插入一个制表符，但 Flutter 只把它
                                  // 排成一个空格的宽度，看上去像没有反应。
                                  enableAlwaysIndentOnTab: true,
                                  customStyles: buildQuillStyles(
                                    c,
                                    scale: config.$2 * (typewriter ? 1.12 : 1),
                                    lineHeight: config.$3,
                                    paragraphGap: config.$4,
                                    letterSpacing:
                                        config.$5,
                                  ),
                                  customStyleBuilder: (attribute) =>
                                      quillCustomStyle(
                                        attribute,
                                        dark: c.isDark,
                                        muted: c.inkMuted,
                                      ),
                                  embedBuilders: [
                                    NoteImageEmbedBuilder(state.store),
                                    const DividerEmbedBuilder(),
                                    const CodeBlockEmbedBuilder(),
                                    const TableEmbedBuilder(),
                                  ],
                                  textSelectionThemeData: TextSelectionThemeData(
                                    cursorColor: c.accent,
                                    selectionColor: c.accent.withValues(
                                      alpha: c.isDark ? 0.34 : 0.20,
                                    ),
                                    selectionHandleColor: c.accent,
                                  ),
                                  customLinkPrefixes: const ['thisnote://'],
                                  onLaunchUrl: (url) async {
                                    if (url.startsWith('thisnote://')) {
                                      final id = url.substring(
                                        'thisnote://'.length,
                                      );
                                      await state.openNote(id);
                                      return;
                                    }
                                    final uri = Uri.tryParse(url);
                                    if (uri != null) {
                                      await launchUrl(
                                        uri,
                                        mode: LaunchMode.externalApplication,
                                      );
                                    }
                                  },
                                  scrollBottomInset: 70,
                                  showCursor: true,
                                  // 「选择」放在「全选」之前：菜单里点一下
                                  // 就能从光标处的词开始选，再拖手柄扩展。
                                  contextMenuBuilder: (context, editorState) {
                                    final items = List<ContextMenuButtonItem>.of(
                                      editorState.contextMenuButtonItems,
                                    );
                                    final at = items.indexWhere(
                                      (item) =>
                                          item.type ==
                                          ContextMenuButtonType.selectAll,
                                    );
                                    items.insert(
                                      at < 0 ? items.length : at,
                                      ContextMenuButtonItem(
                                        label: _t('选择'),
                                        onPressed: () => _selectWordAtCursor(
                                          context,
                                          editorState,
                                        ),
                                      ),
                                    );
                                    // 菜单贴着右键 / 长按的位置出现；
                                    // 没有记录到（键盘触发、窗口外）就退回
                                    // Quill 自带的选区锚点。
                                    final view = MediaQuery.maybeSizeOf(context);
                                    final pointer = _lastEditorPointerDown;
                                    final inView = pointer != null &&
                                        (view == null ||
                                            (Offset.zero & view)
                                                .contains(pointer));
                                    final anchors = inView
                                        ? TextSelectionToolbarAnchors(
                                            primaryAnchor: pointer,
                                            secondaryAnchor: pointer,
                                          )
                                        : editorState.contextMenuAnchors;
                                    return TextFieldTapRegion(
                                      child: AdaptiveTextSelectionToolbar
                                          .buttonItems(
                                        buttonItems: items,
                                        anchors: anchors,
                                      ),
                                    );
                                  },
                                ),
                                ),
                                ),
                              ),
                            ),
                            Positioned.fill(
                              child: EditorFocusOverlay(
                                session: session,
                                mode: config.$7,
                                paper: mobile ? c.paper : c.surface,
                              ),
                            ),
                            Positioned(
                              right: mobile ? 16 : 22,
                              bottom: 10,
                              child: IgnorePointer(
                                child: _EditorFooter(session: session, mobile: mobile),
                              ),
                            ),
                            Positioned.fill(
                              child: ListenableBuilder(
                                listenable: session,
                                builder: (context, _) {
                                  return Stack(
                                    children: [
                                      Positioned.fill(
                                        child: InkOverlay(
                                          ink: session.ink,
                                          controller: session.controller,
                                          editorKey: session.editorKey,
                                          scrollController:
                                              session.scrollController,
                                          enabled: session.inkMode,
                                          onExit: () =>
                                              session.toggleInkMode(false),
                                        ),
                                      ),
                                      if (session.inkMode)
                                        Positioned(
                                          left: 12,
                                          right: 12,
                                          bottom: 12,
                                          child: Center(
                                            child: InkPalette(
                                              ink: session.ink,
                                              onDone: () =>
                                                  session.toggleInkMode(false),
                                            ),
                                          ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (zen)
          Positioned(
            top: 16,
            right: 20,
            child: Row(
              children: [
                SoftIconButton(
                  icon: LucideIcons.minimize2,
                  tooltip: _t('退出专注模式'),
                  onPressed: onToggleZen,
                ),
              ],
            ),
          ),
        if (zen)
          Positioned(
            left: 20,
            bottom: 16,
            child: Row(
              children: [
                Icon(LucideIcons.feather, size: 12, color: c.inkMuted),
                const SizedBox(width: 6),
                Text(
                  _t('此记 · 专注模式'),
                  style: TextStyle(
                    fontFamily: 'WenKai',
                    fontSize: 10.5,
                    letterSpacing: 1,
                    color: c.inkMuted,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _TitleBlock extends StatelessWidget {
  const _TitleBlock({
    required this.mobile,
    required this.horizontalPadding,
    required this.session,
  });

  final bool mobile;
  final double horizontalPadding;
  final EditorSession session;

  @override
  Widget build(BuildContext context) {
    // 标签、心情、体裁这些元数据由 session 自己通知；外层画布为了
    // 不重建 Quill 已经不再监听 session，这里单独刷新标题区。
    return AnimatedBuilder(
      animation: session,
      builder: (context, _) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final c = AppPalette.of(context);
    final note = session.note;
    final mood = MoodX.fromScore(note.mood);
    final weather = WeatherX.fromKey(note.weather);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        mobile ? 20 : 34,
        horizontalPadding,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final date = Text(
                dateLabel(note.createdAt),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'NotoSansSC',
                  fontSize: 10,
                  color: c.inkMuted,
                  letterSpacing: 0.2,
                ),
              );
              final kind = _KindMenu(session: session);
              final moodMenu = _MoodMenu(session: session, mood: mood);
              final weatherMenu = _WeatherMenu(
                session: session,
                weather: weather,
              );
              if (constraints.maxWidth < 360) {
                return Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [kind, date, moodMenu, weatherMenu],
                );
              }
              return Row(
                children: [
                  kind,
                  const SizedBox(width: 8),
                  Expanded(child: date),
                  moodMenu,
                  const SizedBox(width: 4),
                  weatherMenu,
                ],
              );
            },
          ),
          SizedBox(height: mobile ? 10 : 14),
          TextField(
            controller: session.titleController,
            focusNode: session.titleFocus,
            // 标题始终单行：回车交给「下一项」，进入正文。多行标题在
            // 列表里只会显示第一行，而且手机上回车键很容易误造出第二行。
            maxLines: 1,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => session.editorFocus.requestFocus(),
            cursorColor: c.accent,
            style: TextStyle(
              fontFamily: 'WenKai',
              fontSize: mobile ? 29 : 36,
              height: 1.35,
              letterSpacing: 1.2,
              color: c.ink,
            ),
            decoration: InputDecoration(
              hintText: _t('无题'),
              hintStyle: TextStyle(
                fontFamily: 'WenKai',
                fontSize: mobile ? 29 : 36,
                color: c.inkMuted.withValues(alpha: 0.55),
                letterSpacing: 1.2,
              ),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          SizedBox(height: mobile ? 8 : 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final tags = Wrap(
                spacing: 5,
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final tag in note.tags)
                    TagChip(
                      label: tag,
                      onDelete: () {
                        session.setTags(
                          note.tags.where((t) => t != tag).toList(),
                        );
                      },
                    ),
                  GestureDetector(
                    onTap: () => _editTags(context, session),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: c.line),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.plus, size: 10, color: c.inkMuted),
                          const SizedBox(width: 3),
                          Text(
                            _t('标签'),
                            style: TextStyle(
                              fontFamily: 'NotoSansSC',
                              fontSize: 10,
                              color: c.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
              final time = AnimatedBuilder(
                animation: session,
                builder: (context, _) => Tooltip(
                  message: _t('按实际动笔时间累计，停顿超过一分钟不计入'),
                  child: Text(
                    writingTimeLabel(session.writingSeconds, session.words),
                    style: TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 9.5,
                      color: c.inkMuted,
                    ),
                  ),
                ),
              );
              if (constraints.maxWidth < 360) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [tags, const SizedBox(height: 5), time],
                );
              }
              return Row(
                children: [
                  Expanded(child: tags),
                  const SizedBox(width: 12),
                  Flexible(child: time),
                ],
              );
            },
          ),
          SizedBox(height: mobile ? 14 : 20),
          Stack(
            children: [
              Container(height: 1, color: c.line),
              Container(width: 42, height: 1, color: c.accent),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _editTags(BuildContext context, EditorSession session) async {
    final state = context.read<AppState>();
    final tags = await showTagEditor(context, state, session.note.tags);
    if (tags != null) await session.setTags(tags);
  }
}

class _KindMenu extends StatelessWidget {
  const _KindMenu({required this.session});
  final EditorSession session;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return PopupMenuButton<NoteKind>(
      tooltip: _t('切换类型'),
      color: c.surface,
      position: PopupMenuPosition.under,
      onSelected: session.setKind,
      itemBuilder: (context) => [
        for (final k in NoteKind.values)
          PopupMenuItem(
            value: k,
            child: Row(
              children: [
                Icon(kindIcon(k), size: 14, color: c.inkMuted),
                const SizedBox(width: 8),
                Text(k.label),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: c.accentSoft,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(kindIcon(session.note.kind), size: 10, color: c.accent),
            const SizedBox(width: 4),
            Text(
              session.note.kind.label,
              style: TextStyle(
                fontFamily: 'NotoSansSC',
                fontSize: 9.5,
                color: c.accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MoodMenu extends StatelessWidget {
  const _MoodMenu({required this.session, required this.mood});
  final EditorSession session;
  final Mood? mood;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return PopupMenuButton<int>(
      tooltip: _t('心情'),
      color: c.surface,
      position: PopupMenuPosition.under,
      onSelected: (v) => session.setMood(v == 0 ? null : v),
      itemBuilder: (context) => [
        PopupMenuItem(value: 0, child: Text(_t('不记录'))),
        for (final m in Mood.values)
          PopupMenuItem(
            value: m.score,
            child: Row(
              children: [
                Icon(moodIcon(m), size: 14, color: m.color),
                const SizedBox(width: 8),
                Text(m.label),
              ],
            ),
          ),
      ],
      child: _MetaPill(
        icon: mood == null ? LucideIcons.smile : moodIcon(mood!),
        label: mood?.label ?? _t('心情'),
        color: mood?.color,
      ),
    );
  }
}

class _WeatherMenu extends StatelessWidget {
  const _WeatherMenu({required this.session, required this.weather});
  final EditorSession session;
  final Weather? weather;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return PopupMenuButton<String>(
      tooltip: _t('天气'),
      color: c.surface,
      position: PopupMenuPosition.under,
      onSelected: (v) => session.setWeather(v.isEmpty ? null : v),
      itemBuilder: (context) => [
        PopupMenuItem(value: '', child: Text(_t('不记录'))),
        for (final w in Weather.values)
          PopupMenuItem(
            value: w.key,
            child: Row(
              children: [
                Icon(weatherIcon(w.key), size: 14, color: c.inkMuted),
                const SizedBox(width: 8),
                Text(w.label),
              ],
            ),
          ),
      ],
      child: _MetaPill(
        icon: weather == null ? LucideIcons.cloudSun : weatherIcon(weather!.key)!,
        label: weather?.label ?? _t('天气'),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.icon,
    required this.label,
    this.color,
  });

  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: c.line.withValues(alpha: 0.8)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: color ?? c.inkMuted),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'NotoSansSC',
              fontSize: 9.5,
              color: color ?? c.inkMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _EditorFooter extends StatelessWidget {
  const _EditorFooter({required this.session, required this.mobile});
  final EditorSession session;
  final bool mobile;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([session.controller, session]),
      builder: (context, _) {
        final selected = session.selectedWords;
        final goal = session.note.goalWords;
        final label = selected > 0
            ? (I18n.isEn
                ? '${I18n.count(selected, '字', 'word')} selected · '
                    '${I18n.count(session.words, '字', 'word')} total'
                : '已选 $selected 字 · 共 ${session.words} 字')
            : I18n.count(session.words, '字', 'word');
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!mobile) ...[
              Icon(LucideIcons.feather, size: 10, color: c.inkMuted.withValues(alpha: 0.6)),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontFamily: 'NotoSansSC',
                fontSize: 9.5,
                color: c.inkMuted.withValues(alpha: 0.8),
                letterSpacing: 0.2,
              ),
            ),
            if (goal > 0) ...[
              const SizedBox(width: 8),
              Icon(
                LucideIcons.target,
                size: 10,
                color: session.words >= goal ? c.accent : c.inkMuted,
              ),
              const SizedBox(width: 3),
              Text(
                '${session.words}/$goal',
                style: TextStyle(
                  fontFamily: 'NotoSansSC',
                  fontSize: 9.5,
                  color: session.words >= goal ? c.accent : c.inkMuted,
                  letterSpacing: 0.2,
                ),
              ),
            ],
            if (session.sprintActive) ...[
              const SizedBox(width: 8),
              Icon(LucideIcons.timer, size: 10, color: c.accent),
              const SizedBox(width: 3),
              Text(
                '${(session.sprintRemainingSeconds ~/ 60).toString().padLeft(2, '0')}:'
                '${(session.sprintRemainingSeconds % 60).toString().padLeft(2, '0')}'
                ' · +${session.sprintWords}',
                style: TextStyle(
                  fontFamily: 'NotoSansSC',
                  fontSize: 9.5,
                  color: c.accent,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// 保存失败横幅单独订阅状态，避免每次保存状态变化都重建整页。
class _SaveErrorSlot extends StatelessWidget {
  const _SaveErrorSlot({required this.session, required this.mobile});

  final EditorSession session;
  final bool mobile;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: session,
      builder: (context, _) => session.saveError == null
          ? const SizedBox.shrink()
          : _SaveErrorBanner(session: session, mobile: mobile),
    );
  }
}

/// 保存失败不是一行红字就够：给出重试、把全文复制走、另存为三个出口，
/// 让用户至少不至于把刚写的东西弄丢。
class _SaveErrorBanner extends StatelessWidget {
  const _SaveErrorBanner({required this.session, required this.mobile});

  final EditorSession session;
  final bool mobile;

  String get _detail {
    final raw = (session.saveError ?? '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (raw.isEmpty) return _t('文件没有写进去，可能是磁盘空间或权限的问题。');
    return raw.length > 110 ? '${raw.substring(0, 110)}…' : raw;
  }

  String get _payload {
    final title = session.titleController.text.trim();
    final body = session.plainText;
    return title.isEmpty ? body : '$title\n\n$body';
  }

  Future<void> _copyAll(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: _payload));
    if (context.mounted) {
      showToast(context, _t('全文已复制，可以先粘到别处'), icon: LucideIcons.check);
    }
  }

  Future<void> _saveAs(BuildContext context) async {
    final rawTitle = session.titleController.text.trim();
    final safe = (rawTitle.isEmpty ? _t('无题') : rawTitle).replaceAll(
      RegExp(r'[\\/:*?"<>|]'),
      '_',
    );
    final location = await getSaveLocation(
      suggestedName: '$safe.txt',
      acceptedTypeGroups: [
        XTypeGroup(label: _t('纯文本'), extensions: const ['txt']),
      ],
    );
    if (location == null) return;
    try {
      await File(location.path).writeAsString(_payload, flush: true);
      if (context.mounted) {
        showToast(
          context,
          _t('已另存为 {name}', {'name': p.basename(location.path)}),
        );
      }
    } catch (e) {
      if (context.mounted) showToast(context, _t('另存失败：{e}', {'e': e}));
    }
  }

  Widget _button(
    BuildContext context,
    String label,
    VoidCallback onPressed,
  ) {
    final c = AppPalette.of(context);
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: c.danger,
        minimumSize: const Size(0, 28),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(
        label,
        style: const TextStyle(fontFamily: 'NotoSansSC', fontSize: 11),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Container(
      padding: EdgeInsets.fromLTRB(mobile ? 12 : 18, 5, mobile ? 8 : 14, 5),
      decoration: BoxDecoration(
        color: c.danger.withValues(alpha: 0.07),
        border: Border(
          bottom: BorderSide(color: c.danger.withValues(alpha: 0.25)),
        ),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.alertCircle, size: 14, color: c.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _t('保存失败：{detail}', {'detail': _detail}),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'NotoSansSC',
                fontSize: 10.5,
                height: 1.5,
                color: c.danger,
              ),
            ),
          ),
          const SizedBox(width: 4),
          _button(context, _t('重试'), () => session.flush()),
          _button(context, _t('复制全文'), () => _copyAll(context)),
          if (!mobile) _button(context, _t('另存为…'), () => _saveAs(context)),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/models.dart';
import '../../state/ai_chat.dart';
import '../../state/app_state.dart';
import '../ai_sheet.dart';
import '../editor/code_block.dart';

const Map<String, String> _en = <String, String>{
  'AI 助手': 'AI assistant',
  '清空对话': 'Clear chat',
  '清空这段对话？': 'Clear this conversation?',
  '清空后可以从头再问。': 'You can start over after clearing.',
  '清空': 'Clear',
  '聊天': 'Chat',
  '有什么想一起写的？': 'What shall we write together?',
  '可以让我润色、续写，或者直接聊聊你的想法。选中文字后提问会自动引用。':
      'Ask me to polish, continue, or just talk through an idea. Anything selected is quoted automatically.',
  '和 AI 说点什么…': 'Ask the AI something…',
  '发送': 'Send',
  '停止': 'Stop',
  '正在思考…': 'Thinking…',
  '插入': 'Insert',
  '替换引用': 'Replace quote',
  '用作标题': 'Use as title',
  '复制': 'Copy',
  '已插入纸上': 'Inserted into the note',
  '已替换引用': 'Replaced the quoted text',
  '已复制': 'Copied',
  '引用的原文已改动，无法替换。可以改用「插入」。':
      'The quoted text has changed and cannot be replaced. Use Insert instead.',
  '标题已更新': 'Title updated',
  '再试一次': 'Retry',
  '重试': 'Retry',
  '已停止': 'Stopped',
  '对话已清空': 'Conversation cleared',
  '可选': 'Optional',
  '先选中一段文字': 'Select some text first',
  '先写一点内容': 'Write something first',
  '引用选中文字': 'Quoting selection',
  '引用 · {n} 字': 'Quote · {n} chars',
  '取消引用': 'Remove quote',
  '基于整篇正文': 'Uses the whole note',
  '全文': 'Whole note',
};

String _t(String zh, [Map<String, Object?>? args]) => tr(zh, args, _en);

AiAction? _actionOf(String name) {
  if (name.isEmpty) return null;
  for (final action in AiAction.values) {
    if (action.name == name) return action;
  }
  return null;
}

Future<void> openAiChat(
  BuildContext context,
  EditorSession session, {
  bool floating = false,
}) async {
  final ai = session.app.settings.aiSettings;
  if (!ai.configured) {
    await showAiConfigure(context, session.app);
    if (!context.mounted) return;
    if (!session.app.settings.aiSettings.configured) return;
  }
  if (floating || MediaQuery.sizeOf(context).width < 900) {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppPalette.of(context).surface,
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(
              duration: Motion.base,
              reverseDuration: Motion.fast,
            ),
      builder: (context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.92,
        child: AiChatPanel(
          session: session,
          onClose: () => Navigator.of(context).pop(),
        ),
      ),
    );
    return;
  }
  session.setAiOpen(!session.aiOpen);
}

class AiChatPanel extends StatefulWidget {
  const AiChatPanel({
    super.key,
    required this.session,
    this.onClose,
    this.docked = false,
  });

  final EditorSession session;
  final VoidCallback? onClose;
  final bool docked;

  @override
  State<AiChatPanel> createState() => _AiChatPanelState();
}

class _AiChatPanelState extends State<AiChatPanel> {
  final TextEditingController _composer = TextEditingController();
  final FocusNode _composerFocus = FocusNode();
  final ScrollController _scroll = ScrollController();
  bool _followScheduled = false;
  bool _jumpToLatest = false;

  /// 用户手动取消的引用。选区一变，这个值就对不上了，引用条会重新出现。
  String _dismissedQuoteKey = '';

  @override
  void initState() {
    super.initState();
    widget.session.aiChat.addListener(_follow);
  }

  @override
  void dispose() {
    widget.session.aiChat.removeListener(_follow);
    _composer.dispose();
    _composerFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _follow() {
    final position = _scroll.hasClients ? _scroll.position : null;
    if (_followScheduled ||
        (!_jumpToLatest && (position?.extentAfter ?? 0) > 32)) {
      return;
    }
    final oldOffset = position?.pixels;
    _followScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followScheduled = false;
      if (!mounted) return;
      final jump = _jumpToLatest;
      _jumpToLatest = false;
      if (!_scroll.hasClients) return;
      final current = _scroll.position;
      final moved = oldOffset != null && (current.pixels - oldOffset).abs() > 1;
      if (!jump && (moved || current.isScrollingNotifier.value)) return;
      _scroll.jumpTo(current.maxScrollExtent);
    });
  }

  TextSelection get _selection => widget.session.controller.selection;

  String _selectedText() {
    final selection = _selection;
    if (selection.isCollapsed || selection.start >= selection.end) return '';
    final document = widget.session.controller.document;
    final total = document.length;
    final start = selection.start.clamp(0, total);
    final end = selection.end.clamp(start, total);
    if (end <= start) return '';
    return deltaPlainText(document.toDelta().slice(start, end - start));
  }

  /// 选区内容也放进 key，选中文字被改过时引用会重新出现。
  String _quoteKey(TextSelection selection) =>
      '${selection.start}:${selection.end}:${_selectedText().length}';

  /// 当前真正会随消息一起发送的引用；用户点过 × 的选区返回空。
  String _activeQuote() {
    final selection = _selection;
    final text = _selectedText();
    if (selection.isCollapsed || text.trim().isEmpty) return '';
    if (_dismissedQuoteKey == _quoteKey(selection)) return '';
    return text;
  }

  void _dismissQuote() {
    setState(() => _dismissedQuoteKey = _quoteKey(_selection));
  }

  Future<void> _runAction(AiAction action) async {
    final session = widget.session;
    final chat = session.aiChat;
    if (chat.busy) return;
    final selection = session.controller.selection;
    final selected = _selectedText();
    final hasSelection = !selection.isCollapsed && selected.trim().isNotEmpty;
    final whole = session.plainText.length > 6000
        ? session.plainText.substring(0, 6000)
        : session.plainText;
    if (action.needsSelection && !hasSelection) {
      showToast(context, _t('先选中一段文字'), icon: LucideIcons.textCursor);
      return;
    }
    final source = action.needsSelection ? selected : whole;
    if (source.trim().isEmpty) {
      showToast(context, _t('先写一点内容'));
      return;
    }
    await chat.send(
      prompt: source,
      // 动作类消息只在气泡里显示动作名，不把整篇正文或选中文字再贴一遍。
      display: '',
      action: action.name,
      system: action.systemPrompt,
      quote: action.needsSelection ? selected : '',
      quoteStart: action.needsSelection ? selection.start : null,
      quoteEnd: action.needsSelection ? selection.end : null,
      revision: session.revision,
      onAccepted: () => _jumpToLatest = true,
    );
  }

  Future<void> _sendMessage() async {
    final draft = _composer.text;
    final text = draft.trim();
    final session = widget.session;
    if (text.isEmpty || session.aiChat.busy) return;
    final selection = session.controller.selection;
    final quote = _activeQuote();
    final prompt = quote.isEmpty ? text : '选中的文字：\n$quote\n\n我的问题：\n$text';
    await session.aiChat.send(
      prompt: prompt,
      display: text,
      system: AiChatController.defaultSystem,
      quote: quote,
      quoteStart: quote.isEmpty ? null : selection.start,
      quoteEnd: quote.isEmpty ? null : selection.end,
      revision: session.revision,
      onAccepted: () {
        if (!mounted || !identical(widget.session, session)) return;
        if (_composer.text == draft) _composer.clear();
        _jumpToLatest = true;
      },
    );
  }

  Future<void> _clear() async {
    final ok = await showConfirm(
      context,
      title: _t('清空这段对话？'),
      message: _t('清空后可以从头再问。'),
      confirmLabel: _t('清空'),
      danger: true,
    );
    if (!ok) return;
    await widget.session.aiChat.clear();
    if (mounted) showToast(context, _t('对话已清空'));
  }

  void _copy(AiMessage message) {
    Clipboard.setData(ClipboardData(text: message.text));
    showToast(context, _t('已复制'));
  }

  /// 只有改写类动作才提供「替换引用」。
  ///
  /// 自由对话里用户可能只是问「这段怎么改」，回答是一段解释，
  /// 把它直接替换进正文既莫名其妙又危险。
  bool _canReplace(AiMessage message) {
    if (message.quote.trim().isEmpty ||
        message.quoteStart == null ||
        message.quoteEnd == null) {
      return false;
    }
    return switch (_actionOf(message.action)) {
      AiAction.polish ||
      AiAction.expand ||
      AiAction.shorten ||
      AiAction.translateEn ||
      AiAction.translateJa =>
        true,
      _ => false,
    };
  }

  /// 找出引用现在落在正文的什么位置。
  ///
  /// 优先用发送时记下的偏移；正文在别处被编辑过时，偏移会失效，
  /// 这时在全文里找同一段文字，选离原位置最近的一处，避免只能干瞪眼。
  (int, int)? _locateQuote(AiMessage message, String plain) {
    final quote = message.quote;
    if (quote.isEmpty) return null;
    final start = message.quoteStart;
    final end = message.quoteEnd;
    if (start != null &&
        end != null &&
        start >= 0 &&
        end <= plain.length &&
        end - start == quote.length &&
        plain.substring(start, end) == quote) {
      return (start, end);
    }
    final matches = <int>[];
    var from = 0;
    while (matches.length < 200) {
      final index = plain.indexOf(quote, from);
      if (index < 0) break;
      matches.add(index);
      from = index + quote.length;
    }
    if (matches.isEmpty) return null;
    var best = matches.first;
    if (start != null) {
      var distance = (best - start).abs();
      for (final candidate in matches.skip(1)) {
        final d = (candidate - start).abs();
        if (d < distance) {
          best = candidate;
          distance = d;
        }
      }
    }
    return (best, best + quote.length);
  }

  void _apply(
    AiMessage message, {
    required bool replace,
    bool asTitle = false,
  }) {
    final session = widget.session;
    final controller = session.controller;
    final text = message.text.trim();
    if (text.isEmpty) return;

    if (asTitle && message.action == AiAction.title.name) {
      session.titleController.text = text.replaceAll(
        RegExp(r'^["「『]|["」』]$'),
        '',
      );
      session.scheduleSave(immediate: true);
      showToast(context, _t('标题已更新'), icon: LucideIcons.heading1);
      return;
    }

    final document = controller.document;
    final limit = document.length - 1;
    final selection = controller.selection;
    final cursor =
        selection.isValid ? selection.extentOffset.clamp(0, limit) : limit;
    var start = cursor;
    var end = cursor;
    if (replace) {
      final range = _locateQuote(message, document.toPlainText());
      if (range == null) {
        showToast(
          context,
          _t('引用的原文已改动，无法替换。可以改用「插入」。'),
          icon: LucideIcons.alertCircle,
        );
        return;
      }
      start = range.$1;
      end = range.$2;
    }
    controller.replaceText(
      start,
      end - start,
      text,
      TextSelection.collapsed(offset: start + text.length),
    );
    session.scheduleSave(immediate: true);
    // 桌面停靠面板写入后把焦点还给正文；手机上正文在底部弹层后面，
    // 抢焦点只会把键盘叫到弹层底下。
    if (widget.docked) session.editorFocus.requestFocus();
    showToast(
      context,
      replace ? _t('已替换引用') : _t('已插入纸上'),
      icon: LucideIcons.sparkles,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final chat = widget.session.aiChat;
    final settings = widget.session.app.settings.aiSettings;
    final content = Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: widget.docked ? Border(left: BorderSide(color: c.line)) : null,
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                Icon(LucideIcons.sparkles, size: 16, color: c.accent),
                const SizedBox(width: 8),
                Text(
                  _t('AI 助手'),
                  style: TextStyle(
                    fontFamily: 'NotoSansSC',
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: c.ink,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '${_thinkingLabel(settings.thinkingLevel)} · ${settings.model}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 9,
                      color: c.inkMuted,
                    ),
                  ),
                ),
                const Spacer(),
                SoftIconButton(
                  icon: LucideIcons.eraser,
                  tooltip: _t('清空对话'),
                  size: 28,
                  onPressed: _clear,
                ),
                if (widget.onClose != null)
                  SoftIconButton(
                    icon: LucideIcons.x,
                    size: 28,
                    onPressed: widget.onClose,
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: c.line),
          SizedBox(
            height: 42,
            child: AnimatedBuilder(
              animation: widget.session,
              builder: (context, _) {
                final hasSelection = _selectedText().trim().isNotEmpty;
                return ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                  children: [
                    for (final action in AiAction.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _ActionChip(
                          icon: action.icon,
                          label: _t(action.label),
                          enabled: !chat.busy,
                          dimmed: !hasSelection && action.needsSelection,
                          onTap: () => _runAction(action),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          Divider(height: 1, color: c.line),
          Expanded(
            child: AnimatedBuilder(
              animation: chat,
              builder: (context, _) {
                final messages = chat.messages;
                final streaming = chat.busy && chat.streamingText.isNotEmpty;
                if (messages.isEmpty && !streaming) {
                  return _EmptyChat(muted: c.inkMuted, accent: c.accent);
                }
                final count = messages.length + (streaming ? 1 : 0);
                return ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  itemCount: count,
                  itemBuilder: (context, index) {
                    if (streaming && index == messages.length) {
                      return _Bubble(
                        role: AiRole.assistant,
                        text: chat.streamingText,
                        busy: true,
                        onStop: chat.cancel,
                      );
                    }
                    final message = messages[index];
                    return _Bubble(
                      role: message.role,
                      text: message.text,
                      quote: message.quote,
                      action: message.action,
                      error: message.error,
                      interrupted: message.interrupted,
                      onRetry: message.error ? chat.retryLast : null,
                      actions: message.role == AiRole.assistant &&
                              !message.error &&
                              !message.interrupted
                          ? _MessageActions(
                              showReplace: _canReplace(message),
                              onReplace: () => _apply(message, replace: true),
                              onInsert: () => _apply(message, replace: false),
                              onCopy: () => _copy(message),
                              onTitle: message.action == AiAction.title.name
                                  ? () => _apply(
                                        message,
                                        replace: false,
                                        asTitle: true,
                                      )
                                  : null,
                            )
                          : null,
                    );
                  },
                );
              },
            ),
          ),
          Divider(height: 1, color: c.line),
          Padding(
            padding: EdgeInsets.fromLTRB(
              10,
              8,
              10,
              8 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedBuilder(
                  animation: widget.session,
                  builder: (context, _) {
                    final selection = _selection;
                    final quote = _selectedText();
                    if (selection.isCollapsed ||
                        quote.trim().isEmpty ||
                        _dismissedQuoteKey == _quoteKey(selection)) {
                      return const SizedBox.shrink();
                    }
                    return _QuoteBar(text: quote, onRemove: _dismissQuote);
                  },
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Container(
                        constraints: const BoxConstraints(maxHeight: 112),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: c.paper,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: c.line),
                        ),
                        child: TextField(
                          controller: _composer,
                          focusNode: _composerFocus,
                          minLines: 1,
                          maxLines: 4,
                          textInputAction: TextInputAction.newline,
                          style: TextStyle(
                            fontFamily: 'NotoSansSC',
                            fontSize: 12.5,
                            height: 1.6,
                            color: c.ink,
                          ),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            hintText: _t('和 AI 说点什么…'),
                            hintStyle: TextStyle(
                              fontFamily: 'NotoSansSC',
                              fontSize: 12.5,
                              color: c.inkMuted,
                            ),
                          ),
                          onSubmitted: (_) => _sendMessage(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    AnimatedBuilder(
                      animation: chat,
                      builder: (context, _) {
                        final busy = chat.busy;
                        return GestureDetector(
                          onTap: busy ? chat.cancel : _sendMessage,
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: busy ? c.danger : c.ink,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              busy ? LucideIcons.square : LucideIcons.arrowUp,
                              size: 17,
                              color: c.paper,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (!widget.docked) return content;
    return SafeArea(top: false, child: content);
  }
}

String _thinkingLabel(AiThinking level) => switch (level) {
      AiThinking.fast => _t('快'),
      AiThinking.balanced => _t('标准'),
      AiThinking.deep => _t('深入'),
    };

class _ActionChip extends StatelessWidget {
  const _ActionChip({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
    this.dimmed = false,
  });

  final IconData icon;
  final String label;
  final bool enabled;

  /// 没有选区时，依赖选区的动作只是变淡，点一下仍会提示先选中文字。
  final bool dimmed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final chip = GestureDetector(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? (dimmed ? 0.55 : 1) : 0.45,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: c.paper,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: c.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 11, color: c.inkMuted),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'NotoSansSC',
                  fontSize: 10,
                  color: c.inkSoft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!dimmed) return chip;
    return Tooltip(message: _t('先选中一段文字'), child: chip);
  }
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat({required this.muted, required this.accent});
  final Color muted;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.sparkles, size: 28, color: accent),
            const SizedBox(height: 12),
            Text(
              _t('有什么想一起写的？'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'NotoSansSC',
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: muted,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _t('可以让我润色、续写，或者直接聊聊你的想法。选中文字后提问会自动引用。'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'NotoSansSC',
                fontSize: 10.5,
                height: 1.7,
                color: muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuoteBar extends StatelessWidget {
  const _QuoteBar({required this.text, required this.onRemove});

  final String text;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(9, 6, 2, 6),
      decoration: BoxDecoration(
        color: c.accentSoft.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.accent.withValues(alpha: 0.18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(LucideIcons.textQuote, size: 12, color: c.accent),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _t('引用选中文字'),
                  style: TextStyle(
                    fontFamily: 'NotoSansSC',
                    fontSize: 9,
                    fontWeight: FontWeight.w500,
                    color: c.accent,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'NotoSansSC',
                    fontSize: 10.5,
                    height: 1.5,
                    color: c.inkSoft,
                  ),
                ),
              ],
            ),
          ),
          SoftIconButton(
            icon: LucideIcons.x,
            tooltip: _t('取消引用'),
            size: 24,
            iconSize: 12,
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}

class _QuoteBlock extends StatelessWidget {
  const _QuoteBlock({required this.text, required this.length});

  final String text;
  final int length;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(9, 6, 8, 7),
      decoration: BoxDecoration(
        color: c.paper.withValues(alpha: 0.72),
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(6)),
        border: Border(
          left: BorderSide(color: c.accent.withValues(alpha: 0.5), width: 2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.textQuote, size: 10, color: c.accent),
              const SizedBox(width: 4),
              Text(
                _t('引用 · {n} 字', {'n': length}),
                style: TextStyle(
                  fontFamily: 'NotoSansSC',
                  fontSize: 8.5,
                  color: c.inkMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            text,
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'NotoSansSC',
              fontSize: 11,
              height: 1.6,
              color: c.inkSoft,
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.role,
    required this.text,
    this.quote = '',
    this.action = '',
    this.error = false,
    this.interrupted = false,
    this.busy = false,
    this.onStop,
    this.onRetry,
    this.actions,
  });

  final AiRole role;
  final String text;
  final String quote;
  final String action;
  final bool error;
  final bool interrupted;
  final bool busy;
  final VoidCallback? onStop;
  final VoidCallback? onRetry;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final user = role == AiRole.user;
    final actionInfo = user ? _actionOf(action) : null;
    final hasQuote = quote.trim().isNotEmpty;
    final hasText = text.trim().isNotEmpty;
    return Padding(
      padding: EdgeInsets.only(
        left: user ? 34 : 0,
        right: user ? 0 : 22,
        bottom: 10,
      ),
      child: Column(
        crossAxisAlignment:
            user ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            decoration: BoxDecoration(
              color: error
                  ? c.danger.withValues(alpha: 0.08)
                  : user
                      ? c.accentSoft
                      : c.paper,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: error ? c.danger.withValues(alpha: 0.4) : c.line,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (actionInfo != null)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: hasQuote || hasText ? 7 : 0,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(actionInfo.icon, size: 11, color: c.accent),
                        const SizedBox(width: 5),
                        Text(
                          _t(actionInfo.label),
                          style: TextStyle(
                            fontFamily: 'NotoSansSC',
                            fontSize: 9.5,
                            fontWeight: FontWeight.w500,
                            color: c.accent,
                          ),
                        ),
                        if (!actionInfo.needsSelection) ...[
                          const SizedBox(width: 6),
                          Text(
                            _t('基于整篇正文'),
                            style: TextStyle(
                              fontFamily: 'NotoSansSC',
                              fontSize: 8.5,
                              color: c.inkMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (hasQuote) _QuoteBlock(text: quote, length: quote.length),
                if (hasQuote && hasText) const SizedBox(height: 7),
                if (hasText)
                  SelectableText(
                    text,
                    style: TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 12.5,
                      height: 1.75,
                      color: error ? c.danger : c.inkSoft,
                    ),
                  ),
                if (busy) ...[
                  const SizedBox(height: 6),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _t('正在思考…'),
                        style: TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: 9.5,
                          color: c.inkMuted,
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: onStop,
                        child: Text(
                          _t('停止'),
                          style: TextStyle(
                            fontFamily: 'NotoSansSC',
                            fontSize: 9.5,
                            color: c.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (interrupted)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _t('已停止'),
                      style: TextStyle(
                        fontFamily: 'NotoSansSC',
                        fontSize: 9,
                        color: c.inkMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (error && onRetry != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: GestureDetector(
                onTap: onRetry,
                child: Text(
                  _t('重试'),
                  style: TextStyle(
                    fontFamily: 'NotoSansSC',
                    fontSize: 10,
                    color: c.accent,
                  ),
                ),
              ),
            ),
          if (actions != null) ...[const SizedBox(height: 4), actions!],
        ],
      ),
    );
  }
}

class _MessageActions extends StatelessWidget {
  const _MessageActions({
    required this.showReplace,
    required this.onReplace,
    required this.onInsert,
    required this.onCopy,
    this.onTitle,
  });

  final bool showReplace;
  final VoidCallback onReplace;
  final VoidCallback onInsert;
  final VoidCallback onCopy;
  final VoidCallback? onTitle;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        if (onTitle != null) ...[
          _MiniAction(label: _t('用作标题'), onTap: onTitle!),
          _MiniAction(label: _t('复制'), onTap: onCopy),
        ] else ...[
          if (showReplace) _MiniAction(label: _t('替换引用'), onTap: onReplace),
          _MiniAction(label: _t('插入'), onTap: onInsert),
          _MiniAction(label: _t('复制'), onTap: onCopy),
        ],
      ],
    );
  }
}

class _MiniAction extends StatelessWidget {
  const _MiniAction({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: c.paper,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: c.line),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'NotoSansSC',
            fontSize: 9,
            color: c.inkMuted,
          ),
        ),
      ),
    );
  }
}

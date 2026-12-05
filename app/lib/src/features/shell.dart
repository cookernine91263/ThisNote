import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../core/brand_icon.dart';
import '../core/i18n.dart';
import '../core/motion.dart';
import '../core/responsive.dart';
import '../core/theme.dart';
import '../core/theme_reveal.dart';
import '../core/ui.dart';
import '../state/app_state.dart';
import '../services/clipboard_image.dart';
import '../services/file_drop.dart';
import 'board/board_page.dart';
import 'calendar_page.dart';
import 'command_palette.dart';
import 'editor/editor_page.dart';
import 'empty_desk.dart';
import 'global_replace_dialog.dart';
import 'mobile_nav.dart';
import 'note_list.dart';
import 'settings_page.dart';
import 'stats_page.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with WindowListener, WidgetsBindingObserver {
  bool _closing = false;
  bool _zen = false;
  bool _zenResetScheduled = false;
  bool _listCollapsed = false;
  int _navigationRequest = 0;
  final _primaryEditorKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) windowManager.addListener(this);
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_onGlobalKey);
    FileDropTarget.install(
      state: context.read<AppState>(),
      onMessage: (message) {
        if (mounted) {
          showToast(context, message, icon: LucideIcons.check);
        }
      },
    );
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onGlobalKey);
    WidgetsBinding.instance.removeObserver(this);
    if (Platform.isWindows) windowManager.removeListener(this);
    FileDropTarget.uninstall();
    super.dispose();
  }

  /// 切后台、失焦前把没落盘的字写下去。手机上被系统回收时，
  /// 900ms 的自动保存防抖很可能还没跑完。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      context.read<AppState>().saveOnDeactivate();
    }
  }

  static const MethodChannel _taskChannel = MethodChannel('thisnote/task');

  /// 返回键走到最外层时退到后台，而不是结束 Activity。
  /// Activity 一结束，Flutter 引擎连同编辑现场一起销毁，再点开就得冷启动。
  /// 搜索、多选、编辑器各有自己的 PopScope，轮不到这里接手。
  @override
  Future<bool> didPopRoute() async {
    if (!mounted || !Platform.isAndroid) return false;
    try {
      await _taskChannel.invokeMethod<void>('moveTaskToBack');
      return true;
    } on PlatformException {
      return false;
    }
  }

  /// 关窗先落盘再销毁，避免最后一句随窗口一起消失。
  @override
  Future<void> onWindowClose() async {
    if (!mounted || _closing) return;
    _closing = true;
    final state = context.read<AppState>();
    try {
      if (await state.closeApp()) {
        await windowManager.destroy();
      } else if (mounted) {
        showToast(context, _t('有改动尚未保存，请先重试'), icon: LucideIcons.alertCircle);
      }
    } catch (error) {
      if (mounted) showToast(context, _t('退出前保存失败：{error}', {'error': error}));
    } finally {
      _closing = false;
    }
  }

  bool _onGlobalKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    // 专注模式里按 Esc 直接退出。弹窗在场时让弹窗先处理 Esc。
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        _zen &&
        !Navigator.of(context, rootNavigator: true).canPop()) {
      _toggleZen();
      return true;
    }
    if (Navigator.of(context, rootNavigator: true).canPop()) return false;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isAltPressed) {
      final state = context.read<AppState>();
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        state.openRelativeNote(1);
        return true;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        state.openRelativeNote(-1);
        return true;
      }
    }
    if (!keyboard.isControlPressed && !keyboard.isMetaPressed) return false;
    // 有弹窗/面板在场时不抢键：否则在标签、链接或 AI 面板里按 Ctrl+N，
    // 会在背后新建笔记并释放当前编辑会话。
    final state = context.read<AppState>();
    if (event.logicalKey == LogicalKeyboardKey.keyK) {
      showCommandPalette(context);
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyN) {
      state.createNote();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyS) {
      state.saveNow();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.tab) {
      state.switchToNextTab(backwards: keyboard.isShiftPressed);
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyW) {
      final id = state.current?.id;
      if (id != null) {
        state.closeTab(id);
        return true;
      }
    }
    final secondary = state.secondarySession;
    final session =
        secondary != null &&
            (secondary.editorFocus.hasFocus || secondary.titleFocus.hasFocus)
        ? secondary
        : state.session;
    if (event.logicalKey == LogicalKeyboardKey.keyV &&
        !keyboard.isShiftPressed) {
      // 剪贴板里只有图片时，Ctrl+V 直接贴图；有文字仍走普通粘贴。
      // 部分输入法会在引擎层拦下 Ctrl+V，这时用工具栏的「粘贴图片」。
      if (session != null &&
          session.editorFocus.hasFocus &&
          ClipboardImage.imageOnly) {
        session.pasteImageFromClipboard();
        return true;
      }
      return false;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyF &&
        !keyboard.isShiftPressed) {
      if (session == null) return false;
      session.openFind();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyH &&
        keyboard.isShiftPressed) {
      showGlobalReplaceDialog(context);
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyH) {
      if (session == null) return false;
      session.openFind(withReplace: true);
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyV &&
        keyboard.isShiftPressed) {
      // 只贴纯文本，去掉网页带来的字体和颜色。
      if (session == null || !session.editorFocus.hasFocus) return false;
      session.pastePlainText();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyF && keyboard.isShiftPressed) {
      _toggleZen();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.comma) {
      _goToView('settings');
      return true;
    }
    return false;
  }

  @override
  void onWindowMaximize() => setState(() {});
  @override
  void onWindowUnmaximize() => setState(() {});

  /// 只有编辑器这几类视图才谈得上「专注」。
  /// 日历、统计、设置都是整页面板，专注模式把它们藏起来只会把导航栏一起藏掉。
  bool _isWritingView(String view) =>
      !const ['calendar', 'stats', 'settings'].contains(view);

  /// 切换视图时同步退出专注，避免从设置/日历进入后再无入口返回。
  ///
  /// 白板是整页画布：进去之前先把编辑器收掉，否则主区仍被编辑器占着。
  Future<void> _goToView(String view) async {
    final request = ++_navigationRequest;
    if (_zen && !_isWritingView(view)) {
      setState(() => _zen = false);
    }
    if (view == 'board') {
      final closed = await context.read<AppState>().closeEditor();
      if (!closed || !mounted || request != _navigationRequest) return;
    }
    context.read<AppState>().setView(view);
  }

  void _toggleZen() {
    final state = context.read<AppState>();
    if (state.current == null) return;
    // 在设置/日历/统计页点「专注」时，先回到当前笔记，再进入专注，
    // 否则侧栏会被隐藏，而眼前仍是设置页，退不出去。
    if (!_isWritingView(state.view)) {
      state.setView('all');
    }
    setState(() => _zen = !_zen);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final view = context.select<AppState, String>((value) => value.view);
    final currentId =
        context.select<AppState, String?>((value) => value.current?.id);
    final hasSecondary = context
        .select<AppState, bool>((value) => value.secondarySession != null);
    final width = MediaQuery.sizeOf(context).width;
    final mobile = Breakpoints.isMobile(width);
    final zen = _zen && currentId != null && _isWritingView(view);
    // 已经离开编辑器（比如从专注模式里按 Ctrl+,）时，把残留的专注状态收回去。
    if (_zen && !zen && !_zenResetScheduled) {
      _zenResetScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _zenResetScheduled = false;
        if (mounted && _zen) setState(() => _zen = false);
      });
    }

    final body = mobile
        ? _MobileShell(state: state, primaryEditorKey: _primaryEditorKey)
        : _desktopShell(state, view, zen, hasSecondary: hasSecondary);
    if (!Platform.isWindows) return body;
    // 专注切换只把标题栏卷起来，不要换掉外层结构。
    // 之前这里直接 `return body`，Material 和 Focus 的类型一变，
    // 整个 Scaffold 连同侧栏、列表都会被卸载重建，_AnimatedWidth 的
    // 收起动画因此变成瞬移。
    return Material(
      child: Column(
        children: [
          ClipRect(
            child: AnimatedAlign(
              duration: Motion.durationOf(context, Motion.base),
              curve: Motion.enter,
              alignment: Alignment.topCenter,
              heightFactor: zen ? 0 : 1,
              child: const WindowTitleBar(),
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget _desktopShell(
    AppState state,
    String view,
    bool zen, {
    required bool hasSecondary,
  }) {
    final showList =
        const ['all', 'time', 'favorites', 'tags', 'trash', 'search']
            .contains(view);
    final writing = showList || (view == 'board' && state.current != null);
    final page = switch (view) {
      'calendar' => const CalendarPage(),
      'stats' => const StatsPage(),
      'settings' => const SettingsPage(),
      'board' when !writing => const BoardPage(),
      _ => const SizedBox.shrink(),
    };
    final listWidth = MediaQuery.sizeOf(context).width < 1100 ? 278.0 : 304.0;
    return Focus(
      autofocus: true,
      child: Scaffold(
        backgroundColor: AppPalette.of(context).paper,
        body: Row(
          children: [
            _AnimatedWidth(
              visible: !zen,
              width: 64,
              child: _Rail(
                zen: zen,
                onPalette: () => showCommandPalette(context),
                onToggleZen: _toggleZen,
                onGo: _goToView,
              ),
            ),
            _AnimatedWidth(
              visible: !zen && showList && !_listCollapsed,
              width: listWidth,
              child: NoteListPanel(
                width: listWidth,
                active: !zen && showList && !_listCollapsed,
                onCollapse: () => setState(() => _listCollapsed = true),
              ),
            ),
            Expanded(
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Offstage(
                      offstage: !writing,
                      child: ExcludeFocus(
                        excluding: !writing,
                        child: TickerMode(
                          enabled: writing,
                          child: _buildWriting(state, zen, hasSecondary: hasSecondary),
                        ),
                      ),
                    ),
                    AnimatedSwitcher(
                      duration: Motion.durationOf(context, Motion.base),
                      switchInCurve: Motion.enter,
                      layoutBuilder: (current, previous) => Stack(
                        fit: StackFit.expand,
                        children: [
                          if (!writing)
                            for (final page in previous)
                              ExcludeSemantics(
                                child: ExcludeFocus(
                                  child: IgnorePointer(child: page),
                                ),
                              ),
                          ?current,
                        ],
                      ),
                      child: KeyedSubtree(
                        key: ValueKey(writing ? 'writing' : view),
                        child: page,
                      ),
                    ),
                    if (!zen && showList)
                      Positioned(
                        left: 0,
                        top: 70,
                        child: IgnorePointer(
                          ignoring: !_listCollapsed,
                          child: AnimatedOpacity(
                            duration: Motion.durationOf(context, Motion.fast),
                            opacity: _listCollapsed ? 1 : 0,
                            child: AnimatedSlide(
                              duration: Motion.durationOf(context, Motion.base),
                              curve: Motion.enter,
                              offset: _listCollapsed
                                  ? Offset.zero
                                  : const Offset(-0.6, 0),
                              child: _CollapsedListHandle(
                                onExpand: () =>
                                    setState(() => _listCollapsed = false),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWriting(
    AppState state,
    bool zen, {
    required bool hasSecondary,
  }) {
    if (state.current != null) {
      final primary = EditorPage(
        key: _primaryEditorKey,
        mobile: false,
        zen: zen,
        onToggleZen: _toggleZen,
      );
      final secondary = state.secondarySession;
      if (hasSecondary && secondary != null && !zen) {
        return Row(
          children: [
            Expanded(child: primary),
            Container(
              width: 1,
              color: AppPalette.of(context).line,
            ),
            Expanded(
              child: EditorPage(
                mobile: false,
                sessionOverride: secondary,
                secondary: true,
                onCloseSecondary: () => state.closeSecondary(),
              ),
            ),
          ],
        );
      }
      return primary;
    }
    if (hasSecondary && state.secondarySession != null && !zen) {
      return EditorPage(
        mobile: false,
        sessionOverride: state.secondarySession,
        secondary: true,
        onCloseSecondary: () => state.closeSecondary(),
      );
    }
    return const EmptyDesk();
  }
}

/// 「笔记」入口只认这几个范围。记住的上次范围如果落在回收站或搜索，
/// 就回到全部，免得点进去是一片空白。
String _noteScope(String lastListView) =>
    const {'all', 'time', 'favorites', 'tags'}.contains(lastListView)
        ? lastListView
        : 'all';

class _MobileShell extends StatefulWidget {
  const _MobileShell({required this.state, required this.primaryEditorKey});

  final AppState state;
  final Key primaryEditorKey;

  @override
  State<_MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<_MobileShell> {
  final Set<int> _visited = {};

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final editing = state.current != null;
    final tab = switch (state.view) {
      'board' => 1,
      'calendar' => 2,
      'stats' => 3,
      'settings' => 4,
      _ => 0,
    };
    if (!editing) _visited.add(tab);
    final pages = [
      SafeArea(
        bottom: false,
        child: NoteListPanel(embedded: true, active: !editing && tab == 0),
      ),
      const BoardPage(),
      const Reveal(fade: false, child: CalendarPage(mobile: true)),
      const Reveal(fade: false, child: StatsPage()),
      const Reveal(fade: false, child: SettingsPage()),
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: editing,
          child: ExcludeFocus(
            excluding: editing,
            child: TickerMode(
              enabled: !editing,
              child: Scaffold(
                backgroundColor: AppPalette.of(context).paper,
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    for (var index = 0; index < pages.length; index++)
                      if (_visited.contains(index))
                        Offstage(
                          key: ValueKey(index),
                          offstage: tab != index,
                          child: TickerMode(
                            enabled: tab == index,
                            child: ExcludeFocus(
                              excluding: tab != index,
                              child: pages[index],
                            ),
                          ),
                        ),
                  ],
                ),
                bottomNavigationBar: LiquidNavBar(
        index: tab,
        items: [
          LiquidNavItem(icon: LucideIcons.notebook, label: _t('笔记')),
          LiquidNavItem(icon: LucideIcons.layoutGrid, label: _t('白板')),
          LiquidNavItem(icon: LucideIcons.calendarDays, label: _t('日历')),
          LiquidNavItem(icon: LucideIcons.chartNoAxesColumn, label: _t('统计')),
          LiquidNavItem(icon: LucideIcons.settings, label: _t('我的')),
        ],
        onTap: (i) {
          switch (i) {
            case 1:
              state.setView('board');
              break;
            case 2:
              state.setView('calendar');
              break;
            case 3:
              state.setView('stats');
              break;
            case 4:
              state.setView('settings');
              break;
            default:
              // 回到上次看的范围（全部 / 时间 / 标签），而不是每次都跳回全部。
              state.setView(_noteScope(state.listView));
          }
        },
      ),
              ),
            ),
          ),
        ),
        if (editing)
          EditorPage(
            key: widget.primaryEditorKey,
            mobile: true,
            onBack: state.closeEditor,
          ),
      ],
    );
  }
}

class _CollapsedListHandle extends StatelessWidget {
  const _CollapsedListHandle({required this.onExpand});
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Tooltip(
      message: _t('展开笔记列表'),
      child: HoverBuilder(
        builder: (context, hovered, t) {
          final borderColor = hovered ? c.lineStrong : c.line;
          final border = BorderSide(color: borderColor);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onExpand,
            child: Container(
              width: 18,
              height: 44,
              decoration: BoxDecoration(
                color: Color.lerp(c.surface, c.surfaceAlt, t)!,
                borderRadius: const BorderRadius.horizontal(
                  right: Radius.circular(8),
                ),
                border: Border(top: border, right: border, bottom: border),
                boxShadow: [
                  BoxShadow(
                    color: c.shadow.withValues(alpha: c.isDark ? 0.45 : 0.12),
                    blurRadius: 10,
                    offset: const Offset(3, 4),
                  ),
                ],
              ),
              child: Icon(
                LucideIcons.panelLeftOpen,
                size: 12,
                color: hovered ? c.accent : c.inkMuted,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _AnimatedWidth extends StatelessWidget {
  const _AnimatedWidth({
    required this.visible,
    required this.width,
    required this.child,
  });
  final bool visible;
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedContainer(
        duration: Motion.durationOf(context, Motion.base),
        curve: Motion.spring,
        width: visible ? width : 0,
        child: OverflowBox(
          alignment: Alignment.centerLeft,
          minWidth: width,
          maxWidth: width,
          child: ExcludeFocus(
            excluding: !visible,
            child: IgnorePointer(
              ignoring: !visible,
              child: TickerMode(enabled: visible, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _Rail extends StatelessWidget {
  const _Rail({
    required this.zen,
    required this.onPalette,
    required this.onToggleZen,
    required this.onGo,
  });

  final bool zen;
  final VoidCallback onPalette;
  final VoidCallback onToggleZen;
  final ValueChanged<String> onGo;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final state = context.read<AppState>();
    final (active, themeMode) = context.select<AppState, (String, ThemeMode)>(
      (state) => (state.view, state.settings.themeMode),
    );
    return Container(
      width: 64,
      decoration: BoxDecoration(
        color: c.paper,
        border: Border(right: BorderSide(color: c.line)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 16),
          Tooltip(
            message: _t('此记 · ThisNote'),
            child: const BrandIcon(size: 32),
          ),
          const SizedBox(height: 20),
          // 全部 / 时间 / 标签 已经是同一个列表页里的范围切换，
          // 侧栏只留一个「笔记」入口，点进去回到上次看的范围。
          _RailItem(
            icon: LucideIcons.notebook,
            label: _t('笔记'),
            active: const {
              'all',
              'time',
              'favorites',
              'tags',
              'search',
            }.contains(active),
            onTap: () => onGo(_noteScope(state.listView)),
          ),
          _RailItem(
            icon: LucideIcons.layoutGrid,
            label: _t('白板'),
            active: active == 'board',
            onTap: () => onGo('board'),
            tooltip: _t('白板 · 全部与各个世界'),
          ),
          _RailItem(
            icon: LucideIcons.calendarDays,
            label: _t('日历'),
            active: active == 'calendar',
            onTap: () => onGo('calendar'),
          ),
          _RailItem(
            icon: LucideIcons.chartNoAxesColumn,
            label: _t('统计'),
            active: active == 'stats',
            onTap: () => onGo('stats'),
          ),
          const Spacer(),
          _RailItem(
            icon: LucideIcons.command,
            label: _t('命令'),
            active: false,
            onTap: onPalette,
            tooltip: _t('命令面板 · Ctrl K'),
          ),
          _RailItem(
            key: const Key('rail-focus'),
            icon: LucideIcons.focus,
            label: _t('专注'),
            active: zen,
            onTap: onToggleZen,
            tooltip: _t('专注模式 · Ctrl Shift F'),
          ),
          _RailItem(
            icon: themeMode == ThemeMode.dark
                ? LucideIcons.moon
                : themeMode == ThemeMode.light
                    ? LucideIcons.sun
                    : LucideIcons.sunMoon,
            label: _t('外观'),
            active: false,
            onTap: () {},
            onTapPosition: (origin) {
              // 外观按钮只在浅色和深色之间来回；正在跟随系统时，
              // 按当下实际的亮暗取反，点一下就是“换个明暗”。
              final next = Theme.of(context).brightness == Brightness.dark
                  ? ThemeMode.light
                  : ThemeMode.dark;
              ThemeReveal.reveal(
                context: context,
                globalOrigin: origin,
                apply: () => state.setThemeMode(next),
              );
            },
            tooltip: _t('切换外观'),
          ),
          _RailItem(
            icon: LucideIcons.trash2,
            label: _t('回收'),
            active: active == 'trash',
            onTap: () => onGo('trash'),
          ),
          _RailItem(
            key: const Key('rail-settings'),
            icon: LucideIcons.settings,
            label: _t('设置'),
            active: active == 'settings',
            onTap: () => onGo('settings'),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.onTapPosition,
    this.tooltip,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onTapPosition;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Tooltip(
        message: tooltip ?? label,
        child: HoverBuilder(
          builder: (context, hovered, t) {
            return GestureDetector(
              onTapUp: onTapPosition == null
                  ? null
                  : (details) => onTapPosition!(details.globalPosition),
              onTap: onTap,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  AnimatedContainer(
                    duration: Motion.durationOf(context, Motion.fast),
                    width: 56,
                    height: 48,
                    margin: const EdgeInsets.only(left: 6),
                    decoration: BoxDecoration(
                      color: active
                          ? c.accentSoft
                          : hovered
                              ? c.surface
                              : Colors.transparent,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          icon,
                          size: 18,
                          color: active
                              ? c.accent
                              : hovered
                                  ? c.ink
                                  : c.inkMuted,
                        ),
                        const SizedBox(height: 3),
                        SizedBox(
                          width: 48,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              label,
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontFamily: 'NotoSansSC',
                                fontSize: 9,
                                height: 1.1,
                                letterSpacing: 0.2,
                                color: active
                                    ? c.accent
                                    : hovered
                                        ? c.inkSoft
                                        : c.inkMuted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedOpacity(
                    duration: Motion.durationOf(context, Motion.fast),
                    opacity: active ? 1 : 0,
                    child: Container(
                      width: 2.5,
                      height: 18,
                      decoration: BoxDecoration(
                        color: c.accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class WindowTitleBar extends StatefulWidget {
  const WindowTitleBar({super.key});

  @override
  State<WindowTitleBar> createState() => _WindowTitleBarState();
}

class _WindowTitleBarState extends State<WindowTitleBar> with WindowListener {
  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    windowManager.isMaximized().then((v) {
      if (mounted) setState(() => _maximized = v);
    });
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() => setState(() => _maximized = true);
  @override
  void onWindowUnmaximize() => setState(() => _maximized = false);

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final current = context.select<AppState, (String, String)?>(
      (state) {
        final note = state.current;
        return note == null ? null : (note.id, note.title.trim());
      },
    );
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: c.paper,
        border: Border(bottom: BorderSide(color: c.line.withValues(alpha: 0.7))),
      ),
      child: Row(
        children: [
          Expanded(
            child: DragToMoveArea(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onDoubleTap: () async {
                  if (await windowManager.isMaximized()) {
                    await windowManager.unmaximize();
                  } else {
                    await windowManager.maximize();
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: Row(
                    children: [
                      const BrandIcon(size: 21),
                      const SizedBox(width: 8),
                      Text(
                        _t('此记'),
                        style: TextStyle(
                          fontFamily: I18n.isEn ? 'NotoSansSC' : 'WenKai',
                          fontSize: 12.5,
                          letterSpacing: I18n.isEn ? 0.4 : 1,
                          color: c.inkSoft,
                        ),
                      ),
                      if (!I18n.isEn) ...[
                        const SizedBox(width: 5),
                        Text(
                          'ThisNote',
                          style: TextStyle(
                            fontFamily: 'NotoSansSC',
                            fontSize: 9,
                            letterSpacing: 0.6,
                            color: c.inkMuted,
                          ),
                        ),
                      ],
                      if (current != null) ...[
                        const SizedBox(width: 14),
                        Container(width: 1, height: 12, color: c.line),
                        const SizedBox(width: 14),
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: Motion.durationOf(context, Motion.fast),
                            child: Text(
                              current.$2.isEmpty ? _t('无题') : current.$2,
                              key: ValueKey(current.$1),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'NotoSansSC',
                                fontSize: 10.5,
                                color: c.inkMuted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          _CaptionButton(
            icon: _maximized ? LucideIcons.minimize : LucideIcons.maximize,
            tooltip: _t(_maximized ? '还原' : '最大化'),
            onTap: () async {
              if (await windowManager.isMaximized()) {
                await windowManager.unmaximize();
              } else {
                await windowManager.maximize();
              }
            },
          ),
          _CaptionButton(
            icon: LucideIcons.minus,
            tooltip: _t('最小化'),
            onTap: () => windowManager.minimize(),
          ),
          _CaptionButton(
            icon: LucideIcons.x,
            tooltip: _t('关闭'),
            close: true,
            onTap: () => windowManager.close(),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}

class _CaptionButton extends StatelessWidget {
  const _CaptionButton({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.close = false,
  });
  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final bool close;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Tooltip(
      message: tooltip ?? '',
      child: HoverBuilder(
        cursor: SystemMouseCursors.click,
        builder: (context, hovered, t) {
          return GestureDetector(
            onTap: onTap,
            child: AnimatedContainer(
              duration: Motion.durationOf(context, Motion.fast),
              width: 44,
              height: 30,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: close && hovered
                    ? const Color(0xFFC24A3A)
                    : hovered
                        ? c.surfaceAlt
                        : Colors.transparent,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Icon(
                icon,
                size: 14,
                color: close && hovered ? Colors.white : c.inkSoft,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 英文文案。键是界面里的中文原文，值是对应的英文。
const Map<String, String> _en = <String, String>{
  '有改动尚未保存，请先重试': 'Some changes could not be saved. Retry before closing.',
  '退出前保存失败：{error}': 'Could not save before closing: {error}',
  // 侧边栏（76px，英文标签尽量不超过 8 个字符）
  '全部': 'All',
  '日历': 'Calendar',
  '标签': 'Tags',
  '统计': 'Stats',
  '命令': 'Cmd K',
  '专注': 'Focus',
  '外观': 'Theme',
  '回收': 'Trash',
  '设置': 'Settings',
  // 移动端底部导航
  '笔记': 'Notes',
  '白板': 'Board',
  '我的': 'Me',
  // 悬停提示
  '此记 · ThisNote': 'ThisNote',
  '白板 · 全部与各个世界': 'Board · all notes and your worlds',
  '命令面板 · Ctrl K': 'Command palette · Ctrl K',
  '专注模式 · Ctrl Shift F': 'Focus mode · Ctrl Shift F',
  '切换外观': 'Toggle appearance',
  '展开笔记列表': 'Show note list',
  '收起笔记列表': 'Hide note list',
  // 标题栏
  '此记': 'ThisNote',
  '无题': 'Untitled',
  '还原': 'Restore',
  '最大化': 'Maximize',
  '最小化': 'Minimize',
  '关闭': 'Close',
};

String _t(String zh, [Map<String, Object?>? args]) => tr(zh, args, _en);



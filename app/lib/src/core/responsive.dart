import 'package:flutter/widgets.dart';

/// 界面断点。
///
/// 只有一个真正改变布局的断点：窗口宽度落进手机区间，整个应用换成手机界面
/// （底部导航 + 单栏）。其余宽度都算桌面，只是白板这类大画布会在窄窗口下
/// 收起次要控件。
class Breakpoints {
  /// 手机界面上限。常见手机横竖屏都在这个宽度以内。
  static const double mobile = 900;

  /// 窄桌面：白板工具栏只留图标、右侧文章库改成浮层。
  static const double compact = 1240;

  static bool isMobile(double width) => width < mobile;

  static bool isCompact(double width) => width < compact;
}

bool isMobileContext(BuildContext context) =>
    Breakpoints.isMobile(MediaQuery.sizeOf(context).width);

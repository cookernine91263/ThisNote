import 'package:flutter/material.dart';

/// 全站动效语言：短、克制、有回弹，但不喧宾夺主。
class Motion {
  static const fast = Duration(milliseconds: 120);
  static const base = Duration(milliseconds: 180);
  static const slow = Duration(milliseconds: 440);
  static const page = Duration(milliseconds: 180);
  static const breathe = Duration(milliseconds: 2400);

  static Duration durationOf(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;

  static const enter = Curves.easeOutCubic;
  static const exit = Curves.easeInCubic;
  static const spring = Cubic(0.16, 1.0, 0.3, 1.0);
  static const softSpring = Cubic(0.22, 0.9, 0.24, 1.0);
}

/// 页面级淡入 + 上浮
class Reveal extends StatelessWidget {
  const Reveal({
    required this.child,
    super.key,
    this.delay = Duration.zero,
    this.duration = Motion.page,
    this.offset = 14,
    this.fade = true,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;
  final double offset;

  /// 外层已经在做淡入淡出时关掉它，只留上浮，避免两层透明度相乘把画面压暗。
  final bool fade;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration + delay,
      curve: Interval(
        delay.inMilliseconds / (duration.inMilliseconds + delay.inMilliseconds),
        1,
        curve: Motion.enter,
      ),
      builder: (context, t, child) => Opacity(
        opacity: fade ? t.clamp(0, 1) : 1,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * offset),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// 数字滚动（用于字数、统计）
class RollingNumber extends StatelessWidget {
  const RollingNumber(
    this.value, {
    super.key,
    this.style,
    this.duration = const Duration(milliseconds: 700),
    this.suffix = '',
  });

  final int value;
  final TextStyle? style;
  final Duration duration;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return Text('$value$suffix', style: style);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: duration,
      curve: Motion.enter,
      builder: (context, v, _) => Text(
        '${v.round()}$suffix',
        style: style,
      ),
    );
  }
}

/// 极轻的呼吸动画，用于状态点
class BreathingDot extends StatefulWidget {
  const BreathingDot({
    required this.color,
    super.key,
    this.size = 6,
    this.active = true,
  });

  final Color color;
  final double size;
  final bool active;

  @override
  State<BreathingDot> createState() => _BreathingDotState();
}

class _BreathingDotState extends State<BreathingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.breathe,
  );

  late final _opacity = Tween<double>(begin: 0.35, end: 0.95)
      .chain(CurveTween(curve: Curves.easeInOut))
      .animate(_c);
  bool _animated = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  void _syncAnimation() {
    final animate = widget.active && !MediaQuery.disableAnimationsOf(context);
    if (_animated == animate) return;
    _animated = animate;
    if (animate) {
      _c.repeat(reverse: true);
    } else {
      _c.stop();
    }
  }

  @override
  void didUpdateWidget(covariant BreathingDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _animated ? _opacity : const AlwaysStoppedAnimation(1),
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: widget.color,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

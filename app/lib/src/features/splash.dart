import 'package:flutter/material.dart';

import '../core/brand_icon.dart';
import '../core/i18n.dart';
import '../core/motion.dart';
import '../core/theme.dart';

/// 文案以中文为源，英文放在 [_en] 里。
const Map<String, String> _en = <String, String>{
  '此记': 'ThisNote',
  '正在展开纸页': 'Unfolding the page',
};

String _t(String zh, [Map<String, Object?>? args]) => tr(zh, args, _en);

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final curve = CurvedAnimation(parent: _c, curve: Motion.spring);
    return Scaffold(
      backgroundColor: c.paper,
      body: Center(
        child: FadeTransition(
          opacity: _c,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ScaleTransition(
                scale: Tween(begin: 0.82, end: 1.0).animate(curve),
                child: const BrandIcon(size: 56),
              ),
              const SizedBox(height: 22),
              Text(
                _t('此记'),
                style: TextStyle(
                  fontFamily: I18n.isEn ? 'NotoSansSC' : 'WenKai',
                  fontSize: 28,
                  fontWeight: I18n.isEn ? FontWeight.w600 : null,
                  letterSpacing: I18n.isEn ? 1.2 : 6,
                  color: c.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _t('正在展开纸页'),
                style: TextStyle(
                  fontFamily: 'NotoSansSC',
                  fontSize: 11.5,
                  letterSpacing: I18n.isEn ? 0.6 : 2,
                  color: c.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

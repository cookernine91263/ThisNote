import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/brand_icon.dart';
import 'core/theme.dart';
import 'core/i18n.dart';
import 'core/motion.dart';
import 'core/theme_reveal.dart';
import 'features/lock_screen.dart';
import 'features/onboarding.dart';
import 'features/recovery_screen.dart';
import 'features/shell.dart';
import 'features/splash.dart';
import 'state/app_state.dart';

class ThisNoteApp extends StatelessWidget {
  const ThisNoteApp({super.key});

  @override
  Widget build(BuildContext context) {
    final config = context.select<AppState,
        (ThemeMode, String, double, String, bool)>(
      (state) => (
        state.settings.themeMode,
        state.settings.language,
        state.settings.uiScale,
        state.settings.accent,
        state.ready,
      ),
    );
    final lang = AppLang.fromCode(config.$2);
    // 界面字号只走 textScaler，主题里的字号保持 1.0，避免双重放大。
    final scale = config.$3.clamp(0.9, 1.15);
    return ValueListenableBuilder<bool>(
      valueListenable: ThemeReveal.revealing,
      builder: (context, revealing, _) => RepaintBoundary(
        key: ThemeReveal.rootKey,
        child: MaterialApp(
          title: lang == AppLang.en ? 'ThisNote' : '此记 · ThisNote',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(
            Brightness.light,
            1.0,
            accent: config.$4,
          ),
          darkTheme: AppTheme.build(
            Brightness.dark,
            1.0,
            accent: config.$4,
          ),
          themeMode: config.$1,
          // 圆孔揭示自己负责这次过渡；再叠一层颜色渐变，
          // 圆孔边缘就会透出还没稳定的颜色。
          themeAnimationDuration:
              revealing || MediaQuery.maybeDisableAnimationsOf(context) == true
                  ? Duration.zero
                  : Motion.base,
          locale: lang.locale,
          supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          scrollBehavior: const _AppScrollBehavior(),
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(
                textScaler: scale == 1
                    ? media.textScaler
                    : _AppTextScaler(media.textScaler, scale),
              ),
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  statusBarIconBrightness:
                      Theme.of(context).brightness == Brightness.dark
                          ? Brightness.light
                          : Brightness.dark,
                  systemNavigationBarColor: AppPalette.of(context).paper,
                  systemNavigationBarIconBrightness:
                      Theme.of(context).brightness == Brightness.dark
                          ? Brightness.light
                          : Brightness.dark,
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (Platform.isWindows || Platform.isAndroid)
                      _NativeIconSync(ready: config.$5, child: child!)
                    else
                      child!,
                    ThemeReveal.overlay(),
                  ],
                ),
              ),
            );
          },
          home: const _AppGate(),
        ),
      ),
    );
  }
}

class _NativeIconSync extends StatefulWidget {
  const _NativeIconSync({required this.ready, required this.child});

  final bool ready;
  final Widget child;

  @override
  State<_NativeIconSync> createState() => _NativeIconSyncState();
}

class _NativeIconSyncState extends State<_NativeIconSync> {
  static const _channel = MethodChannel('thisnote/brand');
  Brightness? _brightness;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    // Wait for saved settings before switching the system-facing icon.
    if (widget.ready && _brightness != brightness) {
      _brightness = brightness;
      unawaited(_updateIcon(brightness));
    }
    return widget.child;
  }

  Future<void> _updateIcon(Brightness brightness) async {
    try {
      await _channel.invokeMethod<void>('setDark', brightness == Brightness.dark);
    } on MissingPluginException {
      // Widget tests run without the native host.
    } on PlatformException catch (error) {
      debugPrint('Could not update the ThisNote icon: ${error.message}');
    }
  }
}

class _AppTextScaler extends TextScaler {
  const _AppTextScaler(this.system, this.preference);

  final TextScaler system;
  final double preference;

  @override
  double scale(double fontSize) => system.scale(fontSize) * preference;

  @override
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) =>
      other is _AppTextScaler &&
      other.system == system &&
      other.preference == preference;

  @override
  int get hashCode => Object.hash(system, preference);
}

class _AppGate extends StatelessWidget {
  const _AppGate();

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final gate = context.select<AppState,
        (String?, bool, bool, bool, bool)>(
      (value) => (
        value.startupError,
        value.ready,
        value.locked,
        value.settings.onboardingDone,
        value.pendingRecovery.isNotEmpty,
      ),
    );
    if (gate.$1 != null) return _StartupErrorScreen(error: gate.$1!);
    if (!gate.$2) return const SplashScreen();
    if (gate.$3) return const LockScreen();
    if (!gate.$4) return const OnboardingScreen();
    if (gate.$5) return RecoveryScreen(state: state);
    return const AppShell();
  }
}

class _StartupErrorScreen extends StatelessWidget {
  const _StartupErrorScreen({required this.error});
  final String error;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Scaffold(
      backgroundColor: c.paper,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const BrandIcon(size: 44),
                const SizedBox(height: 18),
                Text(
                  tr('暂时打不开这张纸'),
                  style: TextStyle(
                    fontFamily: 'WenKai',
                    fontSize: 24,
                    color: c.ink,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  tr('数据目录可能被占用或没有写入权限。你的文字不会被删除。'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'NotoSansSC',
                    fontSize: 12,
                    height: 1.8,
                    color: c.inkSoft,
                  ),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  error,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10,
                    color: c.inkMuted,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: c.ink,
                    foregroundColor: c.paper,
                  ),
                  onPressed: () => context.read<AppState>().retryInit(),
                  child: Text(tr('重试')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        ...super.dragDevices,
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
      };

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) =>
      child;
}

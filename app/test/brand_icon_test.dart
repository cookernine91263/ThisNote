import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:this_note/src/app.dart';
import 'package:this_note/src/core/brand_icon.dart';
import 'package:this_note/src/data/repository.dart';
import 'package:this_note/src/state/app_state.dart';

void main() {
  testWidgets('fresh install uses the light icon, then follows app brightness',
      (tester) async {
    const channel = MethodChannel('thisnote/brand');
    final nativeUpdates = <bool>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'setDark');
      nativeUpdates.add(call.arguments as bool);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final platform = tester.platformDispatcher;
    platform.platformBrightnessTestValue = Brightness.dark;
    addTearDown(platform.clearPlatformBrightnessTestValue);

    final directory = Directory.systemTemp.createTempSync('thisnote-brand-');
    final state = AppState(store: NoteStore(rootOverride: directory.path));
    addTearDown(() {
      state.dispose();
      directory.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: state, child: const ThisNoteApp()),
    );
    expect(nativeUpdates, isEmpty);

    await tester.runAsync(state.init);
    await tester.pumpAndSettle();
    final icon = find.descendant(
      of: find.byType(BrandIcon),
      matching: find.byType(Image),
    );
    String iconAsset() =>
        (tester.widget<Image>(icon).image as AssetImage).assetName;

    expect(iconAsset(), 'assets/brand/icon_256.png');

    await tester.runAsync(() => state.setThemeMode(ThemeMode.dark));
    await tester.pumpAndSettle();
    expect(iconAsset(), 'assets/brand/icon_dark_256.png');

    await tester.runAsync(() => state.setThemeMode(ThemeMode.system));
    await tester.pumpAndSettle();
    expect(iconAsset(), 'assets/brand/icon_dark_256.png');
    platform.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(iconAsset(), 'assets/brand/icon_256.png');

    if (Platform.isWindows || Platform.isAndroid) {
      expect(nativeUpdates, [false, true, false]);
    }
  });
}

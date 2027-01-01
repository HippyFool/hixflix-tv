import 'package:custom_tv_text_field/custom_tv_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/hixflix/home_screen.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(GetIt.instance.reset);

  Future<List<String?>> open(WidgetTester t, KeyboardStyle style) async {
    t.view
      ..physicalSize = const Size(960, 540)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    final prefs = GetIt.instance.registerSingleton(UserPreferences(store));
    await prefs.set(UserPreferences.keyboardStyle, style);
    final got = <String?>[];
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () async => got.add(
              await showDialog<String>(
                context: c,
                builder: (_) => const HixflixTyping(label: 'Search', value: '', kind: 'text'),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    return got;
  }

  Future<void> press(WidgetTester t, LogicalKeyboardKey k) async {
    await t.sendKeyEvent(k);
    await t.pump(const Duration(milliseconds: 300));
  }

  testWidgets('words typed with the remote come back', (t) async {
    final got = await open(t, KeyboardStyle.docked);
    await press(t, LogicalKeyboardKey.select);
    for (var i = 0; i < 10; i++) {
      await press(t, LogicalKeyboardKey.arrowRight);
    }
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.select);
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(got, ['q']);
    expect(find.byType(HixflixTyping), findsNothing);
  });

  testWidgets('so do words from the TV\'s own keyboard', (t) async {
    final got = await open(t, KeyboardStyle.native);
    await t.enterText(find.byType(EditableText), 'heat');
    await t.testTextInput.receiveAction(TextInputAction.search);
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(got, ['heat']);
  });

  testWidgets('Back closes the keyboard and changes nothing', (t) async {
    final got = await open(t, KeyboardStyle.docked);
    Navigator.of(t.element(find.byType(HixflixTyping))).pop();
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(got, [null]);
  });
}

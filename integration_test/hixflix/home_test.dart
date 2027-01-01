// Works the pretend HixFlix page in mock_hixflix.py with the remote's keys, in the emulator's real web engine.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:moonfin/di/injection.dart';
import 'package:moonfin/hixflix/home_screen.dart';
import 'package:moonfin/hixflix/remote.dart';
import 'package:moonfin/hixflix/sport_api.dart';
import 'package:moonfin/hixflix/sport_player_screen.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/playback/media3_player_backend.dart';
import 'package:moonfin/ui/navigation/route_lifecycle_observer.dart';

const _mock = 'http://10.0.2.2:8123';

class _Store implements SportSessionStore {
  String? cookie;
  @override
  Future<String?> read() async => cookie;
  @override
  Future<void> write(String? c) async => cookie = c;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the HixFlix page works with the remote', (t) async {
    MediaKit.ensureInitialized();
    await configureDependencies();
    final api = SportApi(store: _Store(), baseUrl: _mock), played = <String>[];
    await api.signIn('test', 'test');

    Future<void> settle(int seconds) async {
      final end = DateTime.now().add(Duration(seconds: seconds));
      while (DateTime.now().isBefore(end)) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> until(bool Function() done, String what, {int seconds = 45}) async {
      for (var i = 0; i < seconds && !done(); i++) {
        await settle(1);
      }
      expect(done(), isTrue, reason: what);
    }

    Future<void> press(LogicalKeyboardKey key) async {
      await t.sendKeyEvent(key);
      await settle(2);
    }

    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        navigatorObservers: [routeLifecycleObserver],
        home: HixflixHomeScreen(api: api, url: '$_mock/', userName: 'test', onPlay: (id) async => played.add(id)),
      ),
    );
    // The first page on a cold emulator takes a while. The logo goes once it's there.
    await until(() => find.byType(Image).evaluate().isEmpty, 'the page never opened', seconds: 60);
    await settle(3);

    await press(LogicalKeyboardKey.select);
    await until(() => played.isNotEmpty, 'OK on Play did nothing');
    expect(played, ['film1']);

    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.select);
    await until(() => find.byType(SportPlayerScreen).evaluate().isNotEmpty, 'the channel never opened');
    await until(() => GetIt.instance<Media3PlayerBackend>().isPlaying, 'the channel never played', seconds: 60);
    Navigator.of(t.element(find.byType(SportPlayerScreen))).pop();
    await settle(4);

    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.select);
    await until(() => find.byType(HixflixTyping).evaluate().isNotEmpty, 'the keyboard never opened');
    await settle(3);
    // The highlight starts on Q. Search is at the right, under Delete.
    await press(LogicalKeyboardKey.select);
    for (var i = 0; i < 10; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settle(1);
    }
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.select);
    await until(() => find.byType(HixflixTyping).evaluate().isEmpty, 'the keyboard never closed');
    await settle(3);
    final said = await (await (await HttpClient().getUrl(Uri.parse('$_mock/api/said'))).close()).transform(utf8.decoder).join();
    expect(jsonDecode(said), contains('q'));

    // A channel sent from a phone opens by itself, changes, and stops.
    HixflixRemote.take({'ItemType': 'HixFlixChannel', 'ItemId': 'ts'});
    await until(() => find.byType(SportPlayerScreen).evaluate().isNotEmpty, 'the phone\'s channel never opened');
    await until(() => GetIt.instance<Media3PlayerBackend>().isPlaying, 'the phone\'s channel never played', seconds: 60);
    HixflixRemote.take({'ItemType': 'HixFlixChannel', 'ItemId': 'hls'});
    await settle(2);
    expect(find.text('Test HLS'), findsWidgets);
    await until(() => GetIt.instance<Media3PlayerBackend>().isPlaying, 'the phone\'s second channel never played', seconds: 60);
    HixflixRemote.take({'ItemType': 'HixFlixChannel', 'ItemId': ''});
    await until(() => find.byType(SportPlayerScreen).evaluate().isEmpty, 'the phone\'s Stop did nothing');
    await settle(2);

    // Back goes to the menu, and then asks about leaving.
    final navigator = Navigator.of(t.element(find.byType(HixflixHomeScreen)));
    await navigator.maybePop();
    await settle(2);
    expect(find.text('Exit'), findsNothing);
    await navigator.maybePop();
    await settle(3);
    expect(find.text('Exit'), findsWidgets);
    debugPrint('HIXFLIX CHECK: the page, Play, a channel, typing, a phone and Back all work');
  });
}

// Plays the pretend channels in mock_hixflix.py through the real Android player, on an emulator.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:moonfin/di/injection.dart';
import 'package:moonfin/hixflix/sport_api.dart';
import 'package:moonfin/hixflix/sport_player_screen.dart';
import 'package:moonfin/hixflix/sport_screen.dart';
import 'package:moonfin/playback/media3_player_backend.dart';

class _Store implements SportSessionStore {
  String? cookie;
  @override
  Future<String?> read() async => cookie;
  @override
  Future<void> write(String? c) async => cookie = c;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('both kinds of channel play, and Down changes between them', (t) async {
    MediaKit.ensureInitialized();
    await configureDependencies();
    final api = SportApi(store: _Store(), baseUrl: 'http://10.0.2.2:8123');
    await api.signIn('test', 'test');

    Future<void> settle(Duration d) async {
      final end = DateTime.now().add(d);
      while (DateTime.now().isBefore(end)) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> expectPlaying(String what) async {
      final player = GetIt.instance<Media3PlayerBackend>();
      for (var i = 0; i < 60 && !player.isPlaying; i++) {
        await settle(const Duration(seconds: 1));
      }
      expect(player.isPlaying, isTrue, reason: '$what never started');
      // A live position is counted from the start of a window that keeps sliding, so it also jumps back. Add up only the steps forward.
      var played = Duration.zero, last = player.position;
      final sub = player.positionStream.listen((p) {
        final step = p - last;
        last = p;
        if (step > Duration.zero && step < const Duration(seconds: 2)) played += step;
      });
      await settle(const Duration(seconds: 20));
      await sub.cancel();
      debugPrint('HIXFLIX CHECK: $what played ${played.inMilliseconds} ms in 20 s');
      expect(played, greaterThan(const Duration(seconds: 12)), reason: '$what didn\'t keep playing');
      for (var i = 0; i < 5 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
        await settle(const Duration(seconds: 1));
      }
      expect(find.byType(CircularProgressIndicator), findsNothing);
    }

    await t.pumpWidget(MaterialApp(home: HixflixSportScreen(api: api)));
    await settle(const Duration(seconds: 4));
    expect(find.text('Test HLS'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await settle(const Duration(seconds: 2));
    expect(find.byType(SportPlayerScreen), findsOneWidget);
    await expectPlaying('HLS');

    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(const Duration(seconds: 3));
    expect(find.text('Test TS'), findsWidgets);
    await expectPlaying('MPEG-TS');
  });
}

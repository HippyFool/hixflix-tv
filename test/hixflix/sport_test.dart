import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/hixflix/remote.dart';
import 'package:moonfin/hixflix/sport_api.dart';
import 'package:moonfin/hixflix/sport_player_screen.dart';
import 'package:moonfin/hixflix/sport_screen.dart';

class MemoryStore implements SportSessionStore {
  String? cookie;
  @override
  Future<String?> read() async => cookie;
  @override
  Future<void> write(String? c) async => cookie = c;
}

Map<String, Object?> channelJson(String id, {String type = 'hls'}) {
  final now = DateTime.now().toUtc();
  String at(int m) => now.add(Duration(minutes: m)).toIso8601String();
  return {
    'id': id, 'name': 'Channel $id', 'type': type, 'logo': null,
    'programs': [
      {'title': 'Cricket $id', 'sub': 'Perth v Brisbane', 'start': at(-30), 'stop': at(30)},
      {'title': 'News $id', 'sub': '', 'start': at(30), 'stop': at(60)},
    ],
  };
}

class FakeApi extends SportApi {
  FakeApi() : super(store: MemoryStore());
  bool signedIn = true;
  Object? playFails;
  final asked = <String>[];
  @override
  Future<void> signIn(String u, String p) async {
    if (p != 'right') throw const SportProblem('That username or password is not right.');
    signedIn = true;
  }

  @override
  Future<bool> signInWithTv(Future<bool> Function(String code) approve) async => signedIn = await approve('1');

  @override
  Future<List<SportChannel>> channels() async {
    if (!signedIn) throw const SportSignedOut();
    return [for (final id in ['a', 'b', 'c']) SportChannel.fromJson(channelJson(id))!];
  }

  @override
  Future<String> playUrl(String id) async {
    asked.add(id);
    if (playFails != null) throw playFails!;
    return 'https://x/$id';
  }
}

class FakePlayer implements SportPlayer {
  final playingC = StreamController<bool>.broadcast(sync: true);
  final bufferingC = StreamController<bool>.broadcast(sync: true);
  final droppedC = StreamController<void>.broadcast(sync: true);
  final played = <String>[];
  int stops = 0;
  @override
  Widget view() => const SizedBox.expand();
  @override
  Stream<bool> get playing => playingC.stream;
  @override
  Stream<bool> get buffering => bufferingC.stream;
  @override
  Stream<void> get dropped => droppedC.stream;
  @override
  Future<void> prepare() async {}
  @override
  Future<void> play(String url, SportChannel c) async => played.add('$url ${c.container}');
  @override
  Future<void> stop() async => stops++;
  void good() {
    playingC.add(true);
    bufferingC.add(false);
  }
}

void main() {
  group('talking to HixFlix', () {
    late HttpServer server;
    late MemoryStore store;
    late SportApi api;
    final seen = <String>[];
    var expired = false;

    setUp(() async {
      HttpOverrides.global = null;
      expired = false;
      seen.clear();
      server = await HttpServer.bind('127.0.0.1', 0);
      server.listen((q) async {
        final body = await utf8.decodeStream(q);
        seen.add('${q.method} ${q.uri} ${q.headers.value('cookie')} ${q.headers.value('x-hixflix')}');
        void send(int code, Object o) {
          q.response.statusCode = code;
          q.response.headers.contentType = ContentType.json;
          q.response.write(jsonEncode(o));
          q.response.close();
        }

        if (q.uri.path == '/api/login') {
          if ((jsonDecode(body) as Map)['password'] != 'right') return send(401, {'error': 'Not right.'});
          q.response.headers.add('set-cookie', 'hixflix_sid=abc; Path=/; HttpOnly; Secure');
          return send(200, {'name': 'Patrick'});
        }
        if (q.uri.path == '/api/tv/server') return send(200, {'jellyfin': 'https://movies.example'});
        if (q.uri.path == '/api/tv/login/start') return send(200, {'id': 'i1', 'code': '246810'});
        if (q.uri.path == '/api/tv/login/finish') {
          if ((jsonDecode(body) as Map)['id'] != 'i1') return send(400, {'error': 'Ran out.'});
          q.response.headers.add('set-cookie', 'hixflix_sid=abc; Path=/; HttpOnly; Secure');
          return send(200, {'name': 'Patrick'});
        }
        if (expired || q.headers.value('cookie') != 'hixflix_sid=abc') return send(401, {'error': 'not logged in'});
        if (q.uri.path == '/api/sport/channels') {
          return send(200, {'channels': [channelJson('7', type: 'mpegts'), {'name': 'no id'}, 5], 'problems': []});
        }
        send(200, {'url': 'https://sport/x?id=${q.uri.queryParameters['id']}'});
      });
      store = MemoryStore();
      api = SportApi(store: store, baseUrl: 'http://127.0.0.1:${server.port}');
    });
    tearDown(() => server.close(force: true));

    test('needs a sign-in, then keeps the session and not the password', () async {
      await expectLater(api.channels(), throwsA(isA<SportSignedOut>()));
      expect(seen, isEmpty);
      await expectLater(api.signIn('patrick', 'wrong'), throwsA(isA<SportProblem>().having((e) => e.message, 'message', 'Not right.')));
      await api.signIn(' patrick ', 'right');
      expect(store.cookie, 'hixflix_sid=abc');
      final c = (await api.channels()).single;
      expect((c.id, c.container), ('7', 'ts'));
      expect(c.nowAt(DateTime.now())!.title, 'Cricket 7');
      expect(c.nextAt(DateTime.now())!.title, 'News 7');
      expect(await api.playUrl('7'), 'https://sport/x?id=7');
      expect(seen.last, 'GET /api/sport/play?id=7 hixflix_sid=abc 1');
    });

    test('the TV can sign itself in with a code, and nothing is kept if it doesn\'t approve', () async {
      expect(await api.movieServer(), 'https://movies.example');
      expect(await api.signInWithTv((_) async => false), isFalse);
      expect(await api.signInWithTv((_) async => throw StateError('offline')), isFalse);
      expect(store.cookie, isNull);
      expect(seen.where((s) => s.contains('finish')), isEmpty);
      String? approved;
      expect(await api.signInWithTv((code) async => (approved = code) == '246810'), isTrue);
      expect((approved, store.cookie), ('246810', 'hixflix_sid=abc'));
      expect(await api.channels(), hasLength(1));
    });

    test('a session kept from last time is used, and forgotten once it runs out', () async {
      store.cookie = 'hixflix_sid=abc';
      expect(await api.channels(), hasLength(1));
      expired = true;
      await expectLater(api.channels(), throwsA(isA<SportSignedOut>()));
      expect(store.cookie, isNull);
    });
  });

  Future<(FakeApi, FakePlayer)> openPlayer(WidgetTester t, {int at = 0, FakeApi? fake}) async {
    final api = fake ?? FakeApi(), player = FakePlayer(), channels = await api.channels();
    await t.pumpWidget(MaterialApp(home: SportPlayerScreen(api: api, channels: channels, startIndex: at, player: player)));
    await t.pump();
    await t.pump();
    return (api, player);
  }

  testWidgets('Up and Down change channel, going round at the ends, and leaving stops it', (t) async {
    final (_, player) = await openPlayer(t);
    expect(player.played, ['https://x/a hls']);
    expect(find.text('Channel a'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(player.played.skip(1), ['https://x/c hls', 'https://x/a hls', 'https://x/b hls']);
    player.good();
    await t.pump(const Duration(seconds: 6));
    expect(find.text('Channel b'), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await t.pump();
    expect(find.text('Channel b'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    expect(player.stops, 1);
  });

  testWidgets('a phone changes the channel and closes it, and it stops only once', (t) async {
    expect(HixflixRemote.take({'ItemType': 'Movie', 'ItemId': 'x'}), isFalse);
    final asked = <String>[], sub = HixflixRemote.channels.listen(asked.add);
    expect(HixflixRemote.take({'ItemType': 'HixFlixChannel', 'ItemId': 'b'}), isTrue);
    final api = FakeApi(), player = FakePlayer(), channels = await api.channels(), nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(MaterialApp(navigatorKey: nav, home: const Text('home')));
    expect(HixflixRemote.closeSport, isNull);
    nav.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => SportPlayerScreen(api: api, channels: channels, startIndex: 0, player: player)),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(asked, ['b']);
    expect(HixflixRemote.changeSport!('b'), isTrue);
    await t.pump();
    expect(HixflixRemote.changeSport!('b'), isTrue);
    expect(HixflixRemote.changeSport!('gone'), isFalse);
    await t.pump();
    expect(player.played, ['https://x/a hls', 'https://x/b hls']);
    expect(HixflixRemote.closeSport!(), isTrue);
    expect(player.stops, 1);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('home'), findsOneWidget);
    expect(player.stops, 1);
    expect(HixflixRemote.closeSport, isNull);
    unawaited(sub.cancel());
  });

  testWidgets('a dropped channel comes back by itself, and says so if it never does', (t) async {
    final (api, player) = await openPlayer(t);
    player.good();
    player.droppedC.add(null);
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(player.played, hasLength(2));
    player.good();
    await t.pump(const Duration(seconds: 31));
    for (final s in [1, 3, 6, 12]) {
      player.droppedC.add(null);
      await t.pump(Duration(seconds: s));
      await t.pump();
    }
    expect(player.played, hasLength(6));
    player.droppedC.add(null);
    await t.pump();
    expect(find.textContaining('isn\'t playing right now'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await t.pump();
    expect(player.played, hasLength(7));
    expect(api.asked, hasLength(7));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a channel that never starts is tried again', (t) async {
    final (_, player) = await openPlayer(t);
    await t.pump(const Duration(seconds: 25));
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(player.played, hasLength(2));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the Home button lets go of the channel and coming back picks it up', (t) async {
    final (_, player) = await openPlayer(t);
    player.good();
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    expect(player.stops, 1);
    await t.pump(const Duration(minutes: 2));
    expect(player.played, hasLength(1));
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
    expect(player.played, hasLength(2));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a signed-out page signs itself in, and asks for the password only if that fails', (t) async {
    for (final ok in [true, false]) {
      var asked = 0;
      await t.pumpWidget(MaterialApp(
        home: HixflixSportScreen(key: ValueKey(ok), api: FakeApi()..signedIn = false, approve: (_) async {
          asked++;
          return ok;
        }),
      ));
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      expect(asked, 1);
      expect(find.text('Channel a'), ok ? findsOneWidget : findsNothing);
      expect(find.text('Sign in to Sport'), ok ? findsNothing : findsOneWidget);
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the page lists channels with what\'s on, and the remote opens one', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    int? opened;
    await t.pumpWidget(MaterialApp(home: HixflixSportScreen(api: FakeApi(), playerBuilder: (_, i) { opened = i; return const Text('player'); })));
    await t.pump();
    await t.pump();
    expect(find.text('Cricket a: Perth v Brisbane'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump(const Duration(milliseconds: 200));
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await t.pumpAndSettle();
    expect(opened, 1);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}

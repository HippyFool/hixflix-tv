import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/hixflix/play_target.dart';
import 'package:moonfin/hixflix/sport_api.dart';
import 'package:server_core/server_core.dart';

Map<String, dynamic> item(String id, String type, {int ticks = 0, bool played = false, String? show}) => {
  'Id': id, 'Type': type, 'SeriesId': ?show,
  'UserData': {'PlaybackPositionTicks': ticks, 'Played': played},
};

class FakeItems implements ItemsApi {
  final items = <String, Map<String, dynamic>>{};
  List<Map<String, dynamic>> episodes = [], nextUp = [];

  @override
  Future<Map<String, dynamic>> getItem(String itemId, {String? mediaSourceId, String? fields}) async => items[itemId]!;

  @override
  Future<Map<String, dynamic>> getEpisodes(String seriesId, {String? seasonId, String? fields}) async => {
    'Items': [for (final e in episodes) if (seasonId == null || '${e['Id']}'.startsWith(seasonId)) e],
  };

  @override
  dynamic noSuchMethod(Invocation i) => i.memberName == #getNextUp ? Future.value({'Items': nextUp}) : super.noSuchMethod(i);
}

void main() {
  final api = FakeItems();
  setUp(() {
    api.items
      ..clear()
      ..addAll({
        'film': item('film', 'Movie', ticks: 500),
        'seen': item('seen', 'Movie', ticks: 500, played: true),
        'show': item('show', 'Series'),
        's2': item('s2', 'Season', show: 'show'),
        's1e2': item('s1e2', 'Episode', ticks: 70, show: 'show'),
        'person': item('person', 'Person'),
      });
    api.episodes = [
      item('s1e1', 'Episode', played: true),
      item('s1e2', 'Episode', ticks: 70),
      {...item('s1e3', 'Episode'), 'LocationType': 'Virtual'},
      item('s2e1', 'Episode'),
    ];
    api.nextUp = [];
  });

  Future<(List<String>, int)> target(String id) async {
    final t = await findPlayTarget(api, id);
    return (t.ids, t.ticks);
  }

  test('a movie carries on, unless it was finished', () async {
    final a = await target('film'), b = await target('seen');
    expect(a.$1, ['film']);
    expect(a.$2, 500);
    expect(b.$2, 0);
  });

  test('an episode carries on and the ones after it follow, leaving out missing ones', () async {
    final t = await target('s1e2');
    expect(t.$1, ['s1e2', 's2e1']);
    expect(t.$2, 70);
  });

  test('a show starts at what\'s next, or else the first one not seen', () async {
    expect((await target('show')).$1, ['s1e2', 's2e1']);
    api.nextUp = [item('s2e1', 'Episode', ticks: 9)];
    final t = await target('show');
    expect(t.$1, ['s2e1']);
    expect(t.$2, 9);
    expect((await target('s2')).$1, ['s2e1']);
  });

  test('a show with nothing in it, or something that can\'t play, says so', () async {
    api.episodes = [];
    await expectLater(target('show'), throwsA(isA<SportProblem>()));
    await expectLater(target('person'), throwsA(isA<SportProblem>()));
  });
}

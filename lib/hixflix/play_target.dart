// HixFlix TV. Added to Moonfin on 2027-01-01. GPL-3.0, like the rest of this repository.
import 'package:server_core/server_core.dart';

import 'sport_api.dart';

/// What pressing Play on something should start: the first of [ids], from [ticks], and then the rest of them.
class PlayTarget {
  const PlayTarget(this.ids, this.ticks);

  final List<String> ids;
  final int ticks;
}

/// How many episodes follow on by themselves.
const _queued = 12;

/// The same choice the HixFlix app makes for Play on TV: a movie or episode carries on from where you left it, and a
/// show or season starts at the episode you're up to.
Future<PlayTarget> findPlayTarget(ItemsApi api, String itemId) async {
  final item = await api.getItem(itemId);
  switch (item['Type']) {
    case 'Movie' || 'Video' || 'MusicVideo':
      return PlayTarget([itemId], _ticks(item));
    case 'Episode':
      final show = item['SeriesId'];
      return _from(show is String ? await _episodes(api, show) : const [], item);
    case 'Series' || 'Season':
      final whole = item['Type'] == 'Series', show = whole ? itemId : '${item['SeriesId']}';
      final all = await _episodes(api, show, season: whole ? null : itemId);
      if (whole) {
        final next = _items(await api.getNextUp(seriesId: show, limit: 1, enableResumable: true).catchError((_) => <String, dynamic>{}));
        if (next.isNotEmpty) return _from(all, next.first);
      }
      final first = all.where((e) => !_seen(e)).firstOrNull ?? all.firstOrNull;
      if (first == null) throw const SportProblem('No episodes of this are on HixFlix yet.');
      return _from(whole ? all : await _episodes(api, show), first);
    default:
      throw const SportProblem('Choose one of the titles inside this one to play.');
  }
}

Future<List<Map<String, dynamic>>> _episodes(ItemsApi api, String show, {String? season}) async => [
  for (final e in _items(await api.getEpisodes(show, seasonId: season, fields: '')))
    if (e['LocationType'] != 'Virtual') e,
];

PlayTarget _from(List<Map<String, dynamic>> all, Map<String, dynamic> start) {
  final id = '${start['Id']}', at = all.indexWhere((e) => e['Id'] == id);
  return PlayTarget([id, if (at >= 0) for (final e in all.skip(at + 1).take(_queued)) '${e['Id']}'], _ticks(start));
}

List<Map<String, dynamic>> _items(Map<String, dynamic> page) => [
  if (page['Items'] case final List<dynamic> list)
    for (final e in list)
      if (e is Map && e['Id'] is String) e.cast<String, dynamic>(),
];

bool _seen(Map<String, dynamic> e) => e['UserData'] is Map && (e['UserData'] as Map)['Played'] == true;

int _ticks(Map<String, dynamic> e) {
  final data = e['UserData'];
  if (data is! Map || data['Played'] == true) return 0;
  final ticks = data['PlaybackPositionTicks'];
  return ticks is num ? ticks.toInt() : 0;
}

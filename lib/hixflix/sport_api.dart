// HixFlix TV. Added to Moonfin on 2027-01-01. GPL-3.0, like the rest of this repository.
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The HixFlix web app, which hands out the Sport channels. It can be pointed elsewhere for testing with
/// `--dart-define=HIXFLIX_URL=...`.
const hixflixUrl = String.fromEnvironment(
  'HIXFLIX_URL',
  defaultValue: 'https://hixflix.hicklepickle.com',
);

class SportProgram {
  const SportProgram({required this.title, required this.sub, required this.start, required this.stop});

  final String title;
  final String sub;
  final DateTime start;
  final DateTime stop;

  bool isOnAt(DateTime time) => !time.isBefore(start) && time.isBefore(stop);

  double progressAt(DateTime time) =>
      (time.difference(start).inSeconds / stop.difference(start).inSeconds).clamp(0.0, 1.0);

  static SportProgram? fromJson(Object? json) {
    if (json is! Map) return null;
    final title = json['title'], sub = json['sub'];
    final start = DateTime.tryParse('${json['start']}'), stop = DateTime.tryParse('${json['stop']}');
    if (title is! String || title.isEmpty || start == null || stop == null || !start.isBefore(stop)) return null;
    return SportProgram(title: title, sub: sub is String ? sub : '', start: start.toLocal(), stop: stop.toLocal());
  }
}

class SportChannel {
  const SportChannel({required this.id, required this.name, required this.type, this.logo, this.programs = const []});

  final String id;
  final String name;

  /// 'hls' or 'mpegts', as the HixFlix app says it.
  final String type;
  final String? logo;
  final List<SportProgram> programs;

  /// What the player needs to be told, because the address has no file ending.
  String get container => type == 'hls' ? 'hls' : 'ts';

  SportProgram? nowAt(DateTime time) => programs.where((p) => p.isOnAt(time)).firstOrNull;
  SportProgram? nextAt(DateTime time) => programs.where((p) => p.start.isAfter(time)).firstOrNull;

  static SportChannel? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'], name = json['name'], logo = json['logo'], programs = json['programs'];
    if (id is! String || id.isEmpty || name is! String) return null;
    return SportChannel(
      id: id,
      name: name,
      type: json['type'] == 'hls' ? 'hls' : 'mpegts',
      logo: logo is String && logo.isNotEmpty ? logo : null,
      programs: [if (programs is List) for (final p in programs) ?SportProgram.fromJson(p)],
    );
  }
}

/// Nobody is signed in to HixFlix here, or the sign-in ran out.
class SportSignedOut implements Exception {
  const SportSignedOut();
}

/// Something went wrong, in words to show on the screen.
class SportProblem implements Exception {
  const SportProblem(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Where the sign-in is kept between runs. Only the session is kept, never the password.
abstract class SportSessionStore {
  Future<String?> read();
  Future<void> write(String? cookie);
}

class SecureSportSessionStore implements SportSessionStore {
  const SecureSportSessionStore();

  static const _key = 'hixflix_sport_session';
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read() async {
    try {
      return await _storage.read(key: _key);
    } catch (_) {
      return null;
    }
  }

  // Losing the stored copy only costs a sign-in next time.
  @override
  Future<void> write(String? cookie) async {
    try {
      cookie == null ? await _storage.delete(key: _key) : await _storage.write(key: _key, value: cookie);
    } catch (_) {}
  }
}

class SportApi {
  SportApi({Dio? dio, this.store = const SecureSportSessionStore(), String baseUrl = hixflixUrl})
    : _dio = dio ?? Dio() {
    _dio.options
      ..baseUrl = baseUrl
      ..connectTimeout = const Duration(seconds: 15)
      ..receiveTimeout = const Duration(seconds: 35)
      // A redirect would carry the session to another address.
      ..followRedirects = false
      ..validateStatus = (_) => true;
  }

  /// The one the app uses, so that Home and the Sport page share a sign-in.
  static final shared = SportApi();

  final Dio _dio;
  final SportSessionStore store;
  String? _cookie;
  bool _loaded = false;

  Future<void> signIn(String username, String password) async {
    await _keep(await _send('POST', '/api/login', body: {'username': username.trim(), 'password': password}, signedIn: false));
  }

  /// Signs in without a password: HixFlix gives a Quick Connect code, and [approve] approves it as whoever is signed in
  /// to Jellyfin on this TV. False when that can't be done, so the password has to be asked for instead.
  Future<bool> signInWithTv(Future<bool> Function(String code) approve) async {
    try {
      final start = await _send('POST', '/api/tv/login/start', body: const {}, signedIn: false);
      final d = start.data;
      if (start.statusCode != 200 || d is! Map || d['id'] is! String || d['code'] is! String) return false;
      if (!await approve(d['code'] as String)) return false;
      await _keep(await _send('POST', '/api/tv/login/finish', body: {'id': d['id']}, signedIn: false));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The HixFlix movie server's address, to fill in on the first screen. Null when HixFlix can't say.
  Future<String?> movieServer() async {
    try {
      final d = (await _send('GET', '/api/tv/server', signedIn: false)).data;
      final url = d is Map ? d['jellyfin'] : null;
      return url is String && url.startsWith('https://') ? url : null;
    } catch (_) {
      return null;
    }
  }

  /// The signed-in session, as a cookie for the HixFlix page.
  Future<String?> session() async {
    if (!_loaded) {
      _cookie = await store.read();
      _loaded = true;
    }
    return _cookie;
  }

  Future<void> forget() async {
    _cookie = null;
    _loaded = true;
    await store.write(null);
  }

  Future<void> _keep(Response<dynamic> r) async {
    if (r.statusCode != 200) throw SportProblem(_error(r) ?? 'Signing in didn\'t work. Try again in a minute.');
    for (final line in r.headers[HttpHeaders.setCookieHeader] ?? const <String>[]) {
      final pair = line.split(';').first.trim();
      if (!pair.startsWith('hixflix_sid=')) continue;
      _cookie = pair;
      _loaded = true;
      await store.write(pair);
      return;
    }
    throw const SportProblem('Signing in didn\'t work. Try again in a minute.');
  }

  Future<List<SportChannel>> channels() async {
    final d = await _get('/api/sport/channels');
    final list = d['channels'];
    return [if (list is List) for (final c in list) ?SportChannel.fromJson(c)];
  }

  /// A fresh address to play [channelId] from. Each one runs out after some hours, so ask again on every start.
  Future<String> playUrl(String channelId) async {
    final url = (await _get('/api/sport/play', {'id': channelId}))['url'];
    if (url is! String || url.isEmpty) throw const SportProblem('HixFlix didn\'t say where to play that channel from.');
    return url;
  }

  Future<Map<dynamic, dynamic>> _get(String path, [Map<String, String>? query]) async {
    if (await session() == null) throw const SportSignedOut();
    final r = await _send('GET', path, query: query);
    if (r.statusCode == 401) {
      await forget();
      throw const SportSignedOut();
    }
    if (r.statusCode == 404) throw const SportProblem('Sport isn\'t turned on for this HixFlix account.');
    final data = r.data;
    if (r.statusCode != 200 || data is! Map) throw SportProblem(_error(r) ?? 'HixFlix had a problem. Try again in a minute.');
    return data;
  }

  Future<Response<dynamic>> _send(String method, String path, {Object? body, Map<String, String>? query, bool signedIn = true}) async {
    try {
      return await _dio.request<dynamic>(
        path,
        data: body,
        queryParameters: query,
        options: Options(
          method: method,
          contentType: body == null ? null : Headers.jsonContentType,
          headers: {'X-HixFlix': '1', if (signedIn && _cookie != null) HttpHeaders.cookieHeader: _cookie},
        ),
      );
    } on DioException {
      throw const SportProblem('Can\'t reach HixFlix. Check the TV\'s internet connection and try again.');
    }
  }

  static String? _error(Response<dynamic> r) {
    final data = r.data;
    final e = data is Map ? data['error'] : null;
    return e is String && e.isNotEmpty ? e : null;
  }
}

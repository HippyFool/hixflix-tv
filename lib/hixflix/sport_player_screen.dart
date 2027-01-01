// HixFlix TV. Added to Moonfin on 2027-01-01. GPL-3.0, like the rest of this repository.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:moonfin_native_video/moonfin_native_video.dart';
import 'package:playback_core/playback_core.dart';

import '../playback/media3_player_backend.dart';
import '../ui/screensaver/screensaver_controller.dart';
import '../util/focus/dpad_keys.dart';
import 'remote.dart';
import 'sport_api.dart';
import 'sport_screen.dart';

/// How long to wait before each new try after a channel drops, or null to give up.
Duration? sportRetryDelay(int failures) => switch (failures) {
  1 => const Duration(seconds: 1),
  2 => const Duration(seconds: 3),
  3 => const Duration(seconds: 6),
  4 => const Duration(seconds: 12),
  _ => null,
};

/// The next channel up or down, going round at the ends.
int sportChannelStep(int index, int by, int count) => (index + by) % count;

/// The parts of the player that [SportPlayerScreen] uses, so that a test can stand in for it.
abstract class SportPlayer {
  Widget view();
  Stream<bool> get playing;
  Stream<bool> get buffering;

  /// The channel stopped by itself: an error, or the stream ended.
  Stream<void> get dropped;
  Future<void> prepare();
  Future<void> play(String url, SportChannel channel);
  Future<void> stop();
}

/// The same native player that Moonfin uses for movies.
class Media3SportPlayer implements SportPlayer {
  final _backend = GetIt.instance<Media3PlayerBackend>();

  @override
  Widget view() => const Media3VideoView(fill: Colors.black);

  @override
  Stream<bool> get playing => _backend.playingStream;

  @override
  Stream<bool> get buffering => _backend.bufferingStream;

  @override
  Stream<void> get dropped => StreamGroupOfTwo(
    _backend.errorStream.where((e) => e['recoverable'] != true).map<void>((_) {}),
    _backend.completedStream.where((done) => done).map<void>((_) {}),
  ).stream;

  // Anything Moonfin is playing, such as music, has to let go of the player first.
  @override
  Future<void> prepare() => GetIt.instance<PlaybackManager>().stop(userInitiated: false);

  @override
  Future<void> play(String url, SportChannel channel) => _backend.play({
    'url': url,
    'container': channel.container,
    'mediaType': 'video',
    'isLive': true,
    'title': channel.name,
  });

  @override
  Future<void> stop() => _backend.stop();
}

class StreamGroupOfTwo {
  StreamGroupOfTwo(Stream<void> a, Stream<void> b) {
    final subs = <StreamSubscription<void>>[];
    _out = StreamController<void>(
      onListen: () => subs.addAll([a.listen(_out.add), b.listen(_out.add)]),
      onCancel: () => Future.wait([for (final s in subs) s.cancel()]),
    );
  }

  late final StreamController<void> _out;
  Stream<void> get stream => _out.stream;
}

/// One channel, full screen. Up and Down change channel, OK shows what's on, Back leaves.
class SportPlayerScreen extends StatefulWidget {
  const SportPlayerScreen({super.key, required this.api, required this.channels, required this.startIndex, this.player});

  final SportApi api;
  final List<SportChannel> channels;
  final int startIndex;
  final SportPlayer? player;

  @override
  State<SportPlayerScreen> createState() => _SportPlayerScreenState();
}

class _SportPlayerScreenState extends State<SportPlayerScreen> with WidgetsBindingObserver {
  late final SportPlayer _player = widget.player ?? Media3SportPlayer();
  late final Widget _view = _player.view();
  late int _index = widget.startIndex;
  final _subs = <StreamSubscription<void>>[];
  Timer? _hide, _retry, _steady, _stall;
  bool _info = true, _loading = true, _isPlaying = false, _away = false;
  String? _problem;
  int _failures = 0;

  /// Closed from a phone, and so already stopped. Stopping again once the page has faded out could stop what plays next.
  bool _closed = false;

  /// Goes up with every start, so an answer for a channel you've already left is ignored.
  int _run = 0;

  SportChannel get _channel => widget.channels[_index];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HixflixRemote.closeSport = _close;
    HixflixRemote.changeSport = _changeTo;
    _screensaver(true);
    _subs.addAll([
      _player.playing.listen((playing) {
        if (_isPlaying == playing) return;
        _isPlaying = playing;
        _watchForSteady();
      }),
      _player.buffering.listen((buffering) {
        if (_problem != null || _retry != null || _loading == buffering) return;
        setState(() => _loading = buffering);
        _watchForSteady();
      }),
      _player.dropped.listen((_) => _onDrop()),
    ]);
    // After the first frame, so that the picture has somewhere to go.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _player.prepare();
      if (mounted) _start();
    });
    _showInfo();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (HixflixRemote.closeSport == _close) HixflixRemote.closeSport = null;
    if (HixflixRemote.changeSport == _changeTo) HixflixRemote.changeSport = null;
    _run++;
    for (final t in [_hide, _retry, _steady, _stall]) {
      t?.cancel();
    }
    for (final s in _subs) {
      s.cancel();
    }
    _screensaver(false);
    // The server holds a tuner for as long as the channel is open.
    if (!_closed) unawaited(_player.stop());
    super.dispose();
  }

  void _screensaver(bool playing) {
    if (GetIt.instance.isRegistered<ScreensaverController>()) {
      GetIt.instance<ScreensaverController>().setPlaybackActive(playing);
    }
  }

  // The Home button leaves the app running, so let go of the channel and pick it up again on the way back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && !_away) {
      _away = true;
      _run++;
      _retry?.cancel();
      _retry = null;
      _stall?.cancel();
      unawaited(_player.stop());
    } else if (state == AppLifecycleState.resumed && _away) {
      _away = false;
      _failures = 0;
      _start();
    }
  }

  Future<void> _start() async {
    final run = ++_run, channel = _channel;
    _retry?.cancel();
    _retry = null;
    _steady?.cancel();
    _stall?.cancel();
    setState(() {
      _loading = true;
      _problem = null;
    });
    try {
      final url = await widget.api.playUrl(channel.id);
      if (run != _run || !mounted) return;
      await _player.play(url, channel);
      if (run != _run || !mounted) return;
      _stall = Timer(const Duration(seconds: 25), () {
        if (run == _run && _loading) _onDrop();
      });
    } on SportSignedOut {
      if (run == _run && mounted) Navigator.of(context).pop();
    } on SportProblem catch (e) {
      if (run == _run && mounted) _onDrop(e.message);
    }
  }

  // Half a minute of good picture clears the count, so a game can have several short drops.
  void _watchForSteady() {
    _steady?.cancel();
    if (_isPlaying && !_loading) {
      _stall?.cancel();
      _steady = Timer(const Duration(seconds: 30), () => _failures = 0);
    } else if (_loading && _retry == null) {
      final run = _run;
      _stall?.cancel();
      _stall = Timer(const Duration(seconds: 25), () {
        if (run == _run && _loading) _onDrop();
      });
    }
  }

  void _onDrop([String? why]) {
    if (!mounted || _away || _closed || _retry != null || _problem != null) return;
    _steady?.cancel();
    _stall?.cancel();
    final wait = sportRetryDelay(++_failures);
    if (wait == null) {
      _run++;
      unawaited(_player.stop());
      setState(() {
        _loading = false;
        _problem = why ?? '${_channel.name} isn\'t playing right now.';
      });
      return;
    }
    setState(() => _loading = true);
    _retry = Timer(wait, _start);
  }

  void _change(int by) {
    if (widget.channels.length < 2) return;
    setState(() => _index = sportChannelStep(_index, by, widget.channels.length));
    _failures = 0;
    _showInfo();
    _start();
  }

  /// Asked for from a phone. Whatever is open over this, such as a dialog, goes too.
  bool _close() {
    final route = mounted ? ModalRoute.of(context) : null;
    if (route == null || !route.isActive || _closed) return false;
    _closed = true;
    _run++;
    for (final x in [_retry, _steady, _stall]) {
      x?.cancel();
    }
    unawaited(_player.stop());
    Navigator.of(context)
      ..popUntil((r) => r == route)
      ..pop();
    return true;
  }

  bool _changeTo(String id) {
    final index = widget.channels.indexWhere((c) => c.id == id);
    if (!mounted || _closed || _away || index < 0) return false;
    if (index != _index || _problem != null) {
      setState(() => _index = index);
      _failures = 0;
      _start();
    }
    _showInfo();
    return true;
  }

  void _showInfo() {
    _hide?.cancel();
    if (!_info) setState(() => _info = true);
    _hide = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _info = false);
    });
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;
    final up = key.isUpKey || key == LogicalKeyboardKey.channelUp;
    final down = key.isDownKey || key == LogicalKeyboardKey.channelDown;
    if (up || down) {
      if (event is KeyDownEvent) _change(up ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (isActivateKey(event)) {
      if (_problem != null) {
        _failures = 0;
        _start();
      }
      _showInfo();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now(), on = _channel.nowAt(now), next = _channel.nextAt(now);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _view,
            if (_loading) const Center(child: CircularProgressIndicator(color: sportAmber)),
            if (_problem != null)
              Center(
                child: Container(
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(color: sportCard, borderRadius: BorderRadius.circular(14)),
                  child: Text(
                    '$_problem\nPress OK to try again, or Up and Down for another channel.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 20, color: Colors.white, height: 1.5),
                  ),
                ),
              ),
            if (_info || _problem != null)
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(56, 60, 56, 36),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Color(0xE6000000), Color(0x00000000)],
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _channel.name,
                        style: const TextStyle(fontSize: 28, color: sportAmber, fontWeight: FontWeight.w700),
                      ),
                      if (on != null)
                        Text(
                          '${on.sub.isEmpty ? on.title : '${on.title}: ${on.sub}'}  until ${sportClock(on.stop)}',
                          style: const TextStyle(fontSize: 20, color: Colors.white),
                        ),
                      if (next != null)
                        Text(
                          'Next at ${sportClock(next.start)}: ${next.title}',
                          style: const TextStyle(fontSize: 16, color: sportMuted),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

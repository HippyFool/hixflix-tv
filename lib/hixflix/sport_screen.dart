// HixFlix TV. Added to Moonfin on 2027-01-01. GPL-3.0, like the rest of this repository.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';

import '../auth/repositories/user_repository.dart';
import '../ui/widgets/credential_field.dart';
import '../util/focus/dpad_keys.dart';
import 'sport_api.dart';
import 'sport_player_screen.dart';

const sportBackground = Color(0xFF0B0E14);
const sportCard = Color(0xFF161B24);
const sportAmber = Color(0xFFFFB020);
const sportMuted = Color(0xFF9AA3B2);

String sportClock(DateTime t) =>
    '${t.hour % 12 == 0 ? 12 : t.hour % 12}:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'am' : 'pm'}';

/// Approves a HixFlix sign-in as whoever is signed in to Jellyfin here.
Future<bool> approveOnThisTv(String code) async {
  final client = GetIt.instance<MediaServerClient>();
  if (client.serverType != ServerType.jellyfin) return false;
  return client.authApi.authorizeQuickConnect(code, userId: GetIt.instance<UserRepository>().currentUser?.id);
}

/// The Sport page: every channel, with what's on. OK plays one.
class HixflixSportScreen extends StatefulWidget {
  const HixflixSportScreen({super.key, this.api, this.playerBuilder, this.approve});

  final SportApi? api;

  /// Stands in for the real player in tests.
  final Widget Function(List<SportChannel> channels, int index)? playerBuilder;

  /// Stands in for this TV's Jellyfin sign-in in tests.
  final Future<bool> Function(String code)? approve;

  @override
  State<HixflixSportScreen> createState() => _HixflixSportScreenState();
}

class _HixflixSportScreenState extends State<HixflixSportScreen> {
  late final SportApi _api = widget.api ?? SportApi.shared;
  List<SportChannel>? _channels;
  String? _problem;
  bool _signedOut = false;
  bool _watching = false;
  bool _triedTv = false;
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    _load();
    _refresh = Timer.periodic(const Duration(minutes: 2), (_) {
      if (!_watching && _channels != null) _load(quiet: true);
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) setState(() => _problem = null);
    try {
      final channels = await _api.channels();
      if (mounted) {
        setState(() {
          _channels = channels;
          _problem = null;
          _signedOut = false;
        });
      }
    } on SportSignedOut {
      // Once per visit: the TV vouches for itself, and only if that fails is the password asked for.
      if (!_triedTv) {
        _triedTv = true;
        if (await _api.signInWithTv(widget.approve ?? approveOnThisTv)) return mounted ? _load(quiet: quiet) : null;
      }
      if (mounted) setState(() => _signedOut = true);
    } on SportProblem catch (e) {
      // A failed refresh leaves the list that's there alone.
      if (mounted && !quiet) setState(() => _problem = e.message);
    }
  }

  Future<void> _play(int index) async {
    final channels = _channels!;
    _watching = true;
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            widget.playerBuilder?.call(channels, index) ??
            SportPlayerScreen(api: _api, channels: channels, startIndex: index),
      ),
    );
    _watching = false;
    if (mounted) unawaited(_load(quiet: true));
  }

  @override
  Widget build(BuildContext context) {
    final channels = _channels;
    final Widget body;
    if (_signedOut) {
      body = HixflixSignIn(
        api: _api,
        onDone: () {
          setState(() {
            _signedOut = false;
            _channels = null;
          });
          _load();
        },
      );
    } else if (_problem != null) {
      body = _Message(_problem!, onRetry: _load);
    } else if (channels == null) {
      body = const Center(child: CircularProgressIndicator(color: sportAmber));
    } else if (channels.isEmpty) {
      body = _Message('There are no channels yet.', onRetry: _load);
    } else {
      body = _grid(channels);
    }
    return Scaffold(
      backgroundColor: sportBackground,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(56, 32, 56, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              label: 'HixFlix Sport',
              child: Image.asset('assets/icons/hixflix_sport.png', height: 64),
            ),
            const SizedBox(height: 12),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }

  Widget _grid(List<SportChannel> channels) {
    final now = DateTime.now();
    return LayoutBuilder(
      builder: (context, box) => GridView.builder(
        padding: const EdgeInsets.fromLTRB(6, 8, 6, 40),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: box.maxWidth > 1000 ? 4 : (box.maxWidth > 600 ? 3 : 2),
          mainAxisExtent: 132,
          mainAxisSpacing: 16,
          crossAxisSpacing: 16,
        ),
        itemCount: channels.length,
        itemBuilder: (context, i) => _ChannelCard(
          key: ValueKey(channels[i].id),
          channel: channels[i],
          now: now,
          autofocus: i == 0,
          onPressed: () => _play(i),
        ),
      ),
    );
  }
}

class _ChannelCard extends StatelessWidget {
  const _ChannelCard({
    super.key,
    required this.channel,
    required this.now,
    required this.autofocus,
    required this.onPressed,
  });

  final SportChannel channel;
  final DateTime now;
  final bool autofocus;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final on = channel.nowAt(now), next = channel.nextAt(now);
    return SportFocusable(
      autofocus: autofocus,
      onPressed: onPressed,
      builder: (focused) => Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (channel.logo != null) ...[
                  Image.network(
                    channel.logo!,
                    width: 44,
                    height: 30,
                    fit: BoxFit.contain,
                    cacheWidth: 132,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(child: _line(channel.name, 18, Colors.white, FontWeight.w700)),
              ],
            ),
            const Spacer(),
            if (on != null) ...[
              _line(on.sub.isEmpty ? on.title : '${on.title}: ${on.sub}', 15, Colors.white, FontWeight.w500),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: on.progressAt(now),
                minHeight: 3,
                color: sportAmber,
                backgroundColor: Colors.white12,
              ),
              const SizedBox(height: 6),
            ],
            if (next != null) _line('${sportClock(next.start)}  ${next.title}', 13, sportMuted, FontWeight.w400),
          ],
        ),
      ),
    );
  }

  static Widget _line(String text, double size, Color color, FontWeight weight) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(fontSize: size, color: color, fontWeight: weight),
  );
}

/// A card or button the remote can land on, with a clear outline when it has.
class SportFocusable extends StatefulWidget {
  const SportFocusable({super.key, required this.builder, required this.onPressed, this.autofocus = false, this.focusNode});

  final Widget Function(bool focused) builder;
  final VoidCallback? onPressed;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  State<SportFocusable> createState() => _SportFocusableState();
}

class _SportFocusableState extends State<SportFocusable> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: widget.autofocus,
    focusNode: widget.focusNode,
    onFocusChange: (focused) {
      setState(() => _focused = focused);
      if (focused) Scrollable.ensureVisible(context, alignment: 0.5, duration: const Duration(milliseconds: 150));
    },
    onKeyEvent: (_, event) {
      if (!isActivateKey(event)) return KeyEventResult.ignored;
      widget.onPressed?.call();
      return KeyEventResult.handled;
    },
    child: GestureDetector(
      onTap: widget.onPressed,
      child: AnimatedScale(
        scale: _focused ? 1.03 : 1,
        duration: const Duration(milliseconds: 120),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _focused ? const Color(0xFF232B3A) : sportCard,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _focused ? sportAmber : Colors.transparent, width: 3),
          ),
          child: widget.builder(_focused),
        ),
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text, {required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, color: Colors.white)),
        const SizedBox(height: 20),
        SportButton(label: 'Try again', autofocus: true, onPressed: onRetry),
      ],
    ),
  );
}

class SportButton extends StatelessWidget {
  const SportButton({super.key, required this.label, required this.onPressed, this.autofocus = false, this.focusNode});

  final String label;
  final VoidCallback? onPressed;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => SportFocusable(
    autofocus: autofocus,
    focusNode: focusNode,
    onPressed: onPressed,
    builder: (_) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
      child: Text(label, style: const TextStyle(fontSize: 18, color: Colors.white, fontWeight: FontWeight.w600)),
    ),
  );
}

class HixflixSignIn extends StatefulWidget {
  const HixflixSignIn({super.key, required this.api, required this.onDone, this.title = 'Sign in to Sport', this.onClassic});

  final SportApi api;
  final VoidCallback onDone;
  final String title;

  /// Leaves this for Moonfin's own view.
  final VoidCallback? onClassic;

  @override
  State<HixflixSignIn> createState() => _HixflixSignInState();
}

class _HixflixSignInState extends State<HixflixSignIn> {
  final _name = TextEditingController(text: _currentName()), _password = TextEditingController();
  final _nameFocus = FocusNode(), _passwordFocus = FocusNode(), _buttonFocus = FocusNode();
  bool _busy = false;
  String? _problem;

  static String _currentName() => GetIt.instance.isRegistered<UserRepository>()
      ? GetIt.instance<UserRepository>().currentUser?.name ?? ''
      : '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) (_name.text.isEmpty ? _nameFocus : _passwordFocus).requestFocus();
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _password]) {
      c.dispose();
    }
    for (final f in [_nameFocus, _passwordFocus, _buttonFocus]) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await widget.api.signIn(_name.text, _password.text);
      if (mounted) widget.onDone();
    } on SportProblem catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _problem = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 16),
            Text(
              widget.title,
              style: const TextStyle(fontSize: 24, color: Colors.white, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Use your HixFlix username and password. You only do this once on this TV.',
              style: TextStyle(fontSize: 15, color: sportMuted),
            ),
            const SizedBox(height: 20),
            CredentialField(controller: _name, focusNode: _nameFocus, label: 'Username', down: _passwordFocus),
            const SizedBox(height: 12),
            CredentialField(
              controller: _password,
              focusNode: _passwordFocus,
              label: 'Password',
              isPassword: true,
              up: _nameFocus,
              down: _buttonFocus,
              onSubmitted: _submit,
            ),
            const SizedBox(height: 20),
            Center(
              child: SportButton(label: _busy ? 'Signing in…' : 'Sign in', focusNode: _buttonFocus, onPressed: _submit),
            ),
            if (widget.onClassic != null) ...[
              const SizedBox(height: 12),
              Center(child: SportButton(label: 'Use the Moonfin view', onPressed: widget.onClassic)),
            ],
            if (_problem != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  _problem!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, color: Color(0xFFFF8A94)),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

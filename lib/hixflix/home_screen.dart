// HixFlix TV. Added to Moonfin on 2027-01-01. GPL-3.0, like the rest of this repository.
import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:custom_tv_text_field/custom_tv_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:server_core/server_core.dart';

import '../auth/repositories/session_repository.dart';
import '../auth/repositories/user_repository.dart';
import '../preference/user_preferences.dart';
import '../ui/navigation/destinations.dart';
import '../ui/navigation/route_lifecycle_observer.dart';
import '../ui/widgets/exit_confirmation_dialog.dart';
import '../ui/widgets/overlay_sheet.dart';
import '../util/app_exit.dart';
import '../util/focus/dpad_keys.dart';
import '../util/platform_detection.dart';
import 'play_target.dart';
import 'remote.dart';
import 'sport_api.dart';
import 'sport_player_screen.dart';
import 'sport_screen.dart';

/// Home on a TV: the HixFlix app itself, the same one as on a phone, worked with the remote.
///
/// The page is the real web app. `assets/hixflix/tv.js` runs in it, moves the highlight, and asks for everything a page
/// can't do well on a TV: playing (with Moonfin's player), live channels, trailers and typing.
class HixflixHomeScreen extends StatefulWidget {
  const HixflixHomeScreen({super.key, this.api, this.url = hixflixUrl, this.onPlay, this.userName});

  final SportApi? api;
  final String url;

  /// Stands in for the real player, and for who's signed in, in tests.
  final Future<void> Function(String itemId)? onPlay;
  final String? userName;

  /// Whether this TV shows HixFlix as its Home. Everything else keeps Moonfin's.
  static bool get isHome =>
      PlatformDetection.isTV &&
      PlatformDetection.isAndroid &&
      GetIt.instance.isRegistered<MediaServerClient>() &&
      GetIt.instance<MediaServerClient>().serverType == ServerType.jellyfin;

  @override
  State<HixflixHomeScreen> createState() => _HixflixHomeScreenState();
}

class _HixflixHomeScreenState extends State<HixflixHomeScreen> with RouteAware {
  late final SportApi _api = widget.api ?? SportApi.shared;
  final _focus = FocusNode(debugLabel: 'hixflixPage');
  InAppWebViewController? _page;
  String? _script, _cookie, _problem;
  bool _signIn = false, _loaded = false, _starting = false, _covered = false, _asked = false;
  Timer? _slow, _startingTimer, _hello;
  StreamSubscription<String>? _fromPhone;

  /// Goes up with every channel a phone asks for, so that only the last one opens.
  int _asks = 0;

  /// A new one makes a new page.
  int _try = 0;

  @override
  void initState() {
    super.initState();
    InlineBackInterceptor.push(_onBack, wouldHandle: _isOnTop);
    _fromPhone = HixflixRemote.channels.listen(_onPhone);
    // Jellyfin stops listing a screen it hasn't heard from in 15 minutes, and neither this page nor live sport talks to it.
    _hello = Timer.periodic(const Duration(minutes: 5), (_) => _sayHello());
    _open();
  }

  @override
  void dispose() {
    InlineBackInterceptor.remove(_onBack);
    _fromPhone?.cancel();
    _hello?.cancel();
    _slow?.cancel();
    _startingTimer?.cancel();
    _focus.dispose();
    super.dispose();
  }

  String? get _userName =>
      widget.userName ??
      (GetIt.instance.isRegistered<UserRepository>() ? GetIt.instance<UserRepository>().currentUser?.name : null);

  Future<void> _open() async {
    setState(() {
      _problem = null;
      _loaded = false;
      _signIn = false;
      _cookie = null;
    });
    _script ??= await rootBundle.loadString('assets/hixflix/tv.js');
    var cookie = await _api.session();
    if (cookie == null && !_asked) {
      _asked = true;
      if (await _api.signInWithTv(approveOnThisTv)) cookie = await _api.session();
    }
    if (!mounted) return;
    if (cookie == null) return setState(() => _signIn = true);
    final at = cookie.indexOf('='), url = WebUri(widget.url);
    await CookieManager.instance().setCookie(
      url: url,
      name: cookie.substring(0, at),
      value: cookie.substring(at + 1),
      isHttpOnly: true,
      isSecure: url.scheme == 'https',
      sameSite: HTTPCookieSameSitePolicy.LAX,
    );
    if (!mounted) return;
    setState(() {
      _cookie = cookie;
      _try++;
    });
    _slow?.cancel();
    _slow = Timer(const Duration(seconds: 40), () {
      if (!_loaded) _fail('HixFlix is taking too long to open.');
    });
  }

  void _fail(String why) {
    if (!mounted) return;
    _slow?.cancel();
    setState(() {
      _problem = why;
      _cookie = null;
      _page = null;
    });
  }

  /// The session has run out, or belongs to someone other than who's using the TV.
  Future<void> _signOut() async {
    if (_signIn || _cookie == null) return;
    _slow?.cancel();
    setState(() => _cookie = null);
    _page = null;
    await _api.forget();
    await CookieManager.instance().deleteCookies(url: WebUri(widget.url));
    if (mounted) await _open();
  }

  // ---------- what the page asks for ----------
  Future<void> _onPage(List<dynamic> args) async {
    final m = args.isEmpty ? null : args.first;
    if (m is! Map || !mounted) return;
    switch (m['do']) {
      case 'me':
        final me = m['name'], user = _userName;
        if (me is String && user != null && me.trim().toLowerCase() != user.trim().toLowerCase()) {
          _asked = false;
          await _signOut();
        }
      case 'signIn' || 'signOut':
        await _signOut();
      case 'play':
        if (m['id'] case final String id) await _play(id);
      case 'channel':
        if (m['id'] case final String id) await _channel(id);
      case 'trailer':
        if (m['url'] case final String url) unawaited(context.push(Destinations.trailer(url: url)));
      case 'classic':
        unawaited(context.push(Destinations.classicHome));
      case 'link':
        _say('That opens a web page, so use your phone for it.');
      case 'type':
        await _type('${m['label']}', '${m['value'] ?? ''}', '${m['kind']}');
    }
  }

  void _say(String words) => ScaffoldMessenger.maybeOf(context)
    ?..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF232B3A),
        content: Text(words, style: const TextStyle(fontSize: 18, color: Colors.white)),
      ),
    );

  Future<void> _play(String itemId) async {
    if (_starting) return;
    setState(() => _starting = true);
    // The player covers this page as soon as it opens. This is for when it never does.
    _startingTimer = Timer(const Duration(seconds: 20), () => _started());
    try {
      if (widget.onPlay != null) {
        await widget.onPlay!(itemId);
        return _started();
      }
      final target = await findPlayTarget(GetIt.instance<MediaServerClient>().itemsApi, itemId);
      if (!mounted) return;
      await GetIt.instance<SessionRepository>().playHere(target.ids, startPositionTicks: target.ticks);
    } on SportProblem catch (e) {
      if (mounted) _say(e.message);
    } catch (_) {
      if (mounted) _say('That didn\'t start. Try again in a minute.');
    }
    _started();
  }

  void _started() {
    _startingTimer?.cancel();
    if (mounted && _starting) setState(() => _starting = false);
  }

  Future<void> _sayHello() async {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    if (!GetIt.instance.isRegistered<MediaServerClient>()) return;
    try {
      await GetIt.instance<MediaServerClient>().usersApi.getCurrentUser();
    } catch (_) {
      // Offline for now. The next one will do.
    }
  }

  /// A phone chose a channel for this TV, or stopped it with an empty [id].
  Future<void> _onPhone(String id) async {
    if (id.isEmpty) {
      _asks++;
      HixflixRemote.closeSport?.call();
      return;
    }
    if (HixflixRemote.changeSport?.call(id) ?? false) return;
    // Back to this page first, which ends any movie or channel that's on.
    final page = ModalRoute.of(context);
    if (page != null) Navigator.of(context).popUntil((r) => r == page || r.isFirst);
    _started();
    // A movie lets go of the player only once its page has faded out.
    final ask = ++_asks;
    await Future<void>.delayed(const Duration(seconds: 1));
    if (mounted && ask == _asks) await _channel(id);
  }

  Future<void> _channel(String id) async {
    if (_starting) return;
    setState(() => _starting = true);
    try {
      final channels = await _api.channels(), index = channels.indexWhere((c) => c.id == id);
      if (!mounted) return;
      if (index < 0) return _say('That channel isn\'t there any more.');
      unawaited(
        Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute<void>(builder: (_) => SportPlayerScreen(api: _api, channels: channels, startIndex: index)),
        ),
      );
    } on SportSignedOut {
      if (mounted) await _signOut();
    } on SportProblem catch (e) {
      if (mounted) _say(e.message);
    } finally {
      _started();
    }
  }

  Future<void> _type(String label, String value, String kind) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => HixflixTyping(label: label, value: value, kind: kind),
    );
    await _page?.evaluateJavascript(source: 'HX.typed(${jsonEncode(text)}, true)');
  }

  // ---------- the remote ----------
  static String? _name(LogicalKeyboardKey key) => key.isUpKey
      ? 'up'
      : key.isDownKey
      ? 'down'
      : key.isLeftKey
      ? 'left'
      : key.isRightKey
      ? 'right'
      : null;

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final name = _name(event.logicalKey);
    if (name != null) {
      if (event is! KeyUpEvent) _send("HX.key('$name')");
      return KeyEventResult.handled;
    }
    if (isActivateKey(event)) {
      _send("HX.key('ok')");
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _send(String js) {
    if (_loaded && !_starting) _page?.evaluateJavascript(source: 'window.HX && $js');
  }

  bool _isOnTop() => mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  bool _onBack() {
    if (!_isOnTop()) return false;
    unawaited(_back());
    return true;
  }

  Future<void> _back() async {
    if (_starting) return _started();
    final used = _loaded ? await _page?.evaluateJavascript(source: 'window.HX ? HX.back() : false') : false;
    if (used != true && mounted) {
      if (!GetIt.instance<UserPreferences>().shouldConfirmExit) return AppExit.closeApp();
      await showExitConfirmationDialog(context);
    }
    if (mounted) _focus.requestFocus();
  }

  // A player or another page opened over this one, so it can rest until it's back.
  @override
  void didPushNext() {
    _started();
    if (routeLifecycleObserver.lastPushed is! PageRoute) return;
    _covered = true;
    _page?.pause();
  }

  @override
  void didPopNext() {
    _focus.requestFocus();
    if (!_covered) return;
    _covered = false;
    _page?.resume();
    _page?.evaluateJavascript(source: 'window.HX && HX.resume()');
  }

  @override
  Widget build(BuildContext context) => RouteListener(
    listener: this,
    child: PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(backgroundColor: sportBackground, resizeToAvoidBottomInset: false, body: _body()),
    ),
  );

  Widget _body() {
    if (_signIn) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: HixflixSignIn(api: _api, title: 'Sign in to HixFlix', onDone: _open, onClassic: () => context.push(Destinations.classicHome)),
      );
    }
    if (_problem != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_problem!, style: const TextStyle(fontSize: 22, color: Colors.white)),
            const SizedBox(height: 24),
            SportButton(label: 'Try again', autofocus: true, onPressed: _open),
            const SizedBox(height: 12),
            SportButton(label: 'Use the Moonfin view', onPressed: () => context.push(Destinations.classicHome)),
          ],
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_cookie != null)
          Focus(
            focusNode: _focus,
            autofocus: true,
            onKeyEvent: _onKey,
            // Nothing inside may take the remote: every key goes through _onKey.
            child: ExcludeFocus(child: _webView()),
          ),
        if (!_loaded)
          ColoredBox(
            color: sportBackground,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset('assets/images/logo_and_text.png', width: 320),
                  const SizedBox(height: 28),
                  const CircularProgressIndicator(color: sportAmber),
                ],
              ),
            ),
          ),
        if (_starting)
          const ColoredBox(
            color: Color(0x99000000),
            child: Center(child: CircularProgressIndicator(color: sportAmber)),
          ),
      ],
    );
  }

  Widget _webView() {
    final home = WebUri(widget.url);
    return InAppWebView(
      key: ValueKey('hixflix-page-$_try'),
      initialUrlRequest: URLRequest(url: home),
      initialUserScripts: UnmodifiableListView([
        UserScript(source: _script!, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START),
      ]),
      initialSettings: InAppWebViewSettings(
        useShouldOverrideUrlLoading: true,
        mediaPlaybackRequiresUserGesture: false,
        supportZoom: false,
        supportMultipleWindows: false,
        verticalScrollBarEnabled: false,
        horizontalScrollBarEnabled: false,
        overScrollMode: OverScrollMode.NEVER,
        textZoom: 100,
        useWideViewPort: true,
        allowFileAccess: false,
        allowContentAccess: false,
      ),
      onWebViewCreated: (c) {
        _page = c;
        c.addJavaScriptHandler(
          handlerName: 'hixflix',
          callback: (args) {
            unawaited(_onPage(args));
            return null;
          },
        );
      },
      // Only HixFlix itself opens in here.
      shouldOverrideUrlLoading: (_, action) async {
        final to = action.request.url;
        return to != null && to.scheme == home.scheme && to.host == home.host && to.port == home.port
            ? NavigationActionPolicy.ALLOW
            : NavigationActionPolicy.CANCEL;
      },
      onLoadStop: (c, _) async {
        // A TV whose web engine can't run scripts before the page does gets it here, just after.
        if (await c.evaluateJavascript(source: '!!window.HX') != true) await c.evaluateJavascript(source: _script!);
        if (!mounted || _problem != null) return;
        _slow?.cancel();
        setState(() => _loaded = true);
        _focus.requestFocus();
      },
      onReceivedError: (_, request, error) {
        if (request.isForMainFrame ?? false) _fail('Can\'t reach HixFlix. Check the TV\'s internet connection.');
      },
      onReceivedHttpError: (_, request, response) {
        if (request.isForMainFrame ?? false) _fail('HixFlix had a problem opening. Try again in a minute.');
      },
      onRenderProcessGone: (_, _) => _fail('The page ran out of memory and closed.'),
    );
  }
}

/// Typing into something on the page, with the TV's keyboard. Gives back the words, or null if it was left with Back.
class HixflixTyping extends StatefulWidget {
  const HixflixTyping({super.key, required this.label, required this.value, required this.kind});

  final String label;
  final String value;
  final String kind;

  @override
  State<HixflixTyping> createState() => _HixflixTypingState();
}

class _HixflixTypingState extends State<HixflixTyping> {
  late final _text = TextEditingController(text: widget.value);
  final _field = GlobalKey<CustomTVTextFieldState>();
  bool _opened = false, _closing = false;
  String? _said;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _field.currentState?.openKeyboard();
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// The keyboard is a page of its own over this one, so this closes once that has gone.
  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive) return;
      // The key for the TV's other keyboard closes this one and opens that.
      if (_field.currentState?.isKeyboardVisible ?? false) break;
      if (route.isCurrent) return Navigator.of(context).pop(_said);
    }
    _closing = false;
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: sportCard,
    alignment: const Alignment(0, -0.75),
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: SizedBox(
        width: 560,
        child: CustomTVTextField(
          key: _field,
          controller: _text,
          isFocused: true,
          hint: widget.label,
          filled: true,
          fillColor: const Color(0xFF232B3A),
          borderRadius: 12,
          focusedBorderColor: sportAmber,
          textStyle: const TextStyle(fontSize: 20, color: Colors.white),
          hintStyle: const TextStyle(fontSize: 20, color: sportMuted),
          keyboardType: widget.kind == 'number' ? KeyboardType.numeric : KeyboardType.alphabetic,
          inputPurpose: switch (widget.kind) {
            'number' => InputPurpose.numeric,
            'password' => InputPurpose.password,
            _ => InputPurpose.search,
          },
          textFieldType: TextFieldType.other,
          keyboardStyle: GetIt.instance<UserPreferences>().get(UserPreferences.keyboardStyle),
          popParentOnKeyboardClose: false,
          onFieldSubmitted: (text) {
            _said = text;
            _close();
          },
          onVisibilityChanged: (visible) {
            if (visible) {
              _opened = true;
            } else if (_opened) {
              _close();
            }
          },
        ),
      ),
    ),
  );
}

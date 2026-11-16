import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:app_links/app_links.dart';
import 'package:local_auth/local_auth.dart';

import 'app_state.dart';
import 'data.dart';
import 'media.dart';
import 'media_widgets.dart';
import 'background.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'channels/telegram.dart';
import 'distribution.dart';
import 'screens/chat_screen.dart';
import 'screens/payment_flow.dart';
import 'screens/splash_screen.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Show what went wrong instead of an empty grey screen (easier to report bugs).
  ErrorWidget.builder = (details) => Material(
        color: const Color(0xFFFFF4F4),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: AutoText('Inzo error:\n${details.exceptionAsString()}\n\n${details.stack.toString().split('\n').take(6).join('\n')}',
                textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12, color: Color(0xFF8A1C1C))),
          ),
        ),
      );
  await Media.init();
  // Background playback + lock-screen controls for voice messages and music.
  try {
    await JustAudioBackground.init(androidNotificationChannelId: 'com.peadey.inzo.audio', androidNotificationChannelName: 'Inzo', androidNotificationOngoing: true);
  } catch (_) {}
  await setupAudio();
  await Notifier.init();
  final state = AppState();
  await state.load();
  TelegramService.I.hideOnline = state.settings.ghostHideOnline;
  // Android: stay connected in the background + messages from phone notifications
  if (state.settings.keepAlive) StayConnected.start();
  // playing a voice / video message reports "listened" (Telegram; skipped in ghost mode)
  onListened = (m) {
    m.listened = true;
    final tg = state.hub.adapterFor(Channel.tg);
    if (tg is TelegramAdapter && m.id.startsWith('tg:')) tg.markListened(m);
    state.liveTick();
  };
  if (state.settings.notifBridge) NotifBridge.start(state);
  runApp(InzoApp(state: state));
}

class InzoApp extends StatefulWidget {
  InzoApp({super.key, required this.state});

  final AppState state;

  @override
  State<InzoApp> createState() => _InzoAppState();
}

class _InzoAppState extends State<InzoApp> with WidgetsBindingObserver {
  late final AppState _state = widget.state;
  late bool _locked = widget.state.settings.appLock;
  bool _wentBackground = false;
  final _navKey = GlobalKey<NavigatorState>();
  StreamSubscription<Uri>? _linkSub;
  final _handledLinks = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Coming back from the payment page in the browser: inzo://paid?item=...&ref=...
    try {
      _linkSub = AppLinks().uriLinkStream.listen(_onLink, onError: (_) {});
    } catch (_) {}
  }

  void _onLink(Uri uri) {
    if (uri.scheme != Links.scheme || uri.host != 'paid') return;
    if (!_handledLinks.add(uri.toString())) return;
    // Wait until the app has a screen to show the result on.
    void handle() {
      final ctx = _navKey.currentContext;
      if (ctx == null) {
        Future<void>.delayed(const Duration(milliseconds: 400), handle);
        return;
      }
      handlePaymentReturn(ctx, uri);
    }

    handle();
  }

  @override
  void dispose() {
    _linkSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _state.dispose();
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    _state.appActive = s == AppLifecycleState.resumed;
    if (s == AppLifecycleState.paused) _wentBackground = true;
    if (s == AppLifecycleState.resumed && _wentBackground) {
      _wentBackground = false;
      if (_state.settings.appLock) setState(() => _locked = true);
    }
  }

  bool? _lastDark;

  /// Theme switched while the app is open: repaint every screen (even ones kept
  /// in the background), so nothing keeps the old colours.
  void _repaintEverything() {
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) mark(root);
  }

  void _applyAppearance() {
    final mode = _state.settings.themeMode;
    final sys = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    C.dark = mode == 'dark' || (mode == 'system' && sys == Brightness.dark);
    if (_lastDark != null && _lastDark != C.dark) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _repaintEverything());
    }
    _lastDark = C.dark;
    Motion.reduced = _state.settings.powerSaving;
    SystemChrome.setSystemUIOverlayStyle(C.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark);
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      notifier: _state,
      child: AnimatedBuilder(
        animation: _state,
        builder: (context, _) {
          _applyAppearance();
          return MaterialApp(
            title: 'Inzo',
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            locale: Locale(_state.lang),
            supportedLocales: [Locale('fa'), Locale('en')],
            localizationsDelegates: [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            navigatorKey: _navKey,
            navigatorObservers: [_KeyboardCloser()],
            home: SplashScreen(),
            builder: (context, child) => Directionality(textDirection: TextDirection.ltr, child: Stack(children: [
              if (child != null)
                MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(_state.settings.textScale.clamp(0.8, 1.4))),
                  child: child,
                ),
              ValueListenableBuilder<(String, String, String)?>(
                valueListenable: _state.banner,
                builder: (context, b, _) => InAppBanner(
                  data: b,
                  onTap: (id) {
                    _state.banner.value = null;
                    _navKey.currentState?.push(MaterialPageRoute<void>(builder: (_) => ChatScreen(conversationId: id)));
                  },
                  onDone: () => _state.banner.value = null,
                ),
              ),
              if (_locked) LockScreen(onUnlocked: () => setState(() => _locked = false)),
            ])),
          );
        },
      ),
    );
  }
}

/// Face ID / passcode lock shown on launch and when coming back to the app.
class LockScreen extends StatefulWidget {
  LockScreen({super.key, required this.onUnlocked});

  final VoidCallback onUnlocked;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _auth = LocalAuthentication();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  Future<void> _unlock() async {
    if (_busy) return;
    _busy = true;
    try {
      final ok = await _auth.authenticate(
        localizedReason: AppScope.read(context).isFa ? 'برای باز کردن Inzo' : 'Unlock Inzo',
        options: AuthenticationOptions(stickyAuth: true),
      );
      if (ok) widget.onUnlocked();
    } catch (_) {
      // Device without biometrics or passcode: don't lock the owner out.
      widget.onUnlocked();
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final fa = AppScope.read(context).isFa;
    return Positioned.fill(
      child: Material(
        color: Colors.transparent,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: Container(
            color: C.bg.withAlpha(235),
            child: SafeArea(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                InzoMark(size: 72),
                SizedBox(height: 18),
                AutoText(fa ? 'Inzo قفل است' : 'Inzo is locked', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: C.ink)),
                SizedBox(height: 28),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 60),
                  child: PrimaryButton(label: fa ? 'باز کردن' : 'Unlock', icon: Icons.face_rounded, onTap: _unlock),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}


/// Small banner that slides in from the top when a message arrives in another chat.
class InAppBanner extends StatefulWidget {
  const InAppBanner({super.key, required this.data, required this.onTap, required this.onDone});

  final (String, String, String)? data;
  final void Function(String conversationId) onTap;
  final VoidCallback onDone;

  @override
  State<InAppBanner> createState() => _InAppBannerState();
}

class _InAppBannerState extends State<InAppBanner> {
  (String, String, String)? _shown;
  bool _visible = false;
  Timer? _hide;

  @override
  void didUpdateWidget(InAppBanner old) {
    super.didUpdateWidget(old);
    final d = widget.data;
    if (d != null && d != _shown) {
      _shown = d;
      _visible = true;
      HapticFeedback.lightImpact();
      _hide?.cancel();
      _hide = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _visible = false);
        widget.onDone();
      });
    }
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = _shown;
    final top = MediaQuery.of(context).padding.top + 6;
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 380),
      curve: const Cubic(0.2, 1.1, 0.35, 1),
      top: _visible ? top : -120,
      left: 10,
      right: 10,
      child: d == null
          ? const SizedBox.shrink()
          : GestureDetector(
              onTap: () {
                setState(() => _visible = false);
                widget.onTap(d.$1);
              },
              onVerticalDragEnd: (_) => setState(() => _visible = false),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: BoxDecoration(
                    color: C.menu,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: const [BoxShadow(color: Color(0x30000000), blurRadius: 24, offset: Offset(0, 8))],
                  ),
                  child: Row(children: [
                    InzoMark(size: 30),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        AutoText(d.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: C.ink)),
                        AutoText(d.$3, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: C.text2)),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
    );
  }
}


/// Closes the keyboard whenever a screen opens or closes, so it never follows you around.
class _KeyboardCloser extends NavigatorObserver {
  void _close() => FocusManager.instance.primaryFocus?.unfocus();

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _close();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _close();
}

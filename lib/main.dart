import 'dart:async';
import 'dart:io' show Platform;

import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:app_links/app_links.dart';

import 'app_state.dart';
import 'ops.dart';
import 'sales_radar.dart';
import 'assistant/companion.dart';
import 'assistant/companion_ui.dart';
import 'data.dart';
import 'media.dart';
import 'media_widgets.dart';
import 'net_type.dart';
import 'background.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'channels/telegram.dart';
import 'distribution.dart';
import 'handoff.dart';
import 'lock.dart';
import 'screens/chat_screen.dart';
import 'screens/payment_flow.dart';
import 'screens/splash_screen.dart';
import 'screens/support_screen.dart';
import 'sync/sync_engine.dart';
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
  unawaited(NetType.init());
  // Background playback + lock-screen controls for voice messages and music.
  try {
    await JustAudioBackground.init(androidNotificationChannelId: 'com.peadey.inzo.audio', androidNotificationChannelName: 'Inzo', androidNotificationOngoing: true);
  } catch (_) {}
  await setupAudio();
  await Notifier.init();
  await Server.init();
  // Errors are sent to the admin panel (Crashes) — only the error itself, never chats.
  final prevOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    Server.reportCrash(details.exception, details.stack);
    prevOnError?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    Server.reportCrash(error, stack);
    return true;
  };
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
  unawaited(state.syncWithServer());
  // the same shop on every device the number is signed in on
  if (!state.isReviewAccount) unawaited(SyncEngine.I.start(state));
  Handoff.I.start(state);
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

  /// Computer: lock after this long without the mouse or keyboard (the auto-lock time).
  DateTime _lastInput = DateTime.now();
  Timer? _idle;

  bool _onKey(KeyEvent e) {
    _lastInput = DateTime.now();
    return false;
  }

  void _checkIdle() {
    final s = _state.settings;
    if (!s.appLock || _locked || s.autoLockMin <= 0) return;
    if (DateTime.now().difference(_lastInput).inMinutes >= s.autoLockMin) setState(() => _locked = true);
  }

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      HardwareKeyboard.instance.addHandler(_onKey);
      _idle = Timer.periodic(const Duration(seconds: 20), (_) => _checkIdle());
    }
    Companion.nav = _navKey;
    WidgetsBinding.instance.addObserver(this);
    _state.lockRequests.addListener(_lockNow);
    _state.repaint.addListener(_repaintSoon);
    _state.addListener(_watchAccount);
    // Coming back from the payment page in the browser: inzo://paid?item=...&ref=...
    try {
      _linkSub = AppLinks().uriLinkStream.listen(_onLink, onError: (_) {});
    } catch (_) {}
  }

  bool _hadAccount = false;

  /// Signed out (here, from another device, or the server ended the session): close
  /// every open page, so the sign-in screen is all that's left on show.
  void _watchAccount() {
    final has = _state.account != null;
    if (_hadAccount && !has && Backend.live) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _navKey.currentState?.popUntil((r) => r.isFirst));
    }
    _hadAccount = has;
  }

  void _onLink(Uri uri) {
    // Back from connecting Instagram / WhatsApp: inzo://social?platform=instagram&ok=1
    if (uri.scheme == Links.scheme && uri.host == 'social') {
      if (!_handledLinks.add(uri.toString())) return;
      final ok = uri.queryParameters['ok'] == '1';
      final ig = uri.queryParameters['platform'] != 'whatsapp';
      unawaited(_state.refreshSocial().then((_) {
        final ctx = _navKey.currentState?.overlay?.context;
        if (ctx == null || !ctx.mounted) return;
        showHint(ctx, ok ? (ig ? 'اینستاگرام وصل شد ✓' : 'واتس‌اپ وصل شد ✓') : 'وصل نشد؛ دوباره امتحان کن');
      }));
      return;
    }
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
    _idle?.cancel();
    HardwareKeyboard.instance.removeHandler(_onKey);
    _linkSub?.cancel();
    _state.lockRequests.removeListener(_lockNow);
    WidgetsBinding.instance.removeObserver(this);
    _state.dispose();
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    _state.appActive = s == AppLifecycleState.resumed;
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) {
      // the assistant never listens outside the app
      unawaited(Companion.I.stop());
      unawaited(Ops.send());
      if (!_wentBackground) _awaySince = DateTime.now();
      _wentBackground = true;
    }
    if (s == AppLifecycleState.resumed && _wentBackground) {
      _wentBackground = false;
      // back in the app: fresh account numbers, prices and messages; a payment may have gone through
      unawaited(_state.syncWithServer());
      unawaited(_state.refreshSocial());
      final ctx = _navKey.currentContext;
      if (ctx != null) unawaited(checkPendingPayment(ctx));
      // auto-lock after the chosen time away (0 = right away), like Telegram
      final away = DateTime.now().difference(_awaySince ?? DateTime.now());
      if (_state.settings.appLock && away.inSeconds >= _state.settings.autoLockMin * 60) setState(() => _locked = true);
    }
  }

  DateTime? _awaySince;

  /// "Lock now" (the lock icon in the chat list).
  void _lockNow() {
    if (_state.settings.appLock && !_locked) setState(() => _locked = true);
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

  void _repaintSoon() => WidgetsBinding.instance.addPostFrameCallback((_) => _repaintEverything());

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
          _state.locked = _locked;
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
            builder: (context, child) => Listener(
              // any mouse use counts as being there (for the computer's auto-lock)
              onPointerDown: (_) {
                _lastInput = DateTime.now();
                SalesRadar.touchedAt = _lastInput;
              },
              onPointerHover: (_) => _lastInput = DateTime.now(),
              onPointerSignal: (_) => _lastInput = DateTime.now(),
              child: Directionality(textDirection: TextDirection.ltr, child: Stack(children: [
              if (child != null)
                MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear((_state.settings.textScale * 0.94).clamp(0.75, 1.4))),
                  child: child,
                ),
              // the assistant's dot and cards, over every screen
              if (!Backend.live || _state.account != null) const CompanionHud(),
              if (_state.mustUpdate) const Positioned.fill(child: UpdateRequired()),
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
              if (_locked) LockScreen(onUnlocked: () => setState(() {
                    _locked = false;
                    _lastInput = DateTime.now();
                  })),
            ])),
            ),
          );
        },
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

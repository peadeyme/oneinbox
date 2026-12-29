import 'ui/glass.dart';
import 'assistant/pointer.dart';
import 'dart:async';
import 'dart:io' show Platform;

import 'dart:ui' show ImageFilter, PlatformDispatcher;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/material.dart';
import 'ui/chat_wall.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:app_links/app_links.dart';

import 'home_widgets.dart';
import 'ai/sales_agent.dart';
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
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['tinyasr'], await rootBundle.loadString('native/tinyasr/LICENSE'));
  });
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
  await Glass.init();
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
  // Android: stay connected in the background
  if (state.settings.keepAlive) StayConnected.start();
  // playing a voice / video message reports "listened" (Telegram; skipped in ghost mode)
  onListened = (m) {
    m.listened = true;
    final tg = state.hub.adapterFor(Channel.tg);
    if (tg is TelegramAdapter && m.id.startsWith('tg:')) tg.markListened(m);
    state.liveTick();
  };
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
    SyncEngine.I.pending.addListener(_askPending);
    // opened by «Hey Siri, Inzo»
    WidgetsBinding.instance.addPostFrameCallback((_) => Future<void>.delayed(const Duration(milliseconds: 900), _siriAssistant));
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
    // K2 widgets: inzo://chat/<id> · inzo://assistant · inzo://waiting · inzo://receipts
    if (uri.scheme == Links.scheme && const {'chat', 'assistant', 'waiting', 'receipts'}.contains(uri.host)) {
      void go() {
        final ctx = _navKey.currentContext;
        if (ctx == null) {
          Future<void>.delayed(const Duration(milliseconds: 400), go);
          return;
        }
        openFromWidget(ctx, _state, uri);
      }

      go();
      return;
    }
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

  /// «Hey Siri, Inzo» (iPhone): the shortcut leaves a time mark; within 30 s of it,
  /// the assistant turns on (listening, pointer shown).
  Future<void> _siriAssistant() async {
    if (!Platform.isIOS) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final at = p.getInt('siri_assistant');
      if (at == null) return;
      await p.remove('siri_assistant');
      final say = p.getString('siri_say') ?? '';
      await p.remove('siri_say');
      if (DateTime.now().millisecondsSinceEpoch - at > 30000) return;
      // let the first screen settle
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final ctx = _navKey.currentContext;
      if (ctx != null && ctx.mounted && !Companion.I.on) await Companion.I.start(ctx);
      // AS5 (22-12): a command said to Siri / the Action button — done right away
      if (say.trim().isNotEmpty) await Companion.I.command(say);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    _state.appActive = s == AppLifecycleState.resumed;
    // with the app lock on, the app switcher shows Inzo's mark, not the chats
    final cover = (Platform.isIOS || Platform.isAndroid) && _state.settings.appLock && s != AppLifecycleState.resumed;
    if (cover != _cover) setState(() => _cover = cover);
    // C25: tell the server when this phone stops / starts answering for the smart seller
    unawaited(SalesAgent.live(_state));
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) {
      // a payment request still in its 5 seconds goes now (it would be lost if the app is closed)
      _state.flushHeld();
      // the assistant never listens outside the app
      unawaited(Companion.I.stop());
      unawaited(Ops.send());
      if (!_wentBackground) _awaySince = DateTime.now();
      _wentBackground = true;
    }
    if (s == AppLifecycleState.resumed) unawaited(_siriAssistant());
    // K2: a receipt confirmed on the widget meanwhile
    if (s == AppLifecycleState.resumed) unawaited(HomeWidgets.I.applyConfirms());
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
  bool _cover = false;

  /// "Lock now" (the lock icon in the chat list).
  final _askedPairs = <String>{};

  /// Another device wants in: asked right away, wherever you are in the app (one tap).
  void _askPending() {
    final ctx = _navKey.currentContext;
    if (ctx == null) return;
    for (final r in SyncEngine.I.pending.value) {
      if (!_askedPairs.add(r.id)) continue;
      HapticFeedback.mediumImpact();
      final fa = _state.isFa;
      showCupertinoDialog<bool>(
        context: ctx,
        builder: (d) => CupertinoAlertDialog(
          title: Text(fa ? '«${r.device}» می‌خواد وارد بشه' : '“${r.device}” wants to sign in'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(r.owner
                ? (fa ? 'یه دستگاه جدید با شماره‌ی خودته. اگه خودت الان وارد نشدی، تأیید نکن.' : 'A new device on your own number. If you didn’t just sign in, don’t approve it.')
                : (fa ? '${r.who ?? 'یه عضو تیم'} با این دستگاه، طبق دسترسی‌اش، اطلاعات فروشگاه رو می‌بینه.' : '${r.who ?? 'A team member'} will see the shop’s data on it, within their access.')),
            // C28 (19-12): the same code as on the new device's screen — approve only if they match
            if (r.code != null) ...[
              const SizedBox(height: 10),
              Text(fa ? 'کد روی دستگاه جدید:' : 'Code on the new device:', style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 4),
              Text(r.prettyCode(fa), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 3)),
              const SizedBox(height: 4),
              Text(fa ? 'اگه همینه تأیید کن.' : 'Approve only if it matches.', style: const TextStyle(fontSize: 13)),
            ],
          ]),
          actions: [
            CupertinoDialogAction(child: Text(fa ? 'رد' : 'Decline'), onPressed: () => Navigator.of(d).pop(false)),
            CupertinoDialogAction(isDefaultAction: true, child: Text(fa ? 'تأیید' : 'Approve'), onPressed: () => Navigator.of(d).pop(true)),
          ],
        ),
      ).then((yes) async {
        if (yes == null) return;
        try {
          yes ? await SyncEngine.I.approveRequest(r) : await SyncEngine.I.declineRequest(r);
        } catch (_) {
          _askedPairs.remove(r.id);
        }
      });
    }
  }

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
    // D4: your bubbles follow the chat wallpaper's tint
    final wall = ChatWall.of(_state.settings.chatWall);
    C.mineL = wall.mineLight.toARGB32();
    C.mineD = wall.mineDark.toARGB32();
    C.wallPlain = wall.id == 'plain';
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
              onPointerDown: (e) {
                // your own tap while the assistant's pointer is doing a step: that step stops
                AsstPointer.I.userTouched(e.position);
                _lastInput = DateTime.now();
                SalesRadar.touchedAt = _lastInput;
              },
              onPointerHover: (_) => _lastInput = DateTime.now(),
              onPointerSignal: (_) => _lastInput = DateTime.now(),
              child: Directionality(textDirection: TextDirection.ltr, child: Stack(children: [
              if (child != null)
                MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear((_state.settings.textScale * MediaQuery.textScalerOf(context).scale(16) / 16).clamp(0.8, 1.35))),
                  child: child,
                ),
              // the assistant's dot and cards, over every screen
              if (!Backend.live || _state.account != null) const CompanionHud(),
              // the assistant's mouse pointer (only while the assistant is on)
              const Positioned.fill(child: AsstPointerLayer()),
              if (_state.mustUpdate) const Positioned.fill(child: UpdateRequired()),
              ValueListenableBuilder<(String, String, String)?>(
                valueListenable: _state.banner,
                builder: (context, b, _) => InAppBanner(
                  data: b,
                  store: _state,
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
              if (_cover) Positioned.fill(child: ColoredBox(color: C.bg, child: Center(child: InzoMark(size: 84)))),
            ])),
            ),
          );
        },
      ),
    );
  }
}

/// The banner that drops in from the top when a message arrives in another chat
/// (Instagram-style): the customer's photo with the messenger's badge, two lines of
/// the message. Springs down, stays ~3s, glides away. Tap = open the chat, swipe up
/// = close, swipe down = a quick reply right there.
class InAppBanner extends StatefulWidget {
  const InAppBanner({super.key, required this.data, required this.onTap, required this.onDone, this.store});

  final (String, String, String)? data;
  final void Function(String conversationId) onTap;
  final VoidCallback onDone;
  final AppState? store;

  @override
  State<InAppBanner> createState() => _InAppBannerState();
}

class _InAppBannerState extends State<InAppBanner> {
  (String, String, String)? _shown;
  bool _visible = false;
  bool _replying = false;
  double _drag = 0;
  Timer? _hide;
  final _reply = TextEditingController();
  final _focus = FocusNode();

  @override
  void didUpdateWidget(InAppBanner old) {
    super.didUpdateWidget(old);
    final d = widget.data;
    if (d != null && d != _shown && !_replying) {
      _shown = d;
      _visible = true;
      _drag = 0;
      HapticFeedback.lightImpact();
      _arm(const Duration(milliseconds: 3400));
    }
  }

  void _arm(Duration d) {
    _hide?.cancel();
    _hide = Timer(d, _close);
  }

  void _close() {
    if (!mounted) return;
    _hide?.cancel();
    _focus.unfocus();
    setState(() {
      _visible = false;
      _replying = false;
      _drag = 0;
    });
    _reply.clear();
    widget.onDone();
  }

  void _send() {
    final d = _shown;
    final s = widget.store;
    final t = _reply.text.trim();
    if (d == null || s == null || t.isEmpty) return;
    final c = s.conversation(d.$1);
    if (c != null) s.send(c, t);
    HapticFeedback.lightImpact();
    _close();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _reply.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = _shown;
    final top = MediaQuery.of(context).padding.top + 6;
    final s = widget.store;
    final conv = d == null || s == null ? null : s.conversation(d.$1);
    final cust = conv == null ? null : s!.customer(conv.customerId);
    return AnimatedPositioned(
      duration: Duration(milliseconds: _drag != 0 ? 0 : 420),
      curve: const Cubic(0.2, 1.15, 0.3, 1),
      top: _visible ? top + _drag.clamp(-200.0, 24.0) : -160,
      left: 8,
      right: 8,
      child: d == null
          ? const SizedBox.shrink()
          : GestureDetector(
              onTap: _replying
                  ? null
                  : () {
                      _hide?.cancel();
                      setState(() => _visible = false);
                      widget.onTap(d.$1);
                    },
              onVerticalDragStart: (_) => _hide?.cancel(),
              onVerticalDragUpdate: (u) => setState(() => _drag += u.delta.dy),
              onVerticalDragEnd: (e) {
                final v = e.primaryVelocity ?? 0;
                if (_drag < -24 || v < -300) {
                  _close();
                } else if ((_drag > 18 || v > 300) && conv != null && !_replying) {
                  setState(() {
                    _drag = 0;
                    _replying = true;
                  });
                  _focus.requestFocus();
                } else {
                  setState(() => _drag = 0);
                  if (!_replying) _arm(const Duration(milliseconds: 2400));
                }
              },
              child: Material(
                color: Colors.transparent,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      decoration: BoxDecoration(
                        color: C.menu.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: C.edge.withValues(alpha: 0.6)),
                        boxShadow: const [BoxShadow(color: Color(0x29140F28), blurRadius: 32, offset: Offset(0, 12))],
                      ),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                          if (cust != null) Avatar(customer: cust, channel: conv!.channel, size: 44) else InzoMark(size: 40),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                              Row(children: [
                                Expanded(child: AutoText(d.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink))),
                                const SizedBox(width: 8),
                                AutoText((widget.store?.isFa ?? true) ? 'الان' : 'now', style: TextStyle(fontSize: 12, color: C.sub)),
                              ]),
                              const SizedBox(height: 1),
                              AutoText(d.$3, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: C.text2, height: 1.5)),
                            ]),
                          ),
                        ]),
                        if (_replying) ...[
                          const SizedBox(height: 10),
                          Row(children: [
                            Expanded(
                              child: Container(
                                height: 40,
                                padding: const EdgeInsets.symmetric(horizontal: 14),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(20)),
                                child: Directionality(textDirection: fieldDir(), child: TextField(
                                  controller: _reply,
                                  focusNode: _focus,
                                  textDirection: fieldDir(),
                                  textInputAction: TextInputAction.send,
                                  onSubmitted: (_) => _send(),
                                  style: TextStyle(fontSize: 15, color: C.ink),
                                  decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf((widget.store?.isFa ?? true) ? 'جواب سریع…' : 'Quick reply…'), hintStyle: TextStyle(color: C.sub)),
                                )),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Tap(
                              onTap: _send,
                              child: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle),
                                child: const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 20),
                              ),
                            ),
                          ]),
                        ],
                      ]),
                    ),
                  ),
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
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _close();
    if (route is PopupRoute) Companion.I.sheet(1);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _close();
    if (route is PopupRoute) Companion.I.sheet(-1);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) Companion.I.sheet(-1);
  }
}

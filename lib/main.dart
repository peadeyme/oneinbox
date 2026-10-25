import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:local_auth/local_auth.dart';

import 'app_state.dart';
import 'media.dart';
import 'screens/splash_screen.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Media.init();
  final state = AppState();
  await state.load();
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _state.dispose();
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) _wentBackground = true;
    if (s == AppLifecycleState.resumed && _wentBackground) {
      _wentBackground = false;
      if (_state.settings.appLock) setState(() => _locked = true);
    }
  }

  void _applyAppearance() {
    final mode = _state.settings.themeMode;
    final sys = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    C.dark = mode == 'dark' || (mode == 'system' && sys == Brightness.dark);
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
            home: SplashScreen(),
            builder: (context, child) => Stack(children: [
              if (child != null)
                MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(_state.settings.textScale.clamp(0.85, 1.25))),
                  child: child,
                ),
              if (_locked) LockScreen(onUnlocked: () => setState(() => _locked = false)),
            ]),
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
                Text(fa ? 'Inzo قفل است' : 'Inzo is locked', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: C.ink)),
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

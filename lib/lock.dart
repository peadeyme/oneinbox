import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import 'app_state.dart';
import 'screens/splash_screen.dart';
import 'theme.dart';
import 'widgets.dart';

// ───────────────────────── Passcode storage ─────────────────────────

/// Stretched SHA-256 of the passcode (the code itself is never stored).
String hashPasscode(String code, String salt) {
  List<int> d = utf8.encode('$salt:$code');
  for (var i = 0; i < 4000; i++) {
    d = sha256.convert([...d, ...utf8.encode(salt)]).bytes;
  }
  return base64.encode(d);
}

String newSalt() {
  final r = Random.secure();
  return base64.encode(List<int>.generate(16, (_) => r.nextInt(256)));
}

bool checkPasscode(AppState store, String code) {
  final s = store.settings;
  if (s.passHash.isEmpty) return false;
  return hashPasscode(code, s.passSalt) == s.passHash;
}

/// Face ID / fingerprint, or null if this device can't do it.
Future<bool?> biometricUnlock(String reason) async {
  try {
    final auth = LocalAuthentication();
    if (!await auth.isDeviceSupported()) return null;
    final can = await auth.canCheckBiometrics;
    if (!can) return null;
    return await auth.authenticate(localizedReason: reason, options: const AuthenticationOptions(stickyAuth: true, biometricOnly: true));
  } catch (_) {
    return null;
  }
}

Future<bool> hasBiometrics() async {
  try {
    final auth = LocalAuthentication();
    return await auth.isDeviceSupported() && await auth.canCheckBiometrics;
  } catch (_) {
    return false;
  }
}

// ───────────────────────── Code entry (dots + keypad) ─────────────────────────

/// Four dots and a keypad, Telegram-style: the dots fill as you type, shake on a
/// wrong code. [onDone] returns true when the code is accepted.
class PinEntry extends StatefulWidget {
  const PinEntry({super.key, required this.title, required this.onDone, this.subtitle, this.extraKey, this.locked = false});

  final String title;
  final String? subtitle;
  final Future<bool> Function(String code) onDone;

  /// Bottom-left key (e.g. Face ID); empty when null.
  final Widget? extraKey;

  /// Too many wrong tries: keypad disabled.
  final bool locked;

  @override
  State<PinEntry> createState() => PinEntryState();
}

class PinEntryState extends State<PinEntry> with SingleTickerProviderStateMixin {
  static const length = 4;
  String _code = '';
  bool _busy = false;
  bool _ok = false;
  late final _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _shake.dispose();
    super.dispose();
  }

  /// The computer's keyboard: the digit row, the number pad, Persian / Arabic digits, Backspace.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return false;
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.backspace || key == LogicalKeyboardKey.delete) {
      _back();
      return true;
    }
    final pad = {
      LogicalKeyboardKey.numpad0: '0', LogicalKeyboardKey.numpad1: '1', LogicalKeyboardKey.numpad2: '2', LogicalKeyboardKey.numpad3: '3', LogicalKeyboardKey.numpad4: '4',
      LogicalKeyboardKey.numpad5: '5', LogicalKeyboardKey.numpad6: '6', LogicalKeyboardKey.numpad7: '7', LogicalKeyboardKey.numpad8: '8', LogicalKeyboardKey.numpad9: '9',
      LogicalKeyboardKey.digit0: '0', LogicalKeyboardKey.digit1: '1', LogicalKeyboardKey.digit2: '2', LogicalKeyboardKey.digit3: '3', LogicalKeyboardKey.digit4: '4',
      LogicalKeyboardKey.digit5: '5', LogicalKeyboardKey.digit6: '6', LogicalKeyboardKey.digit7: '7', LogicalKeyboardKey.digit8: '8', LogicalKeyboardKey.digit9: '9',
    };
    var d = pad[key];
    final ch = e.character;
    if (d == null && ch != null && ch.length == 1) {
      final c = ch.codeUnitAt(0);
      if (c >= 0x30 && c <= 0x39) d = ch;
      if (c >= 0x06F0 && c <= 0x06F9) d = '${c - 0x06F0}'; // ۰–۹
      if (c >= 0x0660 && c <= 0x0669) d = '${c - 0x0660}'; // ٠–٩
    }
    if (d == null) return false;
    if (e is KeyDownEvent) _digit(d);
    return true;
  }

  void clear() => setState(() => _code = '');

  Future<void> _digit(String d) async {
    if (_busy || widget.locked || _code.length >= length) return;
    HapticFeedback.selectionClick();
    setState(() => _code += d);
    if (_code.length < length) return;
    _busy = true;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final ok = await widget.onDone(_code);
    if (!mounted) return;
    if (ok) {
      HapticFeedback.lightImpact();
      setState(() => _ok = true);
    } else {
      HapticFeedback.heavyImpact();
      await _shake.forward(from: 0);
      if (mounted) setState(() => _code = '');
    }
    _busy = false;
  }

  void _back() {
    if (_busy || _code.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _code = _code.substring(0, _code.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final fa = AppScope.read(context).isFa;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      AnimatedSwitcher(
        duration: Motion.d(200),
        child: AutoText(widget.title, key: ValueKey(widget.title), textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: C.ink)),
      ),
      const SizedBox(height: 6),
      SizedBox(
        height: 20,
        child: AnimatedSwitcher(
          duration: Motion.d(200),
          child: widget.subtitle == null
              ? const SizedBox()
              : AutoText(widget.subtitle!, key: ValueKey(widget.subtitle), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: widget.locked ? C.red : C.sub)),
        ),
      ),
      const SizedBox(height: 18),
      AnimatedBuilder(
        animation: _shake,
        builder: (_, child) {
          final t = _shake.value;
          final dx = sin(t * pi * 6) * 14 * (1 - t);
          return Transform.translate(offset: Offset(dx, 0), child: child);
        },
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              child: AnimatedContainer(
                duration: Motion.d(160),
                curve: Curves.easeOutBack,
                width: i < _code.length ? 15 : 13,
                height: i < _code.length ? 15 : 13,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < _code.length ? (_ok ? const Color(0xFF2FBF71) : C.accent) : Colors.transparent,
                  border: Border.all(color: i < _code.length ? (_ok ? const Color(0xFF2FBF71) : C.accent) : C.sub3, width: 1.6),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 34),
      Directionality(
        textDirection: TextDirection.ltr,
        child: Opacity(
          opacity: widget.locked ? 0.4 : 1,
          child: Column(children: [
            for (final row in const [
              ['1', '2', '3'],
              ['4', '5', '6'],
              ['7', '8', '9'],
            ])
              Row(mainAxisSize: MainAxisSize.min, children: [for (final d in row) _Key(label: d, fa: false, onTap: () => _digit(d))]),
            Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(width: 92, height: 84, child: Center(child: widget.extraKey ?? const SizedBox())),
              _Key(label: '0', fa: false, onTap: () => _digit('0')),
              SizedBox(
                width: 92,
                height: 84,
                child: Center(
                  child: AnimatedOpacity(
                    opacity: _code.isEmpty ? 0 : 1,
                    duration: Motion.d(160),
                    child: Tap(
                      onTap: _back,
                      label: fa ? 'پاک کردن' : 'Delete',
                      child: Padding(padding: const EdgeInsets.all(14), child: Icon(Icons.backspace_outlined, color: C.ink, size: 25)),
                    ),
                  ),
                ),
              ),
            ]),
          ]),
        ),
      ),
    ]);
  }
}

class _Key extends StatefulWidget {
  const _Key({required this.label, required this.fa, required this.onTap});

  final String label;
  final bool fa;
  final VoidCallback onTap;

  @override
  State<_Key> createState() => _KeyState();
}

class _KeyState extends State<_Key> {
  bool _down = false;

  static const _letters = {'2': 'ABC', '3': 'DEF', '4': 'GHI', '5': 'JKL', '6': 'MNO', '7': 'PQRS', '8': 'TUV', '9': 'WXYZ', '0': '+'};

  @override
  Widget build(BuildContext context) {
    final d = widget.label;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) {
        setState(() => _down = true);
        widget.onTap();
      },
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      child: SizedBox(
        width: 92,
        height: 84,
        child: Center(
          child: AnimatedContainer(
            duration: Duration(milliseconds: _down ? 40 : 260),
            width: 74,
            height: 74,
            decoration: BoxDecoration(shape: BoxShape.circle, color: _down ? C.accent.withAlpha(60) : C.field),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(widget.fa ? faDigits(d) : d, style: TextStyle(fontSize: 30, height: 1.1, fontWeight: FontWeight.w400, color: C.ink)),
              if (_letters[d] != null && !widget.fa) Text(_letters[d]!, style: TextStyle(fontSize: 12, letterSpacing: 1.6, fontWeight: FontWeight.w600, color: C.sub)),
            ]),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Lock screen ─────────────────────────

/// Shown over everything on launch and when coming back after the auto-lock delay.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.onUnlocked});

  final VoidCallback onUnlocked;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  bool _bio = false;
  bool _asking = false;
  int _wrong = 0;
  DateTime? _waitUntil;
  Timer? _tick;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    final store = AppScope.read(context);
    final s = store.settings;
    if (s.passHash.isEmpty) {
      // Older setting: the phone's own lock only.
      WidgetsBinding.instance.addPostFrameCallback((_) => _deviceUnlock());
    } else if (s.lockBiometric) {
      hasBiometrics().then((v) {
        if (!mounted) return;
        setState(() => _bio = v);
        if (v) Future<void>.delayed(const Duration(milliseconds: 350), _askBio);
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _unlock() {
    if (_leaving) return;
    setState(() => _leaving = true);
    Future<void>.delayed(Motion.d(260), widget.onUnlocked);
  }

  Future<void> _askBio() async {
    if (_asking || _leaving) return;
    _asking = true;
    final fa = AppScope.read(context).isFa;
    final ok = await biometricUnlock(fa ? 'باز کردن اینزو' : 'Unlock Inzo');
    _asking = false;
    if (ok == true && mounted) _unlock();
  }

  Future<void> _deviceUnlock() async {
    final fa = AppScope.read(context).isFa;
    try {
      final ok = await LocalAuthentication().authenticate(localizedReason: fa ? 'باز کردن اینزو' : 'Unlock Inzo', options: const AuthenticationOptions(stickyAuth: true));
      if (ok) _unlock();
    } catch (_) {
      // no Face ID / passcode on this device: don't lock the owner out
      _unlock();
    }
  }

  bool get _waiting => _waitUntil != null && DateTime.now().isBefore(_waitUntil!);

  Future<bool> _check(String code) async {
    final store = AppScope.read(context);
    if (_waiting) return false;
    if (checkPasscode(store, code)) {
      _unlock();
      return true;
    }
    _wrong++;
    if (_wrong >= 5) {
      // like Telegram: a short wait after several wrong tries (longer each time)
      _waitUntil = DateTime.now().add(Duration(seconds: 30 * (_wrong - 4)));
      _tick?.cancel();
      _tick = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        if (!_waiting) t.cancel();
        setState(() {});
      });
    }
    setState(() {});
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.read(context);
    final fa = store.isFa;
    final legacy = store.settings.passHash.isEmpty;
    String? sub;
    if (_waiting) {
      final left = _waitUntil!.difference(DateTime.now()).inSeconds + 1;
      sub = fa ? 'تلاش زیاد بود؛ ${num2(left, true)} ثانیه صبر کن' : 'Too many tries. Wait $left s';
    } else if (_wrong > 0) {
      sub = fa ? 'کد اشتباهه' : 'Wrong passcode';
    }
    return Positioned.fill(
      child: AnimatedOpacity(
        opacity: _leaving ? 0 : 1,
        duration: Motion.d(260),
        child: AnimatedScale(
          scale: _leaving ? 1.06 : 1,
          duration: Motion.d(260),
          curve: Curves.easeOutCubic,
          child: Material(
            color: Colors.transparent,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
              child: Container(
                color: C.bg.withAlpha(242),
                child: SafeArea(
                  child: Directionality(
                    textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
                    child: legacy
                        ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            InzoMark(size: 72),
                            const SizedBox(height: 18),
                            AutoText(fa ? 'اینزو قفل است' : 'Inzo is locked', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: C.ink)),
                            const SizedBox(height: 28),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 60),
                              child: PrimaryButton(label: fa ? 'باز کردن' : 'Unlock', icon: Icons.lock_open_rounded, onTap: _deviceUnlock),
                            ),
                          ])
                        : LayoutBuilder(
                            builder: (context, box) => SingleChildScrollView(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(minHeight: box.maxHeight),
                                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                  const SizedBox(height: 20),
                                  Container(
                                    width: 64,
                                    height: 64,
                                    decoration: BoxDecoration(color: C.accent.withAlpha(26), shape: BoxShape.circle),
                                    child: Icon(Icons.lock_rounded, color: C.accent, size: 30),
                                  ),
                                  const SizedBox(height: 18),
                                  PinEntry(
                                    title: fa ? 'کد قفل رو وارد کن' : 'Enter your passcode',
                                    subtitle: sub,
                                    locked: _waiting,
                                    onDone: _check,
                                    extraKey: _bio
                                        ? Tap(
                                            onTap: _askBio,
                                            label: Platform.isIOS ? 'Face ID' : Platform.isWindows ? 'Windows Hello' : (fa ? 'اثر انگشت' : 'Fingerprint'),
                                            child: Padding(padding: const EdgeInsets.all(12), child: Icon(Icons.fingerprint_rounded, size: 34, color: C.accent)),
                                          )
                                        : null,
                                  ),
                                  const SizedBox(height: 20),
                                ]),
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Set / change / confirm ─────────────────────────

/// Choose a new passcode (typed twice). Returns true when saved.
class PasscodeSetup extends StatefulWidget {
  const PasscodeSetup({super.key});

  @override
  State<PasscodeSetup> createState() => _PasscodeSetupState();
}

class _PasscodeSetupState extends State<PasscodeSetup> {
  String? _first;
  bool _mismatch = false;
  Key _k = UniqueKey();

  Future<bool> _done(String code) async {
    if (_first == null) {
      await Future<void>.delayed(const Duration(milliseconds: 160));
      if (!mounted) return false;
      setState(() {
        _first = code;
        _mismatch = false;
        _k = UniqueKey(); // fresh, empty dots
      });
      return true;
    }
    if (code != _first) {
      setState(() => _mismatch = true);
      Future<void>.delayed(const Duration(milliseconds: 600), () {
        if (mounted) {
          setState(() {
            _first = null;
            _k = UniqueKey();
          });
        }
      });
      return false;
    }
    final store = AppScope.read(context);
    final salt = newSalt();
    final hash = hashPasscode(code, salt);
    store.updateSettings((x) => x
      ..passSalt = salt
      ..passHash = hash
      ..appLock = true);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (mounted) Navigator.pop(context, true);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    return Scaffold(
      backgroundColor: C.bg,
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: fa ? 'کد قفل' : 'Passcode'),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: PinEntry(
                  key: _k,
                  title: _first == null ? (fa ? 'یه کد ۴ رقمی انتخاب کن' : 'Choose a 4-digit passcode') : (fa ? 'دوباره همون کد رو بزن' : 'Enter it once more'),
                  subtitle: _mismatch
                      ? (fa ? 'یکسان نبودن؛ از اول' : 'Didn’t match — start over')
                      : (_first == null ? (fa ? 'هر بار که اینزو رو باز کنی پرسیده می‌شه' : 'Inzo will ask for it when you open it') : null),
                  onDone: _done,
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Asks for the current passcode (before turning it off or changing it).
class PasscodeCheck extends StatefulWidget {
  const PasscodeCheck({super.key});

  @override
  State<PasscodeCheck> createState() => _PasscodeCheckState();
}

class _PasscodeCheckState extends State<PasscodeCheck> {
  bool _wrong = false;

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    return Scaffold(
      backgroundColor: C.bg,
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: fa ? 'کد قفل' : 'Passcode'),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: PinEntry(
                  title: fa ? 'کد فعلی رو وارد کن' : 'Enter your current passcode',
                  subtitle: _wrong ? (fa ? 'کد اشتباهه' : 'Wrong passcode') : null,
                  onDone: (code) async {
                    final ok = checkPasscode(AppScope.read(context), code);
                    if (ok) {
                      Future<void>.delayed(const Duration(milliseconds: 200), () {
                        if (mounted) Navigator.pop(context, true);
                      });
                    } else {
                      setState(() => _wrong = true);
                    }
                    return ok;
                  },
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

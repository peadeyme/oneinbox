import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../distribution.dart';
import '../settings_kit.dart';
import '../sync/sync_engine.dart';
import '../theme.dart';
import '../widgets.dart';
import 'devices_screen.dart';
import 'sync_screen.dart';
import 'splash_screen.dart';

/// Opens a web page in the phone's browser.
Future<void> openLink(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) toast(context, context.tr('صفحه باز نشد', 'Could not open the page'));
}

/// Persian/Arabic digits -> Latin, spaces and dashes removed.
String latinPhone(String s) {
  const fa = '۰۱۲۳۴۵۶۷۸۹', ar = '٠١٢٣٤٥٦٧٨٩';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = fa.indexOf(ch), j = ar.indexOf(ch);
    if (i >= 0) {
      b.write(i);
    } else if (j >= 0) {
      b.write(j);
    } else if (RegExp(r'[0-9+]').hasMatch(ch)) {
      b.write(ch);
    }
  }
  return b.toString();
}

/// 0912..., +98912..., 912... -> 0912xxxxxxx (or null if not an Iranian mobile).
String? normalizeMobile(String raw) {
  var v = latinPhone(raw);
  if (v.startsWith('+98')) v = '0${v.substring(3)}';
  if (v.startsWith('0098')) v = '0${v.substring(4)}';
  if (v.length == 10 && v.startsWith('9')) v = '0$v';
  return RegExp(r'^09\d{9}$').hasMatch(v) ? v : null;
}

// ───────────────────────── Sign in ─────────────────────────

/// Phone number + the code we text. Pops with `true` when signed in.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, this.reason, this.gate = false});

  /// Optional line under the title, e.g. "to buy a package".
  final String? reason;

  /// The app's first screen while nobody is signed in: no back button, and nothing to
  /// close afterwards (the home screen replaces it by itself).
  final bool gate;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _codeFocus = FocusNode();
  final _ref = TextEditingController();
  bool _showRef = false;
  String? _sentTo;
  bool _busy = false;
  String? _error;
  int _wait = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    _code.dispose();
    _ref.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    setState(() => _wait = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _wait--);
      if (_wait <= 0) t.cancel();
    });
  }

  Future<void> _send() async {
    final p = normalizeMobile(_phone.text);
    if (p == null) {
      setState(() => _error = context.tr('شماره‌ی موبایل درست نیست', 'That mobile number is not valid'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Backend.requestCode(p);
      if (!mounted) return;
      setState(() => _sentTo = p);
      _startTimer();
      _codeFocus.requestFocus();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = context.isFa ? e.message : (e.offline ? 'Could not reach Inzo, check your internet' : 'Could not send the code, try again'));
    } catch (_) {
      if (mounted) setState(() => _error = context.tr('ارسال کد نشد؛ دوباره امتحان کن', 'Could not send the code, try again'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final code = latinPhone(_code.text);
    if (code.length != Backend.codeDigits || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    Map<String, dynamic>? user;
    String? problem;
    try {
      user = await Backend.verify(_sentTo!, code, ref: _ref.text.trim());
    } on TooManyDevices catch (t) {
      // the number is on its device limit: choose one to sign out, then this one signs in
      if (!mounted) return;
      setState(() => _busy = false);
      user = await chooseDeviceToDrop(context, t);
      if (!mounted) return;
      if (user == null) {
        setState(() => _error = context.tr('ورود انجام نشد؛ برای ورود باید از یکی از دستگاه‌ها خارج بشی', 'Not signed in — sign out of one of your devices to continue'));
        _code.clear();
        return;
      }
    } on ApiError catch (e) {
      problem = context.isFa ? e.message : (e.offline ? 'Could not reach Inzo, check your internet' : 'Could not sign in, try again');
    } catch (_) {
      problem = context.tr('ورود انجام نشد؛ دوباره امتحان کن', 'Could not sign in, try again');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (user == null) {
      HapticFeedback.heavyImpact();
      setState(() => _error = problem ?? context.tr('کد اشتباهه', 'Wrong code'));
      _code.clear();
      return;
    }
    HapticFeedback.mediumImpact();
    final store = context.store;
    store.signIn(_sentTo!, user: user);
    unawaited(store.syncWithServer());
    if (!widget.gate) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final sent = _sentTo != null;
    final linkStyle = TextStyle(color: C.accent, fontWeight: FontWeight.w600);
    return Scaffold(
      backgroundColor: C.bg,
      body: SafeArea(
        child: Column(children: [
          if (!widget.gate)
            BackHeader(title: '')
          else
            // the sample shop, always in sight (the keyboard covers the link under the button)
            SizedBox(
              height: 44,
              child: !sent
                  ? Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 12, top: 6),
                        child: Tap(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            context.store.enterDemo();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: squircle(color: C.accentSoft, radius: 99),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.storefront_rounded, size: 16, color: C.accent),
                              const SizedBox(width: 6),
                              AutoText(context.tr('نسخه‌ی نمایشی', 'Try the demo'), style: TextStyle(fontSize: 14, color: C.accent, fontWeight: FontWeight.w600)),
                            ]),
                          ),
                        ),
                      ),
                    )
                  : null,
            ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(24, 8, 24, 24), children: [
              Center(child: InzoMark(size: 72)),
              const SizedBox(height: 20),
              AutoText(
                sent ? context.tr('کد رو وارد کن', 'Enter the code') : context.tr('ورود به اینزو', 'Sign in to Inzo'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: C.ink),
              ),
              const SizedBox(height: 8),
              AutoText(
                sent
                    ? context.tr('کد ${faDigits('${Backend.codeDigits}')} رقمی به ${faDigits(_sentTo!)} پیامک شد.', 'We texted a ${Backend.codeDigits}-digit code to $_sentTo.')
                    : (widget.reason ?? context.tr('با شماره‌ی موبایلت وارد شو. اشتراکت روی همه‌ی دستگاه‌ها با همین شماره‌ست.', 'Sign in with your mobile number. Your subscription follows this number on every device.')),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: C.sub, height: 1.6),
              ),
              const SizedBox(height: 28),
              if (!sent)
                _field(
                  controller: _phone,
                  hint: fa ? '۰۹۱۲ ۳۴۵ ۶۷۸۹' : '0912 345 6789',
                  autofocus: true,
                  onSubmit: (_) => _send(),
                  max: 14,
                )
              else
                _field(
                  controller: _code,
                  focus: _codeFocus,
                  hint: List.filled(Backend.codeDigits, '•').join(' '),
                  spacing: 10,
                  max: Backend.codeDigits,
                  onChanged: (v) {
                    if (latinPhone(v).length == Backend.codeDigits) _verify();
                  },
                ),
              if (!sent && Backend.live) ...[
                const SizedBox(height: 10),
                AnimatedSize(
                  duration: Motion.d(200),
                  curve: kEase,
                  child: _showRef
                      ? Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                          decoration: squircle(color: C.field, radius: 14),
                          child: TextField(
                            controller: _ref,
                            textAlign: TextAlign.center,
                            textDirection: TextDirection.ltr,
                            textCapitalization: TextCapitalization.characters,
                            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')), LengthLimitingTextInputFormatter(20)],
                            style: TextStyle(fontSize: 16, letterSpacing: 2, color: C.ink, fontWeight: FontWeight.w600),
                            decoration: InputDecoration(border: InputBorder.none, hintText: context.tr('کد معرف', 'Referral code'), hintStyle: TextStyle(color: C.sub3, letterSpacing: 0, fontWeight: FontWeight.w400)),
                          ),
                        )
                      : Center(
                          child: Tap(
                            onTap: () => setState(() => _showRef = true),
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: AutoText(context.tr('کد معرف داری؟', 'Have a referral code?'), style: TextStyle(color: C.accent, fontSize: 14, fontWeight: FontWeight.w600)),
                            ),
                          ),
                        ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                AutoText(_error!, textAlign: TextAlign.center, style: TextStyle(color: C.red, fontSize: 14)),
              ],
              if (sent && Backend.mock) ...[
                const SizedBox(height: 10),
                AutoText(context.tr('نسخه‌ی آزمایشی: کد ${faDigits(Backend.demoCode)}', 'Test build: code ${Backend.demoCode}'),
                    textAlign: TextAlign.center, style: TextStyle(color: C.sub, fontSize: 13)),
              ],
              const SizedBox(height: 22),
              PrimaryButton(
                label: _busy ? context.tr('صبر کن…', 'One moment…') : (sent ? context.tr('ورود', 'Sign in') : context.tr('ارسال کد', 'Send code')),
                onTap: _busy ? () {} : (sent ? _verify : _send),
              ),
              if (sent) ...[
                const SizedBox(height: 14),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Tap(
                    onTap: () => setState(() {
                      _sentTo = null;
                      _code.clear();
                      _error = null;
                    }),
                    child: Padding(padding: const EdgeInsets.all(8), child: AutoText(context.tr('تغییر شماره', 'Change number'), style: linkStyle)),
                  ),
                  const SizedBox(width: 16),
                  Tap(
                    onTap: _wait > 0 ? null : _send,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: AutoText(
                        _wait > 0 ? context.tr('ارسال دوباره تا ${num2(_wait, true)} ثانیه', 'Resend in ${_wait}s') : context.tr('ارسال دوباره', 'Resend'),
                        style: _wait > 0 ? TextStyle(color: C.sub) : linkStyle,
                      ),
                    ),
                  ),
                ]),
              ],
              const SizedBox(height: 28),
              Text.rich(
                TextSpan(style: TextStyle(fontSize: 13, color: C.sub, height: 1.7, fontFamily: 'Vazirmatn'), children: [
                  TextSpan(text: context.tr('با ورود، ', 'By signing in you accept the ')),
                  TextSpan(text: context.tr('قوانین استفاده', 'Terms of Use'), style: linkStyle, recognizer: TapGestureRecognizer()..onTap = () => openLink(context, Links.legal('terms', fa))),
                  TextSpan(text: context.tr(' و ', ' and ')),
                  TextSpan(text: context.tr('حریم خصوصی', 'Privacy Policy'), style: linkStyle, recognizer: TapGestureRecognizer()..onTap = () => openLink(context, Links.legal('privacy', fa))),
                  TextSpan(text: context.tr(' رو می‌پذیری.', '.')),
                ]),
                textAlign: TextAlign.center,
                textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String hint,
    FocusNode? focus,
    bool autofocus = false,
    double spacing = 1.5,
    int max = 14,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmit,
  }) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: squircle(color: C.field, radius: 16),
        // the caret stood in the middle of the sample number; it shows once there's something typed
        child: ListenableBuilder(listenable: controller, builder: (context, _) => TextField(
          controller: controller,
          focusNode: focus,
          autofocus: autofocus,
          showCursor: controller.text.isNotEmpty,
          keyboardType: TextInputType.phone,
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9۰-۹٠-٩+ ]')), LengthLimitingTextInputFormatter(max), if (context.isFa) const _FaDigitsInput()],
          onChanged: onChanged,
          onSubmitted: onSubmit,
          style: TextStyle(fontSize: 22, letterSpacing: spacing, color: C.ink, fontWeight: FontWeight.w600),
          decoration: InputDecoration(border: InputBorder.none, hintText: hint, hintStyle: TextStyle(color: C.sub3)),
        )),
      );
}

/// Shows typed digits as Persian ones in Persian (the number still goes out Latin, see [latinPhone]).
class _FaDigitsInput extends TextInputFormatter {
  const _FaDigitsInput();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    const fa = '۰۱۲۳۴۵۶۷۸۹';
    final t = newValue.text.replaceAllMapped(RegExp(r'[0-9]'), (m) => fa[int.parse(m[0]!)]);
    return t == newValue.text ? newValue : newValue.copyWith(text: t);
  }
}

/// Makes sure someone is signed in; opens the sign-in screen if needed.
Future<bool> ensureSignedIn(BuildContext context, {String? reason}) async {
  // the sample shop isn't an account: nothing real happens from it
  if (demoBlocked(context)) return false;
  if (context.store.account != null) return true;
  final ok = await Navigator.of(context).push<bool>(CupertinoPageRoute(builder: (_) => SignInScreen(reason: reason)));
  return ok == true;
}

// ───────────────────────── Account page ─────────────────────────

class AccountPage extends StatelessWidget {
  const AccountPage({super.key});

  Future<void> _delete(BuildContext context) async {
    if (demoBlocked(context)) return;
    final store = context.store;
    final fa = store.isFa;
    final first = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(context.tr('حذف حساب؟', 'Delete account?')),
        content: AutoText(store.settings.personal ? context.tr('حساب، اشتراک باقی‌مونده و همه‌ی اطلاعات اینزو روی این گوشی پاک می‌شه و از تلگرام هم خارج می‌شی. این کار برگشت نداره.', 'Your account, remaining subscription and all Inzo data on this phone will be erased, and Telegram will be signed out. This cannot be undone.') : context.tr(
          'حساب، اشتراک باقی‌مونده، سفارش‌ها، مشتری‌ها و همه‌ی اطلاعات اینزو روی این گوشی پاک می‌شه و از تلگرام هم خارج می‌شی. این کار برگشت نداره.',
          'Your account, remaining subscription, orders, customers and all Inzo data on this phone will be erased, and Telegram will be signed out. This cannot be undone.',
        )),
        actions: [
          CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
          CupertinoDialogAction(isDestructiveAction: true, child: AutoText(context.tr('ادامه', 'Continue')), onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );
    if (first != true || !context.mounted) return;

    final word = fa ? 'حذف' : 'DELETE';
    final typed = TextEditingController();
    final sure = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => CupertinoAlertDialog(
          title: AutoText(context.tr('برای تأیید بنویس «$word»', 'Type $word to confirm')),
          content: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: CupertinoTextField(controller: typed, autofocus: true, textAlign: TextAlign.center, onChanged: (_) => setS(() {})),
          ),
          actions: [
            CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
            CupertinoDialogAction(
              isDestructiveAction: true,
              onPressed: typed.text.trim().toUpperCase() == word.toUpperCase() ? () => Navigator.of(ctx).pop(true) : null,
              child: AutoText(context.tr('حذف همیشگی', 'Delete forever')),
            ),
          ],
        ),
      ),
    );
    typed.dispose();
    if (sure != true || !context.mounted) return;

    // an unlocked phone in someone else's hand isn't enough: the number itself says yes
    String? code;
    if (Backend.live && Server.hasSession) {
      final phone = store.account?.phone ?? '';
      try {
        await Backend.requestCode(phone);
      } on ApiError catch (e) {
        if (context.mounted) toast(context, e.message);
        return;
      }
      if (!context.mounted) return;
      code = await _askCode(context, phone);
      if (code == null || !context.mounted) return;
    }

    showCupertinoDialog<void>(context: context, barrierDismissible: false, builder: (_) => const Center(child: CupertinoActivityIndicator(radius: 16)));
    try {
      await Backend.deleteAccount(code);
    } on ApiError catch (e) {
      // not deleted on the server: nothing is erased here either
      if (!context.mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      toast(context, e.message);
      return;
    }
    await store.deleteAccountAndData();
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(MaterialPageRoute<void>(builder: (_) => SplashScreen()), (_) => false);
  }

  Future<String?> _askCode(BuildContext context, String phone) async {
    final c = TextEditingController();
    final r = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => CupertinoAlertDialog(
          title: AutoText(context.tr('کد پیامک‌شده رو بنویس', 'Enter the code we texted')),
          content: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AutoText(context.tr('به ${faDigits(phone)} فرستادیم.', 'Sent to $phone.')),
              const SizedBox(height: 10),
              CupertinoTextField(
                controller: c,
                autofocus: true,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                textDirection: TextDirection.ltr,
                maxLength: Backend.codeDigits,
                onChanged: (_) => setS(() {}),
              ),
            ]),
          ),
          actions: [
            CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop()),
            CupertinoDialogAction(
              isDestructiveAction: true,
              onPressed: latinPhone(c.text).length == Backend.codeDigits ? () => Navigator.of(ctx).pop(latinPhone(c.text)) : null,
              child: AutoText(context.tr('حذف حساب', 'Delete account')),
            ),
          ],
        ),
      ),
    );
    c.dispose();
    return r;
  }

  @override
  Widget build(BuildContext context) => SettingsPage(title: context.tr('حساب کاربری', 'Account'), children: sections(context));

  /// The account's groups (number, member since, devices, sync, sign out, delete) — also
  /// shown under the shop's name and logo in «فروشگاه و حساب» (Settings › the top card).
  List<Widget> sections(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final a = store.account;
    return [
      if (a != null && store.isDemo)
        SGroup(
          footer: context.tr('الان فروشگاه نمونه رو می‌بینی. برای استفاده‌ی واقعی با شماره‌ات وارد شو.', 'You’re looking at the sample shop. Sign in with your number to use Inzo for real.'),
          children: [
            STile(icon: Icons.login_rounded, color: C.accent, title: context.tr('خروج از نمونه و ورود', 'Leave the sample and sign in'), onTap: () => store.exitDemo()),
          ],
        )
      else if (a == null)
        SGroup(
          footer: context.tr('اشتراک اینزو به شماره‌ی موبایلت وصله و روی اندروید، آیفون و ویندوز کار می‌کنه.', 'Your Inzo subscription is tied to your mobile number and works on Android, iPhone and Windows.'),
          children: [
            STile(icon: Icons.login_rounded, color: C.accent, title: context.tr('ورود با شماره‌ی موبایل', 'Sign in with mobile number'), onTap: () => ensureSignedIn(context)),
          ],
        )
      else ...[
        SGroup(children: [
          STile(icon: Icons.phone_iphone_rounded, color: const Color(0xFF30C15A), title: context.tr('شماره‌ی موبایل', 'Mobile number'), value: a.shown(fa ? faDigits : (x) => x)),
          STile(icon: Icons.event_rounded, color: const Color(0xFF0A84FF), title: context.tr('عضو از', 'Member since'), value: fa ? jalaliLabel(a.since, withYear: true) : englishDayLabel(a.since, withYear: true)),
          if (Backend.live)
            STile(icon: Icons.devices_rounded, color: const Color(0xFF5E5CE6), title: context.tr('دستگاه‌های واردشده', 'Signed-in devices'), onTap: () => demoBlocked(context) ? null : pushPage(context, const DevicesPage())),
          if (Backend.live)
            STile(icon: Icons.cloud_sync_rounded, color: const Color(0xFF0A84FF), title: context.tr('همگام‌سازی بین دستگاه‌ها', 'Sync between devices'), onTap: () => demoBlocked(context) ? null : pushPage(context, const SyncScreen())),
        ]),
        SGroup(children: [
          STile(
            icon: Icons.logout_rounded,
            color: const Color(0xFF8E8E93),
            title: context.tr('خروج از حساب', 'Sign out'),
            onTap: () async {
              // the key leaves this device with the account: the owner keeps the recovery key first
              final owner = store.team == null || store.team!.isOwner;
              if (owner && SyncEngine.I.hasKey && !SyncEngine.I.recoverySaved) {
                await showRecoveryOnce(context);
                if (!context.mounted) return;
                if (!SyncEngine.I.recoverySaved) {
                  // still not written down: say plainly what's at stake before going on
                  final go = await showCupertinoDialog<bool>(
                    context: context,
                    builder: (ctx) => CupertinoAlertDialog(
                      title: AutoText(context.tr('کلید بازیابی رو یادداشت نکردی', 'You haven’t saved the recovery key')),
                      content: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: AutoText(context.tr(
                            'با همین شماره روی همین دستگاه برگردی، بدون کد باز می‌شه. ولی اگه این دستگاه گم بشه یا پاک بشه و دستگاه دیگه‌ای هم وارد نباشه، اطلاعات همگام‌شده‌ت دیگه برنمی‌گرده؛ اینزو هم نسخه‌ای ازش نداره.',
                            'Coming back with this number on this device opens it without a code. But if this device is lost or wiped and no other device is signed in, your synced data can’t be brought back — Inzo has no copy.')),
                      ),
                      actions: [
                        CupertinoDialogAction(isDefaultAction: true, child: AutoText(context.tr('نشونم بده', 'Show me')), onPressed: () => Navigator.of(ctx).pop(false)),
                        CupertinoDialogAction(isDestructiveAction: true, child: AutoText(context.tr('می‌دونم، خارج شو', 'I understand, sign out')), onPressed: () => Navigator.of(ctx).pop(true)),
                      ],
                    ),
                  );
                  if (!context.mounted) return;
                  if (go != true) {
                    await showRecoveryOnce(context);
                    return;
                  }
                }
              }
              final ok = await showCupertinoDialog<bool>(
                context: context,
                builder: (ctx) => CupertinoAlertDialog(
                  title: AutoText(context.tr('از حساب خارج می‌شی؟', 'Sign out?')),
                  content: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: AutoText(context.tr(
                        'اطلاعات این حساب (چت‌ها، تلگرام و هر چی توی اینزو داری) از روی این دستگاه برداشته می‌شه تا کس دیگه‌ای نبینه. با ورود دوباره با همین شماره، چیزهایی که همگام شدن بدون کد برمی‌گردن؛ تلگرام رو باید دوباره وصل کنی.',
                        'This account’s data (chats, Telegram and everything you keep in Inzo) is taken off this device so nobody else sees it. Sign in again with this number and synced data comes back without a code; Telegram needs connecting again.')),
                  ),
                  actions: [
                    CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
                    CupertinoDialogAction(isDestructiveAction: true, child: AutoText(context.tr('خروج', 'Sign out')), onPressed: () => Navigator.of(ctx).pop(true)),
                  ],
                ),
              );
              if (ok != true || !context.mounted) return;
              showCupertinoDialog<void>(context: context, barrierDismissible: false, builder: (_) => const Center(child: CupertinoActivityIndicator(radius: 16)));
              await store.signOut();
              if (!context.mounted) return;
              Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(MaterialPageRoute<void>(builder: (_) => SplashScreen()), (_) => false);
            },
          ),
        ]),
      ],
      if ((a != null && !store.isDemo) || !Backend.live)
        SGroup(
          footer: context.tr('حساب، اشتراک و همه‌ی اطلاعات اینزو برای همیشه پاک می‌شه.', 'Permanently erases your account, subscription and all Inzo data.'),
          children: [
            STile(icon: Icons.delete_forever_rounded, color: const Color(0xFFFF3B30), title: context.tr('حذف حساب', 'Delete account'), destructive: true, onTap: () => _delete(context)),
          ],
        ),
    ];
  }
}

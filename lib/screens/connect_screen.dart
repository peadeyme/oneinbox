import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter/services.dart';

import '../digits.dart';
import '../app_state.dart';
import '../channels/telegram.dart';
import '../data.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';
import '../media/text_scan.dart' show latinDigits;
import 'proxy_screen.dart';
import 'tg_chat_picker.dart';

/// Real Telegram sign-in: phone → code → (2FA password) → choose chats.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _phone = TextEditingController();
  final _cc = TextEditingController(text: '+98');
  final _code = TextEditingController();
  final _pass = TextEditingController();
  String? _err;
  bool _busy = false;

  TelegramService get _tg => TelegramService.I;

  @override
  void dispose() {
    _phone.dispose();
    _cc.dispose();
    _code.dispose();
    _pass.dispose();
    super.dispose();
  }

  String _normalizePhone(String raw) {
    var p = raw.replaceAll(RegExp(r'[^0-9+]'), '');
    const fa = '۰۱۲۳۴۵۶۷۸۹';
    for (var i = 0; i < 10; i++) {
      p = p.replaceAll(fa[i], '$i');
    }
    if (p.startsWith('00')) p = '+${p.substring(2)}';
    if (p.startsWith('0')) p = '+98${p.substring(1)}';
    if (!p.startsWith('+')) p = '+$p';
    return p;
  }

  Future<void> _run(Future<String?> Function() f) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    final e = await f();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _err = e;
    });
    if (e == null) HapticFeedback.lightImpact();
  }

  String _friendly(String e) {
    final fa = context.isFa;
    if (e.contains('PHONE_NUMBER_INVALID')) return fa ? 'شماره درست نیست' : 'Invalid phone number';
    if (e.contains('PHONE_CODE_INVALID')) return fa ? 'کد اشتباهه' : 'Wrong code';
    if (e.contains('PHONE_CODE_EXPIRED')) return fa ? 'کد منقضی شده؛ دوباره شروع کن' : 'Code expired — start again';
    if (e.contains('PASSWORD_HASH_INVALID')) return fa ? 'رمز دومرحله‌ای اشتباهه' : 'Wrong password';
    if (e.contains('FLOOD')) return fa ? 'تلاش زیاد بود؛ چند دقیقه بعد دوباره امتحان کن' : 'Too many attempts — try again in a few minutes';
    if (e.contains('timeout')) return fa ? 'جوابی نیومد؛ VPN یا پراکسی رو چک کن' : 'No response — check your VPN or proxy';
    return e;
  }

  @override
  Widget build(BuildContext context) {
    // the sample shop connects nothing (0.50)
    if (context.store.isDemo) return const DemoBlockedPage();
    final store = context.store;
    return AnimatedBuilder(
      animation: _tg,
      builder: (context, _) {
        final title = context.tr('اتصال تلگرام', 'Connect Telegram');
        Widget body;
        switch (_tg.step) {
          case TgStep.idle:
            body = _intro(store);
          case TgStep.starting:
            body = _waiting(context.tr('در حال اتصال به تلگرام…', 'Connecting to Telegram…'));
          case TgStep.phone:
            body = _phoneStep();
          case TgStep.qr:
            body = _qrStep();
          case TgStep.code:
            body = _codeStep();
          case TgStep.password:
            body = _passwordStep();
          case TgStep.ready:
            body = _chooseChats(store);
          case TgStep.loggingOut:
            body = _waiting(context.tr('در حال خروج…', 'Signing out…'));
          case TgStep.error:
            body = _errorStep(store);
        }
        return Scaffold(
          backgroundColor: C.settingsBg,
          body: SafeArea(
            child: Column(children: [
              BackHeader(title: title),
              Expanded(
                child: AnimatedSwitcher(
                  duration: Motion.d(320),
                  switchInCurve: kEase,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(position: Tween(begin: const Offset(0.04, 0), end: Offset.zero).animate(a), child: child),
                  ),
                  child: KeyedSubtree(key: ValueKey(_tg.step), child: body),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }

  // ───────────── steps ─────────────

  Widget _hero(String title, String sub) => Column(children: [
        const SizedBox(height: 18),
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(color: Channel.tg.color, shape: BoxShape.circle),
          child: Center(child: BrandIcon(channel: Channel.tg, size: 40, color: Colors.white)),
        ),
        const SizedBox(height: 16),
        AutoText(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: C.ink)),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: AutoText(sub, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: C.sub, height: 1.6)),
        ),
        const SizedBox(height: 22),
      ]);

  Widget _field(TextEditingController c, String hint, {bool ltr = true, bool obscure = false, TextInputType? kb, bool autofocus = true, ValueChanged<String>? onChanged}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: squircle(color: C.card, radius: 14),
        child: Directionality(textDirection: ltr ? TextDirection.ltr : fieldDir(), child: TextField(
          controller: c,
          autofocus: autofocus,
          obscureText: obscure,
          keyboardType: kb,
          inputFormatters: kb == TextInputType.number ? const [LatinDigits()] : null,
          onChanged: onChanged,
          autofillHints: kb == TextInputType.number ? const [AutofillHints.oneTimeCode] : null,
          textDirection: ltr ? TextDirection.ltr : fieldDir(),
          textAlign: ltr ? TextAlign.center : TextAlign.start,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: 1, color: C.ink),
          decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf(hint), hintStyle: TextStyle(color: C.sub3, fontSize: 18)),
        )),
      );

  Widget _errText() => AnimatedSize(
        duration: Motion.d(200),
        child: _err == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.only(top: 10),
                child: AutoText(_friendly(_err!), textAlign: TextAlign.center, style: TextStyle(color: C.red, fontSize: 14)),
              ),
      );

  Widget _button(String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: AnimatedOpacity(
          opacity: _busy ? 0.6 : 1,
          duration: Motion.d(160),
          child: PrimaryButton(label: _busy ? context.tr('صبر کن…', 'Please wait…') : label, onTap: onTap, color: Channel.tg.color),
        ),
      );

  Widget _page(List<Widget> children) => ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 30), children: children);

  Widget _intro(AppState store) {
    final s = store.settings;
    return _page([
      _hero(context.tr('تلگرامت رو به اینزو وصل کن', 'Connect your Telegram'),
          context.tr('قبل از وارد کردن کد، بدون چه اتفاقی می‌افته:', 'Before you type the code, here’s what happens:')),
      _point(Icons.devices_rounded, context.tr('اینزو مثل «تلگرام دسکتاپ» یه دستگاه توی حسابت می‌شه. توی تلگرام ← تنظیمات ← دستگاه‌ها می‌بینیش و هر وقت خواستی از همون‌جا قطعش می‌کنی.',
          'Inzo becomes one device on your account, like Telegram Desktop. You’ll see it in Telegram → Settings → Devices and can end it there any time.')),
      _point(Icons.sms_rounded, context.tr('تلگرام یه کد برات می‌فرسته. فقط همین‌جا واردش کن و به هیچ‌کس، حتی پشتیبانی اینزو، نده.',
          'Telegram sends you a code. Type it only here, and never give it to anyone — not even Inzo support.')),
      _point(Icons.lock_rounded, context.tr('اتصال مستقیم بین همین دستگاه و تلگرامه. سرور اینزو متن چت‌های تلگرامت رو نمی‌گیره، مگر وقتی خودت از هوش مصنوعی برای یه پیام کمک بگیری.',
          'The connection is straight between this device and Telegram. Inzo’s server doesn’t get your Telegram chats, except a message you ask the AI to help with.')),
      _point(Icons.key_rounded, context.tr('اگه رمز دومرحله‌ای داری، اون رو هم خود تلگرام بررسی می‌کنه و جایی ذخیره نمی‌شه.',
          'If you have a two-step password, Telegram itself checks it; it isn’t stored anywhere.')),
      const SizedBox(height: 6),
      Tap(
        scale: 0.98,
        onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const ProxyScreen())),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: squircle(color: C.amberBg, radius: 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.vpn_lock_rounded, color: C.amberText, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: AutoText(
                s.proxyOn && s.proxies.isNotEmpty
                    ? context.tr('پروکسی تلگرام روشنه و برای اتصال استفاده می‌شه. (برای تغییر بزن)', 'Telegram proxy is on and will be used. (Tap to change)')
                    : context.tr('تلگرام تو ایران فیلتره. قبل از ادامه VPN گوشی رو روشن کن، یا اینجا بزن و یه پروکسی اضافه کن.',
                        'Telegram is filtered in Iran. Turn on your VPN first, or tap here to add a proxy.'),
                style: TextStyle(fontSize: 14, color: C.amberText, height: 1.55),
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: C.amberText, size: 20),
          ]),
        ),
      ),
      _button(context.tr('شروع', 'Start'), () => store.startTelegram()),
    ]);
  }

  Widget _point(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 30,
            height: 30,
            decoration: squircle(color: C.accentSoft, radius: 9),
            child: Icon(icon, size: 17, color: C.accent),
          ),
          const SizedBox(width: 10),
          Expanded(child: AutoText(text, style: TextStyle(fontSize: 14, color: C.ink, height: 1.6))),
        ]),
      );

  Widget _waiting(String text) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CupertinoActivityIndicator(radius: 14),
          const SizedBox(height: 16),
          AutoText(text, style: TextStyle(fontSize: 15, color: C.sub)),
          const SizedBox(height: 6),
          AutoText(context.tr('اگه طول کشید، VPN یا پراکسی رو چک کن', 'If this takes long, check your VPN or proxy'), style: TextStyle(fontSize: 13, color: C.sub)),
        ]),
      );

  /// Country code + number (the leading 0 is dropped, like Telegram).
  String _fullPhone() {
    final cc = _normalizePhone(_cc.text).replaceAll(RegExp(r'[^0-9]'), '');
    var n = _normalizePhone(_phone.text).replaceAll(RegExp(r'[^0-9]'), '');
    if (_phone.text.trim().startsWith('+')) return '+$n';
    while (n.startsWith('0')) {
      n = n.substring(1);
    }
    if (cc.isNotEmpty && n.startsWith(cc) && n.length > 10) return '+$n';
    return '+$cc$n';
  }

  static const _countries = [('+98', '🇮🇷'), ('+90', '🇹🇷'), ('+971', '🇦🇪'), ('+49', '🇩🇪'), ('+44', '🇬🇧'), ('+1', '🇺🇸'), ('+93', '🇦🇫'), ('+964', '🇮🇶')];

  Widget _phoneStep() {
    final flag = _countries.where((c) => c.$1 == _cc.text.trim()).map((c) => c.$2).firstOrNull ?? '🌐';
    return _page([
      _hero(context.tr('شماره‌ی تلگرامت', 'Your Telegram number'), context.tr('کشور رو انتخاب کن و شماره رو بدون صفر اول وارد کن', 'Pick your country and enter the number')),
      Directionality(
        textDirection: TextDirection.ltr,
        child: Container(
          height: 58,
          decoration: squircle(color: C.card, radius: 16),
          child: Row(children: [
            PopupMenuButton<String>(
              onSelected: (v) => setState(() => _cc.text = v),
              itemBuilder: (_) => [for (final c in _countries) PopupMenuItem(value: c.$1, child: AutoText('${c.$2}  ${c.$1}'))],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: AutoText(flag, style: const TextStyle(fontSize: 24)),
              ),
            ),
            SizedBox(
              width: 64,
              child: TextField(textDirection: TextDirection.ltr,
                controller: _cc,
                keyboardType: TextInputType.phone,
                inputFormatters: const [LatinDigits()],
                onChanged: (_) => setState(() {}),
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: C.ink),
                decoration: const InputDecoration(border: InputBorder.none, isCollapsed: true),
              ),
            ),
            Container(width: 1, height: 28, color: C.line2),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(textDirection: TextDirection.ltr,
                controller: _phone,
                autofocus: true,
                keyboardType: TextInputType.phone,
                inputFormatters: const [LatinDigits()],
                onChanged: (v) {
                  // Typed 09…? drop the 0 right away, like Telegram.
                  if (v.startsWith('0')) {
                    _phone.text = v.replaceFirst(RegExp(r'^0+'), '');
                    _phone.selection = TextSelection.collapsed(offset: _phone.text.length);
                  }
                },
                style: TextStyle(fontSize: 19, letterSpacing: 1, color: C.ink),
                decoration: InputDecoration(border: InputBorder.none, isCollapsed: true, hintText: '912 000 0000', hintStyle: TextStyle(color: C.sub3)),
              ),
            ),
          ]),
        ),
      ),
      _errText(),
      _button(context.tr('ارسال کد', 'Send code'), () => _run(() => _tg.sendPhone(_fullPhone()))),
      const SizedBox(height: 14),
      Center(
        child: Tap(
          onTap: () => _run(() => _tg.requestQr()),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.qr_code_2_rounded, color: C.accent, size: 20),
              const SizedBox(width: 6),
              AutoText(context.tr('ورود با QR از تلگرام گوشی', 'Sign in with a QR from Telegram on your phone'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w600, fontSize: 15)),
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _qrStep() {
    final link = _tg.qrLink ?? '';
    return _page([
      _hero(context.tr('با تلگرام گوشی اسکن کن', 'Scan with Telegram on your phone'),
          context.tr('تو تلگرام گوشی: تنظیمات ← دستگاه‌ها ← «اتصال دستگاه دسکتاپ» (Link Desktop Device) و این کد رو اسکن کن.', 'In Telegram on your phone: Settings → Devices → Link Desktop Device, then scan this code.')),
      Center(
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: squircle(color: Colors.white, radius: 22),
          child: link.isEmpty ? const SizedBox(width: 220, height: 220, child: Center(child: CupertinoActivityIndicator())) : QrImageView(data: link, size: 220, backgroundColor: Colors.white),
        ),
      ),
      const SizedBox(height: 10),
      AutoText(context.tr('کد هر چند ثانیه خودش عوض می‌شه.', 'The code renews itself every few seconds.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: C.sub)),
      _errText(),
      const SizedBox(height: 8),
      Center(
        child: Tap(
          onTap: _tg.backToPhone,
          child: Padding(padding: const EdgeInsets.all(8), child: AutoText(context.tr('ورود با شماره', 'Use the phone number'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w600, fontSize: 15))),
        ),
      ),
    ]);
  }

  Widget _codeStep() => _page([
        _hero(
          context.tr('کد ورود', 'Login code'),
          _tg.codeHint == 'app'
              ? context.tr('کد رو تو خود اپ تلگرام (از طرف اکانت Telegram) برات فرستادیم.', 'We sent the code to your Telegram app (from the "Telegram" account).')
              : context.tr('کد با پیامک برات فرستاده شد.', 'The code was sent by SMS.'),
        ),
        // the code goes in by itself as soon as the last digit is typed (or pasted)
        _field(_code, '• • • • •', kb: TextInputType.number, onChanged: (v) {
          final digits = latinDigits(v).replaceAll(RegExp(r'[^0-9]'), '');
          if (digits.length >= _tg.codeLength && !_busy) {
            _run(() => _tg.sendCode(digits.substring(0, _tg.codeLength)));
          }
        }),
        _errText(),
        _button(context.tr('تأیید', 'Confirm'), () => _run(() => _tg.sendCode(_code.text.trim()))),
      ]);

  Widget _passwordStep() => _page([
        _hero(
          context.tr('رمز دومرحله‌ای', 'Two-step password'),
          (_tg.passwordHint ?? '').isEmpty
              ? context.tr('اکانتت رمز دومرحله‌ای داره.', 'Your account has a two-step password.')
              : context.tr('راهنمای رمز: ${_tg.passwordHint}', 'Hint: ${_tg.passwordHint}'),
        ),
        _field(_pass, context.tr('رمز', 'Password'), obscure: true),
        _errText(),
        _button(context.tr('ورود', 'Sign in'), () => _run(() => _tg.sendPassword(_pass.text))),
      ]);

  String _pickedTitle(int id) {
    final c = _tg.chats[id];
    final type = c?['type'] as Map?;
    if (type?['@type'] == 'chatTypePrivate' && (type?['user_id'] as num?)?.toInt() == (_tg.me?['id'] as num?)?.toInt()) {
      return context.tr('پیام‌های ذخیره‌شده', 'Saved Messages');
    }
    final t = (c?['title'] ?? '').toString();
    return t.isEmpty ? 'Telegram' : t;
  }

  IconData _pickedIcon(int id) {
    final type = _tg.chats[id]?['type'] as Map?;
    final t = type?['@type'];
    if (t == 'chatTypePrivate') {
      return (type?['user_id'] as num?)?.toInt() == (_tg.me?['id'] as num?)?.toInt() ? Icons.bookmark_rounded : Icons.person_rounded;
    }
    if (t == 'chatTypeSupergroup' && type?['is_channel'] == true) return Icons.campaign_rounded;
    return Icons.groups_rounded;
  }

  Widget _chooseChats(AppState store) {
    final s = store.settings;
    final first = !s.tgConnected;
    final me = _tg.me;
    final name = me == null ? '' : '${me['first_name'] ?? ''} ${me['last_name'] ?? ''}'.trim();
    final phone = me?['phone_number']?.toString() ?? '';
    void toggleFolder(int id) {
      HapticFeedback.selectionClick();
      store.updateSettings((x) {
        if (x.tgFolders.contains(id)) {
          x.tgFolders.remove(id);
        } else {
          x.tgFolders.add(id);
        }
      });
    }

    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: [
      if (first)
        _hero(context.tr('وارد شدی ✓', 'You are signed in ✓'), context.tr('حالا بگو کدوم گفتگوها وارد اینزو بشن.', 'Now choose which chats come into Inzo.'))
      else
        SGroup(children: [
          STile(icon: Icons.person_rounded, color: Channel.tg.color, title: name.isEmpty ? 'Telegram' : name, subtitle: phone.isEmpty ? null : '+$phone', trailing: Pill(text: context.tr('متصل', 'Connected'), bg: C.greenBg, ink: C.greenInk)),
        ]),
      SGroup(
        header: context.tr('نوع گفتگو', 'Chat types'),
        footer: context.tr('اینزو فقط پیوی‌ها رو میاره؛ گروه، کانال یا ربات رو اگه خواستی، پایین دونه‌دونه اضافه کن.',
            'Inzo brings private chats only; add a group, channel or bot one by one below if you want.'),
        children: [
          SSwitch(icon: Icons.person_rounded, color: const Color(0xFF0A84FF), title: context.tr('همه‌ی پیوی‌ها', 'All private chats'), value: s.tgPv, onChanged: (v) => store.updateSettings((x) => x.tgPv = v)),
        ],
      ),
      SGroup(
        header: context.tr('گفتگوهای انتخابی', 'Hand-picked chats'),
        footer: context.tr(
          'هر گفتگویی رو جدا اضافه کن؛ مثلاً پیام‌های ذخیره‌شده، یه گروه، یه ربات یا یه کانال خاص. همون‌جا می‌تونی پینش هم کنی.',
          'Add any single chat — Saved Messages, a group, a bot or one channel. You can pin it there too.',
        ),
        children: [
          for (final id in s.tgPicked.take(6))
            STile(
              icon: _pickedIcon(id),
              color: const Color(0xFF5856D6),
              title: _pickedTitle(id),
              trailing: s.tgPins.contains(id) ? Icon(Icons.push_pin_rounded, size: 18, color: C.accent) : null,
              onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const TgChatPicker())),
            ),
          if (s.tgPicked.length > 6)
            STile(
              icon: Icons.more_horiz_rounded,
              color: const Color(0xFF8E8E93),
              title: context.tr('و ${num2(s.tgPicked.length - 6, true)} گفتگوی دیگه', 'and ${s.tgPicked.length - 6} more'),
              onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const TgChatPicker())),
            ),
          STile(
            icon: Icons.add_rounded,
            color: C.accent,
            title: context.tr('افزودن گفتگو', 'Add chats'),
            onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const TgChatPicker())),
          ),
        ],
      ),
      SGroup(
        header: context.tr('فولدرهای تلگرامت', 'Your Telegram folders'),
        footer: _tg.folders.isEmpty
            ? context.tr('فولدری تو تلگرامت نیست؛ همه‌ی گفتگوهای انتخاب‌شده میان.', 'No folders in your Telegram — all chosen chats come in.')
            : context.tr('اگه فولدری انتخاب کنی، فقط گفتگوهای همون فولدرها میان.', 'Pick folders to bring in only their chats.'),
        children: [
          for (final f in _tg.folders)
            STile(
              icon: Icons.folder_rounded,
              color: const Color(0xFF1FB6C1),
              title: f.$2,
              onTap: () => toggleFolder(f.$1),
              trailing: OiSwitch(value: s.tgFolders.contains(f.$1)),
            ),
          if (_tg.folders.isEmpty) STile(icon: Icons.folder_off_rounded, color: const Color(0xFF8E8E93), title: context.tr('بدون فولدر', 'No folders')),
        ],
      ),
      SGroup(
        footer: context.tr('پیام خوش‌آمد و پاسخ خودکار برای تلگرام خاموشه، چون این اکانت ممکنه گفتگوهای شخصی هم داشته باشه.',
            'Welcome message and auto-reply are off for Telegram, since this account may also have personal chats.'),
        children: [
          SSwitch(icon: Icons.smart_toy_rounded, color: const Color(0xFF5856D6), title: context.tr('دستیار هوشمند روی تلگرام', 'Assistant on Telegram'), value: s.tgAutomate, onChanged: (v) => store.updateSettings((x) => x.tgAutomate = v)),
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(top: 22),
        child: PrimaryButton(
          label: first ? context.tr('اتصال', 'Connect') : context.tr('ذخیره', 'Save'),
          color: Channel.tg.color,
          onTap: () {
            HapticFeedback.mediumImpact();
            store.telegramConnected();
            Navigator.of(context).maybePop();
            toast(context, context.tr('تلگرام وصل شد', 'Telegram connected'));
          },
        ),
      ),
      if (!first)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Tap(
            onTap: () async {
              final ok = await showCupertinoDialog<bool>(
                context: context,
                builder: (ctx) => CupertinoAlertDialog(
                  title: AutoText(context.tr('قطع اتصال تلگرام؟', 'Disconnect Telegram?')),
                  content: AutoText(context.tr('اینزو از اکانتت خارج می‌شه و گفتگوهای تلگرام از اینزو پاک می‌شن. تو خود تلگرام چیزی پاک نمی‌شه.',
                      'Inzo signs out and Telegram chats are removed from Inzo. Nothing is deleted in Telegram.')),
                  actions: [
                    CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
                    CupertinoDialogAction(isDestructiveAction: true, child: AutoText(context.tr('قطع اتصال', 'Disconnect')), onPressed: () => Navigator.of(ctx).pop(true)),
                  ],
                ),
              );
              if (ok == true) store.disconnectTelegram();
            },
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Center(child: AutoText(context.tr('قطع اتصال', 'Disconnect'), style: TextStyle(color: C.red, fontWeight: FontWeight.w600, fontSize: 15))),
            ),
          ),
        ),
    ]);
  }

  Widget _errorStep(AppState store) {
    final e = _tg.error;
    final text = switch (e) {
      'api' => context.tr('API تلگرام تو این نسخه تنظیم نشده. Secretهای TG_API_ID و TG_API_HASH رو تو GitHub چک کن و دوباره بساز.',
          'Telegram API is not set in this build. Check the TG_API_ID and TG_API_HASH secrets on GitHub and rebuild.'),
      'lib' => context.tr('کتابخانه‌ی تلگرام تو این نسخه نصب نشده.', 'The Telegram library is missing from this build.'),
      _ => e ?? '',
    };
    return _page([
      _hero(context.tr('اتصال انجام نشد', 'Could not connect'), text),
      _button(context.tr('تلاش دوباره', 'Try again'), () => store.startTelegram()),
    ]);
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'account_screen.dart';
import 'home_shell.dart';
import 'splash_screen.dart';

/// First launch: three short steps, then the inbox.
class OnboardingScreen extends StatefulWidget {
  OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  int _page = 0;

  /// Personal or business comes second, so what follows is only about that one:
  /// welcome · mode · connect · (business) the shop's six steps.
  static const _mode = 1;
  int get _last => context.store.settings.modeChosen && context.store.settings.personal ? 2 : 3;

  void _next() {
    HapticFeedback.selectionClick();
    if (_page == _mode && !context.store.settings.modeChosen) {
      toast(context, context.tr('اول انتخاب کن: شخصی یا کسب‌وکار', 'Pick one first: personal or business'));
      return;
    }
    if (_page < _last) {
      _pages.animateToPage(_page + 1, duration: Motion.d(420), curve: kEase);
    } else {
      _finish();
    }
  }

  /// «رد کردن»: straight to the one question that has to be answered, then to the number.
  void _skip() {
    if (!context.store.settings.modeChosen && _page != _mode) {
      _pages.animateToPage(_mode, duration: Motion.d(420), curve: kEase);
    } else {
      _finish();
    }
  }

  void _pickMode(bool personal) {
    HapticFeedback.selectionClick();
    context.store.updateSettings((x) => x
      ..personal = personal
      ..modeChosen = true
      ..modePickedAt = DateTime.now().millisecondsSinceEpoch);
    setState(() {});
  }

  Future<void> _finish() async {
    final store = context.store;
    if (!store.settings.modeChosen) {
      if (_page != _mode) _pages.animateToPage(_mode, duration: Motion.d(420), curve: kEase);
      toast(context, context.tr('اول انتخاب کن: شخصی یا کسب‌وکار', 'Pick one first: personal or business'));
      return;
    }
    // Sign in once at the start so the subscription is saved to the owner's number.
    if (store.account == null) {
      final ok = await ensureSignedIn(context);
      if (!ok || !mounted) return;
    }
    store.updateSettings((x) => x.onboarded = true);
    Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 400),
      pageBuilder: (_, __, ___) => HomeShell(),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final me = context.store.settings.modeChosen && context.store.settings.personal;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Tap(
              onTap: _skip,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: AutoText(context.tr('رد کردن', 'Skip'), style: TextStyle(color: C.sub, fontSize: 15)),
              ),
            ),
          ),
          Expanded(
            child: PageView(
              controller: _pages,
              onPageChanged: (i) => setState(() => _page = i),
              children: [
                _step(
                  InzoMark(size: 110),
                  context.tr('همه‌ی گفتگوها، یکجا', 'All your conversations, one zone'),
                  context.tr('تلگرام، اینستاگرام، واتس‌اپ، بله و روبیکا کنار هم؛ با دستیاری که کمکت می‌کنه زودتر جواب بدی.',
                      'Telegram, Instagram, WhatsApp, Bale and Rubika side by side — with an assistant that helps you reply faster.'),
                ),
                _modeStep(context),
                _step(
                  // 3 × 2 grid: always fits inside the screen, whatever the phone width.
                  SizedBox(
                    width: 3 * 62 + 2 * 16,
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 16,
                      runSpacing: 16,
                      children: [
                        for (final ch in Channel.values.where((c) => c != Channel.et))
                          Container(
                            width: 62,
                            height: 62,
                            decoration: BoxDecoration(color: ch.color, borderRadius: BorderRadius.circular(18)),
                            child: Center(child: BrandIcon(channel: ch, size: 30, color: Colors.white)),
                          ),
                      ],
                    ),
                  ),
                  context.tr('هر وقت خواستی وصلشون کن', 'Connect them whenever you like'),
                  me
                      ? context.tr('لازم نیست الان چیزی وصل کنی. توی صفحه‌ی اول، روی هر برنامه بزن تا وصل بشه.', 'No need to connect anything now. On the first screen, tap an app to connect it.')
                      : context.tr('لازم نیست الان چیزی وصل کنی. توی صفحه‌ی اول، کارت «آماده‌سازی فروشگاه» قدم‌به‌قدم برنامه‌ها رو باهات وصل می‌کنه.',
                      'No need to connect anything now. On the first screen, the "Shop setup" card walks you through connecting your channels.'),
                ),
                if (!me) _step(
                  Container(
                    width: 96,
                    height: 96,
                    decoration: squircle(color: C.accentSoft, radius: 28),
                    child: Icon(Icons.checklist_rounded, size: 46, color: C.accent),
                  ),
                  context.tr('شش قدم تا آماده‌ی فروش', 'Six steps to ready'),
                  context.tr('اسم و لوگوی فروشگاه، برنامه‌ها، شماره کارت، ارسال و قوانین فروشگاه رو هر وقت فرصت کردی از همون کارت کامل کن. هر قدم رو می‌شه بعداً هم انجام داد.',
                      'Shop name and logo, channels, card number, shipping and shop rules: finish them from that card whenever you have time. Every step can wait.'),
                ),
              ],
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i <= _last; i++)
              AnimatedContainer(
                duration: Motion.d(260),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: i == _page ? 22 : 7,
                height: 7,
                decoration: BoxDecoration(color: i == _page ? C.accent : C.line2, borderRadius: BorderRadius.circular(4)),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
            child: PrimaryButton(label: _page < _last ? context.tr('بعدی', 'Next') : context.tr('ورود با شماره', 'Continue with your number'), onTap: _next),
          ),
        ]),
      ),
    );
  }

  /// Personal or business — asked before the phone number (0.48); changeable later in Settings.
  Widget _modeStep(BuildContext context) {
    final st = context.store.settings;
    Widget option(bool personal, IconData icon, String title, String sub) {
      final on = st.modeChosen && st.personal == personal;
      return Tap(
        scale: 0.98,
        onTap: () => _pickMode(personal),
        child: AnimatedContainer(
          duration: Motion.d(200),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: on ? C.accentSoft : C.field,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: on ? C.accent : Colors.transparent, width: 1.5),
          ),
          child: Row(children: [
            Icon(icon, color: on ? C.accent : C.sub, size: 28),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
                const SizedBox(height: 3),
                AutoText(sub, style: TextStyle(fontSize: 14, color: C.sub, height: 1.55)),
              ]),
            ),
            Icon(on ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: on ? C.accent : C.sub3),
          ]),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AutoText(context.tr('اینزو رو برای چی می‌خوای؟', 'What will you use Inzo for?'),
            textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: C.ink)),
        const SizedBox(height: 8),
        AutoText(context.tr('بعداً هم از تنظیمات عوض می‌شه.', 'You can change this later in Settings.'),
            textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: C.sub)),
        const SizedBox(height: 24),
        option(false, Icons.storefront_rounded, context.tr('کسب‌وکار', 'Business'),
            context.tr('سفارش، فروش، سایت فروشگاه، پاسخ خودکار و دستیار.', 'Orders, sales, online store, auto-reply and assistant.')),
        option(true, Icons.person_rounded, context.tr('شخصی', 'Personal'),
            context.tr('همه‌ی پیام‌ها یه‌جا با دستیار، سبک و رایگان.', 'All your messages in one place with the assistant — light and free.')),
      ]),
    );
  }

  Widget _step(Widget art, String title, String body, {Widget? action}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Appear(child: art),
          const SizedBox(height: 32),
          AutoText(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: C.ink)),
          const SizedBox(height: 12),
          AutoText(body, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: C.sub, height: 1.6)),
          if (action != null) ...[const SizedBox(height: 28), action],
        ]),
      );
}

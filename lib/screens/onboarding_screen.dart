import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'account_screen.dart';
import 'connect_screen.dart';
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

  void _next() {
    HapticFeedback.selectionClick();
    if (_page < 2) {
      _pages.animateToPage(_page + 1, duration: Motion.d(420), curve: kEase);
    } else {
      _finish();
    }
  }

  Future<void> _finish() async {
    final store = context.store;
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
    final store = context.store;
    final s = store.settings;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Tap(
              onTap: _finish,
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
                  context.tr('پیوی‌های تلگرام، بله، ایتا، روبیکا و سایتت کنار هم؛ با دستیاری که کمکت می‌کنه زودتر جواب بدی و بیشتر بفروشی. اینستاگرام و واتساپ هم به‌زودی.',
                      'Telegram, Bale, Eitaa, Rubika and your website side by side — with an assistant that helps you reply faster and sell more. Instagram and WhatsApp are coming soon.'),
                ),
                _step(
                  // 3 × 2 grid: always fits inside the screen, whatever the phone width.
                  SizedBox(
                    width: 3 * 62 + 2 * 16,
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 16,
                      runSpacing: 16,
                      children: [
                        for (final ch in Channel.values)
                          Container(
                            width: 62,
                            height: 62,
                            decoration: BoxDecoration(color: ch.color, borderRadius: BorderRadius.circular(18)),
                            child: Center(child: BrandIcon(channel: ch, size: 30, color: Colors.white)),
                          ),
                      ],
                    ),
                  ),
                  context.tr('کانال‌هات رو وصل کن', 'Connect your channels'),
                  context.tr('تلگرام همین الان با شماره و کد وصل می‌شه. اینستاگرام و واتساپ هم به‌زودی.',
                      'Telegram connects right now with your number and a code. Instagram and WhatsApp are coming soon.'),
                  action: PrimaryButton(
                    label: context.tr('اتصال تلگرام', 'Connect Telegram'),
                    icon: Icons.send_rounded,
                    onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => ConnectScreen())),
                  ),
                ),
                _step(
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(28)),
                    child: Icon(Icons.credit_card_rounded, size: 46, color: C.accent),
                  ),
                  context.tr('آماده‌ی فروش', 'Ready to sell'),
                  context.tr('شماره کارتت رو وارد کن تا «درخواست پرداخت» با یه لمس برای مشتری فرستاده بشه.', 'Add your card number so payment requests go out in one tap.'),
                  action: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(14)),
                    child: TextFormField(
                      initialValue: s.cardNumber,
                      keyboardType: TextInputType.number,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(16)],
                      onChanged: (v) => store.updateSettings((x) => x.cardNumber = v),
                      style: TextStyle(fontSize: 18, letterSpacing: 1.5, color: C.ink),
                      decoration: InputDecoration(border: InputBorder.none, hintText: '6037 ....', hintStyle: TextStyle(color: C.sub)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < 3; i++)
              AnimatedContainer(
                duration: Motion.d(250),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: i == _page ? 22 : 7,
                height: 7,
                decoration: BoxDecoration(color: i == _page ? C.accent : C.line2, borderRadius: BorderRadius.circular(4)),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
            child: PrimaryButton(label: _page < 2 ? context.tr('بعدی', 'Next') : context.tr('شروع', 'Get started'), onTap: _next),
          ),
        ]),
      ),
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

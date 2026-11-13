import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';
import 'onboarding_screen.dart';
import 'splash_screen.dart';

/// First launch: pick the app language before anything else.
class LanguageScreen extends StatefulWidget {
  const LanguageScreen({super.key});

  @override
  State<LanguageScreen> createState() => _LanguageScreenState();
}

class _LanguageScreenState extends State<LanguageScreen> {
  late String _lang;

  @override
  void initState() {
    super.initState();
    final device = WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    _lang = device == 'fa' ? 'fa' : (device == 'en' ? 'en' : AppScope.read(context).lang);
  }

  void _pick(String l) {
    HapticFeedback.selectionClick();
    setState(() => _lang = l);
    final store = context.store;
    if (store.lang != l) store.toggleLang();
  }

  void _go() {
    final store = context.store;
    if (store.lang != _lang) store.toggleLang();
    store.updateSettings((x) => x.langChosen = true);
    Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 420),
      pageBuilder: (_, __, ___) => OnboardingScreen(),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  Widget _option(String id, String title, String sub) {
    final on = _lang == id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Tap(
        scale: 0.98,
        onTap: () => _pick(id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: kEase,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          decoration: BoxDecoration(
            color: on ? C.accentSoft : C.field,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: on ? C.accent : Colors.transparent, width: 1.6),
          ),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(title, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: C.ink)),
                const SizedBox(height: 2),
                AutoText(sub, style: TextStyle(fontSize: 13.5, color: C.sub)),
              ]),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: on ? C.accent : Colors.transparent,
                border: Border.all(color: on ? C.accent : C.sub3, width: 2),
              ),
              child: on ? const Icon(Icons.check_rounded, size: 15, color: Colors.white) : null,
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fa = _lang == 'fa';
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Spacer(flex: 2),
            Center(child: Appear(child: InzoMark(size: 84))),
            const SizedBox(height: 26),
            AutoText(fa ? 'زبان برنامه' : 'Choose your language', textAlign: TextAlign.center, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: C.ink)),
            const SizedBox(height: 8),
            AutoText(fa ? 'بعداً هم از تنظیمات قابل تغییره' : 'You can change it later in Settings', textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, color: C.sub)),
            const Spacer(),
            _option('fa', 'فارسی', 'Persian'),
            _option('en', 'English', 'انگلیسی'),
            const Spacer(),
            PrimaryButton(label: fa ? 'ادامه' : 'Continue', onTap: _go),
            const SizedBox(height: 20),
          ]),
        ),
      ),
    );
  }
}

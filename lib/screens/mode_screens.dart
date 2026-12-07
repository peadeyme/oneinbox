import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../ops.dart';
import '../settings_kit.dart' show pushPage;
import '../theme.dart';
import '../widgets.dart';
import 'setup_screen.dart' show SetupStep, SetupShopScreen, SetupFactsScreen;

/// Business → personal: what goes, what stays, and a typed «yes».
class ModeToPersonalScreen extends StatefulWidget {
  const ModeToPersonalScreen({super.key});

  @override
  State<ModeToPersonalScreen> createState() => _ModeToPersonalScreenState();
}

class _ModeToPersonalScreenState extends State<ModeToPersonalScreen> {
  final _typed = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  String _word(BuildContext context) => context.tr('شخصی', 'personal');

  Future<void> _go() async {
    setState(() => _busy = true);
    final store = context.store;
    final err = await store.switchMode(true);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      toast(context, err);
      return;
    }
    Ops.event('mode', k: 'personal', v: 'from_business');
    Navigator.of(context).popUntil((r) => r.isFirst);
    toast(context, context.tr('حالت شخصی شد؛ تا ۷ روز با برگشت به کسب‌وکار همه‌چی سر جاشه', 'Personal now — switch back within 7 days and everything returns'));
  }

  Widget _row(IconData icon, String text, {String? count}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          Icon(icon, size: 20, color: C.sub),
          const SizedBox(width: 12),
          Expanded(child: AutoText(text, style: TextStyle(fontSize: 14.5, color: C.ink, height: 1.5))),
          if (count != null) AutoText(count, style: TextStyle(fontSize: 13, color: C.sub)),
        ]),
      );

  Widget _card(String title, List<Widget> rows) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
        decoration: BoxDecoration(color: C.group, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoText(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: C.sub)),
          const SizedBox(height: 4),
          ...rows,
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final sub = store.subscription;
    final paidDays = sub.active && !sub.free ? sub.daysLeft : 0;
    final word = _word(context);
    final ok = _typed.text.trim().toLowerCase() == word;
    final member = store.team?.isMember == true;
    return Scaffold(
      appBar: AppBar(title: AutoText(context.tr('رفتن به حالت شخصی', 'Switch to personal'))),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 24), children: [
          if (member)
            AutoText(context.tr('تو عضو تیم یه فروشگاهی؛ حالت فروشگاه رو فقط صاحبش می‌تونه عوض کنه.', 'You’re on a shop’s team — only its owner can change its mode.'),
                style: TextStyle(fontSize: 14.5, color: C.ink, height: 1.7))
          else ...[
            _card(context.tr('دیگه نشون داده نمی‌شن', 'No longer shown'), [
              _row(Icons.inventory_2_outlined, context.tr('محصولات و انبار', 'Products and stock'), count: num2(store.products.length, fa)),
              _row(Icons.receipt_long_outlined, context.tr('سفارش‌ها و فاکتورها', 'Orders and invoices'), count: num2(store.orders.length, fa)),
              _row(Icons.person_outline_rounded, context.tr('یادداشت‌ها و آدرس‌های مشتری‌ها', 'Customers’ notes and addresses')),
              _row(Icons.language_rounded, context.tr('سایت فروشگاه (همین الان از دسترس خارج می‌شه)', 'Your online store (offline right away)')),
              _row(Icons.groups_outlined, context.tr('تیم و اپراتورها (دسترسی‌شون متوقف می‌شه)', 'Team and operators (paused)')),
              _row(Icons.storefront_outlined, context.tr('اینزو به اینزو', 'Inzo to Inzo')),
              _row(Icons.insights_outlined, context.tr('رادار فروش، خلاصه‌ی روز و گزارش‌ها', 'Sales radar, daily summary and reports')),
              _row(Icons.bolt_outlined, context.tr('ابزارهای فروش و اتوماسیون‌ها', 'Selling tools and automations')),
            ]),
            _card(context.tr('می‌مونه', 'Stays'), [
              _row(Icons.forum_outlined, context.tr('همه‌ی پیام‌رسان‌ها و پیام‌ها (اینستاگرام و واتس‌اپ هم)', 'Every app and its messages (Instagram and WhatsApp too)')),
              _row(Icons.auto_awesome_outlined, context.tr('دستیار و پاسخ آماده (رایگان، با سقف ماهانه)', 'The assistant and ready replies (free, monthly allowance)')),
            ]),
            if (paidDays > 0)
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: C.group, borderRadius: BorderRadius.circular(18)),
                child: AutoText(
                    context.tr('${num2(paidDays, true)} روز باقی‌مونده‌ی اشتراکت فریز می‌شه و هر وقت برگردی به کسب‌وکار، از همون‌جا ادامه پیدا می‌کنه.',
                        'The $paidDays days left on your plan are frozen and continue whenever you switch back to business.'),
                    style: TextStyle(fontSize: 13.5, color: C.ink, height: 1.7)),
              ),
            Container(
              margin: const EdgeInsets.only(bottom: 18),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: C.redBg, borderRadius: BorderRadius.circular(18)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.warning_amber_rounded, color: C.red, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: AutoText(
                      context.tr('بعد از ۷ روز همه‌ی اطلاعات کسب‌وکارت (محصولات، سفارش‌ها، سایت، تیم و…) کامل حذف می‌شه و قابل بازیابی نیست. تا اون موقع با برگشت به کسب‌وکار همه‌چی سر جاشه.',
                          'After 7 days everything of your business (products, orders, site, team…) is erased for good and can’t be recovered. Until then, switching back brings it all back.'),
                      style: TextStyle(fontSize: 13.5, color: C.red, height: 1.7, fontWeight: FontWeight.w600)),
                ),
              ]),
            ),
            AutoText(context.tr('برای تأیید بنویس «$word»', 'To confirm, type “$word”'), style: TextStyle(fontSize: 13.5, color: C.sub)),
            const SizedBox(height: 8),
            TextField(
              controller: _typed,
              autocorrect: false,
              textAlign: TextAlign.center,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: word,
                filled: true,
                fillColor: C.field,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 14),
            Opacity(
              opacity: ok && !_busy ? 1 : 0.4,
              child: PrimaryButton(
                label: _busy ? context.tr('صبر کن…', 'One moment…') : context.tr('رفتن به حالت شخصی', 'Switch to personal'),
                color: C.red,
                onTap: () {
                  if (ok && !_busy) {
                    HapticFeedback.heavyImpact();
                    _go();
                  }
                },
              ),
            ),
            const SizedBox(height: 8),
            Center(child: TextButton(onPressed: () => Navigator.of(context).pop(), child: AutoText(context.tr('بمونه کسب‌وکار', 'Keep business')))),
          ],
        ]),
      ),
    );
  }
}

/// Personal → business: the shop's details first, then it's switched on.
/// (Within the seven days after leaving business, everything is still there: one tap.)
class BusinessSwitchScreen extends StatefulWidget {
  const BusinessSwitchScreen({super.key});

  @override
  State<BusinessSwitchScreen> createState() => _BusinessSwitchScreenState();
}

class _BusinessSwitchScreenState extends State<BusinessSwitchScreen> {
  bool _busy = false;

  Future<void> _go() async {
    setState(() => _busy = true);
    final store = context.store;
    final frozen = store.frozenDays;
    final err = await store.switchMode(false);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      toast(context, err);
      return;
    }
    Ops.event('mode', k: 'business', v: 'from_personal');
    Navigator.of(context).popUntil((r) => r.isFirst);
    toast(
        context,
        frozen > 0
            ? context.tr('کسب‌وکار فعال شد؛ ${num2(frozen, true)} روز اشتراکت برگشت', 'Business is on — your $frozen frozen days are back')
            : context.tr('کسب‌وکار فعال شد؛ بقیه‌ی راه‌اندازی از کارت بالای چت‌ها', 'Business is on — finish setting up from the card above your chats'));
  }

  Widget _step(int n, String title, String hint, bool done, VoidCallback onTap) => Tap(
        scale: 0.99,
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: C.group, borderRadius: BorderRadius.circular(18), border: Border.all(color: done ? C.greenInk.withValues(alpha: 0.35) : C.line)),
          child: Row(children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: done ? C.greenBg : C.field),
              child: done ? Icon(Icons.check_rounded, size: 18, color: C.greenInk) : Text(faDigits('$n'), style: TextStyle(fontWeight: FontWeight.w800, color: C.sub)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
                const SizedBox(height: 2),
                AutoText(hint, style: TextStyle(fontSize: 12.5, color: C.sub, height: 1.5)),
              ]),
            ),
            Icon(Icons.chevron_left_rounded, color: C.sub3),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final steps = {for (final s in SetupStep.of(store)) s.id: s};
    final shop = steps['shop']?.done ?? false;
    final facts = steps['facts']?.done ?? false;
    final kept = store.bizOffAt != null;
    final ready = kept || (shop && facts);
    final doneN = (shop ? 1 : 0) + (facts ? 1 : 0);
    final cur = doneN >= 2 ? 2 : doneN + 1;
    return Scaffold(
      appBar: AppBar(title: AutoText(context.tr('رفتن به حالت کسب‌وکار', 'Switch to business'))),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 24), children: [
          if (kept) ...[
            AutoText(
                context.tr('اطلاعات کسب‌وکارت هنوز سر جاشه${store.bizEraseAt != null ? ' (تا ${listTime(store.bizEraseAt!, true)})' : ''}؛ با فعال کردن همه‌چی برمی‌گرده.',
                    'Your business data is still here${store.bizEraseAt != null ? ' (until ${listTime(store.bizEraseAt!, false)})' : ''} — switching brings it all back.'),
                style: TextStyle(fontSize: 14.5, color: C.ink, height: 1.7)),
            const SizedBox(height: 16),
          ] else ...[
            AutoText(context.tr('قبل از فعال شدن، این دو مرحله رو کامل کن:', 'Before it’s switched on, finish these two steps:'), style: TextStyle(fontSize: 14.5, color: C.ink, height: 1.7)),
            AutoText(context.tr('مرحله‌ی ${num2(cur, true)} از ۲', 'Step $cur of 2'), style: TextStyle(fontSize: 12.5, color: C.sub)),
            const SizedBox(height: 14),
            _step(1, context.tr('اطلاعات فروشگاه', 'Shop details'), context.tr('اسم، نوع کالا، شماره کارت', 'Name, what you sell, card number'), shop,
                () => pushPage(context, const SetupShopScreen())),
            _step(2, context.tr('ارسال و آشنا کردن دستیار', 'Shipping and the assistant'), context.tr('روش‌های ارسال با قیمت و زمان، مرجوعی، سایزبندی', 'Couriers with price and time, returns, sizing'), facts,
                () => pushPage(context, const SetupFactsScreen())),
            const SizedBox(height: 4),
            AutoText(context.tr('محصولات، سایت و اتصال‌ها رو بعدش از کارت «راه‌اندازی فروشگاه» ادامه بده.', 'Products, your site and connections continue from the «Set up your shop» card afterwards.'),
                style: TextStyle(fontSize: 12.5, color: C.sub, height: 1.6)),
          ],
          if (store.frozenDays > 0) ...[
            const SizedBox(height: 12),
            AutoText(context.tr('${num2(store.frozenDays, fa)} روز اشتراک فریزشده‌ت با فعال شدن برمی‌گرده.', 'Your ${store.frozenDays} frozen days come back when it’s on.'),
                style: TextStyle(fontSize: 13, color: C.greenInk, height: 1.6)),
          ],
          const SizedBox(height: 18),
          Opacity(
            opacity: ready && !_busy ? 1 : 0.4,
            child: PrimaryButton(
              label: _busy ? context.tr('صبر کن…', 'One moment…') : context.tr('فعال کردن حالت کسب‌وکار', 'Switch business on'),
              onTap: () {
                if (ready && !_busy) _go();
              },
            ),
          ),
        ]),
      ),
    );
  }
}

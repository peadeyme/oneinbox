import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/sales_agent.dart';
import '../ai/seller_report.dart';
import '../app_state.dart';
import '../data.dart';
import '../settings_kit.dart';
import '../store/store_screens.dart' show ProductsScreen, StoreShippingScreen;
import '../team.dart';
import '../theme.dart';
import '../ui_kit.dart';
import '../widgets.dart';
import 'assistant_settings.dart';
import 'chat_screen.dart';
import 'receipt_review_screen.dart';
import 'setup_screen.dart' show BizAboutScreen;
import 'waitlist_screen.dart';

const _green = Color(0xFF1E8E5A);
const _orange = Color(0xFFB85C00);
const _indigo = Color(0xFF5A4BDB);
const _blue = Color(0xFF2271C3);

/// K1 (24-12): «مرکز فروش»: what the seller did today, what waits for you, the sales going on,
/// and who didn't buy and why. One page, the things to do first.
class SalesCenterPage extends StatefulWidget {
  const SalesCenterPage({super.key});

  @override
  State<SalesCenterPage> createState() => _SalesCenterPageState();
}

class _SalesCenterPageState extends State<SalesCenterPage> {
  int _days = 1;

  @override
  void initState() {
    super.initState();
    SellerLog.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  Widget _num(String big, String small) => Expanded(
        child: Padding(
          padding: const EdgeInsets.only(right: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // the same height for all three, however long the number is
            SizedBox(
              height: 32,
              child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.bottomStart, child: AutoText(big, style: TextStyle(fontSize: 22, height: 1.3, fontWeight: FontWeight.w800, color: C.ink))),
            ),
            AutoText(small, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.5, color: C.sub)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final s = store.settings;
    final r = SellerReport.of(store, days: _days);
    final level = sellerLevel(s);
    final ready = SellerReady.of(store);
    final canMoney = store.can(Perm.reports);
    final waiting = store.conversations.where((c) => c.handedAt != null && store.needsYou(c)).toList()..sort((a, b) => b.lastAt.compareTo(a.lastAt));
    final open = SalesAgent.openSales(store).where((x) => x.$2 != SaleStage.receipt).toList();
    final off = s.salesOffUntil;
    return SettingsPage(title: context.tr('مرکز فروش', 'Sales centre'), children: [
      // on / off, and what it needs
      Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
        decoration: squircle(color: C.card, radius: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(context.tr('فروشنده‌ی هوشمند', 'Smart seller'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: C.ink)),
                AutoText(
                  switch (level) {
                    'sell' => context.tr('روشنه و خودش می‌فروشه', 'On and selling'),
                    'answer' => context.tr('سؤال‌ها رو جواب می‌ده، فروش با خودت', 'Answers questions; you sell'),
                    _ => off != null && off.isAfter(DateTime.now()) ? context.tr('تا ساعت ${hhmm(off.hour * 60 + off.minute, true)} خاموشه', 'Off until ${hhmm(off.hour * 60 + off.minute, false)}') : context.tr('خاموشه', 'Off'),
                  },
                  style: TextStyle(fontSize: 14, height: 1.6, color: C.sub),
                ),
              ]),
            ),
            if (store.can(Perm.settings))
              Tap(
                onTap: () {
                  HapticFeedback.selectionClick();
                  if (level == 'off' && !ready.can) {
                    pushPage(context, const SellerSetupPage());
                  } else {
                    setSellerLevel(context, level == 'off' ? 'sell' : 'off');
                  }
                },
                label: context.tr('فروشنده‌ی هوشمند', 'Smart seller'),
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4), child: OiSwitch(value: level != 'off')),
              ),
          ]),
          if (ready.score < 100 && store.can(Perm.settings)) ...[
            const SizedBox(height: 10),
            Tap(
              onTap: () => pushPage(context, const SellerSetupPage()),
              label: context.tr('آماده کردن فروشنده', 'Get the seller ready'),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      AutoText(context.tr('${num2(ready.score, true)}٪ آماده‌ست؛ کاملش کن', '${ready.score}% ready — finish it'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink)),
                      const SizedBox(height: 7),
                      ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: ready.score / 100, minHeight: 5, backgroundColor: C.line2, color: C.accent)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right_rounded, size: 21, color: C.sub),
                ]),
              ),
            ),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      // the numbers
      Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        decoration: squircle(color: C.card, radius: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          CupertinoSlidingSegmentedControl<int>(
            groupValue: _days,
            backgroundColor: C.chip,
            thumbColor: C.pill,
            onValueChanged: (v) => setState(() => _days = v ?? 1),
            children: {
              for (final (d, f, e) in const [(1, 'امروز', 'Today'), (7, 'این هفته', 'This week'), (30, 'این ماه', 'This month')])
                d: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: AutoText(context.tr(f, e), style: TextStyle(fontSize: 14, color: C.ink))),
            },
          ),
          const SizedBox(height: 14),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _num(num2(r.sold.length, fa), context.tr('سفارش گرفته', 'orders')),
            if (canMoney) _num(r.amount == 0 ? num2(0, fa) : moneyShort(r.amount, fa).replaceAll(RegExp(r'\s*(?:تومان|toman)$', caseSensitive: false), ''), context.tr('مبلغ (تومان)', 'amount (toman)')),
            _num(num2(r.chats, fa), context.tr('نفر جواب گرفتن', 'people answered')),
          ]),
          // with a handful of chats a rate says nothing
          if (r.rate != null && r.sold.isNotEmpty && r.chats >= 10)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: AutoText(context.tr('از هر ۱۰۰ نفری که باهاشون حرف زده، ${num2(r.rate!, true)} نفر خریدن', '${r.rate} of every 100 it talked to bought'), style: TextStyle(fontSize: 13, height: 1.6, color: C.sub)),
            ),
        ]),
      ),
      // what waits for you
      SGroup(header: context.tr('منتظر تو', 'Waiting for you'), children: [
        if (r.waiting > 0)
          STile(icon: Icons.receipt_long_rounded, color: _green, title: context.tr('رسید برای تأیید', 'Receipts to confirm'), subtitle: context.tr('حسابت رو ببین، بعد بکش تا تأیید بشه', 'Check your account, then slide to confirm'), value: num2(r.waiting, fa), onTap: () => pushPage(context, const ReceiptReviewScreen())),
        if (r.asks > 0)
          STile(icon: Icons.help_rounded, color: _orange, title: context.tr('سؤالی که جوابش رو نداشت', 'Questions it couldn’t answer'), subtitle: context.tr('یه بار جواب بده، برای همه یادش می‌مونه', 'Answer once, it remembers for everyone'), value: num2(r.asks, fa), onTap: () => pushPage(context, const SellerAnswersPage())),
        for (final c in waiting.take(5))
          STile(
            leading: Avatar(customer: store.customer(c.customerId), size: 38),
            icon: Icons.person_rounded,
            color: _indigo,
            title: store.customer(c.customerId).show(fa),
            subtitle: _why(c, fa),
            onTap: () => pushPage(context, ChatScreen(conversationId: c.id)),
          ),
        if (r.waiting + r.asks + waiting.length == 0)
          Padding(padding: const EdgeInsets.all(18), child: Center(child: AutoText(context.tr('کاری منتظر تو نیست 🌱', 'Nothing waits for you 🌱'), style: TextStyle(fontSize: 14, color: C.sub)))),
      ]),
      if (open.isNotEmpty)
        SGroup(header: context.tr('فروش‌های باز', 'Open sales'), children: [
          for (final (c, st) in open.take(6)) SaleRow(c, st),
          if (open.length > 6) STile(icon: Icons.timeline_rounded, color: _indigo, title: context.tr('همه', 'All'), value: num2(open.length, fa), onTap: () => pushPage(context, const OpenSalesPage())),
        ]),
      if (r.lost.isNotEmpty)
        SGroup(header: context.tr('نخریدن، چرا؟', 'Didn’t buy — why?'), children: [
          for (final (why, n) in r.lost) STile(icon: Icons.nights_stay_rounded, color: _blue, title: why, value: num2(n, fa), trailing: const SizedBox.shrink()),
        ]),
      if (r.wanted.isNotEmpty)
        SGroup(header: context.tr('خواستن و نداشتی', 'Asked for, not in stock'), children: [
          for (final (what, n) in r.wanted) STile(icon: Icons.shopping_bag_outlined, color: _orange, title: what, value: context.tr('${num2(n, true)} نفر', '$n'), onTap: () => pushPage(context, WaitlistScreen())),
        ]),
      SGroup(children: [
        STile(icon: Icons.bar_chart_rounded, color: _blue, title: context.tr('گزارش هفتگی', 'Weekly report'), onTap: () => pushPage(context, const SellerWeekPage())),
        STile(icon: Icons.school_rounded, color: _indigo, title: context.tr('چیزهایی که یاد گرفته', 'What it has learnt'), value: num2(s.sellerAnswers.length, fa), onTap: () => pushPage(context, const SellerAnswersPage())),
        if (store.can(Perm.settings)) ...[
          STile(icon: Icons.forum_rounded, color: _green, title: context.tr('امتحانش کن', 'Try it'), onTap: () => pushPage(context, const SellerTryPage())),
          STile(icon: Icons.tune_rounded, color: _orange, title: context.tr('تنظیمات فروشنده', 'Seller settings'), onTap: () => pushPage(context, const SellerSettingsPage())),
        ],
      ]),
    ]);
  }

  /// Why it gave the chat to you (its own note in the chat).
  static String? _why(Conversation c, bool fa) {
    for (final m in c.messages.reversed.take(30)) {
      if (m.kind == MsgKind.handoff) return m.show(fa).split(' — ').first;
    }
    return null;
  }
}

/// One open sale: how far it is, and who's answering.
class SaleRow extends StatelessWidget {
  const SaleRow(this.c, this.st, {super.key});
  final Conversation c;
  final SaleStage st;

  static String stage(SaleStage st) => switch (st) {
        SaleStage.address => tl('منتظر شماره و آدرس', 'Waiting for the phone and address'),
        SaleStage.confirm => tl('منتظر «تأیید» مشتری', 'Waiting for the customer’s yes'),
        SaleStage.pay => tl('منتظر واریز و رسید', 'Waiting for the payment and receipt'),
        SaleStage.receipt => tl('رسید منتظر تأیید توئه', 'The receipt waits for you'),
        SaleStage.placed => tl('ثبت شد؛ پول موقع تحویل', 'Placed; paid on delivery'),
      };

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final n = st == SaleStage.placed ? 4 : st.index + 1;
    final o = SalesAgent.openOrder(store, c.customerId);
    final d = SalesAgent.drafts[c.id];
    final sum = o?.total ?? (d == null ? 0 : SalesAgent.totalOf(store, d));
    return STile(
      leading: SizedBox(
        width: 40,
        height: 40,
        child: Stack(alignment: Alignment.center, children: [
          CircularProgressIndicator(value: n / 4, strokeWidth: 3, color: C.accent, backgroundColor: C.line),
          AutoText(num2(n, fa), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink)),
        ]),
      ),
      icon: Icons.person_rounded,
      color: _indigo,
      title: store.customer(c.customerId).show(fa),
      subtitle: '${stage(st)}${store.sellerPaused(c) ? context.tr(' · خودت جواب می‌دی', ' · you’re answering') : ''}',
      value: sum > 0 ? moneyShort(sum, fa) : null,
      onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => ChatScreen(conversationId: c.id))),
    );
  }
}

/// L6 (24-12): questions waiting for the shop, and everything it has been told. Answer once: whoever
/// asked hears it, and everyone after.
class SellerAnswersPage extends StatelessWidget {
  const SellerAnswersPage({super.key});

  static Future<String?> ask(BuildContext context, String title, {String text = '', String hint = '', String? about}) {
    final ctrl = TextEditingController(text: text);
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 18, 16, 16 + keyboardOf(ctx)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoText(title, style: TextStyle(fontSize: 17, height: 1.6, fontWeight: FontWeight.w700, color: C.ink)),
          if (about != null) AutoText(about, style: TextStyle(fontSize: 14, height: 1.6, color: C.sub)),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(16)),
            child: Directionality(
              textDirection: fieldDir(),
              child: TextField(
                controller: ctrl,
                autofocus: true,
                minLines: 2,
                maxLines: 5,
                maxLength: 400,
                textDirection: fieldDir(),
                style: TextStyle(fontSize: 16, height: 1.5, color: C.ink),
                decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, counterText: '', hintText: hintOf(hint), hintStyle: TextStyle(color: C.sub, fontSize: 16)),
              ),
            ),
          ),
          const SizedBox(height: 12),
          BigBtn(label: ctx.tr('ذخیره', 'Save'), onTap: () => Navigator.of(ctx).pop(ctrl.text.trim())),
        ]),
      ),
    );
  }

  Future<void> _answer(BuildContext context, Map<String, dynamic> q) async {
    final store = context.store;
    final p = '${q['pid'] ?? ''}'.isEmpty ? null : store.productById('${q['pid']}');
    final a = await ask(context, '${q['q']}', about: p?.name, hint: context.tr('جوابش رو بنویس؛ همین رو به مشتری می‌گه', 'Your answer — the customer gets exactly this'));
    if (a == null || a.isEmpty || !context.mounted) return;
    final told = SalesAgent.answerAsk(store, q, a);
    toast(context, told > 0 ? context.tr('به ${num2(told, true)} نفر گفت و یادش موند', 'Told $told and remembered') : context.tr('یادش موند؛ از این به بعد همین رو می‌گه', 'Remembered; it says this from now on'));
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    final edit = store.can(Perm.settings);
    String? about(Map<String, dynamic> x) => '${x['pid'] ?? ''}'.isEmpty ? null : store.productById('${x['pid']}')?.name;
    return SettingsPage(title: context.tr('چیزهایی که یاد گرفته', 'What it has learnt'), children: [
      if (s.sellerAsks.isNotEmpty)
        SGroup(
          header: context.tr('منتظر جواب تو', 'Waiting for your answer'),
          footer: context.tr('جوابت برای همون مشتری فرستاده می‌شه (اگه هنوز وقتش نگذشته باشه) و برای بقیه هم یادش می‌مونه.', 'Your answer goes to that customer (if it’s still in time) and is kept for everyone after.'),
          children: [
            for (final q in s.sellerAsks.reversed)
              STile(icon: Icons.help_rounded, color: _orange, title: '${q['q']}', subtitle: about(q), onTap: () => _answer(context, q)),
          ],
        ),
      SGroup(
        header: context.tr('جواب‌های فروشگاه', 'The shop’s answers'),
        footer: context.tr('این‌ها رو عین حرف خودت می‌دونه. روی هر کدوم بزن تا عوضش کنی یا پاکش کنی.', 'It treats these as your own words. Tap one to change or remove it.'),
        children: [
          for (final x in s.sellerAnswers)
            STile(
              icon: Icons.check_rounded,
              color: _green,
              title: '${x['q'] ?? ''}'.isEmpty ? '${x['a']}' : '${x['q']}',
              subtitle: ['${x['q'] ?? ''}'.isEmpty ? null : '${x['a']}', about(x)].whereType<String>().join(' · '),
              onTap: !edit
                  ? null
                  : () async {
                      final v = await showCupertinoModalPopup<String>(
                        context: context,
                        builder: (ctx) => CupertinoActionSheet(actions: [
                          CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, 'edit'), child: AutoText(ctx.tr('عوض کردن جواب', 'Change the answer'))),
                          CupertinoActionSheetAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, 'del'), child: AutoText(ctx.tr('پاک کردن', 'Remove'))),
                        ], cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: AutoText(ctx.tr('انصراف', 'Cancel')))),
                      );
                      if (!context.mounted || v == null) return;
                      if (v == 'del') {
                        store.updateSettings((b) => b.sellerAnswers = [for (final y in b.sellerAnswers) if (y['id'] != x['id']) y]);
                      } else {
                        final a = await ask(context, '${x['q'] ?? ''}'.isEmpty ? context.tr('جواب', 'Answer') : '${x['q']}', text: '${x['a']}');
                        if (a == null || a.isEmpty) return;
                        store.updateSettings((b) => b.sellerAnswers = [for (final y in b.sellerAnswers) y['id'] == x['id'] ? {...y, 'a': a} : y]);
                      }
                      unawaited(SalesAgent.syncPack(store, force: true));
                    },
            ),
          if (edit)
            STile(
              icon: Icons.add_rounded,
              color: _indigo,
              title: context.tr('یه چیز یادش بده', 'Teach it something'),
              onTap: () async {
                final a = await ask(context, context.tr('چی رو بدونه؟', 'What should it know?'), hint: context.tr('مثلاً: مانتوهای لینن آب نمی‌ره؛ تعویض سایز تا ۷ روز', 'e.g. linen coats don’t shrink; exchanges within 7 days'));
                if (a == null || a.isEmpty) return;
                SalesAgent.learn(store, '', a);
                unawaited(SalesAgent.syncPack(store, force: true));
              },
            ),
        ],
      ),
    ]);
  }
}

/// K5 (24-12): the week, in a page: what it did, what it couldn't answer, what was asked for and
/// isn't there — each with the thing to do about it.
class SellerWeekPage extends StatefulWidget {
  const SellerWeekPage({super.key});

  @override
  State<SellerWeekPage> createState() => _SellerWeekPageState();
}

class _SellerWeekPageState extends State<SellerWeekPage> {
  @override
  void initState() {
    super.initState();
    SellerLog.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final r = SellerReport.of(store, days: 7);
    final before = SellerReport.of(store, days: 7, now: DateTime.now().subtract(const Duration(days: 7)));
    // (the week before, up to its own end)
    final old = before.sold.where((o) => !r.sold.contains(o)).toList();
    final oldSum = old.fold<int>(0, (x, o) => x + o.total);
    Widget line(String a, String b) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(children: [Expanded(child: AutoText(a, style: TextStyle(fontSize: 15, color: C.ink))), AutoText(b, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink))]),
        );
    return SettingsPage(title: context.tr('گزارش هفتگی', 'Weekly report'), children: [
      SGroup(
        header: context.tr('۷ روز گذشته', 'The last 7 days'),
        footer: context.tr('از روی سفارش‌ها و چت‌های همین گوشی', 'From this phone’s orders and chats'),
        children: [
          line(context.tr('آدم‌هایی که جواب داده', 'People it answered'), num2(r.chats, fa)),
          line(context.tr('سفارش', 'Orders'), num2(r.sold.length, fa)),
          if (store.can(Perm.reports)) line(context.tr('مبلغ', 'Amount'), money(r.amount, fa)),
          if (store.can(Perm.reports) && oldSum > 0) line(context.tr('هفته‌ی قبلش', 'The week before'), money(oldSum, fa)),
          line(context.tr('چت‌هایی که به تو سپرد', 'Chats it gave you'), num2(r.handed, fa)),
        ],
      ),
      if (r.unanswered.isNotEmpty)
        SGroup(header: context.tr('جوابش رو نداشت', 'It couldn’t answer'), footer: context.tr('هر کدوم رو یه بار جواب بدی، دیگه می‌دونه.', 'Answer each once and it knows.'), children: [
          for (final q in r.unanswered) STile(icon: Icons.help_outline_rounded, color: _orange, title: q, onTap: () => pushPage(context, const SellerAnswersPage())),
        ]),
      if (r.wanted.isNotEmpty)
        SGroup(header: context.tr('خواستن و نداشتی', 'Asked for, not in stock'), children: [
          for (final (w, n) in r.wanted) STile(icon: Icons.shopping_bag_outlined, color: _blue, title: w, value: num2(n, fa), onTap: () => pushPage(context, WaitlistScreen())),
        ]),
      if (r.lost.isNotEmpty)
        SGroup(header: context.tr('نخریدن، چرا؟', 'Didn’t buy — why?'), children: [for (final (w, n) in r.lost) line(w, num2(n, fa))]),
      if (r.chats == 0)
        Padding(padding: const EdgeInsets.all(24), child: Center(child: AutoText(context.tr('این هفته هنوز با کسی حرف نزده', 'It hasn’t talked to anyone this week'), style: TextStyle(fontSize: 14, color: C.sub)))),
    ]);
  }
}

/// K9 (24-12): ready in three steps — products, money and delivery, the usual answers — with a score.
class SellerSetupPage extends StatelessWidget {
  const SellerSetupPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final s = store.settings;
    final r = SellerReady.of(store);
    final done = {for (final x in r.steps) x.$1: x.$2};
    Widget tile(String id, String title, String sub, IconData icon, Color color, VoidCallback onTap) => STile(
          icon: done[id]! ? Icons.check_rounded : icon,
          color: done[id]! ? const Color(0xFF30A46C) : color,
          title: title,
          subtitle: done[id]! ? null : sub,
          onTap: onTap,
        );
    final on = sellerLevel(s) == 'sell';
    return SettingsPage(title: context.tr('آماده کردن فروشنده', 'Get the seller ready'), children: [
      Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        decoration: squircle(color: C.card, radius: 22),
        child: Row(children: [
          SizedBox(
            width: 64,
            height: 64,
            child: Stack(fit: StackFit.expand, alignment: Alignment.center, children: [
              CircularProgressIndicator(value: r.score / 100, strokeWidth: 6, strokeCap: StrokeCap.round, color: r.score >= 85 ? C.greenInk : C.accent, backgroundColor: C.line2),
              Center(child: AutoText('${num2(r.score, fa)}٪', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: C.ink))),
            ]),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: AutoText(
              r.score >= 100
                  ? context.tr('همه‌چی آماده‌ست', 'All set')
                  : r.can
                      ? context.tr('می‌تونه بفروشه؛ هر چی کامل‌تر، جواب‌ها دقیق‌تر', 'It can sell; the fuller, the sharper')
                      : context.tr('برای فروش، محصول و شماره کارت لازمه', 'To sell it needs products and a card number'),
              style: TextStyle(fontSize: 15, height: 1.7, color: C.ink),
            ),
          ),
        ]),
      ),
      SGroup(header: context.tr('۱. محصول‌ها', '1. Products'), children: [
        tile('products', context.tr('محصول با قیمت و موجودی', 'Products with a price and stock'), context.tr('دست‌کم یکی که موجود باشه', 'At least one in stock'), Icons.inventory_2_rounded, _indigo, () => pushPage(context, const ProductsScreen())),
        tile('details', context.tr('توضیح محصول‌ها', 'Product descriptions'), context.tr('جنس، سایزبندی، شست‌وشو؛ مشتری‌ها همین‌ها رو می‌پرسن', 'Material, sizing, care — what people ask'), Icons.notes_rounded, _blue, () => pushPage(context, const ProductsScreen())),
      ]),
      SGroup(header: context.tr('۲. پول و ارسال', '2. Money and delivery'), children: [
        tile('card', context.tr('شماره کارت', 'Card number'), context.tr('مشتری به همین کارت واریز می‌کنه', 'Customers pay to this card'), Icons.credit_card_rounded, _green, () => pushPage(context, const SellerSettingsPage())),
        tile('ship', context.tr('روش و هزینه‌ی ارسال', 'Delivery and its price'), context.tr('پست، تیپاکس، پیک…', 'Post, courier…'), Icons.local_shipping_rounded, _orange, () => pushPage(context, const StoreShippingScreen())),
      ]),
      SGroup(header: context.tr('۳. جواب‌های همیشگی', '3. The usual answers'), children: [
        tile('answers', context.tr('تعویض، شست‌وشو، زمان ارسال…', 'Exchanges, care, delivery times…'), context.tr('سه تا جواب بنویس یا کسب‌وکارت رو معرفی کن', 'Write three answers, or describe your business'), Icons.school_rounded, _indigo, () => pushPage(context, const SellerAnswersPage())),
        STile(icon: Icons.info_outline_rounded, color: _blue, title: context.tr('درباره‌ی کسب‌وکار من', 'About my business'), onTap: () => pushPage(context, const BizAboutScreen())),
      ]),
      const SizedBox(height: 18),
      Row(children: [
        Expanded(child: BigBtn(label: context.tr('اول امتحانش کن', 'Try it first'), quiet: true, onTap: () => pushPage(context, const SellerTryPage()))),
        const SizedBox(width: 10),
        Expanded(
          child: BigBtn(
            label: on ? context.tr('روشنه ✓', 'On ✓') : context.tr('روشنش کن', 'Turn it on'),
            onTap: !r.can || on
                ? null
                : () async {
                    await setSellerLevel(context, 'sell');
                    if (store.settings.salesAgent) store.updateSettings((x) => x.salesReady = true);
                  },
          ),
        ),
      ]),
    ]);
  }
}

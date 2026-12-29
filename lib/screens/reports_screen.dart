import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../analytics.dart';
import '../app_state.dart';
import '../data.dart';
import '../report_export.dart';
import '../theme.dart';
import '../widgets.dart';
import 'books_screen.dart' show signedMoney;
import 'home_shell.dart';

/// Inzo's own sales & conversation analytics.
class ReportsScreen extends StatefulWidget {
  ReportsScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  int _days = 30;
  Report? _r;
  int _rDays = -1;
  DateTime _rAt = DateTime(2000);

  /// Reuses the last report for 30 seconds: new chats arriving don't recompute everything.
  Report? _report(AppState store, bool ready) {
    final fresh = _r != null && _rDays == _days && DateTime.now().difference(_rAt).inSeconds < 30;
    if (fresh) return _r;
    if (!ready) return null;
    _r = Report(store, days: _days);
    _rDays = _days;
    _rAt = DateTime.now();
    return _r;
  }

  bool _ready = false;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final maybe = _report(store, _ready);
    if (maybe == null) {
      // Let the page slide in first, then crunch the numbers.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future.delayed(const Duration(milliseconds: 360), () {
          if (mounted && !_ready) setState(() => _ready = true);
        });
      });
      return Scaffold(
        backgroundColor: C.settingsBg,
        body: ListView(padding: const EdgeInsets.only(top: 12), children: [for (var i = 0; i < 6; i++) const SkeletonRow()]),
      );
    }
    final r = maybe;
    final reply = r.avgReplyMinutes;
    final byCh = r.revenueByChannel;
    final chats = r.chatsByChannel;
    final totalRev = byCh.values.fold(0, (a, b) => a + b);
    final totalChats = chats.values.fold(0, (a, b) => a + b);
    final daily = r.last7Days;
    final maxDay = daily.fold(0, (a, b) => a > b ? a : b);

    String pct(double v) => fa ? '${faDigits('${(v * 100).round()}')}٪' : '${(v * 100).round()}%';

    // One honest insight sentence from the numbers.
    String? insight;
    if (totalRev > 0 && totalChats > 0) {
      Channel? best;
      var bestGap = 0.0;
      for (final ch in Channel.values) {
        final revShare = byCh[ch]! / totalRev;
        final chatShare = chats[ch]! / totalChats;
        final gap = revShare - chatShare;
        if (gap.abs() > bestGap.abs()) {
          bestGap = gap;
          best = ch;
        }
      }
      if (best != null && bestGap.abs() > 0.1) {
        final revShare = pct(byCh[best]! / totalRev);
        final chatShare = pct(chats[best]! / totalChats);
        insight = fa
            ? '${best.nameFa} $revShare فروشت رو میاره، ولی $chatShare گفتگوها مال اونجاست.'
            : '${best.nameEn} brings $revShare of your sales from $chatShare of your chats.';
      }
    }

    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        bottom: false,
        child: ListView(padding: EdgeInsets.fromLTRB(16, 0, 16, GlassTabBar.reserved), children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4, 16, 4, 8),
            child: Row(children: [
              Expanded(child: widget.embedded ? SizedBox() : AutoText(context.tr('گزارش‌ها', 'Reports'), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: C.ink, letterSpacing: -0.3))),
              Container(
                padding: EdgeInsets.all(3),
                decoration: squircle(color: C.chip, radius: 12),
                child: Row(children: [
                  for (final d in [1, 7, 30])
                    Tap(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _days = d);
                      },
                      child: AnimatedContainer(
                        duration: Duration(milliseconds: 200),
                        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: _days == d ? C.card : Colors.transparent, borderRadius: BorderRadius.circular(10)),
                        child: AutoText(d == 1 ? context.tr('امروز', 'Today') : context.tr('${num2(d, true)} روز', '${d}d'),
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _days == d ? C.ink : C.sub)),
                      ),
                    ),
                ]),
              ),
            ]),
          ),

          if (insight != null)
            Appear(
              child: Container(
                margin: EdgeInsets.only(top: 6),
                padding: EdgeInsets.all(14),
                decoration: squircle(color: C.pulseBg, radius: 16),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.lightbulb_rounded, color: C.accent, size: 20),
                  SizedBox(width: 10),
                  Expanded(child: AutoText(insight, style: TextStyle(fontSize: 15, color: C.botInk, height: 1.55))),
                ]),
              ),
            ),

          SizedBox(height: 12),
          Row(children: [
            _kpi(context.tr('فروش (پولش اومده)', 'Sales (paid)'), money(r.revenue, fa), Icons.payments_rounded, Color(0xFF30C15A)),
            SizedBox(width: 10),
            _kpi(context.tr('سفارش', 'Orders'), num2(r.ordersCount, fa), Icons.shopping_bag_rounded, Color(0xFF0A84FF)),
          ]),
          SizedBox(height: 10),
          Row(children: [
            _kpi(
              context.tr('میانگین زمان پاسخ', 'Avg. reply time'),
              reply == null ? '—' : (reply < 60 ? context.tr('${num2(reply.round(), true)} دقیقه', '${reply.round()} min') : context.tr('${num2((reply / 60).round(), true)} ساعت', '${(reply / 60).round()} h')),
              Icons.timer_rounded,
              Color(0xFFFF9500),
            ),
            SizedBox(width: 10),
            _kpi(context.tr('تبدیل چت به خرید', 'Chat → order'), pct(r.conversion), Icons.trending_up_rounded, Color(0xFF7D5CFF)),
          ]),
          SizedBox(height: 10),
          Row(children: [
            _kpi(context.tr('بی‌جواب', 'Unanswered'), num2(r.unanswered, fa), Icons.mark_chat_unread_rounded, Color(0xFFFF3B30)),
            SizedBox(width: 10),
            _kpi(context.tr('سهم ربات از پاسخ‌ها', 'Answered by assistant'), pct(r.botShare), Icons.smart_toy_rounded, Color(0xFF1FB6C1)),
          ]),

          SizedBox(height: 10),
          Row(children: [
            _kpi(context.tr('سود کالا', 'Goods profit'), signedMoney(r.profit, fa), Icons.savings_rounded, Color(0xFF34C759)),
            SizedBox(width: 10),
            _kpi(context.tr('میانگین هر سفارش', 'Average order'), money(r.avgOrder, fa), Icons.functions_rounded, Color(0xFF5E5CE6)),
          ]),
          Padding(
            padding: EdgeInsets.fromLTRB(6, 6, 6, 0),
            child: AutoText(
              [
                context.tr('فروش و سود یعنی پولی که واقعاً اومده، روزی که اومده: از بیعانه همون بیعانه، بقیه‌ش وقتی رسید. تخفیف و برگشتی کم شده.', 'Sales and profit are money that came, on the day it came: of a deposit, the deposit; the rest when it’s in. Discounts and refunds are off.'),
                if (r.money.shipIn > 0) context.tr('${money(r.money.shipIn, true)} هم کرایه‌ی ارسال گرفتی که جزو فروش نیست.', '${money(r.money.shipIn, false)} of shipping isn’t in the sales.'),
                if (r.stillOwed > 0) context.tr('${money(r.stillOwed, true)} هنوز پیش مشتری‌هاست.', '${money(r.stillOwed, false)} is still with customers.'),
                if (r.money.salesNoCost > 0) context.tr('${money(r.money.salesNoCost, true)} از فروش قیمت خرید نداره و سودش حساب نشده.', '${money(r.money.salesNoCost, false)} of sales have no cost price; their profit is left out.'),
                context.tr('خرج‌ها و سود واقعی ماه: «حساب‌وکتاب».', 'Expenses and the month’s real profit: Accounts.'),
              ].join(' '),
              style: TextStyle(fontSize: 12, color: C.sub, height: 1.5),
            ),
          ),
          SizedBox(height: 10),
          Row(children: [
            _kpi(context.tr('سفارش ← پرداخت', 'Order → paid'), pct(r.paidRate), Icons.price_check_rounded, Color(0xFF0A84FF)),
            SizedBox(width: 10),
            _kpi(context.tr('مشتری تکراری', 'Repeat buyers'), pct(r.repeatShare), Icons.replay_rounded, Color(0xFFFF2D55)),
          ]),
          SizedBox(height: 10),
          Row(children: [
            _kpi(context.tr('لغو شده', 'Canceled'), num2(r.canceled, fa), Icons.cancel_rounded, Color(0xFF8E8E93)),
            SizedBox(width: 10),
            _kpi(context.tr('پرداخت‌شده، ارسال‌نشده', 'Paid, not shipped'), num2(r.unshipped, fa), Icons.local_shipping_rounded, Color(0xFFFF9500)),
          ]),
          SizedBox(height: 12),
          Tap(
            scale: 0.98,
            onTap: () {
              HapticFeedback.mediumImpact();
              store.audit('export', 'گزارش فروش (اکسل)');
              exportReport(context, store, r);
            },
            child: Container(
              padding: EdgeInsets.symmetric(vertical: 13),
              decoration: squircle(color: C.card, radius: 16),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.table_view_rounded, color: Color(0xFF1D6F42), size: 20),
                SizedBox(width: 8),
                AutoText(context.tr('خروجی اکسل', 'Export to Excel'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF1D6F42))),
              ]),
            ),
          ),

          _section(context.tr('فروش ۷ روز اخیر', 'Last 7 days')),
          _card(SizedBox(
            height: 140,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 5),
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: maxDay <= 0 || daily[i] <= 0 ? 0 : daily[i] / maxDay),
                        duration: Motion.d(700 + i * 60),
                        curve: kEase,
                        builder: (_, v, __) => Container(
                          height: 4 + 96 * v,
                          decoration: BoxDecoration(
                            color: i == 6 ? C.accent : C.accent.withAlpha(110),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                      SizedBox(height: 8),
                      AutoText(_weekday(DateTime.now().subtract(Duration(days: 6 - i)), fa), style: TextStyle(fontSize: 12, color: C.sub)),
                    ]),
                  ),
                ),
            ]),
          )),

          _section(context.tr('فروش و گفتگو به تفکیک کانال', 'By channel')),
          _card(Column(children: [
            for (final ch in Channel.values) ...[
              Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Column(children: [
                  Row(children: [
                    BrandIcon(channel: ch, size: 18),
                    SizedBox(width: 8),
                    AutoText(fa ? ch.nameFa : ch.nameEn, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
                    Spacer(),
                    AutoText(signedMoney(byCh[ch]!, fa), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink)),
                  ]),
                  SizedBox(height: 8),
                  _bar(totalRev <= 0 || byCh[ch]! <= 0 ? 0 : byCh[ch]! / totalRev, ch.color),
                  SizedBox(height: 4),
                  Row(children: [
                    AutoText(context.tr('سهم فروش ${pct(totalRev <= 0 || byCh[ch]! <= 0 ? 0 : byCh[ch]! / totalRev)}', 'Sales share ${pct(totalRev <= 0 || byCh[ch]! <= 0 ? 0 : byCh[ch]! / totalRev)}'), style: TextStyle(fontSize: 12, color: C.sub)),
                    Spacer(),
                    AutoText(
                      [
                        context.tr('${num2(chats[ch]!, true)} گفتگو', '${chats[ch]} chats'),
                        if (r.replyByChannel[ch] != null) context.tr('جواب در ${_mins(r.replyByChannel[ch]!, true)}', 'reply in ${_mins(r.replyByChannel[ch]!, false)}'),
                      ].join(' · '),
                      style: TextStyle(fontSize: 12, color: C.sub),
                    ),
                  ]),
                ]),
              ),
            ],
          ])),

          _section(context.tr('پرفروش‌ترین‌ها', 'Best sellers')),
          _card(Column(children: [
            if (r.topItems(fa).isEmpty) Padding(padding: EdgeInsets.all(8), child: AutoText(context.tr('هنوز فروشی ثبت نشده', 'No sales yet'), style: TextStyle(color: C.sub))),
            for (final (i, it) in r.topItems(fa).indexed)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: C.accentSoft, shape: BoxShape.circle),
                    child: AutoText(num2(i + 1, fa), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.accent)),
                  ),
                  SizedBox(width: 10),
                  Expanded(child: AutoText(it.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: C.ink))),
                  AutoText('×${num2(it.$2, fa)}', style: TextStyle(fontSize: 13, color: C.sub)),
                  SizedBox(width: 10),
                  AutoText(money(it.$3, fa), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink)),
                ]),
              ),
          ])),

          _section(context.tr('بهترین مشتری‌ها', 'Top customers')),
          _card(Column(children: [
            for (final (c, spent) in r.topCustomers())
              Padding(
                padding: EdgeInsets.symmetric(vertical: 7),
                child: Row(children: [
                  Avatar(customer: c, size: 36),
                  SizedBox(width: 10),
                  Expanded(child: AutoText(c.show(fa), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink))),
                  AutoText(money(spent, fa), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink)),
                ]),
              ),
          ])),
          SizedBox(height: 10),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: AutoText(
              context.tr('آمار کامل پیج اینستاگرام و پیشنهاد برای رشد: تب اینستاگرام › آنالیز پیج.', 'Full Instagram page insights and growth tips: Instagram tab › Page analytics.'),
              style: TextStyle(fontSize: 13, color: C.sub, height: 1.5),
            ),
          ),
        ]),
      ),
    );
  }

  static String _mins(double m, bool fa) => m < 60
      ? (fa ? '${faDigits('${m.round()}')} دقیقه' : '${m.round()} min')
      : (fa ? '${faDigits('${(m / 60).round()}')} ساعت' : '${(m / 60).round()} h');

  static String _weekday(DateTime d, bool fa) {
    const faNames = ['د', 'س', 'چ', 'پ', 'ج', 'ش', 'ی'];
    const enNames = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return fa ? faNames[d.weekday - 1] : enNames[d.weekday - 1];
  }

  Widget _kpi(String label, String value, IconData icon, Color color) => Expanded(
        child: Appear(
          child: Container(
            padding: EdgeInsets.all(14),
            decoration: squircle(color: C.card, radius: 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 17, color: Colors.white),
              ),
              SizedBox(height: 10),
              AutoText(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: C.ink)),
              SizedBox(height: 2),
              AutoText(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.sub)),
            ]),
          ),
        ),
      );

  Widget _section(String t) => Padding(
        padding: EdgeInsetsDirectional.fromSTEB(6, 22, 6, 8),
        child: AutoText(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.sub)),
      );

  Widget _card(Widget child) => Container(
        padding: EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: squircle(color: C.card, radius: 18),
        child: child,
      );

  Widget _bar(double v, Color color) => ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Container(
          height: 7,
          color: C.chip,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: v.clamp(0.0, 1.0)),
            duration: Motion.d(800),
            curve: kEase,
            builder: (_, x, __) => Align(alignment: AlignmentDirectional.centerStart, child: FractionallySizedBox(widthFactor: x, child: Container(color: color))),
          ),
        ),
      );
}

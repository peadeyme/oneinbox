import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../sales_radar.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_screen.dart';
import 'order_detail_screen.dart';
import 'waitlist_screen.dart';

String _title(RadarKind k, bool fa) => switch (k) {
      RadarKind.waiting => fa ? 'منتظر جوابت' : 'Waiting for you',
      RadarKind.receipt => fa ? 'رسید فرستاده، ثبت نشده' : 'Receipt sent, not registered',
      RadarKind.unpaid => fa ? 'پرداخت‌نشده' : 'Not paid yet',
      RadarKind.unshipped => fa ? 'پرداخت‌شده، ارسال‌نشده' : 'Paid, not shipped',
      RadarKind.asked => fa ? 'قیمت گرفتن، خرید نکردن' : 'Asked, didn’t buy',
      RadarKind.restock => fa ? 'موجود شد، منتظرن' : 'Back in stock, people waiting',
      RadarKind.old => fa ? 'مشتری‌های قدیمی' : 'Past customers',
    };

String _action(RadarKind k, bool fa) => switch (k) {
      RadarKind.waiting => fa ? 'جواب' : 'Reply',
      RadarKind.receipt => fa ? 'ثبت رسید' : 'Register',
      RadarKind.unpaid => fa ? 'یادآوری' : 'Remind',
      RadarKind.unshipped => fa ? 'کد رهگیری' : 'Tracking',
      RadarKind.asked => fa ? 'پیگیری' : 'Follow up',
      RadarKind.restock => fa ? 'خبر بده' : 'Tell them',
      RadarKind.old => fa ? 'پیام بده' : 'Message',
    };

/// The one tap: opens the chat with a message ready in the box (never sent by itself),
/// the order, or the waitlist.
void runRadar(BuildContext context, RadarItem it) {
  HapticFeedback.selectionClick();
  final fa = context.isFa;
  final nav = Navigator.of(context);
  switch (it.kind) {
    case RadarKind.unshipped:
      if (it.order != null) nav.push(CupertinoPageRoute<void>(builder: (_) => OrderDetailScreen(orderId: it.order!.id)));
    case RadarKind.restock:
      nav.push(CupertinoPageRoute<void>(builder: (_) => WaitlistScreen()));
    default:
      final id = it.conversationId;
      if (id == null) {
        if (it.order != null) nav.push(CupertinoPageRoute<void>(builder: (_) => OrderDetailScreen(orderId: it.order!.id)));
        return;
      }
      final c = context.store.conversation(id);
      if (c != null) context.store.markRead(c);
      nav.push(CupertinoPageRoute<void>(builder: (_) => ChatScreen(conversationId: id, draft: fa ? it.draftFa : (it.draftEn ?? it.draftFa))));
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label, {this.alert = false});
  final String value;
  final String label;
  final bool alert;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          decoration: squircle(color: C.group, radius: 12),
          child: Column(children: [
            AutoText(value, maxLines: 1, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: alert ? C.amberText : C.ink)),
            const SizedBox(height: 1),
            AutoText(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: C.sub)),
          ]),
        ),
      );
}

class _Row extends StatelessWidget {
  const _Row(this.it, {this.compact = false});
  final RadarItem it;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final store = context.store;
    final cust = it.customerId == null ? null : store.customer(it.customerId!);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 5 : 8),
      child: Row(children: [
        if (cust != null)
          Avatar(customer: cust, size: compact ? 32 : 38)
        else
          Container(
            width: compact ? 32 : 38,
            height: compact ? 32 : 38,
            decoration: BoxDecoration(color: C.greenBg, shape: BoxShape.circle),
            child: Icon(Icons.inventory_2_rounded, size: 18, color: C.greenInk),
          ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AutoText(it.name(fa), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 14 : 15, fontWeight: FontWeight.w700, color: C.ink)),
            AutoText(it.line(fa), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: C.sub, height: 1.4)),
          ]),
        ),
        const SizedBox(width: 8),
        Tap(
          onTap: () => runRadar(context, it),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(12)),
            child: AutoText(_action(it.kind, fa), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.accent)),
          ),
        ),
      ]),
    );
  }
}

/// Top of «All»: today's numbers and where money is waiting.
class RadarCard extends StatelessWidget {
  const RadarCard({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final r = SalesRadar(store);
    if (r.items.isEmpty && r.waiting == 0 && r.unpaid == 0 && r.todaySales == 0) return const SizedBox.shrink();
    // the waiting chats are right below in the list; the card points at money
    final money = r.items.where((i) => i.kind != RadarKind.waiting).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Tap(
        scale: 0.99,
        onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const RadarScreen())),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          decoration: squircle(color: C.card, radius: 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.radar_rounded, size: 18, color: C.accent),
              const SizedBox(width: 6),
              AutoText(context.tr('رادار فروش امروز', 'Today’s sales radar'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: C.ink)),
              const Spacer(),
              AutoText(context.tr('همه', 'All'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.accent)),
              Icon(fa ? Icons.chevron_left_rounded : Icons.chevron_right_rounded, size: 18, color: C.accent),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              _Stat(num2(r.waiting, fa), context.tr('منتظر جواب', 'Waiting'), alert: r.waiting > 0),
              const SizedBox(width: 6),
              _Stat(num2(r.unpaid, fa), context.tr('پرداخت‌نشده', 'Unpaid'), alert: r.unpaid > 0),
              const SizedBox(width: 6),
              _Stat(num2(r.followToday, fa), context.tr('پیگیری امروز', 'Follow-ups')),
              const SizedBox(width: 6),
              _Stat(r.todaySales == 0 ? num2(0, fa) : _short(r.todaySales, fa), context.tr('فروش امروز', 'Sold today')),
            ]),
            if (money.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final it in money.take(2)) _Row(it, compact: true),
              if (money.length > 2)
                AutoText(context.tr('و ${num2(money.length - 2, true)} مورد دیگه', 'and ${money.length - 2} more'),
                    style: TextStyle(fontSize: 12, color: C.sub)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// 4200000 → «۴٫۲م» / «4.2M»
String _short(int v, bool fa) {
  String n(double x) => x >= 10 ? x.round().toString() : x.toStringAsFixed(1).replaceAll('.0', '');
  final s = v >= 1000000 ? '${n(v / 1000000)}${fa ? 'م' : 'M'}' : (v >= 1000 ? '${n(v / 1000)}${fa ? 'ه' : 'K'}' : '$v');
  return fa ? faDigits(s).replaceAll('.', '٫') : s;
}

class RadarScreen extends StatelessWidget {
  const RadarScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final r = SalesRadar(store);
    return SettingsPage(title: context.tr('رادار فروش', 'Sales radar'), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
        child: AutoText(
          context.tr('هر روز کجا پول روی زمین مونده، به ترتیب اهمیت. پیام‌ها اول توی کادر چت نوشته می‌شن؛ تا خودت «بفرست» نزنی چیزی نمی‌ره.',
              'Where money is waiting today, most important first. Messages are only put in the chat box — nothing goes until you tap send.'),
          style: TextStyle(fontSize: 13, color: C.sub, height: 1.6),
        ),
      ),
      Row(children: [
        _Stat(num2(r.waiting, fa), context.tr('منتظر جواب', 'Waiting'), alert: r.waiting > 0),
        const SizedBox(width: 6),
        _Stat(num2(r.unpaid, fa), context.tr('پرداخت‌نشده', 'Unpaid'), alert: r.unpaid > 0),
        const SizedBox(width: 6),
        _Stat(r.unpaidSum == 0 ? num2(0, fa) : _short(r.unpaidSum, fa), context.tr('مبلغ پرداخت‌نشده', 'Unpaid total')),
        const SizedBox(width: 6),
        _Stat(r.todaySales == 0 ? num2(0, fa) : _short(r.todaySales, fa), context.tr('فروش امروز', 'Sold today')),
      ]),
      const SizedBox(height: 8),
      if (r.items.isEmpty)
        EmptyState(
          icon: Icons.check_circle_outline_rounded,
          title: context.tr('فعلاً چیزی جا نمونده', 'Nothing left behind'),
          body: context.tr('مشتری منتظر، سفارش پرداخت‌نشده یا رسید ثبت‌نشده‌ای نیست.', 'No waiting customers, unpaid orders or unregistered receipts.'),
        ),
      for (final k in RadarKind.values)
        if (r.of(k).isNotEmpty)
          SGroup(
            header: '${_title(k, fa)} · ${num2(r.of(k).length, fa)}',
            children: [
              for (final it in r.of(k))
                Dismissible(
                  key: ValueKey(it.key),
                  direction: DismissDirection.horizontal,
                  background: Container(
                    color: C.chip,
                    alignment: AlignmentDirectional.centerEnd,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: AutoText(context.tr('بعداً', 'Later'), style: TextStyle(color: C.sub2, fontWeight: FontWeight.w700)),
                  ),
                  onDismissed: (_) => store.snoozeRadar(it.key),
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _Row(it)),
                ),
            ],
          ),
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 20),
        child: AutoText(context.tr('هر مورد رو کنار بکشی، تا فردا پنهان می‌شه.', 'Swipe an item aside to hide it until tomorrow.'),
            textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: C.sub3)),
      ),
    ]);
  }
}

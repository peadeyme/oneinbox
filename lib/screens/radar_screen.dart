import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/sales_agent.dart';
import '../app_state.dart';
import '../data.dart';
import '../sales_radar.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_screen.dart';
import 'order_detail_screen.dart';
import 'receipt_review_screen.dart';
import 'orders_screen.dart';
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
  const _Stat(this.value, this.label, {this.alert = false, this.onTap});
  final String value;
  final String label;
  final bool alert;
  /// The list behind the number.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Tap(
          onTap: onTap,
          child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          decoration: squircle(color: C.group, radius: 12),
          child: Column(children: [
            AutoText(value, maxLines: 1, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: alert ? C.amberText : C.ink)),
            const SizedBox(height: 1),
            AutoText(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: C.sub)),
          ]),
        ),
        ),
      );
}

void _openUnpaid(BuildContext context) =>
    Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => OrdersScreen(initialFilter: OrderStatus.pending)));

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

/// «صبح بخیر» before noon, then noon, afternoon and night — by the clock, not one fixed line.
String greetingOf(DateTime t, bool fa) {
  final h = t.hour;
  if (h >= 5 && h < 12) return fa ? 'صبح بخیر' : 'Good morning';
  if (h >= 12 && h < 15) return fa ? 'ظهر بخیر' : 'Good afternoon';
  if (h >= 15 && h < 19) return fa ? 'عصر بخیر' : 'Good evening';
  return fa ? 'شب بخیر' : 'Good evening';
}

String _dayKey(DateTime d) => '${d.year}-${d.month}-${d.day}';

/// Top of «All»: one card for the day — a greeting by the clock, today's numbers, what
/// yesterday brought and where money is waiting (the morning summary and the radar together).
class RadarCard extends StatelessWidget {
  const RadarCard({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final r = SalesRadar(store);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // one card for the day (0.48): closing it with ✕ closes it until tomorrow — no second
    // «radar» card takes its place
    if (store.settings.morningSeen == _dayKey(now)) return const SizedBox.shrink();
    final summary = store.settings.morningOn;
    final extras = <(IconData, String)>[];
    if (summary) {
      final yday = today.subtract(const Duration(days: 1));
      final yOrders = store.orders.where((o) => o.status != OrderStatus.canceled && !o.createdAt.isBefore(yday) && o.createdAt.isBefore(today)).toList();
      final ySales = yOrders.fold<int>(0, (a, o) => a + o.total);
      final toShip = store.orders.where((o) => o.status == OrderStatus.paid).length;
      final low = store.products.where((p) => p.active && p.stock.isNotEmpty && p.totalStock <= 2).length;
      extras.addAll([
        (Icons.payments_rounded, yOrders.isEmpty ? context.tr('دیروز سفارشی ثبت نشد', 'No orders yesterday') : context.tr('دیروز ${faDigits('${yOrders.length}')} سفارش، ${money(ySales, true)}', 'Yesterday: ${yOrders.length} orders, ${money(ySales, false)}')),
        if (toShip > 0) (Icons.local_shipping_rounded, context.tr('${faDigits('$toShip')} سفارش آماده‌ی ارسال', '$toShip orders ready to ship')),
        if (low > 0) (Icons.inventory_2_rounded, context.tr('موجودی ${faDigits('$low')} محصول داره تموم می‌شه', '$low products running low')),
      ]);
    }
    final radar = store.settings.radarOn;
    // the smart seller's card-to-card receipts wait for you (always shown, even with the summary off)
    final toConfirm = SalesAgent.toConfirm(store);
    if (toConfirm.isEmpty && !summary && (!radar || (r.items.isEmpty && r.waiting == 0 && r.unpaid == 0 && r.todaySales == 0))) return const SizedBox.shrink();
    // the waiting chats are right below in the list; the card points at money
    final moneyItems = radar ? r.items.where((i) => i.kind != RadarKind.waiting).toList() : <RadarItem>[];
    // 0.75 (19-12): a quiet day is one slim line (the full card only when there's news)
    final quiet = toConfirm.isEmpty && moneyItems.isEmpty && r.unpaid == 0 && r.followToday == 0 && r.todaySales == 0 &&
        extras.where((e) => e.$1 != Icons.payments_rounded).isEmpty;
    if (quiet) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Tap(
          scale: 0.99,
          onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const RadarScreen())),
          child: Container(
            height: 44,
            padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
            decoration: squircle(color: C.card, radius: 14),
            child: Row(children: [
              Icon(now.hour >= 5 && now.hour < 19 ? Icons.wb_sunny_rounded : Icons.nightlight_round, size: 17, color: const Color(0xFFFF9F0A)),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(
                        text: r.waiting > 0 ? context.tr('${num2(r.waiting, fa)} منتظر جواب', '${r.waiting} waiting') : context.tr('کسی منتظر نیست', 'Nobody waiting'),
                        style: TextStyle(fontWeight: FontWeight.w700, color: C.ink)),
                    TextSpan(text: context.tr(' · امروز فروشی ثبت نشده', ' · no sales yet today'), style: TextStyle(color: C.sub)),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, fontFamily: 'Vazirmatn'),
                ),
              ),
              Tap(
                onTap: () => store.updateSettings((x) => x.morningSeen = _dayKey(DateTime.now())),
                label: context.tr('بستن تا فردا', 'Close until tomorrow'),
                child: SizedBox(width: 40, height: 40, child: Icon(Icons.close_rounded, size: 17, color: C.sub)),
              ),
            ]),
          ),
        ),
      );
    }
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
              Icon(now.hour >= 5 && now.hour < 19 ? Icons.wb_sunny_rounded : Icons.nightlight_round, size: 18, color: const Color(0xFFFF9F0A)),
              const SizedBox(width: 6),
              Expanded(
                child: AutoText('${greetingOf(now, fa)}${fa ? '؛ ' : ' — '}${context.tr('خلاصه‌ی امروز', 'today at a glance')}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: C.ink)),
              ),
              Tap(
                onTap: () => store.updateSettings((x) => x.morningSeen = _dayKey(DateTime.now())),
                label: context.tr('بستن تا فردا', 'Close until tomorrow'),
                child: SizedBox(width: 30, height: 24, child: Icon(Icons.close_rounded, size: 17, color: C.sub)),
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              _Stat(num2(r.waiting, fa), context.tr('منتظر جواب', 'Waiting'), alert: r.waiting > 0),
              const SizedBox(width: 6),
              _Stat(num2(r.unpaid, fa), context.tr('پرداخت‌نشده', 'Unpaid'), alert: r.unpaid > 0, onTap: () => _openUnpaid(context)),
              const SizedBox(width: 6),
              _Stat(num2(r.followToday, fa), context.tr('پیگیری امروز', 'Follow-ups')),
              const SizedBox(width: 6),
              _Stat(r.todaySales == 0 ? num2(0, fa) : _short(r.todaySales, fa), context.tr('فروش امروز', 'Sold today')),
            ]),
            if (toConfirm.isNotEmpty) ...[
              const SizedBox(height: 8),
              Tap(
                onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const ReceiptReviewScreen())),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(color: C.amberBg, borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    Icon(Icons.receipt_long_rounded, size: 17, color: C.amberText),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AutoText(
                          context.tr('${faDigits('${toConfirm.length}')} سفارش کارت‌به‌کارت کردن — ببین و تأیید کن', '${toConfirm.length} paid by card — check and confirm'),
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.amberText)),
                    ),
                    Icon(Icons.chevron_left_rounded, size: 18, color: C.amberText),
                  ]),
                ),
              ),
            ],
            if (extras.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final l in extras)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2.5),
                  child: Row(children: [
                    Icon(l.$1, size: 15, color: C.sub),
                    const SizedBox(width: 8),
                    Expanded(child: AutoText(l.$2, style: TextStyle(fontSize: 13, color: C.text2))),
                  ]),
                ),
            ],
            if (moneyItems.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final it in moneyItems.take(2)) _Row(it, compact: true),
              if (moneyItems.length > 2)
                AutoText(context.tr('و ${num2(moneyItems.length - 2, true)} مورد دیگه', 'and ${moneyItems.length - 2} more'),
                    style: TextStyle(fontSize: 12, color: C.sub)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// 4200000 → «۴٫۲ میلیون» / «4.2M»
String _short(int v, bool fa) {
  String n(double x) => x >= 10 ? x.round().toString() : x.toStringAsFixed(1).replaceAll('.0', '');
  // whole words in Persian: a lone «ه» after «۵۳۹» read as «۵۳۹۰»
  final s = v >= 1000000 ? '${n(v / 1000000)}${fa ? ' میلیون' : 'M'}' : (v >= 1000 ? '${n(v / 1000)}${fa ? ' هزار' : 'K'}' : '$v');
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
        _Stat(num2(r.unpaid, fa), context.tr('پرداخت‌نشده', 'Unpaid'), alert: r.unpaid > 0, onTap: () => _openUnpaid(context)),
        const SizedBox(width: 6),
        _Stat(r.unpaidSum == 0 ? num2(0, fa) : _short(r.unpaidSum, fa), context.tr('مبلغ پرداخت‌نشده', 'Unpaid total'), onTap: () => _openUnpaid(context)),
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

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ai/sales_agent.dart';
import '../app_state.dart';
import '../data.dart';
import '../screens/chat_screen.dart';
import '../screens/receipt_review_screen.dart';
import '../screens/stock_screen.dart';
import '../screens/subscription_screen.dart';
import '../team.dart';
import '../theme.dart';
import '../widgets.dart';
import 'prefs.dart';

/// D6 (24-12): the assistant speaks up at the right time, one thing at most: a receipt that has
/// waited an hour, a customer waiting for hours, something that sells and is running out. Not the
/// same thing twice in a day, nothing within three hours of the last one, and it can be turned off.
class AsstNudge {
  AsstNudge(this.key, this.fa, this.en, this.page);
  final String key, fa, en;
  final Widget Function() page;

  static AsstNudge? pick(AppState store, {DateTime? now}) {
    if (store.settings.personal) return null;
    final n = now ?? DateTime.now();
    // 26-12: the owner's own time running out comes first: the website, then the subscription
    if (!(store.team?.isMember ?? false) && !store.isDemo) {
      int left(DateTime d) => (d.difference(n).inMinutes / 1440).ceil();
      final erase = store.siteErase, until = store.siteUntil;
      if (store.siteBuilt && store.siteState == 'closed' && erase != null) {
        final d = left(erase).clamp(0, 99);
        return AsstNudge('siteclosed:${d <= 7 ? d : 'x'}', 'سایتت بسته شده و ${num2(d, true)} روز دیگه پاک می‌شه', 'Your site is closed and will be erased in $d days', SubscriptionScreen.new);
      }
      if (store.siteBuilt && until != null && until.isAfter(n) && left(until) <= 7) {
        return AsstNudge('site:${left(until)}', 'زمان سایت فروشگاهت ${num2(left(until), true)} روز دیگه تموم می‌شه', 'Your website’s time ends in ${left(until)} days', SubscriptionScreen.new);
      }
      final sub = store.subscription;
      if (!sub.free && sub.endsAt.isAfter(n) && left(sub.endsAt) <= 5) {
        return AsstNudge('sub:${left(sub.endsAt)}', '${sub.planId == 'trial' ? 'دوره‌ی رایگانت' : 'اشتراکت'} ${num2(left(sub.endsAt), true)} روز دیگه تموم می‌شه', 'Your ${sub.planId == 'trial' ? 'free trial' : 'subscription'} ends in ${left(sub.endsAt)} days', SubscriptionScreen.new);
      }
    }
    if (store.can(Perm.receipts)) {
      final r = SalesAgent.toConfirm(store).where((o) => n.difference(o.receiptAt!).inMinutes >= 60).toList();
      if (r.isNotEmpty) {
        final h = n.difference(r.first.receiptAt!).inHours;
        return AsstNudge('receipt:${r.first.id}', '${r.length == 1 ? 'یه رسید' : '${num2(r.length, true)} رسید'} از ${num2(h, true)} ساعت پیش منتظر توئه', '${r.length == 1 ? 'A receipt has' : '${r.length} receipts have'} waited $h h for you', () => ReceiptReviewScreen(first: r.first.id));
      }
    }
    if (store.can(Perm.reply)) {
      final w = store.sortedConversations.where((c) => store.needsYou(c) && !c.muted && !c.personal && c.lastFromCustomer != null && n.difference(c.lastFromCustomer!.at).inHours >= 3 && n.difference(c.lastFromCustomer!.at).inHours < 23).toList()
        ..sort((a, b) => a.lastFromCustomer!.at.compareTo(b.lastFromCustomer!.at));
      if (w.isNotEmpty) {
        final c = w.first;
        final h = n.difference(c.lastFromCustomer!.at).inHours;
        final cu = store.customer(c.customerId);
        return AsstNudge('wait:${c.id}', '$fsi${cu.show(true)}$pdi ${num2(h, true)} ساعته منتظر جوابه', '${cu.show(false)} has waited $h h for an answer', () => ChatScreen(conversationId: c.id));
      }
    }
    if (store.can(Perm.stock)) {
      final sold = <String, int>{};
      for (final o in store.orders.where((o) => o.status.isRevenue && n.difference(o.createdAt).inDays < 14)) {
        for (final i in o.items) {
          sold[i.productId] = (sold[i.productId] ?? 0) + i.qty;
        }
      }
      final low = store.products.where((p) => p.active && p.totalStock > 0 && p.totalStock <= 2 && (sold[p.id] ?? 0) >= 3).toList()..sort((a, b) => (sold[b.id] ?? 0) - (sold[a.id] ?? 0));
      if (low.isNotEmpty) {
        final p = low.first;
        return AsstNudge('stock:${p.id}', 'از «${p.name}» فقط ${num2(p.totalStock, true)} تا مونده و خوب می‌فروشه', 'Only ${p.totalStock} left of “${p.name}”, and it sells well', () => const StockScreen());
      }
    }
    return null;
  }

  static const _kSeen = 'asst_nudge_seen', _kAt = 'asst_nudge_at';

  /// Is it time for [n]? (kept: what was said today, and when)
  static Future<bool> due(AsstNudge n) async {
    final p = await SharedPreferences.getInstance();
    if (!(p.getBool('asst_nudges') ?? true)) return false;
    final now = DateTime.now();
    if (now.hour < 9 || now.hour >= 23) return false;
    final seen = p.getStringList(_kSeen) ?? const [];
    if (seen.contains('${now.month}/${now.day} ${n.key}')) return false;
    return now.millisecondsSinceEpoch - (p.getInt(_kAt) ?? 0) > 3 * 3600 * 1000;
  }

  static Future<void> said(AsstNudge n) async {
    final p = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final l = <String>[...(p.getStringList(_kSeen) ?? const <String>[]), '${now.month}/${now.day} ${n.key}'];
    await p.setStringList(_kSeen, l.length > 30 ? l.sublist(l.length - 30) : l);
    await p.setInt(_kAt, now.millisecondsSinceEpoch);
  }
}

/// It, as one quiet line above the chats.
class NudgeLine extends StatefulWidget {
  const NudgeLine({super.key});

  @override
  State<NudgeLine> createState() => _NudgeLineState();
}

class _NudgeLineState extends State<NudgeLine> {
  static AsstNudge? _now; // stays until you answer it or it's no longer true
  static DateTime _looked = DateTime(2000);

  void _look(AppState store) {
    if (!AsstPrefs.nudges) {
      _now = null;
      return;
    }
    if (DateTime.now().difference(_looked).inSeconds < 60) return;
    _looked = DateTime.now();
    final n = AsstNudge.pick(store);
    if (n == null || n.key == _now?.key) {
      if (n == null) _now = null;
      return;
    }
    if (_now != null) return;
    AsstNudge.due(n).then((ok) {
      if (!ok || !mounted) return;
      AsstNudge.said(n);
      setState(() => _now = n);
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _look(store);
    });
    final n = _now;
    if (n == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.edge)),
        child: Row(children: [
          Tap(
            onTap: () => setState(() => _now = null),
            label: context.tr('ببند', 'Dismiss'),
            child: SizedBox(width: 44, height: 48, child: Icon(Icons.close_rounded, size: 19, color: C.sub)),
          ),
          Expanded(
            child: Tap(
              scale: 0.99,
              onTap: () {
                setState(() => _now = null);
                Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => n.page()));
              },
              label: context.tr(n.fa, n.en),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 10, 0, 10),
                child: Align(alignment: store.isFa ? Alignment.centerRight : Alignment.centerLeft, child: AutoText(context.tr(n.fa, n.en), textDirection: store.isFa ? TextDirection.rtl : TextDirection.ltr, textAlign: store.isFa ? TextAlign.right : TextAlign.left, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, height: 1.6, fontWeight: FontWeight.w600, color: C.ink))),
              ),
            ),
          ),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Icon(Icons.auto_awesome_rounded, size: 19, color: C.accent)),
        ]),
      ),
    );
  }
}

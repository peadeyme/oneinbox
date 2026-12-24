import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/sales_agent.dart';
import '../ai/seller_brain.dart';
import '../app_state.dart';
import '../data.dart';
import '../team.dart';
import '../theme.dart';
import '../ui_kit.dart';
import '../widgets.dart';
import 'order_detail_screen.dart';
import 'receipt_review_screen.dart';
import 'sales_center.dart';

/// K4 (24-12): under the chat's header while the seller has a sale going on here: what's in it, how
/// far it is, and one button — «من ادامه می‌دم» / «تو ادامه بده».
class SaleStrip extends StatelessWidget {
  const SaleStrip({super.key, required this.conv});
  final Conversation conv;

  static bool shows(AppState store, Conversation c) => c.isPrivate && store.settings.salesAgent && !store.settings.personal && SalesAgent.stageOf(store, c) != null;

  static (List<OrderItem>, int) _what(AppState store, Conversation c) {
    final o = SalesAgent.openOrder(store, c.customerId);
    if (o != null) return (o.items, o.total);
    final d = SalesAgent.drafts[c.id];
    return d == null ? (const [], 0) : (d.lines, SalesAgent.totalOf(store, d));
  }

  void _open(BuildContext context) {
    final store = context.store;
    final o = SalesAgent.openOrder(store, conv.customerId);
    if (o != null) {
      Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => o.receiptAt != null ? ReceiptReviewScreen(first: o.id) : OrderDetailScreen(orderId: o.id)));
      return;
    }
    final (items, sum) = _what(store, conv);
    final fa = store.isFa;
    final st = SalesAgent.stageOf(store, conv);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText(ctx.tr('پیش‌نویس سفارش', 'Draft order'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
            if (st != null) AutoText(SaleRow.stage(st), style: TextStyle(fontSize: 14, height: 1.7, color: C.sub)),
            const SizedBox(height: 10),
            for (final i in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  Expanded(child: AutoText('${i.show(fa)} × ${num2(i.qty, fa)}', style: TextStyle(fontSize: 15, height: 1.5, color: C.ink))),
                  AutoText(money(i.price * i.qty, fa), style: TextStyle(fontSize: 14, color: C.text2)),
                ]),
              ),
            Divider(height: 20, color: C.line),
            Row(children: [
              Expanded(child: AutoText(ctx.tr('جمع با ارسال', 'Total with delivery'), style: TextStyle(fontSize: 15, color: C.sub))),
              AutoText(money(sum, fa), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: C.ink)),
            ]),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final st = SalesAgent.stageOf(store, conv);
    if (st == null) return const SizedBox.shrink();
    final (items, sum) = _what(store, conv);
    final me = store.sellerPaused(conv);
    final n = st == SaleStage.placed ? 4 : st.index + 1;
    final what = items.isEmpty ? '' : '${items.first.show(fa)}${items.length > 1 ? (fa ? ' و ${num2(items.length - 1, true)} چیز دیگه' : ' +${items.length - 1}') : ''}';
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 2, 10, 4),
      constraints: const BoxConstraints(minHeight: 56),
      decoration: squircle(color: C.card, radius: 18),
      child: Row(children: [
        const SizedBox(width: 6),
        Tap(
          onTap: () {
            HapticFeedback.selectionClick();
            store.setAiOwner(conv, me ? 'ai' : 'me');
            toast(context, me ? context.tr('فروشنده ادامه می‌ده', 'The seller goes on') : context.tr('با خودته؛ فروشنده کاری نداره', 'It’s yours; the seller stays out'));
          },
          label: me ? context.tr('تو ادامه بده', 'You go on') : context.tr('من ادامه می‌دم', 'I’ll take over'),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: AutoText(me ? context.tr('تو ادامه بده', 'You go on') : context.tr('من ادامه می‌دم', 'I’ll take over'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.accent)),
          ),
        ),
        Expanded(
          child: Tap(
            onTap: () => _open(context),
            scale: 0.99,
            label: context.tr('پیش‌نویس سفارش', 'Draft order'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Column(crossAxisAlignment: fa ? CrossAxisAlignment.end : CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                AutoText([if (what.isNotEmpty) what, if (sum > 0) moneyShort(sum, fa)].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, height: 1.5, fontWeight: FontWeight.w600, color: C.ink)),
                AutoText(SaleRow.stage(st), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.4, color: C.sub)),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 34,
          height: 34,
          child: Stack(alignment: Alignment.center, children: [
            CircularProgressIndicator(value: n / 4, strokeWidth: 3, strokeCap: StrokeCap.round, color: st == SaleStage.receipt || st == SaleStage.placed ? C.greenInk : C.accent, backgroundColor: C.line2),
            AutoText(num2(n, fa), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.ink)),
          ]),
        ),
        const SizedBox(width: 12),
      ]),
    );
  }
}

/// K3 (24-12): a quiet «چرا این رو گفت؟» under what the seller wrote: which product or fact it used,
/// and «این جواب غلط بود» — the right answer takes its place.
class WhyLine extends StatelessWidget {
  const WhyLine({super.key, required this.conv, required this.message});
  final Conversation conv;
  final Message message;

  static bool shows(Message m) => m.sender == Sender.bot && m.kind == MsgKind.text && (m.used?.isNotEmpty ?? false);

  Future<void> _open(BuildContext context) async {
    final store = context.store;
    final used = message.used ?? const <String>[];
    // the question it answered
    final i = conv.messages.indexOf(message);
    final q = i <= 0 ? null : conv.messages.sublist(0, i).reversed.where((m) => m.sender == Sender.customer && m.show(true).trim().isNotEmpty).firstOrNull;
    final wrong = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText(ctx.tr('از کجا گفت؟', 'Where did it get that?'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
            const SizedBox(height: 8),
            for (final u in used)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(padding: const EdgeInsets.only(top: 3), child: Icon(u.startsWith('«') ? Icons.school_rounded : Icons.inventory_2_rounded, size: 18, color: C.accent)),
                  const SizedBox(width: 10),
                  Expanded(child: AutoText(u, style: TextStyle(fontSize: 15, height: 1.6, color: C.ink))),
                ]),
              ),
            const SizedBox(height: 14),
            if (store.can(Perm.settings)) BigBtn(label: ctx.tr('این جواب غلط بود', 'This answer was wrong'), quiet: true, onTap: () => Navigator.of(ctx).pop(true)),
          ]),
        ),
      ),
    );
    if (wrong != true || !context.mounted) return;
    final right = await SellerAnswersPage.ask(context, context.tr('جواب درست چیه؟', 'What’s the right answer?'), about: q == null ? null : '«${q.show(true)}»', hint: context.tr('از این به بعد همین رو می‌گه', 'It says this from now on'));
    if (right == null || right.isEmpty || !context.mounted) return;
    final p = store.products.where((p) => used.contains(p.name)).firstOrNull;
    SalesAgent.learn(store, q?.show(true) ?? '', right, pid: p?.id ?? '');
    unawaited(SalesAgent.syncPack(store, force: true));
    toast(context, context.tr('یاد گرفت. اگه لازمه، خودت به مشتری درستش رو بگو', 'Learnt. Tell the customer yourself if needed'));
  }

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerRight,
        child: Tap(
          onTap: () => _open(context),
          label: context.tr('چرا این رو گفت؟', 'Why did it say that?'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 3, 6, 5),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.auto_awesome_rounded, size: 13, color: C.sub),
              const SizedBox(width: 4),
              AutoText(context.tr('چرا این رو گفت؟', 'Why?'), style: TextStyle(fontSize: 12, color: C.sub)),
            ]),
          ),
        ),
      );
}

/// L3 (24-12): what the seller remembers of a customer — only what they said themselves about size,
/// colour, taste and what they wait for. You see it, correct it, or erase it.
class CustomerMemoryCard extends StatelessWidget {
  const CustomerMemoryCard({super.key, required this.customer});
  final Customer customer;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final m = {for (final k in SellerMemory.keys.keys) if ((customer.memory[k] ?? '').isNotEmpty) k: customer.memory[k]!};
    if (m.isEmpty) return const SizedBox.shrink();
    final names = fa ? SellerMemory.keys : SellerMemory.keysEn;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(context.tr('فروشنده یادشه', 'What the seller remembers')),
      GroupCard(children: [
        for (final e in m.entries)
          Tap(
            scale: 0.99,
            onTap: () async {
              final v = await SellerAnswersPage.ask(context, '${names[e.key]}', text: e.value, hint: context.tr('خالی = پاک بشه', 'Empty = forget'));
              if (v == null) return;
              SalesAgent.setMemory(store, customer, {...m, e.key: v}..removeWhere((_, x) => x.trim().isEmpty));
            },
            label: '${names[e.key]}: ${e.value}',
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                AutoText('${names[e.key]}', style: TextStyle(fontSize: 14, color: C.sub)),
                const SizedBox(width: 12),
                Expanded(child: AutoText(e.value, textAlign: TextAlign.end, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink))),
              ]),
            ),
          ),
        Tap(
          scale: 0.99,
          onTap: () {
            SalesAgent.setMemory(store, customer, const {});
            toast(context, context.tr('یادش رفت', 'Forgotten'));
          },
          label: context.tr('همه‌ش رو یادش بره', 'Forget all of it'),
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            alignment: Alignment.center,
            child: AutoText(context.tr('همه‌ش رو یادش بره', 'Forget all of it'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.red)),
          ),
        ),
      ]),
    ]);
  }
}

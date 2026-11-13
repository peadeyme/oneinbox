import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../data.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';

/// Customers waiting for an item to be back in stock.
class WaitlistScreen extends StatelessWidget {
  WaitlistScreen({super.key});

  void _notify(BuildContext context, List<WaitEntry> entries) {
    final store = context.store;
    var sent = 0;
    for (final e in entries.where((e) => !e.notified)) {
      final c = store.conversation(e.conversationId);
      if (c == null) continue;
      store.send(c, 'خبر خوب 🎉 «${e.item}» دوباره موجود شد! اگه هنوز می‌خوایش، بگو تا برات کنار بذارم.',
          textEn: 'Good news 🎉 "${e.item}" is back in stock! Tell me if you still want it and I will set one aside.');
      store.markWaitNotified(e);
      sent++;
    }
    HapticFeedback.mediumImpact();
    toast(context, context.tr('به ${num2(sent, true)} نفر خبر داده شد', '$sent customers notified'));
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final groups = <String, List<WaitEntry>>{};
    for (final e in store.waitlist) {
      groups.putIfAbsent(e.item, () => []).add(e);
    }
    return SettingsPage(title: context.tr('لیست انتظار', 'Waitlist'), children: [
      if (groups.isEmpty)
        EmptyState(
          icon: Icons.hourglass_empty_rounded,
          title: context.tr('کسی منتظر نیست', 'Nobody is waiting'),
          body: context.tr('تو چت، از ابزارها «لیست انتظار» رو بزن تا مشتری برای کالای ناموجود ثبت بشه.', 'In a chat, open tools and tap "Waitlist" to save a customer for a sold-out item.'),
        ),
      for (final entry in groups.entries)
        SGroup(
          header: entry.key,
          children: [
            for (final e in entry.value)
              Dismissible(
                key: ValueKey(e.id),
                background: Container(color: C.redBg, alignment: AlignmentDirectional.centerEnd, padding: EdgeInsets.symmetric(horizontal: 20), child: Icon(Icons.delete_outline_rounded, color: C.red)),
                onDismissed: (_) => store.removeWait(e),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(children: [
                    Avatar(customer: store.customer(e.customerId), size: 36),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        AutoText(store.customer(e.customerId).show(fa), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
                        AutoText(ago(e.at, fa), style: TextStyle(fontSize: 12, color: C.sub)),
                      ]),
                    ),
                    e.notified
                        ? Pill(text: context.tr('خبر داده شد', 'Notified'), bg: C.greenBg, ink: C.greenInk)
                        : Pill(text: context.tr('منتظر', 'Waiting'), bg: C.amberBg, ink: C.amberText),
                  ]),
                ),
              ),
            if (entry.value.any((e) => !e.notified))
              Tap(
                scale: 0.98,
                onTap: () => _notify(context, entry.value),
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.campaign_rounded, color: C.accent, size: 20),
                    SizedBox(width: 8),
                    AutoText(context.tr('موجود شد — به همه خبر بده', 'Back in stock — notify everyone'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.accent)),
                  ]),
                ),
              ),
          ],
        ),
      if (groups.isNotEmpty)
        Padding(
          padding: EdgeInsets.fromLTRB(14, 12, 14, 0),
          child: AutoText(
            context.tr('تو اینستاگرام فقط به کسایی که تو ۲۴ ساعت اخیر پیام دادن می‌شه پیام فرستاد؛ نسخه‌ی واقعی این رو خودکار رعایت می‌کنه.',
                'On Instagram you can only message people who wrote in the last 24 hours; the live version follows this automatically.'),
            style: TextStyle(fontSize: 12.5, color: C.sub, height: 1.5),
          ),
        ),
    ]);
  }
}

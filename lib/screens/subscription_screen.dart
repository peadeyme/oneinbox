import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../data.dart';
import '../distribution.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';
import 'payment_flow.dart';

/// Packages (3 / 6 / 12 months, all features) + AI usage + AI add-on packs.
class SubscriptionScreen extends StatefulWidget {
  SubscriptionScreen({super.key});

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  String _selected = 'm6';

  List<(IconData, String, String)> _features(BuildContext context, Plan p, {required bool me}) => [
        (Icons.hub_rounded, context.tr('اتصال همه‌ی برنامه‌ها', 'All apps connected'), me ? context.tr('اینستاگرام، واتس‌اپ بیزنس، تلگرام، بله و روبیکا', 'Instagram, WhatsApp Business, Telegram, Bale and Rubika') : context.tr('اینستاگرام، واتس‌اپ بیزنس، تلگرام، بله، روبیکا و سایت', 'Instagram, WhatsApp Business, Telegram, Bale, Rubika and your site')),
        (Icons.auto_awesome_rounded, context.tr('${aiTokens(p.aiPerMonth, true)} هوش مصنوعی در ماه (${aiAboutMsgs(p.aiPerMonth, true)})', '${aiTokens(p.aiPerMonth, false)} of AI a month (${aiAboutMsgs(p.aiPerMonth, false)})'), me ? context.tr('دستیار، پیشنهاد پاسخ و خلاصه', 'Assistant, suggestions and summaries') : context.tr('پاسخ خودکار، پیشنهاد پاسخ و خلاصه', 'Auto-reply, suggestions and summaries')),
        if (me) (Icons.send_rounded, context.tr('انتشار در اینستاگرام', 'Publishing to Instagram'), context.tr('پست، ریلز و استوری از داخل اینزو، با زمان‌بندی', 'Posts, reels and stories from Inzo, scheduled too')),
        if (!me) (Icons.receipt_long_rounded, context.tr('سفارش، فاکتور و رسید', 'Orders, invoices and receipts'), context.tr('ثبت رسید کارت‌به‌کارت از داخل چت', 'Register card-transfer receipts right in the chat')),
        if (!me) (Icons.people_alt_rounded, context.tr('مدیریت مشتری‌ها', 'Customer management'), context.tr('برچسب، یادداشت و یکی‌کردن پروفایل‌ها', 'Tags, notes and merged profiles')),
        if (!me) (Icons.insights_rounded, context.tr('گزارش‌ها', 'Reports'), context.tr('فروش هر کانال، زمان پاسخ و نرخ تبدیل', 'Revenue per channel, reply time and conversion')),
        if (!me) (Icons.campaign_rounded, context.tr('دایرکت هوشمند اینستاگرام', 'Instagram smart DMs'), context.tr('جواب و دایرکت خودکار برای کامنت و استوری، حتی با گوشی خاموش', 'Automatic replies and DMs for comments and stories, even with the phone off')),
        (Icons.lock_rounded, context.tr('قفل اپ و امنیت', 'App lock and security'), Platform.isIOS ? context.tr('Face ID و مدیریت دستگاه‌ها', 'Face ID and device management') : context.tr('قفل بیومتریک و مدیریت دستگاه‌ها', 'Biometric lock and device management')),
      ];

  void _details(Plan p) {
    final fa = context.isFa;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3)))),
            SizedBox(height: 16),
            AutoText(context.tr('پکیج ${num2(p.months, true)} ماهه', '${p.months}-month package'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: C.ink)),
            SizedBox(height: 4),
            AutoText(money(p.price, fa), style: TextStyle(fontSize: 15, color: C.accent, fontWeight: FontWeight.w600)),
            SizedBox(height: 16),
            for (final f in _features(context, p, me: context.store.settings.personal))
              Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: squircle(color: C.accentSoft, radius: 10),
                    child: Icon(f.$1, size: 18, color: C.accent),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      AutoText(f.$2, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
                      AutoText(f.$3, style: TextStyle(fontSize: 13, color: C.sub)),
                    ]),
                  ),
                ]),
              ),
            SizedBox(height: 12),
            PrimaryButton(label: context.tr('انتخاب این پکیج', 'Choose this package'), onTap: () {
              Navigator.of(ctx).pop();
              setState(() => _selected = p.id);
            }),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final sub = store.subscription;
    final plan = sub.plan;
    final used = sub.aiUsed.clamp(0, sub.aiPerMonth);
    final active = sub.active;

    return SettingsPage(title: context.tr('اشتراک‌های من', 'My subscriptions'), children: [
      // Current status
      Padding(
        padding: EdgeInsets.only(top: 12),
        child: Container(
          padding: EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5B45E6), Color(0xFF8A5CF6)]),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.workspace_premium_rounded, color: Colors.white, size: 22),
              SizedBox(width: 8),
              AutoText(
                sub.free
                    ? context.tr('حالت شخصی رایگان', 'Free personal')
                    : sub.planId == 'trial'
                        ? context.tr('دوره‌ی آزمایشی', 'Free trial')
                        : context.tr('پکیج ${num2(plan.months, true)} ماهه', '${plan.months}-month package'),
                style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ]),
            SizedBox(height: 6),
            AutoText(
              sub.free
                  ? context.tr('همیشه رایگان؛ سهم هر ماه از اول ماه بعد پر می‌شه', 'Free for good — the allowances refill every month')
                  : active
                      ? context.tr('${num2(sub.daysLeft, true)} روز باقی‌مانده', '${sub.daysLeft} days left')
                      : context.tr('اشتراک تموم شده', 'Subscription ended'),
              style: TextStyle(color: Color(0xE6FFFFFF), fontSize: 14),
            ),
            SizedBox(height: 16),
            Row(children: [
              AutoText(context.tr('هوش مصنوعی این ماه', 'AI this month'), style: TextStyle(color: Color(0xE6FFFFFF), fontSize: 13)),
              Spacer(),
              AutoText('${aiTokens(used, fa)} / ${aiTokens(sub.aiPerMonth, fa)}', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
            ]),
            SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Container(
                height: 7,
                color: Color(0x40FFFFFF),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FractionallySizedBox(widthFactor: sub.aiPerMonth == 0 ? 0 : (used / sub.aiPerMonth).clamp(0.0, 1.0), child: Container(color: Colors.white)),
                ),
              ),
            ),
            if (sub.repliesLimited) ...[
              SizedBox(height: 14),
              Row(children: [
                AutoText(context.tr('پاسخ آماده‌ی این ماه', 'Ready replies this month'), style: TextStyle(color: Color(0xE6FFFFFF), fontSize: 13)),
                Spacer(),
                AutoText('${num2(sub.repliesUsed.clamp(0, sub.repliesPerMonth), fa)} / ${num2(sub.repliesPerMonth, fa)}',
                    style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
              ]),
              SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  height: 7,
                  color: Color(0x40FFFFFF),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FractionallySizedBox(widthFactor: (sub.repliesUsed / sub.repliesPerMonth).clamp(0.0, 1.0), child: Container(color: Colors.white)),
                  ),
                ),
              ),
              if (sub.repliesExtra > 0) ...[
                SizedBox(height: 8),
                AutoText(context.tr('+ ${num2(sub.repliesExtra, true)} پاسخ از بسته‌ی اضافه', '+ ${sub.repliesExtra} add-on replies'), style: TextStyle(color: Colors.white, fontSize: 13)),
              ],
            ],
            if (sub.aiExtra > 0) ...[
              SizedBox(height: 8),
              AutoText(context.tr('+ ${num2(sub.aiExtra, true)} پیام از بسته‌ی اضافه', '+ ${sub.aiExtra} add-on messages'), style: TextStyle(color: Colors.white, fontSize: 13)),
            ],
          ]),
        ),
      ),

      if (!store.isDemo) _all(context),

      // Google Play / App Store builds sell nothing inside the app (their rules); the account shows what it has
      if (!Distribution.sells)
        SGroup(
          footer: context.tr('اشتراک و بسته‌ها روی حسابت ثبت می‌شن و روی همه‌ی دستگاه‌هات یکی‌ان.', 'Your plan and packs live on your account, the same on all your devices.'),
          children: [
            STile(
              icon: Icons.refresh_rounded,
              color: C.accent,
              title: context.tr('به‌روزرسانی وضعیت اشتراک', 'Refresh my plan'),
              onTap: () async {
                await store.refreshAccount();
                if (context.mounted) toast(context, context.tr('به‌روز شد', 'Updated'));
              },
            ),
          ],
        ),
      if (Distribution.sells) ...[
      SGroup(
        header: store.settings.personal ? context.tr('پکیج‌ها (اختیاری)', 'Packages (optional)') : context.tr('پکیج‌ها · همه‌ی امکانات', 'Packages · all features'),
        footer: store.settings.personal
            ? context.tr('حالت شخصی بدون پکیج هم رایگانه؛ پکیج هوش مصنوعی بیشتر و انتشار در اینستاگرام رو اضافه می‌کنه.', 'Personal mode is free without one; a package adds more AI and publishing to Instagram.')
            : context.tr('روی هر پکیج بزن تا جزئیاتش رو ببینی.', 'Tap a package to see everything included.'),
        children: [
          for (final p in Plan.all)
            Tap(
              scale: 0.985,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _selected = p.id);
              },
              child: Padding(
                padding: EdgeInsets.fromLTRB(14, 14, 10, 14),
                child: Row(children: [
                  AnimatedContainer(
                    duration: Duration(milliseconds: 200),
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _selected == p.id ? C.accent : Colors.transparent,
                      border: Border.all(color: _selected == p.id ? C.accent : C.sub3, width: 2),
                    ),
                    child: _selected == p.id ? Icon(Icons.check_rounded, size: 14, color: Colors.white) : null,
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        AutoText(context.tr('${num2(p.months, true)} ماهه', '${p.months} months'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: C.ink)),
                        if (p.onSale) ...[
                          SizedBox(width: 8),
                          Pill(text: context.tr('فروش ویژه', 'Sale'), bg: C.redBg, ink: C.red, size: 10.5),
                        ] else if (p.badgeFa != null) ...[
                          SizedBox(width: 8),
                          Pill(text: fa ? p.badgeFa! : p.badgeEn!, bg: C.accentSoft, ink: C.accent, size: 10.5),
                        ],
                      ]),
                      if (p.onSale) ...[
                        SizedBox(height: 2),
                        AutoText(money(p.listPrice, fa), style: TextStyle(fontSize: 12, color: C.sub, decoration: TextDecoration.lineThrough)),
                      ],
                      SizedBox(height: 2),
                      AutoText(
                        '${money(p.price, fa)} · ${context.tr('ماهی حدود ${moneyShort(p.price ~/ p.months, true)}', 'about ${moneyShort(p.price ~/ p.months, false)} a month')}',
                        style: TextStyle(fontSize: 13, color: C.sub),
                      ),
                    ]),
                  ),
                  Tap(
                    onTap: () => _details(p),
                    label: context.tr('جزئیات', 'Details'),
                    child: Padding(
                      padding: EdgeInsets.all(6),
                      child: AutoText(context.tr('جزئیات', 'Details'), style: TextStyle(fontSize: 14, color: C.accent, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ]),
              ),
            ),
        ],
      ),
      SizedBox(height: 14),
      PrimaryButton(
        label: context.tr('خرید پکیج', 'Buy package'),
        icon: Icons.lock_open_rounded,
        onTap: () {
          buy(context, planItem(Plan.byId(_selected)));
        },
      ),

      if (!store.settings.personal && SitePack.all.isNotEmpty && Distribution.payRoute == PayRoute.web)
        SGroup(
          header: context.tr('اشتراک + سایت · ${num2(SitePack.all.first.percent, true)}٪ ارزون‌تر', 'Subscription + website · ${SitePack.all.first.percent}% less'),
          footer: context.tr('هر دو با هم تمدید می‌شن. اگه الان زمان یکی‌شون خیلی بیشتره، هر کدوم از تاریخ خودش ادامه پیدا می‌کنه و روزی کم نمی‌شه. تاریخ دقیق رو قبل از پرداخت می‌بینی.',
              'Both are renewed together. If one of them has much more time left, each goes on from its own date and no day is lost. You see the exact dates before paying.'),
          children: [
            for (final p in SitePack.all)
              STile(
                icon: Icons.storefront_rounded,
                color: const Color(0xFF34C759),
                title: context.tr('${num2(p.months, true)} ماهه', '${p.months} months'),
                subtitle: p.listPrice > p.price ? context.tr('جدا جدا می‌شه ${money(p.listPrice, true)}', '${money(p.listPrice, false)} apart') : null,
                value: money(p.price, fa),
                onTap: () => buy(context, sitePackItem(p)),
              ),
          ],
        ),
      if (store.settings.personal && ReplyPack.all.isNotEmpty && Distribution.payRoute == PayRoute.web)
        SGroup(
          header: context.tr('بسته‌ی پاسخ آماده', 'Ready-reply packs'),
          footer: context.tr('وقتی پاسخ‌های آماده‌ی این ماه تموم بشه.',
              'When the month’s ready replies run out.'),
          children: [
            for (final r in ReplyPack.all)
              STile(
                icon: Icons.quickreply_rounded,
                color: const Color(0xFF30B0C7),
                title: context.tr('${num2(r.replies, true)} پاسخ آماده', '${r.replies} ready replies'),
                value: money(r.price, fa),
                onTap: () => buy(context, replyPackItem(r)),
              ),
          ],
        ),
      SGroup(
        header: context.tr('بسته‌ی اضافه‌ی هوش مصنوعی', 'AI add-on packs'),
        footer: active
            ? context.tr('بسته‌ها تا پایان اشتراک اعتبار دارن.', 'Packs stay valid until your subscription ends.')
            : context.tr('برای خرید بسته‌ی اضافه، اشتراک فعال لازمه.', 'An active subscription is required to buy add-on packs.'),
        children: [
          for (final a in AiPack.all)
            STile(
              icon: Icons.auto_awesome_rounded,
              color: Color(0xFF7D5CFF),
              title: context.tr('${aiTokens(a.messages, true)} · ${aiAboutMsgs(a.messages, true)}', '${aiTokens(a.messages, false)} · ${aiAboutMsgs(a.messages, false)}'),
              value: money(a.price, fa),
              onTap: active
                  ? () => buy(context, packItem(a))
                  : () => toast(context, context.tr('اول اشتراک بخر', 'Buy a subscription first')),
            ),
        ],
      ),
      ],
    ]);
  }

  /// 26-12: everything you have, side by side, with its end date.
  Widget _all(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final sub = store.subscription;
    final member = store.team?.isMember ?? false;
    String day(DateTime d) => fa ? jalaliLabel(d, withYear: true) : '${d.year}/${d.month}/${d.day}';
    int left(DateTime d) => (d.difference(DateTime.now()).inMinutes / 1440).ceil().clamp(0, 9999);
    String days(DateTime d) => context.tr('${num2(left(d), true)} روز', '${left(d)} days');
    final refill = DateTime(sub.aiMonthStart.year, sub.aiMonthStart.month + 1, sub.aiMonthStart.day);
    final site = store.siteState;
    final siteLeft = store.siteUntil == null ? 0 : left(store.siteUntil!);
    return SGroup(
      header: context.tr('همه با هم', 'All together'),
      children: [
        STile(
          icon: Icons.workspace_premium_rounded,
          color: sub.active && (sub.free || sub.daysLeft > 7) ? const Color(0xFF5B45E6) : (sub.active ? C.amberBar : C.red),
          title: context.tr('اشتراک اینزو', 'Inzo subscription'),
          subtitle: sub.free ? context.tr('حالت شخصی رایگان؛ تموم نمی‌شه', 'Free personal; it doesn’t end') : (sub.active ? context.tr('تا ${day(sub.endsAt)}', 'Until ${day(sub.endsAt)}') : context.tr('تموم شد ${day(sub.endsAt)}', 'Ended ${day(sub.endsAt)}')),
          value: sub.free ? null : (sub.active ? days(sub.endsAt) : context.tr('تموم شده', 'Ended')),
        ),
        if (!store.settings.personal && !member)
          STile(
            icon: Icons.storefront_rounded,
            color: site == 'closed' && store.siteBuilt ? C.red : (site == 'none' || site == 'closed' ? C.sub3 : (siteLeft <= 7 ? C.amberBar : const Color(0xFF34C759))),
            title: context.tr('سایت فروشگاه', 'Shop website'),
            subtitle: switch (site) {
              'active' when store.siteUntil != null => context.tr('تا ${day(store.siteUntil!)}', 'Until ${day(store.siteUntil!)}'),
              'trial' when store.siteUntil != null => context.tr('رایگان تا ${day(store.siteUntil!)}', 'Free until ${day(store.siteUntil!)}'),
              'closed' when store.siteErase != null => context.tr('بسته شده · ${day(store.siteErase!)} پاک می‌شه', 'Closed · erased on ${day(store.siteErase!)}'),
              'closed' => context.tr('زمانش تموم شده', 'Its time is over'),
              _ => context.tr('هنوز نداری', 'You don’t have one yet'),
            },
            value: site == 'active' || site == 'trial' ? (store.siteUntil == null ? null : days(store.siteUntil!)) : (site == 'closed' && store.siteBuilt ? context.tr('بسته', 'Closed') : null),
          ),
        STile(
          icon: Icons.auto_awesome_rounded,
          color: const Color(0xFF7D5CFF),
          title: context.tr('هوش مصنوعی', 'AI'),
          subtitle: sub.active
              ? (sub.free || refill.isBefore(sub.endsAt) ? context.tr('${day(refill)} دوباره پر می‌شه', 'Refills on ${day(refill)}') : context.tr('تا پایان اشتراک', 'Until the subscription ends'))
              : context.tr('با اشتراک فعال', 'With an active subscription'),
          value: aiTokens(sub.aiLeft, fa),
        ),
      ],
    );
  }
}

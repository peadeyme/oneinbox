import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'home_shell.dart';
import 'connect_screen.dart';
import 'splash_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final s = store.settings;

    Widget row({required IconData icon, required String title, String? sub, Widget? trailing, VoidCallback? onTap, Color iconBg = C.accentSoft, Color iconInk = C.accent}) =>
        Tap(
          scale: 0.985,
          onTap: onTap,
          haptic: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 19, color: iconInk),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  if (sub != null) Text(sub, style: const TextStyle(fontSize: 12, color: C.sub, height: 1.5)),
                ]),
              ),
              if (trailing != null) trailing,
              if (trailing == null && onTap != null) const Icon(Icons.chevron_right_rounded, color: C.sub),
            ]),
          ),
        );

    Future<void> pickTime(bool from) async {
      final m = from ? s.fromMin : s.toMin;
      final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60));
      if (t == null) return;
      store.updateSettings((x) {
        if (from) {
          x.fromMin = t.hour * 60 + t.minute;
        } else {
          x.toMin = t.hour * 60 + t.minute;
        }
      });
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, GlassTabBar.reserved), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
            child: Text(context.tr('تنظیمات', 'Settings'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
          ),

          SectionLabel(context.tr('کانال‌ها', 'Channels')),
          GroupCard(children: [
            for (final ch in Channel.values)
              row(
                icon: Icons.link_rounded,
                iconBg: ch.color.withAlpha(30),
                iconInk: ch.color,
                title: fa ? ch.nameFa : ch.nameEn,
                sub: store.hub.adapterFor(ch).isLive
                    ? context.tr('متصل', 'Connected')
                    : ch == Channel.tg
                        ? context.tr('حالت دمو · اتصال واقعی آماده‌ست', 'Demo mode · real connection available')
                        : context.tr('حالت دمو · اتصال واقعی به‌زودی', 'Demo mode · real connection coming soon'),
                onTap: ch == Channel.tg
                    ? () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const ConnectScreen()))
                    : () => toast(context, context.tr('اتصال ${ch.nameFa} بعد از دریافت API متا فعال می‌شه', '${ch.nameEn} connects once the Meta API is ready')),
              ),
          ]),

          SectionLabel(context.tr('هوش مصنوعی', 'Assistant')),
          GroupCard(children: [
            row(
              icon: Icons.smart_toy_outlined,
              title: context.tr('پاسخ خودکار ربات', 'Auto-reply'),
              sub: context.tr('ربات هر جا مطمئن بود خودش جواب می‌ده، وگرنه به تو می‌سپاره', 'Answers when confident, otherwise hands over to you'),
              trailing: OiSwitch(value: s.autopilot),
              onTap: () {
                HapticFeedback.selectionClick();
                store.updateSettings((x) => x.autopilot = !x.autopilot);
              },
            ),
            row(
              icon: Icons.bolt_rounded,
              title: context.tr('پاسخ‌های آماده', 'Quick replies'),
              sub: '${num2(store.quickReplies.length, fa)} ${context.tr('پاسخ · تو چت / بزن', 'replies · type / in a chat')}',
              onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const QuickRepliesScreen())),
            ),
          ]),

          SectionLabel(context.tr('پرداخت کارت‌به‌کارت', 'Card-to-card payment')),
          GroupCard(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
              child: TextFormField(
                initialValue: s.cardNumber,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(16)],
                onChanged: (v) => store.updateSettings((x) => x.cardNumber = v),
                decoration: InputDecoration(labelText: context.tr('شماره کارت', 'Card number'), border: InputBorder.none),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
              child: TextFormField(
                initialValue: s.cardHolder,
                onChanged: (v) => store.updateSettings((x) => x.cardHolder = v),
                decoration: InputDecoration(labelText: context.tr('به نام', 'Card holder'), border: InputBorder.none),
              ),
            ),
          ]),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 8, 0),
            child: Text(context.tr('این اطلاعات تو «درخواست پرداخت» برای مشتری فرستاده می‌شه.', 'Sent to customers with a payment request.'),
                style: const TextStyle(fontSize: 12, color: C.sub)),
          ),

          SectionLabel(context.tr('ساعت کاری', 'Business hours')),
          GroupCard(children: [
            row(
              icon: Icons.schedule_rounded,
              title: context.tr('پیام خارج از ساعت کاری', 'After-hours message'),
              sub: s.hoursOn ? '${hhmm(s.fromMin, fa)} – ${hhmm(s.toMin, fa)}' : context.tr('خاموش', 'Off'),
              trailing: OiSwitch(value: s.hoursOn),
              onTap: () {
                HapticFeedback.selectionClick();
                store.updateSettings((x) => x.hoursOn = !x.hoursOn);
              },
            ),
            if (s.hoursOn) ...[
              row(icon: Icons.wb_sunny_outlined, title: context.tr('شروع', 'Opens'), trailing: Text(hhmm(s.fromMin, fa), style: const TextStyle(fontWeight: FontWeight.w800)), onTap: () => pickTime(true)),
              row(icon: Icons.nights_stay_outlined, title: context.tr('پایان', 'Closes'), trailing: Text(hhmm(s.toMin, fa), style: const TextStyle(fontWeight: FontWeight.w800)), onTap: () => pickTime(false)),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: TextFormField(
                  initialValue: s.awayMsg,
                  minLines: 2,
                  maxLines: 4,
                  onChanged: (v) => store.updateSettings((x) => x.awayMsg = v),
                  style: const TextStyle(fontSize: 13.5, height: 1.6),
                  decoration: InputDecoration(
                    labelText: context.tr('متن پیام', 'Message'),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
              ),
            ],
          ]),

          SectionLabel(context.tr('عمومی', 'General')),
          GroupCard(children: [
            row(
              icon: Icons.translate_rounded,
              title: context.tr('زبان', 'Language'),
              trailing: Text(fa ? 'فارسی' : 'English', style: const TextStyle(fontWeight: FontWeight.w700, color: C.sub2)),
              onTap: store.toggleLang,
            ),
            row(
              icon: Icons.play_circle_outline_rounded,
              title: context.tr('حالت دمو', 'Demo mode'),
              sub: context.tr('هر ۳۰ ثانیه یه پیام آزمایشی می‌رسه', 'A sample message arrives every 30 seconds'),
              trailing: OiSwitch(value: s.demoMode),
              onTap: () {
                HapticFeedback.selectionClick();
                store.updateSettings((x) => x.demoMode = !x.demoMode);
              },
            ),
            row(
              icon: Icons.restart_alt_rounded,
              iconBg: const Color(0xFFFCE8E8),
              iconInk: const Color(0xFFB54747),
              title: context.tr('بازنشانی اطلاعات دمو', 'Reset demo data'),
              onTap: () async {
                final ok = await showCupertinoDialog<bool>(
                  context: context,
                  builder: (ctx) => CupertinoAlertDialog(
                    title: Text(context.tr('بازنشانی اطلاعات؟', 'Reset data?')),
                    content: Text(context.tr('همه‌ی گفتگوها، مشتری‌ها و سفارش‌ها به حالت اول برمی‌گردن.', 'All conversations, customers and orders go back to the start.')),
                    actions: [
                      CupertinoDialogAction(child: Text(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
                      CupertinoDialogAction(isDestructiveAction: true, child: Text(context.tr('بازنشانی', 'Reset')), onPressed: () => Navigator.of(ctx).pop(true)),
                    ],
                  ),
                );
                if (ok == true) store.resetDemo();
              },
            ),
          ]),
          const SizedBox(height: 28),
          const Center(child: InzoMark(size: 40)),
          const SizedBox(height: 4),
          Center(child: Text('Inzo 0.4', style: TextStyle(fontFamily: 'Poppins', fontSize: 13, color: C.sub.withAlpha(200)))),
        ]),
      ),
    );
  }
}

class QuickRepliesScreen extends StatelessWidget {
  const QuickRepliesScreen({super.key});

  Future<void> _add(BuildContext context) async {
    final store = context.store;
    final sc = TextEditingController();
    final tx = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(context.tr('پاسخ آماده‌ی جدید', 'New quick reply'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          _field(sc, context.tr('کلید میانبر، مثلاً «تخفیف»', 'Shortcut, e.g. "discount"'), autofocus: true),
          const SizedBox(height: 10),
          _field(tx, context.tr('متن پاسخ', 'Reply text'), lines: 3),
          const SizedBox(height: 12),
          PrimaryButton(label: context.tr('ذخیره', 'Save'), onTap: () => Navigator.of(ctx).pop(true)),
        ]),
      ),
    );
    if (ok == true && sc.text.trim().isNotEmpty && tx.text.trim().isNotEmpty) store.addQuickReply(sc.text, tx.text);
  }

  static Widget _field(TextEditingController c, String hint, {int lines = 1, bool autofocus = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(14)),
        child: TextField(
          controller: c,
          autofocus: autofocus,
          minLines: lines,
          maxLines: lines + 2,
          decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hint, hintStyle: const TextStyle(color: C.sub)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          BackHeader(
            title: context.tr('پاسخ‌های آماده', 'Quick replies'),
            trailing: Tap(
              onTap: () => _add(context),
              label: context.tr('افزودن', 'Add'),
              child: const SizedBox(width: 44, height: 44, child: Icon(Icons.add_rounded, size: 26, color: C.accent)),
            ),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              Text(context.tr('تو هر چتی / بزن و از این لیست انتخاب کن.', 'Type / in any chat and pick from this list.'),
                  style: const TextStyle(fontSize: 13, color: C.sub)),
              const SizedBox(height: 12),
              if (store.quickReplies.isEmpty)
                EmptyState(icon: Icons.bolt_rounded, title: context.tr('خالیه', 'Empty'), body: context.tr('با + اولین پاسخ آماده رو بساز.', 'Tap + to create your first quick reply.')),
              if (store.quickReplies.isNotEmpty)
                GroupCard(children: [
                  for (final q in store.quickReplies)
                    Dismissible(
                      key: ValueKey(q.id),
                      background: Container(color: const Color(0xFFFCE8E8), alignment: AlignmentDirectional.centerEnd, padding: const EdgeInsets.symmetric(horizontal: 20), child: const Icon(Icons.delete_outline_rounded, color: Color(0xFFB54747))),
                      onDismissed: (_) => store.removeQuickReply(q),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('/${q.shortcut}', style: const TextStyle(fontWeight: FontWeight.w800, color: C.accent)),
                          const SizedBox(width: 10),
                          Expanded(child: Text(q.text, style: const TextStyle(fontSize: 13.5, color: C.text2, height: 1.55))),
                        ]),
                      ),
                    ),
                ]),
              const SizedBox(height: 10),
              Text(context.tr('برای حذف، ردیف رو به کنار بکش.', 'Swipe a row to delete it.'), style: const TextStyle(fontSize: 12, color: C.sub)),
            ]),
          ),
        ]),
      ),
    );
  }
}

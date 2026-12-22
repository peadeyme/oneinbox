import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../data.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';

/// Send one message to many customers — following each channel's own rules.
class CampaignScreen extends StatefulWidget {
  CampaignScreen({super.key, this.conversationIds});

  /// When opened from multi-select in the inbox.
  final List<String>? conversationIds;

  @override
  State<CampaignScreen> createState() => _CampaignScreenState();
}

class _CampaignScreenState extends State<CampaignScreen> {
  // in the work language
  final _text = TextEditingController(text: AppState.current?.workFa == false ? 'Hi {name} 🌸 ' : 'سلام {نام} عزیز 🌸 ');

  /// Telegram is a personal account: a big blast to people who never wrote to you gets it limited.
  static const tgDailyCap = 50;
  bool _tgWroteOnly = true;
  final _channels = <Channel>{...Channel.core};
  final _tags = <String>{};
  bool _buyersOnly = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  List<Conversation> _targets(AppState store) {
    final fixed = widget.conversationIds;
    if (fixed != null) return store.conversations.where((c) => fixed.contains(c.id)).toList();
    final since = DateTime.now().subtract(const Duration(days: 30));
    final byCustomer = <String, Conversation>{};
    for (final c in store.sortedConversations) {
      if (!_channels.contains(c.channel)) continue;
      // people only: not Saved Messages, groups or channels
      if (!c.isPrivate || c.kind == 'saved' || c.archived) continue;
      final cust = store.customer(c.customerId);
      if (cust.special != null) continue;
      if (c.channel == Channel.tg && _tgWroteOnly && c.lastFromCustomer == null) continue;
      if (_tags.isNotEmpty && !cust.tags.any(_tags.contains)) continue;
      if (_buyersOnly && !store.ordersOf(cust.id).any((o) => o.createdAt.isAfter(since) && o.status.isRevenue)) continue;
      byCustomer.putIfAbsent(c.customerId, () => c); // most recent chat per customer
    }
    return byCustomer.values.toList();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final targets = _targets(store);
    var ok = targets.where(AppState.campaignEligible).toList();
    // Telegram: at most [tgDailyCap] a day (the most recent chats first)
    final tgAll = ok.where((c) => c.channel == Channel.tg).toList();
    final tgOver = tgAll.length > tgDailyCap ? tgAll.length - tgDailyCap : 0;
    if (tgOver > 0) {
      final drop = tgAll.skip(tgDailyCap).map((c) => c.id).toSet();
      ok = ok.where((c) => !drop.contains(c.id)).toList();
    }
    final blocked = targets.where((c) => !AppState.campaignEligible(c)).toList();
    int count(Channel ch, List<Conversation> l) => l.where((c) => c.channel == ch).length;
    final run = store.campaign;

    final preview = AppState.personalize(_text.text, targets.isEmpty ? (fa ? 'کوثر' : 'Kowsar') : store.customer(targets.first.customerId).greet(fa));

    return SettingsPage(title: context.tr('ارسال پیام گروهی', 'Campaign'), children: [
      if (run != null) _runCard(store, run),

      SGroup(header: context.tr('پیام', 'Message'), footer: context.tr('{نام} با اسم کوچیک هر مشتری عوض می‌شه.', '{name} is replaced with each customer’s first name.'), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
            controller: _text,
            minLines: 3,
            maxLines: 7,
            onChanged: (_) => setState(() {}),
            style: TextStyle(fontSize: 16, color: C.ink, height: 1.5),
            decoration: InputDecoration(border: InputBorder.none, hintText: hintOf(context.tr('متن پیام…', 'Your message…')), hintStyle: TextStyle(color: C.sub)),
          )),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Wrap(spacing: 8, children: [
            Tap(
              onTap: () {
                _text.text = '${_text.text}${store.workFa ? '{نام}' : '{name}'}';
                setState(() {});
              },
              child: Pill(text: context.tr('+ اسم مشتری', '+ Customer name'), bg: C.accentSoft, ink: C.accent, size: 13),
            ),
          ]),
        ),
      ]),

      if (widget.conversationIds == null)
        SGroup(header: context.tr('مخاطب‌ها', 'Audience'), children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final ch in Channel.values)
                  _chip(fa ? ch.nameFa : ch.nameEn, _channels.contains(ch), () => setState(() => _channels.contains(ch) ? _channels.remove(ch) : _channels.add(ch)),
                      lead: BrandIcon(channel: ch, size: 15, color: _channels.contains(ch) ? Colors.white : ch.color)),
              ]),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final t in kTagLabels.keys) _chip(tagLabel(t, fa), _tags.contains(t), () => setState(() => _tags.contains(t) ? _tags.remove(t) : _tags.add(t))),
              ]),
              const SizedBox(height: 12),
              _chip(context.tr('فقط خریدارهای ۳۰ روز اخیر', 'Only buyers in the last 30 days'), _buyersOnly, () => setState(() => _buyersOnly = !_buyersOnly)),
              if (_channels.contains(Channel.tg)) ...[
                const SizedBox(height: 8),
                _chip(context.tr('تلگرام: فقط کسایی که بهت پیام دادن', 'Telegram: only people who wrote to you'), _tgWroteOnly, () => setState(() => _tgWroteOnly = !_tgWroteOnly)),
              ],
            ]),
          ),
        ]),

      SGroup(header: context.tr('چه کسانی دریافت می‌کنن', 'Who will receive it'), children: [
        for (final ch in Channel.values)
          if (count(ch, targets) > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(padding: const EdgeInsets.only(top: 2), child: BrandIcon(channel: ch, size: 20)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    AutoText(
                      fa ? '${num2(count(ch, ok), true)} نفر ارسال می‌شه' : '${count(ch, ok)} will receive it',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink),
                    ),
                    if (ch == Channel.tg && tgOver > 0)
                      AutoText(
                        fa
                            ? '${num2(tgOver, true)} نفر امروز نه: تلگرام حساب شخصیه و پیام انبوه باعث محدود شدنش می‌شه. حداکثر ${num2(tgDailyCap, true)} نفر در روز؛ بقیه رو فردا بفرست.'
                            : '$tgOver won’t today: Telegram is a personal account and mass messages get it limited. At most $tgDailyCap a day — send the rest tomorrow.',
                        style: TextStyle(fontSize: 13, color: C.red, height: 1.45, fontWeight: FontWeight.w600),
                      ),
                    if (count(ch, blocked) > 0)
                      AutoText(
                        fa
                            ? (ch == Channel.wa
                                ? '${num2(count(ch, blocked), true)} نفر نه؛ پیام گروهی واتس‌اپ هزینه‌داره و اینزو فعلاً نمی‌فرسته.'
                                : '${num2(count(ch, blocked), true)} نفر نه؛ اینستاگرام فقط اجازه‌ی پیام به کسایی رو می‌ده که تو ۲۴ ساعت اخیر پیام دادن.')
                            : (ch == Channel.wa
                                ? '${count(ch, blocked)} won\'t — bulk WhatsApp messages cost money; Inzo doesn\'t send them yet.'
                                : '${count(ch, blocked)} won\'t — Instagram only allows messaging people who wrote in the last 24 hours.'),
                        style: TextStyle(fontSize: 13, color: C.amberText, height: 1.45),
                      ),
                  ]),
                ),
              ]),
            ),
        if (targets.isEmpty)
          Padding(padding: const EdgeInsets.all(16), child: AutoText(context.tr('کسی با این فیلترها پیدا نشد.', 'No one matches these filters.'), style: TextStyle(color: C.sub))),
      ]),

      SGroup(header: context.tr('پیش‌نمایش', 'Preview'), children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: squircle(color: C.accent, radius: 16),
              child: AutoText(preview, style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.45)),
            ),
          ),
        ),
      ]),

      const SizedBox(height: 18),
      AnimatedOpacity(
        opacity: ok.isEmpty || _text.text.trim().isEmpty || run != null ? 0.4 : 1,
        duration: const Duration(milliseconds: 200),
        child: PrimaryButton(
          label: fa ? 'ارسال به ${num2(ok.length, true)} نفر' : 'Send to ${ok.length}',
          icon: Icons.send_rounded,
          onTap: () {
            if (ok.isEmpty || _text.text.trim().isEmpty || store.campaign != null || demoBlocked(context)) return;
            HapticFeedback.mediumImpact();
            // slow and steady: 3 every 20 seconds
            store.startCampaign(ok, _text.text.trim(), batch: 3, every: const Duration(seconds: 20));
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 0),
        child: AutoText(
          context.tr('برای اینکه حسابت محدود نشه، پیام‌ها آروم فرستاده می‌شن (هر ۲۰ ثانیه ۳ نفر). تا تموم شدن، اینزو رو باز نگه دار.',
              'So your accounts don’t get limited, messages go out slowly (3 every 20 seconds). Keep Inzo open until it finishes.'),
          style: TextStyle(fontSize: 13, color: C.sub, height: 1.5),
        ),
      ),
    ]);
  }

  Widget _runCard(AppState store, CampaignRun run) {
    final fa = store.isFa;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: squircle(color: C.pulseBg, radius: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(run.done ? Icons.check_circle_rounded : Icons.campaign_rounded, color: C.accent, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: AutoText(
                run.done
                    ? context.tr('ارسال تموم شد', 'Campaign finished')
                    : (run.paused ? context.tr('متوقف شده', 'Paused') : context.tr('در حال ارسال…', 'Sending…')),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.botInk),
              ),
            ),
            AutoText('${num2(run.sent, fa)} / ${num2(run.ids.length, fa)}', style: TextStyle(fontWeight: FontWeight.w700, color: C.botInk)),
          ]),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Container(
              height: 8,
              color: C.pulseTrack,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: AnimatedFractionallySizedBox(duration: const Duration(milliseconds: 420), widthFactor: run.progress, child: Container(color: C.accent)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            if (!run.done)
              Tap(
                onTap: () => store.pauseCampaign(!run.paused),
                child: AutoText(run.paused ? context.tr('ادامه', 'Resume') : context.tr('توقف', 'Pause'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w600)),
              ),
            const Spacer(),
            Tap(
              onTap: store.cancelCampaign,
              child: AutoText(run.done ? context.tr('بستن', 'Close') : context.tr('لغو', 'Cancel'), style: TextStyle(color: run.done ? C.accent : C.red, fontWeight: FontWeight.w600)),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _chip(String label, bool on, VoidCallback onTap, {Widget? lead}) => Tap(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: on ? C.accent : C.field, borderRadius: BorderRadius.circular(20)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (lead != null) ...[lead, const SizedBox(width: 6)],
            AutoText(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: on ? Colors.white : C.text2)),
          ]),
        ),
      );
}

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.chat});

  final Chat chat;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _scroll = ScrollController();
  final _timers = <Timer>[];

  String _tone = 'friendly';
  bool _showCustomer = true;
  bool _sending = false, _sent = false, _typing = false, _receipt = false, _paid = false;

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    _scroll.dispose();
    super.dispose();
  }

  void _later(int ms, VoidCallback f) {
    _timers.add(Timer(Duration(milliseconds: ms), () {
      if (!mounted) return;
      setState(f);
      _scrollDown();
    }));
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(_scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 420), curve: kEase);
    });
  }

  String _suggestion(BuildContext context) {
    final first = context.isFa ? widget.chat.firstFa : widget.chat.firstEn;
    return _tone == 'friendly'
        ? context.tr(
            'سلام $first جان! سایز ۴۲ مشکی موجوده و ارسال به شیراز ۲ تا ۳ روز کاری طول می‌کشه. لینک پرداخت رو برات بفرستم؟',
            'Hi $first! Size 42 in black is in stock, and delivery to Shiraz takes 2–3 business days. Want me to send the payment link?')
        : context.tr(
            'سلام، وقت بخیر. سایز ۴۲ مشکی موجود است و ارسال به شیراز ۲ تا ۳ روز کاری زمان می‌برد. در صورت تمایل لینک پرداخت ارسال شود؟',
            'Hello. Size 42 in black is available; delivery to Shiraz takes 2–3 business days. Shall we send you the payment link?');
  }

  void _send() {
    if (_sending || _sent) return;
    HapticFeedback.lightImpact();
    setState(() => _sending = true);
    _later(230, () {
      _sending = false;
      _sent = true;
    });
    _later(900, () => _typing = true);
    _later(2300, () {
      _typing = false;
      _receipt = true;
      HapticFeedback.mediumImpact();
    });
  }

  void _openSheet() {
    final actions = [
      (Icons.reply_rounded, context.tr('پاسخ', 'Reply'), const Color(0xFF4F3BD8)),
      (Icons.short_text_rounded, context.tr('خلاصه', 'Summary'), const Color(0xFF2271C3)),
      (Icons.translate_rounded, context.tr('ترجمه', 'Translate'), const Color(0xFF0F7A5C)),
      (Icons.request_quote_outlined, context.tr('فاکتور', 'Invoice'), const Color(0xFF7A4800)),
      (Icons.link_rounded, context.tr('لینک پرداخت', 'Pay link'), const Color(0xFF177A44)),
      (Icons.event_repeat_rounded, context.tr('پیگیری', 'Follow-up'), const Color(0xFFC1356B)),
      (Icons.inventory_2_outlined, context.tr('محصول', 'Product'), const Color(0xFF3A3A44)),
      (Icons.sell_outlined, context.tr('برچسب', 'Tag'), const Color(0xFF4A2FB0)),
    ];
    final title = context.tr('هوش مصنوعی برای این گفتگو', 'AI for this conversation');
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      barrierColor: const Color(0x5717171C),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 5,
                  decoration: BoxDecoration(color: const Color(0xFFDCDCE3), borderRadius: BorderRadius.circular(3)),
                ),
              ),
              const SizedBox(height: 14),
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.82,
                children: [
                  for (var i = 0; i < actions.length; i++)
                    Appear(
                      delay: Duration(milliseconds: 120 + i * 35),
                      offset: 12,
                      child: Tap(
                        onTap: () => Navigator.of(ctx).pop(),
                        child: Container(
                          decoration: BoxDecoration(
                              color: const Color(0xFFF6F6F9), borderRadius: BorderRadius.circular(16)),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFE8E8EE)),
                                ),
                                child: Icon(actions[i].$1, size: 20, color: actions[i].$3),
                              ),
                              const SizedBox(height: 6),
                              Text(actions[i].$2,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: C.text2)),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final chat = widget.chat;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _header(fa, chat),
            AnimatedSize(
              duration: const Duration(milliseconds: 320),
              curve: kEase,
              alignment: Alignment.topCenter,
              child: _showCustomer ? _customerStrip() : const SizedBox(width: double.infinity),
            ),
            Container(height: 1, color: C.line),
            Expanded(child: _messages(fa)),
            _suggestCard(),
            _composer(),
          ],
        ),
      ),
    );
  }

  Widget _header(bool fa, Chat chat) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(6, 8, 6, 10),
      child: Row(
        children: [
          Tap(
            onTap: () => Navigator.of(context).maybePop(),
            label: context.tr('بازگشت', 'Back'),
            child: const SizedBox(width: 44, height: 44, child: Center(child: BackChevron())),
          ),
          Avatar(chat: chat, size: 42),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(fa ? chat.nameFa : chat.nameEn,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.3)),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Text(
                    '${fa ? chat.channel.nameFa : chat.channel.nameEn} · ${_typing ? context.tr('در حال نوشتن…', 'typing…') : context.tr('آنلاین', 'online')}',
                    key: ValueKey(_typing),
                    style: TextStyle(fontSize: 12, color: _typing ? C.accent : C.sub2),
                  ),
                ),
              ],
            ),
          ),
          Tap(
            onTap: () => setState(() => _showCustomer = !_showCustomer),
            label: context.tr('مشتری', 'Customer'),
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(_showCustomer ? Icons.person_rounded : Icons.person_outline_rounded,
                  size: 23, color: const Color(0xFF4A4A55)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _customerStrip() {
    Widget cell(String k, String v, {Color? color, double size = 15}) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(k, style: const TextStyle(fontSize: 11, color: C.sub)),
              Text(v,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: color ?? C.ink)),
            ],
          ),
        );
    return Container(
      color: const Color(0xFFFAFAFC),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(children: [
        cell(context.tr('سفارش', 'Orders'), context.tr('۸', '8')),
        cell(context.tr('مجموع خرید', 'Total spent'), context.tr('۱۲٫۸ میلیون ت', '12.8M T')),
        cell(context.tr('برچسب', 'Tags'), context.tr('مشتری وفادار', 'Loyal'), color: C.accent, size: 13),
      ]),
    );
  }

  Widget _messages(bool fa) {
    final items = <Widget>[
      Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(10)),
          child: Text(context.tr('امروز', 'Today'), style: const TextStyle(fontSize: 12, color: C.sub2)),
        ),
      ),
      Appear(
        key: const ValueKey('m1'),
        delay: const Duration(milliseconds: 260),
        child: _InBubble(text: context.tr('سلام، این کتونی سایز ۴۲ مشکی موجوده؟', 'Hi, is this sneaker available in size 42, black?')),
      ),
      Appear(
        key: const ValueKey('m2'),
        delay: const Duration(milliseconds: 350),
        child: _BotBubble(
            text: context.tr('سلام! بله، سایز ۴۲ مشکی موجوده. قیمتش ۲,۹۵۰,۰۰۰ تومانه.',
                'Hi! Yes, size 42 in black is in stock. It is 2,950,000 Toman.')),
      ),
      Appear(
        key: const ValueKey('m3'),
        delay: const Duration(milliseconds: 440),
        child: _VoiceBubble(
            transcript: context.tr('ارسال به شیراز چند روز طول می‌کشه؟ هزینه‌ش با کیه؟',
                'How long does shipping to Shiraz take, and who pays for it?')),
      ),
      Appear(key: const ValueKey('m4'), delay: const Duration(milliseconds: 530), child: const _Handoff()),
      if (_sent) Appear(key: const ValueKey('me'), child: _MeBubble(text: _suggestion(context))),
      if (_typing)
        Appear(
          key: const ValueKey('typing'),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              decoration: const BoxDecoration(color: C.field, borderRadius: _inRadius),
              child: const TypingDots(),
            ),
          ),
        ),
      if (_receipt)
        Appear(
          key: const ValueKey('receipt'),
          child: _ReceiptCard(
            paid: _paid,
            onPaid: () {
              HapticFeedback.mediumImpact();
              setState(() => _paid = true);
            },
          ),
        ),
    ];
    return ListView.separated(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) => items[i],
    );
  }

  Widget _suggestCard() {
    final card = Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: C.pulseBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: C.pulseTrack),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Icon(Icons.auto_awesome_rounded, size: 15, color: C.accent),
            const SizedBox(width: 6),
            Text(context.tr('پیشنهاد AI', 'AI suggestion'),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.accent)),
            const Spacer(),
            CupertinoSlidingSegmentedControl<String>(
              groupValue: _tone,
              backgroundColor: C.segBg,
              thumbColor: Colors.white,
              padding: const EdgeInsets.all(2),
              onValueChanged: (v) {
                if (v != null) {
                  HapticFeedback.selectionClick();
                  setState(() => _tone = v);
                }
              },
              children: {
                'friendly': _seg(context.tr('صمیمی', 'Friendly'), _tone == 'friendly'),
                'formal': _seg(context.tr('رسمی', 'Formal'), _tone == 'formal'),
              },
            ),
          ]),
          const SizedBox(height: 10),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            switchInCurve: kEase,
            layoutBuilder: (current, previous) => Stack(
              alignment: AlignmentDirectional.topStart,
              children: [...previous, if (current != null) current],
            ),
            child: Text(
              _suggestion(context),
              key: ValueKey(_tone),
              style: const TextStyle(fontSize: 14, color: C.botInk, height: 1.6),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: Tap(
                onTap: _send,
                haptic: false,
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(12)),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.send_rounded, size: 17, color: Colors.white),
                    const SizedBox(width: 6),
                    Text(context.tr('ارسال', 'Send'),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
                  ]),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Tap(
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFDCD8F5)),
                ),
                child: Text(context.tr('ویرایش', 'Edit'),
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF3A3550))),
              ),
            ),
          ]),
        ],
      ),
    );

    return AnimatedSize(
      duration: const Duration(milliseconds: 320),
      curve: kEase,
      alignment: Alignment.bottomCenter,
      child: _sent
          ? const SizedBox(width: double.infinity)
          : Appear(
              delay: const Duration(milliseconds: 700),
              offset: 16,
              duration: const Duration(milliseconds: 480),
              child: AnimatedOpacity(
                opacity: _sending ? 0 : 1,
                duration: const Duration(milliseconds: 220),
                child: AnimatedSlide(
                  offset: _sending ? const Offset(0, 0.12) : Offset.zero,
                  duration: const Duration(milliseconds: 230),
                  curve: Curves.easeIn,
                  child: card,
                ),
              ),
            ),
    );
  }

  Widget _seg(String label, bool on) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(label,
            style: TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: on ? C.accent : const Color(0xFF5C5880))),
      );

  Widget _composer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
      child: Row(children: [
        Tap(
          onTap: _openSheet,
          label: 'AI',
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(22)),
            child: const Row(children: [
              Icon(Icons.auto_awesome_rounded, size: 18, color: C.accent),
              SizedBox(width: 5),
              Text('AI', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: C.accent)),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: AlignmentDirectional.centerStart,
            decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(22)),
            child: TextField(
              style: const TextStyle(fontSize: 14, color: C.ink),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: context.tr('پیام…', 'Message…'),
                hintStyle: const TextStyle(color: C.sub, fontSize: 14),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Tap(
          label: context.tr('پیام صوتی', 'Voice message'),
          child: Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(color: C.ink, shape: BoxShape.circle),
            child: const Icon(Icons.mic_none_rounded, color: Colors.white, size: 21),
          ),
        ),
      ]),
    );
  }
}

const BorderRadiusDirectional _inRadius = BorderRadiusDirectional.only(
  topStart: Radius.circular(18),
  topEnd: Radius.circular(18),
  bottomEnd: Radius.circular(18),
  bottomStart: Radius.circular(6),
);

const BorderRadiusDirectional _outRadius = BorderRadiusDirectional.only(
  topStart: Radius.circular(18),
  topEnd: Radius.circular(18),
  bottomStart: Radius.circular(18),
  bottomEnd: Radius.circular(6),
);

class _InBubble extends StatelessWidget {
  const _InBubble({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.76),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            decoration: const BoxDecoration(color: C.field, borderRadius: _inRadius),
            child: Text(text, style: const TextStyle(fontSize: 14.5, height: 1.55)),
          ),
        ),
      );
}

class _BotBubble extends StatelessWidget {
  const _BotBubble({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.smart_toy_outlined, size: 13, color: C.accent),
                const SizedBox(width: 4),
                Text(context.tr('پاسخ ربات', 'Assistant'),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: C.accent)),
              ]),
              const SizedBox(height: 3),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                decoration: const BoxDecoration(color: C.accentSoft, borderRadius: _outRadius),
                child: Text(text, style: const TextStyle(fontSize: 14.5, height: 1.55, color: C.botInk)),
              ),
            ],
          ),
        ),
      );
}

class _MeBubble extends StatelessWidget {
  const _MeBubble({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                decoration: const BoxDecoration(color: C.accent, borderRadius: _outRadius),
                child: Text(text, style: const TextStyle(fontSize: 14.5, height: 1.55, color: Colors.white)),
              ),
              const SizedBox(height: 2),
              Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.done_all_rounded, size: 15, color: C.accent),
                const SizedBox(width: 3),
                Text(context.tr('دیده شد', 'Seen'), style: const TextStyle(fontSize: 11, color: C.sub)),
              ]),
            ],
          ),
        ),
      );
}

class _VoiceBubble extends StatelessWidget {
  const _VoiceBubble({required this.transcript});
  final String transcript;

  static const List<double> _heights = [8, 14, 20, 12, 18, 22, 10, 16, 20, 9, 14, 22, 18, 11, 7, 15, 19, 12, 8, 6];

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          width: 260,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: const BoxDecoration(color: C.field, borderRadius: _inRadius),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: const BoxDecoration(color: C.ink, shape: BoxShape.circle),
                  child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: SizedBox(
                      height: 22,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (var i = 0; i < _heights.length; i++)
                            Container(
                              width: 3,
                              height: _heights[i],
                              decoration: BoxDecoration(
                                color: i < 7 ? C.ink : const Color(0xFFB9B9C4),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(context.tr('۰:۲۴', '0:24'), style: const TextStyle(fontSize: 11, color: C.sub)),
              ]),
              const SizedBox(height: 8),
              Container(height: 1, color: const Color(0xFFD9D9E0)),
              const SizedBox(height: 7),
              Text.rich(TextSpan(children: [
                TextSpan(
                    text: '${context.tr('متن:', 'Text:')} ',
                    style: const TextStyle(color: C.accent, fontWeight: FontWeight.w700)),
                TextSpan(text: transcript),
              ]), style: const TextStyle(fontSize: 13, color: C.text2, height: 1.55)),
            ],
          ),
        ),
      );
}

class _Handoff extends StatelessWidget {
  const _Handoff();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          const Expanded(child: Divider(color: C.amberLine, height: 1)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(color: C.amberBg, borderRadius: BorderRadius.circular(10)),
            child: Text(context.tr('ربات مطمئن نبود — گفتگو به تو سپرده شد', 'Assistant unsure — handed to you'),
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: C.amberText)),
          ),
          const SizedBox(width: 8),
          const Expanded(child: Divider(color: C.amberLine, height: 1)),
        ]),
      );
}

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({required this.paid, required this.onPaid});

  final bool paid;
  final VoidCallback onPaid;

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          width: 260,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: _inRadius,
            border: Border.all(color: const Color(0xFFE6E6EC)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 92,
                color: const Color(0xFFEEF0F4),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(Icons.receipt_long_outlined, size: 28, color: C.sub),
                  const SizedBox(height: 4),
                  Text(context.tr('عکس رسید', 'Receipt photo'), style: const TextStyle(fontSize: 11, color: C.sub)),
                ]),
              ),
              const GrowBar(color: C.accent, height: 3, delay: 200),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      const Icon(Icons.auto_awesome_rounded, size: 14, color: C.accent),
                      const SizedBox(width: 6),
                      Text(context.tr('رسید کارت‌به‌کارت شناسایی شد', 'Card transfer receipt detected'),
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.accent)),
                    ]),
                    const SizedBox(height: 6),
                    Text(context.tr('۲,۹۵۰,۰۰۰ تومان', '2,950,000 Toman'),
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 380),
                      switchInCurve: Curves.easeOutBack,
                      transitionBuilder: (child, a) =>
                          ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: child)),
                      child: paid
                          ? Container(
                              key: const ValueKey('paid'),
                              height: 42,
                              decoration: BoxDecoration(color: C.greenBg, borderRadius: BorderRadius.circular(12)),
                              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                const Icon(Icons.check_rounded, size: 18, color: C.greenInk),
                                const SizedBox(width: 6),
                                Text(context.tr('پرداخت ثبت شد', 'Payment recorded'),
                                    style: const TextStyle(
                                        fontSize: 13, fontWeight: FontWeight.w700, color: C.greenInk)),
                              ]),
                            )
                          : Tap(
                              key: const ValueKey('pay'),
                              onTap: onPaid,
                              haptic: false,
                              child: Container(
                                height: 42,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(12)),
                                child: Text(context.tr('ثبت پرداخت برای سفارش', 'Mark order as paid'),
                                    style: const TextStyle(
                                        fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/fake_ai.dart';
import '../app_state.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'customer_detail_screen.dart';
import 'orders_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.conversationId});

  final String conversationId;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _scroll = ScrollController();
  final _input = TextEditingController();
  final _initialIds = <String>{};
  bool _formal = false;
  bool _showCustomer = true;
  bool _collapsing = false;
  String? _handledFor; // customer message id whose suggestion was used / dismissed
  int _lastLen = 0;
  bool _lastTyping = false;

  @override
  void initState() {
    super.initState();
    final c = AppScope.read(context).conversation(widget.conversationId);
    if (c != null) {
      _initialIds.addAll(c.messages.map((m) => m.id));
      _lastLen = c.messages.length;
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _input.dispose();
    super.dispose();
  }

  void _scrollDown({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final target = _scroll.position.maxScrollExtent;
      if (animate) {
        _scroll.animateTo(target, duration: const Duration(milliseconds: 420), curve: kEase);
      } else {
        _scroll.jumpTo(target);
      }
    });
  }

  String _suggestionFa(Conversation c, Customer cust, Message last) => FakeAI.suggest(
      customerText: last.text, firstName: cust.first(true), products: context.store.products, fa: true, formal: _formal);
  String _suggestionEn(Conversation c, Customer cust, Message last) => FakeAI.suggest(
      customerText: last.textEn ?? last.text, firstName: cust.first(false), products: context.store.products, fa: false, formal: _formal);

  void _sendSuggestion(Conversation c, Customer cust, Message last) {
    if (_collapsing) return;
    HapticFeedback.lightImpact();
    setState(() => _collapsing = true);
    Future<void>.delayed(const Duration(milliseconds: 230), () {
      if (!mounted) return;
      context.store.send(c, _suggestionFa(c, cust, last), textEn: _suggestionEn(c, cust, last));
      setState(() {
        _collapsing = false;
        _handledFor = last.id;
      });
    });
  }

  void _sendTyped(Conversation c) {
    final t = _input.text.trim();
    if (t.isEmpty) return;
    HapticFeedback.lightImpact();
    context.store.send(c, t);
    _input.clear();
    setState(() => _handledFor = c.lastFromCustomer?.id);
  }

  Future<void> _createOrderThen(Conversation c, MsgKind kind) async {
    final store = context.store;
    final order = await showCreateOrderSheet(context, c.customerId);
    if (order == null || !mounted) return;
    final no = num2(order.number, true);
    if (kind == MsgKind.invoice) {
      store.send(c, 'فاکتور سفارش #$no', textEn: 'Invoice for order #${order.number}', kind: MsgKind.invoice, amount: order.total, orderId: order.id);
    } else {
      store.send(c, 'لینک پرداخت سفارش #$no', textEn: 'Payment link for order #${order.number}', kind: MsgKind.payLink, amount: order.total, orderId: order.id);
    }
  }

  void _openSheet(Conversation c, Customer cust) {
    final fa = context.isFa;
    final last = c.lastFromCustomer;
    final actions = <(IconData, String, Color, VoidCallback)>[
      (Icons.reply_rounded, context.tr('پاسخ', 'Reply'), const Color(0xFF4F3BD8), () {
        if (last == null) return toast(context, context.tr('پیامی برای پاسخ نیست', 'Nothing to reply to'));
        _input.text = fa ? _suggestionFa(c, cust, last) : _suggestionEn(c, cust, last);
        setState(() {});
      }),
      (Icons.short_text_rounded, context.tr('خلاصه', 'Summary'), const Color(0xFF2271C3), () {
        _info(context.tr('خلاصه‌ی گفتگو', 'Conversation summary'), FakeAI.summarize(c, cust.show(fa), fa));
      }),
      (Icons.translate_rounded, context.tr('ترجمه', 'Translate'), const Color(0xFF0F7A5C), () {
        if (last == null) return;
        _info(context.tr('ترجمه‌ی آخرین پیام', 'Last message translated'), fa ? (last.textEn ?? last.text) : last.text);
      }),
      (Icons.request_quote_outlined, context.tr('فاکتور', 'Invoice'), const Color(0xFF7A4800), () => _createOrderThen(c, MsgKind.invoice)),
      (Icons.link_rounded, context.tr('لینک پرداخت', 'Pay link'), const Color(0xFF177A44), () => _createOrderThen(c, MsgKind.payLink)),
      (Icons.event_repeat_rounded, context.tr('پیگیری', 'Follow-up'), const Color(0xFFC1356B), () {
        final t = DateTime.now().add(const Duration(days: 1));
        context.store.setFollowUp(c, DateTime(t.year, t.month, t.day, 10));
        toast(context, context.tr('یادآوری پیگیری برای فردا ساعت ۱۰ ثبت شد', 'Follow-up set for tomorrow at 10:00'));
      }),
      (Icons.inventory_2_outlined, context.tr('محصول', 'Product'), const Color(0xFF3A3A44), () => _pickProduct(c)),
      (Icons.sell_outlined, context.tr('برچسب', 'Tag'), const Color(0xFF4A2FB0), () {
        Navigator.of(context).push(CupertinoPageRoute(builder: (_) => CustomerDetailScreen(customerId: cust.id)));
      }),
    ];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      barrierColor: const Color(0x5717171C),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(
              child: Container(width: 40, height: 5, decoration: BoxDecoration(color: const Color(0xFFDCDCE3), borderRadius: BorderRadius.circular(3))),
            ),
            const SizedBox(height: 14),
            Text(context.tr('هوش مصنوعی برای این گفتگو', 'AI for this conversation'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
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
                      onTap: () {
                        Navigator.of(ctx).pop();
                        actions[i].$4();
                      },
                      child: Container(
                        decoration: BoxDecoration(color: const Color(0xFFF6F6F9), borderRadius: BorderRadius.circular(16)),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                                color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE8E8EE))),
                            child: Icon(actions[i].$1, size: 20, color: actions[i].$3),
                          ),
                          const SizedBox(height: 6),
                          Text(actions[i].$2,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: C.text2)),
                        ]),
                      ),
                    ),
                  ),
              ],
            ),
          ]),
        ),
      ),
    );
  }

  void _info(String title, String body) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.auto_awesome_rounded, size: 18, color: C.accent),
              const SizedBox(width: 8),
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ]),
            const SizedBox(height: 12),
            Text(body, style: const TextStyle(fontSize: 14.5, height: 1.75, color: C.text2)),
          ]),
        ),
      ),
    );
  }

  void _pickProduct(Conversation c) {
    final store = context.store;
    final fa = store.isFa;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(context.tr('معرفی محصول', 'Share a product'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            for (final p in store.products)
              Tap(
                scale: 0.98,
                onTap: () {
                  Navigator.of(ctx).pop();
                  final inStockFa = p.stock > 0 ? 'موجود ✅' : 'ناموجود';
                  final inStockEn = p.stock > 0 ? 'in stock ✅' : 'out of stock';
                  store.send(c, '${p.name} — ${money(p.price, true)}ومان — $inStockFa',
                      textEn: '${p.nameEn} — ${money(p.price, false, unit: false)} Toman — $inStockEn');
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                  child: Row(children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(color: const Color(0xFFF2F2F5), borderRadius: BorderRadius.circular(12)),
                      child: const Icon(Icons.inventory_2_outlined, color: C.sub, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.show(fa), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                        Text(money(p.price, fa), style: const TextStyle(fontSize: 12.5, color: C.sub)),
                      ]),
                    ),
                    p.stock > 0
                        ? Pill(text: '${context.tr('موجودی', 'Stock')} ${num2(p.stock, fa)}', bg: C.greenBg, ink: C.greenInk)
                        : Pill(text: context.tr('ناموجود', 'Sold out'), bg: const Color(0xFFF1F1F4), ink: C.sub2),
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final c = store.conversation(widget.conversationId);
    if (c == null) return const Scaffold(body: SizedBox());
    final cust = store.customer(c.customerId);

    // New message or typing indicator → keep the view pinned to the bottom.
    if (c.messages.length != _lastLen || c.typing != _lastTyping) {
      final first = _lastLen == 0;
      _lastLen = c.messages.length;
      _lastTyping = c.typing;
      _scrollDown(animate: !first);
      if (c.unread > 0) WidgetsBinding.instance.addPostFrameCallback((_) => store.markRead(c));
    }

    final last = c.lastFromCustomer;
    final sg = (last != null && c.awaitingReply && last.kind != MsgKind.receipt && _handledFor != last.id) ? last : null;

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          _header(c, cust, fa),
          AnimatedSize(
            duration: const Duration(milliseconds: 320),
            curve: kEase,
            alignment: Alignment.topCenter,
            child: _showCustomer ? _customerStrip(cust, fa) : const SizedBox(width: double.infinity),
          ),
          if (c.followUp != null) _followUpBar(c, fa),
          Container(height: 1, color: C.line),
          Expanded(child: _messages(c, fa)),
          if (_input.text.startsWith('/')) _quickReplies(),
          AnimatedSize(
            duration: const Duration(milliseconds: 320),
            curve: kEase,
            alignment: Alignment.bottomCenter,
            child: sg != null
                ? Appear(
                    key: ValueKey('sg-${sg.id}'),
                    delay: const Duration(milliseconds: 500),
                    offset: 16,
                    child: AnimatedOpacity(
                      opacity: _collapsing ? 0 : 1,
                      duration: const Duration(milliseconds: 220),
                      child: AnimatedSlide(
                        offset: _collapsing ? const Offset(0, 0.12) : Offset.zero,
                        duration: const Duration(milliseconds: 230),
                        child: _suggestCard(c, cust, sg, fa),
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          _composer(c, cust),
        ]),
      ),
    );
  }

  Widget _header(Conversation c, Customer cust, bool fa) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(6, 8, 6, 10),
      child: Row(children: [
        Tap(
          onTap: () => Navigator.of(context).maybePop(),
          label: context.tr('بازگشت', 'Back'),
          child: const SizedBox(width: 44, height: 44, child: Center(child: BackChevron())),
        ),
        Expanded(
          child: Tap(
            scale: 0.98,
            onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => CustomerDetailScreen(customerId: cust.id))),
            child: Row(children: [
              Avatar(customer: cust, channel: c.channel, size: 42),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(cust.show(fa), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.3)),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: Text(
                      '${fa ? c.channel.nameFa : c.channel.nameEn} · ${c.typing ? context.tr('در حال نوشتن…', 'typing…') : context.tr('آنلاین', 'online')}',
                      key: ValueKey(c.typing),
                      style: TextStyle(fontSize: 12, color: c.typing ? C.accent : C.sub2),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        ),
        Tap(
          onTap: () => setState(() => _showCustomer = !_showCustomer),
          label: context.tr('مشتری', 'Customer'),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(_showCustomer ? Icons.person_rounded : Icons.person_outline_rounded, size: 23, color: const Color(0xFF4A4A55)),
          ),
        ),
      ]),
    );
  }

  Widget _customerStrip(Customer cust, bool fa) {
    final store = context.store;
    Widget cell(String k, String v, {Color? color, double size = 15, int flex = 1}) => Expanded(
          flex: flex,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(k, style: const TextStyle(fontSize: 11, color: C.sub)),
            Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: color ?? C.ink)),
          ]),
        );
    final tags = cust.tags.map((t) => tagLabel(t, fa)).join(' · ');
    return Container(
      color: const Color(0xFFFAFAFC),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(children: [
        cell(context.tr('سفارش', 'Orders'), num2(store.ordersOf(cust.id).length, fa)),
        cell(context.tr('مجموع خرید', 'Total spent'), money(store.totalSpent(cust.id), fa), flex: 2),
        cell(context.tr('برچسب', 'Tags'), tags.isEmpty ? '—' : tags, color: C.accent, size: 12.5, flex: 2),
      ]),
    );
  }

  Widget _followUpBar(Conversation c, bool fa) {
    final f = c.followUp!;
    final when = '${fa ? faDigits('${f.month}/${f.day}') : '${f.month}/${f.day}'} · ${hhmm(f.hour * 60 + f.minute, fa)}';
    return Container(
      color: const Color(0xFFFFF7E6),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6),
      child: Row(children: [
        const Icon(Icons.event_repeat_rounded, size: 16, color: C.amberText),
        const SizedBox(width: 8),
        Expanded(
          child: Text('${context.tr('پیگیری', 'Follow-up')}: $when',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: C.amberText)),
        ),
        Tap(
          onTap: () => context.store.setFollowUp(c, null),
          label: context.tr('حذف یادآوری', 'Remove follow-up'),
          child: const SizedBox(width: 36, height: 30, child: Icon(Icons.close_rounded, size: 18, color: C.amberText)),
        ),
      ]),
    );
  }

  Widget _messages(Conversation c, bool fa) {
    final items = <Widget>[
      Center(
        child: Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(10)),
          child: Text(context.tr('امروز', 'Today'), style: const TextStyle(fontSize: 12, color: C.sub2)),
        ),
      ),
    ];
    var initialIndex = 0;
    for (final m in c.messages) {
      final isInitial = _initialIds.contains(m.id);
      final delay = isInitial ? Duration(milliseconds: (200 + 70 * initialIndex++).clamp(0, 900).toInt()) : Duration.zero;
      items.add(Appear(key: ValueKey(m.id), delay: delay, child: _bubble(c, m, fa)));
    }
    if (c.typing) {
      items.add(Appear(
        key: const ValueKey('typing'),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: const BoxDecoration(color: C.field, borderRadius: _inRadius),
            child: const TypingDots(),
          ),
        ),
      ));
    }
    return ListView.separated(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) => items[i],
    );
  }

  Widget _bubble(Conversation c, Message m, bool fa) {
    final w = MediaQuery.sizeOf(context).width;
    switch (m.kind) {
      case MsgKind.handoff:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            const Expanded(child: Divider(color: C.amberLine, height: 1)),
            const SizedBox(width: 8),
            Flexible(
              flex: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(color: C.amberBg, borderRadius: BorderRadius.circular(10)),
                child: Text(m.show(fa), textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: C.amberText)),
              ),
            ),
            const SizedBox(width: 8),
            const Expanded(child: Divider(color: C.amberLine, height: 1)),
          ]),
        );
      case MsgKind.voice:
        return _VoiceBubble(transcript: m.show(fa));
      case MsgKind.receipt:
        return _ReceiptCard(
          amount: m.amount ?? 0,
          paid: m.paid,
          onPaid: () {
            HapticFeedback.mediumImpact();
            context.store.markReceiptPaid(c, m);
          },
        );
      case MsgKind.invoice:
      case MsgKind.payLink:
        final isInvoice = m.kind == MsgKind.invoice;
        final mine = m.sender == Sender.me || m.sender == Sender.bot;
        return Align(
          alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
          child: Container(
            width: 250,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: C.accentSoft, borderRadius: _outRadius, border: Border.all(color: C.pulseTrack)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(isInvoice ? Icons.request_quote_outlined : Icons.link_rounded, size: 18, color: C.accent),
                const SizedBox(width: 6),
                Expanded(child: Text(m.show(fa), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.botInk))),
              ]),
              const SizedBox(height: 6),
              Text(money(m.amount ?? 0, fa), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: C.botInk)),
              if (!isInvoice) ...[
                const SizedBox(height: 6),
                Text('pay.inzo.ir/${m.id.substring(m.id.length - 6)}',
                    textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12, color: C.accent, decoration: TextDecoration.underline)),
              ],
            ]),
          ),
        );
      case MsgKind.text:
        if (m.sender == Sender.customer) {
          return Align(
            alignment: AlignmentDirectional.centerStart,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: w * 0.76),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                decoration: const BoxDecoration(color: C.field, borderRadius: _inRadius),
                child: Text(m.show(fa), style: const TextStyle(fontSize: 14.5, height: 1.55)),
              ),
            ),
          );
        }
        final bot = m.sender == Sender.bot;
        return Align(
          alignment: AlignmentDirectional.centerEnd,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: w * 0.78),
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (bot) ...[
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.smart_toy_outlined, size: 13, color: C.accent),
                  const SizedBox(width: 4),
                  Text(context.tr('پاسخ ربات', 'Assistant'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: C.accent)),
                ]),
                const SizedBox(height: 3),
              ],
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                decoration: BoxDecoration(color: bot ? C.accentSoft : C.accent, borderRadius: _outRadius),
                child: Text(m.show(fa), style: TextStyle(fontSize: 14.5, height: 1.55, color: bot ? C.botInk : Colors.white)),
              ),
              if (!bot) ...[
                const SizedBox(height: 2),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.done_all_rounded, size: 15, color: C.accent),
                  const SizedBox(width: 3),
                  Text(context.tr('دیده شد', 'Seen'), style: const TextStyle(fontSize: 11, color: C.sub)),
                ]),
              ],
            ]),
          ),
        );
    }
  }

  Widget _suggestCard(Conversation c, Customer cust, Message last, bool fa) {
    final text = fa ? _suggestionFa(c, cust, last) : _suggestionEn(c, cust, last);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: C.pulseBg, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.pulseTrack)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.auto_awesome_rounded, size: 15, color: C.accent),
          const SizedBox(width: 6),
          Text(context.tr('پیشنهاد AI', 'AI suggestion'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.accent)),
          const Spacer(),
          CupertinoSlidingSegmentedControl<bool>(
            groupValue: _formal,
            backgroundColor: C.segBg,
            thumbColor: Colors.white,
            padding: const EdgeInsets.all(2),
            onValueChanged: (v) {
              if (v != null) {
                HapticFeedback.selectionClick();
                setState(() => _formal = v);
              }
            },
            children: {
              false: _seg(context.tr('صمیمی', 'Friendly'), !_formal),
              true: _seg(context.tr('رسمی', 'Formal'), _formal),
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
          child: Text(text, key: ValueKey('$_formal${last.id}'), style: const TextStyle(fontSize: 14, color: C.botInk, height: 1.6)),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Tap(
              onTap: () => _sendSuggestion(c, cust, last),
              haptic: false,
              child: Container(
                height: 44,
                decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(12)),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(Icons.send_rounded, size: 17, color: Colors.white),
                  const SizedBox(width: 6),
                  Text(context.tr('ارسال', 'Send'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Tap(
            onTap: () {
              _input.text = text;
              setState(() => _handledFor = last.id);
            },
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFDCD8F5))),
              child: Text(context.tr('ویرایش', 'Edit'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF3A3550))),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _seg(String label, bool on) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(label,
            style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: on ? C.accent : const Color(0xFF5C5880))),
      );

  Widget _quickReplies() {
    final store = context.store;
    final q = _input.text.substring(1).trim();
    final list = store.quickReplies.where((r) => q.isEmpty || r.shortcut.contains(q)).toList();
    if (list.isEmpty) return const SizedBox();
    return Container(
      constraints: const BoxConstraints(maxHeight: 180),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.line)),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 4),
        children: [
          for (final r in list)
            Tap(
              scale: 0.98,
              onTap: () {
                _input.text = r.text;
                _input.selection = TextSelection.collapsed(offset: r.text.length);
                setState(() {});
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('/${r.shortcut}', style: const TextStyle(fontWeight: FontWeight.w800, color: C.accent, fontSize: 13.5)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(r.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: C.sub2))),
                ]),
              ),
            ),
        ],
      ),
    );
  }

  Widget _composer(Conversation c, Customer cust) {
    final hasText = _input.text.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Tap(
          onTap: () => _openSheet(c, cust),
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
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(22)),
            child: TextField(
              controller: _input,
              minLines: 1,
              maxLines: 5,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontSize: 14, color: C.ink, height: 1.45),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: context.tr('پیام… (برای پاسخ آماده / بزن)', 'Message… (type / for quick replies)'),
                hintStyle: const TextStyle(color: C.sub, fontSize: 13.5),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Tap(
          onTap: hasText ? () => _sendTyped(c) : () => toast(context, context.tr('ضبط صدا در نسخه‌ی بعدی', 'Voice recording comes in the next version')),
          label: hasText ? context.tr('ارسال', 'Send') : context.tr('پیام صوتی', 'Voice message'),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: hasText ? C.accent : C.ink, shape: BoxShape.circle),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
              child: Icon(hasText ? Icons.send_rounded : Icons.mic_none_rounded, key: ValueKey(hasText), color: Colors.white, size: 20),
            ),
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
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      for (var i = 0; i < _heights.length; i++)
                        Container(
                          width: 3,
                          height: _heights[i],
                          decoration: BoxDecoration(color: i < 7 ? C.ink : const Color(0xFFB9B9C4), borderRadius: BorderRadius.circular(2)),
                        ),
                    ]),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(context.tr('۰:۲۴', '0:24'), style: const TextStyle(fontSize: 11, color: C.sub)),
            ]),
            const SizedBox(height: 8),
            Container(height: 1, color: const Color(0xFFD9D9E0)),
            const SizedBox(height: 7),
            Text.rich(
              TextSpan(children: [
                TextSpan(text: '${context.tr('متن:', 'Text:')} ', style: const TextStyle(color: C.accent, fontWeight: FontWeight.w700)),
                TextSpan(text: transcript),
              ]),
              style: const TextStyle(fontSize: 13, color: C.text2, height: 1.55),
            ),
          ]),
        ),
      );
}

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({required this.amount, required this.paid, required this.onPaid});

  final int amount;
  final bool paid;
  final VoidCallback onPaid;

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        width: 260,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Colors.white, borderRadius: _inRadius, border: Border.all(color: const Color(0xFFE6E6EC))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.auto_awesome_rounded, size: 14, color: C.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(context.tr('رسید کارت‌به‌کارت شناسایی شد', 'Card transfer receipt detected'),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.accent)),
                ),
              ]),
              const SizedBox(height: 6),
              Text(money(amount, fa), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 380),
                switchInCurve: Curves.easeOutBack,
                transitionBuilder: (child, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: child)),
                child: paid
                    ? Container(
                        key: const ValueKey('paid'),
                        height: 42,
                        decoration: BoxDecoration(color: C.greenBg, borderRadius: BorderRadius.circular(12)),
                        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          const Icon(Icons.check_rounded, size: 18, color: C.greenInk),
                          const SizedBox(width: 6),
                          Text(context.tr('پرداخت ثبت شد', 'Payment recorded'),
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.greenInk)),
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
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
                        ),
                      ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

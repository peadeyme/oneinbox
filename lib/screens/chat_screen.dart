import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/fake_ai.dart';
import '../app_state.dart';
import '../chat_bubbles.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'customer_detail_screen.dart';
import 'orders_screen.dart';

const _reactions = ['❤️', '👍', '😂', '😮', '🙏', '🔥'];

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.conversationId});

  final String conversationId;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _scroll = ScrollController();
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _initialIds = <String>{};
  bool _formal = false;
  bool _showCustomer = true;
  bool _collapsing = false;
  String? _handledFor; // customer message whose suggestion was used or dismissed
  Message? _replyTo;
  Message? _editing;
  int _lastLen = 0;
  bool _lastTyping = false;
  final _keys = <String, GlobalKey>{};
  String? _liftedId; // message currently lifted into the long-press menu
  String? _highlightId; // message flashed after tapping a quote
  bool _showDown = false;
  int _newWhileUp = 0;

  GlobalKey _keyFor(String id) => _keys.putIfAbsent(id, () => GlobalKey());

  @override
  void initState() {
    super.initState();
    final c = AppScope.read(context).conversation(widget.conversationId);
    if (c != null) {
      _initialIds.addAll(c.messages.map((m) => m.id));
      _lastLen = c.messages.length;
      _scrollDown(animate: false);
    }
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      final far = _scroll.position.maxScrollExtent - _scroll.offset > 280;
      if (far != _showDown) {
        setState(() {
          _showDown = far;
          if (!far) _newWhileUp = 0;
        });
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _input.dispose();
    _focus.dispose();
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

  // ───────────── sending ─────────────

  String _suggestion(Customer cust, Message last, bool fa) => FakeAI.suggest(
        customerText: fa ? last.text : (last.textEn ?? last.text),
        firstName: cust.first(fa),
        fa: fa,
        formal: _formal,
      );

  void _sendSuggestion(Conversation c, Customer cust, Message last) {
    if (_collapsing) return;
    HapticFeedback.lightImpact();
    setState(() => _collapsing = true);
    Future<void>.delayed(const Duration(milliseconds: 230), () {
      if (!mounted) return;
      context.store.send(c, _suggestion(cust, last, true), textEn: _suggestion(cust, last, false), replyToId: _replyTo?.id);
      setState(() {
        _collapsing = false;
        _handledFor = last.id;
        _replyTo = null;
      });
    });
  }

  void _sendTyped(Conversation c) {
    final t = _input.text.trim();
    if (t.isEmpty) return;
    HapticFeedback.lightImpact();
    final store = context.store;
    if (_editing != null) {
      store.editMessage(c, _editing!, t);
    } else {
      store.send(c, t, replyToId: _replyTo?.id);
    }
    _input.clear();
    setState(() {
      _handledFor = c.lastFromCustomer?.id;
      _replyTo = null;
      _editing = null;
    });
  }

  /// Pick one of the customer's unpaid orders, or create a new one.
  Future<Order?> _pickOrder(Conversation c) async {
    final store = context.store;
    final pending = store.ordersOf(c.customerId).where((o) => o.status == OrderStatus.pending).toList();
    if (pending.isEmpty) return showCreateOrderSheet(context, c.customerId);
    final fa = store.isFa;
    final choice = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(context.tr('کدوم سفارش؟', 'Which order?'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            for (final o in pending)
              Tap(
                scale: 0.98,
                onTap: () => Navigator.of(ctx).pop(o),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                  child: Row(children: [
                    Text('#${num2(o.number, fa)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(o.items.map((i) => i.show(fa)).join('، '),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.sub, fontSize: 13)),
                    ),
                    Text(money(o.total, fa), style: const TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            const Divider(height: 16),
            Tap(
              scale: 0.98,
              onTap: () => Navigator.of(ctx).pop('new'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                child: Row(children: [
                  const Icon(Icons.add_rounded, color: C.accent),
                  const SizedBox(width: 8),
                  Text(context.tr('سفارش جدید', 'New order'), style: const TextStyle(color: C.accent, fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
    if (!mounted) return null;
    if (choice is Order) return choice;
    if (choice == 'new') return showCreateOrderSheet(context, c.customerId);
    return null;
  }

  Future<void> _sendInvoice(Conversation c) async {
    final store = context.store;
    final o = await showCreateOrderSheet(context, c.customerId);
    if (o == null || !mounted) return;
    store.send(c, store.invoiceText(o, true), textEn: store.invoiceText(o, false));
  }

  Future<void> _sendPaymentRequest(Conversation c) async {
    final store = context.store;
    final o = await _pickOrder(c);
    if (o == null || !mounted) return;
    store.send(c, store.paymentRequestText(o.total, true), textEn: store.paymentRequestText(o.total, false));
  }

  /// Long-press a customer photo → confirm it as a payment receipt.
  Future<void> _registerReceipt(Conversation c, Message photo) async {
    final store = context.store;
    final order = await _pickOrder(c);
    if (order == null || !mounted) return;
    final fa = store.isFa;
    final ctrl = TextEditingController(text: '${order.total}');
    final amount = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(context.tr('ثبت رسید پرداخت', 'Register payment receipt'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('${context.tr('سفارش', 'Order')} #${num2(order.number, fa)} · ${money(order.total, fa)}', style: const TextStyle(fontSize: 13, color: C.sub)),
          const SizedBox(height: 14),
          Text(context.tr('مبلغ واریزی (تومان)', 'Amount paid (Toman)'), style: const TextStyle(fontSize: 12.5, color: C.sub2)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(14)),
            child: TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              decoration: const InputDecoration(isCollapsed: true, border: InputBorder.none),
            ),
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: context.tr('ثبت پرداخت', 'Confirm payment'),
            icon: Icons.check_rounded,
            onTap: () {
              final v = int.tryParse(ctrl.text);
              if (v == null || v <= 0) return;
              Navigator.of(ctx).pop(v);
            },
          ),
        ]),
      ),
    );
    if (amount == null || !mounted) return;
    HapticFeedback.mediumImpact();
    store.registerReceipt(c, photo, amount, order);
    toast(context, context.tr('پرداخت ثبت شد و سفارش «پرداخت شده» شد', 'Payment recorded — order marked as paid'));
  }

  // ───────────── menus ─────────────

  void _messageMenu(Conversation c, Message m) {
    final store = context.store;
    final origin = rectOf(_keyFor(m.id));
    if (origin == null) return;
    final canEdit = c.channel.canEditOrDeleteMessages && m.mine && m.kind == MsgKind.text;
    setState(() => _liftedId = m.id);
    showAnchoredMenu(
      context,
      origin: origin,
      alignRight: m.mine,
      child: MessageBubble(conv: c, message: m, preview: true),
      reactions: _reactions,
      currentReaction: m.reaction,
      onReact: (e) {
        HapticFeedback.lightImpact();
        store.react(c, m, e);
      },
      actions: [
        MenuAction(
          icon: Icons.reply_rounded,
          label: context.tr('پاسخ', 'Reply'),
          onTap: () {
            setState(() {
              _replyTo = m;
              _editing = null;
            });
            _focus.requestFocus();
          },
        ),
        if (m.kind == MsgKind.text)
          MenuAction(
            icon: Icons.copy_rounded,
            label: context.tr('کپی', 'Copy'),
            onTap: () {
              Clipboard.setData(ClipboardData(text: m.show(store.isFa)));
              toast(context, context.tr('کپی شد', 'Copied'));
            },
          ),
        if (m.kind == MsgKind.photo && m.sender == Sender.customer && !m.paid)
          MenuAction(
            icon: Icons.receipt_long_outlined,
            label: context.tr('ثبت رسید پرداخت', 'Register as receipt'),
            onTap: () => _registerReceipt(c, m),
          ),
        if (canEdit)
          MenuAction(
            icon: Icons.edit_outlined,
            label: context.tr('ویرایش', 'Edit'),
            onTap: () {
              _input.text = m.show(store.isFa);
              setState(() {
                _editing = m;
                _replyTo = null;
              });
              _focus.requestFocus();
            },
          ),
        if (canEdit)
          MenuAction(
            icon: Icons.delete_outline_rounded,
            label: context.tr('حذف برای همه', 'Delete for everyone'),
            destructive: true,
            onTap: () => store.deleteMessage(c, m),
          ),
      ],
    ).then((_) {
      // Let the lifted copy fly back before showing the original again.
      Future<void>.delayed(const Duration(milliseconds: 360), () {
        if (mounted) setState(() => _liftedId = null);
      });
    });
  }

  /// Tap a quote → scroll to the original message and flash it.
  void _jumpTo(String id) {
    final ctx = _keys[id]?.currentContext;
    if (ctx == null) return;
    HapticFeedback.selectionClick();
    Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 450), curve: kEase, alignment: 0.4);
    setState(() => _highlightId = id);
    Future<void>.delayed(const Duration(milliseconds: 1500), () {
      if (mounted && _highlightId == id) setState(() => _highlightId = null);
    });
  }

  void _aiSheet(Conversation c, Customer cust) {
    final fa = context.isFa;
    final last = c.lastFromCustomer;
    final actions = <(IconData, String, Color, VoidCallback)>[
      (Icons.reply_rounded, context.tr('پیشنهاد پاسخ', 'Suggest reply'), const Color(0xFF4F3BD8), () {
        if (last == null || last.kind != MsgKind.text) {
          toast(context, context.tr('پیام متنی برای پاسخ نیست', 'No text message to reply to'));
          return;
        }
        _input.text = _suggestion(cust, last, fa);
        setState(() {});
        _focus.requestFocus();
      }),
      (Icons.short_text_rounded, context.tr('خلاصه', 'Summary'), const Color(0xFF2271C3),
          () => _info(context.tr('خلاصه‌ی گفتگو', 'Conversation summary'), FakeAI.summarize(c, cust.show(fa), fa))),
      (Icons.request_quote_outlined, context.tr('فاکتور', 'Invoice'), const Color(0xFF7A4800), () => _sendInvoice(c)),
      (Icons.credit_card_rounded, context.tr('درخواست پرداخت', 'Payment request'), const Color(0xFF177A44), () => _sendPaymentRequest(c)),
      (Icons.event_repeat_rounded, context.tr('پیگیری', 'Follow-up'), const Color(0xFFC1356B), () {
        final t = DateTime.now().add(const Duration(days: 1));
        context.store.setFollowUp(c, DateTime(t.year, t.month, t.day, 10));
        toast(context, context.tr('یادآوری پیگیری برای فردا ساعت ۱۰ ثبت شد', 'Follow-up set for tomorrow at 10:00'));
      }),
      (Icons.person_outline_rounded, context.tr('پروفایل', 'Profile'), const Color(0xFF4A2FB0),
          () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => CustomerDetailScreen(customerId: cust.id)))),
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
            Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: const Color(0xFFDCDCE3), borderRadius: BorderRadius.circular(3)))),
            const SizedBox(height: 14),
            Text(context.tr('ابزارهای این گفتگو', 'Tools for this chat'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.8,
              children: [
                for (var i = 0; i < actions.length; i++)
                  Appear(
                    delay: Duration(milliseconds: 100 + i * 35),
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
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE8E8EE))),
                            child: Icon(actions[i].$1, size: 20, color: actions[i].$3),
                          ),
                          const SizedBox(height: 6),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: Text(actions[i].$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: C.text2)),
                          ),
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
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 12),
            Text(body, style: const TextStyle(fontSize: 15, height: 1.7, color: C.text2)),
          ]),
        ),
      ),
    );
  }

  // ───────────── build ─────────────

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final c = store.conversation(widget.conversationId);
    if (c == null) return const Scaffold(body: SizedBox());
    final cust = store.customer(c.customerId);

    if (c.messages.length != _lastLen || c.typing != _lastTyping) {
      final grew = c.messages.length > _lastLen || (c.typing && !_lastTyping);
      _lastLen = c.messages.length;
      _lastTyping = c.typing;
      if (grew) {
        if (_showDown) {
          _newWhileUp++;
        } else {
          _scrollDown();
        }
      }
      if (c.unread > 0) WidgetsBinding.instance.addPostFrameCallback((_) => store.markRead(c));
    }

    final last = c.lastFromCustomer;
    final sg = (last != null && c.awaitingReply && last.kind == MsgKind.text && _handledFor != last.id && _editing == null) ? last : null;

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
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: kEase,
            child: (_replyTo != null || _editing != null) ? _contextBar(fa) : const SizedBox(width: double.infinity),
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
                  Text(cust.show(fa), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, height: 1.3)),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: Text(
                      c.typing ? context.tr('در حال نوشتن…', 'typing…') : (fa ? c.channel.nameFa : c.channel.nameEn),
                      key: ValueKey(c.typing),
                      style: TextStyle(fontSize: 12.5, color: c.typing ? C.accent : C.sub2),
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
            Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: color ?? C.ink)),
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
        Expanded(child: Text('${context.tr('پیگیری', 'Follow-up')}: $when', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: C.amberText))),
        Tap(
          onTap: () => context.store.setFollowUp(c, null),
          label: context.tr('حذف یادآوری', 'Remove follow-up'),
          child: const SizedBox(width: 36, height: 30, child: Icon(Icons.close_rounded, size: 18, color: C.amberText)),
        ),
      ]),
    );
  }

  String _dayLabel(DateTime d, bool fa) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return context.tr('امروز', 'Today');
    if (diff == 1) return context.tr('دیروز', 'Yesterday');
    final s = '${d.year}/${d.month}/${d.day}';
    return fa ? faDigits(s) : s;
  }

  Widget _messages(Conversation c, bool fa) {
    final items = <Widget>[];
    var initialIndex = 0;
    DateTime? lastDay;
    for (final m in c.messages) {
      final day = DateTime(m.at.year, m.at.month, m.at.day);
      if (lastDay == null || day != lastDay) {
        lastDay = day;
        items.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(12)),
              child: Text(_dayLabel(m.at, fa), style: const TextStyle(fontSize: 12.5, color: C.sub2, fontWeight: FontWeight.w500)),
            ),
          ),
        ));
      }
      final isInitial = _initialIds.contains(m.id);
      final delay = isInitial ? Duration(milliseconds: (120 + 40 * initialIndex++).clamp(0, 600).toInt()) : Duration.zero;
      Widget bubble = KeyedSubtree(
        key: _keyFor(m.id),
        child: MessageBubble(conv: c, message: m, highlight: _highlightId == m.id, onQuoteTap: _jumpTo),
      );
      if (m.kind != MsgKind.handoff) {
        bubble = GestureDetector(
          onLongPress: () => _messageMenu(c, m),
          onDoubleTap: () {
            HapticFeedback.lightImpact();
            context.store.react(c, m, '❤️');
          },
          child: SwipeToReply(
            onReply: () {
              setState(() {
                _replyTo = m;
                _editing = null;
              });
              _focus.requestFocus();
            },
            child: bubble,
          ),
        );
      }
      items.add(Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Opacity(
          opacity: _liftedId == m.id ? 0 : 1,
          child: Appear(key: ValueKey(m.id), delay: delay, child: bubble),
        ),
      ));
    }
    if (c.typing) {
      items.add(Appear(
        key: const ValueKey('typing'),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: const BoxDecoration(color: C.field, borderRadius: kInRadius),
            child: const TypingDots(),
          ),
        ),
      ));
    }
    return Stack(children: [
      ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(10, 6, 10, 10), children: items),
      Positioned(
        right: 12,
        bottom: 10,
        child: IgnorePointer(
          ignoring: !_showDown,
          child: AnimatedScale(
            scale: _showDown ? 1 : 0.5,
            duration: const Duration(milliseconds: 260),
            curve: kEase,
            child: AnimatedOpacity(
              opacity: _showDown ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: Tap(
                onTap: () {
                  setState(() => _newWhileUp = 0);
                  _scrollDown();
                },
                label: context.tr('برو پایین', 'Scroll to bottom'),
                child: Stack(clipBehavior: Clip.none, children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: Color(0x26000000), blurRadius: 12, offset: Offset(0, 4))],
                    ),
                    child: const Icon(Icons.keyboard_arrow_down_rounded, size: 26, color: C.sub2),
                  ),
                  if (_newWhileUp > 0)
                    Positioned(
                      top: -6,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(10)),
                          child: Text(num2(_newWhileUp, fa), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _suggestCard(Conversation c, Customer cust, Message last, bool fa) {
    final text = _suggestion(cust, last, fa);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: C.pulseBg, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.pulseTrack)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.auto_awesome_rounded, size: 15, color: C.accent),
          const SizedBox(width: 6),
          Text(context.tr('پیشنهاد پاسخ', 'Suggested reply'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.accent)),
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
          Tap(
            onTap: () => setState(() => _handledFor = last.id),
            label: context.tr('بستن', 'Dismiss'),
            child: const SizedBox(width: 32, height: 32, child: Icon(Icons.close_rounded, size: 18, color: C.sub)),
          ),
        ]),
        const SizedBox(height: 10),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: kEase,
          layoutBuilder: (current, previous) => Stack(alignment: AlignmentDirectional.topStart, children: [...previous, if (current != null) current]),
          child: Text(text, key: ValueKey('$_formal${last.id}'), style: const TextStyle(fontSize: 14.5, color: C.botInk, height: 1.55)),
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
                  Text(context.tr('ارسال', 'Send'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14.5)),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Tap(
            onTap: () {
              _input.text = text;
              setState(() => _handledFor = last.id);
              _focus.requestFocus();
            },
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFDCD8F5))),
              child: Text(context.tr('ویرایش', 'Edit'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: Color(0xFF3A3550))),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _seg(String label, bool on) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: on ? C.accent : const Color(0xFF5C5880))),
      );

  /// "Replying to…" / "Editing" bar above the composer.
  Widget _contextBar(bool fa) {
    final editing = _editing != null;
    final m = _editing ?? _replyTo!;
    final store = context.store;
    final c = store.conversation(widget.conversationId)!;
    final who = editing
        ? context.tr('ویرایش پیام', 'Edit message')
        : (m.sender == Sender.customer ? store.customer(c.customerId).first(fa) : context.tr('شما', 'You'));
    final text = m.kind == MsgKind.photo ? context.tr('📷 عکس', '📷 Photo') : m.show(fa).replaceAll('\n', ' ');
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 6, 4),
      child: Row(children: [
        Icon(editing ? Icons.edit_outlined : Icons.reply_rounded, size: 20, color: C.accent),
        const SizedBox(width: 10),
        Container(width: 2.5, height: 32, color: C.accent),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(who, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: C.accent)),
            Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: C.sub2)),
          ]),
        ),
        Tap(
          onTap: () {
            if (editing) _input.clear();
            setState(() {
              _replyTo = null;
              _editing = null;
            });
          },
          label: context.tr('لغو', 'Cancel'),
          child: const SizedBox(width: 40, height: 40, child: Icon(Icons.close_rounded, size: 20, color: C.sub)),
        ),
      ]),
    );
  }

  Widget _quickReplies() {
    final store = context.store;
    final q = _input.text.substring(1).trim();
    final list = store.quickReplies.where((r) => q.isEmpty || r.shortcut.contains(q)).toList();
    if (list.isEmpty) return const SizedBox();
    return Container(
      constraints: const BoxConstraints(maxHeight: 180),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.line)),
      child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 4), children: [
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
                Text('/${r.shortcut}', style: const TextStyle(fontWeight: FontWeight.w700, color: C.accent, fontSize: 13.5)),
                const SizedBox(width: 10),
                Expanded(child: Text(r.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: C.sub2))),
              ]),
            ),
          ),
      ]),
    );
  }

  /// AI on the left, voice/send on the right — in both languages.
  Widget _composer(Conversation c, Customer cust) {
    final hasText = _input.text.trim().isNotEmpty;
    final appDir = Directionality.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Tap(
            onTap: () => _aiSheet(c, cust),
            label: 'AI',
            child: Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(color: C.accentSoft, shape: BoxShape.circle),
              child: const Icon(Icons.auto_awesome_rounded, size: 20, color: C.accent),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Directionality(
              textDirection: appDir,
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(22)),
                child: TextField(
                  controller: _input,
                  focusNode: _focus,
                  minLines: 1,
                  maxLines: 5,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 15.5, color: C.ink, height: 1.4),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: context.tr('پیام', 'Message'),
                    hintStyle: const TextStyle(color: C.sub, fontSize: 15.5),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Tap(
            onTap: hasText ? () => _sendTyped(c) : () => toast(context, context.tr('ضبط صدا بعد از اتصال کانال واقعی فعال می‌شه', 'Voice recording works once a real channel is connected')),
            label: hasText ? context.tr('ارسال', 'Send') : context.tr('پیام صوتی', 'Voice message'),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: hasText ? C.accent : C.field, shape: BoxShape.circle),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
                child: Icon(
                  hasText ? (_editing != null ? Icons.check_rounded : Icons.arrow_upward_rounded) : Icons.mic_none_rounded,
                  key: ValueKey('$hasText${_editing != null}'),
                  color: hasText ? Colors.white : C.ink,
                  size: 22,
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}


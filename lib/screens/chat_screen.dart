import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/fake_ai.dart';
import '../app_state.dart';
import '../chat_bubbles.dart';
import '../media.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'customer_detail_screen.dart';
import 'orders_screen.dart';
import 'subscription_screen.dart';

const _reactions = ['❤️', '👍', '😂', '😮', '🙏', '🔥'];

class ChatScreen extends StatefulWidget {
  ChatScreen({super.key, required this.conversationId, this.embedded = false});

  final bool embedded;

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
  bool _suggestExpanded = false;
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
      // Real channels: pull the latest history from the platform.
      AppScope.read(context).hub.adapterFor(c.channel).loadHistory(c).then((_) {
        if (mounted) _scrollDown(animate: false);
      });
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
        _scroll.animateTo(target, duration: Duration(milliseconds: 420), curve: kEase);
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
    if (!context.store.spendAi()) {
      _noAi();
      return;
    }
    HapticFeedback.lightImpact();
    setState(() => _collapsing = true);
    Future<void>.delayed(Duration(milliseconds: 230), () {
      if (!mounted) return;
      context.store.send(c, _suggestion(cust, last, true), textEn: _suggestion(cust, last, false), replyToId: _replyTo?.id);
      setState(() {
        _collapsing = false;
        _suggestExpanded = false;
        _handledFor = last.id;
        _replyTo = null;
      });
    });
  }

  void _noAi() {
    toast(context, context.tr('سهمیه‌ی هوش مصنوعی تموم شده', 'AI quota used up'));
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => SubscriptionScreen()));
  }

  Future<void> _sendPhoto(Conversation c, {bool camera = false, String? path}) async {
    final p = path ?? await Media.pick(camera: camera);
    if (p == null || !mounted) return;
    HapticFeedback.lightImpact();
    context.store.sendPhoto(c, p, replyToId: _replyTo?.id);
    setState(() => _replyTo = null);
  }

  void _attachSheet(Conversation c) {
    final store = context.store;
    final items = <(IconData, String, Color, VoidCallback)>[
      (Icons.photo_library_rounded, context.tr('گالری', 'Gallery'), Color(0xFF2E8BEA), () => _sendPhoto(c)),
      (Icons.photo_camera_rounded, context.tr('دوربین', 'Camera'), Color(0xFF7A5AF8), () => _sendPhoto(c, camera: true)),
      (Icons.collections_bookmark_rounded, context.tr('کتابخانه', 'Library'), Color(0xFFE5732E), () => _libraryPicker(c)),
      (Icons.request_quote_rounded, context.tr('فاکتور', 'Invoice'), Color(0xFFB7791F), () => _sendInvoice(c)),
      (Icons.credit_card_rounded, context.tr('درخواست پرداخت', 'Payment'), Color(0xFF1F9D57), () => _sendPaymentRequest(c)),
    ];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      barrierColor: C.scrim,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 10, 12, 18),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3))),
            SizedBox(height: 16),
            if (store.mediaLibrary.isNotEmpty) ...[
              SizedBox(
                height: 86,
                child: ListView(scrollDirection: Axis.horizontal, padding: EdgeInsets.symmetric(horizontal: 4), children: [
                  for (final p in store.mediaLibrary.take(12))
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Tap(
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _sendPhoto(c, path: p);
                        },
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.file(File(Media.resolve(p)), width: 86, height: 86, fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(width: 86, height: 86, color: C.field)),
                        ),
                      ),
                    ),
                ]),
              ),
              SizedBox(height: 16),
            ],
            Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
              for (var i = 0; i < items.length; i++)
                Appear(
                  delay: Motion.d(60 + i * 40),
                  offset: 12,
                  child: Tap(
                    onTap: () {
                      Navigator.of(ctx).pop();
                      items[i].$4();
                    },
                    child: SizedBox(
                      width: 66,
                      child: Column(children: [
                        Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(color: items[i].$3, shape: BoxShape.circle),
                          child: Icon(items[i].$1, color: Colors.white, size: 25),
                        ),
                        SizedBox(height: 6),
                        Text(items[i].$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: C.text2)),
                      ]),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
  }

  void _libraryPicker(Conversation c) {
    final store = context.store;
    if (store.mediaLibrary.isEmpty) {
      toast(context, context.tr('کتابخانه خالیه؛ از تنظیمات عکس محصول‌هات رو اضافه کن', 'Library is empty — add product photos in Settings'));
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.all(12),
          child: GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: [
              for (final p in store.mediaLibrary)
                Tap(
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _sendPhoto(c, path: p);
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(File(Media.resolve(p)), fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: C.field)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _addWaitlist(Conversation c) async {
    final ctrl = TextEditingController();
    final item = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(context.tr('افزودن به لیست انتظار', 'Add to waitlist'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
          SizedBox(height: 4),
          Text(context.tr('وقتی موجود شد، از صفحه‌ی سفارش‌ها خبرش کن.', 'When it is back, notify them from the Orders tab.'), style: TextStyle(fontSize: 13, color: C.sub)),
          SizedBox(height: 14),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(14)),
            child: TextField(
              controller: ctrl,
              autofocus: true,
              onSubmitted: (v) => Navigator.of(ctx).pop(v),
              decoration: InputDecoration(
                  isCollapsed: true, border: InputBorder.none, hintText: context.tr('نام کالا، مثلاً «کیف چرم مشکی»', 'Item, e.g. "Black leather bag"'), hintStyle: TextStyle(color: C.sub)),
            ),
          ),
          SizedBox(height: 12),
          PrimaryButton(label: context.tr('افزودن', 'Add'), onTap: () => Navigator.of(ctx).pop(ctrl.text)),
        ]),
      ),
    );
    if (item == null || item.trim().isEmpty || !mounted) return;
    context.store.addToWaitlist(c, item);
    toast(context, context.tr('به لیست انتظار اضافه شد', 'Added to the waitlist'));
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
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 18, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(context.tr('کدوم سفارش؟', 'Which order?'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            SizedBox(height: 8),
            for (final o in pending)
              Tap(
                scale: 0.98,
                onTap: () => Navigator.of(ctx).pop(o),
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                  child: Row(children: [
                    Text('#${num2(o.number, fa)}', style: TextStyle(fontWeight: FontWeight.w700)),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(o.items.map((i) => i.show(fa)).join('، '),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: C.sub, fontSize: 13)),
                    ),
                    Text(money(o.total, fa), style: TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            Divider(height: 16),
            Tap(
              scale: 0.98,
              onTap: () => Navigator.of(ctx).pop('new'),
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                child: Row(children: [
                  Icon(Icons.add_rounded, color: C.accent),
                  SizedBox(width: 8),
                  Text(context.tr('سفارش جدید', 'New order'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w700)),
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
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(context.tr('ثبت رسید پرداخت', 'Register payment receipt'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          SizedBox(height: 4),
          Text('${context.tr('سفارش', 'Order')} #${num2(order.number, fa)} · ${money(order.total, fa)}', style: TextStyle(fontSize: 13, color: C.sub)),
          SizedBox(height: 14),
          Text(context.tr('مبلغ واریزی (تومان)', 'Amount paid (Toman)'), style: TextStyle(fontSize: 12.5, color: C.sub2)),
          SizedBox(height: 6),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(14)),
            child: TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              decoration: InputDecoration(isCollapsed: true, border: InputBorder.none),
            ),
          ),
          SizedBox(height: 14),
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
        if (m.kind == MsgKind.text && m.sender == Sender.customer)
          MenuAction(
            icon: Icons.home_rounded,
            label: context.tr('ذخیره به‌عنوان آدرس', 'Save as address'),
            onTap: () {
              store.saveAddressFrom(store.customer(c.customerId), m.show(true));
              toast(context, context.tr('آدرس تو پروفایل مشتری ذخیره شد', 'Address saved to the customer profile'));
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
      Future<void>.delayed(Duration(milliseconds: 360), () {
        if (mounted) setState(() => _liftedId = null);
      });
    });
  }

  /// Tap a quote → scroll to the original message and flash it.
  void _jumpTo(String id) {
    final ctx = _keys[id]?.currentContext;
    if (ctx == null) return;
    HapticFeedback.selectionClick();
    Scrollable.ensureVisible(ctx, duration: Duration(milliseconds: 450), curve: kEase, alignment: 0.4);
    setState(() => _highlightId = id);
    Future<void>.delayed(Duration(milliseconds: 1500), () {
      if (mounted && _highlightId == id) setState(() => _highlightId = null);
    });
  }

  void _aiSheet(Conversation c, Customer cust) {
    final fa = context.isFa;
    final last = c.lastFromCustomer;
    final actions = <(IconData, String, Color, VoidCallback)>[
      (Icons.reply_rounded, context.tr('پیشنهاد پاسخ', 'Suggest reply'), Color(0xFF4F3BD8), () {
        if (last == null || last.kind != MsgKind.text) {
          toast(context, context.tr('پیام متنی برای پاسخ نیست', 'No text message to reply to'));
          return;
        }
        if (!context.store.spendAi()) return _noAi();
        _input.text = _suggestion(cust, last, fa);
        setState(() {});
        _focus.requestFocus();
      }),
      (Icons.hourglass_top_rounded, context.tr('لیست انتظار', 'Waitlist'), Color(0xFF0F7A5C), () => _addWaitlist(c)),
      (Icons.short_text_rounded, context.tr('خلاصه', 'Summary'), C.tgBlue,
          () => _info(context.tr('خلاصه‌ی گفتگو', 'Conversation summary'), FakeAI.summarize(c, cust.show(fa), fa))),
      (Icons.request_quote_outlined, context.tr('فاکتور', 'Invoice'), Color(0xFF7A4800), () => _sendInvoice(c)),
      (Icons.credit_card_rounded, context.tr('درخواست پرداخت', 'Payment request'), Color(0xFF177A44), () => _sendPaymentRequest(c)),
      (Icons.event_repeat_rounded, context.tr('پیگیری', 'Follow-up'), Color(0xFFC1356B), () {
        final t = DateTime.now().add(Duration(days: 1));
        context.store.setFollowUp(c, DateTime(t.year, t.month, t.day, 10));
        toast(context, context.tr('یادآوری پیگیری برای فردا ساعت ۱۰ ثبت شد', 'Follow-up set for tomorrow at 10:00'));
      }),
      (Icons.person_outline_rounded, context.tr('پروفایل', 'Profile'), Color(0xFF4A2FB0),
          () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => CustomerDetailScreen(customerId: cust.id)))),
    ];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      barrierColor: C.scrim,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 10, 18, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3)))),
            SizedBox(height: 14),
            Text(context.tr('ابزارهای این گفتگو', 'Tools for this chat'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            SizedBox(height: 14),
            GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: NeverScrollableScrollPhysics(),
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
                        decoration: BoxDecoration(color: C.group, borderRadius: BorderRadius.circular(16)),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.line2)),
                            child: Icon(actions[i].$1, size: 20, color: actions[i].$3),
                          ),
                          SizedBox(height: 6),
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: 2),
                            child: Text(actions[i].$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: C.text2)),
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
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.auto_awesome_rounded, size: 18, color: C.accent),
              SizedBox(width: 8),
              Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
            SizedBox(height: 12),
            Text(body, style: TextStyle(fontSize: 15, height: 1.7, color: C.text2)),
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
    if (c == null) return Scaffold(body: SizedBox());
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
    final sg = (last != null && c.awaitingReply && last.kind == MsgKind.text && _handledFor != last.id && _editing == null && store.aiLeft > 0) ? last : null;

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          _header(c, cust, fa),
          if (c.followUp != null) _followUpBar(c, fa),
          Container(height: 1, color: C.line),
          Expanded(child: _messages(c, fa)),
          if (_input.text.startsWith('/')) _quickReplies(),
          AnimatedSize(
            duration: Duration(milliseconds: 320),
            curve: kEase,
            alignment: Alignment.bottomCenter,
            child: sg != null
                ? Appear(
                    key: ValueKey('sg-${sg.id}'),
                    delay: Duration(milliseconds: 500),
                    offset: 16,
                    child: AnimatedOpacity(
                      opacity: _collapsing ? 0 : 1,
                      duration: Duration(milliseconds: 220),
                      child: AnimatedSlide(
                        offset: _collapsing ? Offset(0, 0.12) : Offset.zero,
                        duration: Duration(milliseconds: 230),
                        child: _suggestExpanded ? _suggestCard(c, cust, sg, fa) : _suggestChip(c, cust, sg, fa),
                      ),
                    ),
                  )
                : SizedBox(width: double.infinity),
          ),
          AnimatedSize(
            duration: Duration(milliseconds: 240),
            curve: kEase,
            child: (_replyTo != null || _editing != null) ? _contextBar(fa) : SizedBox(width: double.infinity),
          ),
          _composer(c, cust),
        ]),
      ),
    );
  }

  Widget _header(Conversation c, Customer cust, bool fa) {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(6, 8, 6, 10),
      child: Row(children: [
        if (!widget.embedded)
          Tap(
            onTap: () => Navigator.of(context).maybePop(),
            label: context.tr('بازگشت', 'Back'),
            child: SizedBox(width: 44, height: 44, child: Center(child: BackChevron())),
          )
        else
          SizedBox(width: 12),
        Expanded(
          child: Tap(
            scale: 0.98,
            onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => CustomerDetailScreen(customerId: cust.id))),
            child: Row(children: [
              Avatar(customer: cust, channel: c.channel, size: 42),
              SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(cust.show(fa), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, height: 1.3)),
                  AnimatedSwitcher(
                    duration: Duration(milliseconds: 250),
                    child: Text(
                      c.typing ? context.tr('در حال نوشتن…', 'typing…') : _subtitle(c, cust, fa),
                      key: ValueKey(c.typing),
                      style: TextStyle(fontSize: 12.5, color: c.typing ? C.accent : C.sub2),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        ),
        SizedBox(width: 6),
      ]),
    );
  }

  String _subtitle(Conversation c, Customer cust, bool fa) {
    final store = context.store;
    final n = store.ordersOf(cust.id).length;
    final ch = fa ? c.channel.nameFa : c.channel.nameEn;
    if (n == 0) return ch;
    final spent = money(store.totalSpent(cust.id), fa);
    return fa ? '$ch · ${num2(n, true)} سفارش · $spent' : '$ch · $n orders · $spent';
  }

  /// One quiet line above the composer; tap to see the full suggestion.
  Widget _suggestChip(Conversation c, Customer cust, Message last, bool fa) {
    final text = _suggestion(cust, last, fa).replaceAll('\n', ' ');
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 2, 12, 6),
      child: Row(children: [
        Expanded(
          child: Tap(
            scale: 0.98,
            onTap: () => setState(() => _suggestExpanded = true),
            child: Container(
              height: 40,
              padding: EdgeInsetsDirectional.fromSTEB(12, 0, 8, 0),
              decoration: BoxDecoration(color: C.pulseBg, borderRadius: BorderRadius.circular(20), border: Border.all(color: C.pulseTrack)),
              child: Row(children: [
                Icon(Icons.auto_awesome_rounded, size: 16, color: C.accent),
                SizedBox(width: 8),
                Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: C.botInk))),
                Icon(Icons.keyboard_arrow_up_rounded, size: 20, color: C.sub),
              ]),
            ),
          ),
        ),
        SizedBox(width: 8),
        Tap(
          onTap: () => _sendSuggestion(c, cust, last),
          label: context.tr('ارسال پیشنهاد', 'Send suggestion'),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle),
            child: Icon(Icons.arrow_upward_rounded, size: 20, color: Colors.white),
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
            Text(k, style: TextStyle(fontSize: 11, color: C.sub)),
            Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: color ?? C.ink)),
          ]),
        );
    final tags = cust.tags.map((t) => tagLabel(t, fa)).join(' · ');
    return Container(
      color: C.group,
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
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
      color: C.amberBg,
      padding: EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6),
      child: Row(children: [
        Icon(Icons.event_repeat_rounded, size: 16, color: C.amberText),
        SizedBox(width: 8),
        Expanded(child: Text('${context.tr('پیگیری', 'Follow-up')}: $when', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: C.amberText))),
        Tap(
          onTap: () => context.store.setFollowUp(c, null),
          label: context.tr('حذف یادآوری', 'Remove follow-up'),
          child: SizedBox(width: 36, height: 30, child: Icon(Icons.close_rounded, size: 18, color: C.amberText)),
        ),
      ]),
    );
  }

  Widget _newCustomerCard(Conversation c, bool fa) {
    final store = context.store;
    final cust = store.customer(c.customerId);
    final ch = c.channel;
    final d = cust.createdAt;
    final date = fa ? faDigits('${d.year}/${d.month}/${d.day}') : '${d.year}/${d.month}/${d.day}';
    return Center(
      child: Container(
        width: 260,
        margin: EdgeInsets.fromLTRB(0, 10, 0, 6),
        padding: EdgeInsets.fromLTRB(16, 16, 16, 14),
        decoration: BoxDecoration(color: C.group, borderRadius: BorderRadius.circular(20)),
        child: Column(children: [
          Avatar(customer: cust, size: 52),
          SizedBox(height: 8),
          Text(cust.show(fa), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink)),
          SizedBox(height: 2),
          Text(context.tr('مشتری جدید', 'New customer'), style: TextStyle(fontSize: 12.5, color: C.accent, fontWeight: FontWeight.w600)),
          SizedBox(height: 12),
          Row(children: [
            Text(context.tr('اولین پیام از', 'First message on'), style: TextStyle(fontSize: 13, color: C.sub)),
            Spacer(),
            BrandIcon(channel: ch, size: 15),
            SizedBox(width: 5),
            Text(fa ? ch.nameFa : ch.nameEn, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.text2)),
          ]),
          SizedBox(height: 6),
          Row(children: [
            Text(context.tr('تاریخ', 'Date'), style: TextStyle(fontSize: 13, color: C.sub)),
            Spacer(),
            Text(date, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.text2)),
          ]),
        ]),
      ),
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
    final store = context.store;
    if (store.isNewCustomer(c.customerId)) items.add(_newCustomerCard(c, fa));
    var initialIndex = 0;
    DateTime? lastDay;
    for (final m in c.messages) {
      final day = DateTime(m.at.year, m.at.month, m.at.day);
      if (lastDay == null || day != lastDay) {
        lastDay = day;
        items.add(Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Center(
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(12)),
              child: Text(_dayLabel(m.at, fa), style: TextStyle(fontSize: 12.5, color: C.sub2, fontWeight: FontWeight.w500)),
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
        padding: EdgeInsets.only(bottom: 4),
        child: Opacity(
          opacity: _liftedId == m.id ? 0 : 1,
          child: Appear(key: ValueKey(m.id), delay: delay, child: bubble),
        ),
      ));
    }
    if (c.typing) {
      items.add(Appear(
        key: ValueKey('typing'),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(color: C.field, borderRadius: kInRadius),
            child: TypingDots(),
          ),
        ),
      ));
    }
    return Stack(children: [
      ListView.builder(controller: _scroll, padding: EdgeInsets.fromLTRB(10, 6, 10, 10), itemCount: items.length, itemBuilder: (_, i) => items[i]),
      Positioned(
        right: 12,
        bottom: 10,
        child: IgnorePointer(
          ignoring: !_showDown,
          child: AnimatedScale(
            scale: _showDown ? 1 : 0.5,
            duration: Duration(milliseconds: 260),
            curve: kEase,
            child: AnimatedOpacity(
              opacity: _showDown ? 1 : 0,
              duration: Duration(milliseconds: 200),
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
                    decoration: BoxDecoration(
                      color: C.card,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: Color(0x26000000), blurRadius: 12, offset: Offset(0, 4))],
                    ),
                    child: Icon(Icons.keyboard_arrow_down_rounded, size: 26, color: C.sub2),
                  ),
                  if (_newWhileUp > 0)
                    Positioned(
                      top: -6,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(10)),
                          child: Text(num2(_newWhileUp, fa), style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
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
      margin: EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: EdgeInsets.all(12),
      decoration: BoxDecoration(color: C.pulseBg, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.pulseTrack)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.auto_awesome_rounded, size: 15, color: C.accent),
          SizedBox(width: 6),
          Text(context.tr('پیشنهاد پاسخ', 'Suggested reply'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.accent)),
          Spacer(),
          CupertinoSlidingSegmentedControl<bool>(
            groupValue: _formal,
            backgroundColor: C.segBg,
            thumbColor: Colors.white,
            padding: EdgeInsets.all(2),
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
            child: SizedBox(width: 32, height: 32, child: Icon(Icons.close_rounded, size: 18, color: C.sub)),
          ),
        ]),
        SizedBox(height: 10),
        AnimatedSwitcher(
          duration: Duration(milliseconds: 300),
          switchInCurve: kEase,
          layoutBuilder: (current, previous) => Stack(alignment: AlignmentDirectional.topStart, children: [...previous, if (current != null) current]),
          child: Text(text, key: ValueKey('$_formal${last.id}'), style: TextStyle(fontSize: 14.5, color: C.botInk, height: 1.55)),
        ),
        SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Tap(
              onTap: () => _sendSuggestion(c, cust, last),
              haptic: false,
              child: Container(
                height: 44,
                decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(12)),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.send_rounded, size: 17, color: Colors.white),
                  SizedBox(width: 6),
                  Text(context.tr('ارسال', 'Send'), style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14.5)),
                ]),
              ),
            ),
          ),
          SizedBox(width: 8),
          Tap(
            onTap: () {
              _input.text = text;
              setState(() => _handledFor = last.id);
              _focus.requestFocus();
            },
            child: Container(
              height: 44,
              padding: EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.pulseTrack)),
              child: Text(context.tr('ویرایش', 'Edit'), style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: C.text2)),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _seg(String label, bool on) => Padding(
        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: on ? C.accent : C.sub)),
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
      padding: EdgeInsetsDirectional.fromSTEB(16, 8, 6, 4),
      child: Row(children: [
        Icon(editing ? Icons.edit_outlined : Icons.reply_rounded, size: 20, color: C.accent),
        SizedBox(width: 10),
        Container(width: 2.5, height: 32, color: C.accent),
        SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(who, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: C.accent)),
            Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.sub2)),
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
          child: SizedBox(width: 40, height: 40, child: Icon(Icons.close_rounded, size: 20, color: C.sub)),
        ),
      ]),
    );
  }

  Widget _quickReplies() {
    final store = context.store;
    final q = _input.text.substring(1).trim();
    final list = store.quickReplies.where((r) => q.isEmpty || r.shortcut.contains(q)).toList();
    if (list.isEmpty) return SizedBox();
    return Container(
      constraints: BoxConstraints(maxHeight: 180),
      margin: EdgeInsets.fromLTRB(12, 0, 12, 6),
      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.line)),
      child: ListView(shrinkWrap: true, padding: EdgeInsets.symmetric(vertical: 4), children: [
        for (final r in list)
          Tap(
            scale: 0.98,
            onTap: () {
              _input.text = r.text;
              _input.selection = TextSelection.collapsed(offset: r.text.length);
              setState(() {});
            },
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('/${r.shortcut}', style: TextStyle(fontWeight: FontWeight.w700, color: C.accent, fontSize: 13.5)),
                SizedBox(width: 10),
                Expanded(child: Text(r.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.sub2))),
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
      padding: EdgeInsets.fromLTRB(10, 4, 10, 8),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Tap(
            onTap: () => _aiSheet(c, cust),
            label: 'AI',
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: C.accentSoft, shape: BoxShape.circle),
              child: Icon(Icons.auto_awesome_rounded, size: 20, color: C.accent),
            ),
          ),
          SizedBox(width: 8),
          Expanded(
            child: Container(
              constraints: BoxConstraints(minHeight: 44),
              padding: EdgeInsets.fromLTRB(4, 0, 14, 0),
              decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(22)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Tap(
                  onTap: () => _attachSheet(c),
                  label: context.tr('پیوست', 'Attach'),
                  child: SizedBox(width: 38, height: 44, child: Icon(Icons.attach_file_rounded, size: 22, color: C.sub)),
                ),
                Expanded(
                  child: Directionality(
                    textDirection: appDir,
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 11),
                      child: TextField(
                        controller: _input,
                        focusNode: _focus,
                        minLines: 1,
                        maxLines: 5,
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(fontSize: 15.5, color: C.ink, height: 1.4),
                        decoration: InputDecoration(
                          isCollapsed: true,
                          border: InputBorder.none,
                          hintText: context.tr('پیام', 'Message'),
                          hintStyle: TextStyle(color: C.sub, fontSize: 15.5),
                        ),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
          SizedBox(width: 8),
          Tap(
            onTap: hasText ? () => _sendTyped(c) : () => toast(context, context.tr('ضبط صدا بعد از اتصال کانال واقعی فعال می‌شه', 'Voice recording works once a real channel is connected')),
            label: hasText ? context.tr('ارسال', 'Send') : context.tr('پیام صوتی', 'Voice message'),
            child: AnimatedContainer(
              duration: Duration(milliseconds: 220),
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: hasText ? C.accent : C.field, shape: BoxShape.circle),
              child: AnimatedSwitcher(
                duration: Duration(milliseconds: 200),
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


import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../digits.dart';
import '../app_state.dart';
import '../data.dart';
import '../theme.dart';
import '../printing/print_docs.dart';
import '../printing/send_docs.dart';
import '../widgets.dart';
import '../store/store_screens.dart' show parseMoney;
import '../team.dart';
import 'chat_screen.dart';

class OrderDetailScreen extends StatefulWidget {
  OrderDetailScreen({super.key, required this.orderId});

  final String orderId;

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  late final TextEditingController _tracking;

  Order _order(AppState s) => s.orders.firstWhere((o) => o.id == widget.orderId);

  @override
  void initState() {
    super.initState();
    _tracking = TextEditingController(text: _order(AppScope.read(context)).tracking);
  }

  @override
  void dispose() {
    _tracking.dispose();
    super.dispose();
  }

  Future<void> _sendToCustomer(Order o, {required bool invoice}) async {
    final store = context.store;
    final convs = store.conversationsOf(o.customerId);
    if (convs.isEmpty) return;
    final c = convs.first;
    if (invoice) {
      await sendInvoice(context, c, o);
      if (!mounted) return;
    } else {
      if (o.tracking.isEmpty) return;
      store.send(c, store.trackingText(o, true), textEn: store.trackingText(o, false), notice: true);
    }
    HapticFeedback.mediumImpact();
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => ChatScreen(conversationId: c.id)));
  }

  /// A paid order going back to «waiting» forgets its payment: asked first.
  Future<void> _status(AppState store, Order o, OrderStatus s) async {
    if (o.status == s) return;
    if (o.got > 0 && (s == OrderStatus.pending || s == OrderStatus.canceled)) {
      final yes = await showCupertinoDialog<bool>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: AutoText(s == OrderStatus.pending ? context.tr('پولش نیومده بود؟', 'It wasn’t paid?') : context.tr('سفارش لغو بشه؟', 'Cancel the order?')),
          content: AutoText(s == OrderStatus.pending
              ? context.tr('پرداختش از گزارش‌ها برداشته می‌شه.', 'Its payment is taken out of the reports.')
              : context.tr('کالاها برمی‌گردن به انبار. ${money(o.got - o.refunded, true)} پولی که گرفتی می‌ره تو «باید بدی» تا برگشتش رو ثبت کنی.', 'Its goods go back to stock. The ${money(o.got - o.refunded, false)} you got is listed as owed until you record the refund.')),
          actions: [
            CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: AutoText(context.tr('نه', 'No'))),
            CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, true), child: AutoText(context.tr('آره', 'Yes'))),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    store.setOrderStatus(o, s);
  }

  Widget _printBtn(IconData icon, String label, VoidCallback onTap) => Tap(
        scale: 0.97,
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: Container(
          height: 74,
          decoration: squircle(color: C.group, radius: 16),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: C.accent, size: 24),
            SizedBox(height: 6),
            AutoText(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final o = _order(store);
    final cust = store.customer(o.customerId);
    const flow = [OrderStatus.pending, OrderStatus.paid, OrderStatus.shipped, OrderStatus.delivered];
    final step = flow.indexOf(o.status);

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: '${context.tr('سفارش', 'Order')} #${num2(o.number, fa)}'),
          Expanded(
            child: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              Row(children: [
                Avatar(customer: cust, size: 44),
                SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    AutoText(cust.show(fa), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    AutoText(agoText(o.createdAt, fa), style: TextStyle(fontSize: 13, color: C.sub)),
                  ]),
                ),
                AnimatedSwitcher(
                  duration: Duration(milliseconds: 260),
                  child: Pill(key: ValueKey(o.status), text: o.status.label(fa), bg: o.status.bg, ink: o.status.ink, size: 12),
                ),
              ]),

              if (o.status != OrderStatus.canceled) ...[
                SizedBox(height: 18),
                Row(children: [
                  for (var i = 0; i < flow.length; i++) ...[
                    Expanded(
                      child: Column(children: [
                        AnimatedContainer(
                          duration: Duration(milliseconds: 320),
                          curve: kEase,
                          height: 5,
                          decoration: BoxDecoration(color: i <= step ? C.accent : C.pulseTrack, borderRadius: BorderRadius.circular(3)),
                        ),
                        SizedBox(height: 6),
                        AutoText(flow[i].label(fa),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: i <= step ? C.accent : C.sub)),
                      ]),
                    ),
                    if (i < flow.length - 1) SizedBox(width: 6),
                  ],
                ]),
              ],

              // placed on the shop's website: how they'll pay, what they wrote, the receipt
              if (o.siteCode.isNotEmpty) ...[
                SizedBox(height: 14),
                Container(
                  padding: EdgeInsets.all(14),
                  decoration: squircle(color: C.accentSoft, radius: 16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Icon(Icons.storefront_rounded, size: 18, color: C.accent),
                      SizedBox(width: 8),
                      Expanded(
                        child: AutoText(
                          context.tr('از سایت · کد ${o.siteCode} · ${switch (o.payBy) { 'cod' => 'پرداخت در محل', 'online' => 'پرداخت آنلاین', _ => 'کارت به کارت' }}', 'From the site · ${o.siteCode} · ${switch (o.payBy) { 'cod' => 'cash on delivery', 'online' => 'paid online', _ => 'card transfer' }}'),
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink),
                        ),
                      ),
                    ]),
                    if (o.payBy == 'online' && o.payRef.isNotEmpty) ...[
                      SizedBox(height: 8),
                      AutoText(context.tr('بانک تأییدش کرده · شماره پیگیری: ${faDigits(o.payRef)}', 'Confirmed by the bank · reference: ${o.payRef}'), style: TextStyle(fontSize: 14, color: C.text2, height: 1.6)),
                    ],
                    if (o.note.isNotEmpty) ...[
                      SizedBox(height: 8),
                      AutoText('«${o.note}»', style: TextStyle(fontSize: 14, color: C.text2, height: 1.6)),
                    ],
                    if (o.receipt.isNotEmpty && File(o.receipt).existsSync()) ...[
                      SizedBox(height: 10),
                      Tap(
                        scale: 0.98,
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => Scaffold(
                                  backgroundColor: Colors.black,
                                  appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
                                  body: InteractiveViewer(child: Center(child: Image.file(File(o.receipt)))),
                                ))),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.file(File(o.receipt), height: 180, fit: BoxFit.cover, width: double.infinity),
                        ),
                      ),
                    ],
                    if (o.status == OrderStatus.pending && o.payBy != 'cod' && store.can('receipts')) ...[
                      SizedBox(height: 10),
                      PrimaryButton(
                        label: context.tr('رسید درسته · پرداخت شد', 'Receipt is right · paid'),
                        icon: Icons.check_circle_rounded,
                        onTap: () {
                          HapticFeedback.mediumImpact();
                          store.setOrderStatus(o, OrderStatus.paid);
                        },
                      ),
                    ],
                  ]),
                ),
              ],

              SectionLabel(context.tr('اقلام', 'Items')),
              GroupCard(children: [
                for (final it in o.items)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(children: [
                      Expanded(child: AutoText(it.show(fa), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                      AutoText('×${num2(it.qty, fa)}', style: TextStyle(fontSize: 13, color: C.sub)),
                      SizedBox(width: 12),
                      AutoText(money(it.price * it.qty, fa), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                for (final (label, v) in [
                  if (o.shipFee > 0) (context.tr('ارسال', 'Shipping'), o.shipFee),
                  if (o.discount > 0) (o.discountCode.isEmpty ? context.tr('تخفیف', 'Discount') : context.tr('تخفیف ${o.discountCode}', 'Discount ${o.discountCode}'), -o.discount),
                ])
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(children: [
                      AutoText(label, style: TextStyle(fontSize: 14, color: C.sub2)),
                      Spacer(),
                      AutoText('${v < 0 ? '−' : ''}${money(v.abs(), fa)}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: v < 0 ? C.greenInk : C.ink)),
                    ]),
                  ),
                if (o.stockHeld)
                  Padding(
                    padding: EdgeInsets.fromLTRB(14, 2, 14, 0),
                    child: AutoText(
                      o.status == OrderStatus.pending
                          ? context.tr('از انبار کنار گذاشته شده؛ اگه لغو بشه برمی‌گرده.', 'Held from stock; goes back if canceled.')
                          : context.tr('از انبار کم شده.', 'Taken from stock.'),
                      style: TextStyle(fontSize: 12, color: C.sub),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  child: Row(children: [
                    AutoText(context.tr('جمع کل', 'Total'), style: TextStyle(fontSize: 14, color: C.sub2)),
                    Spacer(),
                    AutoText(money(o.total, fa), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                  ]),
                ),
                if (o.payRef.isNotEmpty)
                  Tap(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: o.payRef));
                      toast(context, context.tr('کپی شد', 'Copied'));
                    },
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(children: [
                        AutoText(context.tr('شماره پیگیری پرداخت', 'Payment reference'), style: TextStyle(fontSize: 14, color: C.sub2)),
                        Spacer(),
                        Text(o.payRef, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink, fontFeatures: const [FontFeature.tabularFigures()])),
                        SizedBox(width: 6),
                        Icon(Icons.copy_rounded, size: 15, color: C.sub3),
                      ]),
                    ),
                  ),
              ]),

              if (o.status != OrderStatus.pending) _MoneyCard(order: o),

              SectionLabel(context.tr('اطلاعات گیرنده', 'Recipient')),
              _ShipCard(order: o),

              SectionLabel(context.tr('چاپ', 'Print')),
              Row(children: [
                Expanded(child: _printBtn(Icons.receipt_long_rounded, context.tr('چاپ فاکتور', 'Print invoice'), () => printDoc(context, order: o, label: false))),
                SizedBox(width: 10),
                Expanded(child: _printBtn(Icons.local_post_office_rounded, context.tr('چاپ برچسب', 'Print label'), () => printDoc(context, order: o, label: true))),
              ]),
              SizedBox(height: 8),
              Tap(
                onTap: () => sharePdf(context, order: o, label: false),
                child: Padding(
                  padding: EdgeInsets.all(8),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.ios_share_rounded, size: 18, color: C.accent),
                    SizedBox(width: 6),
                    AutoText(context.tr('ارسال فاکتور PDF', 'Share invoice PDF'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),

              SectionLabel(context.tr('ارسال', 'Shipping')),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: squircle(color: C.group, radius: 16),
                child: Row(children: [
                  Icon(Icons.local_shipping_outlined, size: 20, color: C.sub),
                  SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _tracking,
                      keyboardType: TextInputType.text,
                      inputFormatters: const [LatinDigits()],
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: context.tr('کد رهگیری پست / تیپاکس', 'Post / courier tracking code'),
                        hintStyle: TextStyle(color: C.sub, fontSize: 14),
                      ),
                    ),
                  ),
                  Tap(
                    onTap: () {
                      FocusScope.of(context).unfocus();
                      store.setTracking(o, _tracking.text);
                      toast(context, context.tr('کد رهگیری ذخیره شد', 'Tracking code saved'));
                    },
                    child: Padding(
                      padding: EdgeInsets.all(8),
                      child: AutoText(context.tr('ذخیره', 'Save'), style: TextStyle(fontWeight: FontWeight.w800, color: C.accent)),
                    ),
                  ),
                ]),
              ),

              SectionLabel(context.tr('تغییر وضعیت', 'Change status')),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final s in OrderStatus.values)
                  Tap(
                    scale: 0.96,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _status(store, o, s);
                    },
                    child: AnimatedContainer(
                      duration: Duration(milliseconds: 200),
                      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      decoration: BoxDecoration(
                        color: o.status == s ? s.bg : C.card,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: o.status == s ? s.ink.withAlpha(90) : C.line),
                      ),
                      child: AutoText(s.label(fa), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: o.status == s ? s.ink : C.sub2)),
                    ),
                  ),
              ]),

              SizedBox(height: 22),
              PrimaryButton(
                label: context.tr('ارسال فاکتور برای مشتری', 'Send invoice to customer'),
                icon: Icons.request_quote_outlined,
                onTap: () => _sendToCustomer(o, invoice: true),
              ),
              if (o.tracking.isNotEmpty) ...[
                SizedBox(height: 10),
                PrimaryButton(
                  label: context.tr('ارسال کد رهگیری برای مشتری', 'Send tracking code to customer'),
                  icon: Icons.local_shipping_outlined,
                  color: C.ink,
                  onTap: () => _sendToCustomer(o, invoice: false),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}


/// Recipient details for the shipping label (pre-filled from the customer profile).
class _ShipCard extends StatelessWidget {
  _ShipCard({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = store.customer(order.customerId);
    Widget field(String label, String initial, ValueChanged<String> onChanged, {bool ltr = false, TextInputType? kb, int lines = 1}) => Padding(
          padding: EdgeInsets.fromLTRB(14, 2, 14, 2),
          child: Directionality(textDirection: fieldDir(), child: TextFormField(
            textAlign: ltr && fieldDir() == TextDirection.rtl ? TextAlign.right : TextAlign.start,
            initialValue: initial,
            keyboardType: kb,
            inputFormatters: ltr ? const [LatinDigits()] : null,
            minLines: lines,
            maxLines: lines + 2,
            textDirection: ltr ? TextDirection.ltr : fieldDir(),
            onChanged: onChanged,
            style: TextStyle(fontSize: 15, color: C.ink),
            decoration: InputDecoration(labelText: label, labelStyle: TextStyle(color: C.sub), border: InputBorder.none),
          )),
        );
    return GroupCard(children: [
      field(context.tr('نام گیرنده', 'Name'), order.shipName.isNotEmpty ? order.shipName : c.name, (v) => store.setShipping(order, name: v)),
      field(context.tr('موبایل', 'Phone'), order.shipPhone.isNotEmpty ? order.shipPhone : c.phone, (v) => store.setShipping(order, phone: v), ltr: true, kb: TextInputType.phone),
      field(context.tr('آدرس', 'Address'), order.shipAddress.isNotEmpty ? order.shipAddress : c.address, (v) => store.setShipping(order, address: v), lines: 2),
      field(context.tr('کد پستی', 'Postal code'), order.shipPostal.isNotEmpty ? order.shipPostal : c.postal, (v) => store.setShipping(order, postal: v), ltr: true, kb: TextInputType.number),
    ]);
  }
}

/// The money of an order (29-12): what came, what's left, what sending it cost, what went back.
class _MoneyCard extends StatelessWidget {
  const _MoneyCard({required this.order});
  final Order order;

  Widget _line(BuildContext context, String label, String value, {Color? ink, String? act, VoidCallback? onAct}) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
        child: Row(children: [
          Expanded(child: AutoText(label, style: TextStyle(fontSize: 14, color: C.sub2))),
          AutoText(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: ink ?? C.ink)),
          if (act != null) ...[
            const SizedBox(width: 10),
            Tap(onTap: onAct, child: AutoText(act, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.accent))),
          ],
        ]),
      );

  Future<void> _shipCost(BuildContext context) async {
    final store = AppScope.read(context);
    final c = TextEditingController(text: order.shipCost > 0 ? '${order.shipCost}' : '');
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(context.tr('ارسالش واقعاً چقدر شد؟', 'What did shipping really cost?')),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(controller: c, autofocus: true, keyboardType: TextInputType.number, textAlign: TextAlign.center, inputFormatters: const [NumberInput()], suffix: Padding(padding: const EdgeInsets.all(8), child: AutoText(context.tr('تومان', 'Toman'), style: TextStyle(fontSize: 13, color: C.sub)))),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: AutoText(context.tr('انصراف', 'Cancel'))),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () {
              store.setShipCost(order, parseMoney(c.text));
              Navigator.pop(ctx);
            },
            child: AutoText(context.tr('ثبت', 'Save')),
          ),
        ],
      ),
    );
    Future.delayed(const Duration(milliseconds: 600), c.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final o = order;
    final may = store.can(Perm.receipts);
    final canceled = o.status == OrderStatus.canceled;
    if (canceled && o.got == 0) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(context.tr('پولش', 'Money')),
      GroupCard(children: [
        for (final (i, (at, n)) in o.moneyIn.indexed)
          _line(context, '${i == 0 && o.isDeposit ? context.tr('بیعانه', 'Deposit') : (i > 0 ? context.tr('بقیه‌ش', 'The rest') : context.tr('پرداخت', 'Payment'))} · ${dayClock(at, fa)}', money(n, fa), ink: C.greenInk),
        if (o.left > 0) ...[
          _line(context, o.payBy == 'cod' ? context.tr('پرداخت موقع تحویل، هنوز نیومده', 'On delivery, not in yet') : context.tr('مانده', 'Still to come'), money(o.left, fa), ink: C.amberText),
          if (may)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
              child: PrimaryButton(
                label: context.tr('${money(o.left, true)} رسید', '${money(o.left, false)} came'),
                icon: Icons.check_circle_rounded,
                onTap: () {
                  HapticFeedback.mediumImpact();
                  store.restPaid(o);
                },
              ),
            ),
        ] else if (o.restAt != null && may && !canceled)
          _line(context, context.tr('بقیه‌ش رو گرفتی', 'The rest is in'), '', act: context.tr('نیومده بود', 'It wasn’t'), onAct: () => store.restNotPaid(o)),
        for (final r in o.returns)
          _line(
              context,
              [
                r.items.isEmpty ? context.tr('برگشت پول', 'Refund') : context.tr('مرجوعی ${r.items.map((x) => '${o.items[x.$1.clamp(0, o.items.length - 1).toInt()].name} ×${num2(x.$2, true)}').join('، ')}', 'Returned ${r.items.map((x) => '${o.items[x.$1.clamp(0, o.items.length - 1).toInt()].nameEn} ×${x.$2}').join(', ')}'),
                dayClock(r.at, fa),
              ].join(' · '),
              r.refund == 0 ? '—' : '−${money(r.refund, fa)}'),
        if (o.toGiveBack > 0) _line(context, context.tr('باید پس بدی', 'To give back'), money(o.toGiveBack, fa), ink: C.red),
        if (store.can(Perm.reports) && !canceled)
          _line(context, context.tr('هزینه‌ی واقعی ارسال', 'Real shipping cost'), o.shipCost > 0 ? money(o.shipCost, fa) : context.tr('ننوشتی', 'Not written'),
              ink: o.shipCost > 0 ? null : C.sub, act: o.shipCost > 0 ? context.tr('تغییر', 'Edit') : context.tr('بنویس', 'Write'), onAct: () => _shipCost(context)),
        if (store.can(Perm.reports) && !canceled && o.got > 0 && !o.allCost)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: AutoText(context.tr('بعضی کالاهاش قیمت خرید نداره؛ سودش کامل حساب نمی‌شه.', 'Some items have no cost price; its profit isn’t complete.'), style: TextStyle(fontSize: 12, color: C.sub)),
          ),
      ]),
      if (may && (o.got > 0 || o.status.isRevenue))
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              backgroundColor: C.card,
              isScrollControlled: true,
              shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
              builder: (_) => _ReturnSheet(order: o),
            ),
            child: AutoText(canceled ? context.tr('ثبت برگشت پول', 'Record the refund') : context.tr('ثبت مرجوعی یا برگشت پول', 'Return or refund'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w700)),
          ),
        ),
    ]);
  }
}

/// What came back and what was paid back.
class _ReturnSheet extends StatefulWidget {
  const _ReturnSheet({required this.order});
  final Order order;

  @override
  State<_ReturnSheet> createState() => _ReturnSheetState();
}

class _ReturnSheetState extends State<_ReturnSheet> {
  late final Order o = widget.order;
  late final List<int> _n = [for (final _ in o.items) 0];
  final _refund = TextEditingController();
  bool _stock = true, _typed = false, _over = true;

  bool get _canceled => o.status == OrderStatus.canceled;

  @override
  void initState() {
    super.initState();
    if (_canceled) _refund.text = '${o.received}';
  }

  @override
  void dispose() {
    _refund.dispose();
    super.dispose();
  }

  /// What those goods were sold for, with their share of the discount, and never more than what's in hand.
  int get _worth {
    var v = 0;
    for (final (i, n) in _n.indexed) {
      v += o.items[i].price * n;
    }
    if (o.itemsTotal > 0) v = v * (o.itemsTotal - o.discount).clamp(0, o.itemsTotal).toInt() ~/ o.itemsTotal;
    return v > o.received ? o.received : v;
  }

  void _count(int i, int by) => setState(() {
        _n[i] = (_n[i] + by).clamp(0, o.items[i].qty - o.returnedQty(i)).toInt();
        if (!_typed) _refund.text = _worth > 0 ? '$_worth' : '';
      });

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final some = _n.any((n) => n > 0);
    final refund = parseMoney(_refund.text);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText(_canceled ? context.tr('برگشت پول سفارش لغوشده', 'Refund a canceled order') : context.tr('مرجوعی یا برگشت پول', 'Return or refund'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: C.ink)),
            const SizedBox(height: 10),
            if (!_canceled) ...[
              for (final (i, it) in o.items.indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    Expanded(child: AutoText('${it.show(fa)} ×${num2(it.qty - o.returnedQty(i), fa)}', style: TextStyle(fontSize: 15, color: C.ink))),
                    IconButton(onPressed: _n[i] > 0 ? () => _count(i, -1) : null, icon: Icon(Icons.remove_circle_outline_rounded, color: _n[i] > 0 ? C.accent : C.sub3)),
                    SizedBox(width: 26, child: AutoText(num2(_n[i], fa), textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.ink))),
                    IconButton(onPressed: _n[i] < it.qty - o.returnedQty(i) ? () => _count(i, 1) : null, icon: Icon(Icons.add_circle_outline_rounded, color: _n[i] < it.qty - o.returnedQty(i) ? C.accent : C.sub3)),
                  ]),
                ),
              if (some)
                Row(children: [
                  Expanded(child: AutoText(context.tr('سالمه، برگرده تو انبار', 'It’s fine: back to stock'), style: TextStyle(fontSize: 15, color: C.ink))),
                  GestureDetector(onTap: () => setState(() => _stock = !_stock), child: OiSwitch(value: _stock)),
                ]),
              const SizedBox(height: 10),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: squircle(color: C.field, radius: 14),
              child: Row(children: [
                AutoText(context.tr('پولی که پس دادی', 'Money given back'), style: TextStyle(fontSize: 15, color: C.sub2)),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _refund,
                    keyboardType: TextInputType.number,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.end,
                    inputFormatters: const [NumberInput()],
                    onChanged: (_) => setState(() => _typed = true),
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink),
                    decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: '0', hintStyle: TextStyle(color: C.sub3)),
                  ),
                ),
                const SizedBox(width: 6),
                AutoText(context.tr('تومان', 'Toman'), style: TextStyle(fontSize: 13, color: C.sub)),
              ]),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  AutoText(context.tr('تسویه شد', 'Settled'), style: TextStyle(fontSize: 15, color: C.ink)),
                  AutoText(_over ? context.tr('دیگه چیزی به مشتری بدهکار نیستی', 'You owe the customer nothing more') : context.tr('بقیه‌ش تو «باید بدی» می‌مونه', 'The rest stays in what you owe'), style: TextStyle(fontSize: 12, color: C.sub)),
                ]),
              ),
              GestureDetector(onTap: () => setState(() => _over = !_over), child: OiSwitch(value: _over)),
            ]),
            const SizedBox(height: 10),
            AutoText(context.tr('این فقط ثبتش می‌کنه؛ پول رو خودت از بانک برمی‌گردونی.', 'This only records it; you send the money yourself from the bank.'), style: TextStyle(fontSize: 12, color: C.sub, height: 1.6)),
            const SizedBox(height: 12),
            PrimaryButton(
              label: context.tr('ثبت', 'Save'),
              onTap: () {
                if (refund > o.received) return toast(context, context.tr('بیشتر از پولیه که گرفتی (${money(o.received, true)})', 'More than you got (${money(o.received, false)})'));
                if (!some && refund == 0 && !(_canceled && _over)) return toast(context, context.tr('بنویس چی برگشته یا چقدر پس دادی', 'Say what came back, or how much'));
                store.addReturn(o, OrderReturn(at: DateTime.now(), refund: refund, items: [for (final (i, n) in _n.indexed) if (n > 0) (i, n)], restocked: some && _stock, over: _over, by: store.myId));
                HapticFeedback.mediumImpact();
                Navigator.pop(context);
              },
            ),
            if (_canceled)
              TextButton(
                onPressed: () {
                  store.neverPaid(o);
                  Navigator.pop(context);
                },
                child: AutoText(context.tr('اصلاً پولی نیومده بود', 'It was never paid'), style: TextStyle(color: C.text2)),
              ),
          ]),
        ),
      ),
    );
  }
}

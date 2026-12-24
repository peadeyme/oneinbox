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
                      store.setOrderStatus(o, s);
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

import '../ai/sales_agent.dart' show SalesAgent, SaleStage;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/privacy.dart';
import '../app_state.dart';
import '../assistant/chat_ai.dart';
import '../data.dart';
import '../server.dart' show ApiError;
import '../team.dart';
import '../theme.dart';
import '../widgets.dart';
import 'order_detail_screen.dart';
import 'settings_screen.dart' show openCardSettings;
import 'team_widgets.dart';

/// Is this a chat with a customer (invoices, payments, addresses make sense), not Saved
/// Messages, a group, a friend or personal mode? One rule for every tool list (F26).
bool isSelling(AppState store, Conversation c) =>
    c.isPrivate && c.kind != 'saved' && !c.personal && store.customer(c.customerId).special == null && !store.settings.personal;

Widget sheetGrip() => Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3))));

const sheetShape = RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26)));

/// U6: over the box while a payment request or an invoice waits its 5 seconds: what's going,
/// how long is left, «لغو».
class HeldBar extends StatelessWidget {
  const HeldBar({super.key, required this.convId});
  final String convId;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return ValueListenableBuilder<HeldSend?>(
      valueListenable: store.held,
      builder: (context, h, _) => AnimatedSize(
        duration: Motion.d(220),
        curve: Curves.easeOutCubic,
        alignment: Alignment.bottomCenter,
        child: h == null || h.convId != convId
            ? const SizedBox(width: double.infinity)
            : Container(
                key: ObjectKey(h),
                margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                padding: const EdgeInsets.only(left: 6, right: 14),
                height: 52,
                decoration: BoxDecoration(color: const Color(0xFF211C38), borderRadius: BorderRadius.circular(26)),
                child: Row(children: [
                  Tap(
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      store.cancelHeld();
                    },
                    label: context.tr('لغو', 'Cancel'),
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: AutoText(context.tr('لغو', 'Cancel'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFFC9C1FF))),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: AutoText(context.tr('${h.what} داره می‌ره', '${h.whatEn} is on its way'),
                        maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white)),
                  ),
                  const SizedBox(width: 12),
                  _Countdown(until: h.until),
                ]),
              ),
      ),
    );
  }
}

class _Countdown extends StatefulWidget {
  const _Countdown({required this.until});
  final DateTime until;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    final left = widget.until.difference(DateTime.now());
    final all = HeldSend.wait.inMilliseconds;
    _c = AnimationController(vsync: this, duration: HeldSend.wait, value: (1 - left.inMilliseconds / all).clamp(0.0, 1.0))..forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          final s = ((1 - _c.value) * HeldSend.wait.inSeconds).ceil();
          return SizedBox(
            width: 30,
            height: 30,
            child: Stack(alignment: Alignment.center, children: [
              Positioned.fill(child: CircularProgressIndicator(value: 1 - _c.value, strokeWidth: 2.5, color: const Color(0xFFC9C1FF), backgroundColor: Colors.white24)),
              Text(context.isFa ? faDigits('$s') : '$s', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, height: 1.2, fontWeight: FontWeight.w700, color: Colors.white)),
            ]),
          );
        },
      );
}

/// U3: under the header, only while this customer has something open: the order that isn't
/// paid (with its next step), or the paid one that isn't shipped.
class OrderStrip extends StatelessWidget {
  const OrderStrip({super.key, required this.conv, required this.onPay});
  final Conversation conv;
  final void Function(Order o) onPay;

  static Order? of(AppState store, Conversation c) {
    if (!isSelling(store, c) || !store.can(Perm.orders)) return null;
    final now = DateTime.now();
    final open = store
        .ordersOf(c.customerId)
        .where((o) => (o.status == OrderStatus.pending && now.difference(o.createdAt).inDays <= 14) || (o.status == OrderStatus.paid && o.tracking.isEmpty && now.difference(o.paidAt ?? o.createdAt).inDays <= 30))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return open.where((o) => o.status == OrderStatus.pending).firstOrNull ?? open.firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final o = of(store, conv);
    if (o == null) return const SizedBox.shrink();
    final fa = store.isFa;
    final unpaid = o.status == OrderStatus.pending;
    final asked = unpaid && store.askedToPay(conv, o);
    void open() => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => OrderDetailScreen(orderId: o.id)));
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 2, 10, 4),
      height: 48,
      decoration: squircle(color: C.card, radius: 16),
      child: Row(children: [
        Tap(
          onTap: unpaid ? () => onPay(o) : open,
          child: Container(
            height: 48,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: AutoText(
              unpaid ? (asked ? context.tr('یادآوری پرداخت', 'Remind') : context.tr('درخواست پرداخت', 'Ask to pay')) : context.tr('کد رهگیری', 'Tracking'),
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.accent),
            ),
          ),
        ),
        Expanded(
          child: Tap(
            onTap: open,
            scale: 0.99,
            label: context.tr('باز کردن سفارش', 'Open the order'),
            child: SizedBox(
              height: 48,
              child: Row(mainAxisAlignment: fa ? MainAxisAlignment.end : MainAxisAlignment.start, children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: AutoText(
                    unpaid
                        // big text on a small phone: the amount alone stays readable
                        ? (MediaQuery.textScalerOf(context).scale(10) > 11.5 ? moneyShort(o.total, fa) : context.tr('سفارش ${num2(o.number, true)}، ${moneyShort(o.total, true)}', 'Order ${o.number}, ${moneyShort(o.total, false)}'))
                        : context.tr('سفارش ${num2(o.number, true)} آماده‌ی ارسال', 'Order ${o.number}, ready to ship'),
                    maxLines: 1,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: unpaid ? C.amberText : C.greenInk)),
                const SizedBox(width: 14),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

/// S18 (23-12): how far the seller is with this customer («مرحله‌ی ۳ از ۵ · منتظر رسید»); null = no sale.
String? sellerStage(BuildContext context, Conversation c) {
  final s = SalesAgent.stageOf(context.store, c);
  if (s == null) return null;
  return switch (s) {
    SaleStage.address => context.tr('فروشنده · منتظر آدرس (۱ از ۴)', 'Seller · waiting for the address (1 of 4)'),
    SaleStage.confirm => context.tr('فروشنده · منتظر تأیید مشتری (۲ از ۴)', 'Seller · waiting for a yes (2 of 4)'),
    SaleStage.pay => context.tr('فروشنده · منتظر رسید (۳ از ۴)', 'Seller · waiting for the receipt (3 of 4)'),
    SaleStage.receipt => context.tr('رسید منتظر تأیید توئه (۴ از ۴)', 'The receipt waits for you (4 of 4)'),
    SaleStage.placed => context.tr('ثبت شد · پول موقع تحویل', 'Placed · paid on delivery'),
  };
}

/// U3: who answers this customer (it was a bar under the header; now it's the line under the
/// name, and a tap brings the choice).
Future<void> pickAnswerer(BuildContext context, Conversation c, {required VoidCallback onProfile}) async {
  final store = context.store;
  final me = store.sellerPaused(c);
  final canHand = store.team != null && store.hasTeam && (c.assignee == store.myId || store.team!.isOwner || store.team!.role == 'admin');
  final picked = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: C.card,
    shape: sheetShape,
    builder: (ctx) {
      Widget row(String id, IconData icon, String title, String sub, {bool on = false}) => Tap(
            scale: 0.985,
            onTap: () => Navigator.of(ctx).pop(id),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
              child: Row(children: [
                Icon(icon, size: 24, color: on ? C.accent : C.ink),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    AutoText(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink)),
                    if (sub.isNotEmpty) AutoText(sub, style: TextStyle(fontSize: 13, height: 1.5, color: C.sub2)),
                  ]),
                ),
                if (on) Icon(Icons.check_rounded, size: 22, color: C.accent),
              ]),
            ),
          );
      return SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: 10),
          sheetGrip(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
            child: AutoText(context.tr('کی جواب این مشتری رو بده؟', 'Who answers this customer?'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
          ),
          row('me', Icons.person_rounded, context.tr('خودم', 'Me'), context.tr('فروشنده‌ی هوشمند تو این چت چیزی نمی‌نویسه', 'The smart seller stays out of this chat'), on: me),
          row('ai', Icons.auto_awesome_rounded, context.tr('فروشنده‌ی هوشمند', 'The smart seller'), switch (store.settings.salesBack) {
            0 => context.tr('اگه خودت جواب بدی، تا خودت نگی برنمی‌گرده', 'If you answer yourself, it’s back only when you say so'),
            120 => context.tr('اگه خودت جواب بدی، ۲ ساعت بعد از آخرین پیامت برمی‌گرده', 'If you answer yourself, it’s back 2 hours after your last message'),
            _ => context.tr('اگه خودت جواب بدی، ۳۰ دقیقه بعد از آخرین پیامت برمی‌گرده', 'If you answer yourself, it’s back 30 minutes after your last message'),
          }, on: !me),
          if (canHand) row('hand', Icons.swap_horiz_rounded, context.tr('یکی از تیم', 'Someone on the team'), ''),
          Divider(height: 14, color: C.line),
          row('profile', Icons.badge_outlined, context.tr('صفحه‌ی مشتری', 'Customer’s page'), ''),
          const SizedBox(height: 8),
        ]),
      );
    },
  );
  if (picked == null || !context.mounted) return;
  switch (picked) {
    case 'profile':
      onProfile();
    case 'hand':
      await pickAssignee(context, c);
    default:
      HapticFeedback.selectionClick();
      FocusManager.instance.primaryFocus?.unfocus();
      store.setAiOwner(c, picked);
  }
}

/// U5: exactly what the customer gets, before it goes. True → it was sent.
Future<bool> previewPayment(BuildContext context, Conversation c, Order o) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: C.card,
    isScrollControlled: true,
    shape: sheetShape,
    builder: (ctx) => _PaymentPreview(conv: c, order: o),
  );
  return ok == true;
}

class _PaymentPreview extends StatefulWidget {
  const _PaymentPreview({required this.conv, required this.order});
  final Conversation conv;
  final Order order;

  @override
  State<_PaymentPreview> createState() => _PaymentPreviewState();
}

class _PaymentPreviewState extends State<_PaymentPreview> {
  bool _card = true;

  Widget _bubble(String text) => Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 6, left: 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(color: C.mineBubble, borderRadius: BorderRadius.circular(18)),
          child: AutoText(text.trim(), textDirection: dirOf(text), textAlign: TextAlign.start, style: TextStyle(fontSize: 16, height: 1.55, color: C.ink)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final o = widget.order;
    final toFa = store.customerLang(widget.conv) != 'en';
    final digits = store.cardDigits;
    final has = digits.isNotEmpty;
    final text = store.paymentRequestText(o.total, toFa, order: o, withCard: has && _card);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          sheetGrip(),
          const SizedBox(height: 16),
          AutoText(context.tr('این برای مشتری می‌ره', 'This is what the customer gets'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
          const SizedBox(height: 12),
          Flexible(
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
              decoration: squircle(color: C.group, radius: 18),
              child: SingleChildScrollView(child: Column(children: [_bubble(text), if (has && _card) _bubble(digits)])),
            ),
          ),
          const SizedBox(height: 6),
          if (has)
            Tap(
              scale: 0.99,
              onTap: () => setState(() => _card = !_card),
              child: SizedBox(
                height: 52,
                child: Row(children: [
                  OiSwitch(value: _card),
                  const SizedBox(width: 12),
                  Expanded(child: AutoText(context.tr('شماره کارت هم بره', 'Send the card number too'), textAlign: store.isFa ? TextAlign.right : TextAlign.left, style: TextStyle(fontSize: 15, color: C.ink))),
                ]),
              ),
            )
          else
            Tap(
              scale: 0.99,
              onTap: () => openCardSettings(context),
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(color: C.amberBg, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Icon(Icons.credit_card_off_rounded, size: 20, color: C.amberText),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AutoText(context.tr('هنوز شماره کارت وارد نکردی؛ مشتری نمی‌دونه کجا واریز کنه. بزن و واردش کن.', 'No card number yet — the customer won’t know where to pay. Tap to add it.'),
                        style: TextStyle(fontSize: 14, height: 1.55, color: C.amberText)),
                  ),
                ]),
              ),
            ),
          const SizedBox(height: 6),
          PrimaryButton(
            label: context.tr('بفرست', 'Send'),
            onTap: () {
              Navigator.of(context).pop(true);
              store.sendPaymentRequest(widget.conv, o.total, order: o, withCard: _card);
            },
          ),
        ]),
      ),
    );
  }
}

/// One tool of the ✦ sheet.
class ChatTool {
  const ChatTool(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// U4: ✦ — three ready answers to tap (normal, friendly, short), a line to say what to write,
/// and the chat's tools. Nothing is sent from here: an answer goes into the message box.
class AiSheet extends StatefulWidget {
  const AiSheet({super.key, required this.conv, required this.tools, required this.onAnswer, required this.onAsk, this.answers = true});
  final Conversation conv;
  final List<ChatTool> tools;
  final void Function(String text) onAnswer;
  final void Function(String ask) onAsk;

  /// Ask for the three answers right away (false when it was opened for the tools).
  final bool answers;

  /// The answers already written for a customer's message (opening ✦ again costs nothing).
  static final _made = <String, List<String>>{};

  @override
  State<AiSheet> createState() => _AiSheetState();
}

class _AiSheetState extends State<AiSheet> {
  List<String>? _list;
  String? _error;
  bool _busy = false;
  final _ask = TextEditingController();

  bool get _ai => ChatAi.available && !context.store.settings.aiOff;
  Message? get _last => widget.conv.lastFromCustomer;
  bool get _canAnswer => _ai && _last != null && isPersonalOrCustomer(context.store, widget.conv);

  static bool isPersonalOrCustomer(AppState store, Conversation c) => c.isPrivate && c.kind != 'saved' && store.customer(c.customerId).special == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_list != null || _busy || _error != null || !_canAnswer) return;
    _list = AiSheet._made[_last!.id];
    if (_list == null && widget.answers) _write();
  }

  @override
  void dispose() {
    _ask.dispose();
    super.dispose();
  }

  Future<void> _write() async {
    final store = context.store;
    final last = _last;
    if (last == null) return;
    if (!await AiPrivacy.ensure(fa: store.isFa) || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _list = null;
    });
    try {
      final toFa = store.writeFaFor(widget.conv);
      final out = await ChatAi.run(store, widget.conv, ChatAi.threeFor(store, widget.conv), fa: toFa);
      final l = ChatAi.split3(out);
      if (!mounted) return;
      if (l.isEmpty) throw ApiError(502, 'empty', store.isFa ? 'جوابی نیومد؛ دوباره امتحان کن' : 'No answer — try again');
      AiSheet._made[last.id] = l;
      setState(() => _list = l);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = store.isFa ? 'نشد؛ اینترنت رو ببین و دوباره بزن' : 'Didn’t work — check your connection and try again');
    }
    if (mounted) setState(() => _busy = false);
  }

  void _go() {
    final t = _ask.text.trim();
    if (t.isEmpty) return;
    Navigator.of(context).pop();
    widget.onAsk(t);
  }

  Widget _answer(String tone, String text) => Tap(
        scale: 0.985,
        label: '$tone: $text',
        onTap: () {
          Navigator.of(context).pop();
          widget.onAnswer(text);
        },
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 11),
          decoration: squircle(color: C.accentSoft, radius: 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText(tone, textAlign: context.isFa ? TextAlign.right : TextAlign.left, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.accent)),
            AutoText(text, textDirection: dirOf(text), textAlign: TextAlign.start, maxLines: 6, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, height: 1.6, color: C.ink)),
          ]),
        ),
      );

  Widget _ghost() => Container(
        height: 66,
        margin: const EdgeInsets.only(bottom: 8),
        decoration: squircle(color: C.group, radius: 18),
      );

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final tones = [context.tr('عادی', 'Normal'), context.tr('صمیمی', 'Friendly'), context.tr('کوتاه', 'Short')];
    final l = _list;
    final w = MediaQuery.sizeOf(context).width;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.82),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(18, 10, 18, 16), children: [
            sheetGrip(),
            const SizedBox(height: 14),
            if (_canAnswer) ...[
              Row(children: [
                Expanded(child: AutoText(context.tr('جواب آماده', 'Ready replies'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink))),
                if (l != null || _error != null)
                  Tap(
                    onTap: _busy ? null : _write,
                    label: context.tr('یه سری دیگه', 'Three more'),
                    child: SizedBox(width: 44, height: 44, child: Icon(Icons.refresh_rounded, size: 22, color: C.accent)),
                  )
                else
                  const SizedBox(height: 44),
              ]),
              if (_error != null)
                Padding(padding: const EdgeInsets.only(bottom: 10), child: AutoText(_error!, style: TextStyle(fontSize: 14, height: 1.6, color: C.amberText)))
              else if (l != null)
                for (var i = 0; i < l.length; i++) _answer(i < tones.length && l.length == 3 ? tones[i] : context.tr('جواب', 'Reply'), l[i])
              else if (_busy) ...[
                _ghost(),
                _ghost(),
                _ghost(),
              ] else
                Tap(
                  onTap: _write,
                  child: Container(
                    height: 50,
                    margin: const EdgeInsets.only(bottom: 8),
                    alignment: Alignment.center,
                    decoration: squircle(color: C.accentSoft, radius: 16),
                    child: AutoText(context.tr('سه تا جواب بنویس', 'Write three replies'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.accent)),
                  ),
                ),
            ],
            if (_ai)
              Container(
                height: 50,
                margin: const EdgeInsets.only(bottom: 16, top: 2),
                padding: const EdgeInsets.only(left: 14, right: 3),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(25), border: Border.all(color: C.line2)),
                child: Row(children: [
                  Expanded(
                    child: Directionality(textDirection: fieldDir(), child: TextField(
                      controller: _ask,
                      textDirection: fieldDir(),
                      textInputAction: TextInputAction.done,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _go(),
                      style: TextStyle(fontSize: 16, color: C.ink),
                      decoration: InputDecoration(
                        isCollapsed: true,
                        border: InputBorder.none,
                        hintText: hintOf(context.tr('یا بگو چی بنویسه', 'Or say what to write')),
                        hintStyle: TextStyle(fontSize: 16, color: C.sub),
                      ),
                    )),
                  ),
                  const SizedBox(width: 6),
                  Tap(
                    onTap: _ask.text.trim().isEmpty ? null : _go,
                    label: context.tr('بنویس', 'Write it'),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(color: _ask.text.trim().isEmpty ? C.chip : C.accentFill, shape: BoxShape.circle),
                      child: Icon(Icons.auto_awesome_rounded, size: 20, color: _ask.text.trim().isEmpty ? C.sub : Colors.white),
                    ),
                  ),
                ]),
              ),
            AutoText(context.tr('ابزارها', 'Tools'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
            const SizedBox(height: 8),
            // F24: every tile is there from the first frame
            Wrap(textDirection: fa ? TextDirection.rtl : TextDirection.ltr, spacing: 8, runSpacing: 8, children: [
              for (final t in widget.tools)
                Tap(
                  onTap: () {
                    Navigator.of(context).pop();
                    t.onTap();
                  },
                  child: Container(
                    width: ((w > 640 ? 640 : w) - 36 - 8) / 2,
                    height: 52,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: squircle(color: C.group, radius: 16),
                    child: Row(textDirection: fa ? TextDirection.rtl : TextDirection.ltr, children: [
                      Icon(t.icon, size: 21, color: C.accent),
                      const SizedBox(width: 10),
                      Expanded(child: AutoText(t.label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: fa ? TextAlign.right : TextAlign.left, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink))),
                    ]),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}

import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../data.dart';
import '../distribution.dart';
import '../theme.dart';
import '../widgets.dart';
import 'account_screen.dart';
import 'splash_screen.dart';

// ───────────────────────── Catalogue ─────────────────────────

PayItem planItem(Plan p) => PayItem(
      id: p.id,
      titleFa: 'پکیج ${faDigits('${p.months}')} ماهه Inzo',
      titleEn: 'Inzo ${p.months}-month package',
      price: p.price,
      months: p.months,
    );

PayItem packItem(AiPack a) => PayItem(
      id: 'ai${a.messages}',
      titleFa: 'بسته‌ی ${faDigits('${a.messages}')} پیام هوش مصنوعی',
      titleEn: '${a.messages} AI messages pack',
      price: a.price,
      aiMessages: a.messages,
    );

PayItem replyPackItem(ReplyPack r) => PayItem(
      id: 'rp${r.replies}',
      titleFa: 'بسته‌ی ${faDigits('${r.replies}')} پاسخ آماده',
      titleEn: '${r.replies} ready replies pack',
      price: r.price,
    );

PayItem? payItemById(String id) {
  for (final r in ReplyPack.all) {
    if ('rp${r.replies}' == id) return replyPackItem(r);
  }
  for (final p in Plan.all) {
    if (p.id == id) return planItem(p);
  }
  for (final a in AiPack.all) {
    if ('ai${a.messages}' == id) return packItem(a);
  }
  return null;
}

// ───────────────────────── Buying ─────────────────────────

/// Starts a purchase the way this build is allowed to pay.
Future<void> buy(BuildContext context, PayItem item) async {
  if (demoBlocked(context)) return;
  final fa = context.isFa;
  final signed = await ensureSignedIn(
    context,
    reason: context.tr('برای خرید، اول با شماره‌ی موبایلت وارد شو تا اشتراک روی حسابت ثبت بشه.', 'Sign in with your mobile number first so the purchase is saved to your account.'),
  );
  if (!signed || !context.mounted) return;
  final store = context.store;

  switch (Distribution.payRoute) {
    case PayRoute.web:
      (String, String) started;
      try {
        started = await Backend.checkout(item.id);
      } on ApiError catch (e) {
        if (context.mounted) toast(context, fa ? e.message : 'Could not start the payment, try again');
        if (e.unauthorized && context.mounted) store.sessionLost();
        return;
      }
      final (token, url) = started;
      store.pendingCheckout = item.id;
      _pendingToken = token;
      if (!context.mounted) return;
      if (Backend.mock) {
        await Navigator.of(context).push(CupertinoPageRoute<void>(fullscreenDialog: true, builder: (_) => MockCheckoutScreen(item: item, phone: store.account!.phone)));
      } else {
        await openLink(context, url);
        if (context.mounted) _waitingSheet(context, item, url);
      }
    case PayRoute.bazaar:
    case PayRoute.myket:
    case PayRoute.googlePlay:
      final name = switch (Distribution.payRoute) {
        PayRoute.bazaar => fa ? 'کافه‌بازار' : 'Cafe Bazaar',
        PayRoute.myket => fa ? 'مایکت' : 'Myket',
        _ => 'Google Play',
      };
      _storeSheet(context, item, name, restore: false);
    case PayRoute.apple:
      _storeSheet(context, item, 'App Store', restore: true);
  }
}

/// The checkout opened most recently (to confirm it when the app comes back).
String? _pendingToken;

/// Coming back from the payment page: inzo://paid?item=m6&ref=123456&status=ok&t=...
Future<void> handlePaymentReturn(BuildContext context, Uri uri) async {
  final store = AppScope.read(context);
  final fa = store.isFa;
  final ok = uri.queryParameters['status'] != 'failed';
  final item = payItemById(uri.queryParameters['item'] ?? store.pendingCheckout ?? '');
  if (!ok || item == null) {
    store.pendingCheckout = null;
    _pendingToken = null;
    _closeWaiting(context);
    toast(context, fa ? 'پرداخت انجام نشد' : 'Payment was not completed');
    return;
  }
  if (Backend.mock) {
    store.applyPurchase(item);
  } else {
    // The server decides: only a payment ZarinPal confirmed unlocks anything.
    final token = uri.queryParameters['t'] ?? _pendingToken;
    if (token == null) return;
    final paid = await _confirm(store, token);
    if (!context.mounted) return;
    if (!paid) {
      toast(context, fa ? 'پرداخت هنوز تأیید نشده؛ چند لحظه بعد دوباره نگاه کن' : 'Payment not confirmed yet, check again in a moment');
      return;
    }
  }
  _closeWaiting(context);
  HapticFeedback.mediumImpact();
  toast(context, fa ? '${item.titleFa} فعال شد ✓' : '${item.titleEn} is active ✓');
}

/// Asks the server whether the checkout was paid (a few tries) and takes its account numbers.
Future<bool> _confirm(AppState store, String token) async {
  for (var i = 0; i < 4; i++) {
    try {
      final (status, user) = await Backend.checkoutStatus(token);
      if (status == 'paid') {
        if (user != null) store.applyServerUser(user);
        store.pendingCheckout = null;
        _pendingToken = null;
        return true;
      }
      if (status == 'failed') return false;
    } catch (_) {}
    await Future<void>.delayed(const Duration(seconds: 2));
  }
  return false;
}

/// Back in the app without the link (e.g. they switched apps by hand): check once.
Future<void> checkPendingPayment(BuildContext context, {bool manual = false}) async {
  final token = _pendingToken;
  if (Backend.mock || token == null) return;
  final store = AppScope.read(context);
  try {
    final (status, user) = await Backend.checkoutStatus(token);
    if (!context.mounted) return;
    if (status != 'paid') {
      if (manual) toast(context, store.isFa ? 'هنوز پرداختی ثبت نشده' : 'No payment yet');
      return;
    }
    if (user != null) store.applyServerUser(user);
    final item = payItemById(store.pendingCheckout ?? '');
    store.pendingCheckout = null;
    _pendingToken = null;
    _closeWaiting(context);
    HapticFeedback.mediumImpact();
    if (item != null) toast(context, store.isFa ? '${item.titleFa} فعال شد ✓' : '${item.titleEn} is active ✓');
  } catch (_) {}
}

BuildContext? _waitingCtx;

void _closeWaiting(BuildContext context) {
  final c = _waitingCtx;
  _waitingCtx = null;
  if (c != null && c.mounted) Navigator.of(c).pop();
}

void _waitingSheet(BuildContext context, PayItem item, String url) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) {
      _waitingCtx = ctx;
      return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Center(child: CupertinoActivityIndicator(radius: 14)),
          const SizedBox(height: 14),
          AutoText(context.tr('در انتظار پرداخت', 'Waiting for payment'), textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
          const SizedBox(height: 6),
          AutoText(
            context.tr('صفحه‌ی پرداخت توی مرورگر باز شد. بعد از پرداخت، خودکار به Inzo برمی‌گردی.', 'The payment page opened in your browser. After paying you will come straight back to Inzo.'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14.5, color: C.sub, height: 1.6),
          ),
          const SizedBox(height: 18),
          PrimaryButton(label: context.tr('باز کردن دوباره‌ی صفحه‌ی پرداخت', 'Open the payment page again'), onTap: () => openLink(context, url)),
          const SizedBox(height: 8),
          Tap(
            onTap: () => checkPendingPayment(context, manual: true),
            child: Padding(padding: const EdgeInsets.all(10), child: AutoText(context.tr('پرداخت کردم؛ بررسی کن', 'I paid — check now'), textAlign: TextAlign.center, style: TextStyle(color: C.accent, fontSize: 15, fontWeight: FontWeight.w600))),
          ),
          Tap(
            onTap: () => Navigator.of(ctx).pop(),
            child: Padding(padding: const EdgeInsets.all(10), child: AutoText(context.tr('بستن', 'Close'), textAlign: TextAlign.center, style: TextStyle(color: C.sub, fontSize: 15))),
          ),
        ]),
      ),
    );
    },
  ).whenComplete(() => _waitingCtx = null);
}

/// Store billing (Bazaar / Myket / Google Play / App Store).
void _storeSheet(BuildContext context, PayItem item, String storeName, {required bool restore}) {
  final fa = context.isFa;
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoText(fa ? item.titleFa : item.titleEn, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
          const SizedBox(height: 2),
          AutoText(money(item.price, fa), style: TextStyle(fontSize: 15, color: C.sub)),
          const SizedBox(height: 16),
          PrimaryButton(
            label: context.tr('پرداخت با $storeName', 'Pay with $storeName'),
            onTap: () {
              Navigator.of(ctx).pop();
              if (Backend.mock) {
                handlePaymentReturn(context, Uri(scheme: Links.scheme, host: 'paid', queryParameters: {'item': item.id, 'ref': 'demo'}));
              } else {
                toast(context, context.tr('پرداخت $storeName در نسخه‌ی نهایی فعال می‌شه', '$storeName billing goes live in the final version'));
              }
            },
          ),
          if (restore) ...[
            const SizedBox(height: 6),
            Tap(
              onTap: () {
                Navigator.of(ctx).pop();
                toast(context, context.tr('اشتراک فعالی روی این حساب پیدا نشد', 'No active subscription found on this account'));
              },
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: AutoText(context.tr('قبلاً اشتراک داری؟ به‌روزرسانی وضعیت', 'Already subscribed? Refresh status'), textAlign: TextAlign.center, style: TextStyle(color: C.accent, fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ]),
      ),
    ),
  );
}

// ───────────────────────── Simulated payment page ─────────────────────────

/// Stand-in for pay.inzochat.ir until the server is live: looks like the real
/// web checkout and returns to the app through the same inzo://paid link.
class MockCheckoutScreen extends StatefulWidget {
  const MockCheckoutScreen({super.key, required this.item, required this.phone});

  final PayItem item;
  final String phone;

  @override
  State<MockCheckoutScreen> createState() => _MockCheckoutScreenState();
}

class _MockCheckoutScreenState extends State<MockCheckoutScreen> {
  int _gateway = 0;
  bool _paying = false;
  String? _ref;

  Future<void> _pay() async {
    setState(() => _paying = true);
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _paying = false;
      _ref = '${100000 + Random().nextInt(899999)}';
    });
  }

  void _back() {
    final uri = Uri(scheme: Links.scheme, host: 'paid', queryParameters: {'item': widget.item.id, 'ref': _ref ?? ''});
    final ctx = Navigator.of(context).context;
    Navigator.of(context).pop();
    handlePaymentReturn(ctx, uri);
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final done = _ref != null;
    final gateways = [(context.tr('زرین‌پال', 'ZarinPal'), const Color(0xFFF5B400)), (context.tr('بله‌پی', 'BalePay'), const Color(0xFF29C17E))];
    return Scaffold(
      backgroundColor: const Color(0xFFF3F3F6),
      body: SafeArea(
        child: Column(children: [
          // browser-like address bar
          Container(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
            child: Row(textDirection: TextDirection.ltr, children: [
              Tap(onTap: () => Navigator.of(context).pop(), child: const Icon(Icons.close_rounded, size: 20, color: Color(0xFF6B6B76))),
              const SizedBox(width: 10),
              const Icon(Icons.lock_rounded, size: 14, color: Color(0xFF1E8A55)),
              const SizedBox(width: 6),
              const Expanded(child: Text('pay.inzochat.ir', style: TextStyle(fontSize: 14, color: Color(0xFF17171C), fontFamily: 'Poppins'))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: const Color(0xFFFFF1DE), borderRadius: BorderRadius.circular(8)),
                child: AutoText(context.tr('نمایشی', 'Demo'), style: const TextStyle(fontSize: 11, color: Color(0xFFA2600F))),
              ),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: done
                      ? Column(key: const ValueKey('done'), children: [
                          Container(
                            width: 76,
                            height: 76,
                            decoration: const BoxDecoration(color: Color(0xFFE3F5EA), shape: BoxShape.circle),
                            child: const Icon(Icons.check_rounded, size: 44, color: Color(0xFF1E8A55)),
                          ),
                          const SizedBox(height: 14),
                          AutoText(context.tr('پرداخت موفق', 'Payment successful'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: Color(0xFF17171C))),
                          const SizedBox(height: 6),
                          AutoText(fa ? widget.item.titleFa : widget.item.titleEn, style: const TextStyle(fontSize: 15, color: Color(0xFF6B6B76))),
                          const SizedBox(height: 4),
                          AutoText('${context.tr('شماره‌ی پیگیری', 'Reference')}: ${fa ? faDigits(_ref!) : _ref}', style: const TextStyle(fontSize: 14, color: Color(0xFF6B6B76))),
                          const SizedBox(height: 22),
                          PrimaryButton(label: context.tr('برگشت به Inzo', 'Back to Inzo'), icon: Icons.arrow_forward_rounded, onTap: _back),
                        ])
                      : Column(key: const ValueKey('form'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Row(children: [
                            InzoMark(size: 34),
                            const SizedBox(width: 10),
                            AutoText(context.tr('پرداخت اشتراک Inzo', 'Inzo checkout'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Color(0xFF17171C))),
                          ]),
                          const SizedBox(height: 18),
                          _row(context.tr('محصول', 'Item'), fa ? widget.item.titleFa : widget.item.titleEn),
                          _row(context.tr('حساب', 'Account'), fa ? faDigits(widget.phone) : widget.phone),
                          const Divider(height: 24),
                          _row(context.tr('مبلغ قابل پرداخت', 'Amount'), money(widget.item.price, fa), bold: true),
                          const SizedBox(height: 18),
                          AutoText(context.tr('درگاه پرداخت', 'Payment gateway'), style: const TextStyle(fontSize: 13, color: Color(0xFF6B6B76))),
                          const SizedBox(height: 8),
                          for (var i = 0; i < gateways.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Tap(
                                scale: 0.98,
                                onTap: () => setState(() => _gateway = i),
                                child: Container(
                                  height: 54,
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF6F6F9),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: _gateway == i ? const Color(0xFF4F3BD8) : Colors.transparent, width: 1.6),
                                  ),
                                  child: Row(children: [
                                    Container(width: 12, height: 12, decoration: BoxDecoration(color: gateways[i].$2, shape: BoxShape.circle)),
                                    const SizedBox(width: 12),
                                    Expanded(child: AutoText(gateways[i].$1, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Color(0xFF17171C)))),
                                    if (_gateway == i) const Icon(Icons.check_circle_rounded, color: Color(0xFF4F3BD8), size: 20),
                                  ]),
                                ),
                              ),
                            ),
                          const SizedBox(height: 10),
                          PrimaryButton(label: _paying ? context.tr('در حال اتصال به درگاه…', 'Connecting…') : context.tr('پرداخت', 'Pay'), onTap: _paying ? () {} : _pay),
                          const SizedBox(height: 10),
                          AutoText(
                            context.tr('این صفحه‌ی نمایشیه و پولی کم نمی‌شه. در نسخه‌ی نهایی همین صفحه روی سایت باز می‌شه.', 'This is a demo page and nothing is charged. The final version opens this page on the website.'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12.5, color: Color(0xFF8E8E99), height: 1.6),
                          ),
                        ]),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _row(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          AutoText(k, style: const TextStyle(fontSize: 14, color: Color(0xFF6B6B76))),
          const Spacer(),
          AutoText(v, style: TextStyle(fontSize: bold ? 17 : 14.5, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: const Color(0xFF17171C))),
        ]),
      );
}

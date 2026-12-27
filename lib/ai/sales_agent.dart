import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../assistant/chat_ai.dart' show faNumbers;
import '../background.dart';
import '../channels/social.dart';
import '../data.dart';
import '../social/social_api.dart';
import '../media.dart';
import '../media/small_picture.dart';
import '../media_widgets.dart' show resolveMediaWith;
import '../media/text_scan.dart';
import '../server.dart';
import '../store/publish.dart';
import '../store/site.dart';
import '../team.dart';
import '../tools.dart';
import 'privacy.dart';
import 'private_words.dart';
import 'seller_brain.dart';
import 'seller_report.dart';

export 'seller_brain.dart' show SellerMemory;

/// The smart seller (T1–T6). It talks to the customer like the shop would, and turns a chat
/// into an order — but every number comes from the phone, never from the model:
///  • the model sees the real products, prices and what's in stock, and only *suggests* what
///    to put in the order (product, color, size, count, courier);
///  • the phone checks each item against stock and writes the summary with the real prices;
///  • the customer's «تأیید» is read on the phone, which makes the order and holds the stock;
///  • a receipt photo is read on the phone; the order then waits for YOU to confirm the money —
///    the AI never marks anything paid (receipts can be fake);
///  • unpaid orders give their stock back after [BusinessSettings.salesHoldHours].
/// The customer's phone number and address never go to the model (they're read on the phone).
class SalesAgent {
  SalesAgent._();

  /// An order summary sent to a customer, waiting for their «تأیید» (chat id → draft).
  static final drafts = <String, SaleDraft>{};

  // S6 (23-12): kept on the phone, so «تأیید» still places the order after Inzo was closed
  static const _draftsKey = 'seller_drafts';
  static bool _loaded = false;

  static Future<void> loadDrafts() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final j = jsonDecode((await SharedPreferences.getInstance()).getString(_draftsKey) ?? '{}') as Map;
      for (final e in ((j['drafts'] as Map?) ?? const {}).entries) {
        final d = SaleDraft.fromJson(Map<String, dynamic>.from(e.value as Map));
        if (DateTime.now().difference(d.at) < draftLife) drafts.putIfAbsent('${e.key}', () => d);
      }
      _wantsSummary.addAll([for (final x in (j['wants'] as List?) ?? const []) '$x']);
    } catch (_) {}
  }

  static void _keepDrafts() => unawaited(SharedPreferences.getInstance().then((p) => p.setString(
      _draftsKey, jsonEncode({'drafts': {for (final e in drafts.entries) e.key: e.value.toJson()}, 'wants': _wantsSummary.toList()}))));

  /// A summary waits this long for the customer's yes (prices and stock are checked again then).
  static const draftLife = Duration(hours: 24);

  /// The last thing the customer said they wanted but couldn't be summed up yet (no address).
  static final _wantsSummary = <String>{};

  /// S7 (23-12): a clear yes to the summary: «تأیید», but also «بله ممنون», «آره همینو ثبت کن» —
  /// a yes word and nothing else that means something («بله ولی سایز ۴۰» isn't one).
  static bool isYes(String said) {
    final t = _norm(said);
    if (_yes.hasMatch(t)) return true;
    if (said.contains('؟') || said.contains('?')) return false;
    final w = t.split(' ').where((x) => x.isNotEmpty).toList();
    return w.isNotEmpty && w.length <= 7 && w.any(SellerRules.yes.contains) && w.every((x) => SellerRules.yes.contains(x) || SellerRules.soft.contains(x));
  }

  static final _paidSaid = SellerRules.re('paid');

  static final _yes = RegExp(r'^(بله|بلی|آره|اره|آری|اوکی|اوکیه|ok|okay|yes|yep|تایید|تأیید|تاییده|تأییده|تایید میکنم|تأیید می‌کنم|تایید می کنم|درسته|درسته ثبت کن|ثبت کن|ثبتش کن|قبوله|قبول|باشه|حله|اوکی ثبت کن|confirm|confirmed|بزن بریم)$');
  static final _no = RegExp(r'^(نه|خیر|نمیخوام|نمی‌خوام|نمی خوام|لغو|کنسل|no|nope|cancel|عوضش کن|نه ممنون)$');
  /// S23 (23-12): they want a person — not «سلام ادمین جان، قیمتش؟».
  static bool wantsPerson(String said) {
    final t = _norm(said);
    const who = r'(اپراتور|ادمین|آدم(?: واقعی)?|انسان|پشتیبان(?:ی)?|مدیر(?: فروشگاه)?|خود فروشنده|یه نفر|operator|human|real person|admin)';
    if (RegExp('^(?:لطفا |لطفاً )?(?:اپراتور|پشتیبانی|پشتیبان|آدم واقعی|operator|human)(?: لطفا| لطفاً| please)?\$').hasMatch(t)) return true;
    return RegExp('(?:با|به) (?:یه |یک )?$who[^؟?]{0,25}(?:حرف|صحبت|وصل|بزنم|کنم|بدید|بدین|سپر)').hasMatch(t) ||
        RegExp(r'(?:talk|speak|chat) (?:to|with) (?:an? |the )?(?:operator|human|real person|person|admin|owner)').hasMatch(t) ||
        RegExp(r'(?:رباتی|ربات هستی|بات هستی).{0,20}(?:آدم|انسان|ادمین)').hasMatch(t);
  }

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[!?.،,؛;:…🌸🙏✅👍❤️😊😍💯]+'), ' ')
      .replaceAll('ي', 'ی')
      .replaceAll('ك', 'ک')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  // ───────────────────────── the chat ─────────────────────────

  /// Answers the customer's new message [m]. Called only when the smart seller is on.
  static final _buyRe = SellerRules.re('buy');
  static int _today = 0, _aiToday = 0;
  static final _beganWithUs = <String, bool>{};

  /// C43: how long this answer took, for the panel (numbers only).
  static void _timing(Message m, DateTime began, int aiMs, {required bool sent, String why = ''}) {
    int since(DateTime t) => DateTime.now().difference(t).inMilliseconds.clamp(0, 3600000);
    Server.call('POST', '/seller/timing', body: {
      'wait': began.difference(m.at).inMilliseconds.clamp(0, 3600000),
      'ai': aiMs,
      'total': since(m.at),
      'sent': sent,
      'why': why,
    }).catchError((Object _) => <String, dynamic>{});
  }

  /// S10 (21-12): why not to spend AI on [m] (null = answer): the shop's mode, buying words /
  /// product names, emoji-only or empty, a chat that reads like a friend's, a daily cap.
  static String? notWorth(AppState store, Conversation c, Message m) {
    final text = _words(m);
    if (!RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(text)) return 'no words';
    // a picture nobody could look at isn't a question
    if (m.kind == MsgKind.photo && _seen[m.id] == null && m.caption.trim().isEmpty) return 'a picture alone';
    final mode = store.settings.salesMode;
    // AU10 (22-12): who wrote first, kept the first time this chat is seen (older messages load later)
    final firstOut = _beganWithUs.putIfAbsent(c.id, () => c.messages.isNotEmpty && c.messages.first.mine);
    if (mode == 'dm' && !firstOut) return 'only after smart DM';
    final all = c.messages.where((x) => x.kind == MsgKind.text || _seen.containsKey(x.id)).map(_words).join(' ');
    if (mode == 'buy' && !firstOut) {
      var hit = _buyRe.hasMatch(text) || _buyRe.hasMatch(all);
      if (!hit) {
        for (final p in store.products) {
          final n = p.name.trim();
          if (n.length >= 3 && text.contains(n.length > 12 ? n.substring(0, 12) : n)) {
            hit = true;
            break;
          }
        }
      }
      if (!hit) return 'not a buying question';
    }
    final shop = c.messages.where((x) => x.mine).length;
    if (shop >= 10 && !firstOut && store.ordersOf(c.customerId).isEmpty && !_buyRe.hasMatch(all)) return 'looks personal';
    final d = DateTime.now().year * 400 + DateTime.now().month * 32 + DateTime.now().day;
    if (d != _today) {
      _today = d;
      _aiToday = 0;
    }
    if (_aiToday >= 300) return 'daily cap';
    return null;
  }

  static Future<void> handle(AppState store, Conversation c, Message m) async {
    // 0.85: a sale the server began while Inzo was closed goes on from where it is
    if (drafts[c.id] == null && openOrder(store, c.customerId) == null) await takeSale(store, c);
    try {
      await _handle(store, c, m);
    } finally {
      pushSale(store, c);
    }
  }

  // ───────────── L4 / L5 (24-12): pictures and voices, when you said yes to it ─────────────

  /// Message id → what a picture shows / a voice says, as the model reads it.
  static final _seen = <String, String>{};

  static String _words(Message m) => _seen[m.id] ?? (m.kind == MsgKind.text ? m.text.trim() : m.caption.trim());

  /// Turns the customer's newest picture or voice into words. A receipt is never read this way
  /// (ReceiptWatch does that, on the phone).
  static Future<void> _see(AppState store, Conversation c, Message m) async {
    if (!store.settings.salesSee || _seen.containsKey(m.id) || (m.kind != MsgKind.voice && m.kind != MsgKind.photo)) return;
    try {
      final path = await resolveMediaWith(store, m);
      if (path == null || !File(path).existsSync()) return;
      if (m.kind == MsgKind.voice) {
        final t = (await Tools.transcribe(m.id, path, show: false)).trim();
        if (t.isNotEmpty) _seen[m.id] = '[ویس] $t';
        return;
      }
      final what = await lookAt(store, path);
      if (what != null) _seen[m.id] = '$what${m.caption.trim().isEmpty ? '' : ' ${m.caption.trim()}'}';
    } catch (_) {}
  }

  /// «[عکس محصول P3 «مانتو کرم»]»: first by what it shows, then side by side with your own photos.
  static Future<String?> lookAt(AppState store, String path) async {
    final pic = await _small(path);
    if (pic == null || !store.spendAi(feature: 'vision')) return null;
    final j = (await Server.call('POST', '/assistant/see', body: {'ask': 'what', 'pics': [pic]}, wait: const Duration(seconds: 40)))['see'];
    if (j is! Map) return null;
    String s(String k) => '${j[k] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s('kind') == 'receipt') return '[عکس یه رسید]';
    if (s('kind') != 'product' || s('what').isEmpty) return '[عکس]';
    final words = '${s('what')} ${s('color')} ${s('words')} ${s('text')}'.trim();
    final catalog = _catalog(store);
    final by = {for (final e in catalog) e.$1: e.$2};
    final near = ProductFinder.rank([for (final e in catalog) _item(e.$1, e.$2)], [(words, 1.0)]).take(4).toList();
    if (near.isEmpty) return '[عکس: $words؛ شبیهش تو محصول‌های فروشگاه پیدا نشد]';
    final pics = <String>[], names = <String>[], of = <FindItem>[];
    for (final (x, _) in near) {
      final img = by[x.id]!.images.firstOrNull;
      final d = img == null ? null : await _small(Media.resolve(img) ?? img, max: 600);
      if (d == null) continue;
      pics.add(d);
      names.add(x.name);
      of.add(x);
    }
    if (of.isNotEmpty && store.spendAi(feature: 'vision')) {
      final k = (await Server.call('POST', '/assistant/see', body: {'ask': 'same', 'pics': [pic, ...pics], 'names': names}, wait: const Duration(seconds: 40)))['see'];
      final n = k is Map ? (k['n'] as num?)?.toInt() ?? 0 : 0;
      if (k is Map && n >= 1 && n <= of.length && ((k['sure'] as num?)?.toDouble() ?? 0) >= 0.8) return '[عکس محصول ${of[n - 1].id} «${of[n - 1].name}»]';
    }
    return '[عکس: $words؛ مطمئن نیستیم، شاید ${[for (final (x, _) in near.take(2)) '${x.id} «${x.name}»'].join(' یا ')}؛ ازش بپرس]';
  }

  static Future<String?> _small(String path, {int max = 900}) => smallPicture(path, max: max);

  /// L11 (24-12): «سفارشم کجاست؟»: from the order itself, no AI. Null = no order to speak of.
  static String? whereIs(AppState store, String customerId, bool fa) {
    final l = store.ordersOf(customerId).where((o) => o.status != OrderStatus.canceled && DateTime.now().difference(o.createdAt).inDays < 45).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final o = l.firstOrNull;
    if (o == null) return null;
    final no = num2(o.number, fa);
    final opt = store.shipOpt(o.shipMethod);
    final time = opt?.time.trim() ?? '';
    return switch (o.status) {
      OrderStatus.shipped => fa
          ? 'سفارش #$no ${o.shipMethod.isEmpty ? '' : 'با ${store.carrierName(o.shipMethod, true)} '}فرستاده شده 📦${o.tracking.trim().isEmpty ? '' : '\nکد رهگیری: ${faDigits(o.tracking.trim())}'}${time.isEmpty ? '' : '\nمعمولاً $time طول می‌کشه.'}'
          : 'Order #$no has been shipped 📦${o.tracking.trim().isEmpty ? '' : '\nTracking: ${o.tracking.trim()}'}',
      OrderStatus.delivered => fa ? 'سفارش #$no تحویل داده شده ✅ اگه دستتون نرسیده بگید تا پیگیری کنم.' : 'Order #$no was delivered ✅ If it hasn’t reached you, tell me.',
      OrderStatus.paid => fa ? 'پرداخت سفارش #$no ثبت شده و داره آماده می‌شه 🌸${time.isEmpty ? '' : ' بعد از ارسال معمولاً $time می‌رسه.'}' : 'Order #$no is paid and being prepared 🌸',
      _ => o.payBy == 'cod'
          ? (fa ? 'سفارش #$no ثبت شده؛ پرداختش موقع تحویله و زمانش رو همین‌جا هماهنگ می‌کنیم.' : 'Order #$no is placed; you pay on delivery.')
          : o.receiptAt != null
              ? (fa ? 'رسید سفارش #$no رسیده و منتظر بررسی مدیریت فروشگاهه 🙏' : 'The receipt for order #$no is being checked 🙏')
              : (fa ? 'سفارش #$no ثبت شده و منتظر واریز ${money(o.due, true)} و عکس رسیده.' : 'Order #$no is waiting for the payment and its receipt.'),
    };
  }

  static Future<void> _handle(AppState store, Conversation c, Message m) async {
    final fa = store.customerLang(c) != 'en';
    final cust = store.customer(c.customerId);
    await _see(store, c, m);
    final said = _words(m);
    final text = _norm(said);

    // «I want a person»: hand over at once, no AI needed
    if (wantsPerson(said)) {
      store.botSay(c, fa ? 'حتماً 🌸 گفتگو رو به همکارمون می‌سپارم، به‌زودی جواب می‌ده.' : 'Of course 🌸 A colleague will answer you shortly.');
      store.handToPeople(c, 'مشتری خواست با خود فروشنده صحبت کنه — گفتگو به تو سپرده شد', 'The customer asked for a person — handed to you');
      return;
    }

    // a summary is waiting: «yes» makes the order on the phone, «no» clears it
    final d = drafts[c.id];
    if (d != null && DateTime.now().difference(d.at) < draftLife) {
      if (!_wantsSummary.contains(c.id) && isYes(said)) {
        _place(store, c, d, fa);
        return;
      }
      if (_no.hasMatch(text)) {
        drafts.remove(c.id);
        _keepDrafts();
        report(store, 'gaveup', c, amount: totalOf(store, d), why: 'موقع تأیید سفارش گفت نمی‌خواد');
      }
    } else if (d != null) {
      drafts.remove(c.id);
      _keepDrafts();
    }

    // L11: «سفارشم کجاست؟»
    if (SellerRules.re('where').hasMatch(ProductFinder.digits(text).replaceAll('\u200c', ' ')) && drafts[c.id] == null) {
      final w = whereIs(store, c.customerId, fa);
      if (w != null) {
        _say(store, c, fa ? '$w\n\nسؤال دیگه‌ای هم بود در خدمتم 🌸' : w, fa);
        return;
      }
    }

    // S8: «واریز کردم» with no picture yet: ask for the receipt (no AI needed)
    final waitsPay = openOrder(store, c.customerId);
    if (waitsPay != null && waitsPay.payBy != 'cod' && waitsPay.receiptAt == null && _paidSaid.hasMatch(text)) {
      _say(store, c, fa ? 'ممنون 🙏 لطفاً عکس رسید رو همین‌جا بفرستید تا برای ثبت نهایی بره برای مدیریت فروشگاه.' : 'Thank you 🙏 Please send the receipt photo here so it goes to the shop’s management.', fa);
      return;
    }

    // S10 (21-12): no AI when it isn't worth it (free checks first)
    final skip = notWorth(store, c, m);
    if (skip != null) return;
    // the model: what to say, and what it thinks the customer wants
    if (!store.spendAi(feature: 'seller')) {
      // S29: no AI left: never silence
      store.handToPeople(c, 'سهم هوش مصنوعی تموم شده؛ فروشنده نتونست جواب بده — گفتگو به تو سپرده شد', 'No AI messages left — the seller couldn’t answer, handed to you');
      return;
    }
    final catalog = _catalog(store);
    final began = DateTime.now();
    ({String reply, Map<String, dynamic>? act, List<String> used, Map<String, String> memory, List<String> cut})? got;
    // S29: one more try, then you — the customer is never left with nothing
    for (var go = 0; go < 2 && got == null; go++) {
      if (go > 0) await Future<void>.delayed(const Duration(seconds: 3));
      try {
        got = await _think(store, c, cust, catalog, fa);
      } catch (_) {}
    }
    _aiToday++;
    final aiMs = DateTime.now().difference(began).inMilliseconds;
    _timing(m, began, aiMs, sent: got != null, why: got == null ? 'AI error' : (got.cut.isEmpty ? 'answered' : 'cut: ${got.cut.first}'));
    // you answered (or took the chat) while it was thinking: yours counts
    if (store.sellerPaused(c) || c.messages.any((x) => x.sender == Sender.me && x.at.isAfter(m.at))) return;
    if (got == null) {
      store.handToPeople(c, 'هوش مصنوعی جواب نداد — گفتگو به تو سپرده شد', 'The AI didn’t answer — handed to you');
      return;
    }
    final action = got.act;
    var reply = got.reply;
    if (fa) reply = faNumbers(reply);
    final used = got.used;
    if (got.memory.isNotEmpty) {
      cust.memory = {...cust.memory, ...got.memory};
      store.touch();
    }

    switch (action?['a']) {
      case 'ask':
        // L6: the customer waits for a true answer; you're asked once
        final q = '${action!['q'] ?? ''}'.trim();
        final p = catalog.where((e) => e.$1 == '${action['p'] ?? ''}').map((e) => e.$2).firstOrNull;
        _say(store, c, reply.isNotEmpty ? reply : (fa ? 'همین الان می‌پرسم و همین‌جا بهتون می‌گم 🌸' : 'Let me ask and tell you right here 🌸'), fa);
        askShop(store, c, q.isEmpty ? said : q, pid: p?.id ?? '');
        return;
      case 'wait':
        final w = catalog.where((e) => e.$1 == '${action!['p'] ?? ''}').map((e) => e.$2).firstOrNull;
        if (w != null) {
          final color = '${action!['color'] ?? ''}'.trim(), size = '${action['size'] ?? ''}'.trim();
          store.addToWaitlist(c, [w.name, color, size].where((x) => x.isNotEmpty).join(' '), productId: w.id, color: color, size: size);
          _say(store, c, reply.isNotEmpty ? reply : (fa ? 'حتماً 🌸 تا موجود شد همین‌جا خبرتون می‌کنم.' : 'Sure 🌸 I’ll tell you here when it’s back.'), fa);
          store.addSystemNote(c, '🔔 رفت تو لیست «خبرم کن»: ${w.name}${color.isEmpty ? '' : ' · $color'}${size.isEmpty ? '' : ' · ${faDigits(size)}'}', '🔔 On the waitlist: ${w.name}');
          return;
        }
      case 'change':
        _change(store, c, action!, catalog, reply, fa);
        return;
      case 'handoff':
        if (reply.isEmpty) reply = fa ? 'این رو از همکارم می‌پرسم و زود خبرت می‌کنم 🌸' : 'Let me check with a colleague — back to you soon 🌸';
        _say(store, c, reply, fa, used: used);
        store.handToPeople(c, 'فروشنده‌ی هوشمند جواب دقیق رو نداشت — گفتگو به تو سپرده شد', 'The smart seller didn’t have the answer — handed to you');
        return;
      case 'photo':
        // C22: the product's real photos — never «I'll send it» without sending
        final p = catalog.where((e) => e.$1 == (action!['p'] ?? '').toString()).map((e) => e.$2).firstOrNull;
        final paths = p == null ? const <String>[] : p.images.take(3).toList();
        if (paths.isEmpty) {
          _say(store, c, fa ? 'عکسش رو همکارم همین الان براتون می‌فرسته 🌸' : 'A colleague will send you its photo right away 🌸', fa);
          store.handToPeople(c, 'مشتری عکس خواست و این محصول عکس نداره — گفتگو به تو سپرده شد', 'The customer asked for a photo the product doesn’t have — handed to you');
          return;
        }
        for (final path in paths) {
          store.botPhoto(c, path);
        }
        if (reply.isNotEmpty) _say(store, c, reply, fa);
        return;
      case 'address':
        // read on the phone; the model only said «this message is the address»
        store.saveAddressFrom(cust, said);
        if (_wantsSummary.contains(c.id) && drafts[c.id] != null && _missing(store, cust, drafts[c.id]).isEmpty) {
          _wantsSummary.remove(c.id);
          _keepDrafts();
          if (reply.isNotEmpty) _say(store, c, reply, fa);
          _say(store, c, summaryText(store, drafts[c.id]!, cust, fa), fa);
          return;
        }
      case 'summary':
        final draft = draftFrom(store, action!, catalog);
        if (draft == null || draft.lines.isEmpty) {
          _say(store, c, fa ? 'ببخشید، این مورد الان موجود نیست یا دقیق پیداش نکردم. رنگ و سایزی که می‌خواید رو دوباره بگید؟' : 'Sorry, that one isn’t in stock or I couldn’t find it exactly. Which color and size would you like?', fa);
          return;
        }
        drafts[c.id] = draft;
        _wantsSummary.remove(c.id);
        final miss = _missing(store, cust, draft);
        if (miss.isNotEmpty) _wantsSummary.add(c.id);
        _keepDrafts();
        if (miss.isNotEmpty) {
          _say(store, c, fa ? 'برای ثبت سفارش ${miss.join(' و ')} رو بفرستید لطفاً 🌸' : 'To place the order, please send your ${miss.join(' and ')} 🌸', fa);
          return;
        }
        if (reply.isNotEmpty) _say(store, c, reply, fa);
        _say(store, c, summaryText(store, draft, cust, fa), fa);
        return;
    }
    if (reply.isNotEmpty) _say(store, c, reply, fa, used: used);
  }

  /// C26 (19-12): «this is automatic» only when the shop turned it on (once a month per chat).
  static void _say(AppState store, Conversation c, String text, bool fa, {List<String>? used}) {
    if (!store.settings.salesTell) {
      store.botSay(c, text, used: used);
      return;
    }
    final month = DateTime.now().subtract(const Duration(days: 30));
    final told = c.messages.any((x) => x.sender == Sender.bot && x.at.isAfter(month));
    store.botSay(
        c,
        told
            ? text
            : '$text\n\n${fa ? '(این پاسخ خودکاره؛ هر وقت خواستید بنویسید «اپراتور» تا خود فروشنده جواب بده.)' : '(This is an automatic reply — write “operator” any time to talk to the shop.)'}');
  }

  static List<String> _missing(AppState store, Customer c, SaleDraft? d) {
    return [
      if (!RegExp(r'09\d{9}').hasMatch(c.phone.replaceAllMapped(RegExp('[۰-۹]'), (m) => '${'۰۱۲۳۴۵۶۷۸۹'.indexOf(m[0]!)}'))) 'شماره‌ی موبایل',
      if (!(d != null && inPerson(store, d)) && c.address.trim().length < 10) 'آدرس کامل (با کد پستی اگه دارید)',
    ];
  }

  // ───────────────────────── what the model sees ─────────────────────────

  /// L1 (24-12): every product the shop sells (it used to be the first forty). Short ids (P1…);
  /// [ProductFinder] picks the ones a customer's words are about.
  static const maxProducts = 500;
  static List<(String, SiteProduct)> _catalog(AppState store) {
    final l = store.products.where((p) => p.active && p.price > 0).take(maxProducts).toList();
    return [for (var i = 0; i < l.length; i++) ('P${i + 1}', l[i])];
  }

  static FindItem _item(String id, SiteProduct p) => FindItem(
        id: id,
        name: p.name,
        category: p.category,
        colors: [for (final x in p.colors) x.name],
        sizes: p.sizes,
        description: p.description,
        price: p.price,
        inStock: p.inStock,
      );

  /// What the shop answered once, as F1, F2…: about these products, or close to what was asked.
  static Map<String, Map<String, dynamic>> _answers(AppState store, Set<String> pids, String asked) {
    final out = <String, Map<String, dynamic>>{};
    final all = store.settings.sellerAnswers;
    final q = ProductFinder.tokens(asked);
    for (var i = 0; i < all.length && out.length < 12; i++) {
      final near = ProductFinder.tokens('${all[i]['q']}').fold<double>(0, (a, w) => a + q.fold<double>(0, (b, x) => max(b, ProductFinder.match(w, x))));
      if (near < 1 && !pids.contains('${all[i]['pid'] ?? ''}') && all.length > 12) continue;
      out['F${i + 1}'] = all[i];
    }
    return out;
  }

  /// What this customer bought before, in a few words.
  static String boughtBefore(AppState store, String customerId) {
    final l = store.ordersOf(customerId).where((o) => o.status.isRevenue).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return [for (final o in l.take(3)) ...o.items.take(2).map((i) => i.show(true))].take(4).join('، ');
  }

  /// The question for the model, what its answer may say, and what F1 / P3 stand for.
  static ({String prompt, GuardFacts facts, Map<String, String> names}) _ask(AppState store, Conversation c, Customer cust, List<(String, SiteProduct)> catalog, bool fa, {String fix = ''}) {
    final s = store.settings;
    final msgs = c.messages.where((m) => !m.service && m.sender != Sender.system).toList();
    final last = msgs.sublist(max(0, msgs.length - 16));
    var secret = 0; // «رمزش چیه؟»: the short answer after it may be one
    final talk = last.map((m) {
      final who = m.mine ? 'فروشنده' : 'مشتری';
      var body = m.kind == MsgKind.text || _seen.containsKey(m.id) ? _words(m).replaceAll('\n', ' ') : (m.kind == MsgKind.photo ? '[عکس]' : m.kind == MsgKind.voice ? '[ویس]' : '[${m.kind.name}]');
      // L4: about one of your own posts: its caption says which product
      final cap = m.mine || m.link == null ? '' : _postWords(m.link!);
      if (cap.isNotEmpty) body = '[پست: $cap] $body';
      // yours too: the payment message has your card number
      final about = PrivateWords.about(body);
      body = AiPrivacy.redact(body, after: secret > 0);
      secret = about ? 3 : secret - 1;
      return '$who: ${body.length > 400 ? '${body.substring(0, 400)}…' : body}';
    }).join('\n');
    final draft = drafts[c.id];
    final order = openOrder(store, c.customerId);
    final keep = {for (final i in [...?draft?.lines, ...?order?.items]) i.productId};
    // what was said lately, the newest first and strongest
    final lately = <(String, double)>[];
    var w = 1.0;
    for (final m in last.reversed.take(8)) {
      lately.add(('${m.link == null || m.mine ? '' : '${_postWords(m.link!)} '}${_words(m)}', m.mine ? w * 0.4 : w));
      if (!m.mine) w *= 0.55;
    }
    final by = {for (final e in catalog) e.$1: e.$2};
    final pick = ProductFinder.pick([for (final e in catalog) _item(e.$1, e.$2)], lately, keep: {for (final e in catalog) if (keep.contains(e.$2.id)) e.$1});
    final products = pick.list.map((x) {
      final p = by[x.id]!;
      final vs = p.variants.where((v) => p.stockOf(v.$1, v.$2) > 0).map((v) {
        final name = [v.$1, v.$2].where((x) => x.isNotEmpty).join(' ');
        // C23: the model only learns «in stock», never how many
        return name.isEmpty ? 'تک' : name;
      }).toList();
      return '${x.id} | ${p.name} | ${p.price} تومان | ${vs.isEmpty ? 'ناموجود' : 'موجود: ${vs.join('، ')}'} | ${p.images.isEmpty ? 'عکس نداره' : 'عکس داره'}${p.pickup ? ' | تحویل حضوری' : ''}';
    }).join('\n');
    String desc(SiteProduct p) {
      final d = p.description.trim().replaceAll(RegExp(r'\s+'), ' ');
      return d.length > 1200 ? d.substring(0, 1200) : d;
    }

    final details = [for (final x in pick.about) if (desc(by[x.id]!).isNotEmpty) '${x.id} (${x.name}): ${desc(by[x.id]!)}'].join('\n');
    var ships = s.shipMethods.map((e) => '${e.id}: ${e.price} تومان${e.time.trim().isEmpty ? '' : ' (${e.time.trim()})'}').join('، ');
    if (ships.isNotEmpty && s.freeShipOver > 0) ships += ' — ارسال رایگان بالای ${s.freeShipOver} تومان';
    final asked = msgs.where((m) => !m.mine).lastOrNull;
    final ans = _answers(store, {for (final x in pick.about) by[x.id]!.id}, asked == null ? '' : _words(asked));
    final answers = ans.entries.map((e) => '${e.key}: ${'${e.value['q'] ?? ''}'.isEmpty ? '' : '${e.value['q']} → '}${e.value['a']}').join('\n');
    final facts = s.shopFactsFa();
    final where = whereIs(store, c.customerId, true) ?? '';
    final state = [
      'از مشتری داریم: ${[if (cust.phone.isNotEmpty) 'شماره', if (cust.address.trim().length >= 10) 'آدرس'].join(' و ').ifEmpty('هیچی')}.',
      if (draft != null) 'یه خلاصه‌ی سفارش براش فرستاده شده و منتظر «تأیید» اونه.',
      if (order != null) 'سفارش باز: #${order.number}، ${order.total} تومان${order.isDeposit ? ' (بیعانه ${order.due} تومان)' : ''}، شامل ${order.items.map((i) => i.show(true)).join('، ')}. دوباره ثبتش نکن.',
      if (where.isNotEmpty) 'آخرین سفارشش: ${where.replaceAll('\n', ' ')} اگه پرسید، همین رو بگو.',
    ].join(' ');
    // C21: greet only in the first reply of a chat
    final greeted = c.messages.any((x) => x.sender == Sender.bot || x.sender == Sender.me);
    final prompt = SellerRules.prompt(
      store: s.storeName,
      channel: c.channel.nameFa,
      maxOff: s.salesMaxOff,
      tone: s.salesTone,
      style: s.salesStyle,
      greeted: greeted,
      pair: s.salesPair && order == null,
      paired: cust.memory['paired'] != null,
      actions: ['summary', 'address', 'photo', 'ask', 'wait', if (order != null) 'change', 'handoff'],
      products: products,
      details: details,
      more: pick.more,
      ships: ships,
      facts: facts,
      answers: answers,
      about: SellerMemory.line(cust.memory, bought: boughtBefore(store, c.customerId)),
      state: state,
      talk: talk,
      fix: fix,
    );
    return (
      prompt: prompt,
      facts: GuardFacts(
        prices: [for (final x in pick.list) ...[by[x.id]!.price, if (by[x.id]!.comparePrice > 0) by[x.id]!.comparePrice]],
        ships: [for (final e in s.shipMethods) e.price],
        totals: [
          if (order != null) ...[order.total, order.due, order.total - order.due, for (final i in order.items) i.price],
          if (draft != null) totalOf(store, draft),
        ],
        maxOff: s.salesMaxOff,
        freeOver: s.freeShipOver,
        text: [facts, ships, answers, where, for (final x in pick.list) x.name, details].join('\n'),
      ),
      names: {for (final x in pick.list) x.id: x.name, for (final e in ans.entries) e.key: '«${e.value['a']}»'},
    );
  }

  /// The caption of one of your posts, when the app has it (from the page list).
  static String _postWords(String link) {
    final id = RegExp(r'/(?:p|reel|tv)/([^/?]+)').firstMatch(link)?[1];
    if (id == null) return '';
    for (final p in SocialApi.lastMedia?.posts ?? const <SocialMedia>[]) {
      if (p.permalink?.contains(id) ?? false) {
        final t = p.caption.replaceAll(RegExp(r'\s+'), ' ').trim();
        return t.length > 90 ? t.substring(0, 90) : t;
      }
    }
    return '';
  }

  /// L13 (24-12): the model's answer, checked: a price or a promise the shop never gave is written
  /// again once; what still isn't true is cut out, and with nothing left the chat is yours.
  static Future<({String reply, Map<String, dynamic>? act, List<String> used, Map<String, String> memory, List<String> cut})?> _think(
      AppState store, Conversation c, Customer cust, List<(String, SiteProduct)> catalog, bool fa) async {
    var fix = '';
    for (var go = 0;; go++) {
      final q = _ask(store, c, cust, catalog, fa, fix: fix);
      final j = await Server.call('POST', '/assistant/chat', body: {
        'task': 'write',
        'lang': fa ? 'fa' : 'en',
        'mode': 'chat',
        'feature': 'seller',
        'messages': [
          {'role': 'user', 'content': q.prompt},
        ],
      }, wait: const Duration(seconds: 45));
      final out = ((j['message'] as Map?)?['content'] ?? '').toString().trim();
      if (out.isEmpty) return null;
      final (say, act) = parseReply(out);
      // «as an AI I can't…» is never sent to a customer: the chat is yours
      if (say.isNotEmpty && AiAnswer.refused(say)) return (reply: '', act: {'a': 'handoff'}, used: const <String>[], memory: const <String, String>{}, cut: const <String>[]);
      final extra = parseExtra(out);
      final bad = ReplyGuard.check(say, q.facts);
      final used = [for (final u in extra.used) if (q.names[u] != null) q.names[u]!];
      if (bad.isEmpty) return (reply: say, act: act, used: used, memory: extra.memory, cut: const <String>[]);
      if (go == 0 && store.spendAi(feature: 'seller')) {
        fix = ReplyGuard.retry(bad);
        continue;
      }
      final left = ReplyGuard.strip(say, q.facts);
      return (reply: left, act: act ?? (left.isEmpty ? {'a': 'handoff'} : null), used: used, memory: extra.memory, cut: bad);
    }
  }

  /// «used» and «remember» of the answer.
  static ({List<String> used, Map<String, String> memory}) parseExtra(String out) {
    try {
      final m = RegExp(r'\{[\s\S]*\}').firstMatch(out);
      final j = m == null ? null : jsonDecode(m[0]!);
      if (j is Map) {
        return (used: [for (final x in (j['used'] is List ? j['used'] as List : const [])) '$x'].take(6).toList(), memory: SellerMemory.clean(j['remember']));
      }
    } catch (_) {}
    return (used: const [], memory: const {});
  }

  // ───────────── L6 (24-12): asked once, known for good ─────────────

  static void askShop(AppState store, Conversation c, String q, {String pid = ''}) {
    final text = q.length > 160 ? q.substring(0, 160) : q;
    store.updateSettings((s) {
      if (!s.sellerAsks.any((a) => a['conv'] == c.id && a['q'] == text)) {
        SellerLog.add('ask', conv: c.id, why: text);
        s.sellerAsks = [...s.sellerAsks, {'id': 'a${DateTime.now().millisecondsSinceEpoch}', 'q': text, 'pid': pid, 'conv': c.id, 'at': DateTime.now().toIso8601String()}];
        if (s.sellerAsks.length > 60) s.sellerAsks = s.sellerAsks.sublist(s.sellerAsks.length - 60);
      }
    });
    store.handToPeople(c, 'سؤالی که جوابش رو نداشتم: «$text» — یه بار جواب بده، برای همه یادم می‌مونه', 'A question I couldn’t answer: “$text” — answer once and I’ll know it for everyone');
  }

  /// Your answer: kept for everyone after, and sent to whoever asked (on Instagram only inside
  /// its 24 hours: the messenger's own rule).
  static int answerAsk(AppState store, Map<String, dynamic> ask, String answer) {
    final a = answer.trim();
    if (a.isEmpty) return 0;
    final same = store.settings.sellerAsks.where((x) => x['id'] == ask['id'] || (x['q'] == ask['q'] && x['pid'] == ask['pid'])).toList();
    learn(store, '${ask['q']}', a, pid: '${ask['pid'] ?? ''}');
    var told = 0;
    for (final x in same) {
      final c = store.conversation('${x['conv']}');
      final asked = c?.lastFromCustomer;
      if (c == null || asked == null || DateTime.now().difference(asked.at).inHours >= 23) continue;
      c.handedAt = null;
      store.botSay(c, store.settings.salesTone == 'formal' ? 'درباره‌ی سؤالتان: $a' : 'درباره‌ی سؤالتون پرسیدم: $a 🌸', used: ['«$a»']);
      final ad = store.hub.adapterFor(c.channel);
      if (ad is SocialAdapter) unawaited(Server.call('POST', '/seller/answer', body: {'conv': ad.convOf(c)}).then((_) {}, onError: (_) {}));
      told++;
    }
    store.updateSettings((s) => s.sellerAsks = [for (final x in s.sellerAsks) if (!same.contains(x)) x]);
    unawaited(syncPack(store));
    return told;
  }

  /// One more thing it knows (also from «این جواب غلط بود»: the right answer takes the wrong one's place).
  static void learn(AppState store, String q, String a, {String pid = ''}) => store.updateSettings((s) {
        final l = [for (final x in s.sellerAnswers) if (!(x['q'] == q && x['pid'] == pid)) x];
        l.insert(0, {'id': 'f${DateTime.now().millisecondsSinceEpoch}', 'q': q.length > 160 ? q.substring(0, 160) : q, 'a': a.length > 400 ? a.substring(0, 400) : a, 'pid': pid, 'at': DateTime.now().toIso8601String()});
        s.sellerAnswers = l.take(200).toList();
      });

  // ───────────── L7 (24-12): it talks like the shop ─────────────

  /// From your own last answers (private parts masked): how you talk, in two lines. Only that line
  /// is kept and used; you see it and can change it. Null = not enough of your answers here.
  static Future<String?> learnStyle(AppState store) async {
    final mine = <String>[];
    for (final c in store.sortedConversations.where((c) => c.isPrivate && !c.personal && c.kind != 'saved')) {
      for (final m in c.messages.reversed) {
        if (m.sender != Sender.me || m.kind != MsgKind.text) continue;
        final t = AiPrivacy.redact(m.text.replaceAll(RegExp(r'\s+'), ' ').trim());
        if (t.length < 12 || t.contains('[') || RegExp(r'https?://').hasMatch(t)) continue;
        mine.add(t.length > 160 ? t.substring(0, 160) : t);
        if (mine.length >= 50) break;
      }
      if (mine.length >= 50) break;
    }
    if (mine.length < 8) return null;
    if (!store.spendAi(feature: 'seller')) throw ApiError(402, 'no_ai', store.isFa ? 'سهم هوش مصنوعی این ماه تموم شده' : 'You’re out of AI this month');
    final j = await Server.call('POST', '/assistant/chat', body: {
      'task': 'write',
      'feature': 'seller',
      'lang': 'fa',
      'mode': 'chat',
      'messages': [
        {
          'role': 'user',
          'content': 'این‌ها جواب‌های خود صاحب یه فروشگاه به مشتری‌هاشه:\n${mine.map((x) => '- $x').join('\n')}\n\n'
              'در حداکثر دو جمله‌ی فارسی بگو چطور حرف می‌زنه تا یکی دیگه هم بتونه همون‌طور بنویسه: صمیمی یا رسمی، کوتاه یا بلند، چطور صدا می‌زنه، چه تکیه‌کلام و ایموجی‌ای داره. '
              'فقط لحن؛ هیچ قیمت، محصول، اسم، قول یا اطلاعاتی ننویس. فقط همون دو جمله.',
        },
      ],
    }, wait: const Duration(seconds: 45));
    var t = ((j['message'] as Map?)?['content'] ?? '').toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    // tone only: nothing with a number in it is a tone
    if (t.isEmpty || RegExp(r'[0-9۰-۹]{3,}').hasMatch(t)) return null;
    if (t.length > 400) t = t.substring(0, 400);
    return t;
  }

  // ───────────── L10 (24-12): changing an order nobody has paid yet ─────────────

  static void _change(AppState store, Conversation c, Map<String, dynamic> a, List<(String, SiteProduct)> catalog, String reply, bool fa) {
    final o = openOrder(store, c.customerId);
    if (o == null || o.receiptAt != null || _maybePaid(store, o)) {
      _say(store, c, fa ? 'چشم، همکارم همین‌جا براتون درستش می‌کنه 🌸' : 'Sure, a colleague will sort it out here 🌸', fa);
      store.handToPeople(c, 'مشتری می‌خواد سفارشش عوض بشه و شاید پول داده — خودت ببین', 'The customer wants the order changed and may have paid — please look');
      return;
    }
    if (a['cancel'] == true) {
      store.setOrderStatus(o, OrderStatus.canceled);
      if (!store.settings.orderNotify) _say(store, c, fa ? 'سفارشتون لغو شد 🌸 هر وقت خواستید در خدمتم.' : 'Your order is cancelled 🌸', fa);
      store.addSystemNote(c, '🤖 مشتری خواست سفارش #${num2(o.number, true)} لغو بشه؛ لغوش کردم', '🤖 The customer cancelled order #${o.number}');
      return;
    }
    // what it holds now counts as free for its own change
    final held = {for (final i in o.items) SiteProduct.vKey(i.color, i.size) + i.productId: i.qty};
    final d = draftFrom(store, {...a, 'ship': a['ship'] ?? o.shipMethod}, catalog, held: held);
    if (d == null || d.lines.isEmpty) {
      _say(store, c, fa ? 'این مورد الان موجود نیست؛ سفارشتون همون قبلی می‌مونه. رنگ یا سایز دیگه‌ای می‌خواید؟' : 'That one isn’t in stock; your order stays as it was. Another colour or size?', fa);
      return;
    }
    final items = d.lines.fold<int>(0, (x, i) => x + i.price * i.qty);
    final before = o.itemsTotal == 0 ? 0 : (o.discount * 100 / o.itemsTotal).round();
    final off = (items * min(before, store.settings.salesMaxOff) / 100).round();
    final free = store.settings.freeShipOver > 0 && items - off >= store.settings.freeShipOver;
    final here = inPerson(store, d);
    store.changeOrder(o, d.lines, shipFee: here || free ? 0 : d.shipFee, discount: off, shipMethod: here ? '' : d.ship);
    if (here && store.settings.salesInPerson != 'cod') o.dueNow = depositOf(store, o.total);
    store.touch();
    _say(
        store,
        c,
        fa
            ? 'سفارش #${num2(o.number, true)} عوض شد ✅\n${d.lines.map((i) => '• ${i.show(true)} × ${num2(i.qty, true)} — ${money(i.price * i.qty, true)}').join('\n')}\n${o.payBy == 'cod' ? 'جمع: ${money(o.total, true)} (موقع تحویل)' : 'مبلغ قابل پرداخت: ${money(o.due, true)} (به همون کارت)'}'
            : 'Order #${o.number} is changed ✅\n${d.lines.map((i) => '• ${i.show(false)} × ${i.qty}').join('\n')}\nTo pay: ${money(o.due, false)}',
        fa);
    store.addSystemNote(c, '🤖 به خواست مشتری، سفارش #${num2(o.number, true)} عوض شد', '🤖 Order #${o.number} was changed as the customer asked');
  }

  /// This customer's order from the smart seller that isn't paid yet (newest first).
  static Order? openOrder(AppState store, String customerId) {
    final l = store.ordersOf(customerId).where((o) => o.byAi && o.status == OrderStatus.pending).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return l.firstOrNull;
  }

  /// C20 (19-12): the model answers {"reply": …, "action": …}; only «reply» goes to the customer.
  /// Old «text … \nACTION {json}» answers still work. Its own thinking («مشتری می‌پرسه…») and
  /// stock counts are dropped.
  static (String, Map<String, dynamic>?) parseReply(String out) {
    var raw = out.trim().replaceAll(RegExp(r'^```(?:json)?\s*|\s*```$'), '').trim();
    Map<String, dynamic>? j;
    try {
      final d = jsonDecode(raw);
      if (d is Map) j = Map<String, dynamic>.from(d);
    } catch (_) {
      final m = RegExp(r'\{[\s\S]*\}').firstMatch(raw);
      if (m != null && raw.trimLeft().startsWith('{')) {
        try {
          final d = jsonDecode(m[0]!);
          if (d is Map) j = Map<String, dynamic>.from(d);
        } catch (_) {}
      }
    }
    if (j != null && (j.containsKey('reply') || j.containsKey('action'))) {
      final act = j['action'];
      return (clean((j['reply'] ?? '').toString()), act is Map && act['a'] != null ? Map<String, dynamic>.from(act) : null);
    }
    final m = RegExp(r'ACTION\s*:?\s*(\{[\s\S]*\})\s*$').firstMatch(raw);
    if (m == null) return (clean(raw.replaceAll(RegExp(r'ACTION.*$', multiLine: true), '').trim()), null);
    Map<String, dynamic>? a;
    try {
      a = Map<String, dynamic>.from(jsonDecode(m[1]!) as Map);
    } catch (_) {}
    return (clean(raw.substring(0, m.start).trim()), a);
  }

  static final _aboutThem = RegExp(r'(^|\s)(مشتری|کاربر)\s*(می‌|می|ن)?(پرسه|خواد|گفته|میگه|می‌گه)|سؤال می‌پرسم|سوال می‌پرسم|^\s*(فکر|تحلیل|یادداشت)\s*:');
  static final _count = RegExp(r'\s*[(（]\s*[0-9۰-۹]+\s*(عدد|تا|دونه|جفت)\s*[)）]');

  /// Lines where the model talks ABOUT the customer are dropped; «(۳ عدد)» counts too.
  static String clean(String t) {
    final keep = t.split('\n').where((l) => !_aboutThem.hasMatch(l)).join('\n');
    return keep.replaceAll(_count, '').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  // ───────────────────────── checked on the phone ─────────────────────────

  /// The model's suggestion → items that really exist and are in stock, at their real prices.
  static SaleDraft? draftFrom(AppState store, Map<String, dynamic> a, List<(String, SiteProduct)> catalog, {Map<String, int> held = const {}}) {
    final byId = {for (final e in catalog) e.$1: e.$2};
    final lines = <OrderItem>[];
    for (final raw in (a['items'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final p = byId[(raw['p'] ?? '').toString()];
      if (p == null || !p.active) return null;
      final qty = ((raw['qty'] as num?)?.toInt() ?? 1).clamp(1, 20).toInt();
      final v = _variant(p, (raw['color'] ?? '').toString(), (raw['size'] ?? '').toString());
      if (v == null || p.stockOf(v.$1, v.$2) + (held[SiteProduct.vKey(v.$1, v.$2) + p.id] ?? 0) < qty) return null;
      lines.add(OrderItem(productId: p.id, name: p.name, nameEn: p.name, price: p.price, qty: qty, color: v.$1, size: v.$2, cost: p.cost));
    }
    final s = store.settings;
    final ship = s.shipMethods.where((e) => e.id == (a['ship'] ?? '').toString()).firstOrNull ?? s.shipMethods.firstOrNull;
    final off = ((a['off'] as num?)?.toInt() ?? 0).clamp(0, s.salesMaxOff).toInt();
    return SaleDraft(lines, ship?.id ?? '', ship?.price ?? 0, off);
  }

  /// The variant the customer meant ('' color/size when the product has none). Loose match:
  /// «۳۸» = «38», «کرمی» ≈ «کرم».
  static (String, String)? _variant(SiteProduct p, String color, String size) {
    String n(String s) => s.trim().toLowerCase().replaceAllMapped(RegExp('[۰-۹]'), (m) => '${'۰۱۲۳۴۵۶۷۸۹'.indexOf(m[0]!)}');
    bool like(String a, String b) => n(a) == n(b) || (n(a).isNotEmpty && n(b).isNotEmpty && (n(a).startsWith(n(b)) || n(b).startsWith(n(a))));
    final opts = p.variants.where((v) => (p.colors.isEmpty || like(v.$1, color)) && (p.sizes.isEmpty || like(v.$2, size))).toList();
    if (opts.length == 1) return opts.first;
    // only one variant in stock and the customer didn't say: that one
    if (opts.isEmpty && color.isEmpty && size.isEmpty) {
      final inStock = p.variants.where((v) => p.stockOf(v.$1, v.$2) > 0).toList();
      if (inStock.length == 1) return inStock.first;
    }
    return null;
  }

  static int totalOf(AppState store, SaleDraft d) {
    final items = d.lines.fold<int>(0, (a, i) => a + i.price * i.qty);
    final off = (items * d.off / 100).round();
    final free = store.settings.freeShipOver > 0 && items - off >= store.settings.freeShipOver;
    return items - off + (free || inPerson(store, d) ? 0 : d.shipFee);
  }

  /// Written on the phone from real prices — the model never writes a total.
  static String summaryText(AppState store, SaleDraft d, Customer cust, bool fa) {
    final items = d.lines.fold<int>(0, (a, i) => a + i.price * i.qty);
    final off = (items * d.off / 100).round();
    final free = store.settings.freeShipOver > 0 && items - off >= store.settings.freeShipOver;
    final b = StringBuffer(fa ? '🧾 خلاصه‌ی سفارشت:\n' : '🧾 Your order:\n');
    for (final i in d.lines) {
      b.writeln('• ${i.show(fa)} × ${num2(i.qty, fa)} — ${money(i.price * i.qty, fa)}');
    }
    if (off > 0) b.writeln(fa ? 'تخفیف: ${money(off, fa)}' : 'Discount: ${money(off, fa)}');
    final here = inPerson(store, d);
    if (here) {
      b.writeln(fa ? 'تحویل: حضوری' : 'Handover: in person');
    } else if (d.ship.isNotEmpty || d.shipFee > 0) {
      b.writeln(fa ? 'ارسال: ${free ? 'رایگان' : money(d.shipFee, fa)}' : 'Shipping: ${free ? 'free' : money(d.shipFee, fa)}');
    }
    b.writeln(fa ? 'جمع: ${money(totalOf(store, d), fa)}' : 'Total: ${money(totalOf(store, d), fa)}');
    if (here) {
      final total = totalOf(store, d), due = depositOf(store, total);
      b.writeln(store.settings.salesInPerson == 'cod'
          ? (fa ? 'پرداخت: موقع تحویل' : 'Payment: on delivery')
          : (fa ? 'بیعانه: ${money(due, true)} (بقیه، ${money(total - due, true)}، موقع تحویل)' : 'Deposit: ${money(due, false)} (the rest, ${money(total - due, false)}, on delivery)'));
    }
    b.write(fa ? '\nاگه درسته بنویسید «تأیید» تا ثبتش کنم 🌸' : '\nIf it’s right, write “confirm” and I’ll place it 🌸');
    return b.toString();
  }

  /// «تأیید»: the order is made on the phone, its stock held, and card-to-card is asked for.
  static void _place(AppState store, Conversation c, SaleDraft d, bool fa) {
    drafts.remove(c.id);
    _keepDrafts();
    // stock again: someone else may have bought the last one meanwhile
    for (final i in d.lines) {
      final p = store.productById(i.productId);
      if (p == null || !p.active || p.stockOf(i.color, i.size) < i.qty) {
        _say(store, c, fa ? 'ببخشید 🙏 ${i.show(true)} همین الان تموم شد. می‌خواید چیز دیگه‌ای جاش ببینید؟' : 'Sorry 🙏 ${i.show(false)} just ran out. Would you like something else instead?', fa);
        return;
      }
    }
    final s = store.settings;
    final items = d.lines.fold<int>(0, (a, i) => a + i.price * i.qty);
    final off = (items * d.off / 100).round();
    final free = s.freeShipOver > 0 && items - off >= s.freeShipOver;
    final here = inPerson(store, d);
    final o = store.createOrder(c.customerId, d.lines, shipFee: here || free ? 0 : d.shipFee, discount: off, shipMethod: here ? '' : d.ship)
      ..by = 'ai'
      ..payBy = here && s.salesInPerson == 'cod' ? 'cod' : 'card';
    if (here && s.salesInPerson != 'cod') o.dueNow = depositOf(store, o.total);
    if (here) o.note = o.payBy == 'cod' ? 'تحویل حضوری · پرداخت موقع تحویل' : 'تحویل حضوری · بیعانه ${money(o.dueNow, true)}، بقیه ${money(o.total - o.dueNow, true)} موقع تحویل';
    final cust = store.customer(c.customerId);
    store.setShipping(o, name: cust.show(true), phone: cust.phone, address: cust.address, postal: cust.postal);
    // L9: once per purchase: the next one may have its own matching product
    if (cust.memory.containsKey('paired')) cust.memory = {...cust.memory}..remove('paired');
    final no = num2(o.number, fa);
    report(store, 'placed', c, order: o);
    if (o.payBy == 'cod') {
      _say(store, c, fa ? 'سفارشتون با شماره‌ی #$no ثبت شد ✅ مبلغ ${money(o.total, true)} رو موقع تحویل پرداخت می‌کنید. برای هماهنگی زمان تحویل همین‌جا خبرتون می‌کنیم.' : 'Your order #$no is placed ✅ You pay ${money(o.total, false)} on delivery. We’ll arrange the time here.', fa);
      store.addSystemNote(c, '🤖 فروشنده‌ی هوشمند سفارش حضوری #$no رو ثبت کرد — زمان تحویل رو هماهنگ کن', '🤖 The smart seller placed in-person order #${o.number} — arrange the handover');
      pushSale(store, c);
      return;
    }
    if (s.cardNumber.trim().isEmpty) {
      _say(store, c, fa ? 'سفارشتون با شماره‌ی #$no ثبت شد ✅ روش پرداخت رو همکارم همین‌جا براتون می‌فرسته.' : 'Your order #$no is placed ✅ A colleague will send you how to pay.', fa);
      store.handToPeople(c, 'سفارش #$no ثبت شد ولی شماره کارت توی تنظیمات نیست — روش پرداخت رو بفرست', 'Order #${o.number} placed but no card number in Settings — send how to pay');
      return;
    }
    final card = s.cardNumber.replaceAll(RegExp(r'\s'), '');
    final grouped = [for (var i = 0; i < card.length; i += 4) card.substring(i, min(i + 4, card.length))].join(' ');
    _say(
        store,
        c,
        fa
            ? 'سفارشتون با شماره‌ی #$no ثبت شد ✅\n${o.isDeposit ? 'بیعانه‌ی قابل پرداخت: ${money(o.due, true)}\nبقیه موقع تحویل: ${money(o.total - o.due, true)}' : 'مبلغ قابل پرداخت: ${money(o.total, true)}'}\nشماره کارت: ${faDigits(grouped)}${s.cardHolder.trim().isEmpty ? '' : '\nبه نام: ${s.cardHolder.trim()}'}\n\nبعد از واریز، عکس رسید رو همین‌جا بفرستید. سفارشتون تا ${num2(s.salesHoldHours, true)} ساعت نگه داشته می‌شه.'
            : 'Your order #$no is placed ✅\n${o.isDeposit ? 'Deposit' : 'Amount'}: ${money(o.due, false)}\nCard: $grouped${s.cardHolder.trim().isEmpty ? '' : '\nName: ${s.cardHolder.trim()}'}\n\nAfter paying, send the receipt photo here. We hold it for ${s.salesHoldHours} hours.',
        fa);
    store.addSystemNote(c, '🤖 فروشنده‌ی هوشمند سفارش #$no رو ثبت کرد (منتظر پرداخت، موجودی کنار گذاشته شد)', '🤖 The smart seller placed order #${o.number} (awaiting payment, stock held)');
    pushSale(store, c);
  }

  // ───────────────────────── the receipt ─────────────────────────

  /// A receipt photo for one of the smart seller's orders: noted on the order, the customer is
  /// told it waits for the shop. Never marks it paid.
  static void gotReceipt(AppState store, Conversation c, Message m, Order o, ReceiptInfo info) {
    if (!o.byAi || o.payBy == 'cod' || o.status != OrderStatus.pending || o.receiptAt != null) return;
    o.receiptAt = DateTime.now();
    o.receiptAmount = info.amount ?? 0;
    o.receiptDate = info.date;
    o.receiptCard = info.card;
    if ((info.tracking ?? '').isNotEmpty && o.payRef.isEmpty) o.payRef = info.tracking!;
    final p = m.localPath == null ? null : Media.resolve(m.localPath!);
    if (p != null && o.receipt.isEmpty) o.receipt = p;
    store.touch();
    // S9: the same tracking number on another order: only you're told, before you confirm
    final seen = o.payRef.isEmpty ? null : store.receiptSeenBefore(ref: o.payRef, orderId: o.id);
    if (seen != null) {
      store.addSystemNote(c, '⚠️ شماره‌ی پیگیری این رسید قبلاً روی سفارش #${num2(seen.number, true)} هم بوده؛ قبل از تأیید حسابت رو ببین', '⚠️ This receipt’s tracking number was already on order #${seen.number} — check your account before confirming');
    }
    pushSale(store, c);
    report(store, 'receipt', c, order: o);
    if (!store.settings.salesAgent) return;
    final fa = store.customerLang(c) != 'en';
    // S1 / S3: read or not, it goes to the shop's list — said only now that it's there
    store.botSay(
        c,
        info.isEmpty
            ? (fa ? 'عکستون برای بررسی و ثبت نهایی سفارش #${num2(o.number, true)} ارسال شد برای مدیریت فروشگاه 🙏 نتیجه رو همین‌جا بهتون می‌گم.' : 'Your picture went to the shop’s management to check and complete order #${o.number} 🙏 We’ll tell you here.')
            : (fa ? 'رسیدتون برای ثبت نهایی سفارش #${num2(o.number, true)} ارسال شد برای مدیریت فروشگاه 🙏 نتیجه رو همین‌جا بهتون می‌گم.' : 'Your receipt for order #${o.number} went to the shop’s management for the final check 🙏 We’ll tell you here.'));
  }

  /// Receipts of the smart seller's orders waiting for you (oldest first).
  static List<Order> toConfirm(AppState store) =>
      store.orders.where((o) => o.status == OrderStatus.pending && o.receiptAt != null).toList()..sort((a, b) => a.receiptAt!.compareTo(b.receiptAt!));

  /// You confirmed the money: paid, the customer is told.
  static void confirm(AppState store, Order o) {
    if (!store.can(Perm.receipts)) return;
    final notify = store.settings.orderNotify;
    store.setOrderStatus(o, OrderStatus.paid);
    if (!notify) {
      final c = store.conversationsOf(o.customerId).firstOrNull;
      if (c != null) store.botSay(c, 'پرداخت سفارش #${num2(o.number, true)} تأیید شد ✅ ممنون از خریدتون! به‌زودی خبرتون می‌کنیم.');
    }
  }

  /// You rejected the receipt: the customer is told why and may send the right one. The order and
  /// its stock stay for the usual hold time (S4: it used to be canceled, and the right receipt
  /// then had no order to go to).
  static void reject(AppState store, Order o, String why) {
    if (!store.can(Perm.receipts)) return;
    o.receiptNoAt = DateTime.now();
    o.receiptAt = null;
    o.receiptAmount = 0;
    o.receiptDate = null;
    o.receiptCard = '';
    o.receipt = '';
    o.payRef = '';
    store.touch();
    final c = store.conversationsOf(o.customerId).firstOrNull;
    if (c != null) {
      pushSale(store, c);
      store.botSay(c,
          'رسید سفارش #${num2(o.number, true)} تأیید نشد${why.trim().isEmpty ? '' : ' (${why.trim()})'}. لطفاً رسید درست رو همین‌جا بفرستید، یا بنویسید «اپراتور» تا بررسی کنیم 🙏');
    }
  }

  // ───────────────────────── one sale, phone and server ─────────────────────────

  /// S16: all of it handed over in person.
  static bool inPerson(AppState store, SaleDraft d) => d.lines.isNotEmpty && d.lines.every((i) => store.productById(i.productId)?.pickup ?? false);

  /// The deposit, rounded up to a whole thousand (same rule as the server's sale_money).
  static int depositOf(AppState store, int total) => min(total, (total * store.settings.salesDeposit / 100 / 1000).ceil() * 1000);

  /// S18: how far the sale with this customer is; null = none.
  static SaleStage? stageOf(AppState store, Conversation c) {
    final o = openOrder(store, c.customerId);
    if (o != null) return o.payBy == 'cod' ? SaleStage.placed : (o.receiptAt != null ? SaleStage.receipt : SaleStage.pay);
    final d = drafts[c.id];
    if (d == null || DateTime.now().difference(d.at) >= draftLife) return null;
    return _wantsSummary.contains(c.id) ? SaleStage.address : SaleStage.confirm;
  }

  /// S18: every sale going on now, the ones waiting for you first.
  static List<(Conversation, SaleStage)> openSales(AppState store) {
    final ids = {...drafts.keys, for (final o in store.orders) if (o.byAi && o.status == OrderStatus.pending) ...store.conversationsOf(o.customerId).take(1).map((c) => c.id)};
    final l = <(Conversation, SaleStage)>[];
    for (final id in ids) {
      final c = store.conversation(id);
      final st = c == null ? null : stageOf(store, c);
      if (st != null) l.add((c!, st));
    }
    int rank(SaleStage s) => s == SaleStage.receipt ? 0 : 1;
    return l..sort((a, b) => rank(a.$2) != rank(b.$2) ? rank(a.$2) - rank(b.$2) : b.$1.lastAt.compareTo(a.$1.lastAt));
  }

  /// «امتحانش کن»: what it would answer, with your real products; nothing is placed or sent.
  static Future<String> tryOut(AppState store, List<(bool, String)> talk) async {
    final fa = store.isFa;
    final now = DateTime.now();
    final c = Conversation(id: 'try', customerId: 'try', channel: Channel.ig, messages: [
      for (final (them, t) in talk) Message(id: 'try${t.hashCode}', sender: them ? Sender.customer : Sender.bot, kind: MsgKind.text, text: t, at: now),
    ]);
    final cust = Customer(id: 'try', name: 'مشتری', nameEn: 'Customer', tint: 0xFFEDEBFB, ink: 0xFF5A4BDB, createdAt: now, phone: '09120000000', address: 'نشانی آزمایشی، پلاک ۱');
    if (wantsPerson(talk.last.$2)) return fa ? 'حتماً 🌸 گفتگو رو به همکارمون می‌سپارم، به‌زودی جواب می‌ده.\n\n(این‌جا چت به تو سپرده می‌شد)' : 'Of course 🌸 A colleague will answer you shortly.\n\n(the chat would be handed to you here)';
    if (!store.spendAi(feature: 'seller')) return fa ? 'سهم هوش مصنوعی این ماه تموم شده.' : 'No AI messages left this month.';
    final catalog = _catalog(store);
    try {
      final got = await _think(store, c, cust, catalog, fa);
      if (got == null) return fa ? 'جوابی نیومد؛ دوباره بنویس.' : 'No answer; try again.';
      final act = got.act;
      final reply = fa ? faNumbers(got.reply) : got.reply;
      final d = act?['a'] == 'summary' ? draftFrom(store, act!, catalog) : null;
      final more = switch (act?['a']) {
        'summary' => d == null || d.lines.isEmpty ? (fa ? '(این مورد موجود نبود یا دقیق پیدا نشد)' : '(not in stock, or not found exactly)') : summaryText(store, d, cust, fa),
        'photo' => fa ? '(این‌جا عکس‌های محصول فرستاده می‌شد)' : '(the product’s photos would be sent here)',
        'ask' => fa ? '(این‌جا از تو می‌پرسید: «${act!['q'] ?? ''}»)' : '(it would ask you: “${act!['q'] ?? ''}”)',
        'wait' => fa ? '(این‌جا می‌رفت تو لیست «خبرم کن»)' : '(on the waitlist)',
        'handoff' => fa ? '(این‌جا چت به تو سپرده می‌شد)' : '(the chat would be handed to you here)',
        _ => '',
      };
      final out = [reply, more].where((x) => x.isNotEmpty).join('\n\n');
      return out.isEmpty ? (fa ? 'جوابی نیومد؛ دوباره بنویس.' : 'No answer; try again.') : out;
    } catch (_) {
      return fa ? 'جواب نیومد؛ اینترنت رو ببین و دوباره بنویس.' : 'No answer; check your internet and try again.';
    }
  }

  static final _pushed = <String, String>{};

  static SocialAdapter? _ig(AppState store, Conversation c) {
    if (c.channel != Channel.ig || !store.settings.salesAgent || !store.settings.salesAlways || !store.settings.salesKeep || store.settings.personal || !Server.hasSession) return null;
    final a = store.hub.adapterFor(c.channel);
    return a is SocialAdapter && a.isLive ? a : null;
  }

  /// The server hears where the sale is, so closing Inzo in the middle changes nothing
  /// (Instagram only: that's where the server can answer).
  static void pushSale(AppState store, Conversation c) {
    final a = _ig(store, c);
    if (a == null) return;
    _pushAbout(store, c, a);
    final st = stageOf(store, c);
    if (st == null && !_pushed.containsKey(c.id)) return;
    final o = openOrder(store, c.customerId);
    final d = drafts[c.id];
    final cust = store.customer(c.customerId);
    final lines = o?.items ?? d?.lines ?? const <OrderItem>[];
    final total = o?.total ?? (d == null ? 0 : totalOf(store, d));
    final here = o == null ? (d != null && inPerson(store, d)) : o.shipMethod.isEmpty && (o.isDeposit || o.payBy == 'cod');
    final pay = !here ? 'full' : (store.settings.salesInPerson == 'cod' ? 'cod' : 'deposit');
    final sum = lines.fold<int>(0, (x, i) => x + i.price * i.qty);
    final off = d == null ? 0 : (sum * d.off / 100).round();
    final fee = o?.shipFee ?? (here || d == null ? 0 : max(0, total - (sum - off)));
    final body = {
      'conv': a.convOf(c),
      'stage': st?.name ?? 'none',
      if (st != null)
        'data': {
          'items': [for (final i in lines) {'pid': i.productId, 'name': i.name, 'price': i.price, 'qty': i.qty, 'color': i.color, 'size': i.size}],
          'ship': o?.shipMethod ?? d?.ship ?? '',
          'shipFee': fee,
          'off': d?.off ?? 0,
          'pay': o == null ? pay : (o.payBy == 'cod' ? 'cod' : (o.isDeposit ? 'deposit' : 'full')),
          'total': total,
          'due': o?.due ?? (pay == 'full' ? total : pay == 'cod' ? 0 : depositOf(store, total)),
          'phone': _latin(cust.phone),
          'address': cust.address,
          'postal': cust.postal,
          'pickup': here,
          'oid': o?.id ?? '',
          'no': o?.number ?? 0,
          'said': o != null && _maybePaid(store, o),
        },
    };
    final key = _short(jsonEncode(body));
    if (_pushed[c.id] == key) return;
    _pushed[c.id] = key;
    unawaited(Server.call('POST', '/seller/sale', body: body).then((_) {
      if (st == null) _pushed.remove(c.id);
    }, onError: (_) => _pushed.remove(c.id)));
  }

  static final _about = <String, String>{};

  /// L3 / L11 (24-12): what's known of this customer and how their last order is doing, sealed on
  /// the server, so an answer while Inzo is closed is as good (Instagram only, with your yes to keeping).
  static void _pushAbout(AppState store, Conversation c, SocialAdapter a) {
    final cust = store.customer(c.customerId);
    final body = {'conv': a.convOf(c), 'mem': cust.memory, 'bought': boughtBefore(store, c.customerId), 'order': whereIs(store, c.customerId, true) ?? ''};
    if (cust.memory.isEmpty && body['bought'] == '' && body['order'] == '' && !_about.containsKey(c.id)) return;
    final key = _short(jsonEncode(body));
    if (_about[c.id] == key) return;
    _about[c.id] = key;
    unawaited(Server.call('POST', '/seller/memory', body: body).then((_) {}, onError: (_) => _about.remove(c.id)));
  }

  /// You changed or erased what it remembers of a customer: here, on your other devices and on the server.
  static void setMemory(AppState store, Customer cust, Map<String, String> m) {
    cust.memory = SellerMemory.clean(m);
    store.touch();
    for (final c in store.conversationsOf(cust.id)) {
      final a = _ig(store, c);
      if (a != null) {
        _about[c.id] = '';
        _pushAbout(store, c, a);
      }
    }
  }

  static String _latin(String s) => s.replaceAllMapped(RegExp('[۰-۹]'), (m) => '${'۰۱۲۳۴۵۶۷۸۹'.indexOf(m[0]!)}');

  /// Enough to see that something changed, without keeping what it says.
  static String _short(String s) => '${s.length}:${s.hashCode}';

  static final _taking = <String>{};

  /// The sale the server took on while Inzo was closed becomes yours here: the draft, or a real
  /// order with its stock held. The order's id comes from the sale, so two devices make one order.
  static Future<void> takeSale(AppState store, Conversation c, {bool news = false}) async {
    final a = _ig(store, c);
    if (a == null || !store.myId.startsWith('o') || !_taking.add(c.id)) return;
    try {
      final conv = a.convOf(c);
      final j = await Server.call('GET', '/seller/sale?conv=${Uri.encodeQueryComponent(conv)}');
      final s = j['sale'];
      if (s is! Map) {
        // it ended there («نه», sold out)
        if (news && drafts.remove(c.id) != null) {
          _wantsSummary.remove(c.id);
          _keepDrafts();
          store.touch();
        }
        return;
      }
      final d = Map<String, dynamic>.from(s['data'] as Map);
      final cust = store.customer(c.customerId);
      final phone = '${d['phone'] ?? ''}', address = '${d['address'] ?? ''}', postal = '${d['postal'] ?? ''}';
      store.updateCustomer(cust, phone: phone.isEmpty ? null : phone, address: address.isEmpty ? null : address, postal: postal.isEmpty ? null : postal);
      int n(String k) => (d[k] as num?)?.toInt() ?? 0;
      final lines = [
        for (final x in (d['items'] as List? ?? const []).whereType<Map>())
          OrderItem(productId: '${x['pid']}', name: '${x['name']}', nameEn: '${x['name']}', price: (x['price'] as num).toInt(), qty: (x['qty'] as num).toInt(), color: '${x['color'] ?? ''}', size: '${x['size'] ?? ''}', cost: store.productById('${x['pid']}')?.cost ?? 0),
      ];
      if (lines.isEmpty) return;
      final stage = '${s['stage']}';
      if (stage == 'address' || stage == 'confirm') {
        drafts[c.id] = SaleDraft(lines, '${d['ship'] ?? ''}', n('shipFee'), n('off'), at: DateTime.fromMillisecondsSinceEpoch((s['at'] as num).toInt()));
        stage == 'address' ? _wantsSummary.add(c.id) : _wantsSummary.remove(c.id);
        _keepDrafts();
        store.touch();
        return;
      }
      drafts.remove(c.id);
      _wantsSummary.remove(c.id);
      _keepDrafts();
      final id = s['imported'] == true ? '${d['oid'] ?? ''}' : 'sale-${s['sid']}';
      var o = store.orders.where((x) => x.id == id).firstOrNull;
      if (o == null) {
        if (s['imported'] == true) return; // another of your devices made it; it comes with the sync
        final sum = lines.fold<int>(0, (x, i) => x + i.price * i.qty);
        o = store.createOrder(c.customerId, lines, shipFee: n('shipFee'), discount: max(0, sum + n('shipFee') - n('total')), shipMethod: d['pickup'] == true ? '' : '${d['ship'] ?? ''}', id: id)
          ..by = 'ai'
          ..payBy = d['pay'] == 'cod' ? 'cod' : 'card';
        if (d['pay'] == 'deposit') o.dueNow = n('due');
        if (d['pickup'] == true) o.note = o.payBy == 'cod' ? 'تحویل حضوری · پرداخت موقع تحویل' : 'تحویل حضوری · بیعانه ${money(o.due, true)}، بقیه ${money(o.total - o.due, true)} موقع تحویل';
        store.setShipping(o, name: cust.show(true), phone: cust.phone, address: cust.address, postal: cust.postal);
        if (cust.memory.containsKey('paired')) cust.memory = {...cust.memory}..remove('paired');
        final no = num2(o.number, true);
        store.addSystemNote(c, '🤖 وقتی اینزو بسته بود، فروشنده سفارش #$no رو ثبت کرد${o.payBy == 'cod' ? ' (پرداخت موقع تحویل)' : ''}', '🤖 While Inzo was closed the seller placed order #${o.number}');
      }
      if (stage == 'receipt' && o.receiptAt == null && o.status == OrderStatus.pending) {
        o.receiptAt = DateTime.now();
        // the picture itself, if it's already on this phone
        final pic = c.messages.reversed.where((m) => m.sender == Sender.customer && m.kind == MsgKind.photo && m.localPath != null && m.at.isAfter(DateTime.now().subtract(const Duration(days: 3)))).firstOrNull;
        final path = pic == null ? null : Media.resolve(pic.localPath!);
        if (path != null && o.receipt.isEmpty) o.receipt = path;
        store.addSystemNote(c, '🧾 رسید سفارش #${num2(o.number, true)} اومده — ببین و تأیید یا رد کن', '🧾 The receipt for order #${o.number} is in — check it');
      }
      store.touch();
      if (s['imported'] != true) {
        await Server.call('POST', '/seller/sale/imported', body: {'conv': conv, 'sid': '${s['sid']}', 'oid': o.id, 'no': o.number});
      }
    } catch (_) {
      // no internet: the next message or refresh tries again
    } finally {
      _taking.remove(c.id);
    }
  }

  /// An order of the seller's changed (paid, canceled, delivered): the server and the bot hear it.
  static void orderMoved(AppState store, Order o) {
    final c = store.conversationsOf(o.customerId).firstOrNull;
    if (c == null) return;
    pushSale(store, c);
    if (o.status == OrderStatus.paid) report(store, 'done', c, order: o);
    if (o.status == OrderStatus.canceled) report(store, 'gaveup', c, order: o, why: 'سفارش لغو شد');
  }

  /// S19–S21: to your Telegram through Inzo's bot: the name, the order's number, the amount and
  /// what happened — never a phone, an address or a picture. Only what you chose, only if you
  /// turned it on; the server checks both again.
  static void report(AppState store, String kind, Conversation c, {Order? order, int amount = 0, String why = ''}) {
    final s = store.settings;
    if (s.salesAgent) SellerLog.add(kind, conv: c.id, amount: order?.total ?? amount, why: why);
    if (!s.salesAgent || !s.salesBot || !s.salesNews.contains(kind) || !Server.hasSession) return;
    unawaited(Server.call('POST', '/seller/report', body: {
      'kind': kind,
      'name': store.customer(c.customerId).show(true),
      'no': order?.number ?? 0,
      'amount': order == null ? amount : (kind == 'receipt' ? order.due : order.total),
      'got': order?.receiptAmount ?? 0,
      'pay': order == null ? '' : (order.payBy == 'cod' ? 'cod' : (order.isDeposit ? 'deposit' : 'full')),
      'due': order?.due ?? 0,
      'why': why,
    }).then((_) {}, onError: (_) {}));
  }

  // ───────────────────────── every few minutes ─────────────────────────

  static String _notified = '';
  static String _packSent = '';

  /// C22: the product's photos on Inzo's server (so the server can send them too), at most 3.
  static Future<List<String>> _imgIds(SiteProduct p) async {
    final out = <String>[];
    for (final path in p.images.take(3)) {
      try {
        final id = await StorePublisher.uploadImage(path);
        if (id != null) out.add(id);
      } catch (_) {}
    }
    return out;
  }

  // ───────────── C25 (19-12): «this phone is answering» ─────────────
  static Timer? _beat;
  static bool? _liveSent;
  static DateTime _liveAt = DateTime(2000);

  /// The phone answers while Inzo is really in front; the server answers when it isn't. So the
  /// server is told every ~45 s while this phone answers, and «away» as soon as it goes to the
  /// background (no more «the phone is there» from a suspended iPhone or another device).
  /// C43 (21-12): only a phone runs the seller (a computer left open in the shop would claim
  /// the chats and then not answer them); with «وقتی اینزو بسته‌ست هم» the server covers the rest.
  static bool get _phone => Platform.isAndroid || Platform.isIOS;

  /// K7 (24-12): the server can answer only Instagram. On Telegram, Bale and Rubika this phone
  /// answers as long as Inzo runs, also in the background (they used to be left without an answer).
  static bool answersHere(AppState store, Channel ch) =>
      store.settings.salesAgent && !store.settings.personal && (_phone || !store.settings.salesAlways) && (ch != Channel.ig || store.appActive || !store.settings.salesAlways);

  static Future<void> live(AppState store) async {
    final want = _phone && store.settings.salesAgent && store.settings.salesAlways && !store.settings.personal && store.appActive;
    _beat?.cancel();
    if (want) _beat = Timer.periodic(const Duration(seconds: 45), (_) => unawaited(_sendLive(true, force: true)));
    await _sendLive(want);
  }

  static Future<void> _sendLive(bool on, {bool force = false}) async {
    if (!Server.hasSession) return;
    if (!force && _liveSent == on && DateTime.now().difference(_liveAt).inSeconds < 40) return;
    try {
      await Server.call('POST', '/seller/live', body: {'on': on});
      _liveSent = on;
      _liveAt = DateTime.now();
    } catch (_) {}
  }

  /// T7: what the server needs to answer on Instagram while this phone is away (smart seller on,
  /// «وقتی اینزو بسته‌ست هم» on, Instagram connected): shop name, facts, couriers, and the products
  /// the model may offer with what's in stock. No costs, no customers. Sent when it changes.
  static Future<void> syncPack(AppState store, {bool force = false}) async {
    if (!Server.hasSession || !store.myId.startsWith('o')) return;
    final s = store.settings;
    // nothing on the server's seller before you agreed to AI (5.1.2(i), and what we promise)
    final off = s.salesOffUntil;
    final rests = !s.salesAgent && off != null && off.isAfter(DateTime.now());
    final on = (s.salesAgent || rests) && s.salesAlways && !s.personal && await AiPrivacy.agreed();
    try {
      if (!on) {
        if (_packSent != 'off' || force) {
          await Server.call('DELETE', '/seller/pack');
          _packSent = 'off';
        }
        return;
      }
      final catalog = _catalog(store);
      final pack = {
        'store': s.storeName,
        'facts': s.shopFactsFa(),
        'maxOff': s.salesMaxOff,
        'ships': [for (final e in s.shipMethods) {'id': e.id, 'price': e.price, 'time': e.time.trim()}],
        'freeOver': s.freeShipOver,
        'products': [
          for (final (id, p) in catalog)
            {
              'p': id,
              'id': p.id,
              'name': p.name,
              'price': p.price,
              if (p.comparePrice > 0) 'was': p.comparePrice,
              if (p.category.trim().isNotEmpty) 'cat': p.category.trim(),
              'desc': p.description.trim().replaceAll('\n', ' '),
              'v': [for (final v in p.variants) {'c': v.$1, 's': v.$2, 'n': p.stockOf(v.$1, v.$2)}],
              // (photos of the first 150 only: each goes up once, and that's plenty at a time)
              'imgs': int.parse(id.substring(1)) <= 150 ? await _imgIds(p) : const <String>[],
              if (p.pickup) 'pickup': true,
            },
        ],
        'tell': s.salesTell,
        'mode': s.salesMode,
        'level': s.salesKeep ? 'sell' : 'answer',
        'inPerson': s.salesInPerson,
        'depositPct': s.salesDeposit,
        'hold': s.salesHoldHours,
        'back': s.salesBack,
        'nudge': s.salesNudge,
        'bot': s.salesBot,
        'news': s.salesNews,
        'team': s.salesTeamNews,
        if (rests) 'offUntil': off.millisecondsSinceEpoch ~/ 1000,
        'tone': s.salesTone,
        'style': s.salesStyle,
        'see': s.salesSee,
        'pair': s.salesPair,
        'answers': [for (final x in s.sellerAnswers.take(200)) {'q': x['q'], 'a': x['a'], 'pid': x['pid'] ?? ''}],
        if (s.salesKeep) 'card': s.cardNumber.replaceAll(RegExp(r'\s'), ''),
        if (s.salesKeep) 'holder': s.cardHolder.trim(),
      };
      final key = jsonEncode(pack);
      if (_short(key) == _packSent && !force) return;
      await Server.call('POST', '/seller/pack', body: {'pack': pack});
      _packSent = _short(key);
    } catch (_) {}
  }

  /// T7: the server answered on Instagram while this phone was away. A noted order becomes the
  /// draft here: the summary is sent again from the phone, with «تأیید» to place it as usual.
  /// A chat the server handed over is handed to you.
  static void fromServer(AppState store, Conversation c, Map<String, dynamic> d) {
    // K3 / L3 (24-12): what an answer of the server's came from, and what the customer said about themselves
    if (d['said'] is Map) {
      final s = d['said'] as Map;
      final t = '${s['t'] ?? ''}'.trim();
      final used = [for (final u in (s['used'] as List? ?? const []).whereType<Map>()) u['p'] != null ? '${u['p']}' : '«${u['f']}»'];
      final m = c.messages.reversed.where((x) => x.mine && x.kind == MsgKind.text && t.isNotEmpty && x.text.startsWith(t.length > 40 ? t.substring(0, 40) : t)).firstOrNull;
      if (m != null && used.isNotEmpty) m.used = used;
      final mem = SellerMemory.clean(s['mem']);
      if (mem.isNotEmpty) {
        final cust = store.customer(c.customerId);
        cust.memory = {...cust.memory, ...mem};
      }
      store.touch();
      return;
    }
    if (d['ask'] is Map) {
      askShop(store, c, '${(d['ask'] as Map)['q'] ?? ''}', pid: '${(d['ask'] as Map)['pid'] ?? ''}');
      return;
    }
    if (d['wait'] is Map) {
      final w = d['wait'] as Map;
      store.addToWaitlist(c, '${w['item'] ?? ''}', productId: '${w['pid'] ?? ''}', color: '${w['color'] ?? ''}', size: '${w['size'] ?? ''}');
      return;
    }
    if (d['sale'] is Map) {
      unawaited(takeSale(store, c, news: true));
      if (d['handoff'] != true) return;
    }
    if (d['handoff'] == true) {
      store.handToPeople(c, 'وقتی اینزو بسته بود، فروشنده‌ی هوشمند گفتگو رو به تو سپرد', 'While Inzo was closed, the smart seller handed this chat to you', report: false);
      return;
    }
    final dr = d['draft'];
    if (dr is! Map || !store.settings.salesAgent) return;
    final lines = <OrderItem>[];
    for (final raw in (dr['items'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final p = store.productById('${raw['pid']}');
      if (p == null || !p.active) return;
      final qty = ((raw['qty'] as num?)?.toInt() ?? 1).clamp(1, 20).toInt();
      final color = '${raw['color'] ?? ''}', size = '${raw['size'] ?? ''}';
      if (p.stockOf(color, size) < qty) {
        store.addSystemNote(c, 'فروشنده‌ی هوشمند وقتی اینزو بسته بود سفارشی یادداشت کرد که الان موجودیش کافی نیست — خودت با مشتری هماهنگ کن', 'While Inzo was closed the smart seller noted an order that is no longer in stock — please follow up');
        return;
      }
      lines.add(OrderItem(productId: p.id, name: p.name, nameEn: p.name, price: p.price, qty: qty, color: color, size: size, cost: p.cost));
    }
    if (lines.isEmpty) return;
    final s = store.settings;
    final ship = s.shipMethods.where((e) => e.id == '${dr['ship'] ?? ''}').firstOrNull ?? s.shipMethods.firstOrNull;
    final off = ((dr['off'] as num?)?.toInt() ?? 0).clamp(0, s.salesMaxOff).toInt();
    final draft = SaleDraft(lines, ship?.id ?? '', ship?.price ?? 0, off);
    drafts[c.id] = draft;
    _wantsSummary.remove(c.id);
    final cust = store.customer(c.customerId);
    final fa = store.customerLang(c) != 'en';
    final miss = _missing(store, cust, draft);
    if (miss.isNotEmpty) _wantsSummary.add(c.id);
    _keepDrafts();
    if (miss.isNotEmpty) {
      _say(store, c, fa ? 'سلام دوباره 🌸 برای ثبت سفارشت ${miss.join(' و ')} رو بفرست لطفاً.' : 'Hi again 🌸 To place your order, please send your ${miss.join(' and ')}.', fa);
      return;
    }
    _say(store, c, summaryText(store, draft, cust, fa), fa);
  }

  /// L8 (24-12): something people waited for is back: whoever the seller put on the list hears it,
  /// once. On Instagram only inside its 24 hours; for the others you're told (the messenger's rule).
  static void _backInStock(AppState store) {
    if (!store.settings.salesAgent || !store.myId.startsWith('o')) return;
    var late = 0;
    for (final w in store.waitlist.where((w) => !w.notified && w.productId.isNotEmpty).toList()) {
      final p = store.productById(w.productId);
      if (p == null || !p.active) continue;
      final here = p.variants.any((v) => (w.color.isEmpty || _like(v.$1, w.color)) && (w.size.isEmpty || _like(v.$2, w.size)) && p.stockOf(v.$1, v.$2) > 0);
      final c = store.conversation(w.conversationId);
      if (!here || c == null) continue;
      final asked = c.lastFromCustomer;
      final open = c.channel != Channel.ig && c.channel != Channel.wa || (asked != null && DateTime.now().difference(asked.at).inHours < 23);
      if (!open) {
        late++;
        continue;
      }
      final fa = store.customerLang(c) != 'en';
      store.botSay(c, fa ? 'خبر خوب 🎉 «${faDigits(w.item)}» دوباره موجود شد! اگه هنوز می‌خواید بگید تا براتون ثبت کنم.' : 'Good news 🎉 “${w.item}” is back in stock! Tell me if you still want it.', used: [p.name]);
      store.markWaitNotified(w);
    }
    final day = '${DateTime.now().day}';
    if (late > 0 && _lateDay != day && store.settings.localNotifs) {
      _lateDay = day;
      unawaited(Notifier.show(store.locked ? 'Inzo' : 'دوباره موجود شد', store.locked ? 'یه کار منتظر توئه' : '${num2(late, true)} نفر منتظرش بودن، ولی مهلت ۲۴ ساعته‌ی اینستاگرام گذشته؛ از «لیست انتظار» خودت خبرشون کن.'));
    }
  }

  /// K5 (24-12): Saturday morning, once: the week's report is there.
  static Future<void> _weekNote(AppState store) async {
    final n = DateTime.now();
    if (n.weekday != DateTime.saturday || n.hour < 10 || !store.settings.salesAgent || !store.settings.localNotifs || !store.myId.startsWith('o')) return;
    final p = await SharedPreferences.getInstance();
    final week = '${n.year}/${n.month}/${n.day}';
    if (p.getString('seller_week') == week) return;
    await p.setString('seller_week', week);
    await SellerLog.load();
    final r = SellerReport.of(store, days: 7);
    if (r.chats == 0) return;
    await Notifier.show(
        store.locked ? 'Inzo' : (store.isFa ? 'هفته‌ی فروشنده' : 'The seller’s week'),
        store.locked || store.settings.hidePreviews
            ? (store.isFa ? 'گزارش هفتگی آماده‌ست' : 'The weekly report is ready')
            : (store.isFa ? '${num2(r.chats, true)} نفر جواب گرفتن، ${num2(r.sold.length, true)} سفارش${r.unanswered.isEmpty ? '' : '، ${num2(r.unanswered.length, true)} سؤال بی‌جواب'}' : '${r.chats} answered, ${r.sold.length} orders'));
  }

  static String _lateDay = '';
  static bool _like(String a, String b) {
    final x = ProductFinder.norm(a), y = ProductFinder.norm(b);
    return x == y || (x.length >= 3 && y.length >= 3 && (x.startsWith(y) || y.startsWith(x)));
  }

  /// Did the customer send a picture or a file, or say they paid, since the order (or the last «no»)?
  static bool _maybePaid(AppState store, Order o) {
    final from = o.receiptNoAt ?? o.createdAt;
    return store.conversationsOf(o.customerId).any((c) => c.messages.any((m) =>
        m.sender == Sender.customer && m.at.isAfter(from) && (m.kind == MsgKind.photo || m.kind == MsgKind.file || (m.kind == MsgKind.text && _paidSaid.hasMatch(_norm(m.text))))));
  }

  /// Unpaid orders past their time give the stock back; in the morning, one notification for
  /// the receipts waiting for you.
  static void tick(AppState store) {
    // personal: nothing of the shop runs (its data waits, or is erased by the server after seven days)
    if (store.settings.personal) return;
    unawaited(loadDrafts());
    unawaited(syncPack(store));
    // D5: «فروشنده رو تا شب خاموش کن»: the time is up
    final off = store.settings.salesOffUntil;
    if (off != null && !off.isAfter(DateTime.now()) && store.myId.startsWith('o')) {
      final back = !store.settings.salesAgent;
      store.updateSettings((x) {
        x.salesOffUntil = null;
        if (back) x.salesAgent = true;
      });
      if (back) {
        unawaited(live(store));
        unawaited(syncPack(store, force: true));
        if (store.settings.localNotifs) unawaited(Notifier.show('Inzo', store.isFa ? 'فروشنده طبق حرفت دوباره روشن شد' : 'The seller is back on, as you asked'));
      }
    }
    _backInStock(store);
    unawaited(_weekNote(store));
    if (!store.settings.salesAgent || !store.myId.startsWith('o')) return;
    final now = DateTime.now();
    final hold = Duration(hours: store.settings.salesHoldHours);
    for (final o in store.orders.where((o) => o.byAi && o.status == OrderStatus.pending && o.payBy != 'cod' && o.receiptAt == null && now.difference(o.receiptNoAt ?? o.createdAt) > hold).toList()) {
      // S2: any picture / file since then, or «واریز کردم»: maybe they paid — you decide, it never
      // cancels by itself
      if (_maybePaid(store, o)) {
        o.receiptAt = now;
        store.touch();
        continue;
      }
      store.setOrderStatus(o, OrderStatus.canceled);
      final c = store.conversationsOf(o.customerId).firstOrNull;
      if (c != null) store.botSay(c, 'سفارش #${num2(o.number, true)} چون پرداختش نرسید لغو شد. اگه هنوز می‌خواید، بگید دوباره ثبتش کنم 🌸');
    }
    final day = '${now.year}-${now.month}-${now.day}';
    final waiting = toConfirm(store);
    if (waiting.isNotEmpty && now.hour >= 8 && now.hour < 13 && _notified != day && store.settings.localNotifs) {
      _notified = day;
      final sum = waiting.fold<int>(0, (a, o) => a + o.total);
      unawaited(Notifier.show(
        store.locked ? 'Inzo' : 'رسیدهای منتظر تأیید',
        store.locked ? 'یه کار منتظر توئه' : '${num2(waiting.length, true)} سفارش کارت‌به‌کارت کردن — جمعاً ${money(sum, true)}. ببین و تأیید کن.',
      ));
    }
  }
}

/// S18: the steps of a sale, the same names as on the server (lib/seller_sale.php).
enum SaleStage { address, confirm, pay, receipt, placed }

class SaleDraft {
  SaleDraft(this.lines, this.ship, this.shipFee, this.off, {DateTime? at}) : at = at ?? DateTime.now();

  factory SaleDraft.fromJson(Map<String, dynamic> j) => SaleDraft(
        [for (final x in j['lines'] as List) OrderItem.fromJson(Map<String, dynamic>.from(x as Map))],
        '${j['ship'] ?? ''}',
        (j['shipFee'] as num?)?.toInt() ?? 0,
        (j['off'] as num?)?.toInt() ?? 0,
        at: DateTime.tryParse('${j['at']}') ?? DateTime(2000),
      );

  Map<String, dynamic> toJson() => {'lines': [for (final l in lines) l.toJson()], 'ship': ship, 'shipFee': shipFee, 'off': off, 'at': at.toIso8601String()};

  final List<OrderItem> lines;
  final String ship;
  final int shipFee;
  /// Percent off (already capped to the owner's limit).
  final int off;
  final DateTime at;
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

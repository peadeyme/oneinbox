import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../assistant/chat_ai.dart' show faNumbers;
import '../background.dart';
import '../data.dart';
import '../media.dart';
import '../media/text_scan.dart';
import '../server.dart';
import '../store/publish.dart';
import '../store/site.dart';
import '../team.dart';
import 'privacy.dart';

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

  static const _yesWords = {'بله', 'بلی', 'آره', 'اره', 'آری', 'اوکی', 'اوکیه', 'ok', 'okay', 'yes', 'yep', 'تایید', 'تأیید', 'تاییده', 'تأییده', 'درسته', 'قبوله', 'قبول', 'باشه', 'حله', 'حتما', 'حتماً', 'confirm', 'confirmed'};
  static const _soft = {
    'ممنون', 'ممنونم', 'مرسی', 'سپاس', 'لطفا', 'لطفاً', 'همین', 'همینو', 'همینه', 'رو', 'ثبت', 'ثبتش', 'کن', 'کنید', 'کنین', 'بکنید', 'میکنم', 'می', 'کنم', 'می‌کنم', 'است', 'هست', 'خوبه', 'خوب', 'عالی', 'عالیه', 'جان', 'عزیزم', 'دیگه',
    'سفارش', 'سفارشم', 'شد', 'thanks', 'thank', 'you', 'please', 'it', 'that', 'is', 'right', 'good',
  };

  /// S7 (23-12): a clear yes to the summary: «تأیید», but also «بله ممنون», «آره همینو ثبت کن» —
  /// a yes word and nothing else that means something («بله ولی سایز ۴۰» isn't one).
  static bool isYes(String said) {
    final t = _norm(said);
    if (_yes.hasMatch(t)) return true;
    if (said.contains('؟') || said.contains('?')) return false;
    final w = t.split(' ').where((x) => x.isNotEmpty).toList();
    return w.isNotEmpty && w.length <= 7 && w.any(_yesWords.contains) && w.every((x) => _yesWords.contains(x) || _soft.contains(x));
  }

  static final _paidSaid = RegExp(r'(واریز|پرداخت|انتقال|کارت به کارت)\s*(رو\s*)?(کردم|زدم|شد|انجام\s*(دادم|شد))|پول\s*(رو)?\s*(زدم|ریختم|فرستادم)|(رسید|فیش)\s*(رو)?\s*(فرستادم|دادم)|i paid|payment sent', caseSensitive: false);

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
  static final _buyRe = RegExp(r'(قیمت|چنده|چند\s*(?:هست|میشه|تومن|تومان)|موجود|سایز|رنگ|ارسال|پست|سفارش|خرید|بخرم|میخوام|می‌خوام|تخفیف|کارت|پرداخت|هزینه|جنس|مدل|عکس|price|size|color|order|buy|ship|stock)', caseSensitive: false);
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
    final text = m.text.trim();
    if (!RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(text)) return 'no words';
    final mode = store.settings.salesMode;
    // AU10 (22-12): who wrote first, kept the first time this chat is seen (older messages load later)
    final firstOut = _beganWithUs.putIfAbsent(c.id, () => c.messages.isNotEmpty && c.messages.first.mine);
    if (mode == 'dm' && !firstOut) return 'only after smart DM';
    final all = c.messages.where((x) => x.kind == MsgKind.text).map((x) => x.text).join(' ');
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
    final fa = store.customerLang(c) != 'en';
    final text = _norm(m.text);
    final cust = store.customer(c.customerId);

    // «I want a person»: hand over at once, no AI needed
    if (wantsPerson(m.text)) {
      store.botSay(c, fa ? 'حتماً 🌸 گفتگو رو به همکارمون می‌سپارم، به‌زودی جواب می‌ده.' : 'Of course 🌸 A colleague will answer you shortly.');
      store.handToPeople(c, 'مشتری خواست با خود فروشنده صحبت کنه — گفتگو به تو سپرده شد', 'The customer asked for a person — handed to you');
      return;
    }

    // a summary is waiting: «yes» makes the order on the phone, «no» clears it
    final d = drafts[c.id];
    if (d != null && DateTime.now().difference(d.at) < draftLife) {
      if (!_wantsSummary.contains(c.id) && isYes(m.text)) {
        _place(store, c, d, fa);
        return;
      }
      if (_no.hasMatch(text)) {
        drafts.remove(c.id);
        _keepDrafts();
      }
    } else if (d != null) {
      drafts.remove(c.id);
      _keepDrafts();
    }

    // S8: «واریز کردم» with no picture yet: ask for the receipt (no AI needed)
    final waitsPay = openOrder(store, c.customerId);
    if (waitsPay != null && waitsPay.receiptAt == null && _paidSaid.hasMatch(text)) {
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
    var out = '';
    final began = DateTime.now();
    // S29: one more try, then you — the customer is never left with nothing
    for (var go = 0; go < 2 && out.isEmpty; go++) {
      if (go > 0) await Future<void>.delayed(const Duration(seconds: 3));
      try {
        final j = await Server.call('POST', '/assistant/chat', body: {
          'task': 'write',
          'lang': fa ? 'fa' : 'en',
          'mode': 'chat',
          'feature': 'seller',
          'messages': [
            {'role': 'user', 'content': _prompt(store, c, cust, catalog, fa)},
          ],
        }, wait: const Duration(seconds: 45));
        out = ((j['message'] as Map?)?['content'] ?? '').toString().trim();
      } catch (_) {}
    }
    _aiToday++;
    final aiMs = DateTime.now().difference(began).inMilliseconds;
    _timing(m, began, aiMs, sent: out.isNotEmpty, why: out.isEmpty ? 'AI error' : 'answered');
    // you answered (or took the chat) while it was thinking: yours counts
    if (store.sellerPaused(c) || c.messages.any((x) => x.sender == Sender.me && x.at.isAfter(m.at))) return;
    if (out.isEmpty) {
      store.handToPeople(c, 'هوش مصنوعی جواب نداد — گفتگو به تو سپرده شد', 'The AI didn’t answer — handed to you');
      return;
    }
    final (say, action) = parseReply(out);
    var reply = say;
    if (fa) reply = faNumbers(reply);

    switch (action?['a']) {
      case 'handoff':
        if (reply.isEmpty) reply = fa ? 'این رو از همکارم می‌پرسم و زود خبرت می‌کنم 🌸' : 'Let me check with a colleague — back to you soon 🌸';
        _say(store, c, reply, fa);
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
        store.saveAddressFrom(cust, m.text);
        if (_wantsSummary.contains(c.id) && drafts[c.id] != null && _missing(cust).isEmpty) {
          _wantsSummary.remove(c.id);
          _keepDrafts();
          if (reply.isNotEmpty) _say(store, c, reply, fa);
          _say(store, c, summaryText(store, drafts[c.id]!, cust, fa), fa);
          return;
        }
      case 'summary':
        final draft = draftFrom(store, action!, catalog);
        if (draft == null || draft.lines.isEmpty) {
          _say(store, c, fa ? 'ببخشید، این مورد الان موجود نیست یا دقیق پیداش نکردم. رنگ و سایزی که می‌خوای رو دوباره بگو؟' : 'Sorry, that one isn’t in stock or I couldn’t find it exactly. Which color and size would you like?', fa);
          return;
        }
        drafts[c.id] = draft;
        _wantsSummary.remove(c.id);
        final miss = _missing(cust);
        if (miss.isNotEmpty) _wantsSummary.add(c.id);
        _keepDrafts();
        if (miss.isNotEmpty) {
          _say(store, c, fa ? 'برای ثبت سفارش ${miss.join(' و ')} رو بفرست لطفاً 🌸' : 'To place the order, please send your ${miss.join(' and ')} 🌸', fa);
          return;
        }
        if (reply.isNotEmpty) _say(store, c, reply, fa);
        _say(store, c, summaryText(store, draft, cust, fa), fa);
        return;
    }
    if (reply.isNotEmpty) _say(store, c, reply, fa);
  }

  /// C26 (19-12): «this is automatic» only when the shop turned it on (once a month per chat).
  static void _say(AppState store, Conversation c, String text, bool fa) {
    if (!store.settings.salesTell) {
      store.botSay(c, text);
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

  static List<String> _missing(Customer c) {
    return [
      if (!RegExp(r'09\d{9}').hasMatch(c.phone.replaceAllMapped(RegExp('[۰-۹]'), (m) => '${'۰۱۲۳۴۵۶۷۸۹'.indexOf(m[0]!)}'))) 'شماره‌ی موبایل',
      if (c.address.trim().length < 10) 'آدرس کامل (با کد پستی اگه داری)',
    ];
  }

  // ───────────────────────── what the model sees ─────────────────────────

  /// Products the model may offer: active, with what's in stock per variant. Short ids (P1…).
  static List<(String, SiteProduct)> _catalog(AppState store) {
    final l = store.products.where((p) => p.active && p.price > 0).take(40).toList();
    return [for (var i = 0; i < l.length; i++) ('P${i + 1}', l[i])];
  }

  static String _prompt(AppState store, Conversation c, Customer cust, List<(String, SiteProduct)> catalog, bool fa) {
    final s = store.settings;
    final msgs = c.messages.where((m) => !m.service && m.sender != Sender.system).toList();
    final last = msgs.sublist(max(0, msgs.length - 16));
    final lines = last.map((m) {
      final who = m.mine ? 'فروشنده' : 'مشتری';
      var body = m.kind == MsgKind.text ? m.text.replaceAll('\n', ' ') : '[${m.kind.name}]';
      if (!m.mine) body = AiPrivacy.redact(body);
      return '$who: ${body.length > 400 ? '${body.substring(0, 400)}…' : body}';
    }).join('\n');
    final products = catalog.map((e) {
      final (id, p) = e;
      final vs = p.variants.where((v) => p.stockOf(v.$1, v.$2) > 0).map((v) {
        final name = [v.$1, v.$2].where((x) => x.isNotEmpty).join(' ');
        // C23: the model only learns «in stock», never how many
        return name.isEmpty ? 'تک' : name;
      }).toList();
      final desc = p.description.trim().replaceAll('\n', ' ');
      return '$id | ${p.name} | ${p.price} تومان | ${vs.isEmpty ? 'ناموجود' : 'موجود: ${vs.join('، ')}'} | ${p.images.isEmpty ? 'عکس نداره' : 'عکس داره'}${desc.isEmpty ? '' : ' | ${desc.length > 160 ? desc.substring(0, 160) : desc}'}';
    }).join('\n');
    final ships = s.shipMethods.isEmpty ? '' : s.shipMethods.map((e) => '${e.id}: ${e.price} تومان${e.time.trim().isEmpty ? '' : ' (${e.time.trim()})'}').join('، ');
    final draft = drafts[c.id];
    final order = openOrder(store, c.customerId);
    // C21: greet only in the first reply of a chat
    final greeted = c.messages.any((x) => x.sender == Sender.bot || x.sender == Sender.me);
    return [
      'تو فروشنده‌ی آنلاین فروشگاه «${s.storeName}» هستی و در ${c.channel.nameFa} با مشتری حرف می‌زنی؛ مثل خود فروشنده، گرم و طبیعی.',
      'قانون‌ها:',
      '۱. فقط محصول‌های لیست زیر، با همین قیمت‌ها. هیچ قیمت، زمان ارسال یا قولی از خودت نساز؛ کاری رو که با اکشن‌های زیر نمی‌شه کرد قول نده.',
      '۲. ${s.salesMaxOff > 0 ? 'حداکثر ${s.salesMaxOff}٪ تخفیف، فقط اگه مشتری چونه زد.' : 'تخفیف نده.'} قیمت رو عوض نکن.',
      '۳. پرداخت رو هیچ‌وقت «تأیید شد» نگو؛ تأیید پرداخت فقط کار خود فروشنده‌ست.',
      '۴. شکایت، مرجوعی، خرابی، سفارشی که پایین نیومده یا هر چیزی که جوابش توی اطلاعات نیست: بگو بررسی می‌کنی و اکشن handoff بده.',
      '۵. شماره و آدرس مشتری به تو نشون داده نمی‌شه ([شماره] / [آدرس]). خودت اون‌ها رو تکرار نکن.',
      '۶. خلاصه‌ی سفارش و جمع رو خودت ننویس؛ فقط اکشن summary.',
      '۷. هیچ‌وقت نگو از هر رنگ/سایز چندتا مونده؛ فقط «موجوده» یا «تموم شده».',
      '۸. کوتاه: یکی دو خط، بدون توضیح اضافه و بدون لیست (مگه مشتری لیست بخواد).',
      ...sellRules,
      greeted ? '۹. قبلاً سلام کردی؛ دوباره سلام نکن.' : '۹. فقط همین بار اول یه سلام کوتاه کن.',
      '۱۰. اگه مشتری تشکر یا خداحافظی کرد، یه جمله‌ی کوتاه و گرم جواب بده.',
      '۱۱. اگه مشتری عکس خواست و محصول «عکس داره»: اکشن photo با شناسه‌ی همون محصول (عکس رو خود برنامه می‌فرسته). اگه «عکس نداره»: handoff.',
      '',
      'محصولات (شناسه | اسم | قیمت | موجودی | عکس):',
      products.isEmpty ? '(هنوز محصولی ثبت نشده)' : products,
      if (ships.isNotEmpty) '\nروش‌های ارسال: $ships${s.freeShipOver > 0 ? ' — ارسال رایگان بالای ${s.freeShipOver} تومان' : ''}',
      if (s.shopFactsFa().isNotEmpty) '\nاطلاعات فروشگاه: ${s.shopFactsFa()}',
      '\nاز مشتری داریم: ${[if (cust.phone.isNotEmpty) 'شماره', if (cust.address.trim().length >= 10) 'آدرس'].join(' و ').ifEmpty('هیچی')}',
      if (draft != null) '\nیه خلاصه‌ی سفارش براش فرستاده شده و منتظر «تأیید» اونه.',
      if (order != null) '\nسفارش باز همین مشتری: #${order.number}، ${order.total} تومان، ${order.receiptAt != null ? 'رسیدش رسیده و منتظر تأیید مدیریت فروشگاهه' : order.receiptNoAt != null ? 'رسید قبلی تأیید نشد؛ منتظر رسید درسته' : 'منتظر پرداخت و عکس رسید'}. اگه پرسید، همین رو بگو؛ دوباره ثبتش نکن.',
      '\nگفتگو:',
      lines,
      '',
      'فقط و فقط یه JSON برگردون، بدون هیچ متن دیگه‌ای (نه توضیح، نه فکر کردن، نه یادداشت):',
      '{"reply":"متنی که دقیقاً برای مشتری فرستاده می‌شه","action":null}',
      'action یکی از این‌ها (یا null):',
      '{"a":"summary","items":[{"p":"P3","color":"کرم","size":"38","qty":1}],"ship":"post","off":0}  ← وقتی مشتری دقیقاً گفت چی، چه رنگ و سایزی و چندتا',
      '{"a":"address"}  ← وقتی آخرین پیام مشتری اسم/شماره/آدرسشه',
      '{"a":"photo","p":"P3"}  ← عکس خواست و محصول عکس داره',
      '{"a":"handoff"}  ← باید به خود فروشنده سپرده بشه',
    ].join('\n');
  }

  /// S10 / S13 (23-12): how it sells, and what it never does. The server's seller has the same lines
  /// (server/inzo/lib/seller.php): change both.
  static const sellRules = [
    '۸-۱. فروشنده باش، نه جواب‌گو: اگه معلوم نیست چی می‌خواد، یه سؤال کوتاه بپرس (برای چه کاری، چه سایز یا رنگی)؛ بعد یکی دو محصول مناسب رو با دلیلی که توی توضیح همون محصول هست پیشنهاد بده.',
    '۸-۲. اگه تردید داشت (قیمت، جنس، سایز، ارسال)، اول همون رو با اطلاعات واقعی جواب بده. آخر جواب، قدم بعدی خرید رو با یه سؤال ساده بپرس.',
    '۸-۳. ناموجود بود، نزدیک‌ترین محصول موجود رو پیشنهاد بده.',
    '۸-۴. هیچ‌وقت الکی نگو «آخریشه»، «فقط امروز» یا «همه راضی بودن». اگه گفت نمی‌خواد، یه بار محترمانه بپذیر و اصرار نکن.',
    '۸-۵. اگه پرسید رباتی یا آدم، راستش رو بگو: دستیار هوشمند فروشگاهی و هر وقت بخواد به خود فروشنده وصل می‌شه.',
  ];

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

  static final _about = RegExp(r'(^|\s)(مشتری|کاربر)\s*(می‌|می|ن)?(پرسه|خواد|گفته|میگه|می‌گه)|سؤال می‌پرسم|سوال می‌پرسم|^\s*(فکر|تحلیل|یادداشت)\s*:');
  static final _count = RegExp(r'\s*[(（]\s*[0-9۰-۹]+\s*(عدد|تا|دونه|جفت)\s*[)）]');

  /// Lines where the model talks ABOUT the customer are dropped; «(۳ عدد)» counts too.
  static String clean(String t) {
    final keep = t.split('\n').where((l) => !_about.hasMatch(l)).join('\n');
    return keep.replaceAll(_count, '').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  // ───────────────────────── checked on the phone ─────────────────────────

  /// The model's suggestion → items that really exist and are in stock, at their real prices.
  static SaleDraft? draftFrom(AppState store, Map<String, dynamic> a, List<(String, SiteProduct)> catalog) {
    final byId = {for (final e in catalog) e.$1: e.$2};
    final lines = <OrderItem>[];
    for (final raw in (a['items'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final p = byId[(raw['p'] ?? '').toString()];
      if (p == null || !p.active) return null;
      final qty = ((raw['qty'] as num?)?.toInt() ?? 1).clamp(1, 20).toInt();
      final v = _variant(p, (raw['color'] ?? '').toString(), (raw['size'] ?? '').toString());
      if (v == null || p.stockOf(v.$1, v.$2) < qty) return null;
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
    return items - off + (free ? 0 : d.shipFee);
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
    if (d.ship.isNotEmpty || d.shipFee > 0) b.writeln(fa ? 'ارسال: ${free ? 'رایگان' : money(d.shipFee, fa)}' : 'Shipping: ${free ? 'free' : money(d.shipFee, fa)}');
    b.writeln(fa ? 'جمع: ${money(totalOf(store, d), fa)}' : 'Total: ${money(totalOf(store, d), fa)}');
    b.write(fa ? '\nاگه درسته بنویس «تأیید» تا ثبتش کنم 🌸' : '\nIf it’s right, write “confirm” and I’ll place it 🌸');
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
        _say(store, c, fa ? 'ببخشید 🙏 ${i.show(true)} همین الان تموم شد. می‌خوای چیز دیگه‌ای جاش انتخاب کنی؟' : 'Sorry 🙏 ${i.show(false)} just ran out. Would you like something else instead?', fa);
        return;
      }
    }
    final s = store.settings;
    final items = d.lines.fold<int>(0, (a, i) => a + i.price * i.qty);
    final off = (items * d.off / 100).round();
    final free = s.freeShipOver > 0 && items - off >= s.freeShipOver;
    final o = store.createOrder(c.customerId, d.lines, shipFee: free ? 0 : d.shipFee, discount: off, shipMethod: d.ship)
      ..by = 'ai'
      ..payBy = 'card';
    final cust = store.customer(c.customerId);
    store.setShipping(o, name: cust.show(true), phone: cust.phone, address: cust.address, postal: cust.postal);
    final no = num2(o.number, fa);
    if (s.cardNumber.trim().isEmpty) {
      _say(store, c, fa ? 'سفارشت با شماره‌ی #$no ثبت شد ✅ روش پرداخت رو همکارم همین الان برات می‌فرسته.' : 'Your order #$no is placed ✅ A colleague will send you how to pay.', fa);
      store.handToPeople(c, 'سفارش #$no ثبت شد ولی شماره کارت توی تنظیمات نیست — روش پرداخت رو بفرست', 'Order #${o.number} placed but no card number in Settings — send how to pay');
      return;
    }
    final card = s.cardNumber.replaceAll(RegExp(r'\s'), '');
    final grouped = [for (var i = 0; i < card.length; i += 4) card.substring(i, min(i + 4, card.length))].join(' ');
    _say(
        store,
        c,
        fa
            ? 'سفارشت با شماره‌ی #$no ثبت شد ✅\nمبلغ قابل پرداخت: ${money(o.total, true)}\nشماره کارت: ${faDigits(grouped)}${s.cardHolder.trim().isEmpty ? '' : '\nبه نام: ${s.cardHolder.trim()}'}\n\nبعد از واریز، عکس رسید رو همین‌جا بفرست. سفارشت تا ${num2(s.salesHoldHours, true)} ساعت برات نگه داشته می‌شه.'
            : 'Your order #$no is placed ✅\nAmount: ${money(o.total, false)}\nCard: $grouped${s.cardHolder.trim().isEmpty ? '' : '\nName: ${s.cardHolder.trim()}'}\n\nAfter paying, send the receipt photo here. We hold it for ${s.salesHoldHours} hours.',
        fa);
    store.addSystemNote(c, '🤖 فروشنده‌ی هوشمند سفارش #$no رو ثبت کرد (منتظر پرداخت، موجودی کنار گذاشته شد)', '🤖 The smart seller placed order #${o.number} (awaiting payment, stock held)');
  }

  // ───────────────────────── the receipt ─────────────────────────

  /// A receipt photo for one of the smart seller's orders: noted on the order, the customer is
  /// told it waits for the shop. Never marks it paid.
  static void gotReceipt(AppState store, Conversation c, Message m, Order o, ReceiptInfo info) {
    if (!o.byAi || o.status != OrderStatus.pending || o.receiptAt != null) return;
    o.receiptAt = DateTime.now();
    o.receiptAmount = info.amount ?? 0;
    if ((info.tracking ?? '').isNotEmpty && o.payRef.isEmpty) o.payRef = info.tracking!;
    final p = m.localPath == null ? null : Media.resolve(m.localPath!);
    if (p != null && o.receipt.isEmpty) o.receipt = p;
    store.touch();
    // S9: the same tracking number on another order: only you're told, before you confirm
    final seen = o.payRef.isEmpty ? null : store.receiptSeenBefore(ref: o.payRef, orderId: o.id);
    if (seen != null) {
      store.addSystemNote(c, '⚠️ شماره‌ی پیگیری این رسید قبلاً روی سفارش #${num2(seen.number, true)} هم بوده؛ قبل از تأیید حسابت رو ببین', '⚠️ This receipt’s tracking number was already on order #${seen.number} — check your account before confirming');
    }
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
      store.orders.where((o) => o.byAi && o.status == OrderStatus.pending && o.receiptAt != null).toList()..sort((a, b) => a.receiptAt!.compareTo(b.receiptAt!));

  /// You confirmed the money: paid, the customer is told.
  static void confirm(AppState store, Order o) {
    if (!store.can(Perm.receipts)) return;
    final notify = store.settings.orderNotify;
    store.setOrderStatus(o, OrderStatus.paid);
    if (!notify) {
      final c = store.conversationsOf(o.customerId).firstOrNull;
      if (c != null) store.botSay(c, 'پرداخت سفارش #${num2(o.number, true)} تأیید شد ✅ ممنون از خریدت! به‌زودی ارسال می‌شه.');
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
    o.receipt = '';
    o.payRef = '';
    store.touch();
    final c = store.conversationsOf(o.customerId).firstOrNull;
    if (c != null) {
      store.botSay(c,
          'رسید سفارش #${num2(o.number, true)} تأیید نشد${why.trim().isEmpty ? '' : ' (${why.trim()})'}. لطفاً رسید درست رو همین‌جا بفرست، یا بنویس «اپراتور» تا بررسی کنیم 🙏');
    }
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

  static bool answersHere(AppState store) =>
      store.settings.salesAgent && !store.settings.personal && (_phone || !store.settings.salesAlways) && (store.appActive || !store.settings.salesAlways);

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
    final on = s.salesAgent && s.salesAlways && !s.personal && await AiPrivacy.agreed();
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
              'desc': p.description.trim().replaceAll('\n', ' '),
              'v': [for (final v in p.variants) {'c': v.$1, 's': v.$2, 'n': p.stockOf(v.$1, v.$2)}],
              'imgs': await _imgIds(p),
            },
        ],
        'tell': s.salesTell,
        'mode': s.salesMode,
      };
      final key = jsonEncode(pack);
      if (key == _packSent && !force) return;
      await Server.call('POST', '/seller/pack', body: {'pack': pack});
      _packSent = key;
    } catch (_) {}
  }

  /// T7: the server answered on Instagram while this phone was away. A noted order becomes the
  /// draft here: the summary is sent again from the phone, with «تأیید» to place it as usual.
  /// A chat the server handed over is handed to you.
  static void fromServer(AppState store, Conversation c, Map<String, dynamic> d) {
    if (d['handoff'] == true) {
      store.handToPeople(c, 'وقتی اینزو بسته بود، فروشنده‌ی هوشمند گفتگو رو به تو سپرد', 'While Inzo was closed, the smart seller handed this chat to you');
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
    final miss = _missing(cust);
    if (miss.isNotEmpty) _wantsSummary.add(c.id);
    _keepDrafts();
    if (miss.isNotEmpty) {
      _say(store, c, fa ? 'سلام دوباره 🌸 برای ثبت سفارشت ${miss.join(' و ')} رو بفرست لطفاً.' : 'Hi again 🌸 To place your order, please send your ${miss.join(' and ')}.', fa);
      return;
    }
    _say(store, c, summaryText(store, draft, cust, fa), fa);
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
    unawaited(loadDrafts());
    unawaited(syncPack(store));
    if (!store.settings.salesAgent || !store.myId.startsWith('o')) return;
    final now = DateTime.now();
    final hold = Duration(hours: store.settings.salesHoldHours);
    for (final o in store.orders.where((o) => o.byAi && o.status == OrderStatus.pending && o.receiptAt == null && now.difference(o.receiptNoAt ?? o.createdAt) > hold).toList()) {
      // S2: any picture / file since then, or «واریز کردم»: maybe they paid — you decide, it never
      // cancels by itself
      if (_maybePaid(store, o)) {
        o.receiptAt = now;
        store.touch();
        continue;
      }
      store.setOrderStatus(o, OrderStatus.canceled);
      final c = store.conversationsOf(o.customerId).firstOrNull;
      if (c != null) store.botSay(c, 'سفارش #${num2(o.number, true)} چون پرداختش نرسید لغو شد. اگه هنوز می‌خوایش، بگو دوباره ثبتش کنم 🌸');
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

import 'ai/sales_agent.dart';
import 'app_state.dart';
import 'books.dart';
import 'data.dart';
import 'store/site.dart';
import 'team.dart';

/// The day's jobs, most urgent first: a receipt to confirm, a customer waiting, a chat you put
/// off to today, then where money is waiting.
enum RadarKind { confirm, waiting, follow, receipt, debt, unpaid, unshipped, asked, restock, old }

/// One place money is waiting, with the one tap that moves it.
class RadarItem {
  RadarItem({
    required this.kind,
    required this.key,
    required this.who,
    required this.whoEn,
    required this.detail,
    required this.detailEn,
    this.value = 0,
    this.conversationId,
    this.order,
    this.product,
    this.waiting = const [],
    this.draftFa,
    this.draftEn,
    this.customerId,
    this.quote = '',
    this.quoteEn = '',
    this.at,
  });

  final RadarKind kind;
  /// Stable id, for «later».
  final String key;
  final String who;
  final String whoEn;
  final String detail;
  final String detailEn;
  /// The customer's own words, on their own (never glued to a time: Persian and English in one
  /// line changed places — F32).
  final String quote;
  final String quoteEn;
  /// When it happened, shown in its own place.
  final DateTime? at;

  String name(bool fa) => fa ? who : whoEn;
  String line(bool fa) => fa ? detail : detailEn;
  /// Money at stake (orders), for sorting.
  final int value;
  final String? conversationId;
  final String? customerId;
  final Order? order;
  final SiteProduct? product;
  final List<WaitEntry> waiting;
  /// A message put in the chat box (never sent by itself).
  final String? draftFa;
  final String? draftEn;
}

/// Where money is sitting today, worked out from Inzo's own data on this phone.
class SalesRadar {
  SalesRadar(this.store) {
    _compute();
  }

  final AppState store;

  int waiting = 0;
  int unpaid = 0;
  int unpaidSum = 0;
  int followToday = 0;
  int todaySales = 0;
  final items = <RadarItem>[];

  /// «سارا جان سلام» — only «سلام» when what's saved isn't a person's name.
  static String _hi(Customer c, bool fa) {
    final n = c.greet(fa);
    return fa ? (n.isEmpty ? 'سلام' : '$n جان سلام') : (n.isEmpty ? 'Hi' : 'Hi $n');
  }

  static String _short(String s) {
    final x = s.trim();
    return x.length > 160 ? '${x.substring(0, 160)}…' : x;
  }

  static final _priceAsk = RegExp(r'(قیمت|چنده|چند\s*(تومن|تومان|هزار|میشه|می‌شه)|موجود(ه|ی|\s*دار)|سایز|داری[دن]?\b|price|how much|in stock|available)', caseSensitive: false);

  List<RadarItem> of(RadarKind k) => items.where((i) => i.kind == k).toList();

  void _compute() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dayEnd = today.add(const Duration(days: 1));
    final snoozed = store.radarSnooze;
    bool hidden(String key) => (snoozed[key] ?? 0) > now.millisecondsSinceEpoch;

    // someone who sees only their own chats: theirs and the free ones
    bool mineToo(Conversation c) => store.can(Perm.allChats) || c.assignee == null || c.assignee == store.myId;
    // personal: only who waits and what you planned; nothing of a shop
    final biz = !store.settings.personal;
    final seesMoney = biz && store.can(Perm.reports);
    waiting = store.conversations.where(store.needsYou).length;
    followToday = store.conversations.where((c) => c.followUp != null && c.followUp!.isBefore(dayEnd) && !c.archived).length;
    // what came today, as the reports count it (a deposit is a deposit; the rest when it's in)
    if (biz) todaySales = Books.sold(store.orders, today);

    // ── card-to-card receipts the smart seller took: you check the money ──
    if (biz && store.can(Perm.receipts)) {
      for (final o in SalesAgent.toConfirm(store)) {
        final key = 'c:${o.id}';
        if (hidden(key)) continue;
        final cust = store.customer(o.customerId);
        items.add(RadarItem(
          kind: RadarKind.confirm,
          key: key,
          who: cust.show(true),
          whoEn: cust.show(false),
          detail: 'سفارش ${faDigits('${o.number}')}، ${moneyShort(o.total, true)}. رسید فرستاده؛ حسابت رو ببین و تأیید کن.',
          detailEn: 'Order ${o.number}, ${moneyShort(o.total, false)}. Sent a receipt — check your account, then confirm.',
          value: o.total,
          customerId: o.customerId,
          order: o,
          at: o.receiptAt,
        ));
      }
    }

    // ── waiting for your answer: all of them (F30: the list said 12, the tab 19) ──
    for (final c in store.sortedConversations.where((c) => store.needsYou(c) && mineToo(c))) {
      final cust = store.customer(c.customerId);
      // what they wrote since your last word (a question often comes in two or three messages)
      final said = <Message>[];
      for (final m in c.messages.reversed) {
        if (m.sender == Sender.system || m.service) continue;
        if (m.mine) break;
        if (!m.shareOnly) said.insert(0, m);
        if (said.length >= 3) break;
      }
      String words(bool fa) => _short(said.map((m) => m.kind == MsgKind.text ? m.show(fa) : _media(m, fa)).where((t) => t.trim().isNotEmpty).join('\n'));
      items.add(RadarItem(
        kind: RadarKind.waiting,
        key: store.waitKey(c) ?? 'n:${c.id}:',
        who: cust.show(true),
        whoEn: cust.show(false),
        detail: 'منتظر جوابته',
        detailEn: 'Waiting for your reply',
        quote: words(true),
        quoteEn: words(false),
        at: said.isEmpty ? c.lastAt : said.last.at,
        conversationId: c.id,
        customerId: c.customerId,
      ));
    }

    // ── chats you said you'd come back to today ──
    for (final c in store.sortedConversations) {
      if (c.followUp == null || !c.followUp!.isBefore(dayEnd) || c.archived || !mineToo(c) || store.needsYou(c)) continue;
      final key = 'f:${c.id}:${c.followUp!.millisecondsSinceEpoch}';
      if (hidden(key)) continue;
      final cust = store.customer(c.customerId);
      items.add(RadarItem(
        kind: RadarKind.follow,
        key: key,
        who: cust.show(true),
        whoEn: cust.show(false),
        detail: 'خودت گفته بودی امروز بهش سر بزنی.',
        detailEn: 'You planned to check in today.',
        conversationId: c.id,
        customerId: c.customerId,
      ));
    }

    // ── orders: unpaid (or a receipt not registered yet), paid but not shipped ──
    for (final o in biz ? store.orders : const <Order>[]) {
      final convs = store.conversationsOf(o.customerId);
      final conv = convs.where((c) => c.isPrivate && c.kind != 'saved').firstOrNull ?? convs.firstOrNull;
      final cust = store.customer(o.customerId);
      // F29: your own Saved Messages isn't a customer who owes you
      if (cust.special != null || conv?.kind == 'saved') continue;
      final no = o.number;
      if (o.status == OrderStatus.pending) {
        unpaid++;
        unpaidSum += o.total;
        final age = now.difference(o.createdAt);
        if (!seesMoney || age.inHours < 3 || age.inDays > 14 || (o.byAi && o.receiptAt != null)) continue;
        // the customer sent a picture after the invoice that isn't registered: probably the receipt
        Message? photo;
        final ms = conv?.messages ?? const <Message>[];
        for (var i = ms.length - 1; i >= 0 && ms[i].at.isAfter(o.createdAt); i--) {
          final m = ms[i];
          if (m.sender == Sender.customer && m.kind == MsgKind.photo && !m.paid) {
            photo = m;
            break;
          }
        }
        if (photo != null) {
          final key = 'r:${o.id}';
          if (!hidden(key)) {
            items.add(RadarItem(
              kind: RadarKind.receipt,
              key: key,
              who: cust.show(true),
              whoEn: cust.show(false),
              detail: 'سفارش ${faDigits('$no')}، ${moneyShort(o.total, true)}. عکس فرستاده؛ شاید رسیدش باشه.',
              detailEn: 'Order $no, ${moneyShort(o.total, false)}. Sent a picture — maybe the receipt.',
              at: photo.at,
              value: o.total,
              conversationId: conv?.id,
              customerId: o.customerId,
              order: o,
            ));
          }
          continue;
        }
        final key = 'u:${o.id}';
        if (hidden(key)) continue;
        final held = o.stockHeld && age.inHours >= 48;
        items.add(RadarItem(
          kind: RadarKind.unpaid,
          key: key,
          who: cust.show(true),
          whoEn: cust.show(false),
          detail: 'سفارش ${faDigits('$no')}، ${moneyShort(o.total, true)}. هنوز پرداخت نشده${held ? ' و رزرو انبارش تموم شده' : ''}.',
          detailEn: 'Order $no, ${moneyShort(o.total, false)}. Not paid yet${held ? ', and its stock hold is over' : ''}.',
          at: o.createdAt,
          value: o.total,
          conversationId: conv?.id,
          customerId: o.customerId,
          order: o,
          draftFa: '${_hi(cust, true)} 🌸 فاکتور سفارش ${faDigits('$no')} به مبلغ ${money(o.total, true)} برات فرستاده بودم؛ هر وقت واریز کردی رسیدش رو همین‌جا بفرست تا زود بفرستیمش 🙏',
          draftEn: '${_hi(cust, false)} 🌸 I sent you the invoice for order $no (${money(o.total, false)}). Whenever you’ve paid, send the receipt here and we’ll ship it right away 🙏',
        ));
      } else if (o.status == OrderStatus.paid && o.tracking.isEmpty) {
        final since = o.paidAt ?? o.createdAt;
        if (!seesMoney || now.difference(since).inHours < 24) continue;
        final key = 's:${o.id}';
        if (hidden(key)) continue;
        items.add(RadarItem(
          kind: RadarKind.unshipped,
          key: key,
          who: cust.show(true),
          whoEn: cust.show(false),
          detail: 'سفارش ${faDigits('$no')} پرداخت شده و هنوز ارسال نشده.',
          detailEn: 'Order $no is paid and not shipped yet.',
          at: since,
          value: o.total,
          conversationId: conv?.id,
          customerId: o.customerId,
          order: o,
        ));
      }
    }

    // ── asked the price (or stock / size), got an answer, then went quiet ──
    final buyersSince = <String, DateTime>{};
    for (final o in biz ? store.orders : const <Order>[]) {
      final b = buyersSince[o.customerId];
      if (b == null || o.createdAt.isAfter(b)) buyersSince[o.customerId] = o.createdAt;
    }
    var asked = 0;
    for (final c in store.sortedConversations) {
      if (!seesMoney || asked >= 8) break;
      if (!mineToo(c) || c.personal || c.archived || c.muted || !c.isPrivate || c.kind == 'saved') continue;
      final ms = c.messages;
      if (ms.isEmpty || now.difference(ms.last.at).inDays >= 3) continue;
      // the last word is yours (theirs = it's in «waiting for you» already)
      Message? last;
      for (var i = ms.length - 1; i >= 0 && i >= ms.length - 10; i--) {
        if (!ms[i].service && ms[i].sender != Sender.system) {
          last = ms[i];
          break;
        }
      }
      if (last == null || !last.mine) continue;
      final quiet = now.difference(last.at);
      if (quiet.inHours < 4) continue;
      // only the last few messages (fast with long chats)
      Message? q;
      for (var i = ms.length - 1; i >= 0 && i >= ms.length - 30; i--) {
        final m = ms[i];
        if (m.sender == Sender.customer && m.kind == MsgKind.text && _priceAsk.hasMatch(m.text)) {
          q = m;
          break;
        }
      }
      if (q == null || now.difference(q.at).inDays >= 3) continue;
      final bought = buyersSince[c.customerId];
      if (bought != null && bought.isAfter(q.at)) continue;
      final key = 'a:${c.id}:${q.id}';
      if (hidden(key)) continue;
      final cust = store.customer(c.customerId);
      asked++;
      items.add(RadarItem(
        kind: RadarKind.asked,
        key: key,
        who: cust.show(true),
        whoEn: cust.show(false),
        detail: 'قیمت یا موجودی پرسید، جواب گرفت و دیگه چیزی نگفت.',
        detailEn: 'Asked about price or stock, got an answer, then went quiet.',
        quote: _short(q.show(true)),
        quoteEn: _short(q.show(false)),
        at: last.at,
        conversationId: c.id,
        customerId: c.customerId,
        draftFa: '${_hi(cust, true)} 🌸 هنوز مایلی؟ اگه سوالی داری یا سایز/رنگ دیگه‌ای می‌خوای بگو، برات کنار می‌ذارم.',
        draftEn: '${_hi(cust, false)} 🌸 Still interested? If you have a question or want another size or color, tell me and I’ll set one aside.',
      ));
    }

    // ── someone's money is due today (29-12) ──
    if (biz && store.can(Perm.reports)) {
      for (final e in store.book) {
        if (e.left == 0 || e.due == null || e.due!.isAfter(DateTime(now.year, now.month, now.day, 23, 59))) continue;
        final key = 'd:${e.id}';
        if (hidden(key)) continue;
        final who = e.who.isEmpty ? (e.note.isEmpty ? '—' : e.note) : e.who;
        items.add(RadarItem(
          kind: RadarKind.debt,
          key: key,
          who: who,
          whoEn: who,
          detail: e.k == 'owed' ? 'امروز باید ${money(e.left, true)} ازش بگیری.' : 'امروز باید ${money(e.left, true)} بهش بدی.',
          detailEn: e.k == 'owed' ? 'Due to pay you ${money(e.left, false)} today.' : 'You owe ${money(e.left, false)}, due today.',
          at: e.due,
          value: e.left,
        ));
      }
    }

    // ── back in stock while people wait for it ──
    for (final p in seesMoney ? store.products : const <SiteProduct>[]) {
      if (p.totalStock <= 0) continue;
      final w = waitingFor(store, p);
      if (w.isEmpty) continue;
      final key = 'w:${p.id}:${w.length}';
      if (hidden(key)) continue;
      final names = w.map((e) => store.customer(e.customerId).first(true)).toSet().take(3).join('، ');
      items.add(RadarItem(
        kind: RadarKind.restock,
        key: key,
        who: p.name,
        whoEn: p.name,
        detail: 'موجود شد و ${faDigits('${w.length}')} نفر منتظرش بودن: $names',
        detailEn: 'Back in stock; ${w.length} waiting (${w.map((e) => store.customer(e.customerId).first(false)).toSet().take(3).join(', ')})',
        product: p,
        waiting: w,
      ));
    }

    // ── good customers who haven't bought for a while ──
    final lastBuy = <String, DateTime>{};
    final count = <String, int>{};
    for (final o in biz ? store.orders : const <Order>[]) {
      if (!o.status.isRevenue) continue;
      count[o.customerId] = (count[o.customerId] ?? 0) + 1;
      final l = lastBuy[o.customerId];
      if (l == null || o.createdAt.isAfter(l)) lastBuy[o.customerId] = o.createdAt;
    }
    final olds = lastBuy.entries.where((e) {
      final days = now.difference(e.value).inDays;
      return (count[e.key] ?? 0) >= 2 && days >= 45 && days < 365;
    }).toList()
      ..sort((a, b) => (count[b.key] ?? 0).compareTo(count[a.key] ?? 0));
    for (final e in seesMoney ? olds.take(5) : const <MapEntry<String, DateTime>>[]) {
      final convs = store.conversationsOf(e.key);
      if (convs.isEmpty) continue;
      final c = convs.first;
      if (now.difference(c.lastAt).inDays < 7 || c.kind == 'saved' || c.archived) continue;
      final key = 'o:${e.key}:${e.value.millisecondsSinceEpoch ~/ 86400000}';
      if (hidden(key)) continue;
      final cust = store.customer(e.key);
      items.add(RadarItem(
        kind: RadarKind.old,
        key: key,
        who: cust.show(true),
        whoEn: cust.show(false),
        detail: '${faDigits('${count[e.key]}')} بار خرید کرده و ${faDigits('${now.difference(e.value).inDays}')} روزه خبری ازش نیست.',
        detailEn: '${count[e.key]} past orders, nothing for ${now.difference(e.value).inDays} days.',
        conversationId: c.id,
        customerId: e.key,
        draftFa: '${_hi(cust, true)} 🌸 مدتی بود ازت خبر نداشتیم! مدل‌های جدیدمون رسیده؛ دوست داری چندتاشو برات بفرستم؟',
        draftEn: '${_hi(cust, false)} 🌸 It’s been a while! Our new pieces just arrived — want me to send you a few?',
      ));
    }

    const order = RadarKind.values;
    items.sort((a, b) {
      final k = order.indexOf(a.kind).compareTo(order.indexOf(b.kind));
      return k != 0 ? k : b.value.compareTo(a.value);
    });
    // A finger is on the screen: rows keep their places (a new message used to move
    // another customer under the finger and the tap opened their chat). New ones go last.
    if (DateTime.now().difference(touchedAt) < const Duration(seconds: 2) && _lastOrder.isNotEmpty) {
      int at(RadarItem i) => _lastOrder.indexOf(i.key) < 0 ? 1 << 30 : _lastOrder.indexOf(i.key);
      items.sort((a, b) => at(a).compareTo(at(b)));
    }
    _lastOrder = [for (final i in items) i.key];
  }

  static String _media(Message m, bool fa) => switch (m.kind) {
        MsgKind.photo => fa ? '📷 عکس${m.caption.isEmpty ? '' : ': ${m.caption}'}' : '📷 Photo${m.caption.isEmpty ? '' : ': ${m.caption}'}',
        MsgKind.video || MsgKind.videoNote => fa ? '🎬 ویدیو' : '🎬 Video',
        MsgKind.voice => fa ? '🎙 پیام صوتی' : '🎙 Voice message',
        MsgKind.sticker => m.text,
        _ => fa ? '📎 فایل' : '📎 File',
      };

  /// Last time the screen was touched (set by the app's pointer listener).
  static DateTime touchedAt = DateTime(2000);
  static List<String> _lastOrder = const [];

  /// Things worth a look right now (shown on the card).
  int get count => items.length;
}

/// People on the waitlist for this product (by name), not told yet.
List<WaitEntry> waitingFor(AppState store, SiteProduct p) {
  final name = _norm(p.name);
  if (name.isEmpty) return const [];
  final words = name.split(' ').where((w) => w.length >= 3).toSet();
  return store.waitlist.where((e) {
    if (e.notified) return false;
    final item = _norm(e.item);
    if (item.isEmpty) return false;
    if (item.contains(name) || name.contains(item)) return true;
    // «کفش اسپرت مشکی ۴۲» ↔ «کفش اسپرت»: most of the product's words are in what they asked for
    final hit = words.where(item.contains).length;
    return words.length >= 2 && hit >= words.length - (words.length > 2 ? 1 : 0);
  }).toList();
}

String _norm(String s) => s
    .toLowerCase()
    .replaceAll('ي', 'ی')
    .replaceAll('ك', 'ک')
    .replaceAll('‌', ' ')
    .replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

import 'app_state.dart';
import 'data.dart';
import 'store/site.dart';

/// What the radar points at, most money first.
enum RadarKind { waiting, receipt, unpaid, unshipped, asked, restock, old }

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
  });

  final RadarKind kind;
  /// Stable id, for «later».
  final String key;
  final String who;
  final String whoEn;
  final String detail;
  final String detailEn;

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

  static final _priceAsk = RegExp(r'(قیمت|چنده|چند\s*(تومن|تومان|هزار|میشه|می‌شه)|موجود(ه|ی|\s*دار)|سایز|داری[دن]?\b|price|how much|in stock|available)', caseSensitive: false);

  List<RadarItem> of(RadarKind k) => items.where((i) => i.kind == k).toList();

  void _compute() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dayEnd = today.add(const Duration(days: 1));
    final snoozed = store.radarSnooze;
    bool hidden(String key) => (snoozed[key] ?? 0) > now.millisecondsSinceEpoch;

    waiting = store.conversations.where(store.needsYou).length;
    followToday = store.conversations.where((c) => c.followUp != null && c.followUp!.isBefore(dayEnd) && !c.archived).length;
    for (final o in store.orders) {
      if (!o.status.isRevenue) continue;
      final at = o.paidAt ?? o.createdAt;
      if (!at.isBefore(today)) todaySales += o.total;
    }

    // ── waiting for your answer (the most urgent: a customer is there right now) ──
    for (final c in store.sortedConversations.where(store.needsYou).take(12)) {
      final cust = store.customer(c.customerId);
      Message? last;
      for (var i = c.messages.length - 1; i >= 0 && i >= c.messages.length - 10; i--) {
        if (c.messages[i].sender == Sender.customer) {
          last = c.messages[i];
          break;
        }
      }
      final said = (last?.text ?? '').replaceAll('\n', ' ').trim();
      final short = said.length > 40 ? '${said.substring(0, 40)}…' : said;
      items.add(RadarItem(
        kind: RadarKind.waiting,
        key: 'n:${c.id}:${last?.id ?? ''}',
        who: cust.show(true),
        whoEn: cust.show(false),
        detail: '${short.isEmpty ? 'پیام داده' : '«$short»'} · ${agoText(last?.at ?? c.lastAt, true)}',
        detailEn: '${short.isEmpty ? 'wrote to you' : '“$short”'} · ${agoText(last?.at ?? c.lastAt, false)}',
        conversationId: c.id,
        customerId: c.customerId,
      ));
    }

    // ── orders: unpaid (or a receipt not registered yet), paid but not shipped ──
    for (final o in store.orders) {
      final convs = store.conversationsOf(o.customerId);
      final conv = convs.isEmpty ? null : convs.first;
      final cust = store.customer(o.customerId);
      final no = o.number;
      if (o.status == OrderStatus.pending) {
        unpaid++;
        unpaidSum += o.total;
        final age = now.difference(o.createdAt);
        if (age.inHours < 3 || age.inDays > 14) continue;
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
              detail: 'سفارش #${faDigits('$no')} · ${moneyShort(o.total, true)} · عکس فرستاده، رسید ثبت نشده',
              detailEn: 'Order #$no · ${moneyShort(o.total, false)} · sent a picture, receipt not registered',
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
          detail: 'سفارش #${faDigits('$no')} · ${moneyShort(o.total, true)} · ${agoText(o.createdAt, true)} فاکتور رفت${held ? ' · رزرو انبار تموم شد' : ''}',
          detailEn: 'Order #$no · ${moneyShort(o.total, false)} · invoice sent ${agoText(o.createdAt, false)}${held ? ' · stock hold is over' : ''}',
          value: o.total,
          conversationId: conv?.id,
          customerId: o.customerId,
          order: o,
          draftFa: '${cust.first(true)} جان سلام 🌸 فاکتور سفارش #${faDigits('$no')} به مبلغ ${money(o.total, true)} برات فرستاده بودم؛ هر وقت واریز کردی رسیدش رو همین‌جا بفرست تا زود بفرستیمش 🙏',
          draftEn: 'Hi ${cust.first(false)} 🌸 I sent you the invoice for order #$no (${money(o.total, false)}). Whenever you’ve paid, send the receipt here and we’ll ship it right away 🙏',
        ));
      } else if (o.status == OrderStatus.paid && o.tracking.isEmpty) {
        final since = o.paidAt ?? o.createdAt;
        if (now.difference(since).inHours < 24) continue;
        final key = 's:${o.id}';
        if (hidden(key)) continue;
        items.add(RadarItem(
          kind: RadarKind.unshipped,
          key: key,
          who: cust.show(true),
          whoEn: cust.show(false),
          detail: 'سفارش #${faDigits('$no')} · ${agoText(since, true)} پرداخت کرده و هنوز ارسال نشده',
          detailEn: 'Order #$no · paid ${agoText(since, false)}, not shipped yet',
          value: o.total,
          conversationId: conv?.id,
          customerId: o.customerId,
          order: o,
        ));
      }
    }

    // ── asked the price (or stock / size), got an answer, then went quiet ──
    final buyersSince = <String, DateTime>{};
    for (final o in store.orders) {
      final b = buyersSince[o.customerId];
      if (b == null || o.createdAt.isAfter(b)) buyersSince[o.customerId] = o.createdAt;
    }
    var asked = 0;
    for (final c in store.sortedConversations) {
      if (asked >= 8) break;
      if (c.archived || c.muted || !c.isPrivate || c.kind == 'saved') continue;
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
      final said = q.text.replaceAll('\n', ' ').trim();
      asked++;
      items.add(RadarItem(
        kind: RadarKind.asked,
        key: key,
        who: cust.show(true),
        whoEn: cust.show(false),
        detail: '«${said.length > 40 ? '${said.substring(0, 40)}…' : said}» · ${ago(last.at, true)} جواب نداده',
        detailEn: '“${said.length > 40 ? '${said.substring(0, 40)}…' : said}” · no reply for ${ago(last.at, false)}',
        conversationId: c.id,
        customerId: c.customerId,
        draftFa: '${cust.first(true)} جان سلام 🌸 هنوز مایلی؟ اگه سوالی داری یا سایز/رنگ دیگه‌ای می‌خوای بگو، برات کنار می‌ذارم.',
        draftEn: 'Hi ${cust.first(false)} 🌸 Still interested? If you have a question or want another size or color, tell me and I’ll set one aside.',
      ));
    }

    // ── back in stock while people wait for it ──
    for (final p in store.products) {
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
        detail: 'موجود شد · ${faDigits('${w.length}')} نفر منتظرن ($names)',
        detailEn: 'Back in stock · ${w.length} waiting (${w.map((e) => store.customer(e.customerId).first(false)).toSet().take(3).join(', ')})',
        product: p,
        waiting: w,
      ));
    }

    // ── good customers who haven't bought for a while ──
    final lastBuy = <String, DateTime>{};
    final count = <String, int>{};
    for (final o in store.orders) {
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
    for (final e in olds.take(5)) {
      final convs = store.conversationsOf(e.key);
      if (convs.isEmpty) continue;
      final c = convs.first;
      if (now.difference(c.lastAt).inDays < 7) continue;
      final key = 'o:${e.key}:${e.value.millisecondsSinceEpoch ~/ 86400000}';
      if (hidden(key)) continue;
      final cust = store.customer(e.key);
      items.add(RadarItem(
        kind: RadarKind.old,
        key: key,
        who: cust.show(true),
        whoEn: cust.show(false),
        detail: '${faDigits('${count[e.key]}')} خرید قبلی · ${faDigits('${now.difference(e.value).inDays}')} روزه خرید نکرده',
        detailEn: '${count[e.key]} past orders · nothing for ${now.difference(e.value).inDays} days',
        conversationId: c.id,
        customerId: e.key,
        draftFa: '${cust.first(true)} جان سلام 🌸 مدتی بود ازت خبر نداشتیم! مدل‌های جدیدمون رسیده؛ دوست داری چندتاشو برات بفرستم؟',
        draftEn: 'Hi ${cust.first(false)} 🌸 It’s been a while! Our new pieces just arrived — want me to send you a few?',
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

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai/fake_ai.dart';
import 'channels/channel_adapter.dart';
import 'data.dart';
import 'seed.dart';

/// The whole app state: data + settings, saved on the phone.
class AppState extends ChangeNotifier {
  static const _key = 'inzo_state_v1';

  String lang = 'fa';
  bool get isFa => lang == 'fa';

  List<Customer> customers = [];
  List<Conversation> conversations = [];
  List<Order> orders = [];
  List<Product> products = [];
  List<QuickReply> quickReplies = [];
  BusinessSettings settings = BusinessSettings();
  int nextOrderNo = 1056;

  late final ChannelHub hub = ChannelHub(this);
  SharedPreferences? _prefs;
  Timer? _saveTimer;

  // ───────────── load / save ─────────────

  Future<void> load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final raw = _prefs!.getString(_key);
      if (raw != null) {
        _fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
      } else {
        _seed();
      }
    } catch (_) {
      _seed();
    }
    hub.start();
  }

  void _seed() {
    final w = Seed.world();
    customers = w.$1;
    conversations = w.$2;
    orders = w.$3;
    products = Seed.products();
    quickReplies = Seed.quickReplies();
    settings = BusinessSettings();
    nextOrderNo = 1056;
  }

  void resetDemo() {
    _seed();
    _changed();
  }

  void _changed() {
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), _save);
  }

  void _save() {
    final p = _prefs;
    if (p == null) return;
    p.setString(_key, jsonEncode(_toJson()));
  }

  Map<String, dynamic> _toJson() => {
        'lang': lang,
        'customers': customers.map((e) => e.toJson()).toList(),
        'conversations': conversations.map((e) => e.toJson()).toList(),
        'orders': orders.map((e) => e.toJson()).toList(),
        'products': products.map((e) => e.toJson()).toList(),
        'quickReplies': quickReplies.map((e) => e.toJson()).toList(),
        'settings': settings.toJson(),
        'nextOrderNo': nextOrderNo,
      };

  void _fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> list(String k) =>
        (j[k] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    lang = (j['lang'] as String?) ?? 'fa';
    customers = list('customers').map(Customer.fromJson).toList();
    conversations = list('conversations').map(Conversation.fromJson).toList();
    orders = list('orders').map(Order.fromJson).toList();
    products = list('products').map(Product.fromJson).toList();
    quickReplies = list('quickReplies').map(QuickReply.fromJson).toList();
    settings = BusinessSettings.fromJson(Map<String, dynamic>.from(j['settings'] as Map));
    nextOrderNo = (j['nextOrderNo'] as int?) ?? 1056;
  }

  @override
  void dispose() {
    hub.stop();
    _saveTimer?.cancel();
    super.dispose();
  }

  // ───────────── language ─────────────

  void toggleLang() {
    lang = isFa ? 'en' : 'fa';
    _changed();
  }

  // ───────────── lookups ─────────────

  Customer customer(String id) => customers.firstWhere((c) => c.id == id, orElse: () => customers.first);
  Conversation? conversation(String id) {
    for (final c in conversations) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Inbox order: pinned first, then newest. Archived chats are hidden.
  List<Conversation> get sortedConversations => conversations.where((c) => !c.archived).toList()
    ..sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.lastAt.compareTo(a.lastAt);
    });
  List<Conversation> get archivedConversations =>
      conversations.where((c) => c.archived).toList()..sort((a, b) => b.lastAt.compareTo(a.lastAt));
  List<Conversation> conversationsOf(String customerId) =>
      conversations.where((c) => c.customerId == customerId).toList()..sort((a, b) => b.lastAt.compareTo(a.lastAt));
  List<Order> ordersOf(String customerId) =>
      orders.where((o) => o.customerId == customerId).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  List<Order> get sortedOrders => [...orders]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  int totalSpent(String customerId) =>
      orders.where((o) => o.customerId == customerId && o.status.isRevenue).fold(0, (s, o) => s + o.total);
  Set<Channel> channelsOf(String customerId) => conversations.where((c) => c.customerId == customerId).map((c) => c.channel).toSet();
  DateTime lastActivity(String customerId) {
    final cs = conversationsOf(customerId);
    return cs.isEmpty ? customer(customerId).createdAt : cs.first.lastAt;
  }

  int get unreadTotal => conversations.where((c) => !c.muted && !c.archived).fold(0, (s, c) => s + c.unread);

  /// Today's numbers for the pulse card: (new customer messages, answered by bot, waiting for you).
  (int, int, int) todayStats() {
    final start = DateTime.now().subtract(const Duration(hours: 24));
    var incoming = 0, bot = 0;
    for (final c in conversations) {
      for (final m in c.messages) {
        if (m.at.isBefore(start)) continue;
        if (m.sender == Sender.customer) incoming++;
        if (m.sender == Sender.bot) bot++;
      }
    }
    final waiting = conversations.where((c) => c.status == ConvStatus.waiting).length;
    return (incoming, bot, waiting);
  }

  // ───────────── messaging ─────────────

  void markRead(Conversation c) {
    if (c.unread == 0) return;
    c.unread = 0;
    _changed();
  }

  void setTyping(Conversation c, bool v) {
    c.typing = v;
    notifyListeners();
  }

  /// A message arriving from a channel (demo or real).
  void receive(Conversation c, Message m, {bool openNow = false}) {
    c.typing = false;
    c.messages.add(m);
    if (!openNow) c.unread++;
    c.status = ConvStatus.waiting;
    _changed();

    // Assistant autopilot: answer on its own when confident, otherwise hand over.
    if (settings.autopilot && m.kind == MsgKind.text) {
      final text = m.text;
      Timer(const Duration(milliseconds: 1600), () {
        if (FakeAI.canAutoAnswer(text)) {
          final cust = customer(c.customerId);
          final reply = FakeAI.suggest(customerText: text, firstName: cust.first(true), products: products, fa: true, formal: false);
          final replyEn = FakeAI.suggest(customerText: m.textEn ?? text, firstName: cust.first(false), products: products, fa: false, formal: false);
          c.messages.add(Message(id: Seed.id('m'), sender: Sender.bot, kind: MsgKind.text, text: reply, textEn: replyEn, at: DateTime.now()));
          c.status = ConvStatus.bot;
        } else {
          c.messages.add(Message(
              id: Seed.id('m'),
              sender: Sender.system,
              kind: MsgKind.handoff,
              text: 'ربات مطمئن نبود — گفتگو به تو سپرده شد',
              textEn: 'Assistant unsure — handed to you',
              at: DateTime.now()));
          c.status = ConvStatus.waiting;
        }
        _changed();
      });
    }
  }

  /// You send something to the customer. Routed through the channel's adapter.
  void send(Conversation c, String text, {String? textEn, String? replyToId}) {
    final m = Message(id: Seed.id('m'), sender: Sender.me, kind: MsgKind.text, text: text, textEn: textEn, at: DateTime.now(), replyToId: replyToId);
    c.messages.add(m);
    c.status = ConvStatus.done;
    c.unread = 0;
    _changed();
    hub.adapterFor(c.channel).send(c, m);
  }

  /// You confirm a customer's photo as a payment receipt for an order.
  void registerReceipt(Conversation c, Message photo, int amount, Order order) {
    photo.paid = true;
    photo.amount = amount;
    photo.orderId = order.id;
    if (order.status == OrderStatus.pending) order.status = OrderStatus.paid;
    _changed();
  }

  // ───────────── conversation actions ─────────────

  void togglePin(Conversation c) {
    c.pinned = !c.pinned;
    _changed();
  }

  void toggleMute(Conversation c) {
    c.muted = !c.muted;
    _changed();
  }

  void toggleArchive(Conversation c) {
    c.archived = !c.archived;
    if (c.archived) c.pinned = false;
    _changed();
  }

  void setUnread(Conversation c, bool unread) {
    c.unread = unread ? (c.unread == 0 ? 1 : c.unread) : 0;
    _changed();
  }

  void deleteConversation(Conversation c) {
    conversations.remove(c);
    _changed();
  }

  // ───────────── message actions ─────────────

  void react(Conversation c, Message m, String emoji) {
    m.reaction = m.reaction == emoji ? null : emoji;
    _changed();
  }

  void editMessage(Conversation c, Message m, String text) {
    m.text = text;
    m.textEn = null;
    m.edited = true;
    _changed();
  }

  void deleteMessage(Conversation c, Message m) {
    c.messages.remove(m);
    _changed();
  }

  // ───────────── texts we send ─────────────

  String paymentRequestText(int amount, bool fa) {
    final card = settings.cardNumber.replaceAllMapped(RegExp(r'(\d{4})(?=\d)'), (x) => '${x[1]}-');
    if (fa) {
      return 'مبلغ قابل پرداخت: ${money(amount, true, unit: false)} تومان\n'
          'شماره کارت: ${faDigits(card)}\n'
          'به نام: ${settings.cardHolder}\n'
          'لطفاً بعد از واریز، عکس رسید رو بفرستید 🙏';
    }
    return 'Amount due: ${money(amount, false, unit: false)} Toman\n'
        'Card number: $card\n'
        'Name: ${settings.cardHolder}\n'
        'Please send a photo of the receipt after paying 🙏';
  }

  String invoiceText(Order o, bool fa) {
    final lines = o.items.map((i) => '• ${i.show(fa)} ×${num2(i.qty, fa)} — ${money(i.price * i.qty, fa, unit: false)}').join('\n');
    return fa
        ? 'فاکتور سفارش #${num2(o.number, true)}\n$lines\nجمع کل: ${money(o.total, true, unit: false)} تومان'
        : 'Invoice for order #${o.number}\n$lines\nTotal: ${money(o.total, false, unit: false)} Toman';
  }

  void setFollowUp(Conversation c, DateTime? at) {
    c.followUp = at;
    _changed();
  }

  // ───────────── customers ─────────────

  void addTag(Customer c, String tag) {
    final t = tag.trim();
    if (t.isEmpty || c.tags.contains(t)) return;
    c.tags.add(t);
    _changed();
  }

  void removeTag(Customer c, String tag) {
    c.tags.remove(tag);
    _changed();
  }

  void setNote(Customer c, String note) {
    c.note = note;
    _changed();
  }

  // ───────────── orders ─────────────

  Order createOrder(String customerId, Map<Product, int> cart) {
    final o = Order(
      id: Seed.id('o'),
      number: nextOrderNo++,
      customerId: customerId,
      createdAt: DateTime.now(),
      items: [
        for (final e in cart.entries)
          if (e.value > 0) OrderItem(productId: e.key.id, name: e.key.name, nameEn: e.key.nameEn, price: e.key.price, qty: e.value),
      ],
    );
    for (final e in cart.entries) {
      e.key.stock = (e.key.stock - e.value).clamp(0, 9999).toInt();
    }
    orders.add(o);
    _changed();
    return o;
  }

  void setOrderStatus(Order o, OrderStatus s) {
    o.status = s;
    _changed();
  }

  void setTracking(Order o, String code) {
    o.tracking = code.trim();
    if (o.tracking.isNotEmpty && (o.status == OrderStatus.paid || o.status == OrderStatus.pending)) {
      o.status = OrderStatus.shipped;
    }
    _changed();
  }

  // ───────────── settings ─────────────

  void updateSettings(void Function(BusinessSettings s) f) {
    f(settings);
    _changed();
  }

  void addQuickReply(String shortcut, String text) {
    quickReplies.add(QuickReply(id: Seed.id('q'), shortcut: shortcut.trim().replaceAll('/', ''), text: text.trim()));
    _changed();
  }

  void removeQuickReply(QuickReply q) {
    quickReplies.remove(q);
    _changed();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required super.notifier, required super.child});

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Read without subscribing (safe in initState and callbacks).
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

extension Tr on BuildContext {
  AppState get store => AppScope.of(this);
  bool get isFa => AppScope.of(this).isFa;

  /// Pick the Persian or English string for the current language.
  String tr(String fa, String en) => isFa ? fa : en;
}

/// Convert Latin digits to Persian digits.
String faDigits(String s) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  return s.replaceAllMapped(RegExp(r'\d'), (m) => fa[int.parse(m[0]!)]);
}

String num2(int n, bool fa) => fa ? faDigits('$n') : '$n';

String money(int v, bool fa, {bool unit = true}) {
  final s = v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  if (!fa) return unit ? '$s T' : s;
  return unit ? '${faDigits(s)} ت' : faDigits(s);
}

String ago(DateTime t, bool fa) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return fa ? 'الان' : 'now';
  if (d.inMinutes < 60) return fa ? '${faDigits('${d.inMinutes}')} دقیقه' : '${d.inMinutes}m';
  if (d.inHours < 24) return fa ? '${faDigits('${d.inHours}')} ساعت' : '${d.inHours}h';
  return fa ? '${faDigits('${d.inDays}')} روز' : '${d.inDays}d';
}

String hhmm(int minutes, bool fa) {
  final s = '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
  return fa ? faDigits(s) : s;
}

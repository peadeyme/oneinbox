import 'package:flutter/material.dart';

// ─────────────────────────── Channels ───────────────────────────

enum Channel {
  ig('ig', 'IG', Color(0xFFC1356B), 'اینستاگرام', 'Instagram'),
  wa('wa', 'WA', Color(0xFF177A44), 'واتساپ', 'WhatsApp'),
  tg('tg', 'TG', Color(0xFF2271C3), 'تلگرام', 'Telegram');

  const Channel(this.id, this.letter, this.color, this.nameFa, this.nameEn);
  final String id;
  final String letter;
  final Color color;
  final String nameFa;
  final String nameEn;

  static Channel byId(String id) => Channel.values.firstWhere((c) => c.id == id, orElse: () => Channel.tg);

  /// What each platform's API really allows.
  bool get canEditOrDeleteMessages => this == Channel.tg;
  bool get canDeleteChat => this == Channel.tg;
}

// ─────────────────────────── Messages ───────────────────────────

enum Sender { customer, bot, me, system }

enum MsgKind { text, voice, photo, handoff }

MsgKind _kindFrom(String k) => switch (k) {
      'voice' => MsgKind.voice,
      'photo' || 'receipt' => MsgKind.photo,
      'handoff' => MsgKind.handoff,
      _ => MsgKind.text,
    };

class Message {
  Message({
    required this.id,
    required this.sender,
    required this.kind,
    required this.text,
    this.textEn,
    required this.at,
    this.amount,
    this.paid = false,
    this.orderId,
    this.replyToId,
    this.reaction,
    this.edited = false,
  });

  final String id;
  final Sender sender;
  final MsgKind kind;
  String text;
  String? textEn;
  final DateTime at;
  /// For photos registered as a payment receipt: the confirmed amount.
  int? amount;
  /// Photo registered as a payment receipt.
  bool paid;
  String? orderId;
  final String? replyToId;
  String? reaction;
  bool edited;

  bool get mine => sender == Sender.me || sender == Sender.bot;

  String show(bool fa) => fa ? text : (textEn ?? text);

  Map<String, dynamic> toJson() => {
        'id': id,
        'sender': sender.name,
        'kind': kind.name,
        'text': text,
        'textEn': textEn,
        'at': at.toIso8601String(),
        'amount': amount,
        'paid': paid,
        'orderId': orderId,
        'replyToId': replyToId,
        'reaction': reaction,
        'edited': edited,
      };

  factory Message.fromJson(Map<String, dynamic> j) => Message(
        id: j['id'] as String,
        sender: Sender.values.byName(j['sender'] as String),
        kind: _kindFrom(j['kind'] as String),
        text: j['text'] as String,
        textEn: j['textEn'] as String?,
        at: DateTime.parse(j['at'] as String),
        amount: j['amount'] as int?,
        paid: (j['paid'] as bool?) ?? false,
        orderId: j['orderId'] as String?,
        replyToId: j['replyToId'] as String?,
        reaction: j['reaction'] as String?,
        edited: (j['edited'] as bool?) ?? false,
      );
}

// ─────────────────────────── Conversations ───────────────────────────

enum ConvStatus { waiting, bot, done }

class Conversation {
  Conversation({
    required this.id,
    required this.customerId,
    required this.channel,
    required this.messages,
    this.unread = 0,
    this.status = ConvStatus.done,
    this.followUp,
    this.pinned = false,
    this.muted = false,
    this.archived = false,
  });

  final String id;
  final String customerId;
  final Channel channel;
  final List<Message> messages;
  int unread;
  ConvStatus status;
  DateTime? followUp;
  bool pinned;
  bool muted;
  bool archived;

  /// Not persisted: the customer is typing right now (demo).
  bool typing = false;

  DateTime get lastAt => messages.isEmpty ? DateTime(2000) : messages.last.at;
  Message? get last => messages.isEmpty ? null : messages.last;

  Message? byId(String? id) {
    if (id == null) return null;
    for (final m in messages) {
      if (m.id == id) return m;
    }
    return null;
  }

  Message? get lastFromCustomer {
    for (var i = messages.length - 1; i >= 0; i--) {
      if (messages[i].sender == Sender.customer) return messages[i];
    }
    return null;
  }

  /// True when the customer spoke last and nobody answered yet.
  bool get awaitingReply {
    for (var i = messages.length - 1; i >= 0; i--) {
      final s = messages[i].sender;
      if (s == Sender.system) continue;
      return s == Sender.customer;
    }
    return false;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'customerId': customerId,
        'channel': channel.id,
        'messages': messages.map((m) => m.toJson()).toList(),
        'unread': unread,
        'status': status.name,
        'followUp': followUp?.toIso8601String(),
        'pinned': pinned,
        'muted': muted,
        'archived': archived,
      };

  factory Conversation.fromJson(Map<String, dynamic> j) => Conversation(
        id: j['id'] as String,
        customerId: j['customerId'] as String,
        channel: Channel.byId(j['channel'] as String),
        messages: (j['messages'] as List).map((e) => Message.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        unread: (j['unread'] as int?) ?? 0,
        status: ConvStatus.values.byName((j['status'] as String?) ?? 'done'),
        followUp: j['followUp'] == null ? null : DateTime.parse(j['followUp'] as String),
        pinned: (j['pinned'] as bool?) ?? false,
        muted: (j['muted'] as bool?) ?? false,
        archived: (j['archived'] as bool?) ?? false,
      );
}

// ─────────────────────────── Customers ───────────────────────────

class Customer {
  Customer({
    required this.id,
    required this.name,
    required this.nameEn,
    required this.tint,
    required this.ink,
    List<String>? tags,
    this.note = '',
    required this.createdAt,
  }) : tags = tags ?? [];

  final String id;
  final String name;
  final String nameEn;
  final int tint;
  final int ink;
  final List<String> tags;
  String note;
  final DateTime createdAt;

  String show(bool fa) => fa ? name : nameEn;
  String first(bool fa) => show(fa).split(' ').first;
  Color get tintColor => Color(tint);
  Color get inkColor => Color(ink);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'nameEn': nameEn,
        'tint': tint,
        'ink': ink,
        'tags': tags,
        'note': note,
        'createdAt': createdAt.toIso8601String(),
      };

  factory Customer.fromJson(Map<String, dynamic> j) => Customer(
        id: j['id'] as String,
        name: j['name'] as String,
        nameEn: j['nameEn'] as String,
        tint: j['tint'] as int,
        ink: j['ink'] as int,
        tags: (j['tags'] as List).map((e) => e as String).toList(),
        note: (j['note'] as String?) ?? '',
        createdAt: DateTime.parse(j['createdAt'] as String),
      );
}

/// Built-in tags have translations; custom tags are shown as typed.
const Map<String, (String, String)> kTagLabels = {
  'vip': ('مشتری ویژه', 'VIP'),
  'loyal': ('وفادار', 'Loyal'),
  'wholesale': ('عمده', 'Wholesale'),
  'new': ('جدید', 'New'),
  'size42': ('سایز ۴۲', 'Size 42'),
};

String tagLabel(String tag, bool fa) {
  final t = kTagLabels[tag];
  if (t == null) return tag;
  return fa ? t.$1 : t.$2;
}

// ─────────────────────────── Products & orders ───────────────────────────

class Product {
  Product({required this.id, required this.name, required this.nameEn, required this.price, required this.stock, required this.keywords});

  final String id;
  final String name;
  final String nameEn;
  final int price;
  int stock;
  final List<String> keywords;

  String show(bool fa) => fa ? name : nameEn;

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'nameEn': nameEn, 'price': price, 'stock': stock, 'keywords': keywords};

  factory Product.fromJson(Map<String, dynamic> j) => Product(
        id: j['id'] as String,
        name: j['name'] as String,
        nameEn: j['nameEn'] as String,
        price: j['price'] as int,
        stock: j['stock'] as int,
        keywords: (j['keywords'] as List).map((e) => e as String).toList(),
      );
}

class OrderItem {
  OrderItem({required this.productId, required this.name, required this.nameEn, required this.price, required this.qty});

  final String productId;
  final String name;
  final String nameEn;
  final int price;
  final int qty;

  String show(bool fa) => fa ? name : nameEn;

  Map<String, dynamic> toJson() => {'productId': productId, 'name': name, 'nameEn': nameEn, 'price': price, 'qty': qty};

  factory OrderItem.fromJson(Map<String, dynamic> j) => OrderItem(
        productId: j['productId'] as String,
        name: j['name'] as String,
        nameEn: j['nameEn'] as String,
        price: j['price'] as int,
        qty: j['qty'] as int,
      );
}

enum OrderStatus { pending, paid, shipped, delivered, canceled }

extension OrderStatusX on OrderStatus {
  String label(bool fa) => switch (this) {
        OrderStatus.pending => fa ? 'منتظر پرداخت' : 'Awaiting payment',
        OrderStatus.paid => fa ? 'پرداخت شده' : 'Paid',
        OrderStatus.shipped => fa ? 'ارسال شده' : 'Shipped',
        OrderStatus.delivered => fa ? 'تحویل شده' : 'Delivered',
        OrderStatus.canceled => fa ? 'لغو شده' : 'Canceled',
      };

  Color get bg => switch (this) {
        OrderStatus.pending => const Color(0xFFFFF1D6),
        OrderStatus.paid => const Color(0xFFE3F5EA),
        OrderStatus.shipped => const Color(0xFFE3EEFA),
        OrderStatus.delivered => const Color(0xFFEFECFD),
        OrderStatus.canceled => const Color(0xFFF1F1F4),
      };

  Color get ink => switch (this) {
        OrderStatus.pending => const Color(0xFF7A4800),
        OrderStatus.paid => const Color(0xFF145C33),
        OrderStatus.shipped => const Color(0xFF1A5794),
        OrderStatus.delivered => const Color(0xFF4A2FB0),
        OrderStatus.canceled => const Color(0xFF5C5C68),
      };

  /// Counts towards the customer's total spent.
  bool get isRevenue => this == OrderStatus.paid || this == OrderStatus.shipped || this == OrderStatus.delivered;
}

class Order {
  Order({
    required this.id,
    required this.number,
    required this.customerId,
    required this.items,
    this.status = OrderStatus.pending,
    required this.createdAt,
    this.tracking = '',
  });

  final String id;
  final int number;
  final String customerId;
  final List<OrderItem> items;
  OrderStatus status;
  final DateTime createdAt;
  String tracking;

  int get total => items.fold(0, (s, i) => s + i.price * i.qty);

  Map<String, dynamic> toJson() => {
        'id': id,
        'number': number,
        'customerId': customerId,
        'items': items.map((i) => i.toJson()).toList(),
        'status': status.name,
        'createdAt': createdAt.toIso8601String(),
        'tracking': tracking,
      };

  factory Order.fromJson(Map<String, dynamic> j) => Order(
        id: j['id'] as String,
        number: j['number'] as int,
        customerId: j['customerId'] as String,
        items: (j['items'] as List).map((e) => OrderItem.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        status: OrderStatus.values.byName(j['status'] as String),
        createdAt: DateTime.parse(j['createdAt'] as String),
        tracking: (j['tracking'] as String?) ?? '',
      );
}

// ─────────────────────────── Settings ───────────────────────────

class QuickReply {
  QuickReply({required this.id, required this.shortcut, required this.text});

  final String id;
  final String shortcut;
  final String text;

  Map<String, dynamic> toJson() => {'id': id, 'shortcut': shortcut, 'text': text};

  factory QuickReply.fromJson(Map<String, dynamic> j) =>
      QuickReply(id: j['id'] as String, shortcut: j['shortcut'] as String, text: j['text'] as String);
}

class BusinessSettings {
  BusinessSettings({
    this.demoMode = true,
    this.autopilot = true,
    this.hoursOn = false,
    this.fromMin = 9 * 60,
    this.toMin = 21 * 60,
    this.awayMsg = 'سلام! الان خارج از ساعت کاری هستیم. پیامتون رسید و فردا صبح اول وقت جواب می‌دیم 🌙',
    this.cardNumber = '6037997512345678',
    this.cardHolder = 'فروشگاه نمونه',
  });

  bool demoMode;
  bool autopilot;
  bool hoursOn;
  int fromMin;
  int toMin;
  String awayMsg;
  String cardNumber;
  String cardHolder;

  Map<String, dynamic> toJson() => {
        'demoMode': demoMode,
        'autopilot': autopilot,
        'hoursOn': hoursOn,
        'fromMin': fromMin,
        'toMin': toMin,
        'awayMsg': awayMsg,
        'cardNumber': cardNumber,
        'cardHolder': cardHolder,
      };

  factory BusinessSettings.fromJson(Map<String, dynamic> j) => BusinessSettings(
        demoMode: (j['demoMode'] as bool?) ?? true,
        autopilot: (j['autopilot'] as bool?) ?? true,
        hoursOn: (j['hoursOn'] as bool?) ?? false,
        fromMin: (j['fromMin'] as int?) ?? 540,
        toMin: (j['toMin'] as int?) ?? 1260,
        awayMsg: (j['awayMsg'] as String?) ?? '',
        cardNumber: (j['cardNumber'] as String?) ?? '',
        cardHolder: (j['cardHolder'] as String?) ?? '',
      );
}

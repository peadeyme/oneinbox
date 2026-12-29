import 'package:flutter/material.dart';

import 'theme.dart';

// ─────────────────────────── Channels ───────────────────────────

enum Channel {
  ig('ig', 'IG', Color(0xFFC1356B), 'اینستاگرام', 'Instagram'),
  wa('wa', 'WA', Color(0xFF177A44), 'واتس‌اپ', 'WhatsApp'),
  tg('tg', 'TG', Color(0xFF2271C3), 'تلگرام', 'Telegram'),
  bl('bl', 'BL', Color(0xFF13917C), 'بله', 'Bale'),
  rb('rb', 'RB', Color(0xFFC92A62), 'روبیکا', 'Rubika'),
  et('et', 'ET', Color(0xFFD9620B), 'ایتا', 'Eitaa');

  const Channel(this.id, this.letter, this.color, this.nameFa, this.nameEn);
  final String id;
  final String letter;
  final Color color;
  final String nameFa;
  final String nameEn;

  static Channel byId(String id) => Channel.values.firstWhere((c) => c.id == id, orElse: () => Channel.tg);

  /// What each platform's API really allows.
  bool get canEditOrDeleteMessages => this == Channel.tg;

  /// The three original demo channels (sample data only uses these).
  static const core = [Channel.ig, Channel.wa, Channel.tg];

  /// Iranian messengers (bots).
  bool get iranian => this == Channel.bl || this == Channel.rb || this == Channel.et;
  bool get canDeleteChat => this == Channel.tg;
}

// ─────────────────────────── Messages ───────────────────────────

enum Sender { customer, bot, me, system }

enum MsgKind { text, voice, photo, handoff, video, videoNote, file, sticker, audio }

MsgKind _kindFrom(String k) => switch (k) {
      'voice' => MsgKind.voice,
      'photo' || 'receipt' => MsgKind.photo,
      'handoff' => MsgKind.handoff,
      'video' => MsgKind.video,
      'videoNote' => MsgKind.videoNote,
      'file' => MsgKind.file,
      'sticker' => MsgKind.sticker,
      'audio' => MsgKind.audio,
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
    this.localPath,
    this.status = 2,
    this.fileId,
    this.fileName,
    this.duration = 0,
    this.thumb,
    this.canDeleteAll = true,
    this.canDeleteSelf = true,
    this.canEdit = true,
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
  /// Photo on this device (sent by you, or downloaded from the channel).
  String? localPath;

  /// Voice waveform from the channel (5-bit samples, base64), if any.
  String? waveform;

  /// Photos/videos sent together share an album id (shown as one mosaic bubble).
  String? albumId;

  /// Why sending failed (shown when you tap ⚠️).
  String? error;

  /// The customer replied to one of your stories.
  bool storyReply = false;

  /// Instagram / WhatsApp attachment that can be fetched again: "conv|messageId|index".
  String? remote;

  /// A shared post / reel / story: its Instagram page.
  String? link;

  /// C37 (19-12): only a shared post / reel / story, no words — not a question to answer.
  bool get shareOnly {
    if (link == null || storyReply) return false;
    final first = text.trim().split('\n').first.trim();
    return first.isEmpty || first == 'تو استوریش ازت اسم برد' || const {'پست', 'ریلز', 'استوری', 'منشن در استوری', 'پست اینستاگرام', 'Post', 'Reel', 'Story', 'post', 'reel', 'story'}.contains(first);
  }

  /// The text of a voice message, and a translation of a text — only for this user.
  String? transcript;
  String? translation;

  /// Voice / video message not played yet (by you if incoming, by them if yours).
  bool listened = true;

  /// Buttons under the message (Telegram bot buttons, Instagram quick replies / templates).
  /// [keyboard]: a reply keyboard (tapping sends the button's text).
  List<List<MsgButton>>? buttons;
  bool keyboard = false;

  /// Telegram forum topic this message belongs to (0 / null = General or no topics).
  int? topic;

  /// Links and formatting inside [text] (from Telegram; null = detect links ourselves).
  List<MsgEnt>? ents;

  /// D3 (20-12): the link's preview card (Telegram's link_preview): site · title · description.
  ({String url, String site, String title, String desc})? preview;

  static const _labels = {'عکس', 'Photo', 'ویدیو', 'Video', 'پیام صوتی', 'Voice message', 'ویدیو مسیج', 'Video message', 'فایل', 'File', 'موزیک', 'Music'};

  /// The caption to send with media: only what you actually typed, never Inzo's own label.
  String get caption => (kind == MsgKind.text || _labels.contains(text) || text == fileName) ? '' : text;

  /// Media details from the channel: pixel size, file size, music title / artist,
  /// and a downloaded preview image (video frame or album cover).
  int width = 0;
  int height = 0;
  int size = 0;
  String? title;
  String? performer;
  String? thumbPath;

  /// System notice from the channel (e.g. "joined Telegram").
  bool service = false;

  /// The notice already says who did it: shown as it is, with no name in front.
  bool wholeNote = false;

  /// In a group (26-12): who wrote it ('u…' a person, 'c…' a group or channel), their name and first
  /// name. Null in a private chat and for your own messages.
  String? fromId;
  String? fromName;
  String? fromFirst;

  /// A channel post's author, or an anonymous admin's title.
  String? sign;

  /// «فوروارد از …».
  String? forwarded;

  /// It answers only a part of a message ([quotePart]), or one from another chat, whose writer and
  /// words came with it ([quoteName], [quoteBody]).
  String? quotePart;
  String? quoteName;
  String? quoteBody;

  /// Sticker format: webp | tgs | webm. Thumbnail file for webm stickers.
  String? stickerFormat;
  int? thumbFileId;

  /// Delivery state of your own messages: 0 sending, 1 sent, 2 seen, -1 failed.
  int status;

  /// Media from a channel (downloaded on demand).
  int? fileId;
  String? fileName;
  int duration;
  /// Tiny preview image (base64 JPEG) for videos and video messages.
  String? thumb;

  /// K3 (24-12): what the smart seller's answer came from (product names, the shop's own answers).
  List<String>? used;

  /// T8 (24-12): which of your team sent it ('o' = the owner, 'm…' a member). Only the team sees it.
  String? by;

  /// What the platform allows for this message.
  bool canDeleteAll;
  bool canDeleteSelf;
  bool canEdit;

  bool get mine => sender == Sender.me || sender == Sender.bot;

  String show(bool fa) => fa ? text : (textEn ?? _labelsEn[text] ?? text);

  /// The labels Inzo itself writes for Instagram / WhatsApp messages, in English.
  static const _labelsEn = {
    'استوری': 'Story',
    'ریلز': 'Reel',
    'پست': 'Post',
    'عکس': 'Photo',
    'ویدیو': 'Video',
    'پیام صوتی': 'Voice message',
    'فایل': 'File',
    'گیف': 'GIF',
    'پیام': 'Message',
    'پیام دکمه‌دار': 'Message with buttons',
    'منشن در استوری': 'Story mention',
    'پست اینستاگرام': 'Instagram post',
    'تو استوریش ازت اسم برد': 'Mentioned you in their story',
    'این پیام حذف شد': 'This message was deleted',
    'یه پیام فرستادی که فقط تو اینستاگرام دیده می‌شه': 'You sent a message that only shows in Instagram',
    'یه پیام اومد که فقط تو اینستاگرام دیده می‌شه': 'A message that only shows in Instagram',
  };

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
        'localPath': localPath,
        'status': status,
        'fileName': fileName,
        'duration': duration,
        if (remote != null) 'remote': remote,
        if (link != null) 'link': link,
        if (transcript != null) 'tr': transcript,
        if (translation != null) 'tl': translation,
        if (albumId != null) 'album': albumId,
        if (storyReply) 'story': true,
        if (width > 0) 'w': width,
        if (height > 0) 'h': height,
        if (ents != null && ents!.isNotEmpty) 'ents': ents!.map((e) => e.toJson()).toList(),
        if (buttons != null && buttons!.isNotEmpty) 'btn': [for (final r in buttons!) [for (final b in r) b.toJson()]],
        if (keyboard) 'kb': true,
        if (topic != null && topic != 0) 'topic': topic,
        if (used != null && used!.isNotEmpty) 'used': used,
        if (by != null) 'by': by,
        if (wholeNote) 'nw': true,
        if (fromId != null) 'fid': fromId,
        if (fromName != null) 'fn': fromName,
        if (fromFirst != null) 'ff': fromFirst,
        if (sign != null) 'sg': sign,
        if (forwarded != null) 'fw': forwarded,
        if (quotePart != null) 'qp': quotePart,
        if (quoteName != null) 'qn': quoteName,
        if (quoteBody != null) 'qb': quoteBody,
      };

  factory Message.fromJson(Map<String, dynamic> j) => Message(
        id: j['id'] as String,
        sender: Sender.values.byName(j['sender'] as String),
        kind: _kindFrom(j['kind'] as String),
        text: j['text'] as String,
        textEn: j['textEn'] as String?,
        at: DateTime.parse(j['at'] as String),
        amount: j['amount'] as int?,
        // A2: a message still «sending» when the app was closed is shown as not sent (retry)
        status: (j['status'] as int?) == 0 ? -1 : ((j['status'] as int?) ?? 2),
        fileName: j['fileName'] as String?,
        duration: (j['duration'] as int?) ?? 0,
        paid: (j['paid'] as bool?) ?? false,
        orderId: j['orderId'] as String?,
        replyToId: j['replyToId'] as String?,
        reaction: j['reaction'] as String?,
        edited: (j['edited'] as bool?) ?? false,
        localPath: j['localPath'] as String?,
      )
        ..ents = j['ents'] is List ? (j['ents'] as List).whereType<Map>().map((e) => MsgEnt.fromJson(Map<String, dynamic>.from(e))).toList() : null
        ..remote = j['remote'] as String?
        ..link = j['link'] as String?
        ..transcript = j['tr'] as String?
        ..translation = j['tl'] as String?
        ..albumId = j['album'] as String?
        ..storyReply = j['story'] == true
        ..width = (j['w'] as int?) ?? 0
        ..height = (j['h'] as int?) ?? 0
        ..buttons = j['btn'] is List
            ? [for (final r in (j['btn'] as List).whereType<List>()) [for (final b in r.whereType<Map>()) MsgButton.fromJson(Map<String, dynamic>.from(b))]]
            : null
        ..keyboard = j['kb'] == true
        ..topic = (j['topic'] as num?)?.toInt()
        ..used = (j['used'] as List?)?.map((e) => '$e').toList()
        ..by = j['by'] as String?
        ..wholeNote = j['nw'] == true
        ..fromId = j['fid'] as String?
        ..fromName = j['fn'] as String?
        ..fromFirst = j['ff'] as String?
        ..sign = j['sg'] as String?
        ..forwarded = j['fw'] as String?
        ..quotePart = j['qp'] as String?
        ..quoteName = j['qn'] as String?
        ..quoteBody = j['qb'] as String?;
}

/// One button under a message. [type]: callback (data = base64 payload), url, text
/// (sends [text]), or other (shown, opens the channel's own app).
class MsgButton {
  const MsgButton(this.text, this.type, [this.data]);
  final String text;
  final String type;
  final String? data;

  Map<String, dynamic> toJson() => {'t': text, 'k': type, if (data != null) 'd': data};
  factory MsgButton.fromJson(Map<String, dynamic> j) => MsgButton(j['t']?.toString() ?? '', j['k']?.toString() ?? 'other', j['d']?.toString());
}

/// A piece of a message's text that is a link or formatted (offsets in UTF-16 units, like Telegram).
class MsgEnt {
  const MsgEnt(this.offset, this.length, this.type, {this.url, this.userId});

  final int offset;
  final int length;

  /// url, textUrl, email, phone, mention, mentionName, hashtag, cashtag, botCommand,
  /// bold, italic, underline, strike, code, pre, spoiler, quote
  final String type;
  final String? url;
  final int? userId;

  bool get isLink => const {'url', 'textUrl', 'email', 'phone', 'mention', 'mentionName'}.contains(type);

  /// Reads TDLib's formattedText.entities.
  static List<MsgEnt>? fromTd(Object? formatted) {
    if (formatted is! Map) return null;
    final list = formatted['entities'];
    if (list is! List || list.isEmpty) return null;
    final out = <MsgEnt>[];
    for (final e in list) {
      if (e is! Map) continue;
      final t = e['type'] as Map?;
      final kind = switch (t?['@type']) {
        'textEntityTypeUrl' => 'url',
        'textEntityTypeTextUrl' => 'textUrl',
        'textEntityTypeEmailAddress' => 'email',
        'textEntityTypePhoneNumber' => 'phone',
        'textEntityTypeMention' => 'mention',
        'textEntityTypeMentionName' => 'mentionName',
        'textEntityTypeHashtag' => 'hashtag',
        'textEntityTypeCashtag' => 'cashtag',
        'textEntityTypeBotCommand' => 'botCommand',
        'textEntityTypeBold' => 'bold',
        'textEntityTypeItalic' => 'italic',
        'textEntityTypeUnderline' => 'underline',
        'textEntityTypeStrikethrough' => 'strike',
        'textEntityTypeCode' => 'code',
        'textEntityTypePre' || 'textEntityTypePreCode' => 'pre',
        'textEntityTypeSpoiler' => 'spoiler',
        'textEntityTypeBlockQuote' || 'textEntityTypeExpandableBlockQuote' => 'quote',
        _ => null,
      };
      if (kind == null) continue;
      out.add(MsgEnt(
        ((e['offset'] as num?) ?? 0).toInt(),
        ((e['length'] as num?) ?? 0).toInt(),
        kind,
        url: t?['url']?.toString(),
        userId: (t?['user_id'] as num?)?.toInt(),
      ));
    }
    return out.isEmpty ? null : out;
  }

  Map<String, dynamic> toJson() => {'o': offset, 'l': length, 't': type, if (url != null) 'u': url, if (userId != null) 'i': userId};

  factory MsgEnt.fromJson(Map<String, dynamic> j) =>
      MsgEnt(((j['o'] as num?) ?? 0).toInt(), ((j['l'] as num?) ?? 0).toInt(), (j['t'] ?? '').toString(), url: j['u']?.toString(), userId: (j['i'] as num?)?.toInt());
}

// ─────────────────────────── Conversations ───────────────────────────

enum ConvStatus { waiting, bot, done }

class Conversation {
  /// fa | en — the language this customer writes in (detected).
  String? lang;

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
  /// A friend's or family chat, not a customer: no sales drafts, no operator bar, no handoff.
  bool personal = false;

  /// The welcome message already went to this chat (on any device): never again.
  bool welcomed = false;
  /// Message pinned at the top of the chat.
  String? pinnedMsgId;

  /// The team member handling this chat ('o…' / 'm…'); null = waiting for someone.
  String? assignee;

  /// Who answers this chat when the smart seller is on — 'me' (you chose «خودت جواب بده»), 'ai'
  /// (you handed it to the smart seller), null (the usual rules: it stays out while you're in the
  /// chat and comes back by itself, S33 — see AppState.sellerPaused).
  String? aiOwner;

  /// When the smart seller gave this chat to you (it waits for your answer, then comes back).
  DateTime? handedAt;

  /// Not persisted: the customer is typing right now (demo).
  bool typing = false;

  /// Not persisted: a Telegram group with topics — its topics (id → name), and the one open now
  /// (null = all topics; sending then goes to General).
  Map<int, String>? topics;
  int? topic;

  /// Not persisted: private | group | channel (Telegram groups and channels are not customers).
  String kind = 'private';
  bool get isPrivate => kind == 'private';

  DateTime get lastAt => messages.isEmpty ? DateTime(2000) : messages.last.at;
  Message? get last => messages.isEmpty ? null : messages.last;

  /// Not persisted: messages that were answered but aren't loaded here, for the quote (null = deleted).
  final quoted = <String, Message?>{};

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
        'pinnedMsgId': pinnedMsgId,
        if (assignee != null) 'as': assignee,
        if (personal) 'pc': true,
        if (aiOwner != null) 'ao2': aiOwner,
        if (handedAt != null) 'ha': handedAt!.toIso8601String(),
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
      )
        ..pinnedMsgId = j['pinnedMsgId'] as String?
        ..assignee = j['as'] as String?
        ..personal = j['pc'] == true
        // 'ao' (before 0.84) said «me» just because you once typed there, for good: not kept (S33)
        ..handedAt = DateTime.tryParse((j['ha'] as String?) ?? '')
        ..aiOwner = (j['ao2'] ?? (j['ao'] == 'ai' ? 'ai' : null)) as String?;
}

// ─────────────────────────── Customers ───────────────────────────

class Customer {
  /// Profile photo on this phone (from the channel), if any.
  String? photoPath;
  /// Online right now (live channels only).
  bool online = false;

  /// Instagram / Telegram username (shown in the profile; the list shows the name).
  String? handle;
  /// Not persisted: 'saved' for your own Saved Messages (bookmark avatar, no photo / online dot).
  String? special;

  Customer({
    required this.id,
    required this.name,
    required this.nameEn,
    required this.tint,
    required this.ink,
    List<String>? tags,
    this.note = '',
    required this.createdAt,
    this.phone = '',
    this.address = '',
    this.postal = '',
  }) : tags = tags ?? [];

  final String id;
  String name;
  String nameEn;
  final int tint;
  final int ink;
  final List<String> tags;
  String note;
  final DateTime createdAt;
  String phone;
  String address;
  String postal;

  /// L3 (24-12): what the smart seller remembers of them, only from what they said: size, colour,
  /// taste, what they wait for (SellerMemory.keys). You can see, change and erase it.
  Map<String, String> memory = {};

  String show(bool fa) => fa ? name : nameEn;
  String first(bool fa) => show(fa).split(' ').first;

  /// The name to greet them by, or '' when what's saved isn't a person's name
  /// (Saved Messages, a shop, an @id, «Ms», an emoji): then it's just «سلام».
  String greet(bool fa) => special != null ? '' : greetName(show(fa));

  static final _notName = RegExp(
      r'(پیام|ذخیره|فروشگاه|شاپ|گالری|مزون|بوتیک|آنلاین|انلاین|پخش|عمده|تولید|کانال|گروه|پشتیبانی|ادمین|کاربر|مشتری|shop|store|gallery|online|admin|support|official|user|bot|channel|group|saved|message|inzo)',
      caseSensitive: false);
  static const _titles = {'ms', 'mr', 'mrs', 'miss', 'dr', 'خانم', 'خانوم', 'آقا', 'آقای', 'اقا', 'اقای', 'دکتر', 'مهندس', 'سید', 'حاج', 'حاجی'};

  static String greetName(String full) {
    final f = full.trim();
    if (f.isEmpty || _notName.hasMatch(f)) return '';
    final words = f.split(RegExp(r'\s+'));
    var i = 0;
    while (i < words.length - 1 && _titles.contains(words[i].toLowerCase().replaceAll('.', ''))) {
      i++;
    }
    final w = words[i];
    // letters of one script only, 2–14 of them: «سارا», «Sara» — not «sara_shop», «R», «✨»
    if (!RegExp(r'^(?:[\u0621-\u06CC\u200c]{2,14}|[A-Za-z]{2,14})$').hasMatch(w)) return '';
    if (_titles.contains(w.toLowerCase())) return '';
    return w;
  }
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
        'phone': phone,
        'address': address,
        'postal': postal,
        if (handle != null) 'handle': handle,
        if (memory.isNotEmpty) 'mem': memory,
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
        phone: (j['phone'] as String?) ?? '',
        address: (j['address'] as String?) ?? '',
        postal: (j['postal'] as String?) ?? '',
      )
        ..handle = j['handle'] as String?
        ..memory = {for (final e in ((j['mem'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'};
}

/// Built-in tags have translations; custom tags are shown as typed.
const Map<String, (String, String)> kTagLabels = {
  'vip': ('مشتری ویژه', 'VIP'),
  'loyal': ('وفادار', 'Loyal'),
  'wholesale': ('عمده', 'Wholesale'),
  'new': ('جدید', 'New'),
  'size42': ('سایز ۴۲', 'Size 42'),
};

/// Personal mode: tags for people, not for customers.
const Map<String, (String, String)> kPeopleTags = {
  'friend': ('دوست', 'Friend'),
  'family': ('خانواده', 'Family'),
  'work': ('همکار', 'Colleague'),
};

/// The ready tags to pick from.
Iterable<String> tagIdeas(bool personal) => personal ? kPeopleTags.keys : kTagLabels.keys;

/// Someone's tags as they show: a shop's own («مشتری ویژه») stay out of sight in personal mode.
List<String> shownTags(Iterable<String> tags, bool personal) => [for (final t in tags) if (!personal || !kTagLabels.containsKey(t)) t];

String tagLabel(String tag, bool fa) {
  final t = kTagLabels[tag] ?? kPeopleTags[tag];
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
  OrderItem({required this.productId, required this.name, required this.nameEn, required this.price, required this.qty, this.color = '', this.size = '', this.cost = 0});

  /// A product from the stock (empty = typed by hand, not counted in stock).
  final String productId;
  final String name;
  final String nameEn;
  final int price;
  final int qty;
  /// The variant taken from stock ('' when the product has no colors / sizes).
  final String color;
  final String size;
  /// Purchase price of one, when it was known (for profit in reports). May be filled in later (29-12).
  int cost;

  /// «مانتو کتان · کرم · ۳۸»
  String show(bool fa) {
    final base = fa ? name : nameEn;
    final v = [color, size].where((x) => x.isNotEmpty).map((x) => fa ? faDigitsData(x) : x);
    return v.isEmpty ? base : '$base · ${v.join(' · ')}';
  }

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'name': name,
        'nameEn': nameEn,
        'price': price,
        'qty': qty,
        if (color.isNotEmpty) 'color': color,
        if (size.isNotEmpty) 'size': size,
        if (cost > 0) 'cost': cost,
      };

  factory OrderItem.fromJson(Map<String, dynamic> j) => OrderItem(
        productId: j['productId'] as String,
        name: j['name'] as String,
        nameEn: j['nameEn'] as String,
        price: j['price'] as int,
        qty: j['qty'] as int,
        color: (j['color'] as String?) ?? '',
        size: (j['size'] as String?) ?? '',
        cost: (j['cost'] as num?)?.toInt() ?? 0,
      );
}

/// A way the shop ships (Settings → Shipping, setup step 5): a courier with its price and time.
class ShipOpt {
  ShipOpt({required this.id, this.price = 0, this.time = ''});
  /// 'post' | 'tipax' | 'chapar' | 'peyk'
  final String id;
  int price;
  /// «۲ تا ۴ روز کاری»
  String time;

  Map<String, dynamic> toJson() => {'id': id, 'price': price, 'time': time};
  factory ShipOpt.fromJson(Map<String, dynamic> j) => ShipOpt(id: (j['id'] ?? 'post').toString(), price: (j['price'] as num?)?.toInt() ?? 0, time: (j['time'] ?? '').toString());
}

String faDigitsData(String s) => s.replaceAllMapped(RegExp('[0-9]'), (m) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(m[0]!)]).replaceAllMapped(RegExp(r'(?<=[۰-۹]),(?=[۰-۹]{3})'), (_) => '٬');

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
        OrderStatus.pending => C.amberBg,
        OrderStatus.paid => C.greenBg,
        OrderStatus.shipped => C.blueBg,
        OrderStatus.delivered => C.accentSoft,
        OrderStatus.canceled => C.chip,
      };

  Color get ink => switch (this) {
        OrderStatus.pending => C.amberText,
        OrderStatus.paid => C.greenInk,
        OrderStatus.shipped => C.tgBlue,
        OrderStatus.delivered => C.accent,
        OrderStatus.canceled => C.sub2,
      };

  /// Counts towards the customer's total spent.
  bool get isRevenue => this == OrderStatus.paid || this == OrderStatus.shipped || this == OrderStatus.delivered;
}

/// Something of an order that came back, or money given back (29-12). It stays on the order as a record.
class OrderReturn {
  OrderReturn({required this.at, this.refund = 0, List<(int, int)>? items, this.restocked = false, this.over = true, this.by = ''}) : items = items ?? const [];

  final DateTime at;

  /// What was given back to the customer.
  final int refund;

  /// (which line of the order, how many).
  final List<(int, int)> items;

  /// The goods went back into stock (a broken piece doesn't).
  final bool restocked;

  /// Nothing more is owed to the customer for it.
  final bool over;
  final String by;

  Map<String, dynamic> toJson() => {
        'at': at.toIso8601String(),
        if (refund > 0) 'refund': refund,
        if (items.isNotEmpty) 'items': [for (final i in items) [i.$1, i.$2]],
        if (restocked) 'stock': true,
        if (!over) 'open': true,
        if (by.isNotEmpty) 'by': by,
      };

  factory OrderReturn.fromJson(Map<String, dynamic> j) => OrderReturn(
        at: DateTime.tryParse('${j['at']}') ?? DateTime.now(),
        refund: (j['refund'] as num?)?.toInt() ?? 0,
        items: [for (final x in (j['items'] as List? ?? const [])) if (x is List && x.length == 2) ((x[0] as num).toInt(), (x[1] as num).toInt())],
        restocked: j['stock'] == true,
        over: j['open'] != true,
        by: '${j['by'] ?? ''}',
      );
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
    this.shipName = '',
    this.shipPhone = '',
    this.shipAddress = '',
    this.shipPostal = '',
    this.payRef = '',
    this.shipFee = 0,
    this.discount = 0,
    this.discountCode = '',
    this.stockHeld = false,
    this.shipMethod = '',
    this.paidAt,
    this.canceledAt,
  });

  final String id;
  /// Shown to the customer (#1056). Two devices can give the same one offline;
  /// after syncing, the later order of a pair is renumbered the same way on every device.
  int number;
  final String customerId;
  final List<OrderItem> items;
  OrderStatus status;
  final DateTime createdAt;
  String tracking;
  String shipName;
  String shipPhone;
  String shipAddress;
  String shipPostal;
  /// Payment tracking / reference number read from the customer's receipt.
  String payRef;
  /// Shipping charged to the customer, and money off (a code or by hand).
  int shipFee;
  int discount;
  String discountCode;
  /// Its stocked items were taken out of stock (given back when it's canceled).
  bool stockHeld;
  /// How it ships (a courier id from Settings → Shipping; '' = not picked).
  String shipMethod;
  DateTime? paidAt;
  DateTime? canceledAt;

  /// Who on the team made it ('o…' the owner, 'm…' a member; '' = before teams).
  String by = '';

  /// Placed on the shop's website: its code there ('' = made in the app).
  String siteCode = '';
  /// What the customer wrote with it, and how they said they'd pay ('card' / 'cod').
  String note = '';
  String payBy = '';
  /// S16 (23-12): what's asked for now when it isn't all of it (a deposit; the rest on delivery). 0 = all.
  int dueNow = 0;
  int get due => payBy == 'cod' ? 0 : (dueNow > 0 && dueNow < total ? dueNow : total);
  bool get isDeposit => payBy != 'cod' && due < total;

  // ── A1–A6 (29-12): the money itself. Only what really came counts; the rest is «مانده». ──

  /// When the rest came (after a deposit), or the money of a cash-on-delivery order.
  DateTime? restAt;

  /// What sending it really cost the shop (not what the customer paid for shipping).
  int shipCost = 0;
  List<OrderReturn> returns = [];

  /// The first payment: all of it, the deposit, or nothing yet (cash on delivery).
  int get firstPay => payBy == 'cod' ? 0 : due;

  /// Every time money came in for it, oldest first.
  List<(DateTime, int)> get moneyIn {
    if (status == OrderStatus.pending) return const [];
    // canceled before the app kept what was given back: nothing is known, so nothing is claimed
    if (status == OrderStatus.canceled && !(canceledAt?.isAfter(_booksFrom) ?? false)) return const [];
    // orders from before «paidAt» was kept: the day they were made
    final first = paidAt ?? (status.isRevenue ? createdAt : null);
    return [
      if (first != null && firstPay > 0) (first, firstPay),
      if (_restDay != null && total > firstPay) (_restDay!, total - firstPay),
    ];
  }

  /// The day the app began to keep the rest of the money and refunds.
  static final _booksFrom = DateTime(2026, 12, 29);

  /// An order finished before that day is taken as paid in full, as the reports did then.
  DateTime? get _restDay {
    if (restAt != null) return restAt;
    final d = paidAt ?? createdAt;
    return (status == OrderStatus.delivered || (status == OrderStatus.paid && payBy == 'cod')) && d.isBefore(_booksFrom) ? d : null;
  }

  int get got => moneyIn.fold(0, (s, e) => s + e.$2);
  int get refunded => returns.fold(0, (s, r) => s + r.refund);

  /// In hand now.
  int get received => got - refunded;

  /// The price of what came back, with its share of the discount off.
  int get returnedValue {
    if (itemsTotal == 0) return 0;
    var v = 0;
    for (final r in returns) {
      for (final (i, n) in r.items) {
        if (i >= 0 && i < items.length) v += items[i].price * n;
      }
    }
    return v * (itemsTotal - discount).clamp(0, itemsTotal) ~/ itemsTotal;
  }

  int returnedQty(int line) => returns.fold(0, (s, r) => s + r.items.where((x) => x.$1 == line).fold(0, (a, x) => a + x.$2));

  /// Still to come from the customer.
  int get left => status.isRevenue ? (total - returnedValue - received).clamp(0, total).toInt() : 0;

  /// Still to be given back to the customer: a canceled order that was paid, goods that came back.
  int get toGiveBack {
    if (returns.isNotEmpty && returns.last.over) return 0;
    if (status == OrderStatus.canceled) return received.clamp(0, 1 << 40).toInt();
    return status.isRevenue ? (received - (total - returnedValue)).clamp(0, 1 << 40).toInt() : 0;
  }
  /// The receipt picture that came with it (on this device only).
  String receipt = '';
  /// What the receipt photo said (read on the phone) and when it came — the smart seller's
  /// orders wait for you to confirm it.
  int receiptAmount = 0;

  /// L12 (24-12): what else the receipt says: the day it was paid, the last four of the card it went to.
  DateTime? receiptDate;
  String receiptCard = '';
  DateTime? receiptAt;
  /// S4 (23-12): you said no to a receipt: the order stays open for the right one, and pictures
  /// from before this moment don't count again.
  DateTime? receiptNoAt;

  /// Taken by the smart seller (AI) in a chat.
  bool get byAi => by == 'ai';

  int get itemsTotal => items.fold(0, (s, i) => s + i.price * i.qty);
  int get total => (itemsTotal + shipFee - discount).clamp(0, 1 << 40).toInt();
  /// What the goods cost you (0 when no purchase price was set).
  int get costTotal => items.fold(0, (s, i) => s + i.cost * i.qty);
  bool get hasCost => items.any((i) => i.cost > 0);

  /// Every item has its purchase price: the profit is the whole order's.
  bool get allCost => items.isNotEmpty && items.every((i) => i.cost > 0);

  Map<String, dynamic> toJson() => {
        'id': id,
        'number': number,
        'customerId': customerId,
        'items': items.map((i) => i.toJson()).toList(),
        'status': status.name,
        'createdAt': createdAt.toIso8601String(),
        'tracking': tracking,
        'shipName': shipName,
        'shipPhone': shipPhone,
        'shipAddress': shipAddress,
        'shipPostal': shipPostal,
        'payRef': payRef,
        if (shipFee > 0) 'shipFee': shipFee,
        if (discount > 0) 'discount': discount,
        if (discountCode.isNotEmpty) 'discountCode': discountCode,
        if (stockHeld) 'stockHeld': true,
        if (shipMethod.isNotEmpty) 'shipMethod': shipMethod,
        if (paidAt != null) 'paidAt': paidAt!.toIso8601String(),
        if (canceledAt != null) 'canceledAt': canceledAt!.toIso8601String(),
        if (by.isNotEmpty) 'by': by,
        if (siteCode.isNotEmpty) 'siteCode': siteCode,
        if (note.isNotEmpty) 'note': note,
        if (payBy.isNotEmpty) 'payBy': payBy,
        if (receipt.isNotEmpty) 'receipt': receipt,
        if (dueNow > 0) 'dueNow': dueNow,
        if (receiptAmount > 0) 'receiptAmount': receiptAmount,
        if (receiptDate != null) 'receiptDate': receiptDate!.toIso8601String(),
        if (receiptCard.isNotEmpty) 'receiptCard': receiptCard,
        if (receiptAt != null) 'receiptAt': receiptAt!.toIso8601String(),
        if (receiptNoAt != null) 'receiptNoAt': receiptNoAt!.toIso8601String(),
        if (restAt != null) 'restAt': restAt!.toIso8601String(),
        if (shipCost > 0) 'shipCost': shipCost,
        if (returns.isNotEmpty) 'returns': returns.map((r) => r.toJson()).toList(),
      };

  factory Order.fromJson(Map<String, dynamic> j) => Order(
        id: j['id'] as String,
        number: j['number'] as int,
        customerId: j['customerId'] as String,
        items: (j['items'] as List).map((e) => OrderItem.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        status: OrderStatus.values.byName(j['status'] as String),
        createdAt: DateTime.parse(j['createdAt'] as String),
        tracking: (j['tracking'] as String?) ?? '',
        shipName: (j['shipName'] as String?) ?? '',
        shipPhone: (j['shipPhone'] as String?) ?? '',
        shipAddress: (j['shipAddress'] as String?) ?? '',
        shipPostal: (j['shipPostal'] as String?) ?? '',
        payRef: (j['payRef'] as String?) ?? '',
        shipFee: (j['shipFee'] as num?)?.toInt() ?? 0,
        discount: (j['discount'] as num?)?.toInt() ?? 0,
        discountCode: (j['discountCode'] as String?) ?? '',
        stockHeld: j['stockHeld'] == true,
        shipMethod: (j['shipMethod'] as String?) ?? '',
        paidAt: DateTime.tryParse((j['paidAt'] as String?) ?? ''),
        canceledAt: DateTime.tryParse((j['canceledAt'] as String?) ?? ''),
      )
        ..by = (j['by'] as String?) ?? ''
        ..siteCode = (j['siteCode'] as String?) ?? ''
        ..note = (j['note'] as String?) ?? ''
        ..payBy = (j['payBy'] as String?) ?? ''
        ..receipt = (j['receipt'] as String?) ?? ''
        ..dueNow = (j['dueNow'] as num?)?.toInt() ?? 0
        ..receiptAmount = (j['receiptAmount'] as num?)?.toInt() ?? 0
        ..receiptDate = DateTime.tryParse((j['receiptDate'] as String?) ?? '')
        ..receiptCard = (j['receiptCard'] as String?) ?? ''
        ..receiptAt = DateTime.tryParse((j['receiptAt'] as String?) ?? '')
        ..receiptNoAt = DateTime.tryParse((j['receiptNoAt'] as String?) ?? '')
        ..restAt = DateTime.tryParse((j['restAt'] as String?) ?? '')
        ..shipCost = (j['shipCost'] as num?)?.toInt() ?? 0
        ..returns = [for (final x in (j['returns'] as List? ?? const [])) if (x is Map) OrderReturn.fromJson(Map<String, dynamic>.from(x))];
}

// ─────────────────────────── Settings ───────────────────────────

class QuickReply {
  QuickReply({required this.id, required this.shortcut, required this.text, List<String>? media}) : media = media ?? [];

  final String id;
  String shortcut;
  String text;
  /// Photos sent together with the text (e.g. a catalogue).
  final List<String> media;

  Map<String, dynamic> toJson() => {'id': id, 'shortcut': shortcut, 'text': text, 'media': media};

  factory QuickReply.fromJson(Map<String, dynamic> j) => QuickReply(
        id: j['id'] as String,
        shortcut: j['shortcut'] as String,
        text: j['text'] as String,
        media: (j['media'] as List?)?.map((e) => e.toString()).toList(),
      );
}

/// The owner turned AI off in the privacy centre (read where there's no AppState at hand).
bool aiOffNow = false;

/// C39 (19-12): the owner already said yes to AI on one of their devices (synced with the
/// settings, so a new device doesn't ask again).
bool aiConsentNow = false;

class BusinessSettings {
  BusinessSettings();

  /// Privacy centre: no AI at all (assistant, /ai, automatic replies). Same on every device.
  bool _aiOff = false;
  bool get aiOff => _aiOff;
  set aiOff(bool v) {
    _aiOff = v;
    aiOffNow = v;
  }

  /// C39: AI consent given once for the account (every device).
  bool _aiConsent = false;
  bool get aiConsent => _aiConsent;
  set aiConsent(bool v) {
    _aiConsent = v;
    aiConsentNow = v;
  }

  bool demoMode = false;
  /// The server's «business erased» time this device already acted on (0.50).
  String bizErasedSeen = '';
  /// Old sample chats were removed (one-time clean-up for earlier versions).
  bool demoPurged = false;
  bool autopilot = true;
  bool hoursOn = false;
  int fromMin = 9 * 60;
  int toMin = 21 * 60;
  String awayMsg = 'سلام! الان خارج از ساعت کاری هستیم. پیامتون رسید و فردا صبح اول وقت جواب می‌دیم 🌙';
  String cardNumber = '';
  String cardHolder = '';
  String storeName = 'فروشگاه من';

  /// Personal mode: your own name (the shop's stays with the shop).
  String myName = '';

  /// The language of the work: what the assistant and /ai write, what voice is
  /// heard as, default messages. 'fa' | 'en' | 'auto' (each customer's own).
  /// The app's menus follow AppState.lang (a separate setting).
  String workLang = 'fa';

  // ── Setup (6 steps) and what the assistant knows about the shop ──
  /// What the shop sells (پوشاک، کیف و کفش، …); '' = not said.
  String shopType = '';
  /// «۲ تا ۴ روز کاری», «۸۵ هزار، بالای ۲ میلیون رایگان», «تا ۷ روز تعویض», «راهنمای سایز…»
  String shipTime = '';
  String shipCost = '';
  String returns = '';
  String sizing = '';

  /// «About my business» in the seller's own words: what they sell, to whom, the tone,
  /// goals, what matters and what never to say. Every AI feature reads it.
  String bizAbout = '';

  /// Smart DM (auto-reply with the real AI): 'off' · 'sure' (answers only when the shop's
  /// facts cover it, else hands the chat to you) · 'always' (answers everything it can,
  /// says it will check and hands over when it can't).
  String autoMode = 'off';
  /// Smart seller (T1–T6): the AI talks to the customer, takes the order from real products and
  /// stock, holds the stock, asks for card-to-card, reads the receipt; you confirm each payment.
  bool salesAgent = false;
  /// The most it may take off on its own, in percent (0 = never discounts).
  int salesMaxOff = 0;
  /// An order with no receipt is canceled (stock back) after this many hours.
  int salesHoldHours = 48;
  /// T7: on Instagram, keep answering on Inzo's server while this phone is away (Inzo closed).
  bool salesAlways = true;
  /// C26 (19-12): say «this reply is automatic» in the first message (off by default: customers
  /// trust it less; Meta asks for it only where the law does).
  bool salesTell = false;
  /// S10 (21-12): when the smart seller answers — 'dm' (after smart DM), 'buy' (buying questions), 'all'.
  String salesMode = 'buy';
  /// S16 (23-12): products handed over in person: 'deposit' (now, the rest on delivery) or 'cod'.
  String salesInPerson = 'deposit';
  int salesDeposit = 30;
  /// You said yes to keeping open sales (phone, address, card number, sealed) on Inzo's server, so
  /// it can sell to the end while Inzo is closed. Without it the server only answers, as before.
  bool salesKeep = false;
  /// S33: minutes after your last message until the smart seller is back (0 = only when you say so).
  int salesBack = 30;
  /// S12: one polite reminder to a customer who went quiet in the middle of a sale.
  bool salesNudge = true;
  /// S19–S21: what you hear about while Inzo is closed, through Inzo's Telegram bot (off by default).
  bool salesBot = false;
  List<String> salesNews = ['placed', 'receipt', 'handoff', 'gaveup', 'done'];
  /// 24-12 — L7: 'warm' | 'formal', and your own way of talking in a few words (learnt from your answers when you ask for it).
  String salesTone = 'warm';
  String salesStyle = '';
  /// L4 / L5: customers' pictures and voices go to the AI too (you said yes to it).
  bool salesSee = false;
  /// L9: one product that goes with it, once.
  bool salesPair = true;
  /// L6: what you answered once, for everyone after: {id, q, a, pid}.
  List<Map<String, dynamic>> sellerAnswers = [];
  /// … and the questions still waiting for you: {id, q, pid, conv, at}.
  List<Map<String, dynamic>> sellerAsks = [];
  /// The «ready to sell» steps you did (K9).
  bool salesReady = false;

  /// D5 (24-12): «تا شب خاموش»: it comes back by itself then.
  DateTime? salesOffUntil;

  /// K6: members who may confirm receipts hear about orders and receipts in their own Telegram.
  bool salesTeamNews = true;

  /// D7 (24-12): names and corrections the owner's assistant learnt (see AsstMemory).
  Map<String, dynamic> asstWords = {};
  /// How the shop ships, with price and time (setup step 5 and Settings → Shipping are the same list).
  List<ShipOpt> shipMethods = [];
  /// Free shipping from this order amount up (0 = never).
  int freeShipOver = 0;
  /// The shop's logo on this device (invoices, labels); '' = a letter of the shop's name.
  String shopLogo = '';
  /// Steps the seller chose to skip ('ig', 'chats', 'shop', 'products', 'facts').
  List<String> setupSkipped = [];

  /// Setup steps finished on any device of this account (kept, so another device
  /// that hasn't connected Telegram itself still counts it as done).
  List<String> setupDone = [];

  /// Messages deleted "for me" on Instagram / WhatsApp / bots (their ids), so a
  /// reload from the channel doesn't bring them back. Follows the account; newest 3000.
  List<String> hiddenMsgs = [];

  /// Personal or business was picked (first setup step).
  bool modeChosen = false;
  /// When it was picked on the welcome screens, before signing in (ms; 0 = not there): a
  /// new account takes it; an account that already has a mode keeps its own.
  int modePickedAt = 0;
  /// The setup card was closed (it stays in Settings).
  bool setupHidden = false;
  /// Sales radar at the top of «All».
  bool radarOn = true;
  /// The morning card above the chats (yesterday's sales, who's waiting, what to do today).
  bool morningOn = true;
  /// The day it was closed ('2026-12-01'): it comes back tomorrow.
  String morningSeen = '';
  /// Hold the mic: what you say is written in the box (instead of a voice message).
  bool voiceTyping = true;
  /// The on-phone voice model was removed by hand: don't fetch it again by itself.
  bool sttModelOff = false;
  /// Quiet hours: chat notifications come silently between these minutes of the day
  /// (orders and payments still ring).
  bool quietOn = false;
  int quietFrom = 23 * 60;
  int quietTo = 8 * 60;

  /// Inside quiet hours right now (the range can cross midnight).
  bool get quietNow {
    if (!quietOn) return false;
    final n = DateTime.now();
    final m = n.hour * 60 + n.minute;
    return quietFrom <= quietTo ? (m >= quietFrom && m < quietTo) : (m >= quietFrom || m < quietTo);
  }

  /// The shop's name for invoices and labels (the printed title, or the name from setup).
  String get shopTitle {
    final h = printHeader.trim();
    return h.isNotEmpty && h != 'فروشگاه من' ? h : storeName;
  }

  static const _shipNames = {'post': 'پست', 'tipax': 'تیپاکس', 'chapar': 'چاپار', 'peyk': 'پیک'};

  /// «پست ۸۵ هزار تومان (۳ تا ۵ روز کاری)، تیپاکس …؛ رایگان بالای ۲ میلیون»
  String shipSummaryFa() {
    if (shipMethods.isEmpty) return '';
    String m(int v) => v == 0 ? 'رایگان' : (v % 1000000 == 0 ? '${v ~/ 1000000} میلیون تومان' : (v % 1000 == 0 ? '${v ~/ 1000} هزار تومان' : '$v تومان'));
    final parts = shipMethods.map((e) => '${_shipNames[e.id] ?? e.id} ${m(e.price)}${e.time.trim().isEmpty ? '' : ' (${e.time.trim()})'}').join('، ');
    return freeShipOver > 0 ? '$parts؛ ارسال رایگان برای خرید بالای ${m(freeShipOver)}' : parts;
  }

  /// One line of facts for the assistant and /ai ('' when nothing is filled in).
  String shopFactsFa() => [
        if (shopType.trim().isNotEmpty) 'نوع کالا: ${shopType.trim()}',
        if (shipMethods.isNotEmpty) 'ارسال: ${shipSummaryFa()}',
        if (shipMethods.isEmpty && shipTime.trim().isNotEmpty) 'زمان ارسال: ${shipTime.trim()}',
        if (shipMethods.isEmpty && shipCost.trim().isNotEmpty) 'هزینه‌ی ارسال: ${shipCost.trim()}',
        if (returns.trim().isNotEmpty) 'مرجوعی و تعویض: ${returns.trim()}',
        if (sizing.trim().isNotEmpty) 'سایزبندی: ${sizing.trim()}',
        if (bizAbout.trim().isNotEmpty) 'درباره‌ی کسب‌وکار (از زبان خود فروشنده): ${bizAbout.trim().length > 700 ? bizAbout.trim().substring(0, 700) : bizAbout.trim()}',
      ].join(' · ');

  // Assistant
  bool welcomeOn = true;
  String welcomeMsg = 'سلام 🌸 به فروشگاه ما خوش اومدی! سوالت رو بپرس، در کمترین زمان جواب می‌دیم.';

  // Handing chats to people (the team)
  /// Minutes a customer waits before the steps below (0 = right away).
  int handoffWait = 0;
  /// Who hears «a customer is waiting»: 'owner', 'team' or 'off'.
  String waitNotify = 'owner';
  /// Who takes a waiting chat on their own: 'off', 'round' (in turn) or 'least' (fewest open chats).
  String autoAssign = 'off';
  /// A short «someone will answer soon» to the customer once the wait is over.
  bool interimOn = false;
  String interimMsg = 'سلام، پیامتون رسید 🌸 همکارمون چند دقیقه‌ی دیگه جوابتون رو می‌ده.';

  // Orders
  bool orderNotify = true;
  bool surveyOn = true;

  // Notifications & privacy
  bool notifSound = true;
  bool hidePreviews = false;
  bool appLock = false;

  // Data
  bool autoPhotos = true;
  bool autoVoice = true;
  bool autoVideo = false;
  bool autoFiles = false;
  bool autoMusic = false;
  /// Auto-download also on mobile data (off = Wi-Fi only).
  bool autoOnMobile = true;
  /// Largest video / file / music that downloads by itself (MB).
  int autoMaxMb = 15;

  // Appearance
  String themeMode = 'system'; // system | light | dark
  /// D4 (20-12): the chat wallpaper (ChatWall ids: lilac, mint, sky, peach, sand, plain).
  String chatWall = 'lilac';
  bool powerSaving = false;

  // Text size (1.0 = default)
  double textScale = 1.0;

  /// Personal mode: a lighter Inzo for everyday chats — the selling tools
  /// (online store, orders, sales) are hidden. Business = the full app.
  bool personal = false;

  // Onboarding done
  bool onboarded = false;

  // Print template
  /// '' = the shop's name from setup.
  String printHeader = '';
  String printThanks = '{نام} عزیز، مرسی از خریدت 💜';
  String printFooter = 'پیج ما رو دنبال کن تا از تخفیف‌ها جا نمونی {پیج}';
  String paper = 'a5'; // a4 | a5 | label | roll80 | roll58
  bool printPhone = true;
  bool printAddress = true;
  bool printQr = true;
  String printerUrl = '';
  String printerName = '';

  // Proxy (used for real channel connections)
  // Telegram (real connection)
  bool tgConnected = false;

  /// The Telegram account on this device, and the shop's own one (set by the owner's phone).
  int tgMeId = 0;
  int shopTg = 0;
  bool tgPv = true;
  bool tgGroups = false;
  bool tgChannels = false;
  List<int> tgFolders = [];
  /// Auto-reply / welcome on Telegram. Off by default: the account also has personal chats.
  bool tgAutomate = false;

  /// Individual Telegram chats added by hand (any PV, Saved Messages, a single
  /// group or channel), on top of the kinds chosen above.
  List<int> tgPicked = [];

  /// Telegram chats pinned to the top inside Inzo (kept in Inzo, Telegram's own pins untouched).
  List<int> tgPins = [];

  // Telegram proxy (like Telegram: a list, one in use, optional auto-switch)
  bool proxyOn = false;
  List<ProxyEntry> proxies = [];
  String proxyActive = '';
  bool proxyAutoSwitch = true;
  // Old single-proxy fields (read once to move into [proxies]).
  String proxyHost = '';
  String proxyPort = '';
  String proxySecret = '';

  ProxyEntry? get activeProxy {
    for (final p in proxies) {
      if (p.id == proxyActive) return p;
    }
    return proxies.isEmpty ? null : proxies.first;
  }

  // App lock (Telegram-style passcode, Face ID / fingerprint optional)
  String passHash = '';
  String passSalt = '';
  bool lockBiometric = true;
  /// Lock after this many minutes in the background (0 = right away).
  int autoLockMin = 1;

  /// Swipe on a chat row: true = actions (pin, read, mute, archive) like Telegram.
  bool chatSwipe = true;

  // Payment & shipping
  String sheba = '';
  String carrier = 'post'; // post | tipax | chapar | peyk
  Map<String, String> trackLinks = {
    'post': 'https://tracking.post.ir/?id={code}',
    'tipax': 'https://tipaxco.com/tracking?code={code}',
    'chapar': 'https://chaparnet.com/track/{code}',
    'peyk': '',
  };

  // Storage
  int keepMediaDays = 0; // 0 = forever
  int maxCacheGb = 0; // 0 = no limit

  // First launch: language picked
  bool langChosen = false;

  // Ghost mode: read without "seen" (per channel) and hide "online"
  bool ghostTg = false;
  bool ghostIg = false;
  bool ghostWa = false;
  bool ghostHideOnline = false;

  // Instagram / WhatsApp (through Inzo's server): linked accounts, shown in the inbox
  bool igLinked = false;
  bool waLinked = false;
  String igUser = '';
  String waUser = '';
  /// Last server event already read (new DMs / comments).
  int socialAfter = 0;

  // Studio: business channels to publish to (Telegram chat ids)
  List<int> tgPostChannels = [];

  // Bale / Rubika bot tokens (channel id → token), stay on this phone only
  Map<String, String> botTokens = {};
  // Android: keep Inzo connected in the background (real notifications)
  bool keepAlive = true;
  // Android: show messenger notifications (PVs) in the inbox
  // Show a notification for each new message while Inzo is in the background
  bool localNotifs = true;

  // Show sample (demo) chats next to real ones
  bool showSamples = false;

  // Your own wording for messages sent to customers (key.fa / key.en). Empty = default text.
  Map<String, String> templates = {};

  Map<String, dynamic> toJson() => {
        'demoMode': demoMode,
        if (bizErasedSeen.isNotEmpty) 'bizErasedSeen': bizErasedSeen,
        'demoPurged': demoPurged,
        'autopilot': autopilot,
        'hoursOn': hoursOn,
        'fromMin': fromMin,
        'toMin': toMin,
        'awayMsg': awayMsg,
        'cardNumber': cardNumber,
        'cardHolder': cardHolder,
        'storeName': storeName,
        'myName': myName,
        'workLang': workLang,
        'shopType': shopType,
        'shipTime': shipTime,
        'shipCost': shipCost,
        'returns': returns,
        'sizing': sizing,
        'bizAbout': bizAbout,
        'autoMode': autoMode,
        'salesAgent': salesAgent,
        'salesMaxOff': salesMaxOff,
        'salesHoldHours': salesHoldHours,
        'salesAlways': salesAlways,
        'salesTell': salesTell,
        'salesMode': salesMode,
        'salesInPerson': salesInPerson,
        'salesDeposit': salesDeposit,
        'salesBack': salesBack,
        'salesKeep': salesKeep,
        'salesNudge': salesNudge,
        'salesBot': salesBot,
        'salesNews': salesNews,
        'salesTone': salesTone,
        'salesStyle': salesStyle,
        'salesSee': salesSee,
        'salesPair': salesPair,
        'sellerAnswers': sellerAnswers,
        'sellerAsks': sellerAsks,
        'salesReady': salesReady,
        if (salesOffUntil != null) 'salesOffUntil': salesOffUntil!.toIso8601String(),
        'salesTeamNews': salesTeamNews,
        'asstWords': asstWords,
        'setupSkipped': setupSkipped,
        'setupDone': setupDone,
        'hiddenMsgs': hiddenMsgs,
        'modeChosen': modeChosen,
        'modePickedAt': modePickedAt,
        'aiOff': aiOff,
        if (aiConsent) 'aiOk': true,
        'shipMethods': shipMethods.map((e) => e.toJson()).toList(),
        'freeShipOver': freeShipOver,
        'shopLogo': shopLogo,
        'setupHidden': setupHidden,
        'radarOn': radarOn,
        'morningOn': morningOn,
        'voiceTyping': voiceTyping,
        'sttModelOff': sttModelOff,
        'quietOn': quietOn,
        'quietFrom': quietFrom,
        'quietTo': quietTo,
        'morningSeen': morningSeen,
        'welcomeOn': welcomeOn,
        'welcomeMsg': welcomeMsg,
        'handoffWait': handoffWait,
        'waitNotify': waitNotify,
        'autoAssign': autoAssign,
        'interimOn': interimOn,
        'interimMsg': interimMsg,
        'orderNotify': orderNotify,
        'surveyOn': surveyOn,
        'notifSound': notifSound,
        'hidePreviews': hidePreviews,
        'appLock': appLock,
        'autoPhotos': autoPhotos,
        'autoVoice': autoVoice,
        'autoVideo': autoVideo,
        'autoFiles': autoFiles,
        'autoMusic': autoMusic,
        'autoOnMobile': autoOnMobile,
        'autoMaxMb': autoMaxMb,
        'themeMode': themeMode,
        'chatWall': chatWall,
        'powerSaving': powerSaving,
        'textScale': textScale,
        'personal': personal,
        'onboarded': onboarded,
        'printHeader': printHeader,
        'printThanks': printThanks,
        'printFooter': printFooter,
        'paper': paper,
        'printPhone': printPhone,
        'printAddress': printAddress,
        'printQr': printQr,
        'printerUrl': printerUrl,
        'printerName': printerName,
        'tgConnected': tgConnected,
        'tgMeId': tgMeId,
        'shopTg': shopTg,
        'tgPv': tgPv,
        'tgGroups': tgGroups,
        'tgChannels': tgChannels,
        'tgAutomate': tgAutomate,
        'proxyOn': proxyOn,
        'proxies': proxies.map((e) => e.toJson()).toList(),
        'proxyActive': proxyActive,
        'proxyAutoSwitch': proxyAutoSwitch,
        'tgPicked': tgPicked.toList(),
        'tgPins': tgPins.toList(),
        'passHash': passHash,
        'passSalt': passSalt,
        'lockBiometric': lockBiometric,
        'autoLockMin': autoLockMin,
        'chatSwipe': chatSwipe,
        'proxyHost': proxyHost,
        'proxyPort': proxyPort,
        'proxySecret': proxySecret,
        'sheba': sheba,
        'carrier': carrier,
        'keepMediaDays': keepMediaDays,
        'maxCacheGb': maxCacheGb,
        'tgFolders': tgFolders.toList(),
        'langChosen': langChosen,
        'showSamples': showSamples,
        'tgPostChannels': tgPostChannels,
        'botTokens': botTokens,
        'templates': templates,
        'keepAlive': keepAlive,
        'localNotifs': localNotifs,
        'ghostTg': ghostTg,
        'ghostIg': ghostIg,
        'ghostWa': ghostWa,
        'ghostHideOnline': ghostHideOnline,
        'igLinked': igLinked,
        'waLinked': waLinked,
        'igUser': igUser,
        'waUser': waUser,
        'socialAfter': socialAfter,
        'trackLinks': trackLinks,
      };

  factory BusinessSettings.fromJson(Map<String, dynamic> j) {
    final b = BusinessSettings();
    T v<T>(String k, T d) => j[k] is T ? j[k] as T : d;
    b.demoMode = v('demoMode', b.demoMode);
    b.bizErasedSeen = v('bizErasedSeen', b.bizErasedSeen);
    b.demoPurged = v('demoPurged', b.demoPurged);
    b.autopilot = v('autopilot', b.autopilot);
    b.hoursOn = v('hoursOn', b.hoursOn);
    b.fromMin = v('fromMin', b.fromMin);
    b.toMin = v('toMin', b.toMin);
    b.awayMsg = v('awayMsg', b.awayMsg);
    b.cardNumber = v('cardNumber', b.cardNumber);
    b.cardHolder = v('cardHolder', b.cardHolder);
    b.storeName = v('storeName', b.storeName);
    b.myName = v('myName', b.myName);
    b.workLang = v('workLang', b.workLang);
    b.shopType = v('shopType', b.shopType);
    b.shipTime = v('shipTime', b.shipTime);
    b.shipCost = v('shipCost', b.shipCost);
    b.returns = v('returns', b.returns);
    b.sizing = v('sizing', b.sizing);
    b.bizAbout = v('bizAbout', b.bizAbout);
    b.autoMode = v('autoMode', b.autoMode);
    b.salesAgent = j['salesAgent'] == true;
    b.salesMaxOff = ((j['salesMaxOff'] as num?)?.toInt() ?? 0).clamp(0, 30).toInt();
    b.salesHoldHours = ((j['salesHoldHours'] as num?)?.toInt() ?? 48).clamp(6, 168).toInt();
    b.salesAlways = j['salesAlways'] as bool? ?? true;
    b.salesTell = j['salesTell'] as bool? ?? false;
    b.salesMode = j['salesMode'] as String? ?? 'buy';
    b.salesInPerson = j['salesInPerson'] == 'cod' ? 'cod' : 'deposit';
    b.salesDeposit = ((j['salesDeposit'] as num?)?.toInt() ?? 30).clamp(5, 95).toInt();
    b.salesBack = const [30, 120, 0].contains(j['salesBack']) ? j['salesBack'] as int : 30;
    b.salesKeep = j['salesKeep'] == true;
    b.salesNudge = j['salesNudge'] as bool? ?? true;
    b.salesBot = j['salesBot'] == true;
    b.salesNews = (j['salesNews'] as List?)?.map((e) => e.toString()).toList() ?? b.salesNews;
    b.salesTone = j['salesTone'] == 'formal' ? 'formal' : 'warm';
    b.salesStyle = j['salesStyle'] as String? ?? '';
    b.salesSee = j['salesSee'] == true;
    b.salesPair = j['salesPair'] as bool? ?? true;
    List<Map<String, dynamic>> maps(Object? v) => [for (final x in (v as List?) ?? const []) if (x is Map) Map<String, dynamic>.from(x)];
    b.sellerAnswers = maps(j['sellerAnswers']);
    b.sellerAsks = maps(j['sellerAsks']);
    b.salesReady = j['salesReady'] == true;
    b.salesOffUntil = DateTime.tryParse('${j['salesOffUntil'] ?? ''}');
    b.salesTeamNews = j['salesTeamNews'] as bool? ?? true;
    b.asstWords = j['asstWords'] is Map ? Map<String, dynamic>.from(j['asstWords'] as Map) : {};
    b.setupSkipped = (j['setupSkipped'] as List?)?.map((e) => e.toString()).toList() ?? [];
    b.setupDone = (j['setupDone'] as List?)?.map((e) => e.toString()).toList() ?? [];
    b.hiddenMsgs = (j['hiddenMsgs'] as List?)?.map((e) => e.toString()).toList() ?? [];
    b.modeChosen = j['modeChosen'] == true;
    b.modePickedAt = (j['modePickedAt'] as num?)?.toInt() ?? 0;
    b.aiOff = j['aiOff'] == true;
    b.aiConsent = j['aiOk'] == true;
    b.shipMethods = (j['shipMethods'] as List?)?.map((e) => ShipOpt.fromJson(Map<String, dynamic>.from(e as Map))).toList() ?? [];
    b.freeShipOver = (j['freeShipOver'] as num?)?.toInt() ?? 0;
    b.shopLogo = (j['shopLogo'] as String?) ?? '';
    b.setupHidden = v('setupHidden', b.setupHidden);
    b.radarOn = v('radarOn', b.radarOn);
    b.morningOn = v('morningOn', b.morningOn);
    b.voiceTyping = v('voiceTyping', b.voiceTyping);
    b.sttModelOff = v('sttModelOff', b.sttModelOff);
    b.quietOn = v('quietOn', b.quietOn);
    b.quietFrom = (j['quietFrom'] as num?)?.toInt() ?? b.quietFrom;
    b.quietTo = (j['quietTo'] as num?)?.toInt() ?? b.quietTo;
    b.morningSeen = v('morningSeen', b.morningSeen);
    b.welcomeOn = v('welcomeOn', b.welcomeOn);
    b.welcomeMsg = v('welcomeMsg', b.welcomeMsg);
    b.handoffWait = (j['handoffWait'] as num?)?.toInt() ?? 0;
    b.waitNotify = v('waitNotify', b.waitNotify);
    b.autoAssign = v('autoAssign', b.autoAssign);
    b.interimOn = v('interimOn', b.interimOn);
    b.interimMsg = v('interimMsg', b.interimMsg);
    b.orderNotify = v('orderNotify', b.orderNotify);
    b.surveyOn = v('surveyOn', b.surveyOn);
    b.notifSound = v('notifSound', b.notifSound);
    b.hidePreviews = v('hidePreviews', b.hidePreviews);
    b.appLock = v('appLock', b.appLock);
    b.autoPhotos = v('autoPhotos', b.autoPhotos);
    b.autoVoice = v('autoVoice', b.autoVoice);
    b.autoVideo = v('autoVideo', b.autoVideo);
    b.autoFiles = v('autoFiles', b.autoFiles);
    b.autoMusic = v('autoMusic', b.autoMusic);
    b.autoOnMobile = v('autoOnMobile', b.autoOnMobile);
    b.autoMaxMb = v('autoMaxMb', b.autoMaxMb);
    b.themeMode = v('themeMode', b.themeMode);
    b.chatWall = v('chatWall', b.chatWall);
    b.powerSaving = v('powerSaving', b.powerSaving);
    b.textScale = (j['textScale'] as num?)?.toDouble() ?? b.textScale;
    b.personal = v('personal', b.personal);
    b.onboarded = v('onboarded', b.onboarded);
    b.printHeader = v('printHeader', b.printHeader);
    b.printThanks = v('printThanks', b.printThanks);
    b.printFooter = v('printFooter', b.printFooter);
    b.paper = v('paper', b.paper);
    b.printPhone = v('printPhone', b.printPhone);
    b.printAddress = v('printAddress', b.printAddress);
    b.printQr = v('printQr', b.printQr);
    b.printerUrl = v('printerUrl', b.printerUrl);
    b.printerName = v('printerName', b.printerName);
    b.tgConnected = v('tgConnected', b.tgConnected);
    b.tgMeId = v('tgMeId', b.tgMeId);
    b.shopTg = v('shopTg', b.shopTg);
    b.tgPv = v('tgPv', b.tgPv);
    b.tgGroups = v('tgGroups', b.tgGroups);
    b.tgChannels = v('tgChannels', b.tgChannels);
    b.tgAutomate = v('tgAutomate', b.tgAutomate);
    b.proxyOn = v('proxyOn', b.proxyOn);
    b.proxyHost = v('proxyHost', b.proxyHost);
    b.proxyPort = v('proxyPort', b.proxyPort);
    b.proxySecret = v('proxySecret', b.proxySecret);
    if (j['proxies'] is List) {
      b.proxies = (j['proxies'] as List).whereType<Map>().map((e) => ProxyEntry.fromJson(Map<String, dynamic>.from(e))).toList();
    } else if (b.proxyHost.isNotEmpty && int.tryParse(b.proxyPort) != null) {
      // one-time move of the old single proxy into the list
      final p = ProxyEntry(
        type: b.proxySecret.isNotEmpty ? ProxyKind.mtproto : ProxyKind.socks5,
        server: b.proxyHost.trim(),
        port: int.parse(b.proxyPort),
        secret: b.proxySecret.trim(),
      );
      b.proxies = [p];
      b.proxyActive = p.id;
    }
    b.proxyActive = v('proxyActive', b.proxyActive);
    b.proxyAutoSwitch = v('proxyAutoSwitch', b.proxyAutoSwitch);
    if (j['tgPicked'] is List) b.tgPicked = (j['tgPicked'] as List).whereType<num>().map((e) => e.toInt()).toList();
    if (j['tgPins'] is List) b.tgPins = (j['tgPins'] as List).whereType<num>().map((e) => e.toInt()).toList();
    b.passHash = v('passHash', b.passHash);
    b.passSalt = v('passSalt', b.passSalt);
    b.lockBiometric = v('lockBiometric', b.lockBiometric);
    b.autoLockMin = v('autoLockMin', b.autoLockMin);
    b.chatSwipe = v('chatSwipe', b.chatSwipe);
    b.sheba = v('sheba', b.sheba);
    b.carrier = v('carrier', b.carrier);
    b.keepMediaDays = v('keepMediaDays', b.keepMediaDays);
    b.maxCacheGb = v('maxCacheGb', b.maxCacheGb);
    b.langChosen = v('langChosen', v('onboarded', false));
    b.showSamples = v('showSamples', b.showSamples);
    b.ghostTg = v('ghostTg', b.ghostTg);
    b.ghostIg = v('ghostIg', b.ghostIg);
    b.ghostWa = v('ghostWa', b.ghostWa);
    b.igLinked = v('igLinked', b.igLinked);
    b.waLinked = v('waLinked', b.waLinked);
    b.igUser = v('igUser', b.igUser);
    b.waUser = v('waUser', b.waUser);
    b.socialAfter = v('socialAfter', b.socialAfter);
    b.ghostHideOnline = v('ghostHideOnline', b.ghostHideOnline);
    if (j['templates'] is Map) b.templates = (j['templates'] as Map).map((k, v) => MapEntry(k.toString(), v.toString()));
    if (j['botTokens'] is Map) b.botTokens = (j['botTokens'] as Map).map((k, v) => MapEntry(k.toString(), v.toString()));
    b.keepAlive = v('keepAlive', b.keepAlive);
    b.localNotifs = v('localNotifs', b.localNotifs);
    if (j['tgPostChannels'] is List) b.tgPostChannels = (j['tgPostChannels'] as List).whereType<num>().map((e) => e.toInt()).toList();
    if (j['tgFolders'] is List) {
      b.tgFolders
        ..clear()
        ..addAll((j['tgFolders'] as List).whereType<num>().map((e) => e.toInt()));
    }
    if (j['trackLinks'] is Map) b.trackLinks = {...b.trackLinks, ...(j['trackLinks'] as Map).map((k, x) => MapEntry(k.toString(), x.toString()))};
    return b;
  }
}

// ─────────────────────────── Proxy ───────────────────────────

enum ProxyKind { mtproto, socks5, http }

/// One proxy in the list (Settings › Telegram proxy).
class ProxyEntry {
  ProxyEntry({
    String? id,
    required this.type,
    required this.server,
    required this.port,
    this.secret = '',
    this.user = '',
    this.pass = '',
  }) : id = id ?? 'p${DateTime.now().microsecondsSinceEpoch}';

  final String id;
  ProxyKind type;
  String server;
  int port;
  String secret;
  String user;
  String pass;

  /// Same server, port and kind (used to avoid duplicates).
  bool same(ProxyEntry o) => o.type == type && o.server.toLowerCase() == server.toLowerCase() && o.port == port;

  String get typeName => switch (type) {
        ProxyKind.mtproto => 'MTProto',
        ProxyKind.socks5 => 'SOCKS5',
        ProxyKind.http => 'HTTP',
      };

  /// TDLib "proxy" object.
  Map<String, dynamic> toTd() => {
        '@type': 'proxy',
        'server': server,
        'port': port,
        'type': switch (type) {
          ProxyKind.mtproto => {'@type': 'proxyTypeMtproto', 'secret': secret},
          ProxyKind.socks5 => {'@type': 'proxyTypeSocks5', 'username': user, 'password': pass},
          ProxyKind.http => {'@type': 'proxyTypeHttp', 'username': user, 'password': pass, 'http_only': false},
        },
      };

  /// Shareable link, the same format Telegram uses.
  String get link {
    final q = <String, String>{'server': server, 'port': '$port'};
    if (type == ProxyKind.mtproto) {
      q['secret'] = secret;
    } else {
      if (user.isNotEmpty) q['user'] = user;
      if (pass.isNotEmpty) q['pass'] = pass;
    }
    final path = type == ProxyKind.mtproto ? 'proxy' : 'socks';
    return Uri(scheme: 'https', host: 't.me', path: path, queryParameters: q).toString();
  }

  /// Reads tg://proxy, tg://socks, t.me/proxy, t.me/socks (and telegram.me) links.
  static ProxyEntry? parse(String raw) {
    var t = raw.trim();
    if (t.isEmpty) return null;
    // the link may sit inside a longer text
    final m = RegExp(r'(tg://(?:proxy|socks|http)\?\S+|(?:https?://)?(?:t|telegram)\.me/(?:proxy|socks|http)\?\S+)', caseSensitive: false).firstMatch(t);
    if (m == null) return null;
    t = m.group(0)!;
    if (!t.contains('://')) t = 'https://$t';
    final u = Uri.tryParse(t.replaceAll('&amp;', '&'));
    if (u == null) return null;
    final kind = (u.scheme == 'tg' ? u.host : (u.pathSegments.isEmpty ? '' : u.pathSegments.first)).toLowerCase();
    final q = u.queryParameters;
    final server = (q['server'] ?? '').trim();
    final port = int.tryParse((q['port'] ?? '').trim()) ?? 0;
    if (server.isEmpty || port <= 0 || port > 65535) return null;
    final secret = (q['secret'] ?? '').trim();
    if (kind == 'proxy' || secret.isNotEmpty) {
      if (secret.isEmpty) return null;
      return ProxyEntry(type: ProxyKind.mtproto, server: server, port: port, secret: secret);
    }
    return ProxyEntry(
      type: kind == 'http' ? ProxyKind.http : ProxyKind.socks5,
      server: server,
      port: port,
      user: q['user'] ?? '',
      pass: q['pass'] ?? '',
    );
  }

  Map<String, dynamic> toJson() => {'id': id, 'type': type.name, 'server': server, 'port': port, 'secret': secret, 'user': user, 'pass': pass};

  factory ProxyEntry.fromJson(Map<String, dynamic> j) => ProxyEntry(
        id: j['id']?.toString(),
        type: ProxyKind.values.firstWhere((k) => k.name == j['type'], orElse: () => ProxyKind.mtproto),
        server: (j['server'] ?? '').toString(),
        port: (j['port'] as num?)?.toInt() ?? 0,
        secret: (j['secret'] ?? '').toString(),
        user: (j['user'] ?? '').toString(),
        pass: (j['pass'] ?? '').toString(),
      );
}

// ─────────────────────────── Folders, waitlist, subscription ───────────────────────────

/// A custom inbox folder, e.g. "Wholesale" = Telegram + WhatsApp chats tagged wholesale.
class ChatFolder {
  ChatFolder({required this.id, required this.name, Set<String>? channels, Set<String>? tags, this.onlyWaiting = false})
      : channels = channels ?? {},
        tags = tags ?? {};

  final String id;
  String name;
  final Set<String> channels; // empty = all channels
  final Set<String> tags; // empty = any tag
  bool onlyWaiting;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'channels': channels.toList(), 'tags': tags.toList(), 'onlyWaiting': onlyWaiting};

  factory ChatFolder.fromJson(Map<String, dynamic> j) => ChatFolder(
        id: j['id'] as String,
        name: j['name'] as String,
        channels: (j['channels'] as List).map((e) => e as String).toSet(),
        tags: (j['tags'] as List).map((e) => e as String).toSet(),
        onlyWaiting: (j['onlyWaiting'] as bool?) ?? false,
      );
}

/// "Let me know when it's back" — a customer waiting for an item.
class WaitEntry {
  WaitEntry({required this.id, required this.item, required this.customerId, required this.conversationId, required this.at, this.notified = false, this.productId = '', this.color = '', this.size = ''});

  /// L8 (24-12): the exact thing, when the smart seller put it on the list: told by itself when it's back.
  final String productId, color, size;

  final String id;
  final String item;
  final String customerId;
  final String conversationId;
  final DateTime at;
  bool notified;

  Map<String, dynamic> toJson() =>
      {'id': id, 'item': item, 'customerId': customerId, 'conversationId': conversationId, 'at': at.toIso8601String(), 'notified': notified,
       if (productId.isNotEmpty) 'pid': productId, if (color.isNotEmpty) 'c': color, if (size.isNotEmpty) 's': size};

  factory WaitEntry.fromJson(Map<String, dynamic> j) => WaitEntry(
        id: j['id'] as String,
        item: j['item'] as String,
        customerId: j['customerId'] as String,
        conversationId: j['conversationId'] as String,
        at: DateTime.parse(j['at'] as String),
        notified: (j['notified'] as bool?) ?? false,
        productId: '${j['pid'] ?? ''}',
        color: '${j['c'] ?? ''}',
        size: '${j['s'] ?? ''}',
      );
}

/// Subscription packages: 3, 6 and 12 months, all features, monthly AI quota.
class Plan {
  const Plan({required this.id, required this.months, required this.price, required this.aiPerMonth, this.badgeFa, this.badgeEn, this.listPrice = 0});

  final String id;
  final int months;
  final int price; // toman — what it costs now (from the server when online)
  final int aiPerMonth;
  final String? badgeFa;
  final String? badgeEn;
  /// Price before a sale (0 = no sale).
  final int listPrice;

  bool get onSale => listPrice > price;

  static Plan trial = const Plan(id: 'trial', months: 0, price: 0, aiPerMonth: 50);
  /// Built-in prices; replaced by the admin panel's prices from GET /config.
  static List<Plan> all = const [
    Plan(id: 'm3', months: 3, price: 2900000, aiPerMonth: 800),
    Plan(id: 'm6', months: 6, price: 5200000, aiPerMonth: 1000, badgeFa: 'محبوب‌ترین', badgeEn: 'Most popular'),
    Plan(id: 'm12', months: 12, price: 9500000, aiPerMonth: 1500, badgeFa: 'به‌صرفه‌ترین', badgeEn: 'Best value'),
  ];

  static Plan personal = const Plan(id: 'personal', months: 0, price: 0, aiPerMonth: 80);

  static Plan byId(String id) => id == 'trial' ? trial : (id == 'personal' ? personal : all.firstWhere((p) => p.id == id, orElse: () => trial));
}

class AiPack {
  const AiPack(this.messages, this.price, {this.listPrice = 0});
  final int messages;
  final int price;
  final int listPrice;

  static List<AiPack> all = const [AiPack(500, 450000), AiPack(1500, 1200000), AiPack(5000, 3500000)];

  /// Prices from the server's catalogue (GET /config -> plans).
  static void applyCatalog(List<dynamic> items) {
    final plans = <Plan>[], packs = <AiPack>[], replyPacks = <ReplyPack>[];
    for (final x in items) {
      if (x is! Map) continue;
      final id = '${x['id']}';
      final price = (x['price'] as num?)?.toInt() ?? 0;
      final list = (x['list'] as num?)?.toInt() ?? 0;
      final months = (x['months'] as num?)?.toInt() ?? 0;
      if (price <= 0) continue;
      if (months > 0) {
        final old = Plan.all.where((p) => p.id == id).firstOrNull;
        plans.add(Plan(id: id, months: months, price: price, listPrice: list > price ? list : 0, aiPerMonth: (x['aiPerMonth'] as num?)?.toInt() ?? old?.aiPerMonth ?? 0, badgeFa: old?.badgeFa, badgeEn: old?.badgeEn));
      } else {
        final n = (x['ai'] as num?)?.toInt() ?? 0;
        final r = (x['replies'] as num?)?.toInt() ?? 0;
        if (n > 0) packs.add(AiPack(n, price, listPrice: list > price ? list : 0));
        if (r > 0) replyPacks.add(ReplyPack(r, price, listPrice: list > price ? list : 0));
      }
    }
    if (plans.isNotEmpty) Plan.all = plans..sort((a, b) => a.months - b.months);
    if (packs.isNotEmpty) AiPack.all = packs..sort((a, b) => a.messages - b.messages);
    ReplyPack.all = replyPacks..sort((a, b) => a.replies - b.replies);
  }
}

/// «اشتراک + سایت» (26-12): both for the same months, cheaper than apart. Only from the server.
class SitePack {
  const SitePack(this.id, this.months, this.price, this.listPrice, this.percent);
  final String id;
  final int months;
  final int price;
  final int listPrice;
  final int percent;

  static List<SitePack> all = const [];

  static void apply(Object? items) {
    int n(Object? v) => (v as num?)?.toInt() ?? 0;
    all = [
      for (final x in (items is List ? items : const []))
        if (x is Map && n(x['price']) > 0 && n(x['months']) > 0) SitePack('${x['id']}', n(x['months']), n(x['price']), n(x['list']), n(x['percent'])),
    ]..sort((a, b) => a.months - b.months);
  }
}

/// Ready-reply packs for the free personal tier (on sale once the admin panel prices them).
class ReplyPack {
  const ReplyPack(this.replies, this.price, {this.listPrice = 0});
  final int replies;
  final int price;
  final int listPrice;

  static List<ReplyPack> all = const [];
}

class Subscription {
  Subscription({required this.planId, required this.startedAt, required this.endsAt, this.aiUsed = 0, required this.aiMonthStart, this.aiExtra = 0, this.perMonth,
      this.free = false, this.repliesPerMonth = 0, this.repliesUsed = 0, this.repliesExtra = 0});

  String planId;
  DateTime startedAt;
  DateTime endsAt;
  int aiUsed; // used in the current month
  DateTime aiMonthStart;
  int aiExtra; // remaining add-on messages
  /// Monthly AI messages as the server counts them (null = from the plan).
  int? perMonth;

  /// The free personal tier: never ends; its AI messages and ready replies are monthly.
  bool free;
  /// Ready replies a month (0 = no limit — every business package).
  int repliesPerMonth;
  int repliesUsed;
  int repliesExtra;

  Plan get plan => Plan.byId(planId);
  int get aiPerMonth => perMonth ?? (free ? 80 : plan.aiPerMonth);
  bool get active => free || DateTime.now().isBefore(endsAt);
  int get daysLeft => endsAt.difference(DateTime.now()).inDays.clamp(0, 9999).toInt();
  int get aiLeftMonthly => (aiPerMonth - aiUsed).clamp(0, 999999).toInt();
  int get aiLeft => active ? aiLeftMonthly + aiExtra : 0;
  bool get repliesLimited => free && repliesPerMonth > 0;
  int get repliesLeft => !repliesLimited ? 999999 : (repliesPerMonth - repliesUsed).clamp(0, 999999).toInt() + repliesExtra;

  Map<String, dynamic> toJson() => {
        'planId': planId,
        'startedAt': startedAt.toIso8601String(),
        'endsAt': endsAt.toIso8601String(),
        'aiUsed': aiUsed,
        'aiMonthStart': aiMonthStart.toIso8601String(),
        'aiExtra': aiExtra,
        if (perMonth != null) 'aiPerMonth': perMonth,
        if (free) 'free': true,
        'repliesPerMonth': repliesPerMonth,
        'repliesUsed': repliesUsed,
        'repliesExtra': repliesExtra,
      };

  factory Subscription.fromJson(Map<String, dynamic> j) => Subscription(
        planId: j['planId'] as String,
        startedAt: DateTime.parse(j['startedAt'] as String),
        endsAt: DateTime.parse(j['endsAt'] as String),
        aiUsed: (j['aiUsed'] as num?)?.toInt() ?? 0,
        aiMonthStart: DateTime.parse(j['aiMonthStart'] as String),
        aiExtra: (j['aiExtra'] as num?)?.toInt() ?? 0,
        perMonth: (j['aiPerMonth'] as num?)?.toInt(),
        free: j['free'] == true,
        repliesPerMonth: (j['repliesPerMonth'] as num?)?.toInt() ?? 0,
        repliesUsed: (j['repliesUsed'] as num?)?.toInt() ?? 0,
        repliesExtra: (j['repliesExtra'] as num?)?.toInt() ?? 0,
      );

  factory Subscription.trial() {
    final now = DateTime.now();
    return Subscription(planId: 'trial', startedAt: now, endsAt: now.add(const Duration(days: 15)), aiMonthStart: now);
  }
}


/// The signed-in Inzo account (phone number). Subscriptions belong to the
/// account, so they follow the owner across Android, iPhone and Windows.
class Account {
  Account({required this.phone, required this.since});

  final String phone; // 09xxxxxxxxx
  final DateTime since;

  /// 0912 345 6789
  String get pretty => phone.length == 11 ? '${phone.substring(0, 4)} ${phone.substring(4, 7)} ${phone.substring(7)}' : phone;

  /// For showing: wrapped in a left-to-right isolate so in Persian text the
  /// groups stay in order (۰۹۰۳ ۳۶۳ ۱۷۱۸, not ۱۷۱۸ ۳۶۳ ۰۹۰۳).
  String shown(String Function(String) digits) => '\u2066${digits(pretty)}\u2069';

  Map<String, dynamic> toJson() => {'phone': phone, 'since': since.toIso8601String()};

  factory Account.fromJson(Map<String, dynamic> j) => Account(phone: j['phone'] as String, since: DateTime.parse(j['since'] as String));
}

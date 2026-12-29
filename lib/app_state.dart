import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'media/name_bias.dart';
import 'ai/sales_agent.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai/privacy.dart';
import 'assistant/chat_ai.dart';
import 'assistant/smart.dart';
import 'ai/lang.dart';
import 'ai/projects.dart';
import 'channels/channel_adapter.dart';
import 'channels/telegram.dart';
import 'channels/bots.dart';
import 'channels/social.dart';
import 'social/card_sync.dart';
import 'social/social_api.dart';
import 'background.dart';
import 'media/text_scan.dart' show latinDigits;
import 'books.dart';
import 'data.dart';
import 'widgets.dart' show jalaliLabel;
import 'home_widget.dart';
import 'media/shenava_stt.dart';
import 'media/tiny_asr.dart';
import 'media/voice_model.dart';
import 'media/voice_print.dart';
import 'home_widgets.dart';
import 'screens/tg_bot_tile.dart';
import 'net_type.dart' as nt;
import 'distribution.dart';
import 'handoff.dart';
import 'receipt_watch.dart';
import 'inzo_chat.dart';
import 'seed.dart';
import 'store/publish.dart';
import 'store/site.dart';
import 'sync/blobs.dart';
import 'sync/sync_engine.dart';
import 'team.dart';
import 'tools.dart';
import 'net/net.dart';
import 'media.dart' show Media;
import 'media/media_guard.dart';
import 'pay_guard.dart';
import 'secrets.dart';
import 'server.dart';

/// The whole app state: data + settings, saved on the phone.
/// Persian or English by the app's language, for code without a BuildContext.
String tl(String fa, String en) => (AppState.current?.isFa ?? true) ? fa : en;

class AppState extends ChangeNotifier {
  AppState() {
    current = this;
  }

  /// The running app's state (for [tl]).
  static AppState? current;

  static const _key = 'inzo_state_v1';

  String lang = 'fa';
  bool get isFa => lang == 'fa';

  List<Customer> customers = [];
  List<Conversation> conversations = [];
  List<Order> orders = [];
  List<QuickReply> quickReplies = [];
  BusinessSettings settings = BusinessSettings();
  int nextOrderNo = 1056;
  List<ChatFolder> folders = [];
  List<WaitEntry> waitlist = [];

  /// «حساب‌وکتاب» (29-12): what the shop wrote of money in, out and owed.
  List<BookEntry> book = [];
  List<AiProject> projects = [];
  /// Chats with the assistant outside any project.
  AiProject generalAi = AiProject(id: 'general', name: 'Inzo');

  void saveAi() => _changed();
  List<String> mediaLibrary = [];
  Subscription subscription = Subscription.trial();

  /// Signed-in account (null = not signed in yet).
  Account? account;

  /// A web payment was opened and we are waiting for the owner to come back.
  String? pendingCheckout;

  /// The number last signed in on this device: another number never sees its data.
  String lastPhone = '';

  /// Looking around with the sample shop before signing up (nothing real, nothing sent).
  bool get isDemo => account?.phone == 'demo';

  void enterDemo() {
    _seed(demo: true);
    settings
      ..modeChosen = true
      ..setupHidden = true;
    account = Account(phone: 'demo', since: DateTime.now());
    _changed();
    repaint.value++;
  }

  /// Out of the sample shop: back to the sign-in screen with nothing left behind.
  void exitDemo() {
    _clearLocal();
    lastPhone = '';
    _changed();
  }

  void signIn(String phone, {Map<String, dynamic>? user}) {
    if (isDemo) _clearLocal();
    if (lastPhone.isNotEmpty && lastPhone != phone) {
      // another number on this device: nothing of the last one stays (its Telegram neither)
      if (settings.tgConnected) unawaited(disconnectTelegram().catchError((_) {}));
      _clearLocal();
    }
    lastPhone = phone;
    account = Account(phone: phone, since: account?.since ?? DateTime.now());
    // App Review test account: show the sample shop so the reviewer can see
    // what Inzo does without a Telegram account. Nobody else ever sees it.
    if (isReviewAccount && Backend.reviewDemo) {
      _seed(demo: true);
      account = Account(phone: phone, since: DateTime.now());
    }
    // the server's account and subscription win over anything on the phone
    if (user != null && user.isNotEmpty) _applyUser(user);
    // personal / business picked before the number (welcome screens): a brand-new account
    // takes it; an account that already had one keeps its own
    if (user != null && settings.modePickedAt > 0) {
      final since = DateTime.tryParse('${user['since']}');
      final fresh = since == null || DateTime.now().difference(since.toLocal()).inMinutes.abs() < 10;
      if (fresh) {
        unawaited(sendMode());
      } else if (user['mode'] is String) {
        settings
          ..personal = user['mode'] == 'personal'
          ..modeChosen = true;
      }
      settings.modePickedAt = 0;
    }
    _changed();
    // the shop's products, orders, customers and settings from the account's other devices,
    // and the Instagram / WhatsApp already connected to this account — now, not after a restart
    Handoff.I.start(this);
    if (!isReviewAccount) {
      unawaited(SyncEngine.I.start(this));
      unawaited(syncWithServer());
      unawaited(refreshSocial());
    }
  }

  /// Signs out on this device and takes this account's data off it, so whoever signs
  /// in next sees nothing of it. Synced data comes back when this number signs in
  /// again; Telegram is signed out of this device too.
  Future<void> signOut() async {
    await SyncEngine.I.stop(forget: true);
    await Backend.signOut();
    if (settings.tgConnected || TelegramService.I.ready) {
      try {
        await disconnectTelegram().timeout(const Duration(seconds: 10));
      } catch (_) {}
    }
    _clearLocal();
    lastPhone = '';
    _changed();
  }

  /// The server ended this session (e.g. signed out from another device): sign in again.
  /// The data stays for the same number; another number gets a clean device.
  void sessionLost() {
    unawaited(SyncEngine.I.stop());
    hub.unplug(Channel.ig);
    hub.unplug(Channel.wa);
    account = null;
    team = null;
    invites = [];
    social = null;
    _changed();
  }

  /// This device's own preferences, kept when an account's data is taken off it.
  static const _deviceKeys = [
    'onboarded', 'langChosen', 'themeMode', 'textScale', 'powerSaving', 'notifSound', 'hidePreviews', 'localNotifs', 'keepAlive',
    'autoPhotos', 'autoVoice', 'autoVideo', 'autoFiles', 'autoMusic', 'autoOnMobile', 'autoMaxMb', 'keepMediaDays', 'maxCacheGb',
    'printerUrl', 'printerName', 'chatSwipe', 'demoPurged',
  ];

  /// Everything of the signed-in account off this device (memory and saved file).
  void _clearLocal() {
    Handoff.I.stop();
    unawaited(InzoNet.I.clear());
    for (final ch in Channel.values) {
      if (ch != Channel.tg) hub.unplug(ch);
    }
    final keep = settings.toJson();
    _seed();
    final s = settings.toJson();
    for (final k in _deviceKeys) {
      if (keep.containsKey(k)) s[k] = keep[k];
    }
    settings = BusinessSettings.fromJson(s);
    account = null;
    team = null;
    invites = [];
    shopKey = '';
    teamNotes = {};
    convMeta = {};
    site = null;
    looseProducts = [];
    stockMoves = [];
    receiptPrints = {};
    radarSnooze = {};
    pendingCheckout = null;
    projects = [];
    generalAi = AiProject(id: 'general', name: 'Inzo');
    aiDrafts.clear();
    followNotes = {};
    social = null;
    appsOff = {};
    // Instagram / WhatsApp lists cached for this account
    final p = _prefs;
    if (p != null) {
      for (final k in p.getKeys().where((k) => k.startsWith('social_')).toList()) {
        unawaited(p.remove(k));
      }
    }
    repaint.value++;
  }

  /// Signed in with the App Review test number.
  bool get isReviewAccount => account?.phone == Backend.reviewPhone;

  /// Applies a confirmed purchase: a package extends the subscription, an AI pack adds messages.
  void applyPurchase(PayItem item) {
    final now = DateTime.now();
    if (item.isPlan) {
      final s = subscription;
      final from = s.planId != 'trial' && s.active ? s.endsAt : now;
      final end = DateTime(from.year, from.month + item.months, from.day, from.hour, from.minute);
      subscription = Subscription(planId: item.id, startedAt: now, endsAt: end, aiMonthStart: now, aiExtra: s.active ? s.aiExtra : 0);
    } else {
      subscription.aiExtra += item.aiMessages;
    }
    pendingCheckout = null;
    _changed();
  }

  // ───────────── server (api.inzochat.ir) ─────────────

  /// What the server says about this app: notice text, minimum version.
  String serverNotice = '';
  /// info | warn | down (panel › انتشار): how the bar over the chat list looks.
  String noticeLevel = 'info';
  /// Ask the satisfaction question once every this many days (0 = never).
  int npsDays = 90;
  String minVersion = '';
  bool get mustUpdate => Backend.live && minVersion.isNotEmpty && AppInfo.olderThan(minVersion);

  /// Messages sent from the admin panel (newest first).
  final notes = ValueNotifier<List<InboxNote>>([]);

  /// Bumped after every sync with the server (the home screen then shows any notice).
  final serverTick = ValueNotifier<int>(0);

  /// Apps the admin turned off for this account ('tg', 'ig', …): no connect button.
  Set<String> appsOff = {};

  /// Business → personal: when the business's data goes for good (null = nothing pending),
  /// and the paid days waiting for the shop to come back.
  DateTime? bizOffAt;
  DateTime? bizEraseAt;
  int frozenDays = 0;

  /// 26-12: the shop website's time as the server has it: 'trial' | 'active' | 'closed' | 'none',
  /// when it ends, when a closed one is erased, and whether a site was ever built.
  String siteState = 'none';
  DateTime? siteUntil;
  DateTime? siteErase;
  bool siteBuilt = false;

  /// Account + subscription exactly as the server has them.
  void _applyUser(Map<String, dynamic> u) {
    if (u['apps_off'] is List) appsOff = (u['apps_off'] as List).map((e) => '$e').toSet();
    if (u.containsKey('bizOffAt') || u.containsKey('frozenDays')) {
      bizOffAt = u['bizOffAt'] == null ? null : DateTime.tryParse('${u['bizOffAt']}')?.toLocal();
      bizEraseAt = u['bizEraseAt'] == null ? null : DateTime.tryParse('${u['bizEraseAt']}')?.toLocal();
      frozenDays = (u['frozenDays'] as num?)?.toInt() ?? 0;
    }
    // the mode as the account has it (switched on another device)
    final mode = u['mode'];
    if (mode is String && settings.modeChosen && !isDemo) {
      final p = mode == 'personal';
      if (p != settings.personal) {
        settings.personal = p;
        if (p) InzoNet.I.stop();
      }
    }
    // the business was erased after its seven days: this device drops its copy too
    final erased = '${u['bizErasedAt'] ?? ''}';
    if (erased.isNotEmpty && erased != 'null' && erased != settings.bizErasedSeen) {
      if (settings.personal) _purgeBusiness();
      settings.bizErasedSeen = erased;
    }
    // the team (only /me says; the sign-in answer doesn't)
    if (u.containsKey('team')) {
      team = u['team'] is Map ? Team.fromJson(Map<String, dynamic>.from(u['team'] as Map)) : null;
      invites = [for (final x in (u['invites'] as List? ?? const [])) if (x is Map) TeamInvite.fromJson(Map<String, dynamic>.from(x))];
      final key = team != null && team!.isMember ? team!.ownerId : '';
      if (key != shopKey) _switchShop(key);
    }
    final phone = u['phone'] as String?;
    if (phone != null && phone.startsWith('0')) {
      account = Account(phone: phone, since: DateTime.tryParse('${u['since']}')?.toLocal() ?? account?.since ?? DateTime.now());
    }
    if (u['site'] is Map) {
      final x = u['site'] as Map;
      DateTime? at(Object? v) => v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
      siteState = '${x['state'] ?? 'none'}';
      siteUntil = at(x['until']);
      siteErase = at(x['erase']);
      siteBuilt = x['built'] == true;
    }
    if (u['subscription'] is Map) {
      try {
        subscription = Subscription.fromJson(Map<String, dynamic>.from(u['subscription'] as Map));
      } catch (_) {}
    }
  }

  void applyServerUser(Map<String, dynamic> u) {
    _applyUser(u);
    _changed();
  }

  bool _syncing = false;

  /// On start and when the app comes back: prices, switches, account, messages.
  Future<void> syncWithServer() async {
    if (Backend.mock || _syncing) return;
    _syncing = true;
    try {
      final cfg = await Server.config();
      unawaited(Tools.load());
      if (cfg != null) {
        if (cfg['plans'] is List) AiPack.applyCatalog(cfg['plans'] as List);
        SitePack.apply(cfg['packs']);
        Backend.reviewDemo = cfg['review_demo'] != false;
        final sh = cfg['shenava_url'];
        ShenavaStt.base = sh is String && sh.startsWith('https://') ? (sh.endsWith('/') ? sh : '$sh/') : null;
        serverNotice = (cfg['notice'] ?? '').toString().trim();
        noticeLevel = (cfg['notice_level'] ?? 'info').toString();
        npsDays = (cfg['nps_days'] as num?)?.toInt() ?? 90;
        ShenavaStt.serverVersion = (cfg['shenava_ver'] as num?)?.toInt() ?? 1;
        ShenavaStt.fixes = [
          for (final x in (cfg['stt_fixes'] as List? ?? const []))
            if (x is Map && '${x['h'] ?? ''}'.isNotEmpty) ('${x['h']}', '${x['f'] ?? ''}'),
        ];
        PhoneVoice.configure(cfg['asst_voice']);
        await TinyAsr.configure(cfg['tiny_asr']);
        minVersion = (cfg['min_version'] ?? '').toString().trim();
        notifyListeners();
      }
      unawaited(_sttAuto());
      // Signed in on an older (offline) build: there is no server session yet, sign in again.
      if (account != null && !Server.hasSession && !isDemo) {
        account = null;
        _changed();
      }
      if (!Server.hasSession) return;
      try {
        final j = await Server.call('GET', '/me');
        if (account == null || !Server.hasSession) return;
        if (j['user'] is Map) applyServerUser(Map<String, dynamic>.from(j['user'] as Map));
      } on ApiError catch (e) {
        if (e.unauthorized || e.status == 403) {
          await Server.setToken(null);
          final wasReview = isReviewAccount;
          if (wasReview) {
            account = null;
            _clearDemo();
          } else {
            sessionLost();
          }
          _changed();
          return;
        }
      }
      await refreshNotes();
      unawaited(checkHeld());
      unawaited(StorePublisher.pullOrders(this));
      await _sendUsage();
    } finally {
      _syncing = false;
      serverTick.value++;
    }
  }

  /// Takes the account (plan, days, packs) from the server again.
  Future<void> refreshAccount() async {
    if (!Server.hasSession || account == null) return;
    try {
      final j = await Server.call('GET', '/me');
      if (j['user'] is Map) applyServerUser(Map<String, dynamic>.from(j['user'] as Map));
    } catch (_) {}
  }

  Future<void> refreshNotes() async {
    if (!Server.hasSession) return;
    // the INZO chat in the All tab (the panel's messages and stories)
    unawaited(Inzo.I.refresh());
    try {
      final j = await Server.call('GET', '/messages');
      notes.value = [for (final x in (j['list'] as List? ?? const [])) if (x is Map) InboxNote.fromJson(Map<String, dynamic>.from(x))];
    } catch (_) {}
  }

  void markNoteSeen(InboxNote n) {
    if (n.seen) return;
    n.seen = true;
    notes.value = [...notes.value];
    unawaited(Server.call('POST', '/messages/${n.id}/seen').then((_) {}, onError: (_) {}));
  }

  int _usageRetries = 0;

  /// Today's live message counts (kept on the phone): chats only load their last
  /// message at start, so counting from loaded messages alone undercounts.
  void _countToday(String key) {
    final p = _prefs;
    if (p == null) return;
    final now = DateTime.now();
    final day = '${now.year}-${now.month}-${now.day}';
    if (p.getString('inzo_cnt_day') != day) {
      p.setString('inzo_cnt_day', day);
      p.setInt('inzo_cnt_in', 0);
      p.setInt('inzo_cnt_out', 0);
    }
    p.setInt('inzo_cnt_$key', (p.getInt('inzo_cnt_$key') ?? 0) + 1);
  }

  int _todayCount(String key) {
    final p = _prefs;
    final now = DateTime.now();
    if (p == null || p.getString('inzo_cnt_day') != '${now.year}-${now.month}-${now.day}') return 0;
    return p.getInt('inzo_cnt_$key') ?? 0;
  }

  /// Counts only (never message text), at most every 3 hours.
  Future<void> _sendUsage() async {
    try {
      final last = _prefs?.getInt('inzo_usage_at') ?? 0;
      if (DateTime.now().millisecondsSinceEpoch - last < 3 * 3600 * 1000) return;
      // Right after the app opens Telegram's chats haven't arrived yet — sending now
      // would report zeros. Wait until they're in (checks again a little later).
      if (settings.tgConnected) {
        final tg = hub.adapterFor(Channel.tg);
        final notYet = (tg is TelegramAdapter && tg.syncing) || !conversations.any((c) => c.id.startsWith('tg:'));
        if (notYet) {
          if (_usageRetries++ < 12) Timer(const Duration(seconds: 40), () => unawaited(_sendUsage()));
          return;
        }
      }
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day);
      var msgsIn = 0, msgsOut = 0, bot = 0;
      for (final c in conversations) {
        for (var i = c.messages.length - 1; i >= 0; i--) {
          final m = c.messages[i];
          if (m.at.isBefore(start)) break;
          switch (m.sender) {
            case Sender.customer:
              msgsIn++;
            case Sender.me:
              msgsOut++;
            case Sender.bot:
              bot++;
            case Sender.system:
              break;
          }
        }
      }
      final channels = <String>[
        if (settings.tgConnected) 'telegram',
        if ((settings.botTokens[Channel.bl.id] ?? '').isNotEmpty) 'bale',
        if ((settings.botTokens[Channel.rb.id] ?? '').isNotEmpty) 'rubika',
        if (site != null) 'site',
      ];
      if (_todayCount('in') > msgsIn) msgsIn = _todayCount('in');
      if (_todayCount('out') > msgsOut) msgsOut = _todayCount('out');
      await Server.call('POST', '/usage', body: {
        'channels': channels,
        'msgs_in': msgsIn,
        'msgs_out': msgsOut,
        'auto_replies': bot,
        'ai_replies': bot,
        'chats': conversations.where((c) => !c.archived).length,
        'orders': orders.length,
        'products': products.length,
        'mode': settings.personal ? 'personal' : 'business',
      });
      await _prefs?.setInt('inzo_usage_at', DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }

  /// Switches personal ⇄ business through the server (which freezes / gives back the paid
  /// days and schedules the business's erase). Answers an error to show, or null.
  Future<String?> switchMode(bool personal) async {
    if (isDemo) return 'توی نمونه فقط نمایشه؛ برای استفاده‌ی واقعی وارد شو';
    if (!Backend.mock && Server.hasSession) {
      try {
        final j = await Server.call('POST', '/me/mode', body: {'mode': personal ? 'personal' : 'business'});
        if (j['user'] is Map) _applyUser(Map<String, dynamic>.from(j['user'] as Map));
      } on ApiError catch (e) {
        return e.message;
      }
    }
    settings
      ..personal = personal
      ..modeChosen = true;
    if (personal) {
      InzoNet.I.stop();
    } else {
      settings.setupHidden = false;
    }
    _changed();
    unawaited(refreshSocial());
    return null;
  }

  /// The business's own data off this device (after its seven days as personal).
  void _purgeBusiness() {
    orders = [];
    site = null;
    looseProducts = [];
    stockMoves = [];
    receiptPrints = {};
    waitlist = [];
    book = [];
    teamNotes = {};
    followNotes = {};
    radarSnooze = {};
    for (final c in customers) {
      c.note = '';
      c.address = '';
      c.postal = '';
    }
    settings
      ..cardNumber = ''
      ..shipMethods = []
      ..shipTime = ''
      ..shipCost = ''
      ..returns = ''
      ..sizing = ''
      ..setupDone = settings.setupDone.where((x) => x == 'mode').toList();
    unawaited(InzoNet.I.clear());
  }

  /// Personal ⇄ business on the server now (the free personal tier and its allowances).
  Future<void> sendMode() async {
    if (Backend.mock || !Server.hasSession) return;
    try {
      final j = await Server.call('POST', '/me/mode', body: {'mode': settings.personal ? 'personal' : 'business'});
      final u = j['user'];
      if (u is Map && u['subscription'] is Map) {
        subscription = Subscription.fromJson(Map<String, dynamic>.from(u['subscription'] as Map));
        _changed();
      }
    } catch (_) {}
  }

  /// Tells the server an AI message was used (it keeps the real count).
  void _reportAi(String feature) {
    if (Backend.mock || !Server.hasSession) return;
    unawaited(Server.call('POST', '/ai/use', body: {'n': 1, 'feature': feature}).then((_) {}, onError: (Object e) {
      // out of messages on the server: take the server's numbers
      if (e is ApiError && e.status == 402) unawaited(syncWithServer());
    }));
  }

  /// Deletes the account: signs out of Telegram, removes every saved byte and
  /// starts the app from the beginning.
  Future<void> deleteAccountAndData() async {
    if (settings.tgConnected) {
      try {
        await disconnectTelegram();
      } catch (_) {}
    }
    _saveTimer?.cancel();
    await SyncEngine.I.stop(forget: true);
    try {
      await _prefs?.clear();
      await Secrets.forgetAccount();
    } catch (_) {}
    _seed();
    convMeta = {};
    team = null;
    invites = [];
    shopKey = '';
    teamNotes = {};
    account = null;
    site = null;
    looseProducts = [];
    stockMoves = [];
    receiptPrints = {};
    radarSnooze = {};
    pendingCheckout = null;
    projects = [];
    generalAi = AiProject(id: 'general', name: 'Inzo');
    notifyListeners();
  }

  /// The online store built with Inzo (null = not created / connected yet).
  StoreSite? site;

  /// Products and their stock while there's no online store; with one, they live in it.
  List<SiteProduct> looseProducts = [];

  /// Every product with its stock (the store's, or the loose ones).
  List<SiteProduct> get products => site?.products ?? looseProducts;

  SiteProduct? productById(String id) {
    if (id.isEmpty) return null;
    for (final p in products) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Sales radar items put off with «later» (key → until, ms).
  Map<String, int> radarSnooze = {};

  /// Hidden until tomorrow morning (9:00).
  void snoozeRadar(String key) {
    final now = DateTime.now();
    radarSnooze.removeWhere((_, v) => v < now.millisecondsSinceEpoch);
    radarSnooze[key] = DateTime(now.year, now.month, now.day + 1, 9).millisecondsSinceEpoch;
    _changed();
  }

  void unsnoozeRadar(String key) {
    if (radarSnooze.remove(key) != null) _changed();
  }

  /// The message this chat is waiting on, as a «later» key (null: nothing to answer).
  String? waitKey(Conversation c) {
    for (final m in c.messages.reversed) {
      if (m.sender == Sender.system || m.service) continue;
      if (m.mine) return null;
      if (m.shareOnly) continue;
      return 'n:${c.id}:${m.id}';
    }
    return null;
  }

  // ── payments and invoices wait 5 seconds before they leave (22-12) ──

  /// What's about to go, with «لغو». One at a time: a new one sends the one before it.
  final held = ValueNotifier<HeldSend?>(null);

  /// Shows [texts] in the chat now and sends them in 5 seconds unless cancelled.
  void sendHeld(Conversation c, List<(String fa, String? en)> texts, {required String what, required String whatEn, VoidCallback? sent}) {
    if (isDemo) return;
    flushHeld();
    final before = (c.status, c.unread);
    final en = customerLang(c) == 'en';
    final ms = [
      for (final t in texts) Message(id: Seed.id('m'), sender: Sender.me, kind: MsgKind.text, text: en && t.$2 != null ? t.$2! : t.$1, at: DateTime.now())..status = 0,
    ];
    c.messages.addAll(ms);
    c.status = ConvStatus.done;
    c.unread = 0;
    _hold(HeldSend(
      convId: c.id,
      what: what,
      whatEn: whatEn,
      go: () {
        _iAnswered(c);
        for (var i = 0; i < ms.length; i++) {
          void out() {
            if (!c.messages.contains(ms[i])) return; // deleted meanwhile
            ms[i].status = 2; // _deliver turns it into «sending», or says why it can't go
            _deliver(c, ms[i]);
            _changed();
          }

          // one after the other, so the card number never arrives before its text
          i == 0 ? out() : Timer(Duration(milliseconds: 400 * i), out);
        }
        sent?.call();
      },
      back: () {
        c.messages.removeWhere(ms.contains);
        c.status = before.$1;
        c.unread = before.$2;
        _changed();
      },
    ));
    _changed();
  }

  /// The same 5 seconds for something that isn't text (the invoice's picture or file).
  void holdMedia(Conversation c, void Function() go, {required String what, required String whatEn}) {
    if (isDemo) return;
    flushHeld();
    _hold(HeldSend(convId: c.id, what: what, whatEn: whatEn, go: go, back: () {}));
  }

  void _hold(HeldSend h) {
    held.value = h;
    h.timer = Timer(HeldSend.wait, () {
      if (held.value == h) flushHeld();
    });
  }

  /// Sends what's waiting now (another send, or the app is going to the background).
  void flushHeld() {
    final h = held.value;
    if (h == null) return;
    h.timer?.cancel();
    held.value = null;
    h.go();
  }

  void cancelHeld() {
    final h = held.value;
    if (h == null) return;
    h.timer?.cancel();
    held.value = null;
    h.back();
  }

  /// Stock in / out / corrections, newest last (kept to the last 400).
  List<StockMove> stockMoves = [];

  void saveSite() {
    // a store was just made or connected: the products kept so far move into it
    if (site != null && looseProducts.isNotEmpty) {
      final have = site!.products.map((p) => p.id).toSet();
      site!.products.addAll(looseProducts.where((p) => !have.contains(p.id)));
      looseProducts = [];
    }
    _changed();
  }

  /// The online store is removed; its products and stock stay.
  void removeSite() {
    if (site != null) looseProducts = [...site!.products];
    site = null;
    _changed();
  }

  /// Saves a new or edited product (into the store when there is one).
  void saveProduct(SiteProduct p) {
    final list = products;
    final i = list.indexWhere((x) => x.id == p.id);
    if (i >= 0) {
      list[i] = p;
    } else {
      list.insert(0, p);
    }
    _changed();
  }

  void deleteProduct(SiteProduct p) {
    products.removeWhere((x) => x.id == p.id);
    _changed();
  }

  /// Held for orders still waiting for payment (already out of the stock count).
  int reservedOf(String productId, String color, String size) {
    var n = 0;
    for (final o in orders) {
      if (!o.stockHeld || o.status != OrderStatus.pending) continue;
      for (final i in o.items) {
        if (i.productId == productId && i.color == color && i.size == size) n += i.qty;
      }
    }
    return n;
  }

  int reservedTotal(String productId) {
    var n = 0;
    for (final o in orders) {
      if (!o.stockHeld || o.status != OrderStatus.pending) continue;
      for (final i in o.items) {
        if (i.productId == productId) n += i.qty;
      }
    }
    return n;
  }

  /// Changes one variant's stock by [delta] (never below zero) and logs why.
  void moveStock(SiteProduct p, String color, String size, int delta, String why, {int? orderNo, bool save = true}) {
    if (delta == 0) return;
    final k = SiteProduct.vKey(color, size);
    final before = p.stock[k] ?? 0;
    final after = (before + delta).clamp(0, 999999).toInt();
    p.stock[k] = after;
    stockMoves.add(StockMove(productId: p.id, color: color, size: size, delta: after - before, why: why, orderNo: orderNo, at: DateTime.now()));
    if (stockMoves.length > 400) stockMoves.removeRange(0, stockMoves.length - 400);
    if (save) _changed();
  }

  /// The product editor changed stock numbers by hand: log the differences.
  void logStockEdit(SiteProduct p, Map<String, int> before) {
    for (final k in {...before.keys, ...p.stock.keys}) {
      final d = (p.stock[k] ?? 0) - (before[k] ?? 0);
      if (d == 0) continue;
      final parts = k.split('|');
      stockMoves.add(StockMove(productId: p.id, color: parts.first, size: parts.length > 1 ? parts[1] : '', delta: d, why: d > 0 ? 'in' : 'count', at: DateTime.now()));
    }
  }

  /// Sets one variant's stock to [n] (a count by hand).
  void setStock(SiteProduct p, String color, String size, int n) => moveStock(p, color, size, n - p.stockOf(color, size), 'count');

  void _holdStock(Order o) {
    if (o.stockHeld) return;
    var any = false;
    for (final i in o.items) {
      final p = productById(i.productId);
      if (p == null) continue;
      moveStock(p, i.color, i.size, -i.qty, 'order', orderNo: o.number, save: false);
      any = true;
    }
    o.stockHeld = any;
  }

  /// L10 (24-12): an order nobody has paid yet, with other items (another size, one more piece):
  /// what it held goes back, the new items are held. Its number stays.
  void changeOrder(Order o, List<OrderItem> items, {required int shipFee, required int discount, required String shipMethod, int dueNow = 0}) {
    if (o.status != OrderStatus.pending) return;
    _releaseStock(o);
    o.items
      ..clear()
      ..addAll(items);
    o.shipFee = shipFee;
    o.discount = discount;
    o.shipMethod = shipMethod;
    o.dueNow = dueNow;
    _holdStock(o);
    _changed();
  }

  void _releaseStock(Order o) {
    if (!o.stockHeld) return;
    for (final (n, i) in o.items.indexed) {
      final p = productById(i.productId);
      if (p == null) continue;
      // what came back before is in stock already (or was broken)
      moveStock(p, i.color, i.size, i.qty - o.returnedQty(n), 'cancel', orderNo: o.number, save: false);
    }
    o.stockHeld = false;
  }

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
        // Older test builds could leave the placeholder number signed in
        // (0912 345 6789). That isn't a real account: start signed out.
        if (account != null && const {'09123456789', '09121234567'}.contains(account!.phone)) {
          account = null;
          _changed();
        }
        // Older versions started everyone with sample chats: remove them once.
        if (!settings.demoPurged && !isReviewAccount) {
          _clearDemo();
          _changed();
        }
      } else {
        _seed();
      }
    } catch (_) {
      _seed();
    }
    await _fixFilePaths();
    hub.start();
    if (settings.tgConnected) startTelegram();
    for (final ch in [Channel.bl, Channel.rb]) {
      if ((settings.botTokens[ch.id] ?? '').isNotEmpty) startBot(ch);
    }
    // messages work in both modes
    if (settings.igLinked) startSocial(Channel.ig);
    if (settings.waLinked) startSocial(Channel.wa);
    _loadHeld();
    unawaited(refreshSocial());
    // item 25: voice typing writes the shop's own names their way (customers, chats, products, the shop)
    NameBias.source = () sync* {
      yield settings.personal ? settings.myName : settings.storeName;
      for (final c in customers) {
        yield c.name;
      }
      for (final p in settings.personal ? const <SiteProduct>[] : products) {
        yield p.name;
      }
    };
    NameBias.refresh();
    // the smart seller: unpaid orders past their time, the morning «receipts to confirm»
    _salesTimer?.cancel();
    _salesTimer = Timer.periodic(const Duration(minutes: 10), (_) => SalesAgent.tick(this));
    Timer(const Duration(seconds: 20), () => SalesAgent.tick(this));
    Timer(const Duration(seconds: 3), () => SalesAgent.live(this));
    // C39: a yes to AI is kept for the account (a new device doesn't ask again)
    AiPrivacy.onAgree = () {
      if (!settings.aiConsent) updateSettings((x) => x.aiConsent = true);
    };
    AiPrivacy.onReset = () {
      if (settings.aiConsent) updateSettings((x) => x.aiConsent = false);
    };
    // the on-phone voice model: look at the disk now (not after the server answers),
    // and load it so the first voice typing after an install/update is already on the phone
    unawaited(_sttEarly());
    // K2: the home-screen widgets
    unawaited(HomeWidgets.I.start(this));
      unawaited(TgBotTile.refresh()); // W9: for the first-run checklist
  }

  Future<void> _sttEarly() async {
    try {
      await ShenavaStt.I.check();
      await PhoneVoice.I.check();
      await VoicePrint.I.load();
      if (VoicePrint.I.enrolled) unawaited(VoicePrint.I.fetch());
      if (settings.voiceTyping && sttLang == 'fa' && !settings.sttModelOff && ShenavaStt.I.ready) await ShenavaStt.I.warm();
    } catch (_) {}
  }

  /// The last sign on every outgoing text: a team member can't send a card or Sheba that
  /// isn't the shop's (the server checks Instagram and WhatsApp too; Telegram, Bale and Rubika
  /// go straight from this phone). Returns why it was stopped, or null.
  String? cardLock(String text) {
    if (team == null || !team!.isMember) return null;
    // the shop hasn't told Inzo its card yet: nothing to compare with (the server tells the owner to)
    if (settings.cardNumber.trim().isEmpty && settings.sheba.trim().isEmpty) return null;
    final n = PayGuard.foreign(text, card: settings.cardNumber, sheba: settings.sheba) ?? PayGuard.foreign(PayGuard.spoken(text), card: settings.cardNumber, sheba: settings.sheba);
    if (n == null) return null;
    return _foreignCard(n);
  }

  /// Written down for the owner, and why it didn't go for the member.
  String _foreignCard(String n) {
    unawaited(Server.call('POST', '/team/audit', body: {'action': 'foreign_card', 'detail': PayGuard.tail(n, true)}).then((_) {}, onError: (_) {}));
    return isFa
        ? 'فرستاده نشد: ${PayGuard.tail(n, true)} مال فروشگاه نیست. به صاحب فروشگاه خبر داده شد.'
        : 'Not sent: ${PayGuard.tail(n, false)} isn’t the shop’s. The owner has been told.';
  }

  /// 26-12: a card number in pieces: this text with what you sent in this chat in the last hour.
  String? _cardInPieces(Conversation c, Message m) {
    if (team == null || !team!.isMember || m.kind != MsgKind.text) return null;
    if (settings.cardNumber.trim().isEmpty && settings.sheba.trim().isEmpty) return null;
    final since = DateTime.now().subtract(const Duration(hours: 1));
    final before = c.messages.where((x) => x != m && x.sender == Sender.me && x.status != -1 && x.kind == MsgKind.text && x.at.isAfter(since)).toList();
    final texts = [for (final x in before.length > 24 ? before.sublist(before.length - 24) : before) PayGuard.spoken(x.text), PayGuard.spoken(m.text)];
    if (!RegExp(r'\d').hasMatch(texts.last)) return null;
    final n = PayGuard.foreignInPieces(texts, card: settings.cardNumber, sheba: settings.sheba);
    return n == null ? null : _foreignCard(n);
  }

  /// Photos, voices and videos of this member that were looked into and may go.
  final _mediaOk = <String>{};

  /// Waiting for the owner's yes: message id → chat id (kept on the phone).
  Map<String, String> heldMedia = {};
  Timer? _heldTimer;

  bool _mustLook(Message m) =>
      team != null && team!.isMember && m.mine && !_mediaOk.contains(m.id) && (settings.cardNumber.trim().isNotEmpty || settings.sheba.trim().isNotEmpty) && MediaGuard.kindOf(m) != null;

  /// Looks into a member's photo / voice / video. True: it may go now. Otherwise the message says why.
  Future<bool> _mayGo(Conversation c, Message m) async {
    if (!_mustLook(m)) return true;
    if (heldMedia.containsKey(m.id)) return false;
    m.status = 0;
    m.error = null;
    liveTick();
    final kind = MediaGuard.kindOf(m)!;
    final r = await MediaGuard.look(m, card: settings.cardNumber, sheba: settings.sheba, ai: !settings.aiOff, fa: isFa);
    final who = customer(c.customerId).show(true);
    void tell(String path, Map<String, dynamic> body) => unawaited(Server.call('POST', path, body: body).then((_) {}, onError: (_) {}));
    switch (r.verdict) {
      case MediaVerdict.ok:
        _mediaOk.add(m.id);
        return true;
      case MediaVerdict.unread:
        _mediaOk.add(m.id);
        tell('/team/unread', {'kind': kind, 'customer': who});
        return true;
      case MediaVerdict.foreign:
        m.status = -1;
        m.error = _foreignCard(r.number);
        liveTick();
        return false;
      case MediaVerdict.like:
        m.status = -1;
        try {
          await Server.call('POST', '/team/hold', body: {'mid': m.id, 'kind': kind, 'customer': who, 'seen': r.seen, if (r.pic != null) 'pic': base64Encode(r.pic!)}, wait: const Duration(seconds: 40));
          heldMedia[m.id] = c.id;
          _keepHeld();
          m.error = isFa ? 'انگار شماره کارت توشه؛ منتظر تأیید صاحب فروشگاهه. اگه تأیید کنه، خودش فرستاده می‌شه.' : 'It looks like there’s a card number in it; waiting for the owner. It goes by itself once they say yes.';
          _watchHeld();
        } catch (_) {
          m.error = isFa ? 'انگار شماره کارت توشه و باید صاحب فروشگاه تأییدش کنه، ولی به اینترنت وصل نشد؛ دوباره بفرست.' : 'It looks like there’s a card number in it and the owner has to approve it, but there was no connection. Try again.';
        }
        liveTick();
        return false;
    }
  }

  void _keepHeld() {
    final p = _prefs;
    if (p != null) unawaited(p.setString('team_held', jsonEncode(heldMedia)));
  }

  void _loadHeld() {
    try {
      final j = jsonDecode(_prefs?.getString('team_held') ?? '{}');
      if (j is Map) heldMedia = j.map((k, v) => MapEntry('$k', '$v'));
    } catch (_) {}
    if (heldMedia.isNotEmpty) _watchHeld();
  }

  void _watchHeld() {
    _heldTimer ??= Timer.periodic(const Duration(seconds: 40), (_) => unawaited(checkHeld()));
  }

  /// Did the owner answer? A yes sends it, a no says so.
  Future<void> checkHeld() async {
    if (heldMedia.isEmpty || team == null || !team!.isMember) {
      _heldTimer?.cancel();
      _heldTimer = null;
      return;
    }
    List<Map<String, dynamic>> l;
    try {
      l = await TeamApi.holds();
    } catch (_) {
      return;
    }
    heldAnswers({for (final x in l) '${x['mid']}': '${x['state']}'});
  }

  void heldAnswers(Map<String, String> state) {
    for (final e in heldMedia.entries.toList()) {
      final st = state[e.key];
      if (st == 'wait') continue;
      heldMedia.remove(e.key);
      final c = conversations.where((x) => x.id == e.value).firstOrNull;
      final m = c?.messages.where((x) => x.id == e.key).firstOrNull;
      if (c == null || m == null) continue; // deleted meanwhile
      if (st == 'yes') {
        _mediaOk.add(m.id);
        m.error = null;
        m.status = 2;
        _deliver(c, m);
      } else {
        m.error = st == 'no'
            ? (isFa ? 'صاحب فروشگاه اجازه‌ی فرستادنش رو نداد.' : 'The owner didn’t let it go.')
            : (isFa ? 'صاحب فروشگاه توی سه روز جواب نداد؛ اگه لازمه دوباره بفرست.' : 'No answer from the owner in three days; send it again if needed.');
      }
    }
    _keepHeld();
    _changed();
  }

  void _deliver(Conversation c, Message m) {
    // T8 (24-12): the team sees which of you wrote it (never the customer)
    if (hasTeam && m.sender == Sender.me) m.by ??= myId;
    final stop = cardLock('${m.text}\n${m.textEn ?? ''}') ?? _cardInPieces(c, m);
    if (stop != null) {
      m.status = -1;
      m.error = stop;
      liveTick();
      return;
    }
    // photos, voices and videos are looked into first
    if (_mustLook(m)) {
      unawaited(_mayGo(c, m).then((ok) {
        if (!ok || !c.messages.contains(m)) return; // held, or taken back meanwhile
        m.status = 2;
        _deliver(c, m);
      }));
      return;
    }
    if (c.id.startsWith('nb:')) {
      // 0.88.1: Inzo no longer reads the phone's notifications; these old chats are kept to read
      m.status = -1;
      m.error = isFa ? 'این چت از اعلان‌های گوشی اومده بود و دیگه از اینجا جواب داده نمی‌شه؛ توی خود اون برنامه جواب بده.' : 'This chat came from phone notifications and can’t be answered here any more; reply in that app.';
      liveTick();
      return;
    }
    _countToday('out');
    // C19 (19-12): a message you send starts as «sending» (clock), then ✓ when it's out,
    // ✓✓ only when the other side has seen it. (New messages used to start as «seen».)
    if (m.mine && m.status == 2) {
      final ad = hub.adapterFor(c.channel);
      if (ad.isLive) {
        m.status = 0;
      } else if (ad is! DemoChannelAdapter) {
        // not connected right now: say so (it used to look «seen» and was never sent)
        m.status = -1;
        m.error = isFa ? 'این پیام‌رسان الان وصل نیست؛ بعد از وصل شدن دوباره بفرست.' : 'This messenger isn’t connected right now; send again once it is.';
        liveTick();
        return;
      }
    }
    hub.adapterFor(c.channel).send(c, m);
  }

  /// True while Inzo is on screen (set by the app lifecycle).
  bool appActive = true;

  // ───────────── Bale / Rubika bots ─────────────

  BotAdapter botFor(Channel ch) {
    final a = hub.adapterFor(ch);
    if (a is BotAdapter) return a;
    return ch == Channel.bl ? BaleAdapter(this) : RubikaAdapter(this);
  }

  /// Plugs the bot adapter in (after a token is saved).
  void startBot(Channel ch) {
    final a = hub.adapterFor(ch);
    if (a is BotAdapter) {
      a.stop();
      a.start();
      return;
    }
    hub.plug(ch == Channel.bl ? BaleAdapter(this) : RubikaAdapter(this));
  }

  void disconnectBot(Channel ch) {
    settings.botTokens.remove(ch.id);
    hub.unplug(ch);
    _changed();
  }

  // ───────────── Instagram / WhatsApp (through Inzo's server) ─────────────

  /// Latest answer from the server (accounts, switches, WhatsApp free replies).
  SocialStatus? social;

  /// The app is connected to this account / device (its tab shows in the chat list).
  bool isConnected(Channel ch) => switch (ch) {
        Channel.tg => settings.tgConnected || hub.adapterFor(ch).isLive,
        Channel.ig => settings.igLinked || socialFor(ch) != null,
        Channel.wa => settings.waLinked || socialFor(ch) != null,
        Channel.bl || Channel.rb => (settings.botTokens[ch.id] ?? '').isNotEmpty || hub.adapterFor(ch).isLive,
        Channel.et => hub.adapterFor(ch).isLive,
      };

  SocialAdapter? socialFor(Channel ch) {
    final a = hub.adapterFor(ch);
    return a is SocialAdapter ? a : null;
  }

  void startSocial(Channel ch) {
    final a = socialFor(ch);
    if (a != null && a.isLive) {
      a.refresh();
      return;
    }
    hub.plug(SocialAdapter(this, instagram: ch == Channel.ig));
  }

  /// Asks the server what's connected and starts / stops the adapters to match.
  Future<SocialStatus?> refreshSocial() async {
    if (Backend.mock || !Server.hasSession) return null;
    try {
      final st = await SocialApi.status();
      if (account == null || !Server.hasSession) return null;
      social = st;
      SocialAdapter.waUsed = st.waUsed;
      SocialAdapter.waCap = st.waCap;
      // messages from Instagram / WhatsApp come with or without a subscription (always free)
      // every app's messages come in both modes (0.50)
      final usable = st.ready;
      final ig = usable && st.igOn && st.ig != null;
      final wa = usable && st.waOn && st.wa != null;
      if (settings.socialAfter == 0 && st.lastEvent > 0) settings.socialAfter = st.lastEvent;
      settings.igLinked = st.ig != null;
      settings.waLinked = st.wa != null;
      settings.igUser = st.ig?.username ?? '';
      settings.waUser = st.wa?.username.isNotEmpty == true ? st.wa!.username : (st.wa?.name ?? '');
      for (final (ch, on) in [(Channel.ig, ig), (Channel.wa, wa)]) {
        if (on) {
          startSocial(ch);
        } else if (socialFor(ch) != null) {
          hub.unplug(ch);
        }
      }
      _changed();
      return st;
    } catch (_) {
      return null;
    }
  }

  /// Pull-to-refresh on a chat list: fetches what that list shows, right now.
  Future<void> pullRefresh(String filter) async {
    final jobs = <Future<void>>[];
    final all = filter == 'all' || filter == 'waiting' || filter == 'mine' || filter == 'free' || filter.startsWith('f:');
    for (final ch in [Channel.ig, Channel.wa]) {
      final a = socialFor(ch);
      if (a != null && a.isLive && (all || filter == ch.id)) jobs.add(a.refreshNow());
    }
    if (all || filter == 'ig' || filter == 'wa') jobs.add(refreshSocial().then((_) {}));
    jobs.add(Future<void>.delayed(const Duration(milliseconds: 650)));
    try {
      await Future.wait(jobs).timeout(const Duration(seconds: 15));
    } catch (_) {}
    _changed();
  }

  Future<void> disconnectSocial(Channel ch) async {
    await SocialApi.disconnect(ch == Channel.ig);
    hub.unplug(ch);
    if (ch == Channel.ig) {
      settings.igLinked = false;
      settings.igUser = '';
    } else {
      settings.waLinked = false;
      settings.waUser = '';
    }
    removeChannel(ch);
    await refreshSocial();
  }

  // ───────────── Telegram (real) ─────────────

  TelegramAdapter? _tg;

  /// Starts TDLib and plugs the real Telegram adapter in.
  void startTelegram() {
    TelegramService.I.start(store: this);
    if (_tg == null) {
      _tg = TelegramAdapter(this);
      hub.plug(_tg!);
    }
  }

  /// Telegram is up with this account. On the owner's phone it's the shop's own: the team's
  /// phones learn which one that is, and let go of it when they leave the shop.
  void telegramIs(int id) {
    if (id == 0) return;
    final own = team == null || team!.isOwner;
    if (settings.tgMeId == id && (!own || settings.shopTg == id)) return;
    settings.tgMeId = id;
    if (own && shopKey.isEmpty && account != null) settings.shopTg = id;
    _changed();
  }

  void telegramConnected() {
    settings.tgConnected = true;
    if (_tg == null) {
      // signed in again after signing out
      _tg = TelegramAdapter(this);
      hub.plug(_tg!);
    }
    _tg?.resync();
    _changed();
  }

  void telegramResync() {
    _tg?.resync();
    _changed();
  }

  /// Signs out of Telegram: its chats leave Inzo right away and the Telegram
  /// screen goes back to asking for a phone number.
  Future<void> disconnectTelegram() async {
    hub.unplug(Channel.tg);
    _tg = null;
    settings.tgConnected = false;
    if (openChatId != null && openChatId!.startsWith('${Channel.tg.id}:')) openChatId = null;
    removeChannel(Channel.tg);
    // anything else Telegram brought in (contacts kept only for Telegram)
    customers.removeWhere((u) => u.id.startsWith('${Channel.tg.id}:') && !conversations.any((c) => c.customerId == u.id));
    await TelegramService.I.logOut();
    _changed();
  }

  /// Desktop (wide window): the chat shown next to the list.
  String? desktopChatId;

  void openOnDesktop(String id) {
    desktopChatId = id;
    notifyListeners();
  }

  void closeDesktopChat() {
    desktopChatId = null;
    notifyListeners();
  }

  /// Keyboard commands on a computer for the chat list: 'search', 'tab+1', 'tab-1',
  /// 'chat+1', 'chat-1' (the second field only makes each one new).
  final deskCommand = ValueNotifier<(String, int)>(('', 0));
  void desk(String cmd) => deskCommand.value = (cmd, deskCommand.value.$2 + 1);

  /// The screen is locked (notifications then say nothing about the message).
  bool locked = false;

  /// A fresh start. Real users begin empty; only the App Review account
  /// ([demo] = true) gets the sample shop.
  void _seed({bool demo = false}) {
    final keep = settings;
    settings = BusinessSettings()..demoPurged = true;
    if (demo) {
      final w = Seed.world();
      customers = w.$1;
      conversations = w.$2;
      orders = w.$3;
      quickReplies = Seed.quickReplies();
      folders = [ChatFolder(id: 'f1', name: 'عمده‌ها', tags: {'wholesale'})];
      settings
        ..demoMode = true
        ..onboarded = keep.onboarded
        ..langChosen = keep.langChosen
        ..cardNumber = '6037997512345678'
        ..cardHolder = 'فروشگاه نمونه';
    } else {
      customers = [];
      conversations = [];
      orders = [];
      quickReplies = Seed.starterReplies();
      folders = [];
    }
    nextOrderNo = 1001;
    waitlist = [];
    book = [];
    mediaLibrary = [];
    subscription = Subscription.trial();
  }

  /// Sample data belongs to the App Review account only: drop it everywhere else.
  /// Sample chats have plain ids (c1, c…); real ones carry their channel (tg:, nb:, bl:, rb:).
  void _clearDemo() {
    final demoConvs = conversations.where((c) => !c.id.contains(':')).toList();
    final demoCust = <String>{
      for (final c in demoConvs) c.customerId,
      ...customers.where((c) => RegExp(r'^u\d+$').hasMatch(c.id)).map((c) => c.id),
    };
    for (final c in conversations) {
      if (c.id.contains(':')) demoCust.remove(c.customerId);
    }
    conversations.removeWhere((c) => !c.id.contains(':'));
    customers.removeWhere((c) => demoCust.contains(c.id));
    orders.removeWhere((o) => demoCust.contains(o.customerId));
    waitlist.removeWhere((w) => demoCust.contains(w.customerId));
    folders.removeWhere((f) => f.id == 'f1');
    if (settings.cardNumber == '6037997512345678') {
      settings.cardNumber = '';
      settings.cardHolder = '';
    }
    quickReplies.removeWhere((q) => q.id == 'q3');
    settings
      ..demoMode = false
      ..showSamples = false
      ..demoPurged = true;
  }

  /// Hidden presentation tool (7 taps on the version): sample shop on / off.
  void resetDemo() {
    _seed(demo: true);
    _changed();
  }

  /// The on-phone Persian voice model (Shenava): fetched by itself (Wi-Fi or mobile data) when
  /// voice typing is on (Settings › Chats shows it; it can be updated or removed there).
  Future<void> _sttAuto() async {
    try {
      final m = ShenavaStt.I;
      await m.check();
      // a new model was published from the panel: fetched again on Wi-Fi, no app update needed
      if (m.ready && await m.outdated() && nt.NetType.wifi && !settings.sttModelOff) {
        unawaited(m.update());
        return;
      }
      // on mobile data too (asked for: ready from the first use, voice messages to text included)
      if (settings.voiceTyping && sttLang == 'fa' && !settings.sttModelOff && m.state.value != SttModelState.ready) {
        unawaited(m.download(wifiOnly: false));
      } else if (m.ready && sttLang == 'fa' && !settings.sttModelOff) {
        // 26-12: whoever has Shenava already gets only the assistant's voice, the same way
        await PhoneVoice.I.check();
        if (PhoneVoice.I.wanted || (PhoneVoice.I.outdated && nt.NetType.wifi)) unawaited(m.voiceOnly(wifiOnly: false));
      }
    } catch (_) {}
  }

  /// The assistant was turned on: the on-phone model too (unless you turned it off).
  Future<void> ensureSttModel() async {
    try {
      final m = ShenavaStt.I;
      await m.check();
      if (sttLang == 'fa' && !settings.sttModelOff && m.state.value != SttModelState.ready && m.state.value != SttModelState.downloading) {
        unawaited(m.download(wifiOnly: false));
      } else if (m.ready && !settings.sttModelOff) {
        await PhoneVoice.I.check();
        if (PhoneVoice.I.wanted) unawaited(m.voiceOnly(wifiOnly: false));
      }
    } catch (_) {}
  }

  void _changed() {
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(Duration(milliseconds: 1200), _save);
    HomeWidgetSync.soon(this);
  }

  /// Bumped on every change; caches below are valid for one version.
  int _ver = 0;

  @override
  void notifyListeners() {
    _ver++;
    super.notifyListeners();
  }

  int _sortedVer = -1;
  List<Conversation> _sorted = [];
  int _statsVer = -1;
  (int, int, int) _stats = (0, 0, 0);
  final _convIdx = <String, Conversation>{};
  final _custIdx = <String, Customer>{};
  int _convIdxLen = -1;
  int _custIdxLen = -1;

  void _save() {
    final p = _prefs;
    if (p == null) return;
    CardSync.look(this);
    p.setString(_key, jsonEncode(_toJson()));
    onSaved?.call();
  }

  /// Called after every save (the sync engine sends what changed to the other devices).
  void Function()? onSaved;

  Map<String, dynamic> _toJson() => {
        'lang': lang,
        'customers': () {
          final buyers = orders.map((o) => o.customerId).toSet();
          return customers.where((c) => c.special == null && _custWorth(c, buyers)).map((e) => e.toJson()).toList();
        }(),
        'conversations': conversations.where((c) => !c.id.startsWith('tg:')).map((e) => e.toJson()).toList(),
        'orders': orders.map((e) => e.toJson()).toList(),
        'quickReplies': quickReplies.map((e) => e.toJson()).toList(),
        'settings': settings.toJson(),
        'nextOrderNo': nextOrderNo,
        'folders': folders.map((e) => e.toJson()).toList(),
        'waitlist': waitlist.map((e) => e.toJson()).toList(),
        if (book.isNotEmpty) 'book': book.map((e) => e.toJson()).toList(),
        'projects': projects.map((e) => e.toJson()).toList(),
        'generalAi': generalAi.toJson(),
        'mediaLibrary': mediaLibrary,
        'subscription': subscription.toJson(),
        if (account != null) 'account': account!.toJson(),
        if (site != null) 'site': site!.toJson(),
        if (looseProducts.isNotEmpty) 'products': looseProducts.map((e) => e.toJson()).toList(),
        if (stockMoves.isNotEmpty) 'stockMoves': stockMoves.map((e) => e.toJson()).toList(),
        if (radarSnooze.isNotEmpty) 'radarSnooze': radarSnooze,
        if (receiptPrints.isNotEmpty) 'receiptPrints': receiptPrints,
        if (convMeta.isNotEmpty) 'convMeta': convMeta,
        if (team != null) 'team': team!.toJson(),
        if (shopKey.isNotEmpty) 'shopKey': shopKey,
        if (lastPhone.isNotEmpty) 'lastPhone': lastPhone,
        if (teamNotes.isNotEmpty) 'teamNotes': {for (final e in teamNotes.entries) e.key: e.value.map((n) => n.toJson()).toList()},
      };

  void _fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> list(String k) =>
        (j[k] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    lang = (j['lang'] as String?) ?? 'fa';
    customers = list('customers').map(Customer.fromJson).toList();
    conversations = list('conversations').map(Conversation.fromJson).toList();
    orders = list('orders').map(Order.fromJson).toList();
    quickReplies = list('quickReplies').map(QuickReply.fromJson).toList();
    settings = BusinessSettings.fromJson(Map<String, dynamic>.from(j['settings'] as Map));
    nextOrderNo = (j['nextOrderNo'] as int?) ?? 1056;
    folders = j['folders'] == null ? [] : list('folders').map(ChatFolder.fromJson).toList();
    waitlist = j['waitlist'] == null ? [] : list('waitlist').map(WaitEntry.fromJson).toList();
    book = j['book'] == null ? [] : list('book').map(BookEntry.fromJson).toList();
    projects = j['projects'] == null ? [] : list('projects').map(AiProject.fromJson).toList();
    if (j['generalAi'] is Map) generalAi = AiProject.fromJson(Map<String, dynamic>.from(j['generalAi'] as Map));
    mediaLibrary = j['mediaLibrary'] == null ? [] : (j['mediaLibrary'] as List).map((e) => e as String).toList();
    subscription = j['subscription'] == null ? Subscription.trial() : Subscription.fromJson(Map<String, dynamic>.from(j['subscription'] as Map));
    try {
      account = j['account'] is Map ? Account.fromJson(Map<String, dynamic>.from(j['account'] as Map)) : null;
    } catch (_) {
      account = null;
    }
    try {
      site = j['site'] is Map ? StoreSite.fromJson(Map<String, dynamic>.from(j['site'] as Map)) : null;
    } catch (_) {
      site = null;
    }
    try {
      looseProducts = j['products'] is List ? list('products').map(SiteProduct.fromJson).toList() : [];
      stockMoves = j['stockMoves'] is List ? list('stockMoves').map(StockMove.fromJson).toList() : [];
      radarSnooze = j['radarSnooze'] is Map ? (j['radarSnooze'] as Map).map((k, v) => MapEntry(k.toString(), (v as num).toInt())) : {};
      receiptPrints = j['receiptPrints'] is Map ? (j['receiptPrints'] as Map).map((k, v) => MapEntry(k.toString(), v.toString())) : {};
      convMeta = j['convMeta'] is Map ? (j['convMeta'] as Map).map((k, v) => MapEntry(k.toString(), Map<String, dynamic>.from(v as Map))) : {};
      team = j['team'] is Map ? Team.fromJson(Map<String, dynamic>.from(j['team'] as Map)) : null;
      shopKey = (j['shopKey'] as String?) ?? '';
      lastPhone = (j['lastPhone'] as String?) ?? (account?.phone ?? '');
      teamNotes = j['teamNotes'] is Map
          ? (j['teamNotes'] as Map).map((k, v) => MapEntry(k.toString(), [for (final x in (v as List)) TeamNote.fromJson(Map<String, dynamic>.from(x as Map))]))
          : {};
    } catch (_) {
      looseProducts = [];
      stockMoves = [];
    }
  }

  // ───────────── sync between the shop's devices (lib/sync/sync_engine.dart) ─────────────

  /// Shop-wide settings that follow the account to every device. The rest (theme, lock,
  /// Telegram, printer, downloads, proxy on/off…) belongs to the device.
  static const syncedSettings = {
    'autopilot', 'hoursOn', 'fromMin', 'toMin', 'awayMsg', 'cardNumber', 'cardHolder', 'storeName', 'myName', 'workLang', 'shopType',
    'shipTime', 'shipCost', 'returns', 'sizing', 'bizAbout', 'autoMode', 'setupSkipped', 'setupDone', 'hiddenMsgs', 'setupHidden', 'aiOff', 'modeChosen', 'radarOn', 'welcomeOn', 'welcomeMsg', 'orderNotify',
    'surveyOn', 'handoffWait', 'waitNotify', 'autoAssign', 'interimOn', 'interimMsg', 'printHeader', 'printThanks', 'printFooter', 'paper', 'printPhone', 'printAddress', 'printQr', 'sheba', 'carrier',
    'trackLinks', 'botTokens', 'templates', 'personal', 'shipMethods', 'freeShipOver', 'proxies', 'shopTg',
    'salesTone', 'salesStyle', 'sellerAnswers', 'sellerAsks', 'asstWords',
  };

  /// A customer worth sharing: anything typed about them, or an order. (Telegram contacts
  /// with only a name come from Telegram itself on each device.)
  bool _custWorth(Customer c, Set<String> buyers) =>
      !c.id.startsWith('tg:') || c.note.isNotEmpty || c.phone.isNotEmpty || c.address.isNotEmpty || c.postal.isNotEmpty || c.tags.isNotEmpty || buyers.contains(c.id);

  /// Everything shared between devices, as 'kind|id' → JSON.
  Map<String, Map<String, dynamic>> syncSnapshot() {
    final m = <String, Map<String, dynamic>>{};
    final sj = settings.toJson();
    m['settings|main'] = {for (final k in syncedSettings) if (sj.containsKey(k)) k: sj[k]};
    // the shop's logo goes like product photos (as blob:<hash>)
    final logo = settings.shopLogo.isEmpty ? '' : (SyncBlobs.isRef(settings.shopLogo) ? settings.shopLogo : (SyncBlobs.refOf(settings.shopLogo) ?? ''));
    if (logo.isNotEmpty) m['settings|main']!['shopLogo'] = logo; // an empty one never clears another device's
    if (site != null) m['site|main'] = site!.toJson()..remove('products');
    for (final p in products) {
      final j = p.toJson();
      // photos go as blob:<hash> (each device keeps its own file); imgv marks this way
      j['images'] = [
        for (final x in p.images)
          if (x.startsWith('http') || SyncBlobs.isRef(x)) x else if (SyncBlobs.refOf(x) case final r?) r,
      ];
      j['imgv'] = 2;
      m['product|${p.id}'] = j;
    }
    for (final o in orders) {
      m['order|${o.id}'] = o.toJson();
    }
    final buyers = orders.map((o) => o.customerId).toSet();
    for (final c in customers) {
      if (c.special != null || !_custWorth(c, buyers)) continue;
      m['customer|${c.id}'] = c.toJson();
    }
    for (final w in waitlist) {
      m['wait|${w.id}'] = w.toJson();
    }
    for (final e in book) {
      final j = e.toJson();
      // its receipt photo goes like product photos
      if (e.photo.isNotEmpty && !SyncBlobs.isRef(e.photo)) {
        final r = SyncBlobs.refOf(e.photo);
        r == null ? j.remove('photo') : j['photo'] = r;
      }
      m['book|${e.id}'] = j;
    }
    for (final q in quickReplies) {
      m['reply|${q.id}'] = q.toJson()..remove('media');
    }
    for (final c in conversations) {
      if (!c.id.contains(':')) continue; // samples and hand-made chats stay on this device
      final x = convMetaOf(c);
      if (x == null) {
        convMeta.remove(c.id);
      } else {
        convMeta[c.id] = x;
      }
    }
    for (final e in convMeta.entries) {
      m['conv|${e.key}'] = e.value;
    }
    for (final l in teamNotes.values) {
      for (final n in l) {
        m['note|${n.id}'] = n.toJson();
      }
    }
    if (stockMoves.isNotEmpty) m['stock|main'] = {'moves': stockMoves.map((e) => e.toJson()).toList()};
    if (receiptPrints.isNotEmpty) m['prints|main'] = {'m': receiptPrints};
    m['meta|main'] = {'nextOrderNo': nextOrderNo};
    return m;
  }

  /// Another device changed (or removed, [j] null) one item: put it here, right away.
  void applySynced(String kind, String id, Map<String, dynamic>? j) {
    switch (kind) {
      case 'settings':
        if (j == null) return;
        final cur = settings.toJson();
        for (final k in syncedSettings) {
          if (j.containsKey(k)) cur[k] = j[k];
        }
        final logo = j['shopLogo'] as String?;
        if (logo != null && logo.isNotEmpty) {
          if (SyncBlobs.isRef(logo)) {
            final sha = SyncBlobs.shaOfRef(logo);
            final here = SyncBlobs.localFor(sha);
            if (here == null) SyncBlobs.wanted.add(sha);
            cur['shopLogo'] = here ?? logo;
          }
        }
        settings = BusinessSettings.fromJson(cur);
        // a bot disconnected on the owner's phone (or no longer this member's to answer) stops here too
        for (final ch in const [Channel.bl, Channel.rb]) {
          if ((settings.botTokens[ch.id] ?? '').isEmpty && hub.adapterFor(ch) is BotAdapter) hub.unplug(ch);
        }
      case 'site':
        if (j == null) {
          if (site != null) removeSite();
          return;
        }
        final keep = products.map((e) => e.toJson()).toList();
        site = StoreSite.fromJson({...j, 'products': keep});
        looseProducts = [];
      case 'product':
        final list = products;
        final i = list.indexWhere((x) => x.id == id);
        if (j == null) {
          if (i >= 0) list.removeAt(i);
          return;
        }
        final p = SiteProduct.fromJson(j);
        final mine = i >= 0 ? list[i].images : const <String>[];
        final theirs = <String>[];
        for (final x in p.images) {
          if (SyncBlobs.isRef(x)) {
            // a photo from another device: its file here, or fetched in a moment
            final sha = SyncBlobs.shaOfRef(x);
            final here = SyncBlobs.localFor(sha);
            if (here == null) SyncBlobs.wanted.add(sha);
            theirs.add(here ?? x);
          } else if (x.startsWith('http') || File(x).existsSync()) {
            theirs.add(x);
          }
        }
        // whose photos win: the device that changed them last. One that never touched
        // them (imgAt 0, or an older version sending its own file paths) never empties ours.
        final mineAt = i >= 0 ? list[i].imgAt : 0;
        final takeTheirs = mine.isEmpty || (j['imgv'] == 2 && p.imgAt > 0 && p.imgAt >= mineAt);
        if (!takeTheirs) p.imgAt = mineAt;
        p.images
          ..clear()
          ..addAll(takeTheirs ? theirs : mine);
        if (i >= 0) {
          list[i] = p;
        } else {
          list.insert(0, p);
        }
      case 'order':
        final i = orders.indexWhere((x) => x.id == id);
        if (j == null) {
          if (i >= 0) orders.removeAt(i);
          return;
        }
        final o = Order.fromJson(j);
        if (i >= 0) {
          orders[i] = o;
        } else {
          orders.add(o);
        }
        if (o.number >= nextOrderNo) nextOrderNo = o.number + 1;
      case 'customer':
        if (j == null) return; // a customer is never removed because another device stopped sharing it
        final c = Customer.fromJson(j);
        final i = customers.indexWhere((x) => x.id == id);
        if (i < 0) {
          customers.add(c);
        } else {
          final e = customers[i];
          // Telegram names come from Telegram on this device
          if (!id.startsWith('tg:')) {
            e.name = c.name;
            e.nameEn = c.nameEn;
          }
          e.note = c.note;
          e.phone = c.phone;
          e.address = c.address;
          e.postal = c.postal;
          e.tags
            ..clear()
            ..addAll(c.tags);
          e.handle ??= c.handle;
        }
      case 'wait':
        final i = waitlist.indexWhere((x) => x.id == id);
        if (j == null) {
          if (i >= 0) waitlist.removeAt(i);
          return;
        }
        final w = WaitEntry.fromJson(j);
        if (i >= 0) {
          waitlist[i] = w;
        } else {
          waitlist.add(w);
        }
      case 'book':
        final i = book.indexWhere((x) => x.id == id);
        if (j == null) {
          if (i >= 0) book.removeAt(i);
          return;
        }
        final e = BookEntry.fromJson(j);
        if (SyncBlobs.isRef(e.photo)) {
          final sha = SyncBlobs.shaOfRef(e.photo);
          final here = SyncBlobs.localFor(sha);
          here == null ? SyncBlobs.wanted.add(sha) : e.photo = here;
        } else if (e.photo.isNotEmpty) {
          e.photo = i >= 0 ? book[i].photo : ''; // another device's own file path means nothing here
        }
        i >= 0 ? book[i] = e : book.add(e);
      case 'reply':
        final i = quickReplies.indexWhere((x) => x.id == id);
        if (j == null) {
          if (i >= 0) quickReplies.removeAt(i);
          return;
        }
        final q = QuickReply.fromJson(j);
        if (i >= 0) {
          q.media.addAll(quickReplies[i].media);
          quickReplies[i] = q;
        } else {
          quickReplies.add(q);
        }
      case 'stock':
        if (j == null) return;
        stockMoves = ((j['moves'] as List?) ?? const []).map((e) => StockMove.fromJson(Map<String, dynamic>.from(e as Map))).toList();
      case 'prints':
        if (j == null) return;
        // never forget a receipt seen on any device
        (j['m'] as Map?)?.forEach((k, v) => receiptPrints[k.toString()] = v.toString());
      case 'conv':
        if (j == null) {
          convMeta.remove(id);
        } else {
          convMeta[id] = j;
        }
        final c = conversation(id);
        if (c != null) _applyConvMeta(c, j);
      case 'note':
        for (final l in teamNotes.values) {
          l.removeWhere((x) => x.id == id);
        }
        if (j != null) {
          final n = TeamNote.fromJson(j);
          (teamNotes[n.conv] ??= []).add(n);
          teamNotes[n.conv]!.sort((a, b) => a.at.compareTo(b.at));
        }
      case 'meta':
        final n = (j?['nextOrderNo'] as num?)?.toInt() ?? 0;
        if (n > nextOrderNo) nextOrderNo = n;
    }
  }

  /// Read / waiting / follow-up / pin state of each chat, shared by every device of the
  /// account. Kept for chats this device hasn't loaded yet and put on them when they appear.
  Map<String, Map<String, dynamic>> convMeta = {};

  /// What's shared about one chat; null when there's nothing to share (read, answered).
  /// Telegram keeps its own unread count, pins and archive in step: only ours goes.
  static Map<String, dynamic>? convMetaOf(Conversation c) {
    final tg = c.id.startsWith('tg:');
    final m = <String, dynamic>{
      if (!tg && c.unread > 0) 'u': c.unread,
      if (c.status != ConvStatus.done) 's': c.status.name,
      if (c.followUp != null) 'f': c.followUp!.millisecondsSinceEpoch,
      if (!tg && c.pinned) 'p': true,
      if (!tg && c.muted) 'm': true,
      if (!tg && c.archived) 'a': true,
      if (c.assignee != null) 'as': c.assignee,
      if (c.personal) 'pc': true,
      if (c.welcomed) 'w': true,
      if (c.followUp != null && AppState.current?.followNotes[c.id] != null) 'fn': AppState.current!.followNotes[c.id],
    };
    // T8 (24-12): who on the team wrote each of the last answers: the time, a mark of the text (not the text), who
    final by = [
      for (final x in c.messages.reversed.take(60))
        if (x.by != null && DateTime.now().difference(x.at).inDays < 7) [x.at.millisecondsSinceEpoch ~/ 1000, _mark(x), x.by],
    ];
    if (by.isNotEmpty) m['bw'] = by.take(15).toList();
    return m.isEmpty ? null : m;
  }

  static int _mark(Message m) {
    var h = 7;
    for (final u in (m.kind == MsgKind.text ? m.text.trim() : m.kind.name).codeUnits) {
      h = (h * 31 + u) & 0x3fffffff;
    }
    return h;
  }

  /// Puts the names from the other devices on this chat's messages (also ones that arrived later).
  void whoSent(Conversation c, [Map<String, dynamic>? j]) {
    final l = ((j ?? convMeta[c.id])?['bw'] as List?) ?? const [];
    for (final x in l) {
      if (x is! List || x.length < 3) continue;
      for (final m in c.messages.reversed.take(80)) {
        if (m.sender == Sender.me && m.by == null && (m.at.millisecondsSinceEpoch ~/ 1000 - (x[0] as num).toInt()).abs() < 240 && _mark(m) == (x[1] as num).toInt()) {
          m.by = '${x[2]}';
          break;
        }
      }
    }
  }

  static void _applyConvMeta(Conversation c, Map<String, dynamic>? j) {
    if (!c.id.startsWith('tg:')) {
      c.unread = ((j?['u'] as num?)?.toInt() ?? 0).clamp(0, 99);
      c.pinned = j?['p'] == true;
      c.muted = j?['m'] == true;
      c.archived = j?['a'] == true;
    }
    c.status = ConvStatus.values.firstWhere((x) => x.name == j?['s'], orElse: () => ConvStatus.done);
    final f = (j?['f'] as num?)?.toInt();
    c.followUp = f == null ? null : DateTime.fromMillisecondsSinceEpoch(f);
    c.assignee = j?['as'] as String?;
    c.personal = j?['pc'] == true;
    // once welcomed, always welcomed (a device that hasn't heard yet can't undo it)
    if (j?['w'] == true) c.welcomed = true;
    final fn = j?['fn'] as String?;
    final cur = AppState.current;
    if (cur != null) {
      cur.whoSent(c, j);
      if (fn != null && fn.isNotEmpty) {
        cur.followNotes[c.id] = fn;
      } else {
        cur.followNotes.remove(c.id);
      }
    }
  }

  /// iPhone moves the app's folder on every install, so a saved full path can point
  /// nowhere: find the same file in today's folder (photos, logo).
  Future<void> _fixFilePaths() async {
    await SyncBlobs.init();
    var any = false;
    String fix(String p) {
      final f = SyncBlobs.relocate(p);
      if (f != p) any = true;
      return f;
    }

    for (final pr in products) {
      for (var i = 0; i < pr.images.length; i++) {
        pr.images[i] = fix(pr.images[i]);
      }
    }
    if (settings.shopLogo.isNotEmpty) settings.shopLogo = fix(settings.shopLogo);
    for (final e in book) {
      if (e.photo.isNotEmpty && !SyncBlobs.isRef(e.photo)) e.photo = fix(e.photo);
    }
    if (any) _changed();
  }

  /// A photo from another device has arrived: put the file in place of its placeholder.
  void blobArrived(String sha, String path) {
    var any = false;
    if (settings.shopLogo == 'blob:$sha') {
      settings.shopLogo = path;
      any = true;
    }
    for (final p in products) {
      for (var i = 0; i < p.images.length; i++) {
        if (p.images[i] == 'blob:$sha') {
          p.images[i] = path;
          any = true;
        }
      }
    }
    for (final e in book) {
      if (e.photo == 'blob:$sha') {
        e.photo = path;
        any = true;
      }
    }
    if (any) syncApplied();
  }

  /// After a batch from other devices: show it everywhere right away and keep it on this device.
  void syncApplied() {
    _fixOrderNumbers();
    _changed();
    repaint.value++;
  }

  /// Two devices made an order with the same number while apart: the earlier one keeps it,
  /// the later ones get the next free numbers. Every device works it out the same way
  /// (by time, then id), so they all end up with the same numbers.
  void _fixOrderNumbers() {
    final seen = <int, Order>{};
    final again = <Order>[];
    final sorted = [...orders]..sort((a, b) {
        final t = a.createdAt.compareTo(b.createdAt);
        return t != 0 ? t : a.id.compareTo(b.id);
      });
    for (final o in sorted) {
      if (seen.containsKey(o.number)) {
        again.add(o);
      } else {
        seen[o.number] = o;
      }
    }
    var top = orders.fold<int>(0, (m, o) => o.number > m ? o.number : m);
    for (final o in again) {
      o.number = ++top;
    }
    if (top >= nextOrderNo) nextOrderNo = top + 1;
  }

  // ───────────── team ─────────────

  /// The shop's team (null = just the owner, or not signed in).
  Team? team;

  /// Shops that invited this number.
  List<TeamInvite> invites = [];

  /// Whose shop this device works on: '' its own, else the owner's id (a team member).
  String shopKey = '';

  /// Whether this person may do [p] (always, without a team).
  bool can(String p) => team == null || team!.can(p);

  /// This person on the team ('o' before there's a team).
  String get myId => team?.me ?? 'o';

  /// There's more than one person on this shop.
  /// A team at work (paused while the shop is personal).
  bool get hasTeam => team != null && !settings.personal && (team!.isMember || team!.hasPeople);

  void setTeam(Team? t) {
    team = t;
    _changed();
  }

  /// Joined someone's shop, or left it: this device's shop data is replaced by that
  /// shop's (its own copy on the server, if synced, stays there for when it comes back).
  void _switchShop(String key) {
    // off someone's team: the shop's own Telegram doesn't stay on this phone
    final shopTg = settings.shopTg;
    final tgMe = (TelegramService.I.me?['id'] as num?)?.toInt() ?? 0;
    if (shopKey.isNotEmpty && shopTg != 0 && (tgMe == shopTg || settings.tgMeId == shopTg)) unawaited(disconnectTelegram().catchError((_) {}));
    shopKey = key;
    resetShopData();
    hub.unplug(Channel.ig);
    hub.unplug(Channel.wa);
    hub.unplug(Channel.bl);
    hub.unplug(Channel.rb);
    unawaited(() async {
      await SyncEngine.I.stop(forget: true);
      await SyncEngine.I.start(this);
      await refreshSocial();
    }());
  }

  /// Empties the shop on this device (products, orders, customers' details, settings
  /// shared between devices, chat state). Telegram chats on this device stay.
  void resetShopData() {
    site = null;
    looseProducts = [];
    orders = [];
    waitlist = [];
    book = [];
    quickReplies = [];
    stockMoves = [];
    receiptPrints = {};
    radarSnooze = {};
    convMeta = {};
    nextOrderNo = 1056;
    conversations.removeWhere((c) => c.channel != Channel.tg);
    for (final c in conversations) {
      c.status = ConvStatus.done;
      c.assignee = null;
      c.followUp = null;
    }
    customers.removeWhere((u) => u.special == null && !conversations.any((c) => c.customerId == u.id));
    for (final u in customers) {
      u.note = '';
      u.phone = '';
      u.address = '';
      u.postal = '';
      u.tags.clear();
    }
    final cur = settings.toJson();
    final def = BusinessSettings().toJson();
    for (final k in syncedSettings) {
      if (def.containsKey(k)) cur[k] = def[k];
    }
    cur['socialAfter'] = 0;
    settings = BusinessSettings.fromJson(cur);
    _changed();
    repaint.value++;
  }

  // ───────────── chat assignment and team notes ─────────────

  /// Hands a chat to a team member (null = back to «waiting for someone»).
  void assign(Conversation c, String? who) {
    c.assignee = who;
    _changed();
  }

  final _audited = <String>{};

  /// Replies the AI wrote ahead for waiting chats («جواب همه رو آماده کن»): put in the
  /// message box when that chat opens, never sent by themselves. Only on this device.
  final aiDrafts = <String, String>{};
  bool draftingAll = false;
  (int, int) draftProgress = (0, 0);

  void setDraftProgress(bool on, int done, int all) {
    draftingAll = on;
    draftProgress = (done, all);
    notifyListeners();
  }

  /// A team member looked at or took out customers' details: one line in the shop's team
  /// log (the owner sees it). [once] keeps a repeat in the same session from logging again.
  void audit(String action, String detail, {String? once}) {
    if (team == null || !team!.isMember || !Server.hasSession) return;
    if (once != null && !_audited.add(once)) return;
    unawaited(Server.call('POST', '/team/audit', body: {'action': action, 'detail': detail}).then((_) {}, onError: (_) {}));
  }

  void markSitePublished(bool on, String url) {
    final s = site;
    if (s == null) return;
    s.published = on;
    if (url.isNotEmpty) s.liveUrl = url;
    if (on) s.publishedAt = DateTime.now();
    _changed();
  }

  /// An order placed on the shop's website. False when it was already here.
  bool importSiteOrder(String code, Map<String, dynamic> d, String receipt) {
    if (code.isEmpty || orders.any((o) => o.siteCode == code)) return false;
    final phone = '${d['phone'] ?? ''}';
    final name = '${d['name'] ?? ''}'.trim();
    final cust = ensureCustomer('site:$phone', name.isEmpty ? phone : name);
    if (phone.isNotEmpty) cust.phone = phone;
    if ('${d['address'] ?? ''}'.isNotEmpty) cust.address = '${d['address']}';
    if ('${d['postal'] ?? ''}'.isNotEmpty) cust.postal = '${d['postal']}';
    final items = <OrderItem>[
      for (final x in (d['items'] as List? ?? const []))
        if (x is Map)
          OrderItem(
            productId: products.any((p) => p.id == '${x['pid']}') ? '${x['pid']}' : '',
            name: '${x['name'] ?? ''}',
            nameEn: '${x['name'] ?? ''}',
            price: (x['price'] as num?)?.toInt() ?? 0,
            qty: (x['qty'] as num?)?.toInt() ?? 1,
            color: '${x['color'] ?? ''}',
            size: '${x['size'] ?? ''}',
            cost: products.where((p) => p.id == '${x['pid']}').map((p) => p.cost).firstOrNull ?? 0,
          ),
    ];
    final ship = d['ship'] is Map ? Map<String, dynamic>.from(d['ship'] as Map) : null;
    final o = Order(
      id: Seed.id('o'),
      number: nextOrderNo++,
      customerId: cust.id,
      createdAt: DateTime.now(),
      items: items,
      shipFee: (d['shipFee'] as num?)?.toInt() ?? 0,
      discount: (d['off'] as num?)?.toInt() ?? 0,
      discountCode: '${d['code'] ?? ''}',
      shipMethod: '${ship?['id'] ?? ''}',
      shipName: name,
      shipPhone: phone,
      shipAddress: '${d['address'] ?? ''}',
      shipPostal: '${d['postal'] ?? ''}',
    )
      ..by = 'site'
      ..siteCode = code
      ..note = '${d['note'] ?? ''}'
      ..payBy = '${d['pay'] ?? ''}'
      ..receipt = receipt;
    // paid through the shop's own gateway: Inzo's server heard it from the bank itself
    if (o.payBy == 'online' && '${d['payRef'] ?? ''}'.isNotEmpty) {
      o
        ..payRef = '${d['payRef']}'
        ..status = OrderStatus.paid
        ..paidAt = DateTime.now();
    }
    _holdStock(o);
    orders.add(o);
    _changed();
    _tellSite(o);
    return true;
  }

  /// A line in the chat only the shop sees (who took it, what happened).
  void addSystemNote(Conversation c, String fa, String en) {
    c.messages.add(Message(id: Seed.id('m'), sender: Sender.system, kind: MsgKind.handoff, text: fa, textEn: en, at: DateTime.now()));
    _changed();
  }

  /// The smart seller's message (its AI use was already counted).
  void botSay(Conversation c, String text, {List<String>? used}) {
    final live = hub.adapterFor(c.channel).isLive;
    final m = Message(id: Seed.id('m'), sender: Sender.bot, kind: MsgKind.text, text: text, at: DateTime.now(), status: live ? 0 : 2)..used = used;
    c.messages.add(m);
    _tellSaid(c, text);
    if (live) _deliver(c, m);
    c.status = ConvStatus.bot;
    _changed();
  }

  /// The server hears what the app itself is about to say on Instagram: when it comes back as an
  /// echo it isn't taken for the shop's own answer (that kept the server's seller quiet for half
  /// an hour after Inzo was closed).
  void _tellSaid(Conversation c, String text) {
    if (!settings.salesAgent || !Server.hasSession) return;
    final a = hub.adapterFor(c.channel);
    if (a is SocialAdapter && a.isLive) {
      unawaited(Server.call('POST', '/seller/said', body: {'conv': a.convOf(c), 'text': text}).then((_) {}, onError: (_) {}));
    }
  }

  /// You wrote in a chat you had handed to the smart seller: from here the usual rules again.
  void _iAnswered(Conversation c) {
    if (settings.salesAgent && c.aiOwner == 'ai') setAiOwner(c, null);
  }

  /// S33 (23-12): how long after your last message the smart seller comes back by itself.
  Duration get sellerBack => Duration(minutes: settings.salesBack);

  /// When the smart seller comes back to this chat; null = it isn't waiting for a time.
  DateTime? sellerBackAt(Conversation c) {
    if (c.aiOwner != null) return null;
    final mine = _lastMine(c);
    if (mine == null || settings.salesBack == 0 || (c.handedAt?.isAfter(mine) ?? false)) return null; // it waits for you first
    final back = mine.add(sellerBack);
    return back.isAfter(DateTime.now()) ? back : null;
  }

  static DateTime? _lastMine(Conversation c) {
    for (var i = c.messages.length - 1; i >= 0; i--) {
      if (c.messages[i].sender == Sender.me) return c.messages[i].at;
    }
    return null;
  }

  /// Is the smart seller out of this chat now? You chose to answer yourself, it was handed to you
  /// and you haven't answered yet (S24), or you wrote in the last half hour. Nothing is for good
  /// unless you chose it.
  bool sellerPaused(Conversation c) {
    if (c.aiOwner == 'me') return true;
    if (c.aiOwner == 'ai') return false;
    final mine = _lastMine(c);
    if (c.handedAt != null && (mine == null || c.handedAt!.isAfter(mine))) return true;
    // 0 = it comes back only when you say so (the days before it was on don't count)
    return mine != null && (settings.salesBack == 0 ? DateTime.now().difference(mine).inDays < 14 : DateTime.now().difference(mine) < sellerBack);
  }

  /// C27: you take a chat over from the smart seller ('me'), or hand it back ('ai'). The server
  /// is told too (it answers Instagram while Inzo is closed).
  void setAiOwner(Conversation c, String? owner) {
    if (c.aiOwner == owner) return;
    c.aiOwner = owner;
    if (owner == 'ai') c.handedAt = null;
    _changed();
    final a = hub.adapterFor(c.channel);
    if (a is SocialAdapter) {
      unawaited(Server.call('POST', '/seller/owner', body: {'conv': a.convOf(c), 'owner': owner ?? ''}).then((_) {}, onError: (_) {}));
    }
    // handed back with a question still open: the smart seller answers it now
    if (owner == 'ai' && settings.salesAgent && c.awaitingReply) {
      final m = c.lastFromCustomer;
      if (m != null && (m.kind == MsgKind.text || (settings.salesSee && (m.kind == MsgKind.voice || m.kind == MsgKind.photo)))) {
        _autoAt[c.id] = DateTime.now();
        unawaited(_smartReply(c, m, hub.adapterFor(c.channel).isLive));
      }
    }
  }

  /// C22: a product photo sent by the smart seller.
  void botPhoto(Conversation c, String path) {
    final live = hub.adapterFor(c.channel).isLive;
    final m = Message(id: Seed.id('m'), sender: Sender.bot, kind: MsgKind.photo, text: 'عکس', textEn: 'Photo', at: DateTime.now(), localPath: SyncBlobs.relocate(path), status: live ? 0 : 2);
    c.messages.add(m);
    if (live) _deliver(c, m);
    _changed();
  }

  /// Hands a chat to the people: a line only the shop sees, and it waits for you.
  void handToPeople(Conversation c, String fa, String en, {bool report = true}) {
    c.messages.add(Message(id: Seed.id('m'), sender: Sender.system, kind: MsgKind.handoff, text: fa, textEn: en, at: DateTime.now()));
    c.handedAt = DateTime.now();
    c.aiOwner = null;
    c.status = ConvStatus.waiting;
    _changed();
    if (report) SalesAgent.report(this, 'handoff', c, why: fa.split(' — ').first);
    // S17: handed over = you should know now, not when you happen to look
    if (settings.localNotifs && !c.muted && (!appActive || openChatId != c.id)) {
      unawaited(Notifier.show(
        locked ? 'Inzo' : (isFa ? 'فروشنده یه چت رو سپرد به تو' : 'The seller handed you a chat'),
        locked || settings.hidePreviews ? (isFa ? 'یه مشتری منتظر جواب توئه' : 'A customer is waiting for you') : '${customer(c.customerId).show(isFa)}: ${isFa ? fa : en}',
      ));
    }
  }

  /// An automatic message to the customer (sent for real on a connected app).
  void sendAuto(Conversation c, String text) {
    if (!spendReply()) return;
    final live = hub.adapterFor(c.channel).isLive;
    final m = Message(id: Seed.id('m'), sender: Sender.bot, kind: MsgKind.text, text: text, at: DateTime.now(), status: live ? 0 : 2);
    c.messages.add(m);
    if (live) _deliver(c, m);
    _changed();
  }

  /// Notes the team wrote inside chats (only the team sees them), by chat.
  Map<String, List<TeamNote>> teamNotes = {};

  List<TeamNote> notesOf(Conversation c) => teamNotes[c.id] ?? const [];

  void addTeamNote(Conversation c, String text) {
    final n = TeamNote(id: Seed.id('tn'), conv: c.id, text: text.trim(), by: myId, at: DateTime.now());
    (teamNotes[c.id] ??= []).add(n);
    _changed();
  }

  void deleteTeamNote(TeamNote n) {
    teamNotes[n.conv]?.removeWhere((x) => x.id == n.id);
    _changed();
  }

  /// Size of everything Inzo stores on this phone (bytes).
  int get dataSize => utf8.encode(jsonEncode(_toJson())).length;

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
    repaint.value++;
  }

  void setLang(String l) {
    if (l != 'fa' && l != 'en') return;
    lang = l;
    _changed();
    repaint.value++;
  }

  /// Bumped when every screen must redraw at once — even ones kept in the background
  /// (language, another device's changes) — so nothing waits for the app to restart.
  final repaint = ValueNotifier<int>(0);

  /// The work's language (Settings › Appearance and language › Work language):
  /// what the assistant and /ai write and what your voice is heard as.
  /// 'auto' writes to each customer in their language; the rest is Persian.
  bool get workFa => settings.workLang != 'en';
  String get sttLang => settings.workLang == 'en' ? 'en' : 'fa';

  /// The language to write to this customer in.
  bool writeFaFor(Conversation? c) => switch (settings.workLang) {
        'fa' => true,
        'en' => false,
        _ => c == null ? true : customerLang(c) != 'en',
      };

  static const _defaultTexts = [
    ('فروشگاه من', 'My store'),
    ('سلام 🌸 به فروشگاه ما خوش اومدی! سوالت رو بپرس، در کمترین زمان جواب می‌دیم.', 'Hi 🌸 Welcome to our store! Ask anything and we’ll reply as soon as we can.'),
    ('سلام! الان خارج از ساعت کاری هستیم. پیامتون رسید و فردا صبح اول وقت جواب می‌دیم 🌙', 'Hi! We’re outside our working hours right now. Your message arrived and we’ll reply first thing tomorrow 🌙'),
  ];

  /// Changes the work language; texts you never edited (store name, welcome,
  /// away message, the starter quick replies) switch with it.
  void setWorkLang(String l) {
    if (!['fa', 'en', 'auto'].contains(l)) return;
    final toEn = l == 'en';
    String swap(String t) {
      for (final d in _defaultTexts) {
        if (toEn && t == d.$1) return d.$2;
        if (!toEn && t == d.$2) return d.$1;
      }
      return t;
    }

    settings.workLang = l;
    settings.storeName = swap(settings.storeName);
    settings.welcomeMsg = swap(settings.welcomeMsg);
    settings.awayMsg = swap(settings.awayMsg);
    for (final q in quickReplies) {
      final d = _starterReplies.where((r) => (toEn ? r.$1 : r.$3) == q.shortcut && (toEn ? r.$2 : r.$4) == q.text).firstOrNull;
      if (d == null) continue;
      q.shortcut = toEn ? d.$3 : d.$1;
      q.text = toEn ? d.$4 : d.$2;
    }
    _changed();
  }

  /// The quick replies to offer: a new account's three samples are a shop's (price, shipping,
  /// size), so personal mode leaves them out until they're edited.
  List<QuickReply> get readyReplies => !settings.personal
      ? quickReplies
      : [for (final q in quickReplies) if (!_starterReplies.any((r) => q.text == r.$2 || q.text == r.$4)) q];

  static const _starterReplies = [
    ('قیمت', 'قیمت به‌روز همه‌ی محصولات توی هایلایت پیج هست؛ اگه مدل خاصی مدنظرتونه بفرمایید تا دقیق بگم 🌸', 'price', 'Up-to-date prices for everything are in our page highlights. Tell me the model you like and I’ll give you the exact price 🌸'),
    ('ارسال', 'ارسال به تهران ۱ تا ۲ روز و شهرستان‌ها ۲ تا ۴ روز کاری با پست پیشتاز انجام می‌شه 📦', 'shipping', 'Delivery takes 1–2 days in Tehran and 2–4 working days elsewhere, by express post 📦'),
    ('سایز', 'راهنمای سایز توی هایلایت «سایز» هست؛ اگه قد و وزنتون رو بفرمایید سایز مناسب رو پیشنهاد می‌دم.', 'size', 'The size guide is in our “Size” highlight. Tell me your height and weight and I’ll suggest the right size.'),
  ];

  // ───────────── lookups ─────────────

  Customer customer(String id) {
    if (_custIdxLen != customers.length) {
      _custIdx
        ..clear()
        ..addEntries(customers.map((c) => MapEntry(c.id, c)));
      _custIdxLen = customers.length;
    }
    final hit = _custIdx[id];
    if (hit != null) return hit;
    _custIdxLen = -1; // list changed in place; rebuild next time
    for (final c in customers) {
      if (c.id == id) return c;
    }
    // Unknown id (e.g. its chat was just removed): a neutral stand-in, never a crash.
    return Customer(id: id, name: 'مخاطب', nameEn: 'Contact', tint: 0xFFEAEAF0, ink: 0xFF3A3A44, createdAt: DateTime.now());
  }

  Conversation? conversation(String id) {
    if (_convIdxLen != conversations.length) {
      _convIdx
        ..clear()
        ..addEntries(conversations.map((c) => MapEntry(c.id, c)));
      _convIdxLen = conversations.length;
    }
    final hit = _convIdx[id];
    if (hit != null && conversations.contains(hit)) return hit;
    for (final c in conversations) {
      if (c.id == id) {
        _convIdxLen = -1;
        return c;
      }
    }
    return null;
  }

  /// Inbox order: pinned first, then newest. Archived chats are hidden.
  List<Conversation> get sortedConversations {
    if (_sortedVer == _ver) return _sorted;
    _sorted = conversations.where((c) => !c.archived && !peekIds.contains(c.id)).toList()
      ..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        return b.lastAt.compareTo(a.lastAt);
      });
    _sortedVer = _ver;
    return _sorted;
  }
  List<Conversation> get archivedConversations =>
      conversations.where((c) => c.archived).toList()..sort((a, b) => b.lastAt.compareTo(a.lastAt));
  int _byCustVer = -1;
  final _byCust = <String, List<Conversation>>{};

  /// Conversations grouped by customer (newest first), rebuilt once per change instead of once per row.
  void _indexConvs() {
    if (_byCustVer == _ver) return;
    _byCust.clear();
    for (final c in conversations) {
      (_byCust[c.customerId] ??= []).add(c);
    }
    for (final l in _byCust.values) {
      if (l.length > 1) l.sort((a, b) => b.lastAt.compareTo(a.lastAt));
    }
    _byCustVer = _ver;
  }

  List<Conversation> conversationsOf(String customerId) {
    _indexConvs();
    return List.of(_byCust[customerId] ?? const []);
  }
  int _ordIdxVer = -1;
  final _ordIdx = <String, List<Order>>{};
  final _spentIdx = <String, int>{};

  /// Orders grouped by customer, rebuilt once per change (not once per row).
  void _indexOrders() {
    if (_ordIdxVer == _ver) return;
    _ordIdx.clear();
    _spentIdx.clear();
    for (final o in orders) {
      (_ordIdx[o.customerId] ??= []).add(o);
      if (o.status.isRevenue) _spentIdx[o.customerId] = (_spentIdx[o.customerId] ?? 0) + (o.received > 0 ? o.received : 0);
    }
    for (final l in _ordIdx.values) {
      l.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    _ordIdxVer = _ver;
  }

  List<Order> ordersOf(String customerId) {
    _indexOrders();
    return List.of(_ordIdx[customerId] ?? const []);
  }
  List<Order> get sortedOrders => [...orders]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  int totalSpent(String customerId) {
    _indexOrders();
    return _spentIdx[customerId] ?? 0;
  }
  Set<Channel> channelsOf(String customerId) {
    _indexConvs();
    return {for (final c in _byCust[customerId] ?? const <Conversation>[]) c.channel};
  }

  DateTime lastActivity(String customerId) {
    _indexConvs();
    final cs = _byCust[customerId];
    return (cs == null || cs.isEmpty) ? customer(customerId).createdAt : cs.first.lastAt;
  }

  /// True when this customer is a real person (not a Telegram group or channel).
  bool isPerson(String customerId) {
    _indexConvs();
    final cs = _byCust[customerId];
    return cs == null || cs.isEmpty || cs.any((c) => c.isPrivate);
  }

  /// Waiting for your answer: in this private chat the last word is the customer's
  /// (and you haven't read it, or the assistant handed it to you). Same rule on every channel.
  bool needsYou(Conversation c) {
    if (c.archived || c.muted || !c.isPrivate || c.kind == 'saved') return false;
    for (final m in c.messages.reversed) {
      if (m.sender == Sender.system || m.service) continue;
      if (m.mine) return false;
      // C37: a shared post / reel on its own isn't a question waiting for you
      if (m.shareOnly) continue;
      // «فردا» on this message (the list's swipe, or «بعداً» in Today): quiet until then — a new
      // message from them brings the chat back at once
      if ((radarSnooze['n:${c.id}:${m.id}'] ?? 0) > DateTime.now().millisecondsSinceEpoch) return false;
      // only fresh questions (last 3 days); older ones you parked by hand still count
      final fresh = DateTime.now().difference(m.at).inDays < 3;
      return (fresh && (c.status == ConvStatus.waiting || c.unread > 0)) || (c.status == ConvStatus.waiting && c.followUp != null);
    }
    return false;
  }

  /// Chats something unread, like Telegram's badge: muted, archived and channel posts
  /// don't count. While the chats are still coming in from Telegram the last number stays,
  /// so the badge doesn't drop to nothing and jump back.
  int get unreadTotal {
    final n = conversations.where((c) => !c.muted && !c.archived && c.unread > 0 && c.kind != 'channel').length;
    final a = hub.adapterFor(Channel.tg);
    final loading = a is TelegramAdapter && (a.syncing || (a.isLive && !conversations.any((c) => c.id.startsWith('tg:'))));
    if (n == 0 && loading) return _lastUnread;
    _lastUnread = n;
    return n;
  }

  int _lastUnread = 0;

  /// Today's numbers for the pulse card: (new customer messages, answered by bot, waiting for you).
  (int, int, int) todayStats() {
    if (_statsVer == _ver) return _stats;
    _statsVer = _ver;
    return _stats = _todayStats();
  }

  (int, int, int) _todayStats() {
    final start = DateTime.now().subtract(Duration(hours: 24));
    var incoming = 0, bot = 0;
    for (final c in conversations) {
      for (final m in c.messages) {
        if (m.at.isBefore(start)) continue;
        if (m.sender == Sender.customer) incoming++;
        if (m.sender == Sender.bot) bot++;
      }
    }
    final waiting = conversations.where(needsYou).length;
    return (incoming, bot, waiting);
  }

  // ───────────── messaging ─────────────

  void markRead(Conversation c) {
    hub.adapterFor(c.channel).markRead(c);
    if (c.unread == 0) return;
    c.unread = 0;
    _changed();
  }

  // ───────────── used by real channel adapters ─────────────

  void touch() => _changed();

  Timer? _liveTimer;

  /// Live data changed (Telegram) — redraw at most ~8 times a second, nothing to save.
  void liveTick() {
    _liveTimer ??= Timer(Duration(milliseconds: 120), () {
      _liveTimer = null;
      notifyListeners();
    });
  }

  Customer ensureCustomer(String id, String name, {String? nameEn}) {
    if (_custIdxLen != customers.length) {
      _custIdx
        ..clear()
        ..addEntries(customers.map((c) => MapEntry(c.id, c)));
      _custIdxLen = customers.length;
    }
    final hit = _custIdx[id];
    if (hit != null) return hit;
    const palette = [
      (0xFFFCE7EF, 0xFF8E1F4A), (0xFFE2F4EA, 0xFF145C33), (0xFFE3EEFA, 0xFF1A5794),
      (0xFFF1ECFD, 0xFF4A2FB0), (0xFFFFF1D6, 0xFF7A4800), (0xFFE6F3F7, 0xFF155E6E),
    ];
    final p = palette[id.hashCode.abs() % palette.length];
    final cust = Customer(id: id, name: name, nameEn: nameEn ?? name, tint: p.$1, ink: p.$2, createdAt: DateTime.now());
    customers.add(cust);
    return cust;
  }

  Conversation ensureConversation(String id, String customerId, Channel ch) {
    final existing = conversation(id);
    if (existing != null) return existing;
    final c = Conversation(id: id, customerId: customerId, channel: ch, messages: []);
    // signed out: an Instagram / WhatsApp answer still on its way stays off the device
    if (Backend.live && account == null && ch != Channel.tg) return c;
    // read / waiting / follow-up state another device of this account already set
    final m = convMeta[id];
    if (m != null) _applyConvMeta(c, m);
    conversations.add(c);
    return c;
  }

  /// Removes every conversation of a channel (e.g. after logging out).
  void removeChannel(Channel ch) {
    final ids = conversations.where((c) => c.channel == ch).map((c) => c.customerId).toSet();
    conversations.removeWhere((c) => c.channel == ch);
    customers.removeWhere((u) => ids.contains(u.id) && !conversations.any((c) => c.customerId == u.id) && u.id.startsWith('${ch.id}:'));
    _changed();
  }

  void setTyping(Conversation c, bool v) {
    c.typing = v;
    notifyListeners();
  }

  /// A message arriving from a channel (demo or real).
  void receive(Conversation c, Message m, {bool openNow = false, bool automate = true}) {
    _countToday('in');
    // a brand-new chat: nothing in it yet, not even our own messages, and never welcomed before
    final firstContact = c.messages.isEmpty && !c.welcomed;
    c.typing = false;
    c.messages.add(m);
    // remember the customer's language (a short "ok" doesn't flip a Persian speaker to English)
    if (m.kind == MsgKind.text) {
      final l = CustomerLang.detect(m.text);
      if (l == 'fa' || (l == 'en' && m.text.trim().split(RegExp(r'\s+')).length >= 3)) c.lang = l;
    }
    if (!openNow) c.unread++;
    c.status = ConvStatus.waiting;
    _changed();
    // in a group: who wrote it, before the words
    String said(String words) => m.fromFirst == null || m.service || words.isEmpty ? words : '${m.fromFirst}: $words';
    // locked: a notification still comes, but says only that something came (no name, no text)
    if ((!appActive || locked) && settings.localNotifs && !c.muted && !c.archived && m.sender == Sender.customer) {
      Notifier.show(locked ? 'Inzo' : customer(c.customerId).show(isFa),
          settings.hidePreviews || locked ? (isFa ? 'پیام جدید از اینزو' : 'New message in Inzo') : said(m.show(isFa)),
          quiet: c.id.startsWith('nb:') || settings.quietNow);
    }
    if (c.id != openChatId && !c.muted && !c.archived && !locked) {
      final preview = switch (m.kind) {
        MsgKind.photo => '📷 عکس',
        MsgKind.voice => '🎤 پیام صوتی',
        MsgKind.video => '🎬 ویدیو',
        MsgKind.videoNote => '⏺ ویدیو مسیج',
        MsgKind.file => '📎 فایل',
        _ => m.show(isFa),
      };
      banner.value = (c.id, customer(c.customerId).show(isFa), settings.hidePreviews ? (isFa ? 'پیام جدید' : 'New message') : said(preview));
    }

    if (m.sender == Sender.customer) Handoff.I.soon();
    if (m.kind == MsgKind.photo && m.sender == Sender.customer && !settings.personal) unawaited(ReceiptWatch.look(this, c, m));
    if (!automate) return;

    // Real channels: what the assistant writes is actually sent.
    final live = hub.adapterFor(c.channel).isLive;
    void say(Message b) {
      c.messages.add(b);
      if (live) _deliver(c, b);
    }

    // Welcome message for a brand-new customer (Instagram / WhatsApp: the server sends it, even with the phone off).
    final serverWelcome = live && (c.channel == Channel.ig || c.channel == Channel.wa);
    // K1 (17-12): a message that arrives only now because Inzo was closed (older than 10 min) never
    // gets a welcome — you may have answered it from the messenger itself meanwhile
    final fresh = DateTime.now().difference(m.at).inMinutes < 10;
    // (a friend's first message never gets the shop's welcome)
    if (firstContact && fresh && !serverWelcome && !settings.personal && !c.personal && settings.welcomeOn && settings.welcomeMsg.trim().isNotEmpty && tgAutoOk(c, live)) {
      // marked right away (and shared with the other devices), so it can't go twice
      c.welcomed = true;
      _changed();
      final text = settings.welcomeMsg;
      Timer(Duration(milliseconds: 900), () async {
        // the platform's own history decides (an old contact whose chat isn't loaded on this phone)
        if (live && !await hub.adapterFor(c.channel).isFirstContact(c, m)) return;
        // you (or anyone on the team) answered in the meantime: no welcome (nor when it turned personal)
        if (settings.personal || c.personal) return;
        if (c.messages.any((x) => x.sender == Sender.me || x.sender == Sender.bot)) return;
        if (!spendReply()) return;
        say(Message(id: Seed.id('m'), sender: Sender.bot, kind: MsgKind.text, text: text, at: DateTime.now(), status: live ? 0 : 2));
        _changed();
      });
      return;
    }

    // Smart DM: the real AI answers from the shop's own facts and products, or hands the chat to you.
    // (A shared post, a reel or a photo is never «a question»; a friend's chat or a group never gets one.)
    if ((settings.autoMode != 'off' || settings.salesAgent) && (m.kind == MsgKind.text || (settings.salesAgent && (m.kind == MsgKind.voice || (m.kind == MsgKind.photo && settings.salesSee && SalesAgent.openOrder(this, c.customerId) == null)))) && m.text.trim().isNotEmpty && c.isPrivate && !c.personal && !settings.personal) {
      final now = DateTime.now();
      // C27: you took this chat over (started typing) → the AI stays out; you handed it to the
      // smart seller → it answers even right after you wrote; otherwise: you wrote in the last
      // 30 minutes → it stays out
      final youLately = settings.salesAgent ? sellerPaused(c) : c.messages.any((x) => x.sender == Sender.me && now.difference(x.at).inMinutes < 30);
      // C25: with «وقتی اینزو بسته‌ست هم» on, the server answers while Inzo isn't in front
      // (K7: the server can answer only Instagram; Telegram, Bale and Rubika are answered here while Inzo runs)
      if (settings.salesAgent && !SalesAgent.answersHere(this, c.channel)) return;
      // only a message that just arrived: what comes in while catching up after the app was
      // closed is old news, and may already be answered on Telegram/Instagram itself
      // (S27, 23-12: except on Telegram in the middle of a sale: that customer is still waiting)
      final fresh = live &&
          (now.difference(m.at).inMinutes < 3 || (settings.salesAgent && c.channel == Channel.tg && now.difference(m.at).inHours < 12 && SalesAgent.stageOf(this, c) != null));
      // you (or the bot) wrote after it, anywhere: already answered
      final answered = c.messages.any((x) => x.sender != Sender.customer && !x.at.isBefore(m.at) && x.id != m.id);
      final lastAuto = _autoAt[c.id];
      if (fresh && !answered && !youLately) {
        final soon = lastAuto != null && now.difference(lastAuto).inSeconds <= (settings.salesAgent ? 4 : 45);
        if (!soon) {
          _autoAt[c.id] = now;
          Timer(const Duration(milliseconds: 1500), () => _smartReply(c, m, live));
        } else if (settings.salesAgent) {
          // S30: right after an answer: a moment later, never dropped
          Timer(const Duration(seconds: 5), () => _smartReply(c, m, live));
        }
      }
    }
  }

  final _autoAt = <String, DateTime>{};
  Timer? _salesTimer;

  Future<void> _smartReply(Conversation c, Message m, bool live) async {
    // a newer message came in meanwhile: that one gets the answer
    final lastIn = c.messages.lastWhere((x) => x.sender == Sender.customer, orElse: () => m);
    if (lastIn.id != m.id) return;
    // answered meanwhile (by you, on this phone or straight in the messenger)
    if (c.messages.any((x) => x.sender == Sender.me && x.at.isAfter(m.at))) return;
    if (!Server.on('auto_reply') || !SmartAssistant.available || !await AiPrivacy.agreed()) return;
    if (settings.salesAgent && sellerPaused(c)) return;
    // S26: Telegram's pace isn't up yet: the sale waits its turn instead of being dropped (by then
    // everything they wrote meanwhile is answered together)
    if (settings.salesAgent && live && c.channel == Channel.tg && c.isPrivate) {
      final wait = tgAutoWait(c);
      if (wait > Duration.zero) {
        _tgLater[c.id]?.cancel();
        _tgLater[c.id] = Timer(wait + const Duration(seconds: 2), () => _smartReply(c, m, live));
        return;
      }
    }
    if (!tgAutoOk(c, live)) return;
    // the smart seller takes the chat (talk, order, card-to-card); it counts its own AI use
    if (settings.salesAgent) {
      await SalesAgent.handle(this, c, m);
      return;
    }
    if (m.text.trim().length < 2) return;
    if (!spendAi(feature: 'autoreply')) return;
    final sure = settings.autoMode == 'sure';
    final ask = [
      'به آخرین پیام مشتری جواب بده، کوتاه و طبیعی مثل خود فروشنده، فقط با اطلاعاتی که بالا اومده (محصولات، اطلاعات فروشگاه و درباره‌ی کسب‌وکار).',
      'هیچ قیمت، موجودی، زمان یا قولی رو از خودت نساز.',
      if (sure)
        'اگه جواب دقیقش توی این اطلاعات نیست، یا مشتری می‌خواد سفارش قطعی، پرداخت، مرجوعی یا شکایت کنه، هیچی ننویس جز: HANDOFF'
      else
        'اگه جواب دقیقش توی این اطلاعات نیست، یا مشتری می‌خواد سفارش قطعی، پرداخت، مرجوعی یا شکایت کنه، مؤدبانه بگو بررسی می‌کنی و زود خبر می‌دی و آخر متن بنویس: HANDOFF',
    ].join(' ');
    String out;
    try {
      out = await ChatAi.run(this, c, ask, fa: customerLang(c) != 'en', feature: 'autoreply');
    } on ApiError catch (e) {
      // it wouldn't write one: nothing goes to the customer, the chat is yours
      if (e.code != 'refused') return;
      out = 'HANDOFF';
    } catch (_) {
      return;
    }
    final handoff = out.contains('HANDOFF');
    final text = out.replaceAll('HANDOFF', '').trim();
    if (text.isNotEmpty && !(sure && handoff)) {
      final b = Message(id: Seed.id('m'), sender: Sender.bot, kind: MsgKind.text, text: text, at: DateTime.now(), status: live ? 0 : 2);
      c.messages.add(b);
      if (live) _deliver(c, b);
      c.status = ConvStatus.bot;
    }
    if (handoff) {
      c.messages.add(Message(
          id: Seed.id('m'),
          sender: Sender.system,
          kind: MsgKind.handoff,
          text: 'دایرکت هوشمند جواب دقیق رو نداشت — گفتگو به تو سپرده شد',
          textEn: 'Smart DM didn’t have the answer — handed to you',
          at: DateTime.now()));
      c.status = ConvStatus.waiting;
    }
    _changed();
  }

  // ───────────── Telegram: a personal account, so automatic replies stay human-paced ─────────────

  /// At most this many automatic messages an hour on Telegram, and one per chat every few minutes:
  /// a personal account that answers like a bot can get limited by Telegram.
  static const tgAutoPerHour = 20;
  static const tgAutoGapMinutes = 3;
  final _tgAuto = <DateTime>[];
  final _tgAutoChat = <String, DateTime>{};

  final _tgLater = <String, Timer>{};

  /// How long until Telegram's pace allows an automatic answer in this chat (zero = now).
  Duration tgAutoWait(Conversation c) {
    final now = DateTime.now();
    var wait = Duration.zero;
    final here = _tgAutoChat[c.id];
    if (here != null) {
      final left = const Duration(minutes: tgAutoGapMinutes) - now.difference(here);
      if (left > wait) wait = left;
    }
    final hour = _tgAuto.where((t) => now.difference(t).inMinutes < 60).toList()..sort();
    if (hour.length >= tgAutoPerHour) {
      final left = const Duration(minutes: 60) - now.difference(hour[hour.length - tgAutoPerHour]);
      if (left > wait) wait = left;
    }
    return wait;
  }

  bool tgAutoOk(Conversation c, bool live) {
    if (c.channel != Channel.tg || !live) return true;
    if (!c.isPrivate) return false; // never in groups
    final now = DateTime.now();
    _tgAuto.removeWhere((t) => now.difference(t).inMinutes >= 60);
    final here = _tgAutoChat[c.id];
    if (_tgAuto.length >= tgAutoPerHour) return false;
    if (here != null && now.difference(here).inMinutes < tgAutoGapMinutes) return false;
    _tgAuto.add(now);
    _tgAutoChat[c.id] = now;
    return true;
  }

  // ───────────── Campaigns (paced bulk sending) ─────────────

  CampaignRun? campaign;

  /// Who can receive a campaign message on each channel, following each platform's rules.
  static bool campaignEligible(Conversation c) {
    // WhatsApp: bulk messages need paid templates — not sent by Inzo
    if (c.channel == Channel.wa && c.id.startsWith('wa:')) return false;
    if (c.channel == Channel.ig) {
      final last = c.lastFromCustomer;
      return last != null && DateTime.now().difference(last.at).inHours < 24;
    }
    return true;
  }

  /// {نام} → the name; without one, «{نام} جان» goes with it (never «سلام  جان»).
  static String personalize(String template, String firstName) {
    if (firstName.trim().isEmpty) {
      return template
          .replaceAll(RegExp(r'[ \u200c]*\{(?:نام|name)\}(?:[ \u200c]*(?:جان|عزیز|گرامی))?'), '')
          .replaceAll(RegExp(r' {2,}'), ' ')
          .replaceAll(RegExp(r' +(?=[،,.!؟?])'), '')
          .trim();
    }
    return template.replaceAll('{نام}', firstName).replaceAll('{name}', firstName);
  }

  void startCampaign(List<Conversation> targets, String template, {int batch = 10, Duration every = const Duration(seconds: 8)}) {
    campaign?.timer?.cancel();
    final run = CampaignRun(targets.map((c) => c.id).toList(), template, batch);
    campaign = run;
    void tick() {
      if (run.paused || run.done) return;
      for (var i = 0; i < run.batch && !run.done; i++) {
        final c = conversation(run.ids[run.sent]);
        run.sent++;
        if (c == null) continue;
        final cust = customer(c.customerId);
        send(c, personalize(template, cust.greet(true)), textEn: personalize(template, cust.greet(false)));
      }
      notifyListeners();
      if (run.done) run.timer?.cancel();
    }

    tick();
    run.timer = Timer.periodic(every, (_) => tick());
    notifyListeners();
  }

  void pauseCampaign(bool paused) {
    campaign?.paused = paused;
    notifyListeners();
  }

  void cancelCampaign() {
    campaign?.timer?.cancel();
    campaign = null;
    notifyListeners();
  }

  // ───────────── AI quota ─────────────

  void _rollAiMonth() {
    final sub = subscription;
    if (DateTime.now().difference(sub.aiMonthStart).inDays >= 30) {
      sub.aiUsed = 0;
      sub.repliesUsed = 0;
      sub.aiMonthStart = DateTime.now();
    }
  }

  int get aiLeft {
    _rollAiMonth();
    return subscription.aiLeft;
  }

  /// Uses one AI message from the quota. Returns false when nothing is left.
  bool spendAi({String feature = 'assistant'}) {
    if (settings.aiOff) return false;
    _rollAiMonth();
    final sub = subscription;
    if (!sub.active) return false;
    if (sub.aiLeftMonthly > 0) {
      sub.aiUsed++;
    } else if (sub.aiExtra > 0) {
      sub.aiExtra--;
    } else {
      return false;
    }
    _reportAi(feature);
    _changed();
    return true;
  }

  /// One ready reply (welcome, «be right with you», keyword reply). Only the free personal
  /// tier counts them (500 a month, then packs); business packages have no limit.
  bool spendReply() {
    _rollAiMonth();
    final sub = subscription;
    if (!sub.repliesLimited) return true;
    if (sub.repliesUsed < sub.repliesPerMonth) {
      sub.repliesUsed++;
    } else if (sub.repliesExtra > 0) {
      sub.repliesExtra--;
    } else {
      return false;
    }
    if (!Backend.mock && Server.hasSession) {
      unawaited(Server.call('POST', '/replies/use', body: {'n': 1}).then((_) {}, onError: (Object e) {
        if (e is ApiError && e.status == 402) unawaited(syncWithServer());
      }));
    }
    _changed();
    return true;
  }

  // ───────────── folders, waitlist, media ─────────────

  void saveFolder(ChatFolder f) {
    if (!folders.contains(f)) folders.add(f);
    _changed();
  }

  void deleteFolder(ChatFolder f) {
    folders.remove(f);
    _changed();
  }

  bool inFolder(ChatFolder f, Conversation c) {
    if (f.channels.isNotEmpty && !f.channels.contains(c.channel.id)) return false;
    if (f.onlyWaiting && !needsYou(c)) return false;
    if (f.tags.isNotEmpty && !customer(c.customerId).tags.any(f.tags.contains)) return false;
    return true;
  }

  void addToWaitlist(Conversation c, String item, {String productId = '', String color = '', String size = ''}) {
    final t = item.trim();
    if (t.isEmpty || waitlist.any((w) => !w.notified && w.customerId == c.customerId && w.item == t)) return;
    waitlist.add(WaitEntry(id: Seed.id('w'), item: t, customerId: c.customerId, conversationId: c.id, at: DateTime.now(), productId: productId, color: color, size: size));
    _changed();
  }

  void markWaitNotified(WaitEntry e) {
    e.notified = true;
    _changed();
  }

  void removeWait(WaitEntry e) {
    waitlist.remove(e);
    _changed();
  }

  void addMedia(String path) {
    mediaLibrary.insert(0, path);
    _changed();
  }

  void removeMedia(String path) {
    mediaLibrary.remove(path);
    _changed();
  }

  /// A brand-new customer writes for the first time (demo).
  Conversation newCustomerConversation(Channel ch, String fa, String en) {
    const palette = [
      (0xFFFCE7EF, 0xFF8E1F4A), (0xFFE2F4EA, 0xFF145C33), (0xFFE3EEFA, 0xFF1A5794),
      (0xFFF1ECFD, 0xFF4A2FB0), (0xFFFFF1D6, 0xFF7A4800), (0xFFE6F3F7, 0xFF155E6E),
    ];
    final p = palette[customers.length % palette.length];
    final cust = Customer(id: Seed.id('u'), name: fa, nameEn: en, tint: p.$1, ink: p.$2, tags: ['new'], createdAt: DateTime.now());
    customers.add(cust);
    final c = Conversation(id: Seed.id('c'), customerId: cust.id, channel: ch, messages: []);
    conversations.add(c);
    return c;
  }

  /// Is this the customer's first conversation ever (no orders, recent)?
  /// A customer whose very first message (not just the day Inzo was connected)
  /// came in the last 3 days, and who hasn't ordered yet.
  bool isNewCustomer(String customerId) {
    if (ordersOf(customerId).isNotEmpty) return false;
    final first = firstMessageAt(customerId);
    return first != null && DateTime.now().difference(first).inDays < 3;
  }

  /// When this customer first wrote — only when the chat's beginning is on the phone.
  DateTime? firstMessageAt(String customerId) {
    DateTime? first;
    for (final c in conversationsOf(customerId)) {
      if (!c.isPrivate) return null;
      final real = c.messages.where((m) => m.sender != Sender.system && !m.service && !m.id.startsWith('last:')).toList();
      // a long chat: its start is older than what was fetched
      if (real.isEmpty || real.length >= 60) return null;
      final f = real.first.at;
      if (first == null || f.isBefore(first)) first = f;
    }
    return first;
  }

  /// The customer's language: from their own messages (Finglish counts as Persian).
  String customerLang(Conversation c) {
    if (c.lang != null) return c.lang!;
    for (final m in c.messages.reversed) {
      if (m.sender != Sender.customer || m.kind != MsgKind.text) continue;
      final l = CustomerLang.detect(m.text);
      if (l != null) return c.lang = l;
    }
    return 'fa';
  }

  /// Your own wording for a customer message, if you set one (Settings › Message templates).
  /// Placeholders: {name} {amount} {order} {code} {link} {carrier}
  String tpl(String key, bool fa, String fallback, [Map<String, String> vars = const {}]) {
    var t = settings.templates['$key.${fa ? 'fa' : 'en'}'] ?? '';
    if (t.trim().isEmpty) return fallback;
    vars.forEach((k, v) => t = t.replaceAll('{$k}', v));
    return t;
  }

  /// You send something to the customer. Routed through the channel's adapter.
  /// Bilingual drafts are sent ONLY in the customer's language, and the message
  /// then reads the same whatever language the app is in.
  /// [notice]: an order update the app writes (paid, posted…): it isn't you answering, so the
  /// smart seller doesn't step out of the chat for it (S25).
  void send(Conversation c, String text, {String? textEn, String? replyToId, bool notice = false}) {
    // the sample shop sends nothing (0.50)
    if (isDemo) return;
    if (textEn != null && customerLang(c) == 'en') text = textEn;
    final m = Message(id: Seed.id('m'), sender: notice ? Sender.bot : Sender.me, kind: MsgKind.text, text: text, at: DateTime.now(), replyToId: replyToId);
    c.messages.add(m);
    if (notice) _tellSaid(c, text);
    c.status = ConvStatus.done;
    c.unread = 0;
    if (!notice) _iAnswered(c);
    _changed();
    _deliver(c, m);
  }

  void sendPhoto(Conversation c, String path, {String? replyToId}) {
    final m = Message(id: Seed.id('m'), sender: Sender.me, kind: MsgKind.photo, text: 'عکس', textEn: 'Photo', at: DateTime.now(), localPath: path, replyToId: replyToId);
    c.messages.add(m);
    c.status = ConvStatus.done;
    _changed();
    _deliver(c, m);
  }

  /// Fingerprints of receipt pictures already registered (sha256 of the file → order id).
  Map<String, String> receiptPrints = {};

  static String _refKey(String ref) => ref.replaceAllMapped(RegExp('[۰-۹]'), (m) => '${'۰۱۲۳۴۵۶۷۸۹'.indexOf(m[0]!)}').replaceAll(RegExp(r'\D'), '');

  /// Was this receipt (same tracking number, or the very same picture) already registered
  /// for another order? Returns that order, or null.
  Order? receiptSeenBefore({String? ref, String? print, required String orderId}) {
    final k = ref == null ? '' : _refKey(ref);
    if (k.length >= 5) {
      for (final o in orders) {
        if (o.id != orderId && o.status != OrderStatus.canceled && _refKey(o.payRef) == k) return o;
      }
    }
    if (print != null) {
      final id = receiptPrints[print];
      if (id != null && id != orderId) {
        for (final o in orders) {
          if (o.id == id) return o;
        }
      }
    }
    return null;
  }

  /// You confirm a customer's photo as a payment receipt for an order.
  void registerReceipt(Conversation c, Message photo, int amount, Order order, {String? ref, String? print}) {
    if (!can(Perm.receipts)) return;
    photo.paid = true;
    photo.amount = amount;
    photo.orderId = order.id;
    if (ref != null && ref.isNotEmpty) order.payRef = ref;
    if (print != null) {
      receiptPrints[print] = order.id;
      if (receiptPrints.length > 3000) receiptPrints.remove(receiptPrints.keys.first);
    }
    _changed();
    if (order.status == OrderStatus.pending) setOrderStatus(order, OrderStatus.paid);
  }

  // ───────────── conversation actions ─────────────

  /// Pinning is Inzo's own (Telegram's pins, limited to 5, are left alone).
  void togglePin(Conversation c) {
    c.pinned = !c.pinned;
    if (c.id.startsWith('tg:')) {
      final id = int.tryParse(c.id.substring(3));
      if (id != null) {
        settings.tgPins.remove(id);
        if (c.pinned) settings.tgPins.add(id);
      }
    } else {
      hub.adapterFor(c.channel).setChatFlags(c, pinned: c.pinned);
    }
    _changed();
  }

  /// Bumped to lock the app right now (lock icon in the chat list).
  final lockRequests = ValueNotifier<int>(0);
  void lockNow() => lockRequests.value++;

  /// Telegram chats opened from a link that aren't part of the inbox (hidden from the list).
  final peekIds = <String>{};

  void toggleMute(Conversation c) {
    c.muted = !c.muted;
    _changed();
    hub.adapterFor(c.channel).setChatFlags(c, muted: c.muted);
  }

  /// Friend / family chat: kept out of sales drafts, the operator bar and handoff.
  void togglePersonal(Conversation c) {
    c.personal = !c.personal;
    if (c.personal) {
      c.assignee = null;
      aiDrafts.remove(c.id);
    }
    _changed();
  }

  void toggleArchive(Conversation c) {
    c.archived = !c.archived;
    if (c.archived) {
      c.pinned = false;
      if (c.id.startsWith('tg:')) settings.tgPins.remove(int.tryParse(c.id.substring(3)));
    }
    _changed();
    hub.adapterFor(c.channel).setChatFlags(c, archived: c.archived);
  }

  void setUnread(Conversation c, bool unread) {
    c.unread = unread ? (c.unread == 0 ? 1 : c.unread) : 0;
    _changed();
    if (unread) {
      hub.adapterFor(c.channel).setChatFlags(c, unread: true);
    } else {
      hub.adapterFor(c.channel).markRead(c);
    }
  }

  /// Several photos/videos sent together as one album (one bubble), with a caption on the first.
  void sendAlbum(Conversation c, List<(String, bool)> media, String caption) {
    if (media.isEmpty) return;
    final album = 'local${DateTime.now().microsecondsSinceEpoch}';
    final items = <Message>[];
    for (var i = 0; i < media.length; i++) {
      final m = Message(
        id: Seed.id('m'),
        sender: Sender.me,
        kind: media[i].$2 ? MsgKind.video : MsgKind.photo,
        text: i == 0 && caption.trim().isNotEmpty ? caption.trim() : (media[i].$2 ? 'ویدیو' : 'عکس'),
        at: DateTime.now(),
        localPath: media[i].$1,
      )..albumId = media.length > 1 ? album : null;
      items.add(m);
      c.messages.add(m);
    }
    c.status = ConvStatus.done;
    _changed();
    final a = hub.adapterFor(c.channel);
    if (a is TelegramAdapter && c.id.startsWith('tg:')) {
      for (final m in items) {
        m.status = 0;
      }
      unawaited(_albumOut(a, c, items, caption.trim()));
    } else {
      for (final m in items) {
        _deliver(c, m);
      }
    }
  }

  /// A Telegram album: a member's is looked into first (the caption too); what may not go stays behind.
  Future<void> _albumOut(TelegramAdapter a, Conversation c, List<Message> items, String caption) async {
    final stop = cardLock(caption);
    if (stop != null) {
      for (final m in items) {
        m.status = -1;
        m.error = stop;
      }
      liveTick();
      return;
    }
    final go = <Message>[];
    for (final m in items) {
      if (await _mayGo(c, m) && c.messages.contains(m)) go.add(m);
    }
    if (go.isEmpty) return;
    for (final m in go) {
      m.status = 0;
    }
    if (go.length < items.length) {
      // the album came apart: each of the rest by itself
      for (final m in go) {
        m.status = 2;
        _deliver(c, m);
      }
      return;
    }
    await a.sendAlbum(c, go, caption);
  }

  /// Sends a failed message again.
  void resend(Conversation c, Message m) {
    if (heldMedia.containsKey(m.id)) {
      unawaited(checkHeld());
      return;
    }
    c.messages.remove(m);
    final again = Message(
      id: Seed.id('m'),
      sender: Sender.me,
      kind: m.kind,
      text: m.text,
      textEn: m.textEn,
      at: DateTime.now(),
      localPath: m.localPath,
      duration: m.duration,
      fileName: m.fileName,
      replyToId: m.replyToId,
    );
    c.messages.add(again);
    _changed();
    _deliver(c, again);
  }

  /// Sends a video, voice message or file (photos use [sendPhoto]).
  void sendMedia(Conversation c, MsgKind kind, String path, {int duration = 0, String? fileName, String? replyToId, String? waveform}) {
    if (isDemo) return;
    final label = switch (kind) {
      MsgKind.video => 'ویدیو',
      MsgKind.voice => 'پیام صوتی',
      MsgKind.videoNote => 'ویدیو مسیج',
      _ => fileName ?? 'فایل',
    };
    final m = Message(id: Seed.id('m'), sender: Sender.me, kind: kind, text: label, at: DateTime.now(), localPath: path, duration: duration, fileName: fileName, replyToId: replyToId)
      ..waveform = waveform;
    c.messages.add(m);
    c.status = ConvStatus.done;
    _changed();
    _deliver(c, m);
  }

  void deleteConversation(Conversation c) {
    if (!can(Perm.delete)) return;
    audit('chat_delete', c.channel.nameFa);
    hub.adapterFor(c.channel).deleteChat(c);
    conversations.remove(c);
    convMeta.remove(c.id);
    _changed();
  }

  // ───────────── message actions ─────────────

  void react(Conversation c, Message m, String emoji) {
    m.reaction = m.reaction == emoji ? null : emoji;
    _changed();
    hub.adapterFor(c.channel).react(c, m);
  }

  void editMessage(Conversation c, Message m, String text) {
    // rewriting a sent message is taking the old one away
    if (!can(Perm.delete) || cardLock(text) != null) return;
    m.text = text;
    m.textEn = null;
    m.edited = true;
    _changed();
    hub.adapterFor(c.channel).edit(c, m);
  }

  /// A photo that was registered as a receipt goes only by the owner's hand, whatever the switch says.
  bool mayDelete(Message m) => m.paid ? (team?.isOwner ?? true) : can(Perm.delete);

  /// [undo]: taking back what was sent a moment ago («برگردون», cancelling an upload) —
  /// everyone may do that; anything else needs «پاک کردن».
  void deleteMessage(Conversation c, Message m, {bool forEveryone = true, bool undo = false}) {
    if (!undo && m.status != -1 && !mayDelete(m)) return;
    c.messages.remove(m);
    // Telegram and the bots delete straight from this phone: the shop's log hears it from here
    // (what's hidden on the other channels the server sees by itself)
    if (!undo && m.status != -1 && (forEveryone || c.id.startsWith('tg:'))) audit('msg_delete', '');
    if (!forEveryone && !c.id.startsWith('tg:')) {
      // only Inzo forgets it: keep the id so a reload from the channel doesn't bring it back
      updateSettings((s) {
        s.hiddenMsgs.add(m.id);
        if (s.hiddenMsgs.length > 3000) s.hiddenMsgs.removeRange(0, s.hiddenMsgs.length - 3000);
      });
    }
    _changed();
    hub.adapterFor(c.channel).delete(c, m, forEveryone: forEveryone);
  }

  // ───────────── texts we send ─────────────

  String paymentRequestText(int amount, bool fa, {Order? order, bool? withCard}) {
    final items = order == null ? '' : orderItemsText(order, fa);
    final t = tpl('payment', fa, _paymentDefault(amount, fa, withCard ?? cardDigits.isNotEmpty), {'amount': money(amount, fa, unit: false), 'items': items});
    // the customer always sees what they're paying for (a saved template without {items} too)
    if (items.isEmpty || t.contains(items)) return t;
    return '$items\n\n$t';
  }

  /// «🛍 سفارش شما:» then one line per item (name, colour/size, qty × price), shipping,
  /// discount and the total.
  String orderItemsText(Order o, bool fa) {
    if (o.items.isEmpty) return '';
    String n(int v) => money(v, fa, unit: false);
    final lines = <String>[fa ? 'سفارش شما (شماره ${faDigits('${o.number}')}):' : 'Your order (no. ${o.number}):'];
    for (final it in o.items) {
      final variant = [it.color, it.size].where((x) => x.trim().isNotEmpty).join(' · ');
      final name = fa ? it.name : (it.nameEn.isEmpty ? it.name : it.nameEn);
      lines.add(fa
          ? '• $name${variant.isEmpty ? '' : ' ($variant)'} — ${faDigits('${it.qty}')} × ${n(it.price)} تومان'
          : '• $name${variant.isEmpty ? '' : ' ($variant)'} — ${it.qty} × ${n(it.price)} Toman');
    }
    if (o.shipFee > 0) lines.add(fa ? 'ارسال: ${n(o.shipFee)} تومان' : 'Shipping: ${n(o.shipFee)} Toman');
    if (o.discount > 0) lines.add(fa ? 'تخفیف: ${n(o.discount)} تومان' : 'Discount: ${n(o.discount)} Toman');
    lines.add(fa ? 'جمع کل: ${n(o.total)} تومان' : 'Total: ${n(o.total)} Toman');
    return lines.join('\n');
  }

  /// 22-12: says «the card number is in the next message» only when one really follows, and no
  /// empty «به نام:» line.
  String _paymentDefault(int amount, bool fa, bool card) {
    final sheba = settings.sheba.trim();
    final holder = settings.cardHolder.trim();
    if (fa) {
      return 'مبلغ قابل پرداخت: ${money(amount, true, unit: false)} تومان\n'
          '${holder.isEmpty ? '' : 'به نام: $holder\n'}'
          '${sheba.isEmpty ? '' : 'شبا: IR$sheba\n'}'
          '${card ? 'شماره کارت رو در پیام بعدی فرستادم تا راحت کپی کنی.\n' : ''}'
          'لطفاً بعد از واریز، عکس رسید رو بفرستید 🙏';
    }
    return 'Amount due: ${money(amount, false, unit: false)} Toman\n'
        '${holder.isEmpty ? '' : 'Name: $holder\n'}'
        '${sheba.isEmpty ? '' : 'IBAN: IR$sheba\n'}'
        '${card ? 'The card number is in the next message so it is easy to copy.\n' : ''}'
        'Please send a photo of the receipt after paying 🙏';
  }

  /// Payment request + the card number alone in its own message (easy to copy).
  void sendPaymentRequest(Conversation c, int amount, {Order? order, bool withCard = true}) {
    final card = withCard ? cardDigits : '';
    sendHeld(
      c,
      [
        (paymentRequestText(amount, true, order: order, withCard: card.isNotEmpty), paymentRequestText(amount, false, order: order, withCard: card.isNotEmpty)),
        if (card.isNotEmpty) (card, null),
      ],
      what: 'درخواست پرداخت',
      whatEn: 'Payment request',
      // asked for just now: «Today» leaves this order alone until tomorrow
      sent: order == null ? null : () => snoozeRadar('u:${order.id}'),
    );
  }

  /// The shop's card number, digits only ('' = not set).
  String get cardDigits => latinDigits(settings.cardNumber).replaceAll(RegExp(r'[^0-9]'), '');

  /// Was this order's payment already asked for in this chat?
  bool askedToPay(Conversation c, Order o) {
    final a = orderItemsText(o, true), b = orderItemsText(o, false);
    if (a.isEmpty) return false;
    var n = 0;
    for (final m in c.messages.reversed) {
      if (++n > 60 || m.at.isBefore(o.createdAt)) break;
      if (m.mine && m.kind == MsgKind.text && (m.text.contains(a) || m.text.contains(b))) return true;
    }
    return false;
  }

  static const carriers = {
    'post': ('پست', 'Iran Post'),
    'tipax': ('تیپاکس', 'Tipax'),
    'chapar': ('چاپار', 'Chapar'),
    'peyk': ('پیک', 'Courier'),
  };

  /// The shop's shipping option for a courier id (null = not offered).
  ShipOpt? shipOpt(String id) {
    for (final m in settings.shipMethods) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// What shipping costs for an order of [itemsTotal] (free above the shop's threshold).
  int shipFeeFor(String id, int itemsTotal) {
    final m = shipOpt(id);
    if (m == null) return 0;
    if (settings.freeShipOver > 0 && itemsTotal >= settings.freeShipOver) return 0;
    return m.price;
  }

  String carrierName(String id, bool fa) {
    final c = carriers[id];
    return c == null ? id : (fa ? c.$1 : c.$2);
  }

  /// "Your order has shipped" with the courier, tracking code, tracking link and how long it takes.
  String trackingText(Order o, bool fa) {
    final via = o.shipMethod.isNotEmpty ? o.shipMethod : settings.carrier;
    final name = carriers[via] ?? carriers['post']!;
    final code = o.tracking.trim();
    final when = shipOpt(via)?.time.trim() ?? '';
    final linkTpl = settings.trackLinks[via] ?? '';
    final link = code.isEmpty || linkTpl.isEmpty ? '' : linkTpl.replaceAll('{code}', code);
    final custom = tpl('shipping', fa, '', {'order': fa ? num2(o.number, true) : '${o.number}', 'code': code, 'link': link, 'carrier': fa ? name.$1 : name.$2});
    if (custom.isNotEmpty) return custom;
    if (fa) {
      return 'سفارش #${num2(o.number, true)} با ${name.$1} ارسال شد 📦'
          '${when.isEmpty ? '' : '\nمعمولاً $when می‌رسه'}'
          '${code.isEmpty ? '' : '\nکد رهگیری: $code'}'
          '${link.isEmpty ? '' : '\nپیگیری: $link'}';
    }
    return 'Order #${o.number} has shipped with ${name.$2} 📦'
        '${when.isEmpty ? '' : '\nUsually arrives in $when'}'
        '${code.isEmpty ? '' : '\nTracking code: $code'}'
        '${link.isEmpty ? '' : '\nTrack it: $link'}';
  }

  /// «Send your address»: with the customer's latest open order above it, so they see what it's for.
  String addressRequestText(Conversation c, bool fa) {
    final base = tpl('address', fa, fa ? addressRequestFa : addressRequestEn);
    final open = ordersOf(c.customerId).where((o) => o.status == OrderStatus.pending || o.status == OrderStatus.paid).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (open.isEmpty) return base;
    return '${orderItemsText(open.first, fa)}\n\n$base';
  }

  static const addressRequestFa = 'برای ارسال سفارش، لطفاً این‌ها رو بفرست 🙏\n• نام و نام خانوادگی\n• شماره موبایل\n• آدرس کامل\n• کد پستی';
  static const addressRequestEn = 'To ship your order, please send 🙏\n• Full name\n• Mobile number\n• Full address\n• Postal code';

  // ───────────── pin, forward, schedule ─────────────

  void pinMessage(Conversation c, Message m) {
    final pinned = c.pinnedMsgId != m.id;
    c.pinnedMsgId = pinned ? m.id : null;
    _changed();
    hub.adapterFor(c.channel).pin(c, m, pinned);
  }

  void forwardMessage(Conversation from, Message m, Conversation to) {
    // a member's forward passes the same door: as a message of its own when it can be looked into
    final member = team != null && team!.isMember;
    if (member && cardLock('${m.text}\n${m.textEn ?? ''}') != null) return;
    final has = m.localPath != null && File(Media.resolve(m.localPath!)).existsSync();
    if (member && !has && m.kind != MsgKind.text && m.kind != MsgKind.sticker) {
      unawaited(Server.call('POST', '/team/unread', body: {'kind': m.kind == MsgKind.voice ? 'voice' : (m.kind == MsgKind.video ? 'video' : 'photo'), 'customer': customer(to.customerId).show(true)}).then((_) {}, onError: (_) {}));
    }
    if (!(member && has) && from.channel == to.channel && hub.adapterFor(from.channel).forward(from, m, to)) return;
    if (m.kind == MsgKind.photo && m.localPath != null) {
      sendPhoto(to, m.localPath!);
    } else if (m.localPath != null && (m.kind == MsgKind.video || m.kind == MsgKind.file || m.kind == MsgKind.voice)) {
      sendMedia(to, m.kind, m.localPath!, duration: m.duration, fileName: m.fileName);
    } else {
      send(to, m.text, textEn: m.textEn);
    }
  }

  /// Schedules a message on the platform's servers (Telegram). Returns false if the channel can't.
  Future<bool> scheduleMessage(Conversation c, String text, DateTime at) async {
    if (cardLock(text) != null) return false;
    final ok = await hub.adapterFor(c.channel).sendScheduled(c, text, at);
    if (ok) {
      final hhmmText = hhmm(at.hour * 60 + at.minute, true);
      c.messages.add(Message(
        id: Seed.id('m'),
        sender: Sender.system,
        kind: MsgKind.handoff,
        text: '⏰ پیام برای ${at.day == DateTime.now().day ? 'امروز' : jalaliLabel(at)} ساعت $hhmmText زمان‌بندی شد',
        textEn: '⏰ Message scheduled for ${at.month}/${at.day} ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}',
        at: DateTime.now(),
      ));
      _changed();
    }
    return ok;
  }

  // ───────────── in-app banner for new messages ─────────────

  /// The chat on screen right now (no banner for it).
  String? openChatId;
  final banner = ValueNotifier<(String, String, String)?>(null); // (conversation id, title, text)

  String invoiceText(Order o, bool fa) {
    final head = tpl('invoice', fa, '', {'order': fa ? num2(o.number, true) : '${o.number}', 'amount': money(o.total, fa, unit: false)});
    final lines = [
      ...o.items.map((i) => '• ${i.show(fa)} ×${num2(i.qty, fa)} — ${money(i.price * i.qty, fa, unit: false)}'),
      if (o.shipFee > 0 || o.shipMethod.isNotEmpty)
        fa
            ? '• ارسال${o.shipMethod.isEmpty ? '' : ' (${carrierName(o.shipMethod, true)})'} — ${o.shipFee == 0 ? 'رایگان' : money(o.shipFee, true, unit: false)}'
            : '• Shipping${o.shipMethod.isEmpty ? '' : ' (${carrierName(o.shipMethod, false)})'} — ${o.shipFee == 0 ? 'free' : money(o.shipFee, false, unit: false)}',
      if (o.discount > 0)
        fa
            ? '• تخفیف${o.discountCode.isEmpty ? '' : ' (${o.discountCode})'} — منهای ${money(o.discount, true, unit: false)}'
            : '• Discount${o.discountCode.isEmpty ? '' : ' (${o.discountCode})'} — minus ${money(o.discount, false, unit: false)}',
    ].join('\n');
    if (head.isNotEmpty) return '$head\n$lines';
    return fa
        ? 'فاکتور سفارش #${num2(o.number, true)}\n$lines\nجمع کل: ${money(o.total, true, unit: false)} تومان'
        : 'Invoice for order #${o.number}\n$lines\nTotal: ${money(o.total, false, unit: false)} Toman';
  }

  void setFollowUp(Conversation c, DateTime? at) {
    c.followUp = at;
    if (at == null) followNotes.remove(c.id);
    _changed();
  }

  /// What to send when a reminder comes due (put in the box then; you send it yourself).
  Map<String, String> followNotes = {};

  void remind(Conversation c, DateTime at, String text) {
    c.followUp = at;
    if (text.isNotEmpty) {
      followNotes[c.id] = text;
    } else {
      followNotes.remove(c.id);
    }
    _changed();
  }

  void unremind(Conversation c) {
    c.followUp = null;
    followNotes.remove(c.id);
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

  void updateCustomer(Customer c, {String? phone, String? address, String? postal}) {
    if (phone != null) c.phone = phone;
    if (address != null) c.address = address;
    if (postal != null) c.postal = postal;
    _changed();
  }

  void setNote(Customer c, String note) {
    c.note = note;
    _changed();
  }

  // ───────────── orders ─────────────

  /// A new order; items picked from stock are taken out of it right away (back in when it's canceled).
  Order createOrder(String customerId, List<OrderItem> items, {int shipFee = 0, int discount = 0, String discountCode = '', String shipMethod = '', String? id}) {
    final o = Order(
      id: id ?? Seed.id('o'),
      number: nextOrderNo++,
      customerId: customerId,
      createdAt: DateTime.now(),
      items: items,
      shipFee: shipFee,
      discount: discount,
      discountCode: discountCode,
      shipMethod: shipMethod,
    )..by = myId;
    _holdStock(o);
    orders.add(o);
    _changed();
    return o;
  }

  /// Money off / shipping on an unpaid order (Z8).
  void setOrderMoney(Order o, {int? discount, int? shipFee}) {
    if (o.status != OrderStatus.pending) return;
    if (discount != null) o.discount = discount;
    if (shipFee != null) o.shipFee = shipFee;
    _changed();
  }

  /// Updates the order's recipient and remembers it on the customer profile too.
  void setShipping(Order o, {String? name, String? phone, String? address, String? postal}) {
    final c = customer(o.customerId);
    if (name != null) o.shipName = name;
    if (phone != null) {
      o.shipPhone = phone;
      c.phone = phone;
    }
    if (address != null) {
      o.shipAddress = address;
      c.address = address;
    }
    if (postal != null) {
      o.shipPostal = postal;
      c.postal = postal;
    }
    _changed();
  }

  /// Pulls an address, phone number and postal code out of a customer's message.
  void saveAddressFrom(Customer c, String text) {
    final latin = text.replaceAllMapped(RegExp('[۰-۹]'), (m) => '${'۰۱۲۳۴۵۶۷۸۹'.indexOf(m[0]!)}');
    final phone = RegExp(r'(?:\+98|0)9\d{9}').firstMatch(latin)?.group(0);
    final postal = RegExp(r'(?<!\d)\d{10}(?!\d)').allMatches(latin).map((m) => m.group(0)!).where((x) => !x.startsWith('09')).firstOrNull;
    if (phone != null) c.phone = phone;
    if (postal != null) c.postal = postal;
    var addr = text;
    if (phone != null) addr = addr.replaceAll(phone, '');
    c.address = addr.trim();
    _changed();
  }

  void setOrderStatus(Order o, OrderStatus st) {
    if (st == OrderStatus.paid && !can(Perm.receipts)) return;
    if (o.status == st) return;
    final was = o.status;
    o.status = st;
    // canceled: its items go back into stock; brought back: taken out again
    if (st == OrderStatus.canceled) {
      _releaseStock(o);
      o.canceledAt = DateTime.now();
    } else if (was == OrderStatus.canceled) {
      _holdStock(o);
      o.canceledAt = null;
    }
    if (st.isRevenue) o.paidAt ??= DateTime.now();
    // A2 (29-12): cash on delivery is money only when it's said to be in
    if (st == OrderStatus.paid && o.payBy == 'cod') o.restAt ??= DateTime.now();
    // back to «waiting for payment»: the payment before wasn't one
    if (st == OrderStatus.pending) o.paidAt = o.restAt = null;
    _changed();
    _tellSite(o);
    if (o.byAi) SalesAgent.orderMoved(this, o);
    if (!settings.orderNotify) return;
    final convs = conversationsOf(o.customerId);
    if (convs.isEmpty) return;
    final c = convs.first;
    final no = num2(o.number, true);
    switch (st) {
      case OrderStatus.paid:
        if (o.isDeposit) {
          send(c, 'بیعانه‌ی سفارش #$no تأیید شد ✅ بقیه، ${money(o.total - o.due, true)}، موقع تحویل. برای هماهنگی همین‌جا خبرتون می‌کنیم.', textEn: 'The deposit for order #${o.number} is confirmed ✅ The rest, ${money(o.total - o.due, false)}, on delivery.', notice: true);
          break;
        }
        send(c, tpl('paid', true, 'پرداخت سفارش #$no تأیید شد ✅ ممنون از خریدت!', {'order': no}), textEn: tpl('paid', false, 'Payment for order #${o.number} confirmed ✅ Thank you!', {'order': '${o.number}'}), notice: true);
      case OrderStatus.shipped:
        send(c, trackingText(o, true), textEn: trackingText(o, false), notice: true);
      case OrderStatus.delivered:
        send(c, tpl('delivered', true, 'سفارش #$no تحویل داده شد 🎉', {'order': no}), textEn: tpl('delivered', false, 'Order #${o.number} was delivered 🎉', {'order': '${o.number}'}), notice: true);
        if (settings.surveyOn) {
          Timer(Duration(milliseconds: 600), () {
            send(c, 'از خریدت راضی بودی؟ از ۱ تا ۵ ⭐️ بهمون امتیاز بده 🙏', textEn: 'Happy with your order? Rate us from 1 to 5 ⭐️ 🙏', notice: true);
          });
        }
      default:
        break;
    }
  }

  /// 18 (17-12): an order from the website: its state (and post tracking code) for the customer's
  /// «پیگیری سفارش» page on the site.
  void _tellSite(Order o) {
    if (o.siteCode.isEmpty) return;
    final st = switch (o.status) {
      OrderStatus.pending => 'seen',
      OrderStatus.paid => 'paid',
      OrderStatus.shipped => 'shipped',
      OrderStatus.delivered => 'delivered',
      OrderStatus.canceled => 'canceled',
    };
    unawaited(StorePublisher.tellStatus(o.siteCode, st, o.tracking));
  }

  // ───────────── «حساب‌وکتاب» (29-12) ─────────────

  /// The rest of a deposit order, or a cash-on-delivery order's money, came (by hand only).
  void restPaid(Order o, {DateTime? at}) {
    if (!can(Perm.receipts) || o.left == 0) return;
    if (o.payBy != 'cod') o.paidAt ??= DateTime.now();
    o.restAt = at ?? DateTime.now();
    _changed();
  }

  /// …it was a mistake.
  void restNotPaid(Order o) {
    if (!can(Perm.receipts)) return;
    o.restAt = null;
    _changed();
  }

  /// Goods came back, or money was given back. The goods go to stock when they're fit to sell.
  void addReturn(Order o, OrderReturn r) {
    if (!can(Perm.receipts)) return;
    o.returns = [...o.returns, r];
    if (r.restocked) {
      for (final (i, n) in r.items) {
        if (i < 0 || i >= o.items.length) continue;
        final it = o.items[i];
        final p = productById(it.productId);
        if (p != null) moveStock(p, it.color, it.size, n, 'return', orderNo: o.number, save: false);
      }
    }
    _changed();
  }

  /// A canceled order whose money never really came (it was marked paid by mistake).
  void neverPaid(Order o) {
    if (!can(Perm.receipts) || o.status != OrderStatus.canceled) return;
    o.paidAt = o.restAt = null;
    _changed();
  }

  void setShipCost(Order o, int toman) {
    o.shipCost = toman < 0 ? 0 : toman;
    _changed();
  }

  /// A new or changed line of the book.
  void saveBook(BookEntry e) {
    if (!can(Perm.reports)) return;
    if (e.by.isEmpty) e.by = myId;
    final i = book.indexWhere((x) => x.id == e.id);
    i >= 0 ? book[i] = e : book.add(e);
    _changed();
  }

  void removeBook(BookEntry e) {
    if (!can(Perm.reports) || (!can(Perm.delete) && e.by != myId)) return;
    book.removeWhere((x) => x.id == e.id);
    _changed();
  }

  /// Part (or all) of a debt was paid.
  void payDebt(BookEntry e, int amount, {DateTime? at}) {
    if (!can(Perm.reports) || amount <= 0 || e.left == 0) return;
    e.paid.add((at ?? DateTime.now(), amount > e.left ? e.left : amount));
    _changed();
  }

  /// Goods bought: into stock, each product's cost becomes the average of what's there and what came,
  /// what was paid is an expense line and the rest a debt to the supplier.
  void goodsIn(List<GoodsLine> lines, {String supplier = '', int? paid, DateTime? due, String photo = ''}) {
    if (!can(Perm.stock) || lines.isEmpty) return;
    final sum = lines.fold(0, (s, l) => s + l.sum);
    for (final l in lines) {
      final p = productById(l.pid);
      if (p == null || l.qty <= 0) continue;
      if (l.cost > 0) p.cost = Books.averageCost(p.totalStock, p.cost, l.qty, l.cost);
      moveStock(p, l.color, l.size, l.qty, 'in', save: false);
    }
    if (sum > 0 && can(Perm.reports)) {
      final now = DateTime.now();
      final cash = (paid ?? sum).clamp(0, sum).toInt();
      if (cash > 0) book.add(BookEntry(id: Seed.id('bk'), k: 'out', amount: cash, cat: 'goods', who: supplier, at: now, goods: lines, photo: photo, by: myId));
      if (cash < sum) book.add(BookEntry(id: Seed.id('bk'), k: 'owe', amount: sum - cash, cat: 'goods', who: supplier, at: now, due: due, goods: cash == 0 ? lines : const [], photo: cash == 0 ? photo : '', by: myId));
    }
    _changed();
  }

  /// Products sold with no purchase price written: (product, how many sold). Their profit isn't known.
  List<(SiteProduct, int)> costsMissing() {
    final n = <String, int>{};
    for (final o in orders) {
      if (!o.status.isRevenue) continue;
      for (final i in o.items) {
        if (i.cost <= 0 && i.productId.isNotEmpty) n[i.productId] = (n[i.productId] ?? 0) + i.qty;
      }
    }
    final l = [for (final p in products) if (n[p.id] != null) (p, n[p.id]!)]..sort((a, b) => b.$2.compareTo(a.$2));
    return l;
  }

  /// A7: the purchase price written later, on what was sold before without one (a price an order has stays).
  int fillCosts(SiteProduct p) {
    if (p.cost <= 0 || !can(Perm.reports)) return 0;
    var n = 0;
    for (final o in orders) {
      for (final i in o.items) {
        if (i.productId == p.id && i.cost <= 0) {
          i.cost = p.cost;
          n += i.qty;
        }
      }
    }
    if (n > 0) _changed();
    return n;
  }

  void setTracking(Order o, String code) {
    o.tracking = code.trim();
    _changed();
    _tellSite(o);
    if (o.tracking.isNotEmpty && (o.status == OrderStatus.paid || o.status == OrderStatus.pending)) {
      setOrderStatus(o, OrderStatus.shipped);
    }
  }

  // ───────────── settings ─────────────

  void updateSettings(void Function(BusinessSettings s) f) {
    f(settings);
    _changed();
  }

  void addQuickReply(String shortcut, String text, {List<String>? media}) {
    quickReplies.add(QuickReply(id: Seed.id('q'), shortcut: shortcut.trim().replaceAll('/', ''), text: text.trim(), media: media));
    _changed();
  }

  void removeQuickReply(QuickReply q) {
    quickReplies.remove(q);
    _changed();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  AppScope({super.key, required super.notifier, required super.child});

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
  // a Latin thousands comma between Persian digits reads wrong: «۲,۹۵۰» → «۲٬۹۵۰»
  return s.replaceAllMapped(RegExp(r'\d'), (m) => fa[int.parse(m[0]!)]).replaceAllMapped(RegExp(r'(?<=[۰-۹]),(?=[۰-۹]{3})'), (_) => '٬');
}

String num2(int n, bool fa) => fa ? faDigits('$n') : '$n';

String money(int v, bool fa, {bool unit = true}) {
  final s = v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  if (!fa) return unit ? '$s Toman' : s;
  final f = faDigits(s).replaceAll(',', '٬');
  return unit ? '$f تومان' : f;
}

/// A rough amount that reads at a glance: «۹۶۷ هزار تومان», «۲٫۹ میلیون تومان».
String moneyShort(int v, bool fa) {
  if (v >= 1000000) {
    final m = (v / 1000000);
    final t = m >= 10 || m == m.roundToDouble() ? m.round().toString() : m.toStringAsFixed(1);
    return fa ? '${faDigits(t.replaceAll('.', '٫'))} میلیون تومان' : '${t}M Toman';
  }
  if (v >= 1000) {
    final k = (v / 1000).round();
    return fa ? '${faDigits('$k')} هزار تومان' : '${k}K Toman';
  }
  return money(v, fa);
}

String ago(DateTime t, bool fa) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return fa ? 'الان' : 'now';
  if (d.inMinutes < 60) return fa ? '${faDigits('${d.inMinutes}')} دقیقه' : '${d.inMinutes}m';
  if (d.inHours < 24) return fa ? '${faDigits('${d.inHours}')} ساعت' : '${d.inHours}h';
  return fa ? '${faDigits('${d.inDays}')} روز' : '${d.inDays}d';
}

/// «۵ دقیقه پیش» / «5m ago», and «الان» / «now» for under a minute (never «الان پیش»).
String agoText(DateTime t, bool fa) {
  if (DateTime.now().difference(t).inMinutes < 1) return fa ? 'الان' : 'just now';
  return fa ? '${ago(t, true)} پیش' : '${ago(t, false)} ago';
}

String hhmm(int minutes, bool fa) {
  final s = '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
  return fa ? faDigits(s) : s;
}


/// Something that leaves in 5 seconds unless you cancel it.
class HeldSend {
  HeldSend({required this.convId, required this.what, required this.whatEn, required this.go, required this.back}) : until = DateTime.now().add(wait);

  static const wait = Duration(seconds: 5);

  final String convId;
  final String what;
  final String whatEn;
  final void Function() go;
  final void Function() back;
  final DateTime until;
  Timer? timer;
}

class CampaignRun {
  CampaignRun(this.ids, this.template, this.batch);

  final List<String> ids;
  final String template;
  final int batch;
  int sent = 0;
  bool paused = false;
  Timer? timer;

  bool get done => sent >= ids.length;
  double get progress => ids.isEmpty ? 1 : sent / ids.length;
}

/// AI is sold and counted in tokens: one «message» unit = 2,500 tokens.
const aiTokensPerUnit = 2500;

/// «۱٫۲۵ میلیون توکن» / «۲۰۰ هزار توکن» for a number of AI units.
String aiTokens(int units, bool fa) {
  final t = units * aiTokensPerUnit;
  String trim(double v) {
    var s = v.toStringAsFixed(2);
    s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    return s;
  }
  if (t >= 1000000) {
    final v = trim(t / 1000000);
    return fa ? '${faDigits(v.replaceAll('.', '٫'))} میلیون توکن' : '${v}M tokens';
  }
  if (t >= 1000) {
    final v = trim(t / 1000);
    return fa ? '${faDigits(v.replaceAll('.', '٫'))} هزار توکن' : '${v}K tokens';
  }
  return fa ? '${faDigits('$t')} توکن' : '$t tokens';
}

/// «حدود ۵۰۰ پیام» (a typical answer ≈ 2,500 tokens).
String aiAboutMsgs(int units, bool fa) => fa ? 'حدود ${faDigits('$units')} پیام' : 'about $units messages';

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../ops.dart';
import '../ai/privacy.dart';
import '../assistant/nudge.dart';
import '../social/next_bound_card.dart';
import '../assistant/chat_ai.dart';
import '../assistant/row_marks.dart';
import '../ui/motion.dart';
import '../assistant/companion.dart' show Companion;
import '../assistant/companion_ui.dart';
import '../assistant/pointer.dart';
import '../chat_bubbles.dart';
import '../channels/social.dart';
import '../channels/telegram.dart';
import '../connection_status.dart';
import '../data.dart';
import '../media/text_scan.dart' show latinDigits;
import '../media_widgets.dart';
import '../server.dart';
import '../social/ig_tab.dart';
import '../inzo_chat.dart';
import 'inzo_screen.dart';
import 'net_screen.dart';
import '../net/net.dart';
import 'social_connect_screen.dart' show ConnectChannelCard;
import '../theme.dart';
import '../widgets.dart';
import 'chat_screen.dart';
import 'health_screen.dart';
import 'today_screen.dart';
import 'setup_screen.dart';
import 'sync_screen.dart';
import 'home_shell.dart';
import 'settings_screen.dart' show ConnectedAppsPage, openChannelConnect;
import '../settings_kit.dart' show pushPage;
import 'proxy_screen.dart';
import '../swipe_row.dart';
import 'campaign_screen.dart';
import 'splash_screen.dart';
import '../team.dart';
import 'team_widgets.dart';

/// Words as they're compared in a search: ي/ك like ی/ک, any digits as 0-9, no half-space or marks.
String searchKey(String s) => latinDigits(s)
    .toLowerCase()
    .replaceAll('ي', 'ی')
    .replaceAll('ى', 'ی')
    .replaceAll('ك', 'ک')
    .replaceAll('ة', 'ه')
    .replaceAll(RegExp('[أإٱ]'), 'ا')
    .replaceAll(RegExp('[\u064B-\u0652\u0640]'), '')
    .replaceAll('\u200c', ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Inbox: filter tabs on top, swipe left/right between them.
class InboxScreen extends StatefulWidget {
  InboxScreen({super.key});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  /// Few tabs (0.48): all · needs you · (team) my chats · the connected apps · folders.
  /// Unpaid / today / unassigned live in the filter menu; the one picked shows as its own
  /// tab (with ✕) right after «needs you» until it's closed.
  String? _extra;

  List<(String, String, String)> _extras(AppState store) => [
        if (!store.settings.personal) ('unpaid', 'پرداخت‌نشده', 'Unpaid'),
        if (!store.settings.personal) ('today', 'امروز', 'Today'),
        if (store.hasTeam) ('free', 'منتظر اپراتور', 'Unassigned'),
      ];

  List<String> _filters(AppState store) => [
        'all',
        'waiting',
        if (_extra != null && _extras(store).any((e) => e.$1 == _extra)) _extra!,
        // a team: my chats
        if (store.hasTeam) 'mine',
        // an app's own tab only once it's connected (connect more with «+»)
        for (final ch in [Channel.ig, Channel.wa, Channel.tg, Channel.bl, Channel.rb, Channel.et])
          if (store.isConnected(ch) || store.conversations.any((c) => c.channel == ch)) ch.id,
        for (final f in store.folders) 'f:${f.id}',
      ];
  final _pages = PageController();
  final _tabScroll = ScrollController();
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';
  /// Search is hidden until you pull the list down (like Telegram).
  bool _searchOpen = false;
  bool _selecting = false;
  final _selected = <String>{};

  void _toggleSelect(String id) {
    HapticFeedback.selectionClick();
    setState(() => _selected.contains(id) ? _selected.remove(id) : _selected.add(id));
  }

  void _endSelect() => setState(() {
        _selecting = false;
        _selected.clear();
      });

  List<Conversation> _selectedConvs(AppState store) => store.conversations.where((c) => _selected.contains(c.id)).toList();

  Future<void> _bulkTag(AppState store) async {
    final fa = store.isFa;
    final tag = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText(context.tr('افزودن برچسب', 'Add a tag'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
            SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final t in tagIdeas(store.settings.personal))
                Tap(onTap: () => Navigator.of(ctx).pop(t), child: Pill(text: tagLabel(t, fa), bg: C.accentSoft, ink: C.accent, size: 14)),
            ]),
          ]),
        ),
      ),
    );
    if (tag == null) return;
    for (final c in _selectedConvs(store)) {
      store.addTag(store.customer(c.customerId), tag);
    }
    if (mounted) toast(context, context.tr('برچسب اضافه شد', 'Tag added'));
    _endSelect();
  }

  Widget _selectionBar(AppState store) {
    final n = _selected.length;
    Widget action(IconData icon, String label, VoidCallback onTap) => Expanded(
          child: Tap(
            onTap: n == 0 ? null : onTap,
            child: Opacity(
              opacity: n == 0 ? 0.35 : 1,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 22, color: C.accent),
                SizedBox(height: 3),
                AutoText(label, maxLines: 1, style: TextStyle(fontSize: 12, color: C.text2)),
              ]),
            ),
          ),
        );
    return Positioned(
      left: 14,
      right: 14,
      bottom: GlassTabBar.reserved - 4,
      child: Appear(
        offset: 20,
        child: Container(
          height: 64,
          decoration: squircle(color: C.card, radius: 22, shadows: [BoxShadow(color: Color(0x26000000), blurRadius: 24, offset: Offset(0, 8))]),
          child: Row(children: [
            action(Icons.mark_chat_read_outlined, context.tr('خوانده شد', 'Read'), () {
              for (final c in _selectedConvs(store)) {
                store.setUnread(c, false);
              }
              _endSelect();
            }),
            action(Icons.archive_outlined, context.tr('آرشیو', 'Archive'), () {
              for (final c in _selectedConvs(store)) {
                if (!c.archived) store.toggleArchive(c);
              }
              _endSelect();
            }),
            action(Icons.sell_outlined, context.tr('برچسب', 'Tag'), () => _bulkTag(store)),
            // (a message to many is a shop's tool)
            if (!store.settings.personal) action(Icons.send_rounded, context.tr('ارسال پیام', 'Message'), () async {
              final ids = _selected.toList();
              _endSelect();
              await Navigator.of(context).push(CupertinoPageRoute(builder: (_) => CampaignScreen(conversationIds: ids)));
            }),
          ]),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // the INZO chat moves in the All list when a message comes
    Inzo.I.addListener(_inzoChanged);
    unawaited(Inzo.I.start());
    // shop-to-shop chats sit among the others too
    InzoNet.I.addListener(_inzoChanged);
    // the assistant: «برو تب اینستا»
    Companion.inboxTab = (ch) {
      if (!mounted || !_pages.hasClients) return;
      final store = context.store;
      // unpaid / today / unassigned live in the filter menu: show it as its own tab first
      if (!_filters(store).contains(ch) && _extras(store).any((e) => e.$1 == ch)) setState(() => _extra = ch);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_pages.hasClients) return;
        final i = _filters(store).indexOf(ch);
        if (i >= 0) _goTab(i);
      });
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      startNet(context.store);
      _deskStore = context.store..deskCommand.addListener(_desk);
    });
  }

  /// F14 (22-12): the tab next door slides in; a far one opens straight away (it used to run
  /// through every tab in between).
  void _goTab(int i) {
    if (!_pages.hasClients) return;
    final at = (_pages.page ?? 0).round();
    if ((i - at).abs() <= 1) {
      _pages.animateToPage(i, duration: Motion.d(320), curve: Curves.easeOutCubic);
    } else {
      _pages.jumpToPage(i);
    }
  }

  AppState? _deskStore;

  /// Keyboard commands from the computer's window (search, tabs, next chat).
  void _desk() {
    if (!mounted) return;
    final store = context.store;
    final cmd = store.deskCommand.value.$1;
    final filters = _filters(store);
    final page = _pages.hasClients ? (_pages.page ?? 0).round().clamp(0, filters.length - 1) : 0;
    if (cmd == 'search') {
      _openSearch();
    } else if (cmd == 'tab+1' || cmd == 'tab-1') {
      final to = (page + (cmd == 'tab+1' ? 1 : -1)).clamp(0, filters.length - 1);
      _goTab(to);
    } else if (cmd == 'chat+1' || cmd == 'chat-1') {
      final list = _list(store, filters[page]);
      if (list.isEmpty) return;
      final cur = list.indexWhere((c) => c.id == store.desktopChatId);
      final to = cur < 0 ? 0 : (cur + (cmd == 'chat+1' ? 1 : -1)).clamp(0, list.length - 1);
      store.openOnDesktop(list[to].id);
    }
  }

  void _inzoChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    Inzo.I.removeListener(_inzoChanged);
    InzoNet.I.removeListener(_inzoChanged);
    _deskStore?.deskCommand.removeListener(_desk);
    _pages.dispose();
    _tabScroll.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _openSearch() {
    if (_searchOpen) {
      _searchFocus.requestFocus();
      return;
    }
    HapticFeedback.lightImpact();
    setState(() => _searchOpen = true);
    Future<void>.delayed(const Duration(milliseconds: 280), () {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _closeSearch() {
    _searchCtrl.clear();
    _searchFocus.unfocus();
    setState(() {
      _query = '';
      _searchOpen = false;
    });
  }

  /// Search shows when you pull the list down a little (a long pull refreshes);
  /// scrolling on hides an empty search.
  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || n.depth > 1) return false;
    _foldBy(n);
    if (!_searchOpen && !_selecting && n is ScrollUpdateNotification && n.dragDetails != null && n.metrics.pixels < -28) {
      HapticFeedback.selectionClick();
      setState(() => _searchOpen = true);
    } else if (!_searchOpen && !_selecting && n is OverscrollNotification && n.dragDetails != null && n.overscroll < -4) {
      // Android (no bounce): the pull shows up as overscroll
      HapticFeedback.selectionClick();
      setState(() => _searchOpen = true);
    }
    if (_searchOpen && _query.isEmpty && !_searchFocus.hasFocus && n is ScrollUpdateNotification && n.metrics.pixels > 80) {
      setState(() => _searchOpen = false);
    }
    // near the end: older Instagram / WhatsApp chats come in (the list loads lazily)
    if (n is ScrollUpdateNotification && n.metrics.extentAfter < 900 && SocialAdapter.anyMore) {
      unawaited(SocialAdapter.loadMoreAll());
    }
    return false;
  }

  void _open(Widget page) {
    if (page is ChatScreen && MediaQuery.sizeOf(context).width >= 900) {
      context.store.openOnDesktop(page.conversationId);
      return;
    }
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => page));
  }

  /// This customer has an order waiting for payment.
  static bool _owes(AppState store, Conversation c) => c.isPrivate && store.ordersOf(c.customerId).any((o) => o.status == OrderStatus.pending);

  List<Conversation> _list(AppState store, String filter) {
    final hideSamples = !store.settings.showSamples && store.hub.adapterFor(Channel.tg).isLive;
    final q = searchKey(_query);
    return store.sortedConversations.where((c) {
      bool ok;
      if (filter == 'all') {
        ok = true;
      } else if (filter == 'waiting') {
        ok = store.needsYou(c);
      } else if (filter == 'unpaid') {
        ok = _owes(store, c);
      } else if (filter == 'today') {
        final n = DateTime.now();
        ok = !c.lastAt.isBefore(DateTime(n.year, n.month, n.day));
      } else if (filter == 'mine') {
        ok = c.assignee == store.myId;
      } else if (filter == 'free') {
        ok = c.assignee == null && store.needsYou(c);
      } else if (filter.startsWith('f:')) {
        final f = store.folders.where((x) => 'f:${x.id}' == filter);
        ok = f.isNotEmpty && store.inFolder(f.first, c);
      } else {
        ok = c.channel.id == filter;
      }
      if (!ok) return false;
      // a member who sees only their own chats: theirs and the free ones
      if (!store.can(Perm.allChats) && c.assignee != null && c.assignee != store.myId) return false;
      if (hideSamples && !c.id.contains(':')) return false;
      if (q.isEmpty) return true;
      final cust = store.customer(c.customerId);
      if (searchKey(cust.name).contains(q) || searchKey(cust.nameEn).contains(q) || searchKey(cust.handle ?? '').contains(q.replaceFirst('@', ''))) return true;
      // the box says «سفارش» too: the order's number, what's in it, its tracking code; the phone
      final digits = q.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.length >= 4 && store.can(Perm.customerPhone) && searchKey(cust.phone).replaceAll(RegExp(r'[^0-9]'), '').contains(digits.replaceFirst(RegExp(r'^0'), ''))) return true;
      if (!store.settings.personal &&
          c.isPrivate &&
          store.ordersOf(c.customerId).any((o) =>
              (digits.isNotEmpty && digits == '${o.number}') ||
              (digits.length >= 4 && o.tracking.contains(digits)) ||
              o.items.any((i) => searchKey(i.show(true)).contains(q) || searchKey(i.show(false)).contains(q)))) {
        return true;
      }
      return c.messages.any((m) => _keyOf(m).contains(q));
    }).toList();
  }

  /// A message's words for searching, worked out once (thousands of messages per keystroke).
  static final _keys = Expando<(String, String)>();
  static String _keyOf(Message m) {
    final raw = '${m.text} ${m.textEn ?? ''}';
    final k = _keys[m];
    if (k != null && k.$1 == raw) return k.$2;
    final v = searchKey(raw);
    _keys[m] = (raw, v);
    return v;
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return Scaffold(
      backgroundColor: C.canvas,
      body: Stack(children: [
        SafeArea(
          bottom: false,
          child: Column(children: [
            _selecting
                ? _header(store)
                : ValueListenableBuilder<double>(
                    valueListenable: _fold,
                    child: _header(store),
                    builder: (context, f, child) => ClipRect(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        heightFactor: 1 - f * 0.86,
                        child: Opacity(opacity: (1 - f * 1.35).clamp(0.0, 1.0), child: Transform.scale(scale: 1 - 0.14 * f, child: child)),
                      ),
                    ),
                  ),
            _summaryLine(store),
            _search(),
            _tabs(store),
            const InboxMiniPlayer(),
            Expanded(
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: PageView.builder(
                  controller: _pages,
                  onPageChanged: (i) {
                    HapticFeedback.selectionClick();
                    _fold.value = 0;
                    _revealTab(i);
                  },
                  itemCount: _filters(store).length,
                  itemBuilder: (context, i) => _page(store, _filters(store)[i]),
                ),
              ),
            ),
          ]),
        ),
        if (_selecting) _selectionBar(store),
      ]),
    );
  }

  final _orders = <String, RowOrder>{};

  // ── NX7 (22-12): the header folds away with the scroll (0 = open, 1 = folded) and comes back
  // as soon as you scroll up ──
  final _fold = ValueNotifier<double>(0);

  void _foldBy(ScrollNotification n) {
    if (_selecting || _searchOpen || MediaQuery.sizeOf(context).width >= 900) {
      _fold.value = 0;
      return;
    }
    if (n is! ScrollUpdateNotification) return;
    final d = n.scrollDelta ?? 0, m = n.metrics;
    const range = 110.0;
    // a short list never folds (the extra room would push it back and forth)
    if (m.maxScrollExtent + _headH * _fold.value < range + 120) {
      if (_fold.value != 0) _fold.value = 0;
      return;
    }
    if (m.pixels <= 0) {
      _fold.value = 0;
    } else if (m.pixels < m.maxScrollExtent) {
      _fold.value = (_fold.value + d / range).clamp(0.0, (m.pixels / range).clamp(0.0, 1.0)).toDouble();
    }
  }

  static const _headH = 56.0;

  final _tabKeys = <int, GlobalKey>{};

  /// Scrolls the tab strip so the tab you swiped to is in view (centred when possible).
  void _revealTab(int i) {
    final ctx = _tabKeys[i]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, alignment: 0.5, duration: Duration(milliseconds: 320), curve: Curves.easeOutCubic);
    } else if (_tabScroll.hasClients) {
      final target = (i * 72.0 - 120).clamp(0.0, _tabScroll.position.maxScrollExtent);
      _tabScroll.animateTo(target, duration: Duration(milliseconds: 320), curve: Curves.easeOutCubic);
    }
  }

  Widget _page(AppState store, String filter) {
    // Instagram (connected, business): Direct · Comments · Analytics + «مدیریت پیج»
    if (filter == 'ig' && !store.settings.personal && store.socialFor(Channel.ig) != null && Server.on('instagram')) {
      return InstagramTab(dms: (pad, head) => _chatList(store, filter, bottom: pad, extraHead: head));
    }
    return _chatList(store, filter);
  }

  Widget _chatList(AppState store, String filter, {double? bottom, List<Widget> extraHead = const []}) {
    final list = _list(store, filter);
    final archived = store.archivedConversations;
    final socialCh = filter == 'ig' ? Channel.ig : (filter == 'wa' ? Channel.wa : null);
    final socialSyncing = socialCh != null && (store.socialFor(socialCh)?.syncing ?? false);
    final head = <Widget>[
      if (_query.isEmpty) ...extraHead,
      if (filter == 'all' && _query.isEmpty && !_selecting && store.isDemo) const _DemoBanner(key: ValueKey('demo')),
      if (filter == 'waiting' && _query.isEmpty && !_selecting && list.where((c) => c.isPrivate).length >= 2 && !store.settings.aiOff && store.can(Perm.reply))
        _DraftAllCard(key: const ValueKey('draftall'), chats: list.where((c) => c.isPrivate).toList()),
      if (filter == 'all' && _query.isEmpty && !_selecting) const TeamInviteCard(key: ValueKey('invite')),
      if (_query.isEmpty && !_selecting) const NoticeBar(key: ValueKey('notice')),
      if (filter == 'all' && _query.isEmpty && !_selecting) const SyncBanner(key: ValueKey('sync')),
      if (filter == 'all' && _query.isEmpty && !_selecting) const HealthBanner(key: ValueKey('health')),
      if (filter == 'all' && _query.isEmpty && !_selecting && !store.settings.personal && store.settings.radarOn) const TodayLine(key: ValueKey('today')),
      if (filter == 'all' && _query.isEmpty && !_selecting && !store.settings.personal) const NudgeLine(key: ValueKey('nudge')),
      if (filter == 'all' && _query.isEmpty && !_selecting && !store.settings.personal && store.can(Perm.automation)) const NextBoundCard(key: ValueKey('next-bound'), margin: EdgeInsets.fromLTRB(12, 6, 12, 2)),
      if (filter == 'all' && _query.isEmpty && !_selecting && !store.settings.personal && store.can(Perm.settings)) const SetupCard(key: ValueKey('setup')),
      // «امروز» has today's follow-ups; without it they stay here
      if (filter == 'all' && _query.isEmpty && (store.settings.personal || !store.settings.radarOn)) ..._followUps(store),
      if (list.isEmpty && (filter == 'tg' || filter == 'all') && _tgLoading(store))
        for (var i = 0; i < 7; i++) SkeletonRow()
      else if (list.isEmpty && socialSyncing)
        for (var i = 0; i < 7; i++) SkeletonRow()
      else if (list.isEmpty && socialCh != null && _query.isEmpty && store.socialFor(socialCh) == null)
        ConnectChannelCard(channel: socialCh)
      else if (list.isEmpty && filter == 'all' && _query.isEmpty && store.conversations.isEmpty)
        _ConnectFirst()
      else if (list.isEmpty)
        _query.trim().isNotEmpty
            ? EmptyState(
                icon: Icons.search_off_rounded,
                title: context.tr('پیدا نشد', 'Not found'),
                body: store.settings.personal
                    ? context.tr('اسم، آیدی یا چند کلمه از پیام رو بنویس.', 'Try a name, @id or a few words of a message.')
                    : context.tr('اسم، آیدی، شماره‌ی سفارش یا چند کلمه از پیام رو بنویس.', 'Try a name, @id, an order number or a few words of a message.'),
              )
            : filter == 'waiting'
                ? EmptyState(
                    icon: Icons.check_circle_outline_rounded,
                    title: context.tr('کسی منتظر نیست', 'Nobody is waiting'),
                    body: context.tr('همه جواب گرفتن. پیام تازه بیاد، اینجا می‌بینیش.', 'Everyone has a reply. New messages show up here.'),
                  )
                : EmptyState(
                    icon: Icons.inbox_outlined,
                    title: context.tr('اینجا خالیه', 'Nothing here'),
                    body: context.tr('هنوز گفتگویی تو این بخش نیست.', 'No chats in this tab yet.'),
                  ),
    ];
    final tail = <Widget>[
      // Instagram doesn't hand message requests to apps: say where they are
      if (filter == 'ig' && list.isNotEmpty && _query.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 4),
          child: AutoText(
            context.tr('پیام‌های پوشه‌ی «درخواست‌ها» (Requests) رو اینستاگرام به برنامه‌ها نمی‌ده؛ اول تو خود اینستاگرام قبولشون کن تا اینجا بیان.',
                'Instagram does not give apps your message requests — accept them in Instagram and they appear here.'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: C.sub, height: 1.6),
          ),
        ),
      if (filter == 'all' && archived.isNotEmpty && _query.isEmpty)
        Tap(
          scale: 0.98,
          onTap: () => _open(ArchivedScreen()),
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Row(children: [
              Icon(Icons.archive_outlined, size: 20, color: C.sub),
              SizedBox(width: 10),
              Expanded(
                child: AutoText(context.tr('آرشیو', 'Archived'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.sub2)),
              ),
              AutoText(num2(archived.length, store.isFa), style: TextStyle(fontSize: 13, color: C.sub)),
            ]),
          ),
        ),
    ];
    // INZO and the shop-to-shop chats sit among the chats by the time of their last message (All tab only)
    final extras = <(DateTime, Widget)>[];
    if (filter == 'all' && _query.isEmpty && !_selecting) {
      if (Inzo.I.visible && list.isNotEmpty) extras.add((Inzo.I.lastAt, const InzoRow(key: ValueKey('inzo'))));
      if (!store.settings.personal) {
        for (final l in InzoNet.I.chats) {
          extras.add((InzoNet.I.last(l.id)?.at ?? l.at, NetRow(key: ValueKey('net${l.id}'), link: l)));
        }
      }
    }
    // where each goes: before the first (unpinned) chat that is older
    final slots = <int, List<Widget>>{};
    for (final e in extras..sort((a, b) => b.$1.compareTo(a.$1))) {
      var at = list.indexWhere((c) => !c.pinned && c.lastAt.isBefore(e.$1));
      if (at < 0) at = list.length;
      (slots[at] ??= []).add(e.$2);
    }
    // the rows in order: a chat (int index in list) or one of the extras (Widget)
    final rows = <Object>[];
    for (var k = 0; k <= list.length; k++) {
      rows.addAll(slots[k] ?? const <Widget>[]);
      if (k < list.length) rows.add(k);
    }
    // NX6: rows glide to their new places when the order changes
    final order = _orders.putIfAbsent(filter, RowOrder.new);
    if (_query.isEmpty && !_selecting) order.update([for (final r in rows) r is int ? list[r].id : 'x${(r as Widget).key}']);
    // Lazy list: only the rows on screen are built (1000+ chats no longer build at once).
    // Pull down to refresh (like Instagram).
    return AsstRows(
      prefix: 'chat:',
      ids: () => [for (final c in list) c.id],
      child: RefreshIndicator.adaptive(
      edgeOffset: 0,
      displacement: 30,
      onRefresh: () {
        HapticFeedback.mediumImpact();
        return store.pullRefresh(filter);
      },
      child: ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      padding: EdgeInsets.only(top: 2, bottom: bottom ?? GlassTabBar.reserved),
      itemCount: head.length + rows.length + tail.length,
      itemBuilder: (context, i) {
        if (i < head.length) return head[i];
        final j = i - head.length;
        if (j >= rows.length) return tail[j - rows.length];
        final r = rows[j];
        if (r is Widget) return r;
        final c = list[r as int];
        final row = ConversationRow(
          key: ValueKey(c.id),
          conv: c,
          hideBadge: filter == c.channel.id,
          selecting: _selecting,
          selected: _selected.contains(c.id),
          onTap: _selecting
              ? () => _toggleSelect(c.id)
              : () {
                  store.markRead(c);
                  _open(ChatScreen(conversationId: c.id));
                },
        );
        if (_selecting) return row;
        return RowMove(
          key: ValueKey('mv-${c.id}'),
          order: order,
          id: c.id,
          height: _RowBody.heightOf(context),
          child: !store.settings.chatSwipe ? row : ChatSwipe(key: ValueKey('sw-${c.id}'), actions: _swipeActions(store, c), child: row),
        );
      },
    ),
    ),
    );
  }

  void _snack(String text, VoidCallback undo) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: AutoText(text),
        behavior: SnackBarBehavior.floating,
        backgroundColor: C.dark ? const Color(0xFF2C2A33) : C.ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(label: context.tr('برگردون', 'Undo'), textColor: const Color(0xFFB9AEFF), onPressed: undo),
      ));
  }

  /// Buttons behind a chat row, from the edge inward (grab the profile photo and drag).
  List<SwipeAct> _swipeActions(AppState store, Conversation c) {
    final fa = store.isFa;
    final wait = store.needsYou(c) ? store.waitKey(c) : null;
    return [
      SwipeAct(
        icon: Icons.archive_rounded,
        label: fa ? 'آرشیو' : 'Archive',
        color: const Color(0xFF6E6E76),
        onTap: () {
          store.toggleArchive(c);
          _snack(context.tr('به آرشیو رفت', 'Archived'), () {
            if (c.archived) store.toggleArchive(c);
          });
        },
      ),
      // U1: someone waiting who can wait until tomorrow (a new message from them brings it back)
      if (wait != null)
        SwipeAct(
          icon: Icons.wb_twilight_rounded,
          label: fa ? 'فردا' : 'Tomorrow',
          color: const Color(0xFFB86E00),
          onTap: () {
            store.snoozeRadar(wait);
            _snack(context.tr('تا فردا صبح کنار رفت', 'Put aside until tomorrow'), () => store.unsnoozeRadar(wait));
          },
        )
      else
        SwipeAct(
          icon: c.muted ? Icons.notifications_active_rounded : Icons.notifications_off_rounded,
          label: c.muted ? (fa ? 'صدادار' : 'Unmute') : (fa ? 'بی‌صدا' : 'Mute'),
          color: const Color(0xFFB86E00),
          onTap: () => store.toggleMute(c),
        ),
      SwipeAct(
        icon: c.pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
        label: c.pinned ? (fa ? 'برداشتن پین' : 'Unpin') : (fa ? 'پین' : 'Pin'),
        color: const Color(0xFF34C759),
        onTap: () => store.togglePin(c),
      ),
      SwipeAct(
        icon: c.unread > 0 ? Icons.mark_chat_read_rounded : Icons.mark_chat_unread_rounded,
        label: c.unread > 0 ? (fa ? 'خوانده شد' : 'Read') : (fa ? 'خوانده نشده' : 'Unread'),
        color: const Color(0xFF0A84FF),
        onTap: () {
          if (c.unread > 0) {
            store.markRead(c);
          } else {
            store.setUnread(c, true);
          }
        },
      ),
    ];
  }

  void _ghostSheet(AppState store) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final s = store.settings;
        Widget row(Widget lead, String title, bool v, void Function(bool) on) => Tap(
              scale: 0.99,
              onTap: () {
                on(!v);
                set(() {});
              },
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                child: Row(children: [
                  SizedBox(width: 26, child: Center(child: lead)),
                  SizedBox(width: 14),
                  Expanded(child: AutoText(title, style: TextStyle(fontSize: 16, color: C.ink))),
                  OiSwitch(value: v),
                ]),
              ),
            );
        return SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(height: 10),
            Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3)))),
            Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 4),
              child: Row(children: [
                Icon(Icons.visibility_off_outlined, color: C.ink, size: 22),
                SizedBox(width: 10),
                AutoText(context.tr('حالت روح', 'Ghost mode'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: C.ink)),
              ]),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: AutoText(
                context.tr('پیام‌ها رو بخون بدون اینکه طرف مقابل «دیده شد» ببینه. اگه جواب بدی، پیام‌های قبلی خودبه‌خود دیده‌شده حساب می‌شن.',
                    'Read messages without sending "seen". Replying marks earlier messages as seen.'),
                style: TextStyle(fontSize: 14, color: C.sub, height: 1.55),
              ),
            ),
            for (final ch in Channel.core)
              row(
                BrandIcon(channel: ch, size: 20),
                context.isFa ? ch.nameFa : ch.nameEn,
                switch (ch) { Channel.tg => s.ghostTg, Channel.ig => s.ghostIg, Channel.wa => s.ghostWa, _ => false },
                (v) => store.updateSettings((x) {
                  switch (ch) {
                    case Channel.tg:
                      x.ghostTg = v;
                    case Channel.ig:
                      x.ghostIg = v;
                    case Channel.wa:
                      x.ghostWa = v;
                    default:
                      break;
                  }
                }),
              ),
            Divider(height: 16, color: C.line),
            row(Icon(Icons.wifi_off_rounded, size: 20, color: C.text2), context.tr('مخفی کردن «آنلاین» در تلگرام', 'Hide "online" on Telegram'), s.ghostHideOnline, (v) {
              store.updateSettings((x) => x.ghostHideOnline = v);
              TelegramService.I.hideOnline = v;
              TelegramService.I.applyOnline();
            }),
            SizedBox(height: 12),
          ]),
        );
      }),
    );
  }

  List<Widget> _followUps(AppState store) {
    final soon = DateTime.now().add(Duration(hours: 12));
    final due = store.sortedConversations.where((c) => c.followUp != null && c.followUp!.isBefore(soon)).toList();
    if (due.isEmpty) return [];
    return [
      Padding(
        padding: EdgeInsetsDirectional.fromSTEB(20, 14, 20, 2),
        child: Row(children: [
          Icon(Icons.event_repeat_rounded, size: 16, color: C.amberText),
          SizedBox(width: 6),
          AutoText(context.tr('پیگیری‌های امروز', "Today's follow-ups"), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.amberText)),
        ]),
      ),
      for (final c in due)
        ConversationRow(
          key: ValueKey('fu-${c.id}'),
          conv: c,
          onTap: () {
            store.markRead(c);
            _open(ChatScreen(conversationId: c.id));
          },
        ),
      Padding(
        padding: EdgeInsets.fromLTRB(20, 10, 20, 2),
        child: AutoText(context.tr('همه‌ی گفتگوها', 'All chats'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.sub)),
      ),
    ];
  }

  Widget _header(AppState store) {
    if (_selecting) {
      // only what this tab shows (not every chat in every app)
      final filters = _filters(store);
      final i = _pages.hasClients && _pages.position.haveDimensions ? (_pages.page ?? 0).round().clamp(0, filters.length - 1) : 0;
      final all = _list(store, filters[i]);
      return Padding(
        padding: EdgeInsetsDirectional.fromSTEB(16, 12, 12, 6),
        child: Row(children: [
          Tap(
            onTap: () => setState(() {
              if (all.isNotEmpty && all.every((c) => _selected.contains(c.id))) {
                _selected.clear();
              } else {
                _selected
                  ..clear()
                  ..addAll(all.map((c) => c.id));
              }
            }),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: AutoText(all.isNotEmpty && all.every((c) => _selected.contains(c.id)) ? context.tr('هیچ‌کدام', 'Deselect all') : context.tr('انتخاب همه', 'Select all'),
                  style: TextStyle(fontSize: 16, color: C.accent)),
            ),
          ),
          Expanded(
            child: Center(
              child: AutoText(context.tr('${num2(_selected.length, true)} انتخاب‌شده', '${_selected.length} selected'),
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: C.ink)),
            ),
          ),
          Tap(
            onTap: _endSelect,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              child: AutoText(context.tr('تمام', 'Done'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.accent)),
            ),
          ),
        ]),
      );
    }
    final st = store.settings;
    final ghostOn = st.ghostTg || st.ghostIg || st.ghostWa || st.ghostHideOnline;
    // U1 (22-12): search · the logo · one «more» — the rest is behind it, each with its own name
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: Stack(alignment: Alignment.center, children: [
        Positioned(
          left: 10,
          top: 0,
          bottom: 0,
          child: Center(
            child: _HeaderIcon(icon: Icons.search_rounded, label: context.tr('جستجو', 'Search'), onTap: () => _searchOpen ? _closeSearch() : _openSearch()),
          ),
        ),
        // "inzo" with the connection dot on its last letter (green flash / yellow / red)
        CompanionLogo(store: store),
        Positioned(
          right: 10,
          top: 0,
          bottom: 0,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            // on = it changes what others see, so it stays in sight
            if (ghostOn) _HeaderIcon(icon: Icons.visibility_off_rounded, label: context.tr('حالت روح روشنه', 'Ghost mode is on'), tint: true, onTap: () => _ghostSheet(store)),
            Builder(builder: (ctx) => _HeaderIcon(icon: Icons.more_horiz_rounded, label: context.tr('بیشتر', 'More'), onTap: () => _more(ctx, store))),
          ]),
        ),
      ]),
    );
  }

  Future<void> _more(BuildContext anchor, AppState store) async {
    final box = anchor.findRenderObject() as RenderBox?;
    final at = box == null ? Offset.zero : box.localToGlobal(Offset(box.size.width, box.size.height));
    final w = MediaQuery.sizeOf(context).width;
    PopupMenuItem<String> item(String id, IconData icon, String label, {bool on = false}) => PopupMenuItem(
          value: id,
          height: 48,
          child: Row(children: [
            Icon(icon, size: 21, color: on ? C.accent : C.ink),
            const SizedBox(width: 14),
            Expanded(child: AutoText(label, style: TextStyle(fontSize: 15, color: on ? C.accent : C.ink))),
          ]),
        );
    final st = store.settings;
    final picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx - 1, at.dy + 2, w - at.dx, 0),
      color: C.card,
      constraints: const BoxConstraints(minWidth: 220),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      items: [
        item('select', Icons.checklist_rounded, context.tr('انتخاب چندتایی', 'Select chats')),
        item('ghost', Icons.visibility_off_outlined, context.tr('حالت روح', 'Ghost mode'), on: st.ghostTg || st.ghostIg || st.ghostWa || st.ghostHideOnline),
        for (final (id, f, e) in _extras(store))
          item('x:$id', switch (id) { 'unpaid' => Icons.receipt_long_rounded, 'today' => Icons.today_rounded, _ => Icons.support_agent_rounded },
              switch (id) { 'today' => context.tr('پیام‌های امروز', 'Today’s messages'), _ => store.isFa ? f : e }, on: _extra == id),
        if (st.appLock) item('lock', Icons.lock_outline_rounded, context.tr('قفل کن', 'Lock now')),
      ],
    );
    if (picked == null || !mounted) return;
    HapticFeedback.selectionClick();
    switch (picked) {
      case 'select':
        setState(() => _selecting = true);
      case 'ghost':
        _ghostSheet(store);
      case 'lock':
        store.lockNow();
      default:
        _showExtra(picked.substring(2));
    }
  }

  void _showExtra(String id) {
    setState(() => _extra = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pages.hasClients) return;
      final i = _filters(context.store).indexOf(id);
      if (i >= 0) _goTab(i);
    });
  }

  /// One quiet line instead of the big summary card.
  Widget _summaryLine(AppState store) {
    if (_selecting) return SizedBox.shrink();
    // Like Telegram: while a channel is connecting / updating / offline, that is what this line says.
    return ListenableBuilder(
      listenable: ConnStatus.listenable(store),
      builder: (context, _) {
        final net = ConnStatus.overall(store);
        return AnimatedSize(
          duration: Motion.d(200),
          curve: Curves.easeOutCubic,
          alignment: AlignmentDirectional.topStart,
          child: AnimatedSwitcher(
            duration: Motion.d(260),
            switchInCurve: Curves.easeOutCubic,
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(position: Tween(begin: Offset(0, -0.25), end: Offset.zero).animate(a), child: c),
            ),
            child: (net.busy || net == Net.offline)
                ? StatusLine(
                    key: ValueKey('net'),
                    net: net,
                    fa: store.isFa,
                    onTap: () => _open(ProxyScreen()),
                  )
                : KeyedSubtree(key: ValueKey('sum'), child: _summary(store)),
          ),
        );
      },
    );
  }

  /// Only shown while Telegram is syncing; otherwise nothing (the header stays one line).
  Widget _summary(AppState store) {
    final fa = store.isFa;
    final tg = store.hub.adapterFor(Channel.tg);
    if (tg is TelegramAdapter && tg.syncing) {
      return Padding(
        padding: EdgeInsetsDirectional.fromSTEB(18, 0, 18, 4),
        child: Row(children: [
          SizedBox(width: 11, height: 11, child: CircularProgressIndicator(strokeWidth: 1.5, color: C.sub)),
          SizedBox(width: 7),
          AutoText(fa ? 'در حال بروزرسانی…' : 'Updating…', style: TextStyle(fontSize: 13, color: C.sub)),
        ]),
      );
    }
    return const SizedBox(width: double.infinity);
  }

  Widget _search() {
    // always there (like the chat apps); «انصراف» only while you're searching
    final open = _searchOpen || _query.isNotEmpty;
    return AnimatedSize(
      duration: Motion.d(260),
      curve: kEase,
      alignment: Alignment.topCenter,
      // hidden until you pull the list down a little (or tap the search icon)
      child: _selecting || !open
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
              child: Row(children: [
                Expanded(
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(20)),
                    child: Row(children: [
                      Icon(Icons.search_rounded, size: 20, color: C.sub),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
                          controller: _searchCtrl,
                          focusNode: _searchFocus,
                          onTap: () {
                            if (!_searchOpen) setState(() => _searchOpen = true);
                          },
                          textInputAction: TextInputAction.search,
                          onChanged: (v) => setState(() => _query = v),
                          style: TextStyle(fontSize: 16, color: C.ink),
                          decoration: InputDecoration(
                            isCollapsed: true,
                            border: InputBorder.none,
                            hintText: hintOf(context.store.settings.personal ? context.tr('جستجوی اسم یا پیام', 'Search names and messages') : context.tr('جستجوی مشتری، پیام، سفارش', 'Search customers, messages, orders')),
                            hintStyle: TextStyle(color: C.sub, fontSize: 16),
                          ),
                        )),
                      ),
                      if (_query.isNotEmpty)
                        Tap(
                          onTap: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                          child: Icon(Icons.cancel_rounded, size: 18, color: C.sub3),
                        ),
                    ]),
                  ),
                ),
                if (open)
                  Tap(
                    onTap: _closeSearch,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(start: 10, end: 4, top: 8, bottom: 8),
                      child: AutoText(context.tr('انصراف', 'Cancel'), style: TextStyle(fontSize: 16, color: C.accent)),
                    ),
                  ),
              ]),
            ),
    );
  }

  void _closeExtra() {
    HapticFeedback.selectionClick();
    setState(() => _extra = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pages.hasClients) _pages.jumpToPage(0);
    });
  }

  /// Folder tabs in their own floating capsule (like Telegram): the selected
  /// tab is a pill that follows your finger; counts sit inside the tabs.
  Widget _tabs(AppState store) {
    final fa = store.isFa;
    final waiting = store.sortedConversations.where(store.needsYou).length;
    final filters = _filters(store);
    // plain chips under the search (the chosen one filled with ink), not a capsule
    return Container(
      height: 38,
      margin: const EdgeInsets.fromLTRB(0, 0, 0, 6),
      child: AnimatedBuilder(
        animation: _pages,
        builder: (context, _) {
          final page = _pages.hasClients && _pages.position.haveDimensions ? (_pages.page ?? 0) : 0.0;
          return ListView(
            controller: _tabScroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (var i = 0; i < filters.length; i++)
                AsstTarget(id: 'tab:${filters[i]}', child: Builder(key: _tabKeys.putIfAbsent(i, () => GlobalKey()), builder: (context) {
                  final id = filters[i];
                  final w = (1 - (page - i).abs()).clamp(0.0, 1.0);
                  final textColor = Color.lerp(C.ink, C.canvas, w)!;
                  Channel? ch;
                  if (const ['ig', 'wa', 'tg', 'bl', 'rb', 'et'].contains(id)) ch = Channel.byId(id);
                  Widget counter(int n) => Container(
                        height: 17,
                        constraints: const BoxConstraints(minWidth: 17),
                        padding: EdgeInsets.symmetric(horizontal: n > 9 ? 5 : 0),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: C.accentFill, borderRadius: BorderRadius.circular(10)),
                        child: Text(countText(n, fa),
                            textDirection: TextDirection.ltr,
                            style: const TextStyle(fontSize: 12, height: 1.1, fontWeight: FontWeight.w700, color: Colors.white)),
                      );
                  Widget label;
                  if (ch != null) {
                    final unreadCh = store.conversations.where((c) => c.channel == ch && !c.archived && c.unread > 0 && !c.muted).length;
                    label = Row(mainAxisSize: MainAxisSize.min, children: [
                      Stack(clipBehavior: Clip.none, children: [
                        BrandIcon(channel: ch, size: 16, color: Color.lerp(C.sub, C.canvas, w)),
                        // this channel's own connection dot
                        PositionedDirectional(
                          end: -6,
                          top: -5,
                          child: ListenableBuilder(
                            listenable: ConnStatus.listenable(store),
                            builder: (_, __) => StatusDot(net: ConnStatus.of(store, ch!), size: 7, ring: Color.lerp(C.card, C.ink, w)!),
                          ),
                        ),
                      ]),
                      const SizedBox(width: 9),
                      AutoText(fa ? ch.nameFa : ch.nameEn, style: TextStyle(fontSize: 14, fontWeight: w > 0.5 ? FontWeight.w600 : FontWeight.w500, color: textColor, letterSpacing: -0.1)),
                      // 0.75: no big numbers on the messenger tabs — a quiet dot says «something new»
                      if (unreadCh > 0) ...[const SizedBox(width: 7), Container(width: 7, height: 7, decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle))],
                    ]);
                  } else {
                    final text = switch (id) {
                      'all' => context.tr('همه', 'All'),
                      'waiting' => context.tr('منتظر تو', 'Needs you'),
                      'unpaid' => context.tr('پرداخت‌نشده', 'Unpaid'),
                      'today' => context.tr('امروز', 'Today'),
                      'mine' => context.tr('چت‌های من', 'My chats'),
                      'free' => context.tr('منتظر اپراتور', 'Unassigned'),
                      _ => store.folders.firstWhere((f) => 'f:${f.id}' == id, orElse: () => ChatFolder(id: '', name: '')).name,
                    };
                    label = Row(mainAxisSize: MainAxisSize.min, children: [
                      AutoText(text, style: TextStyle(fontSize: 14, fontWeight: w > 0.5 ? FontWeight.w600 : FontWeight.w500, color: textColor, letterSpacing: -0.1)),
                      if (id == 'waiting' && waiting > 0) ...[
                        const SizedBox(width: 6),
                        Container(
                          height: 18,
                          constraints: const BoxConstraints(minWidth: 18),
                          padding: EdgeInsets.symmetric(horizontal: waiting > 9 ? 5 : 0),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: const Color(0xFFB86E00), borderRadius: BorderRadius.circular(10)),
                          child: Text(countText(waiting, fa), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12, height: 1.1, fontWeight: FontWeight.w700, color: Colors.white)),
                        ),
                      ],
                      if (id == _extra) ...[
                        const SizedBox(width: 4),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _closeExtra(),
                          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8), child: Icon(Icons.close_rounded, size: 16, color: textColor)),
                        ),
                      ],
                    ]);
                  }
                  return Tap(
                    scale: 0.94,
                    label: ch == null ? null : (fa ? ch.nameFa : ch.nameEn),
                    onTap: () => _goTab(i),
                    // hold an app's chip: connect / sign out of it right here
                    onLongPress: ch == null
                        ? null
                        : () {
                            HapticFeedback.mediumImpact();
                            openChannelConnect(context, ch!);
                          },
                    child: Container(
                      margin: const EdgeInsetsDirectional.only(end: 6),
                      padding: EdgeInsets.symmetric(horizontal: ch == null ? 12 : 13),
                      decoration: BoxDecoration(
                        color: Color.lerp(C.card, C.ink, w),
                        borderRadius: BorderRadius.circular(19),
                        border: Border.all(color: Color.lerp(C.edge, C.ink, w)!),
                      ),
                      child: Center(child: label),
                    ),
                  );
                })),
              // connect another app (or manage the connected ones) without going to Settings
              Tap(
                scale: 0.9,
                label: context.tr('برنامه‌های وصل‌شده', 'Connected apps'),
                onTap: () => pushPage(context, const ConnectedAppsPage()),
                child: Container(
                  width: 38,
                  decoration: BoxDecoration(color: C.card, shape: BoxShape.circle, border: Border.all(color: C.edge)),
                  child: Center(child: Icon(Icons.add_rounded, size: 18, color: C.sub)),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// One conversation in a list. Long-press: peek into the chat + actions.
class ConversationRow extends StatefulWidget {
  ConversationRow({super.key, required this.conv, required this.onTap, this.selecting = false, this.selected = false, this.hideBadge = false});

  final bool selecting;
  final bool selected;
  /// In a channel's own tab: no channel badge on the avatar.
  final bool hideBadge;

  final Conversation conv;
  final VoidCallback onTap;

  @override
  State<ConversationRow> createState() => _ConversationRowState();
}

class _ConversationRowState extends State<ConversationRow> {
  final _key = GlobalKey();
  bool _hover = false;

  void _peek() {
    final store = context.store;
    final fa = store.isFa;
    final conv = widget.conv;
    final ch = conv.channel;
    final cust = store.customer(conv.customerId);
    final origin = rectOf(_key);
    if (origin == null) return;
    final msgs = conv.messages.reversed.take(30).toList();

    showChatPeek(
      context,
      origin: origin,
      onOpen: widget.onTap,
      header: Padding(
        padding: EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(children: [
          Avatar(customer: cust, channel: ch, size: 38),
          SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(cust.show(fa), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              AutoText(fa ? ch.nameFa : ch.nameEn, style: TextStyle(fontSize: 13, color: C.sub)),
            ]),
          ),
        ]),
      ),
      body: ListView.builder(
        reverse: true,
        padding: EdgeInsets.fromLTRB(8, 8, 8, 8),
        itemCount: msgs.length,
        itemBuilder: (_, i) => Padding(
          padding: EdgeInsets.only(bottom: 4),
          child: MessageBubble(conv: conv, message: msgs[i], preview: true),
        ),
      ),
      actions: [
        MenuAction(
          icon: conv.pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
          label: conv.pinned ? context.tr('برداشتن پین', 'Unpin') : context.tr('پین کردن', 'Pin'),
          onTap: () => store.togglePin(conv),
        ),
        MenuAction(
          icon: conv.unread > 0 ? Icons.mark_chat_read_outlined : Icons.mark_chat_unread_outlined,
          label: conv.unread > 0 ? context.tr('خوانده شد', 'Mark as read') : context.tr('خوانده‌نشده', 'Mark as unread'),
          onTap: () => store.setUnread(conv, conv.unread == 0),
        ),
        MenuAction(
          icon: conv.muted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined,
          label: conv.muted ? context.tr('صدادار کردن', 'Unmute') : context.tr('بی‌صدا', 'Mute'),
          onTap: () => store.toggleMute(conv),
        ),
        MenuAction(
          icon: conv.archived ? Icons.unarchive_outlined : Icons.archive_outlined,
          label: conv.archived ? context.tr('خروج از آرشیو', 'Unarchive') : context.tr('آرشیو', 'Archive'),
          onTap: () => store.toggleArchive(conv),
        ),
        if (conv.isPrivate && !store.settings.personal)
          MenuAction(
            icon: conv.personal ? Icons.storefront_outlined : Icons.favorite_border_rounded,
            label: conv.personal ? context.tr('مشتریه', 'It’s a customer') : context.tr('چت شخصیه (مشتری نیست)', 'Personal chat (not a customer)'),
            onTap: () => store.togglePersonal(conv),
          ),
        if (store.can(Perm.delete))
        MenuAction(
          icon: Icons.delete_outline_rounded,
          destructive: true,
          label: context.tr('حذف گفتگو', 'Delete chat'),
          onTap: () async {
            final ok = await showCupertinoDialog<bool>(
              context: context,
              builder: (ctx) => CupertinoAlertDialog(
                title: AutoText(context.tr('حذف گفتگو؟', 'Delete chat?')),
                content: AutoText(ch.canDeleteChat
                    ? context.tr('این گفتگو از تلگرام هم حذف می‌شه.', 'This chat is deleted from Telegram too.')
                    : (fa
                        ? 'فقط از اینزو حذف می‌شه؛ ${ch.nameFa} اجازه‌ی حذف گفتگو رو نمی‌ده و اونجا باقی می‌مونه.'
                        : 'Removed from Inzo only — ${ch.nameEn} does not allow deleting chats, so it stays there.')),
                actions: [
                  CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
                  CupertinoDialogAction(isDestructiveAction: true, child: AutoText(context.tr('حذف', 'Delete')), onPressed: () => Navigator.of(ctx).pop(true)),
                ],
              ),
            );
            if (ok == true) store.deleteConversation(conv);
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final conv = widget.conv;
    final tg = context.store.hub.adapterFor(Channel.tg);
    if (tg is TelegramAdapter) tg.ensurePhoto(conv);
    // a computer: the chat open next to the list is marked, and the row under the mouse lights up
    final open = context.store.desktopChatId == conv.id;
    final base = widget.selected || open ? C.accentSoft : (conv.pinned ? C.card : C.canvas);
    return AsstTarget(id: 'chat:${conv.id}', child: MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Tap(
      onTap: widget.onTap,
      scale: 0.985,
      child: GestureDetector(
        // D11: keep holding and slide onto the peek's actions, lift to pick
        onLongPressStart: widget.selecting ? null : (_) {
          MenuDrag.start();
          _peek();
        },
        onLongPressMoveUpdate: widget.selecting ? null : (d) => MenuDrag.move(d.globalPosition),
        onLongPressEnd: widget.selecting ? null : (_) => MenuDrag.release(),
        onSecondaryTap: widget.selecting ? null : _peek,
        child: PressSink(enabled: !widget.selecting, child: ColoredBox(
          key: _key,
          color: _hover && !open && !widget.selected ? Color.lerp(base, C.pressed, 0.5)! : base,
          child: Row(children: [
            AnimatedContainer(
              duration: Motion.d(260),
              curve: kEase,
              width: widget.selecting ? 40 : 0,
              child: widget.selecting
                  ? Padding(
                      padding: EdgeInsetsDirectional.only(start: 14),
                      child: AnimatedContainer(
                        duration: Duration(milliseconds: 160),
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: widget.selected ? C.accent : Colors.transparent,
                          border: Border.all(color: widget.selected ? C.accent : C.sub3, width: 2),
                        ),
                        child: widget.selected ? Icon(Icons.check_rounded, size: 14, color: Colors.white) : null,
                      ),
                    )
                  : null,
            ),
            Expanded(child: RowDim(id: conv.id, child: _RowBody(conv: conv, hideBadge: widget.hideBadge))),
          ]),
        )),
      ),
    ),
    ));
  }
}

/// A top-bar icon with a comfortable round touch area.
class _HeaderIcon extends StatelessWidget {
  const _HeaderIcon({required this.icon, required this.label, required this.onTap, this.tint = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool tint;

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        scale: 0.88,
        label: label,
        child: SizedBox(
          width: 46,
          height: 46,
          child: Center(
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: tint ? C.accentSoft : C.card, shape: BoxShape.circle, border: Border.all(color: tint ? Colors.transparent : C.edge)),
              child: Icon(icon, size: 21, color: tint ? C.accent : C.ink),
            ),
          ),
        ),
      );
}

/// Telegram is connected but its chats are still arriving.
bool _tgLoading(AppState store) {
  final a = store.hub.adapterFor(Channel.tg);
  return a is TelegramAdapter && (a.syncing || (a.isLive && !store.conversations.any((c) => c.id.startsWith('tg:'))));
}

/// When a real channel is connected, sample chats get a quiet "Sample" label.
bool _demoLabel(AppState store, Conversation c) => !c.id.contains(':') && store.hub.adapterFor(Channel.tg).isLive;

class _RowBody extends StatelessWidget {
  _RowBody({required this.conv, this.hideBadge = false});

  final Conversation conv;
  final bool hideBadge;

  // 0.75 (19-12): a little taller and easier to read
  static const double avatar = 52;
  static const double height = 74;

  /// Bigger text (Inzo's own size, or the phone's) gets a taller row instead of cut letters.
  static double heightOf(BuildContext context) => height * (MediaQuery.textScalerOf(context).scale(16) / 16).clamp(1.0, 1.35);

  /// Media previews get a quiet grey icon instead of an emoji, like Telegram.
  (IconData?, String) _preview(BuildContext context, Message last, bool fa) {
    String mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    String dur(int s) => s > 0 ? ' ${fa ? faDigits(mmss(s)) : mmss(s)}' : '';
    return switch (last.kind) {
      MsgKind.voice => (Icons.mic_rounded, '${context.tr('پیام صوتی', 'Voice message')}${dur(last.duration)}'),
      MsgKind.photo => (Icons.photo_camera_rounded, last.caption.isNotEmpty ? last.caption : context.tr('عکس', 'Photo')),
      MsgKind.video => (Icons.videocam_rounded, last.caption.isNotEmpty ? last.caption : context.tr('ویدیو', 'Video')),
      MsgKind.videoNote => (Icons.radio_button_checked_rounded, context.tr('ویدیو مسیج', 'Video message')),
      MsgKind.file => (Icons.insert_drive_file_rounded, last.fileName ?? last.text),
      MsgKind.audio => (Icons.music_note_rounded, last.title ?? last.fileName ?? context.tr('موزیک', 'Music')),
      MsgKind.sticker => (null, '${last.text} ${context.tr('استیکر', 'Sticker')}'),
      // something shared from Instagram: say what happened, with its icon
      _ when last.text == 'ریلز' => (Icons.movie_outlined, last.mine ? context.tr('ریلز فرستادی', 'You shared a reel') : context.tr('یه ریلز فرستاد', 'Shared a reel')),
      _ when last.text == 'پست' => (Icons.grid_view_rounded, last.mine ? context.tr('پست فرستادی', 'You shared a post') : context.tr('یه پست فرستاد', 'Shared a post')),
      _ when last.text == 'استوری' => (Icons.auto_stories_outlined, last.mine ? context.tr('استوری فرستادی', 'You shared a story') : context.tr('یه استوری فرستاد', 'Shared a story')),
      _ => (null, last.show(fa).replaceAll('\n', ' ')),
    };
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final cust = store.customer(conv.customerId);
    final last = conv.last;
    final name = cust.show(fa);
    IconData? icon;
    var preview = '';
    String? who;
    if (conv.typing) {
      preview = context.tr('در حال نوشتن…', 'typing…');
    } else if (last != null) {
      (icon, preview) = _preview(context, last, fa);
      // Groups say who wrote it; private chats don't need "You:" (the ticks say it).
      if (conv.kind == 'group' && last.mine && !last.service && last.kind != MsgKind.handoff) who = context.tr('شما', 'You');
      if (conv.kind == 'group' && !last.mine && !last.service && last.fromFirst != null) who = last.fromFirst;
    }
    final mineLast = last != null && last.mine && last.sender != Sender.bot && !last.service && conv.kind != 'saved';
    final pStyle = TextStyle(fontSize: 15, height: 1.3, color: conv.typing ? C.accent : (conv.unread > 0 ? C.ink.withAlpha(215) : C.preview), letterSpacing: -0.1, fontWeight: conv.unread > 0 ? FontWeight.w500 : FontWeight.w400);
    final dir = conv.typing ? null : previewDir(preview);
    final previewText = Text.rich(
      TextSpan(children: [
        if (who != null) TextSpan(text: '$who: ', style: TextStyle(color: C.ink.withAlpha(200))),
        if (icon != null)
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              // F36: a fixed gap on both sides — «ریلز» stuck to its icon in Persian
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Icon(icon, size: 16, color: C.preview),
            ),
          ),
        TextSpan(text: keepNumbers(preview)),
      ]),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textDirection: dir ?? Directionality.of(context),
      // every preview lines up on the same side, whatever its language
      textAlign: Directionality.of(context) == TextDirection.rtl ? TextAlign.right : TextAlign.left,
      style: pStyle,
    );

    // Telegram layout: avatar · (name / two-line preview) · trailing (ticks + time / badge)
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        // inside a channel's own tab the channel badge says nothing new
        RowNumber(id: conv.id, size: avatar, child: Avatar(customer: cust, channel: conv.kind == 'saved' || hideBadge ? null : conv.channel, size: avatar)),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            height: heightOf(context),
            padding: const EdgeInsetsDirectional.only(end: 14),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.rowLine, width: 0.5))),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                // name (+ muted / sample marks) takes the room; time always sits at the far end
                Expanded(
                  child: Row(children: [
                    Flexible(
                      child: AutoText(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textDirection: dirOf(name),
                          style: TextStyle(fontSize: 16, fontWeight: conv.unread > 0 ? FontWeight.w700 : FontWeight.w600, color: C.ink, letterSpacing: -0.2)),
                    ),
                    if (conv.muted) ...[const SizedBox(width: 4), Icon(Icons.volume_off_rounded, size: 13, color: C.sub3)],
                    if (_demoLabel(store, conv)) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: C.chip, borderRadius: BorderRadius.circular(6)),
                        child: AutoText(context.tr('نمونه', 'Sample'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: C.sub)),
                      ),
                    ],
                  ]),
                ),
                const SizedBox(width: 8),
                if (mineLast) ...[
                  Icon(
                    switch (last!.status) {
                      0 => Icons.schedule_rounded,
                      1 => Icons.done_rounded,
                      -1 => Icons.error_outline_rounded,
                      _ => Icons.done_all_rounded,
                    },
                    size: 14.5,
                    color: last!.status == -1 ? C.red : C.accent,
                  ),
                  const SizedBox(width: 3),
                ],
                AutoText(listTime(conv.lastAt, fa),
                    maxLines: 1,
                    style: TextStyle(fontSize: 13, color: conv.unread > 0 && !conv.muted ? C.accent : C.sub)),
              ]),
              const SizedBox(height: 3),
              SizedBox(
                height: MediaQuery.textScalerOf(context).scale(23).clamp(22.0, 32.0),
                child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                  Expanded(child: previewText),
                  const SizedBox(width: 8),
                  Padding(
                    padding: EdgeInsets.zero,
                    // one sign at a time: the unread count, else a quiet dot while it waits for you, else the pin
                    // 0.75: waiting for you is a clear tag (with how long), next to the unread count
                    child: store.needsYou(conv) && conv.kind != 'saved'
                        ? Row(mainAxisSize: MainAxisSize.min, children: [
                            _WaitTag(since: conv.lastAt, fa: fa),
                            if (conv.unread > 0) ...[const SizedBox(width: 6), UnreadBadge(count: conv.unread, muted: conv.muted)],
                          ])
                        : conv.unread > 0
                        ? UnreadBadge(count: conv.unread, muted: conv.muted)
                            : conv.pinned
                                ? Transform.rotate(angle: 0.7, child: Icon(Icons.push_pin_rounded, size: 14, color: C.sub3))
                                : const SizedBox.shrink(),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// F36 (22-12): how long a customer has waited, in plain words («۴۴ دقیقه»), no pill.
class _WaitTag extends StatelessWidget {
  const _WaitTag({required this.since, required this.fa});

  final DateTime since;
  final bool fa;

  @override
  Widget build(BuildContext context) {
    final fresh = DateTime.now().difference(since).inMinutes < 1;
    return Text(fresh ? (fa ? 'همین الان' : 'now') : ago(since, fa),
        maxLines: 1,
        semanticsLabel: fa ? 'منتظر جواب، ${ago(since, true)}' : 'waiting ${ago(since, false)}',
        textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.amberText, fontFamily: 'Vazirmatn', height: 1.2));
  }
}

/// Archived conversations.
class ArchivedScreen extends StatelessWidget {
  ArchivedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final list = store.archivedConversations;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: context.tr('آرشیو', 'Archived')),
          Expanded(
            child: list.isEmpty
                ? EmptyState(
                    icon: Icons.archive_outlined,
                    title: context.tr('آرشیو خالیه', 'Archive is empty'),
                    body: context.tr('روی هر گفتگو نگه دار و «آرشیو» رو بزن.', 'Long-press a chat and choose Archive.'),
                  )
                : ListView(children: [
                    for (final c in list)
                      ConversationRow(
                        key: ValueKey(c.id),
                        conv: c,
                        onTap: () {
                          store.markRead(c);
                          Navigator.of(context).push(CupertinoPageRoute(builder: (_) => ChatScreen(conversationId: c.id)));
                        },
                      ),
                  ]),
          ),
        ]),
      ),
    );
  }
}


/// Nothing connected yet: every app side by side, one tap each to connect.
class _ConnectFirst extends StatelessWidget {
  const _ConnectFirst();

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final apps = [Channel.tg, Channel.ig, Channel.wa].where((c) => !store.appsOff.contains(c.id)).toList();
    String sub(Channel ch) => switch (ch) {
          Channel.tg => context.tr('پیوی، گروه و کانال · با QR یا کد', 'Chats, groups and channels · QR or code'),
          Channel.ig => context.tr('پیج بیزنس یا کریتور · بدون دادن رمز', 'Business or creator page · no password'),
          Channel.wa => context.tr('واتس‌اپ بیزنس', 'WhatsApp Business'),
          _ => '',
        };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 40, 20, 40),
      child: Column(children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.8, end: 1),
          duration: const Duration(milliseconds: 600),
          curve: Curves.elasticOut,
          builder: (_, v, child) => Transform.scale(scale: v, child: child),
          child: Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(color: C.accent.withAlpha(28), shape: BoxShape.circle),
            child: Center(child: InzoMark(size: 46)),
          ),
        ),
        const SizedBox(height: 20),
        AutoText(context.tr('همه‌ی گفتگوهات، یکجا', 'All your chats, in one place'),
            textAlign: TextAlign.center, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: C.ink)),
        const SizedBox(height: 8),
        AutoText(store.settings.personal ? context.tr('برنامه‌هایی که ازشون پیام می‌گیری رو وصل کن.', 'Connect the apps you get messages on.') : context.tr('برنامه‌هایی که مشتری‌هات ازشون پیام می‌دن رو وصل کن.', 'Connect the apps your customers message you on.'),
            textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: C.sub, height: 1.7)),
        const SizedBox(height: 22),
        Container(
          decoration: squircle(color: C.card, radius: 20),
          child: Column(children: [
            for (var i = 0; i < apps.length; i++) ...[
              if (i > 0) Divider(height: 1, indent: 64, color: C.line),
              Tap(
                scale: 0.985,
                onTap: () => openChannelConnect(context, apps[i]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  child: Row(children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: squircle(color: apps[i].color, radius: 11),
                      child: Center(child: BrandIcon(channel: apps[i], size: 21, color: Colors.white)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        AutoText(fa ? apps[i].nameFa : apps[i].nameEn, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
                        const SizedBox(height: 2),
                        AutoText(sub(apps[i]), style: TextStyle(fontSize: 13, color: C.sub)),
                      ]),
                    ),
                    if (store.isConnected(apps[i]))
                      Icon(Icons.check_circle_rounded, size: 20, color: C.greenInk)
                    else
                      Container(
                        height: 30,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(16)),
                        child: AutoText(context.tr('وصل کن', 'Connect'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.accent)),
                      ),
                  ]),
                ),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 14),
        Tap(
          onTap: () => pushPage(context, const ConnectedAppsPage()),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: AutoText(context.tr('بله، روبیکا و بقیه‌ی برنامه‌ها', 'Bale, Rubika and other apps'),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.accent)),
          ),
        ),
      ]),
    );
  }
}

/// The sample shop: say so, and one tap back to a real start.
class _DemoBanner extends StatelessWidget {
  const _DemoBanner({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          decoration: squircle(color: C.accentSoft, radius: 14),
          child: Row(children: [
            Icon(Icons.visibility_rounded, size: 18, color: C.accent),
            const SizedBox(width: 8),
            Expanded(
              child: AutoText(context.tr('حالت نمایشی: همه‌چی نمونه‌ست و چیزی فرستاده نمی‌شه.', 'Sample shop: everything here is made up and nothing is sent.'),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink)),
            ),
            Tap(
              onTap: () => context.store.exitDemo(),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: AutoText(context.tr('شروع واقعی', 'Start for real'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: C.accent)),
              ),
            ),
          ]),
        ),
      );
}

/// «Get replies ready for all of them»: the AI writes a reply for each waiting chat (up to 10);
/// each waits in its chat's message box, to check and send. Nothing is sent by itself.
class _DraftAllCard extends StatelessWidget {
  const _DraftAllCard({super.key, required this.chats});
  final List<Conversation> chats;

  Future<void> _run(BuildContext context) async {
    final store = context.store;
    if (!await AiPrivacy.ensure(fa: store.isFa)) return;
    final todo = chats.where((c) => !store.aiDrafts.containsKey(c.id)).take(10).toList();
    if (todo.isEmpty) return;
    store.setDraftProgress(true, 0, todo.length);
    var done = 0, failed = 0;
    for (final c in todo) {
      try {
        final t = await ChatAi.run(store, c, '', fa: store.writeFaFor(c));
        if (t.trim().isNotEmpty) store.aiDrafts[c.id] = t.trim();
      } on ApiError catch (e) {
        failed++;
        // out of AI for today / no consent / off: stop asking
        if (e.status == 403 || e.status == 402 || e.status == 429) break;
      } catch (_) {
        failed++;
      }
      store.setDraftProgress(true, ++done, todo.length);
    }
    store.setDraftProgress(false, done, todo.length);
    if (context.mounted) {
      toast(context, failed == 0
          ? context.tr('آماده شد؛ هر چت رو باز کنی، جوابش توی کادر پیامه', 'Ready — open each chat and its reply is in the box')
          : context.tr('${faDigits('${done - failed}')} جواب آماده شد؛ بقیه نشد', '${done - failed} ready; the rest didn’t work'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final ready = chats.where((c) => store.aiDrafts.containsKey(c.id)).length;
    final (d, all) = store.draftProgress;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Tap(
        scale: 0.99,
        onTap: store.draftingAll ? null : () => _run(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: squircle(color: C.accentSoft, radius: 14),
          child: Row(children: [
            Icon(Icons.auto_awesome_rounded, size: 18, color: C.accent),
            const SizedBox(width: 8),
            Expanded(
              child: AutoText(
                store.draftingAll
                    ? context.tr('در حال نوشتن… ${faDigits('$d')} از ${faDigits('$all')}', 'Writing… $d of $all')
                    : ready > 0
                        ? (ready >= chats.length
                            ? context.tr('هر ${num2(ready, true)} جواب آماده‌ست؛ چت‌ها رو باز کن', 'All $ready replies are ready — open the chats')
                            : context.tr('${num2(ready, true)} جواب آماده‌ست؛ بزن تا بقیه هم آماده بشن', '$ready replies ready; tap for the rest'))
                        : chats.length > 10
                            ? context.tr('جواب ۱۰ تای اول از ${num2(chats.length, true)} رو آماده کن', 'Get the first 10 of ${chats.length} replies ready')
                            : context.tr('جواب هر ${num2(chats.length, true)} نفر رو آماده کن', 'Get all ${chats.length} replies ready'),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.accent),
              ),
            ),
            if (store.draftingAll) const CupertinoActivityIndicator(radius: 8),
          ]),
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../ops.dart';
import '../ai/privacy.dart';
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
import 'radar_screen.dart';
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
              for (final t in kTagLabels.keys)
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
                AutoText(label, maxLines: 1, style: TextStyle(fontSize: 11, color: C.text2)),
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
            action(Icons.send_rounded, context.tr('ارسال پیام', 'Message'), () async {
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
        if (i >= 0) _pages.animateToPage(i, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
      });
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      startNet(context.store);
      _deskStore = context.store..deskCommand.addListener(_desk);
    });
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
      if (_pages.hasClients) _pages.animateToPage(to, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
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
    final q = _query.trim().toLowerCase();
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
      return cust.name.contains(q) ||
          cust.nameEn.toLowerCase().contains(q) ||
          c.messages.any((m) => m.text.contains(q) || (m.textEn ?? '').toLowerCase().contains(q));
    }).toList();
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
      if (filter == 'all' && _query.isEmpty && !_selecting && !store.settings.personal && (store.settings.radarOn || store.settings.morningOn) && store.can(Perm.reports)) const RadarCard(key: ValueKey('radar')),
      if (filter == 'all' && _query.isEmpty && !_selecting && !store.settings.personal && store.can(Perm.settings)) const SetupCard(key: ValueKey('setup')),
      if (filter == 'all' && _query.isEmpty) ..._followUps(store),
      if (list.isEmpty && (filter == 'tg' || filter == 'all') && _tgLoading(store))
        for (var i = 0; i < 7; i++) SkeletonRow()
      else if (list.isEmpty && socialSyncing)
        for (var i = 0; i < 7; i++) SkeletonRow()
      else if (list.isEmpty && socialCh != null && _query.isEmpty && store.socialFor(socialCh) == null)
        ConnectChannelCard(channel: socialCh)
      else if (list.isEmpty && filter == 'all' && _query.isEmpty && store.conversations.isEmpty)
        _ConnectFirst()
      else if (list.isEmpty)
        EmptyState(
          icon: Icons.inbox_outlined,
          title: context.tr('اینجا خالیه', 'Nothing here'),
          body: context.tr('گفتگویی با این فیلتر پیدا نشد.', 'No conversations match this filter.'),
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
    return RefreshIndicator.adaptive(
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
          height: _RowBody.height,
          child: !store.settings.chatSwipe ? row : ChatSwipe(key: ValueKey('sw-${c.id}'), actions: _swipeActions(store, c), child: row),
        );
      },
    ),
    );
  }

  /// Buttons behind a chat row, from the edge inward (grab the profile photo and drag).
  List<SwipeAct> _swipeActions(AppState store, Conversation c) {
    final fa = store.isFa;
    return [
      SwipeAct(
        icon: Icons.archive_rounded,
        label: fa ? 'آرشیو' : 'Archive',
        color: const Color(0xFF8E8E93),
        onTap: () {
          store.toggleArchive(c);
          final m = ScaffoldMessenger.of(context);
          m
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(
              content: AutoText(fa ? 'به آرشیو رفت' : 'Archived'),
              behavior: SnackBarBehavior.floating,
              backgroundColor: C.ink,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              duration: const Duration(seconds: 4),
              action: SnackBarAction(
                label: fa ? 'برگردون' : 'Undo',
                textColor: C.dark ? C.accent : const Color(0xFFB9AEFF),
                onPressed: () {
                  if (c.archived) store.toggleArchive(c);
                },
              ),
            ));
        },
      ),
      SwipeAct(
        icon: c.muted ? Icons.notifications_active_rounded : Icons.notifications_off_rounded,
        label: c.muted ? (fa ? 'صدادار' : 'Unmute') : (fa ? 'بی‌صدا' : 'Mute'),
        color: const Color(0xFFFF9500),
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
    final ghost = Builder(builder: (context) {
      final st = store.settings;
      final on = st.ghostTg || st.ghostIg || st.ghostWa || st.ghostHideOnline;
      return Tap(
        onTap: () => _ghostSheet(store),
        scale: 0.9,
        label: context.tr('حالت روح', 'Ghost mode'),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 30,
          padding: EdgeInsets.symmetric(horizontal: on ? 9 : 6),
          decoration: BoxDecoration(color: on ? C.accentSoft : Colors.transparent, borderRadius: BorderRadius.circular(16)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(on ? Icons.visibility_off_rounded : Icons.visibility_off_outlined, size: 20, color: on ? C.accent : C.ink),
            if (on) ...[
              const SizedBox(width: 4),
              AutoText(context.tr('روح', 'Ghost'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: C.accent)),
            ],
          ]),
        ),
      );
    });
    // the logo in the middle (hold it for the assistant); tools on both sides
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: Stack(alignment: Alignment.center, children: [
        PositionedDirectional(
          start: 12,
          top: 0,
          bottom: 0,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            _HeaderIcon(
              icon: Icons.checklist_rounded,
              label: context.tr('انتخاب', 'Select'),
              onTap: () => setState(() => _selecting = true),
            ),
            if (store.settings.appLock)
              _HeaderIcon(
                icon: Icons.lock_open_rounded,
                label: context.tr('قفل کن', 'Lock now'),
                onTap: () {
                  HapticFeedback.mediumImpact();
                  store.lockNow();
                },
              ),
          ]),
        ),
        // "inzo" with the connection dot on its last letter (green flash / yellow / red)
        CompanionLogo(store: store),
        PositionedDirectional(
          end: 12,
          top: 0,
          bottom: 0,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            ghost,
          ]),
        ),
      ]),
    );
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
                        child: TextField(textDirection: fieldDir(),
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
                            hintText: context.tr('جستجوی مشتری، پیام، سفارش', 'Search customers, messages, orders'),
                            hintStyle: TextStyle(color: C.sub, fontSize: 16),
                          ),
                        ),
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

  Future<void> _pickExtra(BuildContext anchor, AppState store) async {
    final fa = store.isFa;
    final box = anchor.findRenderObject() as RenderBox?;
    final at = box == null ? Offset.zero : box.localToGlobal(Offset(0, box.size.height));
    final picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy + 4, at.dx + 1, at.dy + 5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      items: [
        for (final (id, f, e) in _extras(store))
          PopupMenuItem(
            value: id,
            child: Row(children: [
              Icon(
                switch (id) { 'unpaid' => Icons.receipt_long_rounded, 'today' => Icons.today_rounded, _ => Icons.support_agent_rounded },
                size: 18,
                color: _extra == id ? C.accent : C.sub,
              ),
              const SizedBox(width: 10),
              AutoText(fa ? f : e, style: TextStyle(fontSize: 14, color: _extra == id ? C.accent : C.ink, fontWeight: _extra == id ? FontWeight.w600 : FontWeight.w400)),
            ]),
          ),
      ],
    );
    if (picked == null || !mounted) return;
    HapticFeedback.selectionClick();
    setState(() => _extra = picked);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pages.hasClients) return;
      final i = _filters(store).indexOf(picked);
      if (i >= 0) _pages.animateToPage(i, duration: Motion.d(420), curve: kEase);
    });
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
      height: 34,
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
                            style: const TextStyle(fontSize: 11, height: 1.1, fontWeight: FontWeight.w700, color: Colors.white)),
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
                      AutoText(text, style: TextStyle(fontSize: 13, fontWeight: w > 0.5 ? FontWeight.w600 : FontWeight.w500, color: textColor, letterSpacing: -0.1)),
                      if (id == 'waiting' && waiting > 0) ...[
                        const SizedBox(width: 6),
                        Container(
                          height: 18,
                          constraints: const BoxConstraints(minWidth: 18),
                          padding: EdgeInsets.symmetric(horizontal: waiting > 9 ? 5 : 0),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: const Color(0xFFE99A35), borderRadius: BorderRadius.circular(10)),
                          child: Text(countText(waiting, fa), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 11, height: 1.1, fontWeight: FontWeight.w700, color: Colors.white)),
                        ),
                      ],
                      if (id == _extra) ...[
                        const SizedBox(width: 4),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _closeExtra(),
                          child: Padding(padding: const EdgeInsets.all(2), child: Icon(Icons.close_rounded, size: 13, color: textColor)),
                        ),
                      ],
                    ]);
                  }
                  return Tap(
                    scale: 0.94,
                    label: ch == null ? null : (fa ? ch.nameFa : ch.nameEn),
                    onTap: () => _pages.animateToPage(i, duration: Motion.d(420), curve: kEase),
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
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: Color.lerp(C.edge, C.ink, w)!),
                      ),
                      child: Center(child: label),
                    ),
                  );
                })),
              // more filters: unpaid, today, unassigned
              if (_extras(store).isNotEmpty)
                Builder(builder: (ctx) {
                  return Tap(
                    scale: 0.9,
                    label: context.tr('فیلترها', 'Filters'),
                    onTap: () => _pickExtra(ctx, store),
                    child: Container(
                      width: 34,
                      margin: const EdgeInsetsDirectional.only(end: 6),
                      decoration: BoxDecoration(color: C.card, shape: BoxShape.circle, border: Border.all(color: C.edge)),
                      child: Center(child: Icon(Icons.tune_rounded, size: 17, color: _extra != null ? C.accent : C.sub)),
                    ),
                  );
                }),
              // connect another app (or manage the connected ones) without going to Settings
              Tap(
                scale: 0.9,
                label: context.tr('برنامه‌های وصل‌شده', 'Connected apps'),
                onTap: () => pushPage(context, const ConnectedAppsPage()),
                child: Container(
                  width: 34,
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

class _PulseCard extends StatelessWidget {
  _PulseCard({required this.stats});

  final (int, int, int) stats;

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final (incoming, bot, waiting) = stats;
    final total = (bot + waiting) == 0 ? 1 : bot + waiting;
    final botFlex = ((bot / total) * 100).round().clamp(1, 99).toInt();
    return Container(
      margin: EdgeInsets.fromLTRB(16, 12, 16, 6),
      padding: EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: squircle(color: C.pulseBg, radius: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.auto_awesome_rounded, size: 16, color: C.accent),
          SizedBox(width: 8),
          AutoText(context.tr('خلاصه‌ی امروز', "Today's pulse"), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.accent)),
        ]),
        SizedBox(height: 8),
        AutoText(
          fa
              ? '${num2(incoming, true)} پیام جدید داشتی؛ ربات ${num2(bot, true)} تا رو جواب داد و ${num2(waiting, true)} گفتگو منتظر توئه.'
              : '$incoming new messages. The assistant answered $bot — $waiting conversations are waiting for you.',
          style: TextStyle(fontSize: 14, color: C.text2, height: 1.55),
        ),
        SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: Container(
            height: 6,
            color: C.pulseTrack,
            child: Row(children: [
              Expanded(flex: botFlex, child: GrowBar(color: C.accent, height: 6, delay: 200)),
              Expanded(flex: 100 - botFlex, child: GrowBar(color: C.amberBar, height: 6, delay: 900, ms: 700)),
            ]),
          ),
        ),
        SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          AutoText('${context.tr('ربات', 'Assistant')} · ${num2(bot, fa)}', style: TextStyle(fontSize: 12, color: C.sub2)),
          AutoText('${context.tr('تو', 'You')} · ${num2(waiting, fa)}', style: TextStyle(fontSize: 12, color: C.sub2)),
        ]),
      ]),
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
                        ? 'فقط از Inzo حذف می‌شه؛ ${ch.nameFa} اجازه‌ی حذف گفتگو رو نمی‌ده و اونجا باقی می‌مونه.'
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
  const _HeaderIcon({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        scale: 0.88,
        label: label,
        // 0.75: a small name under the icon (the two header icons weren't clear)
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: C.card, shape: BoxShape.circle, border: Border.all(color: C.edge)),
              child: Icon(icon, size: 19, color: C.ink),
            ),
            const SizedBox(height: 2),
            AutoText(label, maxLines: 1, style: TextStyle(fontSize: 10, height: 1.1, color: C.sub2)),
          ]),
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
  static const double avatar = 48;
  static const double height = 68;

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
    }
    final mineLast = last != null && last.mine && last.sender != Sender.bot && !last.service && conv.kind != 'saved';
    final pStyle = TextStyle(fontSize: 14, height: 1.3, color: conv.typing ? C.accent : (conv.unread > 0 ? C.ink.withAlpha(215) : C.preview), letterSpacing: -0.1, fontWeight: conv.unread > 0 ? FontWeight.w500 : FontWeight.w400);
    final dir = conv.typing ? null : previewDir(preview);
    final previewText = Text.rich(
      TextSpan(children: [
        if (who != null) TextSpan(text: '$who: ', style: TextStyle(color: C.ink.withAlpha(200))),
        if (icon != null)
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 3),
              child: Icon(icon, size: 14, color: C.preview),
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
            height: height,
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
                          style: TextStyle(fontSize: 15, fontWeight: conv.unread > 0 ? FontWeight.w700 : FontWeight.w600, color: C.ink, letterSpacing: -0.2)),
                    ),
                    if (conv.muted) ...[const SizedBox(width: 4), Icon(Icons.volume_off_rounded, size: 13, color: C.sub3)],
                    if (_demoLabel(store, conv)) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: C.chip, borderRadius: BorderRadius.circular(6)),
                        child: AutoText(context.tr('نمونه', 'Sample'), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: C.sub)),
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
                    style: TextStyle(fontSize: 12, color: conv.unread > 0 && !conv.muted ? C.accent : C.sub, fontFeatures: const [FontFeature.tabularFigures()])),
              ]),
              const SizedBox(height: 3),
              SizedBox(
                height: 22,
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

/// «منتظر ۲ س» (C44: no «·» — in Vazirmatn it reads like a Persian zero): how long a customer has waited for you.
class _WaitTag extends StatelessWidget {
  const _WaitTag({required this.since, required this.fa});

  final DateTime since;
  final bool fa;

  @override
  Widget build(BuildContext context) {
    final m = DateTime.now().difference(since).inMinutes;
    final n = m < 60 ? '$m' : (m < 1440 ? '${m ~/ 60}' : '${m ~/ 1440}');
    final u = m < 60 ? (fa ? 'د' : 'm') : (m < 1440 ? (fa ? 'س' : 'h') : (fa ? 'ر' : 'd'));
    // C13 (19-12): on a narrow phone / large text only the time («۲ س»), so the preview keeps room
    final narrow = MediaQuery.sizeOf(context).width < 360 || MediaQuery.textScalerOf(context).scale(10) > 11.5;
    final label = narrow ? (fa ? '${faDigits(n)} $u' : '$n$u') : (fa ? 'منتظر ${faDigits(n)} $u' : 'waiting · $n$u');
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: dark ? const Color(0xFF4A3412) : const Color(0xFFFFF2DF), borderRadius: BorderRadius.circular(12)),
      child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: dark ? const Color(0xFFFFC37A) : const Color(0xFF8A4E0C), fontFamily: 'Vazirmatn', height: 1.2)),
    );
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
        AutoText(context.tr('برنامه‌هایی که مشتری‌هات ازشون پیام می‌دن رو وصل کن.', 'Connect the apps your customers message you on.'),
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
                        ? context.tr('${faDigits('$ready')} جواب آماده‌ست · بزن تا بقیه هم آماده بشن', '$ready replies ready · tap for the rest')
                        : context.tr('جواب همه رو آماده کن (${faDigits('${chats.length.clamp(0, 10)}')} چت)', 'Get replies ready for all (${chats.length.clamp(0, 10)} chats)'),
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

/// Good morning: yesterday's sales, who's waiting, unpaid orders, low stock, today's
/// follow-ups — worked out on the phone (no AI), shown once a day until it's closed.

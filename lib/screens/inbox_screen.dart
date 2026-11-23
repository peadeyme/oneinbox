import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../chat_bubbles.dart';
import '../channels/telegram.dart';
import '../connection_status.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_screen.dart';
import 'connect_screen.dart';
import 'home_shell.dart';
import 'proxy_screen.dart';
import '../swipe_row.dart';
import 'campaign_screen.dart';
import 'splash_screen.dart';

/// Inbox: filter tabs on top, swipe left/right between them.
class InboxScreen extends StatefulWidget {
  InboxScreen({super.key});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  List<String> _filters(AppState store) => [
        'all',
        'waiting',
        'ig',
        'wa',
        'tg',
        for (final ch in [Channel.bl, Channel.rb, Channel.et])
          if (store.conversations.any((c) => c.channel == ch) || store.hub.adapterFor(ch).isLive) ch.id,
        for (final f in store.folders) 'f:${f.id}',
      ];
  final _pages = PageController();
  final _tabScroll = ScrollController();
  String _query = '';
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
          decoration: BoxDecoration(
            color: C.card,
            borderRadius: BorderRadius.circular(22),
            boxShadow: [BoxShadow(color: Color(0x26000000), blurRadius: 24, offset: Offset(0, 8))],
          ),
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
  void dispose() {
    _pages.dispose();
    _tabScroll.dispose();
    super.dispose();
  }

  void _open(Widget page) {
    if (page is ChatScreen && MediaQuery.sizeOf(context).width >= 900) {
      context.store.openOnDesktop(page.conversationId);
      return;
    }
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => page));
  }

  List<Conversation> _list(AppState store, String filter) {
    final hideSamples = !store.settings.showSamples && store.hub.adapterFor(Channel.tg).isLive;
    final q = _query.trim().toLowerCase();
    return store.sortedConversations.where((c) {
      bool ok;
      if (filter == 'all') {
        ok = true;
      } else if (filter == 'waiting') {
        ok = c.status == ConvStatus.waiting;
      } else if (filter.startsWith('f:')) {
        final f = store.folders.where((x) => 'f:${x.id}' == filter);
        ok = f.isNotEmpty && store.inFolder(f.first, c);
      } else {
        ok = c.channel.id == filter;
      }
      if (!ok) return false;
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
      body: Stack(children: [
        SafeArea(
          bottom: false,
          child: Column(children: [
            _header(store),
            _summaryLine(store),
            _search(),
            _tabs(store),
            Expanded(
              child: PageView.builder(
                controller: _pages,
                onPageChanged: (i) {
                  HapticFeedback.selectionClick();
                  _revealTab(i);
                },
                itemCount: _filters(store).length,
                itemBuilder: (context, i) => _page(store, _filters(store)[i]),
              ),
            ),
          ]),
        ),
        if (_selecting) _selectionBar(store),
      ]),
    );
  }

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
    final list = _list(store, filter);
    final archived = store.archivedConversations;
    final head = <Widget>[
      if (filter == 'all' && _query.isEmpty) ..._followUps(store),
      if (list.isEmpty && (filter == 'tg' || filter == 'all') && _tgLoading(store))
        for (var i = 0; i < 7; i++) SkeletonRow()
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
                child: AutoText(context.tr('آرشیو', 'Archived'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: C.sub2)),
              ),
              AutoText(num2(archived.length, store.isFa), style: TextStyle(fontSize: 13, color: C.sub)),
            ]),
          ),
        ),
    ];
    // Lazy list: only the rows on screen are built (1000+ chats no longer build at once).
    return ListView.builder(
      padding: EdgeInsets.only(bottom: GlassTabBar.reserved),
      itemCount: head.length + list.length + tail.length,
      itemBuilder: (context, i) {
        if (i < head.length) return head[i];
        final j = i - head.length;
        if (j >= list.length) return tail[j - list.length];
        final c = list[j];
        final row = ConversationRow(
          key: ValueKey(c.id),
          conv: c,
          selecting: _selecting,
          selected: _selected.contains(c.id),
          onTap: _selecting
              ? () => _toggleSelect(c.id)
              : () {
                  store.markRead(c);
                  _open(ChatScreen(conversationId: c.id));
                },
        );
        if (_selecting || !store.settings.chatSwipe) return row;
        return ChatSwipe(key: ValueKey('sw-${c.id}'), actions: _swipeActions(store, c), child: row);
      },
    );
  }

  /// Buttons behind a chat row, from the edge inward (a full swipe archives, like Telegram).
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
                style: TextStyle(fontSize: 13.5, color: C.sub, height: 1.55),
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
    final fa = store.isFa;
    if (_selecting) {
      final all = store.sortedConversations;
      return Padding(
        padding: EdgeInsetsDirectional.fromSTEB(16, 12, 12, 6),
        child: Row(children: [
          Tap(
            onTap: () => setState(() {
              if (_selected.length == all.length) {
                _selected.clear();
              } else {
                _selected
                  ..clear()
                  ..addAll(all.map((c) => c.id));
              }
            }),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: AutoText(_selected.length == all.length ? context.tr('هیچ‌کدام', 'Deselect all') : context.tr('انتخاب همه', 'Select all'),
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
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(16, 12, 8, 0),
      child: Row(children: [
        InzoMark(size: 34),
        SizedBox(width: 6),
        // "inzo" with the connection dot on its last letter (green flash / yellow / red).
        StatusWordmark(store: store),
        Spacer(),
        Builder(builder: (context) {
          final st = store.settings;
          final on = st.ghostTg || st.ghostIg || st.ghostWa || st.ghostHideOnline;
          return Tap(
            onTap: () => _ghostSheet(store),
            label: context.tr('حالت روح', 'Ghost mode'),
            child: AnimatedContainer(
              duration: Duration(milliseconds: 220),
              height: 32,
              padding: EdgeInsets.symmetric(horizontal: on ? 10 : 6),
              decoration: BoxDecoration(color: on ? C.ink : Colors.transparent, borderRadius: BorderRadius.circular(16)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(on ? Icons.visibility_off_rounded : Icons.visibility_off_outlined, size: 19, color: on ? C.bg : C.sub2),
                if (on) ...[
                  SizedBox(width: 5),
                  AutoText(context.tr('روح', 'Ghost'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: C.bg)),
                ],
              ]),
            ),
          );
        }),
        if (store.settings.appLock)
          Tap(
            onTap: () {
              HapticFeedback.mediumImpact();
              store.lockNow();
            },
            label: context.tr('قفل کن', 'Lock now'),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              child: Icon(Icons.lock_open_rounded, size: 22, color: C.sub2),
            ),
          ),
        SizedBox(width: 4),
        Tap(
          onTap: () => setState(() => _selecting = true),
          label: context.tr('انتخاب', 'Select'),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Icon(Icons.checklist_rounded, size: 24, color: C.text2),
          ),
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
          duration: Motion.d(220),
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

  Widget _summary(AppState store) {
    final (incoming, bot, waiting) = store.todayStats();
    final fa = store.isFa;
    final tg = store.hub.adapterFor(Channel.tg);
    if (tg is TelegramAdapter && tg.syncing) {
      return Padding(
        padding: EdgeInsetsDirectional.fromSTEB(20, 0, 20, 6),
        child: Row(children: [
          SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6, color: C.accent)),
          SizedBox(width: 8),
          AutoText(fa ? 'در حال همگام‌سازی تلگرام…' : 'Syncing Telegram…', style: TextStyle(fontSize: 13, color: C.sub)),
        ]),
      );
    }
    if (waiting == 0) return SizedBox(height: 4);
    final text = waiting > 0
        ? (fa ? '${num2(waiting, true)} گفتگو منتظر توئه · امروز ${num2(incoming, true)} پیام' : '$waiting waiting for you · $incoming messages today')
        : (fa ? 'همه‌ی پیام‌ها جواب داده شدن ✓' : 'All caught up ✓');
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(20, 0, 20, 6),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (waiting > 0) ...[
            Container(width: 7, height: 7, decoration: BoxDecoration(color: C.amberBar, shape: BoxShape.circle)),
            SizedBox(width: 6),
          ],
          AutoText(text, style: TextStyle(fontSize: 13, color: C.sub)),
          if (bot > 0) AutoText(fa ? ' · ربات ${num2(bot, true)}' : ' · assistant $bot', style: TextStyle(fontSize: 13, color: C.sub)),
        ]),
      ),
    );
  }

  Widget _search() {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 2, 16, 6),
      child: Container(
        height: 36,
        padding: EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(Icons.search_rounded, size: 20, color: C.sub),
          SizedBox(width: 8),
          Expanded(
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              style: TextStyle(fontSize: 15, color: C.ink),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: context.tr('جستجو', 'Search'),
                hintStyle: TextStyle(color: C.sub, fontSize: 15),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  /// Tabs follow the finger. Channels show their logo; custom folders show their name.
  Widget _tabs(AppState store) {
    final fa = store.isFa;
    final waiting = store.sortedConversations.where((c) => c.status == ConvStatus.waiting).length;
    final filters = _filters(store);
    return Container(
      height: 46,
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
      child: AnimatedBuilder(
        animation: _pages,
        builder: (context, _) {
          final page = _pages.hasClients && _pages.position.haveDimensions ? (_pages.page ?? 0) : 0.0;
          return ListView(
            controller: _tabScroll,
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: 10),
            children: [
              for (var i = 0; i < filters.length; i++)
                Builder(key: _tabKeys.putIfAbsent(i, () => GlobalKey()), builder: (context) {
                  final id = filters[i];
                  final w = (1 - (page - i).abs()).clamp(0.0, 1.0);
                  final textColor = Color.lerp(C.sub, C.ink, w)!;
                  Widget label;
                  Channel? ch;
                  if (const ['ig', 'wa', 'tg', 'bl', 'rb', 'et'].contains(id)) ch = Channel.byId(id);
                  Widget counter(int n) => Container(
                        height: 18,
                        constraints: BoxConstraints(minWidth: 18),
                        padding: EdgeInsets.symmetric(horizontal: 5),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: Color.lerp(C.chip, C.accent, w), borderRadius: BorderRadius.circular(9)),
                        child: AutoText(n > 999 ? '999+' : num2(n, fa), style: TextStyle(fontSize: 10.5, height: 1.2, fontWeight: FontWeight.w700, color: Color.lerp(C.text2, Colors.white, w))),
                      );
                  if (ch != null) {
                    final unreadCh = store.conversations.where((c) => c.channel == ch && !c.archived && c.unread > 0 && !c.muted).length;
                    label = Row(mainAxisSize: MainAxisSize.min, children: [
                      Transform.scale(
                        scale: 1 + 0.08 * w,
                        child: Stack(clipBehavior: Clip.none, children: [
                          BrandIcon(channel: ch, size: 21, color: Color.lerp(C.sub, ch.color, w)),
                          // this channel's own connection dot
                          PositionedDirectional(
                            end: -7,
                            top: -6,
                            child: ListenableBuilder(
                              listenable: ConnStatus.listenable(store),
                              builder: (_, __) => StatusDot(net: ConnStatus.of(store, ch!), size: 7, ring: C.bg),
                            ),
                          ),
                        ]),
                      ),
                      if (unreadCh > 0) ...[SizedBox(width: 5), counter(unreadCh)],
                    ]);
                  } else {
                    final text = switch (id) {
                      'all' => context.tr('همه', 'All'),
                      'waiting' => context.tr('منتظر تو', 'Needs you'),
                      _ => store.folders.firstWhere((f) => 'f:${f.id}' == id, orElse: () => ChatFolder(id: '', name: '')).name,
                    };
                    label = Row(mainAxisSize: MainAxisSize.min, children: [
                      AutoText(text, style: TextStyle(fontSize: 15, fontWeight: w > 0.5 ? FontWeight.w700 : FontWeight.w500, color: textColor)),
                      if (id == 'waiting' && waiting > 0) ...[
                        SizedBox(width: 6),
                        Container(
                          height: 18,
                          padding: EdgeInsets.symmetric(horizontal: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: Color.lerp(C.chip, C.accent, w), borderRadius: BorderRadius.circular(9)),
                          child: AutoText(num2(waiting, fa), style: TextStyle(fontSize: 11, height: 1.2, fontWeight: FontWeight.w700, color: Color.lerp(C.text2, Colors.white, w))),
                        ),
                      ],
                    ]);
                  }
                  final underline = ch?.color ?? C.accent;
                  return Tap(
                    scale: 0.95,
                    label: ch == null ? null : (fa ? ch.nameFa : ch.nameEn),
                    onTap: () => _pages.animateToPage(i, duration: Motion.d(380), curve: kEase),
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: ch == null ? 10 : 14),
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: underline.withAlpha((255 * w).round()), width: 2.5)),
                      ),
                      child: Center(child: label),
                    ),
                  );
                }),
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
      decoration: BoxDecoration(color: C.pulseBg, borderRadius: BorderRadius.circular(16)),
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
  ConversationRow({super.key, required this.conv, required this.onTap, this.selecting = false, this.selected = false});

  final bool selecting;
  final bool selected;

  final Conversation conv;
  final VoidCallback onTap;

  @override
  State<ConversationRow> createState() => _ConversationRowState();
}

class _ConversationRowState extends State<ConversationRow> {
  final _key = GlobalKey();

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
              AutoText(fa ? ch.nameFa : ch.nameEn, style: TextStyle(fontSize: 12.5, color: C.sub)),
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
    return Tap(
      onTap: widget.onTap,
      scale: 0.985,
      child: GestureDetector(
        onLongPress: widget.selecting ? null : _peek,
        child: ColoredBox(
          key: _key,
          color: widget.selected ? C.accentSoft : (conv.pinned ? C.pinnedRow : C.bg),
          child: Row(children: [
            AnimatedContainer(
              duration: Motion.d(240),
              curve: kEase,
              width: widget.selecting ? 40 : 0,
              child: widget.selecting
                  ? Padding(
                      padding: EdgeInsetsDirectional.only(start: 14),
                      child: AnimatedContainer(
                        duration: Duration(milliseconds: 180),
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
            Expanded(child: _RowBody(conv: conv)),
          ]),
        ),
      ),
    );
  }
}

/// Telegram is connected but its chats are still arriving.
bool _tgLoading(AppState store) {
  final a = store.hub.adapterFor(Channel.tg);
  return a is TelegramAdapter && (a.syncing || (a.isLive && !store.conversations.any((c) => c.id.startsWith('tg:'))));
}

/// When a real channel is connected, sample chats get a quiet "Sample" label.
bool _demoLabel(AppState store, Conversation c) => !c.id.contains(':') && store.hub.adapterFor(Channel.tg).isLive;

class _RowBody extends StatelessWidget {
  _RowBody({required this.conv});

  final Conversation conv;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final cust = store.customer(conv.customerId);
    final last = conv.last;
    String preview;
    if (conv.typing) {
      preview = context.tr('در حال نوشتن…', 'typing…');
    } else if (last == null) {
      preview = '';
    } else {
      preview = switch (last.kind) {
        MsgKind.voice => context.tr('🎤 پیام صوتی', '🎤 Voice message'),
        MsgKind.photo => context.tr('📷 عکس', '📷 Photo'),
        MsgKind.video => context.tr('🎬 ویدیو', '🎬 Video'),
        MsgKind.videoNote => context.tr('⏺ ویدیو مسیج', '⏺ Video message'),
        MsgKind.file => '📎 ${last.fileName ?? last.text}',
        MsgKind.audio => '🎵 ${last.title ?? last.fileName ?? context.tr('موزیک', 'Music')}',
        MsgKind.sticker => '${last.text} ${context.tr('استیکر', 'Sticker')}',
        _ => last.show(fa).replaceAll('\n', ' '),
      };
      if (last.mine && !last.service && last.kind != MsgKind.handoff) preview = '${context.tr('شما', 'You')}: $preview';
    }
    final mineLast = last != null && last.mine && last.sender != Sender.bot && !last.service;

    // Telegram layout: avatar · (name / preview) · fixed column (tick+time / badge)
    return Padding(
      padding: EdgeInsets.fromLTRB(14, 8, 14, 0),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Avatar(customer: cust, channel: conv.channel, size: 50),
        SizedBox(width: 12),
        Expanded(
          child: Container(
            height: 62,
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.rowLine, width: 0.6))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(height: 4),
                  Row(children: [
                    Flexible(
                      child: AutoText(cust.show(fa),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textDirection: dirOf(cust.show(fa)),
                          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: C.ink)),
                    ),
                    if (conv.muted) ...[SizedBox(width: 4), Icon(Icons.volume_off_rounded, size: 14, color: C.sub3)],
                    if (_demoLabel(store, conv)) ...[
                      SizedBox(width: 6),
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: C.chip, borderRadius: BorderRadius.circular(6)),
                        child: AutoText(context.tr('نمونه', 'Sample'), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: C.sub)),
                      ),
                    ],
                  ]),
                  SizedBox(height: 3),
                  AutoText(preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: conv.typing ? null : dirOf(preview),
                      style: TextStyle(fontSize: 14.5, height: 1.3, color: conv.typing ? C.accent : C.sub2)),
                ]),
              ),
              SizedBox(width: 8),
              // fixed trailing column — always aligned, row after row
              SizedBox(
                width: 64,
                child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  SizedBox(height: 5),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    if (mineLast) ...[
                      Icon(
                        switch (last!.status) {
                          0 => Icons.schedule_rounded,
                          1 => Icons.done_rounded,
                          -1 => Icons.error_outline_rounded,
                          _ => Icons.done_all_rounded,
                        },
                        size: 15,
                        color: last!.status == -1 ? C.red : C.accent,
                      ),
                      SizedBox(width: 3),
                    ],
                    Flexible(
                      child: AutoText(ago(conv.lastAt, fa), maxLines: 1, overflow: TextOverflow.fade, softWrap: false,
                          style: TextStyle(fontSize: 12.5, color: conv.unread > 0 && !conv.muted ? C.accent : C.sub)),
                    ),
                  ]),
                  SizedBox(height: 9),
                  if (conv.unread > 0)
                    Container(
                      constraints: BoxConstraints(minWidth: 22),
                      height: 22,
                      padding: EdgeInsets.symmetric(horizontal: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: conv.muted ? C.sub3 : C.accent, borderRadius: BorderRadius.circular(11)),
                      child: AutoText(num2(conv.unread, fa), style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700, height: 1.1)),
                    )
                  else if (conv.pinned)
                    Icon(Icons.push_pin_rounded, size: 16, color: C.sub3)
                  else if (conv.status == ConvStatus.waiting)
                    Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Container(width: 9, height: 9, decoration: BoxDecoration(color: C.amberBar, shape: BoxShape.circle)),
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


/// First launch with nothing connected yet: one clear next step.
class _ConnectFirst extends StatelessWidget {
  const _ConnectFirst();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 70, 28, 40),
      child: Column(children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.8, end: 1),
          duration: const Duration(milliseconds: 700),
          curve: Curves.elasticOut,
          builder: (_, v, child) => Transform.scale(scale: v, child: child),
          child: Container(
            width: 92,
            height: 92,
            decoration: BoxDecoration(color: C.accent.withAlpha(28), shape: BoxShape.circle),
            child: Center(child: InzoMark(size: 50)),
          ),
        ),
        const SizedBox(height: 22),
        AutoText(context.tr('همه‌ی گفتگوهات، یکجا', 'All your chats, in one place'),
            textAlign: TextAlign.center, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: C.ink)),
        const SizedBox(height: 8),
        AutoText(
          context.tr('تلگرامت رو وصل کن تا پیوی‌ها، گروه‌ها و کانال‌هایی که انتخاب می‌کنی اینجا بیان.',
              'Connect Telegram and the chats, groups and channels you pick show up here.'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: C.sub, height: 1.7),
        ),
        const SizedBox(height: 22),
        PrimaryButton(
          label: context.tr('اتصال تلگرام', 'Connect Telegram'),
          icon: Icons.send_rounded,
          onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => ConnectScreen())),
        ),
      ]),
    );
  }
}

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../channels/telegram.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'campaign_screen.dart';
import 'chat_screen.dart';
import 'customers_screen.dart';
import 'home_shell.dart';
import 'new_message_screen.dart';

/// Contacts tab: customers (people who bought), everyone you talk to, and your Telegram contacts.
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  int _seg = 0; // 0 customers · 1 everyone · 2 Telegram contacts
  String _q = '';
  List<(int, String)>? _tgContacts;
  bool _tgLoading = false;

  TelegramAdapter? get _tg {
    final a = AppScope.read(context).hub.adapterFor(Channel.tg);
    return a is TelegramAdapter && a.isLive ? a : null;
  }

  Future<void> _loadTg() async {
    final tg = _tg;
    if (tg == null || _tgLoading) return;
    setState(() => _tgLoading = true);
    try {
      final list = await tg.contacts();
      if (mounted) setState(() => _tgContacts = list);
    } catch (_) {}
    if (mounted) setState(() => _tgLoading = false);
  }

  Future<void> _openTg(int userId) async {
    HapticFeedback.selectionClick();
    final id = await _tg?.openChatWith(userId);
    if (id == null || !mounted) return;
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => ChatScreen(conversationId: id)));
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final q = _q.trim().toLowerCase();
    // personal: no buyers, no message to many — just people
    final me = store.settings.personal;
    if (me && _seg == 0) _seg = 1;
    final tgTab = _tg != null || store.isDemo;
    if (me && _seg == 2 && !tgTab) _seg = 1;

    bool match(Customer c) => q.isEmpty || c.name.toLowerCase().contains(q) || c.nameEn.toLowerCase().contains(q);

    List<Customer> people() {
      final list = store.customers.where((c) => store.isPerson(c.id) && match(c)).toList();
      list.sort((a, b) => store.lastActivity(b.id).compareTo(store.lastActivity(a.id)));
      return list;
    }

    final everyone = _seg == 2 ? const <Customer>[] : people();
    final buyers = _seg == 0 ? everyone.where((c) => store.totalSpent(c.id) > 0 || store.ordersOf(c.id).isNotEmpty).toList() : const <Customer>[];
    final tgList = (_tgContacts ?? const <(int, String)>[]).where((c) => q.isEmpty || c.$2.toLowerCase().contains(q)).toList();

    final header = <Widget>[
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 10, 6),
        child: Row(children: [
          Expanded(child: AutoText(context.tr('مخاطبین', 'Contacts'), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: C.ink, letterSpacing: -0.3))),
          if (!me) Tap(
            onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => CampaignScreen())),
            label: context.tr('پیام گروهی', 'Campaign'),
            child: SizedBox(width: 44, height: 44, child: Icon(Icons.campaign_rounded, color: C.accent, size: 25)),
          ),
          Tap(
            onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const NewMessageScreen())),
            label: context.tr('پیام جدید', 'New message'),
            child: SizedBox(width: 44, height: 44, child: Icon(Icons.add_circle_outline_rounded, color: C.accent, size: 27)),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: squircle(color: C.field, radius: 12),
          child: Row(children: [
            Icon(Icons.search_rounded, size: 20, color: C.sub),
            const SizedBox(width: 8),
            Expanded(
              child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
                onChanged: (v) => setState(() => _q = v),
                onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                style: TextStyle(fontSize: 15, color: C.ink),
                decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf(context.tr('جستجو', 'Search')), hintStyle: TextStyle(color: C.sub)),
              )),
            ),
          ]),
        ),
      ),
      // (one tab alone needs no switch)
      if (!me || tgTab) Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: SizedBox(
          width: double.infinity,
          child: CupertinoSlidingSegmentedControl<int>(
            groupValue: _seg,
            backgroundColor: C.chip,
            thumbColor: C.card,
            onValueChanged: (v) {
              if (v == null) return;
              HapticFeedback.selectionClick();
              setState(() => _seg = v);
              if (v == 2 && _tgContacts == null) _loadTg();
            },
            children: {
              if (!me) 0: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: AutoText(context.tr('خریدارها', 'Buyers'), style: TextStyle(fontSize: 14, color: C.ink))),
              1: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: AutoText(context.tr('همه', 'Everyone'), style: TextStyle(fontSize: 14, color: C.ink))),
              // C33: the Telegram contacts tab only where Telegram is connected
              if (tgTab) 2: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: AutoText(context.tr('مخاطبین تلگرام', 'Telegram'), style: TextStyle(fontSize: 14, color: C.ink))),
            },
          ),
        ),
      ),
      if (_seg == 0 && buyers.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
          child: Row(children: [
            _stat(context.tr('خریدار', 'Buyers'), num2(buyers.length, fa)),
            const SizedBox(width: 10),
            _stat(context.tr('مجموع خرید', 'Total spent'), money(buyers.fold<int>(0, (s, c) => s + store.totalSpent(c.id)), fa)),
          ]),
        ),
    ];

    Widget? empty;
    int count;
    Widget Function(int) row;
    if (_seg == 2) {
      count = tgList.length;
      row = (i) => _tgRow(tgList[i]);
      if (_tg == null && store.isDemo) {
        // the sample shop's chats are made up; its Telegram contacts would be someone's real ones
        empty = EmptyState(icon: Icons.storefront_rounded, title: context.tr('نسخه‌ی نمایشی', 'Demo'), body: context.tr('توی نسخه‌ی واقعی، مخاطبین تلگرامت اینجا میان.', 'In the real app, your Telegram contacts show up here.'));
      } else if (_tg == null) {
        empty = EmptyState(icon: Icons.send_rounded, title: context.tr('تلگرام وصل نیست', 'Telegram is not connected'), body: context.tr('برای دیدن مخاطبین تلگرام، اول وصلش کن.', 'Connect Telegram to see your contacts.'));
      } else if (_tgContacts == null || _tgLoading) {
        empty = Column(children: [for (var i = 0; i < 7; i++) const SkeletonRow()]);
      } else if (tgList.isEmpty) {
        empty = EmptyState(icon: Icons.person_search_rounded, title: context.tr('کسی پیدا نشد', 'Nobody found'), body: context.tr('جستجو رو تغییر بده.', 'Try another search.'));
      }
    } else {
      final list = _seg == 0 ? buyers : everyone;
      count = list.length;
      row = (i) => CustomerRow(key: ValueKey(list[i].id), customer: list[i]);
      if (list.isEmpty) {
        empty = EmptyState(
          icon: Icons.people_outline_rounded,
          title: _seg == 0 ? context.tr('هنوز خریداری نداری', 'No buyers yet') : context.tr('کسی پیدا نشد', 'Nobody found'),
          body: _seg == 0
              ? context.tr('هر کس براش سفارش ثبت کنی اینجا میاد. همه‌ی کسایی که باهاشون چت داری توی «همه» هستن.', 'Everyone you create an order for shows up here. All the people you chat with are under “Everyone”.')
              : q.isEmpty
                  ? context.tr('هر کی بهت پیام بده یا بهش پیام بدی اینجا میاد.', 'Everyone you talk to shows up here.')
                  : context.tr('جستجو رو تغییر بده.', 'Try another search.'),
        );
      }
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(slivers: [
          SliverList(delegate: SliverChildListDelegate(header)),
          if (empty != null)
            SliverToBoxAdapter(child: empty)
          else
            SliverList(delegate: SliverChildBuilderDelegate((_, i) => row(i), childCount: count)),
          SliverToBoxAdapter(child: SizedBox(height: GlassTabBar.reserved)),
        ]),
      ),
    );
  }

  Widget _stat(String k, String v) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: squircle(color: C.pulseBg, radius: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AutoText(k, style: TextStyle(fontSize: 12, color: C.sub2)),
            const SizedBox(height: 2),
            AutoText(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.botInk)),
          ]),
        ),
      );

  Widget _tgRow((int, String) c) {
    final user = TelegramService.I.users[c.$1];
    final online = (user?['status'] as Map?)?['@type'] == 'userStatusOnline';
    return Tap(
      scale: 0.99,
      onTap: () => _openTg(c.$1),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: C.accentSoft, shape: BoxShape.circle),
            child: c.$2.isEmpty || c.$2.startsWith('+') || c.$2.startsWith('@')
                ? Icon(Icons.person_rounded, color: C.accent, size: 24)
                : AutoText(c.$2.characters.first.toUpperCase(), style: TextStyle(fontWeight: FontWeight.w700, color: C.accent, fontSize: 18)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(c.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink)),
              AutoText(online ? context.tr('آنلاین', 'online') : context.tr('تلگرام', 'Telegram'), style: TextStyle(fontSize: 13, color: online ? C.accent : C.sub)),
            ]),
          ),
        ]),
      ),
    );
  }
}

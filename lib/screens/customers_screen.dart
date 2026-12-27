import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'home_shell.dart';
import 'campaign_screen.dart';
import 'customer_detail_screen.dart';

class CustomersScreen extends StatefulWidget {
  CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  String _q = '';
  String _filter = 'all'; // all | vip | wholesale | loyal

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final q = _q.trim().toLowerCase();
    final list = [...store.customers.where((c) => store.isPerson(c.id))]
      ..sort((a, b) => store.lastActivity(b.id).compareTo(store.lastActivity(a.id)));
    final shown = list.where((c) {
      if (_filter != 'all' && !c.tags.contains(_filter)) return false;
      if (q.isEmpty) return true;
      return c.name.contains(q) || c.nameEn.toLowerCase().contains(q) || c.tags.any((t) => tagLabel(t, fa).toLowerCase().contains(q));
    }).toList();
    final revenue = store.customers.fold<int>(0, (s, c) => s + store.totalSpent(c.id));

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(slivers: [
          SliverList(delegate: SliverChildListDelegate([
          if (Navigator.of(context).canPop())
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Tap(
                onTap: () => Navigator.of(context).maybePop(),
                label: context.tr('بازگشت', 'Back'),
                child: SizedBox(width: 52, height: 40, child: Center(child: BackChevron())),
              ),
            ),
          PageTitle(
            context.tr('مشتری‌ها', 'Customers'),
            trailing: Tap(
              onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => CampaignScreen())),
              label: context.tr('ارسال پیام گروهی', 'Campaign'),
              child: Container(
                height: 36,
                padding: EdgeInsets.symmetric(horizontal: 12),
                decoration: squircle(color: C.accentSoft, radius: 18),
                child: Row(children: [
                  Icon(Icons.campaign_rounded, size: 18, color: C.accent),
                  SizedBox(width: 6),
                  AutoText(context.tr('پیام گروهی', 'Campaign'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.accent)),
                ]),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(children: [
              _stat(context.tr('کل مشتری‌ها', 'Customers'), num2(store.customers.length, fa)),
              SizedBox(width: 10),
              _stat(context.tr('مجموع فروش', 'Total revenue'), money(revenue, fa)),
            ]),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Container(
              height: 42,
              padding: EdgeInsets.symmetric(horizontal: 12),
              decoration: squircle(color: C.field, radius: 13),
              child: Row(children: [
                Icon(Icons.search_rounded, size: 20, color: C.sub),
                SizedBox(width: 8),
                Expanded(
                  child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
                    onChanged: (v) => setState(() => _q = v),
                    style: TextStyle(fontSize: 14),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      border: InputBorder.none,
                      hintText: hintOf(context.tr('جستجوی نام یا برچسب', 'Search name or tag')),
                      hintStyle: TextStyle(color: C.sub, fontSize: 14),
                    ),
                  )),
                ),
              ]),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, padding: EdgeInsets.symmetric(horizontal: 12), children: [
              for (final f in ['all', 'vip', 'loyal', 'wholesale', 'new'])
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Tap(
                    scale: 0.96,
                    onTap: () => setState(() => _filter = f),
                    child: AnimatedContainer(
                      duration: Duration(milliseconds: 200),
                      padding: EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _filter == f ? C.ink : C.field,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: AutoText(f == 'all' ? context.tr('همه', 'All') : tagLabel(f, fa),
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _filter == f ? C.bg : C.sub2)),
                    ),
                  ),
                ),
            ]),
          ),
          SizedBox(height: 6),
          if (shown.isEmpty)
            EmptyState(
              icon: Icons.people_outline_rounded,
              title: context.tr('مشتری‌ای پیدا نشد', 'No customers found'),
              body: context.tr('جستجو یا فیلتر رو تغییر بده.', 'Try another search or filter.'),
            ),
          ])),
          // Lazy rows: only what is on screen gets built.
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (_, i) => CustomerRow(key: ValueKey(shown[i].id), customer: shown[i]),
              childCount: shown.length,
            ),
          ),
          SliverToBoxAdapter(child: SizedBox(height: GlassTabBar.reserved)),
        ]),
      ),
    );
  }

  Widget _stat(String k, String v) => Expanded(
        child: Container(
          padding: EdgeInsets.all(14),
          decoration: squircle(color: C.pulseBg, radius: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AutoText(k, style: TextStyle(fontSize: 12, color: C.sub2)),
            SizedBox(height: 2),
            AutoText(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: C.botInk)),
          ]),
        ),
      );
}

class CustomerRow extends StatelessWidget {
  CustomerRow({super.key, required this.customer});

  final Customer customer;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final channels = store.channelsOf(customer.id);
    return Tap(
      scale: 0.985,
      onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => CustomerDetailScreen(customerId: customer.id))),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Avatar(customer: customer, size: 48),
          SizedBox(width: 12),
          Expanded(
            child: Container(
              padding: EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.rowLine))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: AutoText(customer.show(fa), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
                  // nothing paid yet but an order waiting: say so instead of «۰ تومان»
                  if (store.settings.personal)
                    const SizedBox.shrink()
                  else if (store.totalSpent(customer.id) > 0)
                    AutoText(money(store.totalSpent(customer.id), fa), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.text2))
                  else if (store.ordersOf(customer.id).any((o) => o.status == OrderStatus.pending))
                    AutoText(fa ? 'منتظر پرداخت' : 'Awaiting payment', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.amberText)),
                ]),
                SizedBox(height: 5),
                Row(children: [
                  for (final ch in channels) ...[ChannelBadge(channel: ch, border: false), SizedBox(width: 4)],
                  SizedBox(width: 4),
                  Expanded(
                    child: Wrap(spacing: 4, runSpacing: 4, children: [
                      for (final t in shownTags(customer.tags, store.settings.personal).take(2)) Pill(text: tagLabel(t, fa), bg: C.accentSoft, ink: C.accent, size: 10.5),
                    ]),
                  ),
                  AutoText(ago(store.lastActivity(customer.id), fa), style: TextStyle(fontSize: 12, color: C.sub)),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

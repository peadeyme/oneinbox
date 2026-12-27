import '../assistant/memory.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data.dart';
import '../team.dart';
import '../theme.dart';
import '../widgets.dart';
import 'tg_profile.dart';
import '../social/ig_studio.dart' show IgProfileHeader;
import 'chat_screen.dart';
import 'order_detail_screen.dart';
import 'orders_screen.dart';
import 'seller_chat.dart' show CustomerMemoryCard;

class CustomerDetailScreen extends StatefulWidget {
  CustomerDetailScreen({super.key, required this.customerId, this.conversationId, this.onSearch});

  final String customerId;

  /// Opened from this chat: mute and search act on it.
  final String? conversationId;

  /// «جستجو»: back to the chat with its search open.
  final VoidCallback? onSearch;

  @override
  State<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends State<CustomerDetailScreen> {
  late final TextEditingController _note;

  @override
  void initState() {
    super.initState();
    _note = TextEditingController(text: AppScope.read(context).customer(widget.customerId).note);
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _addTag(Customer c) async {
    final store = context.store;
    final fa = store.isFa;
    final ctrl = TextEditingController();
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoText(context.tr('افزودن برچسب', 'Add a tag'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final t in tagIdeas(store.settings.personal).where((t) => !c.tags.contains(t)))
              Tap(
                onTap: () => Navigator.of(ctx).pop(t),
                child: Pill(text: '+ ${tagLabel(t, fa)}', bg: C.accentSoft, ink: C.accent, size: 13),
              ),
          ]),
          SizedBox(height: 14),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: squircle(color: C.field, radius: 14),
            child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
              controller: ctrl,
              autofocus: true,
              onSubmitted: (v) => Navigator.of(ctx).pop(v),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: hintOf(store.settings.personal ? context.tr('برچسب دلخواه، مثلاً «باشگاه»', 'Custom tag, e.g. "Gym"') : context.tr('برچسب دلخواه، مثلاً «خوش‌قول»', 'Custom tag, e.g. "Prompt payer"')),
                hintStyle: TextStyle(color: C.sub),
              ),
            )),
          ),
          SizedBox(height: 12),
          PrimaryButton(label: context.tr('افزودن', 'Add'), onTap: () => Navigator.of(ctx).pop(ctrl.text)),
        ]),
      ),
    );
    if (result != null) store.addTag(c, result);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final c = store.customer(widget.customerId);
    final convs = store.conversationsOf(c.id);
    // personal: a person, not a customer: no orders, addresses or a shop's notes
    final me = store.settings.personal;
    final orders = me ? <Order>[] : store.ordersOf(c.id);
    final last = orders.isEmpty ? null : orders.first;

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: me ? context.tr('پروفایل', 'Profile') : context.tr('پروفایل مشتری', 'Customer profile')),
          Expanded(
            child: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              // Telegram contacts get the full Telegram profile on top.
              if (c.id.startsWith('tg:') && convs.isNotEmpty) ...[
                Padding(padding: EdgeInsets.symmetric(horizontal: -16 + 16), child: ClipRRect(borderRadius: BorderRadius.circular(20), child: TgProfileHeader(conv: convs.first))),
                SizedBox(height: 16),
              ] else if (convs.any((x) => x.channel == Channel.ig)) ...[
                // Instagram contacts: the full Instagram profile on top (like Telegram's)
                IgProfileHeader(conv: convs.firstWhere((x) => x.channel == Channel.ig)),
                SizedBox(height: 16),
              ] else ...[
                Center(child: Appear(child: Avatar(customer: c, size: 84))),
                SizedBox(height: 10),
                Center(child: AutoText(c.show(fa), textDirection: dirOf(c.show(fa)), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
                SizedBox(height: 4),
                Center(
                  child: AutoText('${me ? context.tr('آشنایی از', 'In touch for') : context.tr('مشتری از', 'Customer for')} ${ago(c.createdAt, fa)}',
                      style: TextStyle(fontSize: 13, color: C.sub)),
                ),
                SizedBox(height: 16),
              ],
              _actions(c, fa),
              if (!me) Row(children: [
                _stat(context.tr('سفارش', 'Orders'), num2(orders.length, fa)),
                SizedBox(width: 8),
                _stat(context.tr('مجموع خرید', 'Spent'), money(store.totalSpent(c.id), fa)),
                SizedBox(width: 8),
                _stat(context.tr('آخرین خرید', 'Last order'), last == null ? '—' : ago(last.createdAt, fa)),
              ]),

              SectionLabel(context.tr('برنامه‌ها', 'Apps')),
              if (convs.length > 1)
                Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    Icon(Icons.merge_rounded, size: 16, color: C.accent),
                    SizedBox(width: 6),
                    Expanded(
                      child: AutoText(me ? context.tr('تو چند برنامه پیام داده و پروفایلش یکی شده.', 'They wrote on several apps — merged into one profile.') : context.tr('این مشتری تو چند کانال پیام داده و پروفایلش یکی شده.', 'This customer wrote on several channels — merged into one profile.'),
                          style: TextStyle(fontSize: 13, color: C.accent)),
                    ),
                  ]),
                ),
              GroupCard(children: [
                for (final cv in convs)
                  Tap(
                    scale: 0.98,
                    onTap: () {
                      store.markRead(cv);
                      Navigator.of(context).push(CupertinoPageRoute(builder: (_) => ChatScreen(conversationId: cv.id)));
                    },
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(children: [
                        ChannelBadge(channel: cv.channel, border: false),
                        SizedBox(width: 10),
                        Expanded(
                          child: AutoText(cv.last?.show(fa) ?? '',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: C.text2)),
                        ),
                        SizedBox(width: 8),
                        AutoText(ago(cv.lastAt, fa), style: TextStyle(fontSize: 12, color: C.sub)),
                      ]),
                    ),
                  ),
              ]),

              if (convs.isNotEmpty) ...[
                SectionLabel(context.tr('اسم برای دستیار', 'Name for the assistant')),
                _asstNames(convs.first.id, fa),
              ],
              if (!me) CustomerMemoryCard(customer: c),
              SectionLabel(context.tr('برچسب‌ها', 'Tags')),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final t in shownTags(c.tags, me))
                  Tap(
                    onTap: () => store.removeTag(c, t),
                    label: context.tr('حذف برچسب', 'Remove tag'),
                    child: Container(
                      padding: EdgeInsetsDirectional.fromSTEB(12, 6, 8, 6),
                      decoration: squircle(color: C.accentSoft, radius: 16),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        AutoText(tagLabel(t, fa), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.accent)),
                        SizedBox(width: 4),
                        Icon(Icons.close_rounded, size: 15, color: C.accent),
                      ]),
                    ),
                  ),
                Tap(
                  onTap: () => _addTag(c),
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: C.pulseTrack)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.add_rounded, size: 16, color: C.accent),
                      SizedBox(width: 2),
                      AutoText(context.tr('برچسب', 'Tag'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.accent)),
                    ]),
                  ),
                ),
              ]),

              if (store.can(Perm.customerPhone)) ...[
              if (c.phone.isNotEmpty || c.address.isNotEmpty) Builder(builder: (_) {
                store.audit('phone', c.show(true), once: 'phone:${c.id}');
                return const SizedBox.shrink();
              }),
              SectionLabel(me ? context.tr('اطلاعات تماس', 'Contact') : context.tr('اطلاعات ارسال', 'Shipping details')),
              GroupCard(children: [
                for (final f in [
                  (context.tr('موبایل', 'Phone'), c.phone, (String v) => store.updateCustomer(c, phone: v), true),
                  if (!me) (context.tr('آدرس', 'Address'), c.address, (String v) => store.updateCustomer(c, address: v), false),
                  if (!me) (context.tr('کد پستی', 'Postal code'), c.postal, (String v) => store.updateCustomer(c, postal: v), true),
                ])
                  Padding(
                    padding: EdgeInsets.fromLTRB(14, 2, 14, 2),
                    child: TextFormField(
                      key: ValueKey('${c.id}-${f.$1}-${f.$2.isEmpty}'),
                      initialValue: f.$2,
                      textDirection: f.$4 ? TextDirection.ltr : null,
                      onChanged: f.$3,
                      style: TextStyle(fontSize: 15, color: C.ink),
                      decoration: InputDecoration(labelText: f.$1, labelStyle: TextStyle(color: C.sub), border: InputBorder.none),
                    ),
                  ),
              ]),
              ],

              SectionLabel(context.tr('یادداشت', 'Note')),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: squircle(color: C.group, radius: 16),
                child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
                  controller: _note,
                  minLines: 2,
                  maxLines: 5,
                  onChanged: (v) => store.setNote(c, v),
                  style: TextStyle(fontSize: 14, height: 1.6),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: hintOf(me ? context.tr('مثلاً: تولدش ۱۲ مهره', 'e.g. birthday on October 4') : context.tr('مثلاً: سایز ۴۲ می‌پوشه، رنگ تیره دوست داره', 'e.g. wears size 42, likes dark colors')),
                    hintStyle: TextStyle(color: C.sub, fontSize: 14),
                  ),
                )),
              ),

              if (!me) ...[
              SectionLabel(context.tr('سفارش‌ها', 'Orders')),
              if (orders.isEmpty)
                AutoText(context.tr('هنوز سفارشی ثبت نشده.', 'No orders yet.'), style: TextStyle(color: C.sub, fontSize: 14)),
              if (orders.isNotEmpty)
                GroupCard(children: [for (final o in orders) OrderRow(order: o, showCustomer: false)]),
              SizedBox(height: 14),
              PrimaryButton(
                label: context.tr('ثبت سفارش جدید', 'New order'),
                icon: Icons.add_shopping_cart_rounded,
                onTap: () async {
                  final o = await showCreateOrderSheet(context, c.id);
                  if (o != null && context.mounted) {
                    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => OrderDetailScreen(orderId: o.id)));
                  }
                },
              ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }

  /// How you call this person when you talk to the assistant («ماهک»، «خانم رضایی»):
  /// say it and this chat opens, whatever their account name is.
  Widget _asstNames(String convId, bool fa) {
    final names = AsstMemory.I.namesOf(convId);
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final n in names)
        Tap(
          onTap: () {
            AsstMemory.I.forgetName(n);
            setState(() {});
          },
          label: context.tr('حذف', 'Remove'),
          child: Container(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 8, 6),
            decoration: squircle(color: C.accentSoft, radius: 16),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              AutoText(n, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.accent)),
              const SizedBox(width: 4),
              Icon(Icons.close_rounded, size: 15, color: C.accent),
            ]),
          ),
        ),
      Tap(
        onTap: () async {
          final ctl = TextEditingController();
          final v = await showDialog<String>(
            context: context,
            builder: (d) => AlertDialog(
              title: AutoText(context.tr('وقتی به دستیار می‌گی…', 'When you tell the assistant…')),
              content: Directionality(textDirection: fieldDir(), child: TextField(
                controller: ctl,
                autofocus: true,
                textDirection: fieldDir(),
                decoration: InputDecoration(hintText: hintOf(context.tr('مثلاً ماهک', 'e.g. Mahak'))),
                onSubmitted: (x) => Navigator.of(d).pop(x),
              )),
              actions: [
                TextButton(onPressed: () => Navigator.of(d).pop(), child: AutoText(context.tr('لغو', 'Cancel'))),
                TextButton(onPressed: () => Navigator.of(d).pop(ctl.text), child: AutoText(context.tr('ذخیره', 'Save'))),
              ],
            ),
          );
          if (v != null && v.trim().isNotEmpty) {
            AsstMemory.I.learnName(v.trim(), convId);
            if (mounted) setState(() {});
          }
        },
        label: context.tr('افزودن اسم', 'Add a name'),
        child: Container(
          padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 12, 6),
          decoration: squircle(color: C.group, radius: 16),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.add_rounded, size: 16, color: C.sub),
            const SizedBox(width: 4),
            AutoText(context.tr('اسمی که بهش می‌گی', 'What you call them'), style: TextStyle(fontSize: 13, color: C.sub)),
          ]),
        ),
      ),
    ]);
  }

  /// A row of round buttons like Telegram's profile: call · mute · search.
  Widget _actions(Customer c, bool fa) {
    final store = context.store;
    final conv = widget.conversationId == null ? null : store.conversation(widget.conversationId!);
    Widget b(IconData i, String label, VoidCallback onTap) => Expanded(
          child: Tap(
            scale: 0.95,
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            label: label,
            child: Container(
              height: 62,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: squircle(color: C.group, radius: 16),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(i, size: 22, color: C.accent),
                const SizedBox(height: 4),
                AutoText(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: C.accent)),
              ]),
            ),
          ),
        );
    final items = <Widget>[
      if (c.phone.trim().isNotEmpty)
        b(Icons.call_rounded, context.tr('تماس', 'Call'), () => launchUrl(Uri(scheme: 'tel', path: c.phone.trim())).catchError((_) => false)),
      if (conv != null)
        b(conv.muted ? Icons.notifications_active_rounded : Icons.notifications_off_rounded, conv.muted ? context.tr('صدادار', 'Unmute') : context.tr('بی‌صدا', 'Mute'), () {
          store.toggleMute(conv);
          setState(() {});
        }),
      if (widget.onSearch != null)
        b(Icons.search_rounded, context.tr('جستجو', 'Search'), () {
          Navigator.of(context).maybePop();
          widget.onSearch!();
        }),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.fromLTRB(0, 0, 0, 16), child: Row(children: items));
  }

  Widget _stat(String k, String v) => Expanded(
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: squircle(color: C.pulseBg, radius: 16),
          child: Column(children: [
            AutoText(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: C.botInk)),
            SizedBox(height: 2),
            AutoText(k, style: TextStyle(fontSize: 12, color: C.sub2)),
          ]),
        ),
      );
}

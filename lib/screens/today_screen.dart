import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/privacy.dart';
import '../app_state.dart';
import '../assistant/chat_ai.dart';
import '../channels/social.dart';
import '../data.dart';
import '../sales_radar.dart';
import '../server.dart' show ApiError;
import '../team.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_screen.dart';
import 'order_detail_screen.dart';
import 'receipt_review_screen.dart';
import '../books.dart';
import 'books_screen.dart';
import 'waitlist_screen.dart';

/// 22-12 (U1/U2): the radar's list and the card with four numbers became one line above the
/// chats and this screen: the day's jobs, one at a time.
String todayTitle(RadarKind k, bool fa) => switch (k) {
      RadarKind.confirm => fa ? 'رسید منتظر تأیید' : 'Receipt to confirm',
      RadarKind.waiting => fa ? 'منتظر جوابته' : 'Waiting for you',
      RadarKind.follow => fa ? 'قرارِ امروز' : 'Planned for today',
      RadarKind.receipt => fa ? 'شاید رسید فرستاده' : 'Maybe a receipt',
      RadarKind.unpaid => fa ? 'پرداخت‌نشده' : 'Not paid yet',
      RadarKind.unshipped => fa ? 'آماده‌ی ارسال' : 'Ready to ship',
      RadarKind.debt => fa ? 'موعد پول' : 'Money due',
      RadarKind.asked => fa ? 'پرسید و نخرید' : 'Asked, didn’t buy',
      RadarKind.restock => fa ? 'موجود شد' : 'Back in stock',
      RadarKind.old => fa ? 'مشتری قدیمی' : 'Past customer',
    };

/// «۵ جواب، ۲ یادآوری پرداخت» — what the number is made of.
String todayParts(List<RadarItem> items, bool fa) {
  int n(Set<RadarKind> k) => items.where((i) => k.contains(i.kind)).length;
  final replies = n({RadarKind.waiting}), pay = n({RadarKind.unpaid}), rec = n({RadarKind.confirm, RadarKind.receipt}), ship = n({RadarKind.unshipped});
  final other = items.length - replies - pay - rec - ship;
  final parts = [
    if (replies > 0) fa ? '${num2(replies, true)} جواب' : '$replies ${replies == 1 ? 'reply' : 'replies'}',
    if (rec > 0) fa ? '${num2(rec, true)} رسید' : '$rec receipt${rec == 1 ? '' : 's'}',
    if (pay > 0) fa ? '${num2(pay, true)} یادآوری پرداخت' : '$pay payment reminder${pay == 1 ? '' : 's'}',
    if (ship > 0) fa ? '${num2(ship, true)} ارسال' : '$ship to ship',
    if (other > 0) fa ? '${num2(other, true)} پیگیری' : '$other follow-up${other == 1 ? '' : 's'}',
  ];
  return parts.take(3).join(fa ? '، ' : ', ');
}

/// Above the chats: how many jobs there are today, and «شروع». Nothing to do = no line at all.
class TodayLine extends StatelessWidget {
  const TodayLine({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final items = SalesRadar(store).items;
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Tap(
        scale: 0.985,
        label: context.tr('کارهای امروز', 'Today’s jobs'),
        onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const TodayScreen())),
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
          decoration: squircle(color: C.accentSoft, radius: 18),
          child: Row(children: [
            Container(
              height: 38,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(color: C.accentFill, borderRadius: BorderRadius.circular(19)),
              child: AutoText(context.tr('شروع', 'Start'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: fa ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
                AutoText(fa ? '${num2(items.length, true)} کار برای امروز' : '${items.length} ${items.length == 1 ? 'job' : 'jobs'} for today',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
                AutoText(todayParts(items, fa), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.5, color: C.sub2)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  List<RadarItem>? _queue;
  int _at = 0;
  int _done = 0, _later = 0;
  bool _list = false;
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _writing = false;
  int _turn = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_queue != null) return;
    _queue = List.of(SalesRadar(context.store).items);
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Still worth asking about? (answered meanwhile in the chat, on another phone, paid…)
  bool _live(AppState store, RadarItem it) {
    final c = it.conversationId == null ? null : store.conversation(it.conversationId!);
    if (it.conversationId != null && c == null) return false;
    return switch (it.kind) {
      RadarKind.waiting => store.needsYou(c!),
      RadarKind.follow => c?.followUp != null,
      RadarKind.confirm || RadarKind.unpaid || RadarKind.receipt => it.order?.status == OrderStatus.pending,
      RadarKind.unshipped => it.order?.status == OrderStatus.paid && (it.order?.tracking.isEmpty ?? false),
      _ => true,
    };
  }

  RadarItem? get _now => _at < _queue!.length ? _queue![_at] : null;

  void _load() {
    final store = context.store;
    _turn++;
    _writing = false;
    while (_at < _queue!.length && !_live(store, _queue![_at])) {
      _at++;
    }
    final it = _now;
    final c = it?.conversationId == null ? null : store.conversation(it!.conversationId!);
    final fa = store.writeFaFor(c);
    _text.text = it == null ? '' : ((it.kind == RadarKind.waiting ? store.aiDrafts[it.conversationId] : (fa ? it.draftFa : it.draftEn ?? it.draftFa)) ?? '');
  }

  void _next() {
    if (!mounted) return;
    setState(() {
      _at++;
      _load();
    });
  }

  void _skip() {
    final it = _now;
    if (it == null) return;
    HapticFeedback.selectionClick();
    context.store.snoozeRadar(it.key);
    _later++;
    _next();
  }

  void _send(RadarItem it, Conversation c) {
    final store = context.store;
    final t = _text.text.trim();
    if (t.isEmpty || demoBlocked(context)) return;
    HapticFeedback.lightImpact();
    store.aiDrafts.remove(c.id);
    store.send(c, t);
    store.markRead(c);
    if (it.kind == RadarKind.follow) store.setFollowUp(c, null);
    // F31: a reminder that went is done for today (it used to stay in the list as «یادآوری»)
    if (it.kind != RadarKind.waiting && it.kind != RadarKind.follow) store.snoozeRadar(it.key);
    _done++;
    _next();
  }

  Future<void> _ai(Conversation c) async {
    final store = context.store;
    final fa = store.isFa;
    final turn = _turn;
    if (!await AiPrivacy.ensure(fa: fa) || !mounted || turn != _turn) return;
    setState(() => _writing = true);
    final before = _text.text;
    try {
      final t = await ChatAi.run(store, c, '', fa: store.writeFaFor(c), draft: _text.text, onPiece: (x) {
        if (mounted && turn == _turn) _text.text = x;
      });
      if (mounted && turn == _turn) _text.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
    } on ApiError catch (e) {
      if (mounted && turn == _turn) _text.text = before;
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted && turn == _turn) _text.text = before;
      if (mounted) toast(context, fa ? 'نشد؛ اینترنت رو ببین و دوباره بزن' : 'Didn’t work — check your connection and try again');
    }
    if (mounted && turn == _turn) setState(() => _writing = false);
  }

  Future<void> _open(Widget page) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => page));
    if (!mounted) return;
    // back from the chat or the order: done there = on to the next one
    final it = _now;
    if (it != null && !_live(context.store, it)) {
      _done++;
      _next();
    } else {
      setState(() {});
    }
  }

  /// Why this can't be sent from here (Instagram's own window), or null.
  String? _closed(Conversation? c) {
    if (c == null || c.channel != Channel.ig || !c.id.contains(':')) return null;
    if (SocialAdapter.windowOf(c) != ReplyWindow.closed) return null;
    return context.tr('از آخرین پیامش بیشتر از ۷ روز گذشته؛ اینستاگرام تا خودش پیام نده اجازه‌ی جواب نمی‌ده.',
        'More than 7 days since their last message — Instagram allows a reply only after they write again.');
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final q = _queue!;
    final it = _now;
    final total = q.length;
    return Scaffold(
      backgroundColor: C.canvas,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(children: [
              BackHeader(
                title: context.tr('امروز', 'Today'),
                trailing: it == null
                    ? null
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                        AutoText(context.tr('${num2(_at + 1, true)} از ${num2(total, true)}', '${_at + 1} of $total'),
                            style: TextStyle(fontSize: 15, color: C.sub2)),
                        const SizedBox(width: 4),
                        Tap(
                          onTap: () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            setState(() => _list = !_list);
                          },
                          label: _list ? context.tr('یکی‌یکی', 'One at a time') : context.tr('همه با هم', 'Show all'),
                          child: SizedBox(width: 44, height: 44, child: Icon(_list ? Icons.view_carousel_outlined : Icons.format_list_bulleted_rounded, size: 22, color: C.ink)),
                        ),
                      ]),
              ),
              if (it != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: total == 0 ? 0 : _at / total),
                      duration: Motion.d(420),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 4, color: C.accent, backgroundColor: C.accentSoft),
                    ),
                  ),
                ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: Motion.d(360),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  layoutBuilder: (cur, prev) => Stack(alignment: Alignment.topCenter, children: [...prev, if (cur != null) cur]),
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(position: Tween(begin: Offset(child.key == ValueKey('job-$_at') ? 0.12 : -0.12, 0), end: Offset.zero).animate(a), child: child),
                  ),
                  child: it == null
                      ? _End(key: const ValueKey('end'), done: _done, later: _later, empty: total == 0)
                      : _list
                          ? _all(store)
                          : KeyedSubtree(key: ValueKey('job-$_at'), child: _card(store, it)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  /// Everything left, to pick one.
  Widget _all(AppState store) {
    final fa = store.isFa;
    final q = _queue!;
    return ListView(key: const ValueKey('list'), padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), children: [
      for (var i = _at; i < q.length; i++)
        if (_live(store, q[i]))
          Tap(
            scale: 0.985,
            onTap: () => setState(() {
              // the picked one comes next; the rest keep their order
              final x = q.removeAt(i);
              q.insert(_at, x);
              _list = false;
              _load();
            }),
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              constraints: const BoxConstraints(minHeight: 64),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: squircle(color: C.card, radius: 16),
              child: Row(children: [
                _face(store, q[i], 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    AutoText(q[i].name(fa), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
                    AutoText(todayTitle(q[i].kind, fa), maxLines: 1, style: TextStyle(fontSize: 13, height: 1.5, color: C.sub2)),
                  ]),
                ),
                if (q[i].at != null) AutoText(ago(q[i].at!, fa), style: TextStyle(fontSize: 13, color: C.sub)),
              ]),
            ),
          ),
    ]);
  }

  Widget _face(AppState store, RadarItem it, double size) {
    final conv = it.conversationId == null ? null : store.conversation(it.conversationId!);
    if (it.customerId != null) return Avatar(customer: store.customer(it.customerId!), channel: conv?.channel, size: size);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: C.greenBg, shape: BoxShape.circle),
      child: Icon(it.kind == RadarKind.debt ? Icons.payments_rounded : Icons.inventory_2_rounded, size: size * 0.46, color: C.greenInk),
    );
  }

  Widget _card(AppState store, RadarItem it) {
    final fa = store.isFa;
    final c = it.conversationId == null ? null : store.conversation(it.conversationId!);
    final writes = const {RadarKind.waiting, RadarKind.follow, RadarKind.unpaid, RadarKind.asked, RadarKind.old}.contains(it.kind) && c != null && store.can(Perm.reply);
    final closed = writes ? _closed(c) : null;
    final quote = fa ? it.quote : (it.quoteEn.isEmpty ? it.quote : it.quoteEn);
    final (goLabel, goPage) = switch (it.kind) {
      RadarKind.confirm => (context.tr('دیدن رسید', 'See the receipt'), const ReceiptReviewScreen() as Widget),
      RadarKind.unshipped => (context.tr('ثبت کد رهگیری', 'Add tracking'), OrderDetailScreen(orderId: it.order!.id)),
      RadarKind.debt => (context.tr('طلب و بدهی', 'Debts'), const DebtsScreen()),
      RadarKind.restock => (context.tr('خبرشون کن', 'Tell them'), WaitlistScreen()),
      RadarKind.receipt when c != null => (context.tr('دیدن عکس تو چت', 'See it in the chat'), ChatScreen(conversationId: c.id)),
      _ when c != null => (context.tr('باز کردن چت', 'Open the chat'), ChatScreen(conversationId: c.id)),
      _ when it.order != null => (context.tr('باز کردن سفارش', 'Open the order'), OrderDetailScreen(orderId: it.order!.id)),
      _ => ('', const SizedBox.shrink() as Widget),
    };
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: squircle(color: C.card, radius: 22),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              _face(store, it, 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  AutoText(it.name(fa), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
                  AutoText(
                    it.at == null
                        ? todayTitle(it.kind, fa)
                        : it.kind == RadarKind.waiting
                            ? context.tr('${ago(it.at!, true)} منتظره', 'waiting ${ago(it.at!, false)}')
                            : '${todayTitle(it.kind, fa)}${fa ? '، ' : ', '}${agoText(it.at!, fa)}',
                    style: TextStyle(fontSize: 14, height: 1.5, color: it.kind == RadarKind.waiting ? C.amberText : C.sub2),
                  ),
                ]),
              ),
            ]),
            if (quote.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: squircle(color: C.group, radius: 16),
                child: AutoText(quote, textDirection: dirOf(quote), textAlign: TextAlign.start, maxLines: 6, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, height: 1.6, color: C.ink)),
              ),
            ],
            if (it.kind != RadarKind.waiting) ...[
              const SizedBox(height: 12),
              AutoText(it.line(fa), style: TextStyle(fontSize: 15, height: 1.6, color: C.text2)),
            ],
            if (writes && closed == null) ...[
              const SizedBox(height: 14),
              Container(
                constraints: const BoxConstraints(minHeight: 92),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: C.line2)),
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _text,
                  builder: (_, v, __) => Directionality(textDirection: v.text.trim().isEmpty ? fieldDir() : dirOf(v.text), child: TextField(
                    controller: _text,
                    focusNode: _focus,
                    minLines: 3,
                    maxLines: 7,
                    textDirection: v.text.trim().isEmpty ? fieldDir() : dirOf(v.text),
                    style: TextStyle(fontSize: 16, height: 1.6, color: C.ink),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      border: InputBorder.none,
                      hintText: hintOf(_writing ? context.tr('داره می‌نویسه…', 'Writing…') : context.tr('جوابت رو بنویس', 'Write your reply')),
                      hintStyle: TextStyle(fontSize: 16, height: 1.6, color: C.sub),
                    ),
                  )),
                ),
              ),
              if (ChatAi.available && !store.settings.aiOff)
                Align(
                  alignment: fa ? Alignment.centerRight : Alignment.centerLeft,
                  child: Tap(
                    onTap: _writing || demoBlockedQuiet(store) ? null : () => _ai(c),
                    label: context.tr('پیشنهاد جواب', 'Suggest a reply'),
                    child: SizedBox(
                      height: 44,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (_writing) const CupertinoActivityIndicator(radius: 8) else Icon(Icons.auto_awesome_rounded, size: 18, color: C.accent),
                        const SizedBox(width: 6),
                        AutoText(_writing ? context.tr('داره می‌نویسه', 'Writing') : context.tr('پیشنهاد جواب', 'Suggest a reply'),
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.accent)),
                      ]),
                    ),
                  ),
                )
              else
                const SizedBox(height: 14),
            ] else if (closed != null) ...[
              const SizedBox(height: 12),
              AutoText(closed, style: TextStyle(fontSize: 14, height: 1.6, color: C.amberText)),
              const SizedBox(height: 14),
            ] else
              const SizedBox(height: 16),
            if (writes && closed == null)
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _text,
                builder: (_, v, __) {
                  final ok = v.text.trim().isNotEmpty && !_writing;
                  return Row(children: [
                    Expanded(child: _Quiet(context.tr('بعداً', 'Later'), _skip)),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: Opacity(
                        opacity: ok ? 1 : 0.4,
                        child: IgnorePointer(ignoring: !ok, child: PrimaryButton(label: context.tr('بفرست', 'Send'), onTap: () => _send(it, c))),
                      ),
                    ),
                  ]);
                },
              )
            else
              Row(children: [
                Expanded(child: _Quiet(context.tr('بعداً', 'Later'), _skip)),
                if (goLabel.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  Expanded(flex: 2, child: PrimaryButton(label: goLabel, onTap: () => _open(goPage))),
                ],
              ]),
          ]),
        ),
        if (writes && closed == null)
          Tap(
            onTap: () {
              // what you typed here goes along to the chat's box
              final t = _text.text.trim();
              _open(ChatScreen(conversationId: c.id, draft: t.isEmpty ? null : t));
            },
            child: SizedBox(
              height: 48,
              child: Center(child: AutoText(context.tr('باز کردن چت', 'Open the chat'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.accent))),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: AutoText(context.tr('«بعداً» یعنی تا فردا صبح کنار می‌ره؛ اگه خودش پیام بده زودتر برمی‌گرده.', '“Later” puts it aside until tomorrow morning; a new message brings it back sooner.'),
              textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.6, color: C.sub)),
        ),
      ],
    );
  }
}

/// The sample shop has no AI of its own.
bool demoBlockedQuiet(AppState store) => store.isDemo;

class _Quiet extends StatelessWidget {
  const _Quiet(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        scale: 0.97,
        child: Container(
          height: 50,
          alignment: Alignment.center,
          decoration: squircle(color: C.chip, radius: 16),
          child: AutoText(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
        ),
      );
}

/// The end of the day's jobs: what you did, and the shop in three plain lines.
class _End extends StatelessWidget {
  const _End({super.key, required this.done, required this.later, required this.empty});
  final int done, later;
  final bool empty;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day), yday = DateTime(now.year, now.month, now.day - 1);
    final rows = <(IconData, String)>[];
    if (store.can(Perm.reports) && !store.settings.personal) {
      final sold = SalesRadar(store).todaySales;
      final y = store.orders.where((o) => o.status != OrderStatus.canceled && !o.createdAt.isBefore(yday) && o.createdAt.isBefore(today)).toList();
      final ship = store.orders.where((o) => o.status == OrderStatus.paid).length;
      final low = store.products.where((p) => p.active && p.stock.isNotEmpty && p.totalStock <= 2).length;
      rows.addAll([
        if (sold > 0) (Icons.payments_outlined, context.tr('فروش امروز: ${money(sold, true)}', 'Sold today: ${money(sold, false)}')),
        if (y.isNotEmpty)
          (Icons.history_rounded, context.tr('دیروز ${num2(y.length, true)} سفارش، ${money(Books.sold(store.orders, yday, today), true)}', 'Yesterday: ${y.length} orders, ${money(Books.sold(store.orders, yday, today), false)}')),
        if (ship > 0) (Icons.local_shipping_outlined, context.tr('${num2(ship, true)} سفارش آماده‌ی ارسال', '$ship orders ready to ship')),
        if (low > 0) (Icons.inventory_2_outlined, context.tr('${num2(low, true)} محصول داره تموم می‌شه', '$low products running low')),
      ]);
    }
    final did = [
      if (done > 0) context.tr('${num2(done, true)} تا انجام دادی', '$done done'),
      if (later > 0) context.tr('${num2(later, true)} تا موند برای فردا', '$later left for tomorrow'),
    ].join(fa ? '، ' : ', ');
    return ListView(padding: const EdgeInsets.fromLTRB(24, 56, 24, 24), children: [
      Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: Motion.d(520),
          curve: Curves.easeOutBack,
          builder: (_, v, child) => Transform.scale(scale: 0.7 + 0.3 * v, child: child),
          child: Container(width: 76, height: 76, decoration: BoxDecoration(color: C.greenBg, shape: BoxShape.circle), child: Icon(Icons.check_rounded, size: 40, color: C.greenInk)),
        ),
      ),
      const SizedBox(height: 18),
      AutoText(empty ? context.tr('فعلاً کاری نمونده', 'Nothing left to do') : context.tr('کارهای امروز تموم شد', 'That’s today done'),
          textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: C.ink)),
      const SizedBox(height: 6),
      AutoText(did.isEmpty ? context.tr('هر وقت کسی منتظرت باشه، اینجا می‌بینیش.', 'When someone is waiting for you, it shows up here.') : did,
          textAlign: TextAlign.center, style: TextStyle(fontSize: 15, height: 1.6, color: C.sub2)),
      if (rows.isNotEmpty) ...[
        const SizedBox(height: 26),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: squircle(color: C.card, radius: 18),
          child: Column(children: [
            for (final (i, t) in rows)
              SizedBox(
                height: 46,
                child: Row(children: [
                  Icon(i, size: 20, color: C.sub2),
                  const SizedBox(width: 12),
                  Expanded(child: AutoText(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: C.ink))),
                ]),
              ),
          ]),
        ),
      ],
      const SizedBox(height: 22),
      _Quiet(context.tr('برگشت به گفتگوها', 'Back to chats'), () => Navigator.of(context).maybePop()),
    ]);
  }
}

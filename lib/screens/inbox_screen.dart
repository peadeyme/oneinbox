import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_screen.dart';
import 'connect_screen.dart';
import 'splash_screen.dart';

class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  String _filter = 'all';
  String _query = '';

  void _open(Widget page) => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final q = _query.trim().toLowerCase();
    final all = store.sortedConversations;
    final list = all.where((c) {
      final okFilter = _filter == 'all' || (_filter == 'waiting' ? c.status == ConvStatus.waiting : c.channel.id == _filter);
      if (!okFilter) return false;
      if (q.isEmpty) return true;
      final cust = store.customer(c.customerId);
      return cust.name.contains(q) ||
          cust.nameEn.toLowerCase().contains(q) ||
          c.messages.any((m) => m.text.contains(q) || (m.textEn ?? '').toLowerCase().contains(q));
    }).toList();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          _header(store),
          _search(),
          _tabs(store, fa),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                if (q.isEmpty) _PulseCard(stats: store.todayStats()),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  switchInCurve: kEase,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0, 0.02), end: Offset.zero).animate(a),
                      child: child,
                    ),
                  ),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topCenter,
                    children: [...previous, if (current != null) current],
                  ),
                  child: Column(
                    key: ValueKey(_filter + q),
                    children: [
                      if (list.isEmpty)
                        EmptyState(
                          icon: Icons.inbox_outlined,
                          title: context.tr('اینجا خالیه', 'Nothing here'),
                          body: context.tr('گفتگویی با این فیلتر پیدا نشد.', 'No conversations match this filter.'),
                        ),
                      for (final c in list)
                        _ChatRow(
                          key: ValueKey(c.id),
                          conv: c,
                          onTap: () {
                            store.markRead(c);
                            _open(ChatScreen(conversationId: c.id));
                          },
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  Widget _header(AppState store) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 12, 6),
      child: Row(children: [
        const InzoMark(size: 36),
        const SizedBox(width: 6),
        const Text('inzo',
            style: TextStyle(fontFamily: 'Poppins', fontSize: 24, fontWeight: FontWeight.w500, letterSpacing: -0.4, color: C.ink)),
        if (store.settings.demoMode) ...[
          const SizedBox(width: 8),
          Pill(text: context.tr('دمو', 'Demo'), bg: C.accentSoft, ink: C.accent, size: 10),
        ],
        const Spacer(),
        Tap(
          onTap: store.toggleLang,
          label: context.tr('Switch to English', 'تغییر به فارسی'),
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(18)),
            child: Text(context.tr('EN', 'فا'),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF4A4A55))),
          ),
        ),
        Tap(
          onTap: () => _open(const ConnectScreen()),
          label: context.tr('اتصال کانال', 'Connect a channel'),
          child: const SizedBox(width: 44, height: 44, child: Icon(Icons.add_rounded, size: 26, color: C.ink)),
        ),
      ]),
    );
  }

  Widget _search() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(13)),
        child: Row(children: [
          const Icon(Icons.search_rounded, size: 20, color: C.sub),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              style: const TextStyle(fontSize: 14, color: C.ink),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: context.tr('جستجو در گفتگوها', 'Search conversations'),
                hintStyle: const TextStyle(color: C.sub, fontSize: 14),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _tabs(AppState store, bool fa) {
    final waiting = store.conversations.where((c) => c.status == ConvStatus.waiting).length;
    final defs = <(String, String, int)>[
      ('all', context.tr('همه', 'All'), store.conversations.length),
      ('waiting', context.tr('منتظر تو', 'Needs you'), waiting),
      ('ig', context.tr('اینستاگرام', 'Instagram'), 0),
      ('wa', context.tr('واتساپ', 'WhatsApp'), 0),
      ('tg', context.tr('تلگرام', 'Telegram'), 0),
    ];
    return Container(
      height: 46,
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final d in defs)
            Tap(
              scale: 0.97,
              onTap: () {
                if (_filter != d.$1) setState(() => _filter = d.$1);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                curve: kEase,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: _filter == d.$1 ? C.accent : Colors.transparent, width: 2.5)),
                ),
                child: Row(children: [
                  AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 220),
                    style: TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 14,
                      fontWeight: _filter == d.$1 ? FontWeight.w800 : FontWeight.w600,
                      color: _filter == d.$1 ? C.ink : C.sub,
                    ),
                    child: Text(d.$2),
                  ),
                  if (d.$3 > 0) ...[
                    const SizedBox(width: 6),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 240),
                      height: 18,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _filter == d.$1 ? C.accent : const Color(0xFFECECF0),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(num2(d.$3, fa),
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: _filter == d.$1 ? Colors.white : const Color(0xFF4A4A55),
                          )),
                    ),
                  ],
                ]),
              ),
            ),
        ],
      ),
    );
  }
}

class _PulseCard extends StatelessWidget {
  const _PulseCard({required this.stats});

  final (int, int, int) stats;

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final (incoming, bot, waiting) = stats;
    final total = (bot + waiting) == 0 ? 1 : bot + waiting;
    final botFlex = ((bot / total) * 100).round().clamp(1, 99).toInt();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: C.pulseBg, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.auto_awesome_rounded, size: 16, color: C.accent),
          const SizedBox(width: 8),
          Text(context.tr('خلاصه‌ی امروز', "Today's pulse"),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.accent)),
        ]),
        const SizedBox(height: 8),
        Text(
          fa
              ? '${num2(incoming, true)} پیام جدید داشتی؛ ربات ${num2(bot, true)} تا رو جواب داد و ${num2(waiting, true)} گفتگو منتظر توئه.'
              : '$incoming new messages. The assistant answered $bot — $waiting conversations are waiting for you.',
          style: const TextStyle(fontSize: 14, color: C.text2, height: 1.55),
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: Container(
            height: 6,
            color: C.pulseTrack,
            child: Row(children: [
              Expanded(flex: botFlex, child: const GrowBar(color: C.accent, height: 6, delay: 200)),
              Expanded(flex: 100 - botFlex, child: const GrowBar(color: C.amberBar, height: 6, delay: 900, ms: 700)),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('${context.tr('ربات', 'Assistant')} · ${num2(bot, fa)}', style: const TextStyle(fontSize: 12, color: C.sub2)),
          Text('${context.tr('تو', 'You')} · ${num2(waiting, fa)}', style: const TextStyle(fontSize: 12, color: C.sub2)),
        ]),
      ]),
    );
  }
}

class _ChatRow extends StatelessWidget {
  const _ChatRow({super.key, required this.conv, required this.onTap});

  final Conversation conv;
  final VoidCallback onTap;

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
        MsgKind.receipt => context.tr('🧾 رسید واریز', '🧾 Transfer receipt'),
        MsgKind.invoice => context.tr('📄 فاکتور', '📄 Invoice'),
        MsgKind.payLink => context.tr('🔗 لینک پرداخت', '🔗 Payment link'),
        _ => last.show(fa),
      };
    }
    return Tap(
      onTap: onTap,
      scale: 0.985,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Avatar(customer: cust, channel: conv.channel),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              padding: const EdgeInsets.only(bottom: 10),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.rowLine))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text(cust.show(fa),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  ),
                  Text(ago(conv.lastAt, fa), style: const TextStyle(fontSize: 12, color: C.sub)),
                ]),
                const SizedBox(height: 3),
                Row(children: [
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      layoutBuilder: (current, previous) => Stack(
                        alignment: AlignmentDirectional.centerStart,
                        children: [...previous, if (current != null) current],
                      ),
                      child: Text(preview,
                          key: ValueKey(preview),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, color: conv.typing ? C.accent : C.sub2)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (conv.status == ConvStatus.waiting) Pill(text: context.tr('منتظر تو', 'Needs you'), bg: C.amberBg, ink: C.amberText),
                  if (conv.status == ConvStatus.bot)
                    Row(children: [
                      const Icon(Icons.smart_toy_outlined, size: 14, color: C.accent),
                      const SizedBox(width: 4),
                      Text(context.tr('ربات جواب داد', 'Auto-replied'),
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: C.accent)),
                    ]),
                  if (conv.status == ConvStatus.done) const Icon(Icons.done_all_rounded, size: 17, color: C.accent),
                  if (conv.unread > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      constraints: const BoxConstraints(minWidth: 20),
                      height: 20,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(10)),
                      child: Text(num2(conv.unread, fa),
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700, height: 1.2)),
                    ),
                  ],
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

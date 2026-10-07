import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_screen.dart';
import 'connect_screen.dart';

class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  String _filter = 'all';

  List<Chat> get _chats => demoChats
      .where((c) =>
          _filter == 'all' ||
          (_filter == 'waiting' ? c.status == ChatStatus.waiting : c.channel.id == _filter))
      .toList();

  void _open(Widget page) {
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        switchInCurve: kEase,
        child: KeyedSubtree(
          key: ValueKey(app.lang),
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                _header(app),
                _search(),
                _tabs(),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      const _PulseCard(),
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
                          key: ValueKey(_filter),
                          children: [
                            for (final c in _chats)
                              _ChatRow(chat: c, onTap: () => _open(ChatScreen(chat: c))),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
                const _BottomNav(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(AppState app) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 12, 8),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(11)),
            child: const Icon(Icons.move_to_inbox_rounded, color: Colors.white, size: 19),
          ),
          const SizedBox(width: 10),
          const Text('OneInbox', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
          const Spacer(),
          Tap(
            onTap: app.toggleLang,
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
            label: context.tr('اتصال تلگرام', 'Connect Telegram'),
            child: const SizedBox(width: 44, height: 44, child: Icon(Icons.add_rounded, size: 26, color: C.ink)),
          ),
        ],
      ),
    );
  }

  Widget _search() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(13)),
        child: Row(
          children: [
            const Icon(Icons.search_rounded, size: 20, color: C.sub),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                style: const TextStyle(fontSize: 14, color: C.ink),
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  hintText: context.tr('جستجو در گفتگوها', 'Search conversations'),
                  hintStyle: const TextStyle(color: C.sub, fontSize: 14),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabs() {
    final fa = context.isFa;
    final waiting = demoChats.where((c) => c.status == ChatStatus.waiting).length;
    final defs = <(String, String, int)>[
      ('all', context.tr('همه', 'All'), demoChats.length),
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
                  border: Border(
                    bottom: BorderSide(color: _filter == d.$1 ? C.accent : Colors.transparent, width: 2.5),
                  ),
                ),
                child: Row(
                  children: [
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
                        child: Text(
                          fa ? faDigits('${d.$3}') : '${d.$3}',
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: _filter == d.$1 ? Colors.white : const Color(0xFF4A4A55),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PulseCard extends StatelessWidget {
  const _PulseCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: C.pulseBg, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.auto_awesome_rounded, size: 16, color: C.accent),
            const SizedBox(width: 8),
            Text(context.tr('خلاصه‌ی امروز', "Today's pulse"),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.accent)),
          ]),
          const SizedBox(height: 8),
          Text(
            context.tr('۱۲ پیام جدید داشتی؛ ربات ۸ تا رو جواب داد و ۴ گفتگو منتظر توئه.',
                '12 new messages today. The assistant handled 8 — 4 conversations are waiting for you.'),
            style: const TextStyle(fontSize: 14, color: C.text2, height: 1.55),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: Container(
              height: 6,
              color: C.pulseTrack,
              child: const Row(children: [
                Expanded(flex: 67, child: GrowBar(color: C.accent, height: 6, delay: 200)),
                Expanded(flex: 33, child: GrowBar(color: C.amberBar, height: 6, delay: 900, ms: 700)),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(context.tr('ربات · ۸', 'Assistant · 8'), style: const TextStyle(fontSize: 12, color: C.sub2)),
              Text(context.tr('تو · ۴', 'You · 4'), style: const TextStyle(fontSize: 12, color: C.sub2)),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChatRow extends StatelessWidget {
  const _ChatRow({required this.chat, required this.onTap});

  final Chat chat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    return Tap(
      onTap: onTap,
      scale: 0.985,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Avatar(chat: chat),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                padding: const EdgeInsets.only(bottom: 10),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.rowLine))),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Text(fa ? chat.nameFa : chat.nameEn,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                      ),
                      Text(fa ? chat.timeFa : chat.timeEn, style: const TextStyle(fontSize: 12, color: C.sub)),
                    ]),
                    const SizedBox(height: 3),
                    Row(children: [
                      Expanded(
                        child: Text(fa ? chat.previewFa : chat.previewEn,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14, color: C.sub2)),
                      ),
                      const SizedBox(width: 8),
                      if (chat.status == ChatStatus.waiting)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: C.amberBg, borderRadius: BorderRadius.circular(10)),
                          child: Text(context.tr('منتظر تو', 'Needs you'),
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: C.amberText)),
                        ),
                      if (chat.status == ChatStatus.bot)
                        Row(children: [
                          const Icon(Icons.smart_toy_outlined, size: 14, color: C.accent),
                          const SizedBox(width: 4),
                          Text(context.tr('ربات جواب داد', 'Auto-replied'),
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: C.accent)),
                        ]),
                      if (chat.status == ChatStatus.done)
                        const Icon(Icons.done_all_rounded, size: 17, color: C.accent),
                      if (chat.unread > 0) ...[
                        const SizedBox(width: 6),
                        Container(
                          constraints: const BoxConstraints(minWidth: 20),
                          height: 20,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(10)),
                          child: Text(fa ? faDigits('${chat.unread}') : '${chat.unread}',
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700, height: 1.2)),
                        ),
                      ],
                    ]),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav();

  @override
  Widget build(BuildContext context) {
    final items = [
      (Icons.chat_bubble_rounded, context.tr('صندوق', 'Inbox')),
      (Icons.people_alt_outlined, context.tr('مشتری‌ها', 'Customers')),
      (Icons.receipt_long_outlined, context.tr('سفارش‌ها', 'Orders')),
      (Icons.tune_rounded, context.tr('تنظیمات', 'Settings')),
    ];
    return Container(
      decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: C.line))),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (var i = 0; i < items.length; i++)
                Tap(
                  child: SizedBox(
                    width: 72,
                    child: Column(children: [
                      Icon(items[i].$1, size: 23, color: i == 0 ? C.accent : C.sub),
                      const SizedBox(height: 3),
                      Text(items[i].$2,
                          style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: i == 0 ? FontWeight.w800 : FontWeight.w600,
                              color: i == 0 ? C.accent : C.sub)),
                    ]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

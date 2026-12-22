import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../channels/telegram.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_screen.dart';
import 'connect_screen.dart';

/// New message: your Telegram contacts (and, with permission, phone contacts that use Telegram).
class NewMessageScreen extends StatefulWidget {
  const NewMessageScreen({super.key});

  @override
  State<NewMessageScreen> createState() => _NewMessageScreenState();
}

class _NewMessageScreenState extends State<NewMessageScreen> {
  List<(int, String)> _contacts = [];
  bool _loading = true;
  String _q = '';

  TelegramAdapter? get _tg {
    final a = AppScope.read(context).hub.adapterFor(Channel.tg);
    return a is TelegramAdapter && a.isLive ? a : null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final tg = _tg;
    if (tg == null) {
      setState(() => _loading = false);
      return;
    }
    try {
      final list = await tg.contacts();
      if (mounted) setState(() => _contacts = list);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open(int userId) async {
    HapticFeedback.selectionClick();
    final id = await _tg?.openChatWith(userId);
    if (id == null || !mounted) return;
    Navigator.of(context).pushReplacement(CupertinoPageRoute(builder: (_) => ChatScreen(conversationId: id)));
  }

  @override
  Widget build(BuildContext context) {
    final tg = _tg;
    final list = _q.isEmpty ? _contacts : _contacts.where((c) => c.$2.toLowerCase().contains(_q.toLowerCase())).toList();
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: context.tr('پیام جدید', 'New message')),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: squircle(color: C.field, radius: 12),
              child: Row(children: [
                Icon(Icons.search_rounded, color: C.sub, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
                    onChanged: (v) => setState(() => _q = v),
                    onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                    style: TextStyle(color: C.ink),
                    decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf(context.tr('جستجوی مخاطب', 'Search contacts')), hintStyle: TextStyle(color: C.sub)),
                  )),
                ),
              ]),
            ),
          ),
          if (tg == null)
            Expanded(
              child: EmptyState(
                icon: Icons.send_rounded,
                title: context.tr('تلگرام وصل نیست', 'Telegram is not connected'),
                body: context.tr('برای پیام دادن به مخاطبین، اول تلگرام رو وصل کن.', 'Connect Telegram to message your contacts.'),
              ),
            )
          else ...[
            Tap(
              scale: 0.99,
              onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => ConnectScreen())),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(children: [
                  Container(width: 40, height: 40, decoration: BoxDecoration(color: C.field, shape: BoxShape.circle), child: Icon(Icons.hub_rounded, color: C.text2, size: 21)),
                  const SizedBox(width: 12),
                  Expanded(child: AutoText(context.tr('برنامه‌ها و تنظیمات اتصال', 'Apps and connection'), style: TextStyle(fontSize: 16, color: C.text2))),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 4),
              child: Align(alignment: AlignmentDirectional.centerStart, child: AutoText(context.tr('مخاطبین تلگرام', 'Telegram contacts'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.sub))),
            ),
            Expanded(
              child: _loading
                  ? ListView(children: [for (var i = 0; i < 8; i++) const SkeletonRow()])
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final c = list[i];
                        final user = TelegramService.I.users[c.$1];
                        final online = (user?['status'] as Map?)?['@type'] == 'userStatusOnline';
                        return Tap(
                          scale: 0.99,
                          onTap: () => _open(c.$1),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            child: Row(children: [
                              Container(
                                width: 44,
                                height: 44,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(color: C.accentSoft, shape: BoxShape.circle),
                                child: AutoText(c.$2.isEmpty ? '?' : c.$2.characters.first.toUpperCase(), style: TextStyle(fontWeight: FontWeight.w700, color: C.accent, fontSize: 18)),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  AutoText(c.$2, textDirection: dirOf(c.$2), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink)),
                                  AutoText(online ? context.tr('آنلاین', 'online') : context.tr('تلگرام', 'Telegram'), style: TextStyle(fontSize: 13, color: online ? C.accent : C.sub)),
                                ]),
                              ),
                            ]),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ]),
      ),
    );
  }
}

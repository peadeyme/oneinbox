import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';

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

  Future<void> _importPhone() async {
    final tg = _tg;
    if (tg == null) return;
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(context.tr('پیدا کردن مخاطبین گوشی در تلگرام', 'Find phone contacts on Telegram')),
        content: Text(context.tr('شماره‌های دفترچه‌تلفنت به تلگرام فرستاده می‌شه تا معلوم بشه کیا تلگرام دارن. این کار اختیاریه.',
            'Your phone numbers are sent to Telegram to see who uses it. This is optional.')),
        actions: [
          CupertinoDialogAction(child: Text(context.tr('نه', 'Not now')), onPressed: () => Navigator.of(ctx).pop(false)),
          CupertinoDialogAction(isDefaultAction: true, child: Text(context.tr('ادامه', 'Continue')), onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (!await FlutterContacts.requestPermission(readonly: true)) {
      if (mounted) toast(context, context.tr('اجازه‌ی دسترسی به مخاطبین داده نشد', 'Contacts permission was not granted'));
      return;
    }
    setState(() => _loading = true);
    final phone = await FlutterContacts.getContacts(withProperties: true);
    final people = <(String, String, String)>[
      for (final c in phone)
        for (final p in c.phones) (p.number, c.name.first.isEmpty ? c.displayName : c.name.first, c.name.last),
    ];
    final found = await tg.importPhoneContacts(people);
    if (!mounted) return;
    toast(context, context.tr('${num2(found, true)} نفر تو تلگرام پیدا شدن', '$found found on Telegram'));
    await _load();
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
              decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                Icon(Icons.search_rounded, color: C.sub, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    onChanged: (v) => setState(() => _q = v),
                    onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                    style: TextStyle(color: C.ink),
                    decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: context.tr('جستجوی مخاطب', 'Search contacts'), hintStyle: TextStyle(color: C.sub)),
                  ),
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
              onTap: _importPhone,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(children: [
                  Container(width: 40, height: 40, decoration: BoxDecoration(color: C.accentSoft, shape: BoxShape.circle), child: Icon(Icons.contacts_rounded, color: C.accent, size: 21)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(context.tr('پیدا کردن مخاطبین گوشی در تلگرام', 'Find phone contacts on Telegram'), style: TextStyle(fontSize: 15.5, color: C.accent, fontWeight: FontWeight.w600))),
                ]),
              ),
            ),
            Tap(
              scale: 0.99,
              onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => ConnectScreen())),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(children: [
                  Container(width: 40, height: 40, decoration: BoxDecoration(color: C.field, shape: BoxShape.circle), child: Icon(Icons.hub_rounded, color: C.text2, size: 21)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(context.tr('کانال‌ها و تنظیمات اتصال', 'Channels and connection'), style: TextStyle(fontSize: 15.5, color: C.text2))),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 4),
              child: Align(alignment: AlignmentDirectional.centerStart, child: Text(context.tr('مخاطبین تلگرام', 'Telegram contacts'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.sub))),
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
                                child: Text(c.$2.isEmpty ? '?' : c.$2.characters.first.toUpperCase(), style: TextStyle(fontWeight: FontWeight.w700, color: C.accent, fontSize: 18)),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(c.$2, textDirection: dirOf(c.$2), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink)),
                                  Text(online ? context.tr('آنلاین', 'online') : context.tr('تلگرام', 'Telegram'), style: TextStyle(fontSize: 12.5, color: online ? C.accent : C.sub)),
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

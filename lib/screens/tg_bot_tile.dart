import 'package:flutter/material.dart';

import '../app_state.dart';
import '../distribution.dart';
import '../settings_kit.dart';
import '../widgets.dart';
import 'account_screen.dart' show openLink;

/// Inzo's Telegram bot (@inzochatbot): website login codes, renewal reminders, app updates and support.
/// One tap links it to this account with a one-time link (no number to type).
class TgBotTile extends StatefulWidget {
  const TgBotTile({super.key});

  /// W9: the bot is linked to this account (as last seen).
  static bool get linked => _TgBotTileState.knownLinked;

  /// W9 / W14: asks the server once (for the checklist on the home screen).
  static Future<void> refresh() async {
    if (!Server.hasSession) return;
    try {
      final j = await Server.call('GET', '/bot');
      _TgBotTileState.knownLinked = j['linked'] == true;
    } catch (_) {}
  }

  @override
  State<TgBotTile> createState() => _TgBotTileState();
}

class _TgBotTileState extends State<TgBotTile> with WidgetsBindingObserver {
  /// W9: known linked (for the first-run checklist).
  static bool knownLinked = false;

  bool _ready = false;
  bool _linked = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // back from Telegram: show «connected» right away
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    if (!Server.hasSession) return;
    try {
      final j = await Server.call('GET', '/bot');
      if (mounted) setState(() {
        _ready = j['ready'] == true;
        _linked = j['linked'] == true;
      });
      knownLinked = j['linked'] == true;
    } catch (_) {}
  }

  Future<void> _open() async {
    if (demoBlocked(context) || _busy) return;
    setState(() => _busy = true);
    try {
      final j = await Server.call('POST', '/bot/link');
      if (mounted) await openLink(context, '${j['url']}');
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, context.tr('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const SizedBox.shrink();
    return STile(
      icon: Icons.send_rounded,
      color: const Color(0xFF2AABEE),
      title: context.tr('ربات تلگرام اینزو', 'Inzo on Telegram'),
      subtitle: _linked
          ? null
          : (context.store.team?.isMember ?? false)
              ? context.tr('خبر سفارش، رسید و فروش فروشگاه (اگه صاحبش روشن کرده باشه)', 'The shop’s orders, receipts and sales (if the owner turned it on)')
              : context.store.settings.personal ? context.tr('یادآوری تمدید و آپدیت‌ها', 'Renewal reminders and updates') : context.tr('کد ورود سایت، یادآوری تمدید و آپدیت‌ها', 'Website codes, renewal reminders and updates'),
      value: _linked ? context.tr('وصله', 'Linked') : context.tr('وصل کن', 'Link'),
      onTap: _open,
    );
  }
}

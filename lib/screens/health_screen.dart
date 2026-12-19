import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../connection_status.dart';
import '../data.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';
import 'settings_screen.dart' show ConnectedAppsPage;

enum Health { ok, slow, sending, connecting, down }

/// How one connected app is doing, worked out from what actually came in and went out.
class ChannelHealth {
  ChannelHealth(this.channel, this.state, {this.lastIn, this.lastOut, this.failed = 0, this.note});
  final Channel channel;
  final Health state;
  final DateTime? lastIn;
  final DateTime? lastOut;
  /// Your messages that failed to send in the last 24 hours.
  final int failed;
  final String? note;

  bool get problem => state == Health.down || state == Health.sending || state == Health.slow;

  /// Connected apps only (Telegram, Instagram, WhatsApp, Bale, Rubika).
  static List<ChannelHealth> all(AppState store) {
    final out = <ChannelHealth>[];
    final now = DateTime.now();
    for (final ch in [Channel.ig, Channel.tg, Channel.wa, Channel.bl, Channel.rb]) {
      if (!_connected(store, ch)) continue;
      DateTime? lastIn, lastOut;
      var failed = 0, failedRecent = 0, inWeek = 0;
      for (final c in store.conversations) {
        if (c.channel != ch) continue;
        final ms = c.messages;
        for (var i = ms.length - 1; i >= 0; i--) {
          final m = ms[i];
          final age = now.difference(m.at);
          if (age.inDays >= 7) break;
          if (m.sender == Sender.customer) {
            inWeek++;
            if (lastIn == null || m.at.isAfter(lastIn)) lastIn = m.at;
          } else if (m.mine) {
            if (m.status == -1) {
              if (age.inHours < 24) failed++;
              if (age.inHours < 2) failedRecent++;
            } else if (m.status >= 1 && (lastOut == null || m.at.isAfter(lastOut))) {
              lastOut = m.at;
            }
          }
        }
      }
      final net = _net(store, ch);
      var state = switch (net) {
        Net.offline => Health.down,
        Net.connecting || Net.proxy || Net.updating => Health.connecting,
        _ => Health.ok,
      };
      String? note;
      if (state == Health.ok && failedRecent > 0 && (lastOut == null || now.difference(lastOut).inHours >= 2 || failedRecent >= 3)) {
        state = Health.sending;
      }
      // a busy channel (≈ 3+ messages a day) gone quiet for 3 hours, in the daytime
      final busy = inWeek >= 20;
      if (state == Health.ok && busy && lastIn != null && now.difference(lastIn).inHours >= 3 && now.hour >= 10 && now.hour < 23) {
        state = Health.slow;
        note = 'quiet';
      }
      if (ch == Channel.ig || ch == Channel.wa) {
        final sa = store.socialFor(ch);
        final err = sa?.lastError;
        // C30: one failed check (often right at start-up) isn't «disconnected»
        if (err != null && err.isNotEmpty && (sa?.reallyDown ?? false)) {
          state = Health.down;
          note = 'error';
        }
      }
      out.add(ChannelHealth(ch, state, lastIn: lastIn, lastOut: lastOut, failed: failed, note: note));
    }
    return out;
  }

  static bool _connected(AppState store, Channel ch) => switch (ch) {
        Channel.tg => store.settings.tgConnected,
        Channel.ig => store.settings.igLinked,
        Channel.wa => store.settings.waLinked,
        Channel.bl || Channel.rb => (store.settings.botTokens[ch.id] ?? '').isNotEmpty,
        _ => false,
      };

  static Net _net(AppState store, Channel ch) {
    if (ch == Channel.ig || ch == Channel.wa) {
      final a = store.socialFor(ch);
      if (a == null) return Net.connecting;
      return a.isLive ? Net.ok : Net.connecting;
    }
    return ConnStatus.of(store, ch);
  }

  String label(bool fa) => switch (state) {
        Health.ok => fa ? 'سالم' : 'Healthy',
        Health.slow => fa ? 'ساکت شده' : 'Gone quiet',
        Health.sending => fa ? 'ارسال خطا داره' : 'Sending fails',
        Health.connecting => fa ? 'در حال اتصال' : 'Connecting',
        Health.down => fa ? 'قطع' : 'Disconnected',
      };

  Color get color => switch (state) {
        Health.ok => C.greenInk,
        Health.connecting || Health.slow || Health.sending => C.amberText,
        Health.down => C.red,
      };

  Color get bg => switch (state) {
        Health.ok => C.greenBg,
        Health.connecting || Health.slow || Health.sending => C.amberBg,
        Health.down => C.redBg,
      };

  /// One line for the banner in the chat list.
  String banner(bool fa) {
    final name = fa ? channel.nameFa : channel.nameEn;
    return switch (state) {
      Health.down => fa ? '$name قطعه؛ پیام‌هاش نمیاد' : '$name is disconnected — no messages coming in',
      Health.sending => fa ? 'ارسال پیام تو $name خطا داده' : 'Sending on $name is failing',
      Health.slow => fa ? '$name ${ago(lastIn!, true)} پیامی نیاورده' : 'No $name messages for ${ago(lastIn!, false)}',
      _ => '',
    };
  }
}

/// A thin warning above the chat list when a connected app has a real problem.
class HealthBanner extends StatelessWidget {
  const HealthBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final bad = ChannelHealth.all(store).where((h) => h.state == Health.down || h.state == Health.sending).toList();
    if (bad.isEmpty) return const SizedBox.shrink();
    final h = bad.first;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Tap(
        scale: 0.99,
        onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const HealthScreen())),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: squircle(color: h.bg, radius: 14),
          child: Row(children: [
            Icon(Icons.wifi_tethering_error_rounded, size: 18, color: h.color),
            const SizedBox(width: 8),
            Expanded(child: AutoText(h.banner(fa), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: h.color))),
            AutoText(context.tr('ببین', 'See'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: h.color)),
          ]),
        ),
      ),
    );
  }
}

/// Settings → Chats → Connection health: every connected app, what came in and went out.
class HealthScreen extends StatefulWidget {
  const HealthScreen({super.key});

  @override
  State<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends State<HealthScreen> {
  bool _busy = false;

  Future<void> _refresh() async {
    if (_busy) return;
    HapticFeedback.mediumImpact();
    setState(() => _busy = true);
    await context.store.pullRefresh('all');
    if (mounted) setState(() => _busy = false);
  }

  String _when(DateTime? t, bool fa) => t == null ? (fa ? 'هنوز نه' : 'not yet') : (ago(t, fa) == (fa ? 'الان' : 'now') ? (fa ? 'الان' : 'now') : (fa ? '${agoText(t, true)}' : '${agoText(t, false)}'));

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final list = ChannelHealth.all(store);
    return ListenableBuilder(
      listenable: ConnStatus.listenable(store),
      builder: (context, _) => SettingsPage(title: context.tr('سلامت اتصال', 'Connection health'), children: [
        if (list.isEmpty)
          EmptyState(
            icon: Icons.hub_outlined,
            title: context.tr('هنوز برنامه‌ای وصل نیست', 'No apps connected yet'),
            body: context.tr('از «برنامه‌های وصل‌شده» اینستاگرام، تلگرام یا بقیه رو وصل کن.', 'Connect Instagram, Telegram and others from Connected apps.'),
          ),
        for (final h in list)
          SGroup(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: h.channel.color, borderRadius: BorderRadius.circular(8)),
                    child: Center(child: BrandIcon(channel: h.channel, size: 17, color: Colors.white)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: AutoText(fa ? h.channel.nameFa : h.channel.nameEn, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink))),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(color: h.bg, borderRadius: BorderRadius.circular(9)),
                    child: AutoText(h.label(fa), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: h.color)),
                  ),
                ]),
                const SizedBox(height: 10),
                _line(Icons.call_received_rounded, context.tr('آخرین پیام رسیده', 'Last message in'), _when(h.lastIn, fa)),
                _line(Icons.call_made_rounded, context.tr('آخرین ارسال موفق', 'Last sent'), _when(h.lastOut, fa)),
                _line(Icons.error_outline_rounded, context.tr('ارسال ناموفق در ۲۴ ساعت', 'Failed sends (24h)'), num2(h.failed, fa), alert: h.failed > 0),
                if (h.channel == Channel.tg)
                  _line(Icons.vpn_lock_rounded, context.tr('پروکسی', 'Proxy'),
                      store.settings.proxyOn && store.settings.proxies.isNotEmpty ? context.tr('روشن', 'On') : context.tr('خاموش', 'Off')),
                if (h.note == 'quiet')
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: AutoText(
                      context.tr('معمولاً از این برنامه بیشتر پیام میاد. اگه منتظر پیامی، یه بار «تازه کن» رو بزن.', 'This app usually brings more messages. If you expect some, tap Refresh.'),
                      style: TextStyle(fontSize: 12.5, color: C.sub, height: 1.5),
                    ),
                  ),
                if (h.state == Health.down && (h.channel == Channel.ig || h.channel == Channel.wa))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: AutoText(
                      context.tr('اتصال از سمت ${fa ? h.channel.nameFa : h.channel.nameEn} یا سرور قطع شده، نه گوشی تو. برنامه‌های دیگه کار می‌کنن.', 'The link was cut on ${h.channel.nameEn}’s or the server’s side, not your phone. Other apps keep working.'),
                      style: TextStyle(fontSize: 12.5, color: C.sub, height: 1.5),
                    ),
                  ),
              ]),
            ),
          ]),
        if (list.isNotEmpty)
          SGroup(
            footer: context.tr('اگه یکی قطع بشه بقیه کار می‌کنن. این وضعیت از پیام‌هایی که واقعاً اومده و رفته حساب می‌شه.', 'If one stops, the others keep working. This is worked out from messages that actually came in and went out.'),
            children: [
              STile(icon: Icons.refresh_rounded, color: C.accent, title: _busy ? context.tr('در حال تازه کردن…', 'Refreshing…') : context.tr('تازه کن', 'Refresh'), onTap: _refresh),
              STile(icon: Icons.hub_rounded, color: const Color(0xFF0A84FF), title: context.tr('برنامه‌های وصل‌شده', 'Connected apps'), onTap: () => pushPage(context, const ConnectedAppsPage())),
            ],
          ),
      ]),
    );
  }

  Widget _line(IconData icon, String k, String v, {bool alert = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Icon(icon, size: 15, color: C.sub3),
          const SizedBox(width: 8),
          Expanded(child: AutoText(k, style: TextStyle(fontSize: 13.5, color: C.sub2))),
          AutoText(v, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: alert ? C.red : C.ink)),
        ]),
      );
}

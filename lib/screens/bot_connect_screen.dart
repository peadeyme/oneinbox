import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../channels/bots.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';

/// Connect a Bale or Rubika bot: paste the token from @BotFather, Inzo checks it,
/// and every customer who writes to the bot shows up as their own chat.
class BotConnectScreen extends StatefulWidget {
  const BotConnectScreen({super.key, required this.channel});

  final Channel channel;

  @override
  State<BotConnectScreen> createState() => _BotConnectScreenState();
}

class _BotConnectScreenState extends State<BotConnectScreen> {
  final _token = TextEditingController();
  bool _busy = false;
  String? _error;

  Channel get ch => widget.channel;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final t = _token.text.trim();
    if (t.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final store = context.store;
    try {
      final name = await store.botFor(ch).verify(t);
      store.updateSettings((x) => x.botTokens = {...x.botTokens, ch.id: t});
      store.startBot(ch);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      toast(context, context.tr('«$name» وصل شد', '“$name” connected'));
      _token.clear();
    } catch (e) {
      if (mounted) setState(() => _error = context.tr('توکن درست نیست یا اتصال برقرار نشد', 'Wrong token, or no connection') + '\n$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _step(int n, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: ch.color, shape: BoxShape.circle),
            child: AutoText(num2(n, context.isFa), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 10),
          Expanded(child: AutoText(text, style: TextStyle(fontSize: 15, color: C.text2, height: 1.55))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    // the sample shop connects nothing (0.50)
    if (context.store.isDemo) return const DemoBlockedPage();
    final store = context.store;
    final fa = store.isFa;
    final a = store.hub.adapterFor(ch);
    final bot = a is BotAdapter ? a : null;
    final connected = bot != null && (store.settings.botTokens[ch.id] ?? '').isNotEmpty;
    final name = fa ? ch.nameFa : ch.nameEn;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: name),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
              Center(child: BrandIcon(channel: ch, size: 64)),
              const SizedBox(height: 14),
              AutoText(
                context.store.settings.personal
                    ? context.tr('ربات $name خودت رو وصل کن؛ هر کی به ربات پیام بده، اینجا یه گفتگوی جدا داره.', 'Connect your $name bot — everyone who writes to it gets their own chat here.')
                    : context.tr('ربات $name فروشگاهت رو وصل کن؛ هر مشتری که به ربات پیام بده، اینجا یه گفتگوی جدا داره.',
                    'Connect your shop’s $name bot — every customer who writes to it gets their own chat here.'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: C.sub, height: 1.6),
              ),
              const SizedBox(height: 20),
              if (connected)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: squircle(color: C.group, radius: 18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(bot.isLive ? Icons.check_circle_rounded : Icons.error_outline_rounded, color: bot.isLive ? const Color(0xFF30C15A) : C.amberText),
                      const SizedBox(width: 8),
                      Expanded(
                        child: AutoText(
                          bot.isLive ? context.tr('متصل: ${bot.botName ?? ''}', 'Connected: ${bot.botName ?? ''}') : context.tr('در حال اتصال…', 'Connecting…'),
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink),
                        ),
                      ),
                    ]),
                    if (bot.lastError != null) ...[
                      const SizedBox(height: 8),
                      SelectableText(bot.lastError!, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 13, color: C.sub)),
                    ],
                    const SizedBox(height: 10),
                    AutoText(
                      context.tr('پیام‌ها هر چند ثانیه یک‌بار دریافت می‌شن. روی اندروید با «اتصال دائمی»، حتی وقتی اپ بسته‌ست هم میان.',
                          'Messages arrive every few seconds. On Android with “Stay connected” they arrive even when the app is closed.'),
                      style: TextStyle(fontSize: 13, color: C.sub, height: 1.55),
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: () {
                        store.disconnectBot(ch);
                        setState(() {});
                      },
                      icon: Icon(Icons.link_off_rounded, color: C.red),
                      label: AutoText(context.tr('قطع اتصال', 'Disconnect'), style: TextStyle(color: C.red)),
                    ),
                  ]),
                )
              else ...[
                AutoText(context.tr('ساختن ربات (یک بار، ۲ دقیقه)', 'Create the bot (once, 2 minutes)'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink)),
                const SizedBox(height: 10),
                _step(1, context.tr('تو $name، ‏@botfather رو پیدا کن و «شروع» رو بزن.', 'In $name, open @botfather and tap Start.')),
                _step(2, context.tr('دستور ساخت ربات جدید (‎/newbot) رو بفرست و یه اسم بهش بده.', 'Send /newbot and give it a name.')),
                _step(3, context.tr('یه یوزرنیم که با bot تموم بشه انتخاب کن.', 'Pick a username that ends with “bot”.')),
                _step(4, context.tr('توکنی که می‌ده رو کپی کن و اینجا بذار.', 'Copy the token it gives you and paste it here.')),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  decoration: squircle(color: C.field, radius: 14),
                  child: TextField(
                    controller: _token,
                    textDirection: TextDirection.ltr,
                    autocorrect: false,
                    enableSuggestions: false,
                    onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                    style: TextStyle(fontSize: 15, color: C.ink, fontFeatures: const [FontFeature.tabularFigures()]),
                    decoration: InputDecoration(border: InputBorder.none, hintText: context.tr('توکن ربات', 'Bot token'), hintStyle: TextStyle(color: C.sub)),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  AutoText(_error!, style: TextStyle(fontSize: 13, color: C.red, height: 1.5)),
                ],
                const SizedBox(height: 14),
                PrimaryButton(label: _busy ? context.tr('در حال بررسی…', 'Checking…') : context.tr('اتصال', 'Connect'), onTap: _busy ? () {} : _connect, color: ch.color),
                const SizedBox(height: 14),
                AutoText(
                  context.store.settings.personal
                      ? context.tr('توکن فقط روی همین گوشی ذخیره می‌شه.', 'The token stays on this phone.')
                      : context.tr('توکن فقط روی همین گوشی ذخیره می‌شه. بعد از اتصال، لینک ربات رو تو کانالت بذار تا مشتری‌ها از طریقش سفارش بدن.',
                      'The token stays on this phone. After connecting, post the bot’s link in your channel so customers order through it.'),
                  style: TextStyle(fontSize: 13, color: C.sub, height: 1.6),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

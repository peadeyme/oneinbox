import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../channels/social.dart';
import '../data.dart';
import '../server.dart';
import '../settings_kit.dart';
import '../social/social_api.dart';
import '../theme.dart';
import '../widgets.dart';
import 'subscription_screen.dart';

/// 1,000 → ۱٬۰۰۰
String groupNum(int n, bool fa) {
  final s = n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => fa ? '٬' : ',');
  return fa ? faDigits(s) : s;
}

/// Connect an Instagram page or a WhatsApp Business number (business mode only).
class SocialConnectScreen extends StatefulWidget {
  const SocialConnectScreen({super.key, required this.channel});

  final Channel channel;

  @override
  State<SocialConnectScreen> createState() => _SocialConnectScreenState();
}

class _SocialConnectScreenState extends State<SocialConnectScreen> with WidgetsBindingObserver {
  bool get ig => widget.channel == Channel.ig;
  /// Set when the browser page was opened: coming back checks again by itself.
  bool _waiting = false;
  SocialStatus? _st;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  bool _welcomeOn = false;
  final _welcome = TextEditingController();
  Timer? _saveWelcome;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // back from Instagram's / Meta's page (even without tapping "back to Inzo")
    if (state == AppLifecycleState.resumed && _waiting) {
      _waiting = false;
      _load(quiet: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveWelcome?.cancel();
    _welcome.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    final store = context.store;
    final had = _st == null ? null : (ig ? _st!.ig : _st!.wa);
    setState(() {
      _loading = !quiet;
      _error = null;
    });
    final st = await store.refreshSocial();
    if (!mounted) return;
    if (st == null) {
      setState(() {
        _loading = false;
        _error = 'به سرور Inzo وصل نشد؛ اینترنت رو چک کن';
      });
      return;
    }
    final acc = ig ? st.ig : st.wa;
    if (acc != null) {
      try {
        final (on, text) = await SocialApi.welcome(ig);
        _welcomeOn = on;
        _welcome.text = text;
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _st = st;
        _loading = false;
      });
      if (had == null && acc != null && quiet) {
        HapticFeedback.mediumImpact();
        showHint(context, ig ? 'اینستاگرام وصل شد ✓' : 'واتس‌اپ وصل شد ✓');
      }
    }
  }

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final url = await SocialApi.connectUrl(ig);
      _waiting = true;
      final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!ok && mounted) setState(() => _error = 'مرورگر باز نشد');
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _disconnect() async {
    final name = ig ? 'اینستاگرام' : 'واتس‌اپ';
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: AutoText('قطع اتصال $name؟'),
        content: AutoText('گفتگوهای $name از Inzo پاک می‌شن (تو خود $name چیزی پاک نمی‌شه). قانون‌های دایرکت هوشمند هم دیگه کار نمی‌کنن.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: AutoText('انصراف')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: AutoText('قطع اتصال', style: TextStyle(color: C.red))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await context.store.disconnectSocial(widget.channel);
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    }
    if (mounted) {
      setState(() => _busy = false);
      await _load();
    }
  }

  void _welcomeChanged() {
    _saveWelcome?.cancel();
    _saveWelcome = Timer(const Duration(milliseconds: 900), () {
      unawaited(SocialApi.setWelcome(ig, _welcomeOn, _welcome.text.trim()).then((_) {}, onError: (_) {}));
    });
  }

  Widget _note(IconData icon, String text, {Color? color}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: color ?? C.sub),
          const SizedBox(width: 10),
          Expanded(child: AutoText(text, style: TextStyle(fontSize: 13.5, color: C.text2, height: 1.55))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final ch = widget.channel;
    final name = ig ? 'اینستاگرام' : 'واتس‌اپ';
    final st = store.social ?? _st;
    final acc = st == null ? null : (ig ? st.ig : st.wa);
    final adapter = store.socialFor(ch);
    final children = <Widget>[
      const SizedBox(height: 10),
      Center(child: BrandIcon(channel: ch, size: 44)),
      const SizedBox(height: 14),
      AutoText(
        ig ? 'دایرکت‌ها، کامنت‌ها و آمار پیجت، همه اینجا. دایرکت هوشمند حتی وقتی گوشی خاموشه هم کار می‌کنه.' : 'پیام‌های واتس‌اپ بیزنس‌ت اینجا میان؛ با جواب آماده و دستیار هوشمند.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, color: C.sub, height: 1.6),
      ),
      const SizedBox(height: 16),
    ];

    if (_loading) {
      children.add(const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator.adaptive())));
    } else if (store.settings.personal || (st != null && !st.business)) {
      children.add(_box([
        _note(Icons.storefront_rounded, '$name فقط تو حالت کسب‌وکار هست. از تنظیمات › حالت برنامه، «کسب‌وکار» رو انتخاب کن.'),
      ]));
    } else if (st == null) {
      children.add(_box([_note(Icons.wifi_off_rounded, _error ?? 'وصل نشد', color: C.red)]));
      children.add(const SizedBox(height: 12));
      children.add(PrimaryButton(label: 'دوباره', onTap: _load, color: ch.color));
    } else if (!st.ready || !(ig ? st.igOn : st.waOn)) {
      children.add(_box([_note(Icons.schedule_rounded, 'اتصال $name به‌زودی فعال می‌شه.')]));
    } else if (!st.active && acc == null) {
      children.add(_box([_note(Icons.workspace_premium_rounded, 'برای اتصال $name اشتراک فعال لازمه.')]));
      children.add(const SizedBox(height: 12));
      children.add(PrimaryButton(label: 'دیدن اشتراک‌ها', onTap: () => pushPage(context, SubscriptionScreen()), color: ch.color));
    } else if (acc != null) {
      children.addAll(_connected(st, acc, adapter));
    } else {
      children.addAll(_notConnected());
    }
    return SettingsPage(title: name, children: children);
  }

  Widget _box(List<Widget> c) => Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
        decoration: squircle(color: C.card, radius: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: c),
      );

  List<Widget> _notConnected() {
    final ch = widget.channel;
    return [
      _box(ig
          ? [
              _note(Icons.business_center_rounded, 'پیج باید «بیزنس» یا «کریتور» باشه (تو اینستاگرام: تنظیمات › نوع حساب).'),
              _note(Icons.lock_outline_rounded, 'رمزت رو به Inzo نمی‌دی؛ ورود تو صفحه‌ی خود اینستاگرامه.'),
              _note(Icons.devices_other_rounded, 'اینستاگرام ممکنه یه «ورود جدید» از سرور اتصال نشون بده؛ طبیعیه و مال همین اتصاله.'),
              _note(Icons.person_outline_rounded, 'هر اشتراک یه پیج.'),
            ]
          : [
              _note(Icons.phone_iphone_rounded, 'اپ WhatsApp Business روی گوشیت نصب و فعال باشه (همون شماره‌ی فروشگاه).'),
              _note(Icons.sync_rounded, 'بعد از اتصال، واتس‌اپ بیزنس گوشیت هم مثل قبل کار می‌کنه.'),
              _note(Icons.money_off_rounded, 'جواب دادن به مشتری تا ۲۴ ساعت بعد از پیامش رایگانه (ماهی ${groupNum(SocialAdapter.waCap, true)} جواب).'),
            ]),
      if (_error != null) ...[
        const SizedBox(height: 10),
        AutoText(_error!, style: TextStyle(fontSize: 13.5, color: C.red, height: 1.5)),
      ],
      const SizedBox(height: 16),
      PrimaryButton(
        label: _busy ? 'یه لحظه…' : (ig ? 'اتصال پیج اینستاگرام' : 'اتصال واتس‌اپ بیزنس'),
        icon: Icons.link_rounded,
        onTap: _busy ? () {} : _connect,
        color: ch.color,
      ),
      const SizedBox(height: 12),
      AutoText(
        'بعد از تأیید، خودکار به Inzo برمی‌گردی. اگه برنگشتی، Inzo رو باز کن.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12.5, color: C.sub, height: 1.6),
      ),
    ];
  }

  List<Widget> _connected(SocialStatus st, SocialAccount acc, SocialAdapter? adapter) {
    final ch = widget.channel;
    final live = adapter?.isLive == true;
    final handle = acc.username.isNotEmpty ? (ig ? '@${acc.username}' : acc.username) : acc.name;
    final err = adapter?.lastError;
    return [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: squircle(color: C.card, radius: 20),
        child: Row(children: [
          _AccountPhoto(url: acc.picture, channel: ch),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(acc.name.isNotEmpty ? acc.name : handle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
              if (handle.isNotEmpty && handle != acc.name)
                Text(handle, textDirection: TextDirection.ltr, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.sub)),
            ]),
          ),
          Pill(
            text: err != null ? 'مشکل' : (live ? 'متصل' : 'در انتظار'),
            bg: err != null ? C.redBg : (live ? C.greenBg : C.chip),
            ink: err != null ? C.red : (live ? C.greenInk : C.sub2),
          ),
        ]),
      ),
      if (err != null) ...[
        const SizedBox(height: 8),
        AutoText(err, style: TextStyle(fontSize: 13, color: C.red, height: 1.5)),
      ],
      if (!st.active) ...[
        const SizedBox(height: 10),
        _box([_note(Icons.workspace_premium_rounded, 'اشتراکت تموم شده؛ تا تمدید نکنی پیام‌های $_name نمیان.', color: C.amberText)]),
      ],
      if (!ig) ...[
        const SizedBox(height: 4),
        _WaMeter(used: st.waUsed, cap: st.waCap),
      ],
      SGroup(
        header: 'پیام خوش‌آمد',
        footer: 'وقتی کسی برای اولین بار پیام بده، همین متن خودکار براش می‌ره؛ حتی وقتی گوشیت خاموشه.',
        children: [
          SSwitch(
            icon: Icons.waving_hand_rounded,
            color: const Color(0xFFFF9F0A),
            title: 'پیام خوش‌آمد',
            value: _welcomeOn,
            onChanged: (v) {
              setState(() => _welcomeOn = v);
              if (v && _welcome.text.trim().isEmpty) _welcome.text = 'سلام 👋 ممنون که پیام دادی؛ به‌زودی جوابت رو می‌دیم.';
              _welcomeChanged();
            },
          ),
          if (_welcomeOn)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(textDirection: fieldDir(),
                controller: _welcome,
                minLines: 2,
                maxLines: 5,
                maxLength: 900,
                onChanged: (_) => _welcomeChanged(),
                onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                style: TextStyle(fontSize: 15, color: C.ink, height: 1.5),
                decoration: InputDecoration(border: InputBorder.none, counterText: '', hintText: 'متن خوش‌آمد', hintStyle: TextStyle(color: C.sub)),
              ),
            ),
        ],
      ),
      SGroup(children: [
        STile(
          icon: Icons.refresh_rounded,
          color: ch.color,
          title: 'گرفتن دوباره‌ی گفتگوها',
          onTap: () {
            HapticFeedback.selectionClick();
            adapter?.refresh();
            toast(context, 'به‌روز شد');
          },
        ),
        STile(icon: Icons.link_off_rounded, color: C.red, title: 'قطع اتصال', destructive: true, onTap: _busy ? null : _disconnect),
      ]),
    ];
  }

  String get _name => ig ? 'اینستاگرام' : 'واتس‌اپ';
}

/// «۷۴۰ از ۱٬۰۰۰ جواب رایگان این ماه» with a bar.
class _WaMeter extends StatelessWidget {
  const _WaMeter({required this.used, required this.cap});

  final int used;
  final int cap;

  @override
  Widget build(BuildContext context) {
    final p = cap <= 0 ? 1.0 : (used / cap).clamp(0.0, 1.0);
    final full = used >= cap;
    final color = full ? C.red : (p > 0.85 ? C.amberBar : Channel.wa.color);
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(16),
      decoration: squircle(color: C.card, radius: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AutoText(
          '${groupNum(used.clamp(0, cap), true)} از ${groupNum(cap, true)} جواب رایگان این ماه',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink),
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: p, minHeight: 7, backgroundColor: C.chip, valueColor: AlwaysStoppedAnimation(color)),
        ),
        const SizedBox(height: 10),
        AutoText(
          full ? 'سقف این ماه پر شده؛ اول ماه بعد دوباره باز می‌شه. پیام‌های مشتری‌ها همچنان میان.' : 'هر جواب (خودت، جواب آماده یا دستیار) یکی حساب می‌شه. پیام‌های مشتری‌ها شمرده نمی‌شن.',
          style: TextStyle(fontSize: 12.5, color: C.sub, height: 1.55),
        ),
      ]),
    );
  }
}

class _AccountPhoto extends StatefulWidget {
  const _AccountPhoto({required this.url, required this.channel});

  final String? url;
  final Channel channel;

  @override
  State<_AccountPhoto> createState() => _AccountPhotoState();
}

class _AccountPhotoState extends State<_AccountPhoto> {
  String? _path;

  @override
  void initState() {
    super.initState();
    final u = widget.url;
    if (u != null) {
      Server.cacheUrl(u, ext: '.jpg').then((p) {
        if (mounted && p != null) setState(() => _path = p);
      });
    }
  }

  @override
  Widget build(BuildContext context) => Container(
        width: 46,
        height: 46,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: widget.channel.color, shape: BoxShape.circle),
        child: _path != null
            ? Image.file(File(_path!), fit: BoxFit.cover, errorBuilder: (_, __, ___) => Center(child: BrandIcon(channel: widget.channel, size: 22, color: Colors.white)))
            : Center(child: BrandIcon(channel: widget.channel, size: 22, color: Colors.white)),
      );
}


/// Inline "connect" card for an empty Instagram / WhatsApp tab: one tap opens
/// Instagram's own login page; coming back fills the tab by itself.
class ConnectChannelCard extends StatefulWidget {
  const ConnectChannelCard({super.key, required this.channel});

  final Channel channel;

  @override
  State<ConnectChannelCard> createState() => _ConnectChannelCardState();
}

class _ConnectChannelCardState extends State<ConnectChannelCard> {
  bool _busy = false;
  bool get ig => widget.channel == Channel.ig;

  Future<void> _connect() async {
    final store = context.store;
    final st = store.social ?? await store.refreshSocial();
    if (!mounted) return;
    final ok = st != null && st.ready && st.business && !store.settings.personal && (st.active) && (ig ? st.igOn : st.waOn);
    if (!ok) {
      // something to explain first (mode, subscription, not available yet)
      pushPage(context, SocialConnectScreen(channel: widget.channel));
      return;
    }
    setState(() => _busy = true);
    try {
      final url = await SocialApi.connectUrl(ig);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final ch = widget.channel;
    final name = ig ? 'اینستاگرام' : 'واتس‌اپ';
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 56, 28, 24),
      child: Column(children: [
        Container(
          width: 64,
          height: 64,
          decoration: squircle(color: ch.color.withAlpha(C.dark ? 40 : 22), radius: 20),
          child: Center(child: BrandIcon(channel: ch, size: 32)),
        ),
        const SizedBox(height: 16),
        AutoText('$name هنوز وصل نیست', textAlign: TextAlign.center, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: C.ink, letterSpacing: -0.2)),
        const SizedBox(height: 6),
        AutoText(
          ig ? 'پیج بیزنس یا کریتور · کمتر از یه دقیقه · بدون دادن رمز' : 'واتس‌اپ بیزنس · کمتر از یه دقیقه',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: C.sub, height: 1.5),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: 220,
          child: PrimaryButton(
            label: _busy ? 'یه لحظه…' : 'اتصال $name',
            icon: Icons.link_rounded,
            color: C.ink,
            onTap: _busy ? () {} : _connect,
          ),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: () => pushPage(context, SocialConnectScreen(channel: ch)),
          child: AutoText('چطور کار می‌کنه؟', style: TextStyle(fontSize: 13, color: C.sub)),
        ),
      ]),
    );
  }
}

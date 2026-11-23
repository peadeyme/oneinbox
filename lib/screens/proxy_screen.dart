import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../app_state.dart';
import '../channels/telegram.dart';
import '../data.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';

/// Ping results shared by the list and the connect sheet (ms, -1 = no answer).
final Map<String, int> _pings = {};

String _pingText(BuildContext context, int? ms) {
  if (ms == null) return context.tr('در حال بررسی…', 'Checking…');
  if (ms < 0) return context.tr('در دسترس نیست', 'Unavailable');
  return context.tr('در دسترس · ${num2(ms, true)} میلی‌ثانیه', 'Available · $ms ms');
}

Color _pingColor(int? ms) => ms == null ? C.sub : (ms < 0 ? C.red : const Color(0xFF2FBF71));

// ───────────────────────── Proxy list (like Telegram) ─────────────────────────

/// Settings › Telegram proxy. Only Telegram goes through it, not Inzo's own server.
class ProxyScreen extends StatefulWidget {
  const ProxyScreen({super.key});

  @override
  State<ProxyScreen> createState() => _ProxyScreenState();
}

class _ProxyScreenState extends State<ProxyScreen> {
  final _svc = TelegramService.I;
  final _checking = <String>{};

  @override
  void initState() {
    super.initState();
    _svc.addListener(_redraw);
    WidgetsBinding.instance.addPostFrameCallback((_) => _pingAll());
  }

  @override
  void dispose() {
    _svc.removeListener(_redraw);
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  Future<void> _pingAll() async {
    final list = AppScope.read(context).settings.proxies.toList();
    await Future.wait(list.map(_ping));
  }

  Future<void> _ping(ProxyEntry p) async {
    if (_checking.contains(p.id)) return;
    setState(() {
      _checking.add(p.id);
      _pings.remove(p.id);
    });
    final ms = await _svc.pingProxy(p);
    if (!mounted) return;
    setState(() {
      _checking.remove(p.id);
      _pings[p.id] = ms ?? -1;
    });
  }

  void _use(ProxyEntry p) {
    final store = AppScope.read(context);
    HapticFeedback.selectionClick();
    store.updateSettings((x) => x
      ..proxyActive = p.id
      ..proxyOn = true);
    _svc.applyProxy();
  }

  void _toggle(bool on) {
    final store = AppScope.read(context);
    if (on && store.settings.proxies.isEmpty) {
      _add();
      return;
    }
    store.updateSettings((x) => x.proxyOn = on);
    _svc.applyProxy();
  }

  Future<void> _add([ProxyEntry? start]) async {
    final p = await Navigator.of(context).push<ProxyEntry>(CupertinoPageRoute(builder: (_) => ProxyEditor(initial: start)));
    if (p == null || !mounted) return;
    saveProxy(context, p, use: true);
    _ping(p);
  }

  Future<void> _fromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final p = ProxyEntry.parse(data?.text ?? '');
    if (p == null) {
      toast(context, context.tr('لینک پروکسی توی کلیپ‌بورد نیست', 'No proxy link on the clipboard'));
      return;
    }
    await showProxySheet(context, p);
  }

  /// Status under the proxy in use: what Telegram is doing right now.
  (String, Color) _liveStatus(BuildContext context, ProxyEntry p) {
    switch (_svc.conn) {
      case 'ready':
      case 'updating':
        final ms = _pings[p.id];
        return (
          ms != null && ms > 0 ? context.tr('متصل · ${num2(ms, true)} میلی‌ثانیه', 'Connected · $ms ms') : context.tr('متصل', 'Connected'),
          C.accent,
        );
      case 'waitingForNetwork':
        return (context.tr('در انتظار شبکه…', 'Waiting for network…'), C.sub);
      default:
        return (context.tr('در حال اتصال…', 'Connecting…'), C.amberBar);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    final live = _svc.ready || _svc.step == TgStep.starting;
    return SettingsPage(title: context.tr('پروکسی تلگرام', 'Telegram proxy'), children: [
      SGroup(
        footer: context.tr(
          'فقط اتصال تلگرام از این پروکسی رد می‌شه؛ خود Inzo (حساب، پرداخت، دستیار) مستقیم وصل می‌شه.',
          'Only Telegram goes through this proxy; Inzo itself (account, payments, assistant) connects directly.',
        ),
        children: [
          SSwitch(icon: Icons.shield_rounded, color: const Color(0xFF34C759), title: context.tr('استفاده از پروکسی', 'Use proxy'), value: s.proxyOn && s.proxies.isNotEmpty, onChanged: _toggle),
          SSwitch(
            icon: Icons.sync_alt_rounded,
            color: const Color(0xFF0A84FF),
            title: context.tr('تعویض خودکار پروکسی', 'Switch proxy automatically'),
            subtitle: context.tr('اگه پروکسی فعلی وصل نشد، سراغ سریع‌ترینِ بقیه می‌ره', 'If the current one fails, moves to the fastest other one'),
            value: s.proxyAutoSwitch,
            onChanged: (v) => store.updateSettings((x) => x.proxyAutoSwitch = v),
          ),
        ],
      ),
      SGroup(
        header: s.proxies.isEmpty ? null : context.tr('پروکسی‌های ذخیره‌شده', 'Saved proxies'),
        footer: s.proxies.isNotEmpty && !live ? context.tr('برای بررسی سرعت، اول تلگرام رو وصل کن.', 'Connect Telegram to check the speed.') : null,
        children: [
          for (final p in s.proxies)
            _ProxyRow(
              key: ValueKey(p.id),
              proxy: p,
              active: p.id == s.activeProxy?.id,
              on: s.proxyOn,
              status: (p.id == s.activeProxy?.id && s.proxyOn && live)
                  ? _liveStatus(context, p)
                  : (live
                      ? (_pingText(context, _checking.contains(p.id) ? null : _pings[p.id]), _pingColor(_checking.contains(p.id) ? null : _pings[p.id]))
                      : (p.typeName, C.sub)),
              onTap: () => _use(p),
              onInfo: () => _info(p),
            ),
          STile(icon: Icons.add_rounded, color: C.accent, title: context.tr('افزودن پروکسی', 'Add proxy'), onTap: () => _add()),
          STile(icon: Icons.content_paste_rounded, color: const Color(0xFF8E8E93), title: context.tr('افزودن از کلیپ‌بورد', 'Add from clipboard'), onTap: _fromClipboard),
        ],
      ),
      if (s.proxies.length > 1 && live)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Center(
            child: Tap(
              onTap: _pingAll,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: AutoText(context.tr('بررسی دوباره‌ی سرعت', 'Check speed again'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: C.accent)),
              ),
            ),
          ),
        ),
    ]);
  }

  /// Telegram's (i) sheet: link, QR, edit, delete.
  void _info(ProxyEntry p) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3)))),
            const SizedBox(height: 16),
            Center(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                child: QrImageView(data: p.link, size: 170, padding: EdgeInsets.zero),
              ),
            ),
            const SizedBox(height: 12),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text('${p.server}:${p.port}', textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
            ),
            const SizedBox(height: 2),
            AutoText(p.typeName, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: C.sub)),
            const SizedBox(height: 16),
            _sheetBtn(ctx, Icons.link_rounded, context.tr('کپی لینک', 'Copy link'), () {
              Clipboard.setData(ClipboardData(text: p.link));
              Navigator.pop(ctx);
              toast(context, context.tr('لینک کپی شد', 'Link copied'));
            }),
            _sheetBtn(ctx, Icons.edit_rounded, context.tr('ویرایش', 'Edit'), () async {
              Navigator.pop(ctx);
              final edited = await Navigator.of(context).push<ProxyEntry>(CupertinoPageRoute(builder: (_) => ProxyEditor(initial: p, editing: true)));
              if (edited == null || !mounted) return;
              final store = AppScope.read(context);
              store.updateSettings((x) {
                final i = x.proxies.indexWhere((e) => e.id == p.id);
                if (i >= 0) x.proxies[i] = edited;
              });
              if (store.settings.proxyActive == p.id) _svc.applyProxy();
              _ping(edited);
            }),
            _sheetBtn(ctx, Icons.delete_outline_rounded, context.tr('حذف پروکسی', 'Delete proxy'), () {
              Navigator.pop(ctx);
              final store = AppScope.read(context);
              final wasActive = store.settings.activeProxy?.id == p.id;
              store.updateSettings((x) {
                x.proxies.removeWhere((e) => e.id == p.id);
                if (x.proxyActive == p.id) x.proxyActive = x.proxies.isEmpty ? '' : x.proxies.first.id;
                if (x.proxies.isEmpty) x.proxyOn = false;
              });
              if (wasActive) _svc.applyProxy();
            }, danger: true),
          ]),
        ),
      ),
    );
  }

  Widget _sheetBtn(BuildContext ctx, IconData icon, String label, VoidCallback onTap, {bool danger = false}) {
    final color = danger ? C.red : C.ink;
    return Tap(
      scale: 0.98,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 4),
        child: Row(children: [
          Icon(icon, size: 22, color: danger ? C.red : C.accent),
          const SizedBox(width: 14),
          AutoText(label, style: TextStyle(fontSize: 16, color: color)),
        ]),
      ),
    );
  }
}

class _ProxyRow extends StatelessWidget {
  const _ProxyRow({super.key, required this.proxy, required this.active, required this.on, required this.status, required this.onTap, required this.onInfo});

  final ProxyEntry proxy;
  final bool active;
  final bool on;
  final (String, Color) status;
  final VoidCallback onTap;
  final VoidCallback onInfo;

  @override
  Widget build(BuildContext context) {
    final selected = active && on;
    return Tap(
      scale: 0.99,
      onTap: onTap,
      child: Container(
        color: Colors.transparent,
        padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 6, 10),
        child: Row(children: [
          // round check like Telegram's
          AnimatedContainer(
            duration: Motion.d(220),
            curve: kEase,
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected ? C.accent : Colors.transparent,
              border: Border.all(color: selected ? C.accent : C.sub3, width: 1.8),
            ),
            child: AnimatedScale(
              scale: selected ? 1 : 0,
              duration: Motion.d(260),
              curve: Curves.easeOutBack,
              child: const Icon(Icons.check_rounded, size: 16, color: Colors.white),
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text('${proxy.server}:${proxy.port}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, color: C.ink)),
              ),
              const SizedBox(height: 2),
              AnimatedSwitcher(
                duration: Motion.d(200),
                child: AutoText(status.$1, key: ValueKey(status.$1), style: TextStyle(fontSize: 13, color: status.$2)),
              ),
            ]),
          ),
          Tap(
            onTap: onInfo,
            label: context.tr('جزئیات', 'Details'),
            child: Padding(padding: const EdgeInsets.all(10), child: Icon(Icons.info_outline_rounded, size: 22, color: C.accent)),
          ),
        ]),
      ),
    );
  }
}

/// Adds [p] to the list (or reuses the same server already there) and, with [use], switches to it.
ProxyEntry saveProxy(BuildContext context, ProxyEntry p, {bool use = true}) {
  final store = AppScope.read(context);
  ProxyEntry saved = p;
  store.updateSettings((x) {
    final i = x.proxies.indexWhere((e) => e.same(p));
    if (i >= 0) {
      x.proxies[i]
        ..secret = p.secret
        ..user = p.user
        ..pass = p.pass;
      saved = x.proxies[i];
    } else {
      x.proxies.add(p);
    }
    if (use) {
      x.proxyActive = saved.id;
      x.proxyOn = true;
    }
  });
  if (use) TelegramService.I.applyProxy();
  return saved;
}

// ───────────────────────── "Connect to proxy?" (from a link) ─────────────────────────

/// What Telegram shows when you tap a proxy link: details, live check, connect.
Future<void> showProxySheet(BuildContext context, ProxyEntry p) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: C.card,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => _ProxySheet(proxy: p, host: context),
  );
}

class _ProxySheet extends StatefulWidget {
  const _ProxySheet({required this.proxy, required this.host});

  final ProxyEntry proxy;
  final BuildContext host;

  @override
  State<_ProxySheet> createState() => _ProxySheetState();
}

class _ProxySheetState extends State<_ProxySheet> {
  int? _ms;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    if (!TelegramService.I.ready && TelegramService.I.step != TgStep.starting) {
      setState(() => _done = true);
      return;
    }
    final ms = await TelegramService.I.pingProxy(widget.proxy);
    if (!mounted) return;
    setState(() {
      _ms = ms ?? -1;
      _done = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.proxy;
    final store = context.store;
    final exists = store.settings.proxies.any((e) => e.same(p));
    Widget row(String k, String v, {Color? color, bool ltr = true}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 92, child: AutoText(k, style: TextStyle(fontSize: 14.5, color: C.sub))),
            Expanded(
              child: Text(v,
                  textDirection: ltr ? TextDirection.ltr : dirOf(v),
                  textAlign: Directionality.of(context) == TextDirection.rtl ? TextAlign.right : TextAlign.left,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: color ?? C.ink)),
            ),
          ]),
        );
    final secretShort = p.secret.length > 22 ? '${p.secret.substring(0, 10)}…${p.secret.substring(p.secret.length - 8)}' : p.secret;
    final status = !_done
        ? context.tr('در حال بررسی…', 'Checking…')
        : (_ms == null
            ? context.tr('بعد از اتصال تلگرام بررسی می‌شه', 'Checked once Telegram is connected')
            : _pingText(context, _ms));
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 10, 22, 14),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3)))),
          const SizedBox(height: 18),
          Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: C.accent.withAlpha(30), shape: BoxShape.circle),
              child: Icon(Icons.shield_rounded, color: C.accent, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(context.tr('پروکسی تلگرام', 'Telegram proxy'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
                AutoText(context.tr('فقط برای اتصال تلگرام در Inzo', 'Used only for Telegram in Inzo'), style: TextStyle(fontSize: 13, color: C.sub)),
              ]),
            ),
          ]),
          const SizedBox(height: 14),
          row(context.tr('سرور', 'Server'), p.server),
          row(context.tr('پورت', 'Port'), '${p.port}'),
          if (p.type == ProxyKind.mtproto) row(context.tr('سکرت', 'Secret'), secretShort),
          if (p.type != ProxyKind.mtproto) row(context.tr('نوع', 'Type'), p.typeName),
          if (p.user.isNotEmpty) row(context.tr('کاربر', 'Username'), p.user),
          row(context.tr('وضعیت', 'Status'), status, color: _done && _ms != null ? _pingColor(_ms) : C.sub, ltr: false),
          const SizedBox(height: 18),
          PrimaryButton(
            label: context.tr('اتصال به پروکسی', 'Connect proxy'),
            icon: Icons.shield_rounded,
            onTap: () {
              Navigator.pop(context);
              saveProxy(widget.host, p, use: true);
              HapticFeedback.mediumImpact();
              toast(widget.host, exists ? context.tr('پروکسی فعال شد', 'Proxy turned on') : context.tr('پروکسی اضافه و فعال شد', 'Proxy added and turned on'));
            },
          ),
          const SizedBox(height: 6),
          Tap(
            onTap: () => Navigator.pop(context),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Center(child: AutoText(context.tr('لغو', 'Cancel'), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: C.accent))),
            ),
          ),
        ]),
      ),
    );
  }
}

// ───────────────────────── Add / edit ─────────────────────────

class ProxyEditor extends StatefulWidget {
  const ProxyEditor({super.key, this.initial, this.editing = false});

  final ProxyEntry? initial;
  final bool editing;

  @override
  State<ProxyEditor> createState() => _ProxyEditorState();
}

class _ProxyEditorState extends State<ProxyEditor> {
  late ProxyKind _type = widget.initial?.type ?? ProxyKind.mtproto;
  late final _server = TextEditingController(text: widget.initial?.server ?? '');
  late final _port = TextEditingController(text: widget.initial == null ? '' : '${widget.initial!.port}');
  late final _secret = TextEditingController(text: widget.initial?.secret ?? '');
  late final _user = TextEditingController(text: widget.initial?.user ?? '');
  late final _pass = TextEditingController(text: widget.initial?.pass ?? '');

  @override
  void initState() {
    super.initState();
    for (final c in [_server, _port, _secret]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_server, _port, _secret, _user, _pass]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _valid {
    final port = int.tryParse(_port.text.trim()) ?? 0;
    if (_server.text.trim().isEmpty || port <= 0 || port > 65535) return false;
    if (_type == ProxyKind.mtproto && _secret.text.trim().isEmpty) return false;
    return true;
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final p = ProxyEntry.parse(data?.text ?? '');
    if (!mounted) return;
    if (p == null) {
      toast(context, context.tr('لینک پروکسی توی کلیپ‌بورد نیست', 'No proxy link on the clipboard'));
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _type = p.type;
      _server.text = p.server;
      _port.text = '${p.port}';
      _secret.text = p.secret;
      _user.text = p.user;
      _pass.text = p.pass;
    });
  }

  void _save() {
    if (!_valid) return;
    final p = ProxyEntry(
      id: widget.editing ? widget.initial?.id : null,
      type: _type,
      server: _server.text.trim(),
      port: int.parse(_port.text.trim()),
      secret: _type == ProxyKind.mtproto ? _secret.text.trim() : '',
      user: _type == ProxyKind.mtproto ? '' : _user.text.trim(),
      pass: _type == ProxyKind.mtproto ? '' : _pass.text,
    );
    Navigator.pop(context, p);
  }

  Widget _field(String label, TextEditingController c, {TextInputType? keyboard, bool digits = false, bool obscure = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: TextField(
        controller: c,
        keyboardType: keyboard,
        obscureText: obscure,
        autocorrect: false,
        enableSuggestions: false,
        textDirection: TextDirection.ltr,
        inputFormatters: digits ? [FilteringTextInputFormatter.digitsOnly] : null,
        style: TextStyle(fontSize: 16, color: C.ink),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(color: C.sub, fontSize: 14),
          border: InputBorder.none,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          BackHeader(
            title: widget.editing ? context.tr('ویرایش پروکسی', 'Edit proxy') : context.tr('افزودن پروکسی', 'Add proxy'),
            trailing: Tap(
              onTap: _valid ? _save : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                child: AutoText(context.tr('ذخیره', 'Save'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _valid ? C.accent : C.sub3)),
              ),
            ),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
              const SizedBox(height: 8),
              Tap(
                scale: 0.98,
                onTap: _paste,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  decoration: BoxDecoration(color: C.accent.withAlpha(24), borderRadius: BorderRadius.circular(14)),
                  child: Row(children: [
                    Icon(Icons.content_paste_rounded, color: C.accent, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AutoText(context.tr('چسباندن لینک پروکسی (t.me/proxy…)', 'Paste a proxy link (t.me/proxy…)'),
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: C.accent)),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: CupertinoSlidingSegmentedControl<ProxyKind>(
                  groupValue: _type,
                  backgroundColor: C.chip,
                  thumbColor: C.card,
                  onValueChanged: (v) => setState(() => _type = v ?? _type),
                  children: {
                    for (final k in ProxyKind.values)
                      k: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Text(switch (k) { ProxyKind.mtproto => 'MTProto', ProxyKind.socks5 => 'SOCKS5', ProxyKind.http => 'HTTP' },
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: C.ink)),
                      ),
                  },
                ),
              ),
              const SizedBox(height: 14),
              Container(
                decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(16)),
                child: Column(children: [
                  _field(context.tr('سرور', 'Server'), _server, keyboard: TextInputType.url),
                  Divider(height: 0.5, thickness: 0.5, color: C.line2, indent: 16),
                  _field(context.tr('پورت', 'Port'), _port, keyboard: TextInputType.number, digits: true),
                  if (_type == ProxyKind.mtproto) ...[
                    Divider(height: 0.5, thickness: 0.5, color: C.line2, indent: 16),
                    _field(context.tr('سکرت', 'Secret'), _secret),
                  ] else ...[
                    Divider(height: 0.5, thickness: 0.5, color: C.line2, indent: 16),
                    _field(context.tr('نام کاربری (اختیاری)', 'Username (optional)'), _user),
                    Divider(height: 0.5, thickness: 0.5, color: C.line2, indent: 16),
                    _field(context.tr('رمز (اختیاری)', 'Password (optional)'), _pass, obscure: true),
                  ],
                ]),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 14, top: 8, end: 14),
                child: AutoText(
                  _type == ProxyKind.mtproto
                      ? context.tr('MTProto مخصوص تلگرامه و معمولاً بهترین گزینه است.', 'MTProto is made for Telegram and usually works best.')
                      : context.tr('اگه پروکسی SOCKS5 یا HTTP داری، اطلاعاتش رو اینجا وارد کن.', 'Enter your SOCKS5 or HTTP proxy details here.'),
                  style: TextStyle(fontSize: 13, color: C.sub, height: 1.6),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

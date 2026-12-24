import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../screens/account_screen.dart' show ensureSignedIn;
import '../server.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';

/// 8 (24-12): the shop's own online gateway on its website (Zibal or ZarinPal). The buyer's money
/// goes from the bank straight to the seller. The merchant code is sent to Inzo's server once, kept
/// there sealed, and never comes back: the app only knows its last four characters.
class ShopGateGroup extends StatefulWidget {
  const ShopGateGroup({super.key});

  @override
  State<ShopGateGroup> createState() => _ShopGateGroupState();
}

class _ShopGateGroupState extends State<ShopGateGroup> {
  bool _loading = true, _busy = false, _failed = false;
  String _gate = '', _tail = '';
  bool _on = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!Server.hasSession) {
      setState(() => _loading = false);
      return;
    }
    try {
      final j = await Server.call('GET', '/shop');
      if (mounted) _take(j['gate']);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _take(Object? g) {
    final m = g is Map ? g : const {};
    setState(() {
      _failed = false;
      _gate = '${m['gate'] ?? ''}';
      _tail = '${m['tail'] ?? ''}';
      _on = m['on'] == true;
    });
    final store = AppScope.read(context);
    final site = store.site;
    final v = _on ? _gate : '';
    if (site != null && site.gateway != v) {
      site.gateway = v;
      store.saveSite();
    }
  }

  static String nameOf(String g, bool fa) => switch (g) { 'zibal' => fa ? 'زیبال' : 'Zibal', 'zarinpal' => fa ? 'زرین‌پال' : 'ZarinPal', _ => '' };

  Future<void> _send(String method, [Map<String, dynamic>? body]) async {
    setState(() => _busy = true);
    try {
      final j = await Server.call(method, '/shop/gate', body: body);
      if (mounted) _take(j['gate']);
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, context.tr('به سرور نرسید؛ دوباره امتحان کن', 'Couldn’t reach the server; try again'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit() async {
    if (!await ensureSignedIn(context) || !mounted) return;
    final g = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _GateSheet(gate: _gate.isEmpty ? 'zibal' : _gate),
    );
    if (g != null && mounted) {
      _take(g);
      toast(context, context.tr('درگاه وصل شد؛ مشتری‌های سایت می‌تونن آنلاین پرداخت کنن', 'The gateway works; buyers on your site can pay online'));
    }
  }

  Future<void> _remove() async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(context.tr('درگاه برداشته بشه؟', 'Remove the gateway?')),
        content: AutoText(context.tr('مشتری‌های سایت دیگه نمی‌تونن آنلاین پرداخت کنن. سفارش‌های قبلی سر جاشون می‌مونن.', 'Buyers on your site can’t pay online any more. Earlier orders stay.')),
        actions: [
          CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
          CupertinoDialogAction(isDestructiveAction: true, child: AutoText(context.tr('بردار', 'Remove')), onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );
    if (ok == true && mounted) await _send('DELETE');
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final store = context.store;
    final member = store.team?.isMember ?? false;
    return SGroup(
      header: context.tr('پرداخت آنلاین با درگاه خودت', 'Online payment, your own gateway'),
      footer: context.tr(
        'درگاه رو خودت از زیبال یا زرین‌پال می‌گیری (معمولاً با دامنه‌ی خودت و اینماد). پول مشتری مستقیم می‌ره به حساب خودت؛ اینزو نه نگهش می‌داره نه کارمزدی ازش برمی‌داره. سفارش وقتی «پرداخت‌شده» می‌شه که خود بانک تأیید کنه.',
        'You get the gateway from Zibal or ZarinPal yourself (usually with your own domain and eNamad). The money goes straight to you; Inzo neither holds it nor takes a fee. An order counts as paid only when the bank confirms it.',
      ),
      children: [
        if (_loading)
          STile(icon: Icons.account_balance_rounded, color: const Color(0xFF8E8E93), title: context.tr('یه لحظه…', 'One moment…'))
        else if (_failed)
          STile(icon: Icons.refresh_rounded, color: const Color(0xFF8E8E93), title: context.tr('به سرور نرسید؛ دوباره', 'Couldn’t reach the server; try again'), onTap: () {
            setState(() => _loading = true);
            _load();
          })
        else if (member)
          STile(
            icon: Icons.account_balance_rounded,
            color: const Color(0xFF34C759),
            title: _gate.isEmpty ? context.tr('هنوز وصل نشده', 'Not connected') : nameOf(_gate, fa),
            subtitle: context.tr('فقط صاحب فروشگاه عوضش می‌کنه', 'Only the shop’s owner changes it'),
          )
        else if (_gate.isEmpty)
          STile(
            icon: Icons.add_card_rounded,
            color: const Color(0xFF34C759),
            title: context.tr('وصل کردن درگاه', 'Connect a gateway'),
            subtitle: context.tr('زیبال یا زرین‌پال', 'Zibal or ZarinPal'),
            onTap: _edit,
          )
        else ...[
          SSwitch(
            icon: Icons.account_balance_rounded,
            color: const Color(0xFF34C759),
            title: context.tr('پرداخت آنلاین · ${nameOf(_gate, true)}', 'Online payment · ${nameOf(_gate, false)}'),
            value: _on,
            onChanged: (v) {
              if (!_busy) _send('PUT', {'on': v});
            },
          ),
          STile(icon: Icons.key_rounded, color: const Color(0xFF007AFF), title: context.tr('کد پذیرنده', 'Merchant code'), value: '•••• $_tail', onTap: _busy ? null : _edit),
          STile(icon: Icons.delete_outline_rounded, color: C.red, title: context.tr('برداشتن درگاه', 'Remove the gateway'), destructive: true, onTap: _busy ? null : _remove),
        ],
      ],
    );
  }
}

class _GateSheet extends StatefulWidget {
  const _GateSheet({required this.gate});
  final String gate;

  @override
  State<_GateSheet> createState() => _GateSheetState();
}

class _GateSheetState extends State<_GateSheet> {
  late String _gate = widget.gate;
  final _code = TextEditingController();
  bool _busy = false;
  String _err = '';

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_code.text.trim().isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _err = '';
    });
    try {
      final j = await Server.call('PUT', '/shop/gate', body: {'gate': _gate, 'merchant': _code.text.trim()}, wait: const Duration(seconds: 60));
      _code.clear();
      if (mounted) Navigator.of(context).pop(j['gate']);
    } on ApiError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } catch (_) {
      if (mounted) setState(() => _err = context.tr('به سرور نرسید؛ دوباره امتحان کن', 'Couldn’t reach the server; try again'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText(context.tr('درگاه پرداخت سایت', 'The site’s gateway'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: C.ink)),
            const SizedBox(height: 14),
            Row(children: [
              for (final g in const ['zibal', 'zarinpal']) ...[
                Expanded(
                  child: Tap(
                    onTap: () => setState(() => _gate = g),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      alignment: Alignment.center,
                      decoration: squircle(color: _gate == g ? C.accentSoft : C.group, radius: 14, side: _gate == g ? BorderSide(color: C.accent, width: 1.5) : BorderSide.none),
                      child: AutoText(_ShopGateGroupState.nameOf(g, fa), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: _gate == g ? C.accent : C.ink)),
                    ),
                  ),
                ),
                if (g == 'zibal') const SizedBox(width: 10),
              ],
            ]),
            const SizedBox(height: 14),
            AutoText(
              _gate == 'zibal'
                  ? context.tr('پنل زیبال › درگاه پرداخت › کد مرچنت رو کپی کن و این‌جا بزن. اگه زیبال ازت «آی‌پی سرور» خواست، بعد از زدن «وصل کن» همین‌جا بهت می‌گیم کدومه.', 'Zibal’s panel › Gateway › copy the merchant code and paste it here. If Zibal asks for a server IP, we’ll show it here after you tap Connect.')
                  : context.tr('پنل زرین‌پال › درگاه‌ها › مرچنت‌کد (۳۶ حرف با خط تیره) رو کپی کن و این‌جا بزن.', 'ZarinPal’s panel › Gateways › copy the merchant code (36 characters with dashes) and paste it here.'),
              style: TextStyle(fontSize: 14, height: 1.7, color: C.text2),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _code,
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.center,
              autocorrect: false,
              enableSuggestions: false,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9a-zA-Z-]')), LengthLimitingTextInputFormatter(64)],
              onChanged: (_) => setState(() => _err = ''),
              style: TextStyle(fontSize: 16, color: C.ink),
              decoration: InputDecoration(
                hintText: context.tr('کد پذیرنده', 'Merchant code'),
                hintStyle: TextStyle(color: C.sub),
                filled: true,
                fillColor: C.group,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
            if (_err.isNotEmpty) ...[
              const SizedBox(height: 10),
              AutoText(_err, style: TextStyle(fontSize: 14, height: 1.7, color: C.red)),
            ],
            const SizedBox(height: 14),
            PrimaryButton(label: _busy ? context.tr('دارم با درگاه چک می‌کنم…', 'Checking with the gateway…') : context.tr('وصل کن', 'Connect'), onTap: _save, color: _busy || _code.text.trim().isEmpty ? C.sub : null),
          ]),
        ),
      ),
    );
  }
}

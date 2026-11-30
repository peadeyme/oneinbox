import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../server.dart';
import '../settings_kit.dart';
import '../sync/sync_engine.dart';
import '../theme.dart';
import '../widgets.dart';

String _stateText(SyncEngine e, bool fa) => switch (e.state) {
      SyncState.off => fa ? 'خاموش (وارد حساب نشدی)' : 'Off (not signed in)',
      SyncState.working => fa ? 'در حال همگام‌سازی…' : 'Syncing…',
      SyncState.ok => fa ? 'همه‌ی دستگاه‌ها یکی‌ان' : 'All devices are the same',
      SyncState.needKey => fa ? 'این دستگاه باید تأیید بشه' : 'This device needs approval',
      SyncState.wrongKey => fa ? 'این دستگاه باید دوباره تأیید بشه' : 'This device needs approval again',
      SyncState.error => fa ? 'وصل نشد؛ خودش دوباره امتحان می‌کنه' : 'Couldn’t connect — it will try again',
      SyncState.paused => fa ? 'خاموشه (از حریم خصوصی)' : 'Off (from Privacy)',
    };

/// A thin line above the chat list while this device can't open the shop's data.
class SyncBanner extends StatelessWidget {
  const SyncBanner({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: SyncEngine.I,
        builder: (context, _) {
          final e = SyncEngine.I;
          if (e.state != SyncState.needKey && e.state != SyncState.wrongKey) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
            child: Tap(
              scale: 0.99,
              onTap: () => pushPage(context, const SyncScreen()),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: squircle(color: C.amberBg, radius: 14),
                child: Row(children: [
                  Icon(Icons.devices_rounded, size: 18, color: C.amberText),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AutoText(context.tr('این دستگاه هنوز تأیید نشده؛ محصول‌ها و سفارش‌ها نمیان', 'This device isn’t approved yet — products and orders won’t show'),
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: C.amberText)),
                  ),
                  AutoText(context.tr('تأیید', 'Approve'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.amberText)),
                ]),
              ),
            ),
          );
        },
      );
}

/// Settings → Account → Sync: status, approving a new device, the recovery key.
class SyncScreen extends StatelessWidget {
  const SyncScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    return ListenableBuilder(
      listenable: SyncEngine.I,
      builder: (context, _) {
        final e = SyncEngine.I;
        if (e.state == SyncState.needKey || e.state == SyncState.wrongKey) return const _PairNewDevice();
        final ok = e.state == SyncState.ok;
        return SettingsPage(title: context.tr('همگام‌سازی بین دستگاه‌ها', 'Sync between devices'), children: [
          SGroup(
            footer: context.tr(
              'محصول‌ها با عکس، موجودی، سفارش‌ها، مشتری‌ها و یادداشت‌هاشون، لیست انتظار، پاسخ‌های سریع، تنظیمات فروشگاه، و وضعیت چت‌ها (خونده‌شده، منتظر جواب، پیگیری) روی همه‌ی دستگاه‌هایی که با این شماره وارد شدن یکی‌ان و هر تغییری چند ثانیه بعد همه‌جا دیده می‌شه. همه‌چی قبل از رفتن روی همین دستگاه قفل (رمزنگاری) می‌شه. متن چت‌ها همگام نمی‌شه؛ از خود تلگرام و اینستاگرام و بقیه میاد.',
              'Products with photos, stock, orders, customers and their notes, the waitlist, quick replies, shop settings, and chat state (read, waiting, follow-ups) are the same on every device signed in with this number, a few seconds after any change. Everything is locked (encrypted) on this device before it leaves. Chat text isn’t synced — it comes from Telegram, Instagram and the others.',
            ),
            children: [
              STile(
                icon: ok ? Icons.cloud_done_rounded : (e.state == SyncState.error ? Icons.cloud_off_rounded : Icons.cloud_sync_rounded),
                color: ok ? const Color(0xFF30C15A) : (e.state == SyncState.error ? const Color(0xFFFF9500) : const Color(0xFF0A84FF)),
                title: _stateText(e, fa),
                subtitle: e.lastOk == null ? null : context.tr('آخرین بار: ${ago(e.lastOk!, true)} پیش', 'Last: ${ago(e.lastOk!, false)} ago'),
              ),
              if (e.photosComing > 0 || e.photoNote != null)
                STile(
                  icon: Icons.photo_library_rounded,
                  color: e.photoNote != null ? const Color(0xFFFF9500) : const Color(0xFF0A84FF),
                  title: e.photosComing > 0
                      ? context.tr('${num2(e.photosComing, true)} عکس در راهه', '${e.photosComing} photos on the way')
                      : context.tr('یه عکس فرستاده نشد', 'A photo wasn’t sent'),
                  subtitle: e.photoNote,
                ),
              STile(icon: Icons.refresh_rounded, color: C.accent, title: context.tr('همگام‌سازی الان', 'Sync now'), onTap: () {
                HapticFeedback.selectionClick();
                e.syncNow();
              }),
            ],
          ),
          if (e.e2e && e.hasKey)
            SGroup(
              header: context.tr('رمزنگاری سرتاسری روشنه', 'End-to-end encryption is on'),
              footer: context.tr(
                'کلید فقط روی دستگاه‌های تو هست؛ حتی اینزو نمی‌تونه اطلاعاتت رو بخونه. دستگاه جدید رو از همین‌جا تأیید کن. کلید بازیابی رو یه جای امن نگه دار: اگه همه‌ی دستگاه‌ها رو از دست بدی، بدون اون اطلاعات برنمی‌گرده.',
                'The key is only on your devices — not even Inzo can read your data. Approve a new device from here. Keep the recovery key somewhere safe: if you lose every device, your data can’t come back without it.',
              ),
              children: [
                STile(icon: Icons.verified_user_rounded, color: const Color(0xFF5E5CE6), title: context.tr('تأیید دستگاه جدید', 'Approve a new device'), onTap: () => _approve(context)),
                STile(icon: Icons.key_rounded, color: const Color(0xFFFF9500), title: context.tr('کلید بازیابی', 'Recovery key'), onTap: () => _showRecovery(context)),
              ],
            ),
        ]);
      },
    );
  }

  Future<void> _approve(BuildContext context) async {
    final ctrl = TextEditingController();
    final code = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(context.tr('کد دستگاه جدید', 'New device’s code')),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(children: [
            AutoText(context.tr('کد ۸ رقمی‌ای که روی دستگاه جدید نوشته شده رو بزن.', 'Type the 8-digit code shown on the new device.')),
            const SizedBox(height: 10),
            CupertinoTextField(
              controller: ctrl,
              autofocus: true,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
              style: const TextStyle(fontSize: 20, letterSpacing: 4),
            ),
          ]),
        ),
        actions: [
          CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop()),
          CupertinoDialogAction(isDefaultAction: true, child: AutoText(context.tr('ادامه', 'Next')), onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim())),
        ],
      ),
    );
    ctrl.dispose();
    if (code == null || code.length != 8 || !context.mounted) return;
    try {
      final (pub, name) = await SyncEngine.I.lookupPairing(code);
      if (!context.mounted) return;
      final ok = await showCupertinoDialog<bool>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: AutoText(context.tr('«$name» رو تأیید می‌کنی؟', 'Approve “$name”?')),
          content: AutoText(context.tr('این دستگاه همه‌ی محصول‌ها، سفارش‌ها و مشتری‌های فروشگاه رو می‌بینه. فقط اگه مال خودت یا همکار مطمئنته تأیید کن.',
              'It will see every product, order and customer of the shop. Approve only if it’s yours or a trusted colleague’s.')),
          actions: [
            CupertinoDialogAction(child: AutoText(context.tr('نه', 'No')), onPressed: () => Navigator.of(ctx).pop(false)),
            CupertinoDialogAction(isDefaultAction: true, child: AutoText(context.tr('تأیید', 'Approve')), onPressed: () => Navigator.of(ctx).pop(true)),
          ],
        ),
      );
      if (ok != true) return;
      await SyncEngine.I.approvePairing(code, pub);
      HapticFeedback.mediumImpact();
      if (context.mounted) toast(context, context.tr('تأیید شد؛ چند ثانیه دیگه اطلاعات روی اون دستگاه میاد', 'Approved — the data will appear on it in a few seconds'));
    } on ApiError catch (err) {
      if (context.mounted) toast(context, err.message);
    } catch (_) {
      if (context.mounted) toast(context, context.tr('نشد؛ دوباره امتحان کن', 'Didn’t work — try again'));
    }
  }

  void _showRecovery(BuildContext context) {
    final k = SyncEngine.I.recoveryKey ?? '';
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(context.tr('کلید بازیابی', 'Recovery key')),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(children: [
            SelectableText(k, textDirection: TextDirection.ltr, textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'monospace', fontSize: 14, height: 1.6)),
            const SizedBox(height: 8),
            AutoText(context.tr('هر کی این رو داشته باشه، اطلاعات فروشگاهت رو باز می‌کنه. برای کسی نفرست.', 'Anyone with this can open your shop’s data. Don’t send it to anyone.'),
                style: const TextStyle(fontSize: 12.5)),
          ]),
        ),
        actions: [
          CupertinoDialogAction(
            child: AutoText(context.tr('کپی', 'Copy')),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: k));
              Navigator.of(ctx).pop();
              toast(context, context.tr('کپی شد', 'Copied'));
            },
          ),
          CupertinoDialogAction(isDefaultAction: true, child: AutoText(context.tr('بستن', 'Close')), onPressed: () => Navigator.of(ctx).pop()),
        ],
      ),
    );
  }
}

/// On a new device (end-to-end mode): show a code to approve from an old device, or type the recovery key.
class _PairNewDevice extends StatefulWidget {
  const _PairNewDevice();

  @override
  State<_PairNewDevice> createState() => _PairNewDeviceState();
}

class _PairNewDeviceState extends State<_PairNewDevice> {
  String? _code;
  String? _error;
  Timer? _poll;
  final _rec = TextEditingController();

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    _poll?.cancel();
    setState(() {
      _code = null;
      _error = null;
    });
    try {
      final c = await SyncEngine.I.requestPairing();
      if (!mounted) return;
      setState(() => _code = c);
      _poll = Timer.periodic(const Duration(seconds: 3), (_) async {
        try {
          if (await SyncEngine.I.checkPairing(c)) {
            _poll?.cancel();
            if (mounted) toast(context, context.tr('تأیید شد', 'Approved'));
          }
        } on ApiError catch (e) {
          if (e.code == 'not_found') {
            _poll?.cancel();
            if (mounted) setState(() => _error = context.tr('زمانش گذشت؛ کد جدید بگیر', 'It expired — get a new code'));
          }
        } catch (_) {}
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _rec.dispose();
    super.dispose();
  }

  String _pretty(String c) => c.length == 8 ? '${c.substring(0, 4)} ${c.substring(4)}' : c;

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    return SettingsPage(title: context.tr('تأیید این دستگاه', 'Approve this device'), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
        child: AutoText(
          context.tr('اطلاعات فروشگاهت فقط با کلیدی باز می‌شه که روی دستگاه‌های قبلیته. روی یکی از اون‌ها برو به تنظیمات ← حساب ← همگام‌سازی ← «تأیید دستگاه جدید» و این کد رو بزن:',
              'Your shop’s data opens only with the key on your other devices. On one of them go to Settings → Account → Sync → “Approve a new device” and type this code:'),
          style: TextStyle(fontSize: 14, color: C.sub2, height: 1.7),
        ),
      ),
      Container(
        padding: const EdgeInsets.symmetric(vertical: 22),
        decoration: squircle(color: C.card, radius: 20),
        alignment: Alignment.center,
        child: _code == null
            ? (_error == null ? const CupertinoActivityIndicator() : AutoText(_error!, style: TextStyle(color: C.red)))
            : Column(children: [
                Text(fa ? faDigits(_pretty(_code!)) : _pretty(_code!), textDirection: TextDirection.ltr, style: TextStyle(fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: 4, color: C.ink)),
                const SizedBox(height: 8),
                if (_error == null)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    const CupertinoActivityIndicator(radius: 7),
                    const SizedBox(width: 8),
                    AutoText(context.tr('منتظر تأیید…', 'Waiting for approval…'), style: TextStyle(fontSize: 13, color: C.sub)),
                  ])
                else
                  AutoText(_error!, style: TextStyle(fontSize: 13, color: C.red)),
              ]),
      ),
      if (_error != null)
        Padding(padding: const EdgeInsets.only(top: 10), child: PrimaryButton(label: context.tr('کد جدید', 'New code'), icon: Icons.refresh_rounded, onTap: _start)),
      const SizedBox(height: 18),
      SGroup(
        header: context.tr('یا کلید بازیابی', 'Or the recovery key'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _rec,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
                  decoration: InputDecoration(border: InputBorder.none, hintText: 'xxxx-xxxx-…', hintStyle: TextStyle(color: C.sub3)),
                ),
              ),
              Tap(
                onTap: () async {
                  final ok = await SyncEngine.I.useRecoveryKey(_rec.text);
                  if (!context.mounted) return;
                  toast(context, ok ? context.tr('باز شد', 'Unlocked') : context.tr('این کلید مال این حساب نیست', 'That key isn’t this account’s'));
                },
                child: Padding(padding: const EdgeInsets.all(8), child: AutoText(context.tr('باز کن', 'Unlock'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w700))),
              ),
            ]),
          ),
        ],
      ),
    ]);
  }
}

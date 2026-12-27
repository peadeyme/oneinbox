import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../digits.dart';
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

/// Above the chat list: this device can't open the shop's data yet; another device asks
/// to be let in; or the owner hasn't written the recovery key down.
class SyncBanner extends StatelessWidget {
  const SyncBanner({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([SyncEngine.I, SyncEngine.I.pending]),
        builder: (context, _) {
          final e = SyncEngine.I;
          final store = context.store;
          final owner = store.team == null || store.team!.isOwner;
          final rows = <Widget>[
            if (e.state == SyncState.needKey || e.state == SyncState.wrongKey)
              _line(context, Icons.devices_rounded, store.settings.personal ? context.tr('این دستگاه هنوز تأیید نشده؛ اطلاعاتت اینجا نمیان', 'This device isn’t approved yet — your data won’t show here') : context.tr('این دستگاه هنوز تأیید نشده؛ محصول‌ها و سفارش‌ها نمیان', 'This device isn’t approved yet — products and orders won’t show'),
                  context.tr('تأیید', 'Approve'), () => pushPage(context, const SyncScreen())),
            for (final r in e.pending.value) _RequestCard(r: r),
            if (owner && e.hasKey && e.state == SyncState.ok && !e.recoverySaved)
              _line(context, Icons.key_rounded, context.tr('کلید بازیابی رو یه جای امن یادداشت کن', 'Write your recovery key down somewhere safe'),
                  context.tr('نشونم بده', 'Show me'), () => showRecoveryOnce(context)),
          ];
          if (rows.isEmpty) return const SizedBox.shrink();
          return Column(children: rows);
        },
      );

  Widget _line(BuildContext context, IconData icon, String text, String action, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
        child: Tap(
          scale: 0.99,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: squircle(color: C.amberBg, radius: 14),
            child: Row(children: [
              Icon(icon, size: 18, color: C.amberText),
              const SizedBox(width: 8),
              Expanded(child: AutoText(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.amberText))),
              AutoText(action, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.amberText)),
            ]),
          ),
        ),
      );
}

/// «Sara’s iPhone wants in» — let it in or not, right here.
class _RequestCard extends StatefulWidget {
  const _RequestCard({required this.r});
  final PairRequest r;

  @override
  State<_RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends State<_RequestCard> {
  bool _busy = false;

  Future<void> _do(bool yes) async {
    final r = widget.r;
    if (yes) {
      final ok = await showCupertinoDialog<bool>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: AutoText(context.tr('«${r.device}» رو راه می‌دی؟', 'Let “${r.device}” in?')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            AutoText(r.owner
                ? context.tr('این یه دستگاه جدید با شماره‌ی خودته. اگه خودت الان وارد نشدی، تأیید نکن.', 'It’s a new device on your own number. If you didn’t just sign in, don’t approve it.')
                : context.tr('${r.who ?? 'یه عضو تیم'} با این دستگاه محصول‌ها، سفارش‌ها و مشتری‌ها رو (طبق دسترسی‌اش) می‌بینه.', '${r.who ?? 'A team member'} will see products, orders and customers on it (within their access).')),
            // C28: the same code as on the new device's screen
            if (r.code != null) ...[
              const SizedBox(height: 10),
              AutoText(context.tr('کد روی دستگاه جدید:', 'Code on the new device:'), style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 4),
              Text(r.prettyCode(context.isFa), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 3)),
              const SizedBox(height: 4),
              AutoText(context.tr('اگه همینه تأیید کن.', 'Approve only if it matches.'), style: const TextStyle(fontSize: 13)),
            ],
          ]),
          actions: [
            CupertinoDialogAction(child: AutoText(context.tr('نه', 'No')), onPressed: () => Navigator.of(ctx).pop(false)),
            CupertinoDialogAction(isDefaultAction: true, child: AutoText(context.tr('تأیید', 'Approve')), onPressed: () => Navigator.of(ctx).pop(true)),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      yes ? await SyncEngine.I.approveRequest(r) : await SyncEngine.I.declineRequest(r);
      HapticFeedback.mediumImpact();
      if (mounted) toast(context, yes ? context.tr('تأیید شد؛ چند ثانیه دیگه اطلاعات اونجا میاد', 'Approved — the data appears there in a few seconds') : context.tr('رد شد', 'Declined'));
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, context.tr('نشد؛ دوباره امتحان کن', 'Didn’t work — try again'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.r;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        decoration: squircle(color: C.accentSoft, radius: 14),
        child: Row(children: [
          Icon(Icons.phonelink_lock_rounded, size: 20, color: C.accent),
          const SizedBox(width: 8),
          Expanded(
            child: AutoText(
              r.owner
                  ? context.tr('«${r.device}» با شماره‌ی خودت می‌خواد به اطلاعاتت وصل بشه', '“${r.device}” on your number wants your data')
                  : context.tr('${r.who ?? 'یه عضو تیم'} با «${r.device}» می‌خواد به اطلاعات فروشگاه وصل بشه', '${r.who ?? 'A team member'} on “${r.device}” wants the shop’s data'),
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink, height: 1.5),
            ),
          ),
          if (_busy)
            const Padding(padding: EdgeInsets.all(8), child: CupertinoActivityIndicator())
          else ...[
            Tap(onTap: () => _do(false), child: Padding(padding: const EdgeInsets.all(8), child: AutoText(context.tr('رد', 'No'), style: TextStyle(fontSize: 14, color: C.sub, fontWeight: FontWeight.w600)))),
            Tap(onTap: () => _do(true), child: Padding(padding: const EdgeInsets.all(8), child: AutoText(context.tr('تأیید', 'Approve'), style: TextStyle(fontSize: 14, color: C.accent, fontWeight: FontWeight.w800)))),
          ],
        ]),
      ),
    );
  }
}

/// The recovery key, with «I wrote it down». Only the shop's owner ever holds it;
/// Inzo keeps no copy, so a lost key and lost devices mean lost data.
Future<void> showRecoveryOnce(BuildContext context) async {
  final k = SyncEngine.I.recoveryKey ?? '';
  if (k.isEmpty) return;
  final saved = await showCupertinoDialog<bool>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: AutoText(context.tr('کلید بازیابی', 'Your recovery key')),
      content: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(children: [
          AutoText(context.tr('اطلاعاتت فقط با کلید روی دستگاه‌های خودت باز می‌شه و اینزو هیچ نسخه‌ای ازش نداره. اگه همه‌ی دستگاه‌ها رو گم کنی، فقط با این کلید برمی‌گرده. یه جای امن (کاغذ یا مدیر رمز) یادداشتش کن و برای کسی نفرست.',
              'Your data opens only with the key on your own devices, and Inzo keeps no copy. If you lose every device, only this key brings it back. Write it down somewhere safe (paper or a password manager) and never send it to anyone.'),
              style: const TextStyle(fontSize: 13, height: 1.6)),
          const SizedBox(height: 10),
          SelectableText(k, textDirection: TextDirection.ltr, textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'monospace', fontSize: 14, height: 1.6)),
        ]),
      ),
      actions: [
        CupertinoDialogAction(
          child: AutoText(context.tr('کپی', 'Copy')),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: k));
            toast(context, context.tr('کپی شد؛ بعد از ذخیره از کلیپ‌بورد پاکش کن', 'Copied — clear your clipboard once it’s saved'));
          },
        ),
        CupertinoDialogAction(child: AutoText(context.tr('بعداً', 'Later')), onPressed: () => Navigator.of(ctx).pop(false)),
        CupertinoDialogAction(isDefaultAction: true, child: AutoText(context.tr('یادداشتش کردم', 'I’ve saved it')), onPressed: () => Navigator.of(ctx).pop(true)),
      ],
    ),
  );
  if (saved == true) await SyncEngine.I.markRecoverySaved();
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
            footer: context.store.settings.personal
                ? context.tr('اسم‌ها و یادداشت‌هاشون، پاسخ‌های آماده، تنظیمات و وضعیت چت‌ها (خونده‌شده، منتظر جواب، پیگیری) روی همه‌ی دستگاه‌هایی که با این شماره وارد شدن یکی‌ان. همه‌چی قبل از رفتن روی همین دستگاه قفل (رمزنگاری) می‌شه. متن چت‌ها همگام نمی‌شه؛ از خود تلگرام و اینستاگرام و بقیه میاد.',
                    'Names and your notes, quick replies, settings and chat state (read, waiting, follow-ups) are the same on every device signed in with this number. Everything is locked (encrypted) on this device before it leaves. Chat text isn’t synced — it comes from Telegram, Instagram and the others.')
                : context.tr(
              'محصول‌ها با عکس، موجودی، سفارش‌ها، مشتری‌ها و یادداشت‌هاشون، لیست انتظار، پاسخ‌های سریع، تنظیمات فروشگاه، و وضعیت چت‌ها (خونده‌شده، منتظر جواب، پیگیری) روی همه‌ی دستگاه‌هایی که با این شماره وارد شدن یکی‌ان و هر تغییری چند ثانیه بعد همه‌جا دیده می‌شه. همه‌چی قبل از رفتن روی همین دستگاه قفل (رمزنگاری) می‌شه. متن چت‌ها همگام نمی‌شه؛ از خود تلگرام و اینستاگرام و بقیه میاد و با ورود دوباره برمی‌گرده.',
              'Products with photos, stock, orders, customers and their notes, the waitlist, quick replies, shop settings, and chat state (read, waiting, follow-ups) are the same on every device signed in with this number, a few seconds after any change. Everything is locked (encrypted) on this device before it leaves. Chat text isn’t synced — it comes from Telegram, Instagram and the others.',
            ),
            children: [
              STile(
                icon: ok ? Icons.cloud_done_rounded : (e.state == SyncState.error ? Icons.cloud_off_rounded : Icons.cloud_sync_rounded),
                color: ok ? const Color(0xFF30C15A) : (e.state == SyncState.error ? const Color(0xFFFF9500) : const Color(0xFF0A84FF)),
                title: _stateText(e, fa),
                subtitle: e.lastOk == null ? null : context.tr('آخرین بار: ${agoText(e.lastOk!, true)}', 'Last: ${agoText(e.lastOk!, false)}'),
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
          if (e.hasKey && !e.e2e)
            SGroup(
              header: context.tr('پشتیبان امن روی سرور روشنه', 'Secure server backup is on'),
              footer: context.tr(
                'همه‌چی روی همین دستگاه قفل (رمزنگاری) می‌شه و قفل‌شده روی سرور اینزو می‌مونه. کلیدش هم جدا از اطلاعات و قفل‌شده با کلید خود سرور نگه داشته می‌شه؛ برای همین با گوشی جدید فقط شماره و کد پیامکی کافیه و همه‌چی برمی‌گرده. هر بار که کلید به یه دستگاه داده می‌شه ثبت می‌شه.',
                'Everything is locked (encrypted) on this device and stays locked on Inzo’s server. Its key is kept apart from the data, locked with the server’s own key — so on a new phone your number and the SMS code are enough to bring everything back. Every time the key is given to a device, it’s logged.',
              ),
              children: [
                STile(icon: Icons.verified_user_rounded, color: const Color(0xFF30C15A), title: context.tr('گوشی جدید؟ فقط با شماره وارد شو', 'New phone? Just sign in with your number')),
              ],
            ),
          if (e.hasKey && e.e2e)
            SGroup(
              header: context.tr('رمزنگاری سرتاسری روشنه', 'End-to-end encryption is on'),
              footer: context.tr(
                'کلید فقط روی دستگاه‌های تو و تیمت هست؛ حتی اینزو نمی‌تونه اطلاعاتت رو بخونه. دستگاه جدید یا گوشی عضو تیم وقتی وارد بشه، بالای لیست چت‌ها می‌پرسه که راهش بدی یا نه (یا با کد ۶ رقمی از همین‌جا). کلید بازیابی رو یه جای امن نگه دار: اگه همه‌ی دستگاه‌ها رو از دست بدی، بدون اون اطلاعات برنمی‌گرده.',
                'The key is only on your and your team’s devices — not even Inzo can read your data. When a new device or a team member’s phone signs in, the top of the chat list asks whether to let it in (or use its 6-digit code here). Keep the recovery key somewhere safe: if you lose every device, your data can’t come back without it.',
              ),
              children: [
                STile(icon: Icons.verified_user_rounded, color: const Color(0xFF5E5CE6), title: context.tr('تأیید دستگاه جدید', 'Approve a new device'), onTap: () => _approve(context)),
                if (context.store.team == null || context.store.team!.isOwner)
                  STile(
                    icon: Icons.key_rounded,
                    color: const Color(0xFFFF9500),
                    title: context.tr('کلید بازیابی', 'Recovery key'),
                    value: e.recoverySaved ? context.tr('یادداشت شده', 'Saved') : context.tr('یادداشت نشده', 'Not saved'),
                    onTap: () => e.recoverySaved ? _showRecovery(context) : showRecoveryOnce(context),
                  ),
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
            AutoText(context.tr('کد ۶ رقمی‌ای که روی دستگاه جدید نوشته شده رو بزن.', 'Type the 6-digit code shown on the new device.')),
            const SizedBox(height: 10),
            CupertinoTextField(
              controller: ctrl,
              autofocus: true,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              inputFormatters: [const NumberInput(max: 8)],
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
    if (code == null || (code.length != 6 && code.length != 8) || !context.mounted) return;
    try {
      final (pub, name) = await SyncEngine.I.lookupPairing(code);
      if (!context.mounted) return;
      final ok = await showCupertinoDialog<bool>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: AutoText(context.tr('«$name» رو تأیید می‌کنی؟', 'Approve “$name”?')),
          content: AutoText(AppScope.read(context).settings.personal ? context.tr('این دستگاه همه‌ی اطلاعات حسابت رو می‌بینه. فقط اگه مال خودته تأیید کن.', 'It will see everything in your account. Approve only if it’s yours.') : context.tr('این دستگاه همه‌ی محصول‌ها، سفارش‌ها و مشتری‌های فروشگاه رو می‌بینه. فقط اگه مال خودت یا همکار مطمئنته تأیید کن.',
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

  Future<void> _showRecovery(BuildContext context) async {
    // already written down: showing it again on screen is a risk, so ask first
    final sure = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(context.tr('دوباره نشونش بدم؟', 'Show it again?')),
        content: AutoText(context.tr('فقط اگه گمش کردی. مطمئن شو کسی صفحه‌ت رو نمی‌بینه.', 'Only if you lost it. Make sure nobody can see your screen.')),
        actions: [
          CupertinoDialogAction(child: AutoText(context.tr('نه', 'No')), onPressed: () => Navigator.of(ctx).pop(false)),
          CupertinoDialogAction(child: AutoText(context.tr('نشون بده', 'Show')), onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );
    if (sure != true || !context.mounted) return;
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
            AutoText(context.tr('هر کی این رو داشته باشه، اطلاعاتت رو باز می‌کنه. برای کسی نفرست.', 'Anyone with this can open your data. Don’t send it to anyone.'),
                style: const TextStyle(fontSize: 13)),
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

  String _pretty(String c) => c.length == 8 ? '${c.substring(0, 4)} ${c.substring(4)}' : (c.length == 6 ? '${c.substring(0, 3)} ${c.substring(3)}' : c);

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    return SettingsPage(title: context.tr('تأیید این دستگاه', 'Approve this device'), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
        child: AutoText(
          context.store.team?.isMember == true
              ? context.tr('اطلاعات فروشگاه فقط با کلیدی باز می‌شه که روی دستگاه‌های صاحب فروشگاه و تیمه. درخواستت با همین کد بالای لیست چت‌هاشون نشون داده می‌شه؛ اگه کد یکی بود، یکی‌شون «تأیید» رو بزنه:',
                  'The shop’s data opens only with the key on the owner’s and the team’s devices. Your request shows at the top of their chat list — one of them taps Approve. This code works too:')
              : context.tr('اطلاعاتت فقط با کلیدی باز می‌شه که روی دستگاه‌های قبلیته. روی یکی از اون‌ها همین کد رو می‌بینی؛ اگه یکی بود «تأیید» رو بزن (یا تنظیمات ← حساب ← همگام‌سازی ← «تأیید دستگاه جدید» و این کد):',
                  'Your data opens only with the key on your other devices. On one of them tap Approve at the top of the chat list (or Settings → Account → Sync → “Approve a new device” with this code):'),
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

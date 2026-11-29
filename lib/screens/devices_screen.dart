import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../distribution.dart';
import '../server.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';

IconData _iconOf(String platform) => switch (platform) {
      'windows' => Icons.desktop_windows_rounded,
      'android' => Icons.phone_android_rounded,
      _ => Icons.phone_iphone_rounded,
    };

String _seen(SignedDevice d, bool fa) {
  if (d.current) return fa ? 'همین دستگاه' : 'This device';
  final a = ago(d.lastSeen, fa);
  return fa ? (a == 'الان' ? 'فعال، همین الان' : 'آخرین استفاده: $a پیش') : (a == 'now' ? 'Active now' : 'Last used $a ago');
}

/// Settings → Account → Devices: where this number is signed in; sign any of them out.
class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key});

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  List<SignedDevice>? _list;
  int _limit = 3;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (limit, list) = await Backend.devices();
      if (mounted) setState(() {
        _limit = limit;
        _list = list;
        _error = null;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = context.tr('لیست نیومد؛ دوباره امتحان کن', 'Could not load — try again'));
    }
  }

  Future<void> _drop(SignedDevice d) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(context.tr('خروج از ${d.name}؟', 'Sign out of ${d.name}?')),
        content: AutoText(context.tr('اون دستگاه برای ادامه باید دوباره با کد وارد بشه.', 'That device will need a new code to sign in again.')),
        actions: [
          CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
          CupertinoDialogAction(isDestructiveAction: true, child: AutoText(context.tr('خروج', 'Sign out')), onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await Backend.dropDevice(d.id);
      HapticFeedback.mediumImpact();
      if (mounted) toast(context, context.tr('از ${d.name} خارج شد', 'Signed out of ${d.name}'));
      _load();
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final list = _list;
    return SettingsPage(title: context.tr('دستگاه‌ها', 'Devices'), children: [
      if (_error != null)
        SGroup(children: [STile(icon: Icons.refresh_rounded, color: C.accent, title: _error!, onTap: _load)])
      else if (list == null)
        const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
      else
        SGroup(
          header: context.tr('${num2(list.length, true)} از ${num2(_limit, true)} دستگاه', '${list.length} of $_limit devices'),
          footer: context.tr(
            'این شماره روی حداکثر ${num2(_limit, true)} دستگاه با هم وارد می‌شه. برای ورود روی دستگاه جدید، از یکی از این‌ها خارج شو. دستگاهی که ۶۰ روز استفاده نشه خودش خارج می‌شه.',
            'This number can be signed in on up to $_limit devices at once. To sign in on a new one, sign out of one of these. A device unused for 60 days is signed out by itself.',
          ),
          children: [
            for (final d in list)
              STile(
                icon: _iconOf(d.platform),
                color: d.current ? const Color(0xFF30C15A) : const Color(0xFF8E8E93),
                title: d.name,
                subtitle: _seen(d, fa),
                trailing: d.current
                    ? null
                    : Tap(
                        onTap: () => _drop(d),
                        label: context.tr('خروج', 'Sign out'),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          child: AutoText(context.tr('خروج', 'Sign out'), style: TextStyle(color: C.red, fontWeight: FontWeight.w600, fontSize: 14.5)),
                        ),
                      ),
              ),
          ],
        ),
    ]);
  }
}

/// Sign-in hit the device limit: pick a device to sign out, then sign in here.
/// Returns the account (signed in) or null when closed.
Future<Map<String, dynamic>?> chooseDeviceToDrop(BuildContext context, TooManyDevices t) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (_) => _DropSheet(t),
  );
}

class _DropSheet extends StatefulWidget {
  const _DropSheet(this.t);
  final TooManyDevices t;

  @override
  State<_DropSheet> createState() => _DropSheetState();
}

class _DropSheetState extends State<_DropSheet> {
  late TooManyDevices _t = widget.t;
  final _pick = <String>{};
  bool _busy = false;
  String? _error;

  Future<void> _go() async {
    if (_pick.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = await Backend.replaceDevices(_t.pending, _pick.toList());
      HapticFeedback.mediumImpact();
      if (mounted) Navigator.of(context).pop(user);
    } on TooManyDevices catch (t) {
      // still on the limit (another device signed in meanwhile): choose again
      if (mounted) setState(() {
        _t = t;
        _pick.clear();
        _busy = false;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() {
        _error = e.message;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3)))),
          const SizedBox(height: 14),
          AutoText(context.tr('این شماره روی ${num2(_t.limit, true)} دستگاه وارد شده', 'This number is on ${_t.limit} devices'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          AutoText(context.tr('برای ورود روی این دستگاه، از یکی خارج شو.', 'To sign in here, sign out of one of them.'), style: TextStyle(fontSize: 14, color: C.sub2)),
          const SizedBox(height: 12),
          for (final d in _t.devices)
            Tap(
              scale: 0.98,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _pick.contains(d.id) ? _pick.remove(d.id) : _pick.add(d.id));
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: squircle(color: _pick.contains(d.id) ? C.accentSoft : C.group, radius: 16),
                child: Row(children: [
                  Icon(_iconOf(d.platform), color: C.sub2, size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      AutoText(d.name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                      AutoText(_seen(d, fa), style: TextStyle(fontSize: 12.5, color: C.sub)),
                    ]),
                  ),
                  Icon(_pick.contains(d.id) ? Icons.check_circle_rounded : Icons.circle_outlined, color: _pick.contains(d.id) ? C.accent : C.sub3),
                ]),
              ),
            ),
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: AutoText(_error!, style: TextStyle(color: C.red, fontSize: 13.5))),
          const SizedBox(height: 4),
          AnimatedOpacity(
            opacity: _pick.isEmpty ? 0.4 : 1,
            duration: const Duration(milliseconds: 180),
            child: PrimaryButton(
              label: _busy ? context.tr('صبر کن…', 'One moment…') : context.tr('خروج از اون و ورود این‌جا', 'Sign it out and sign in here'),
              icon: Icons.swap_horiz_rounded,
              onTap: _go,
            ),
          ),
        ]),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../distribution.dart';
import '../screens/payment_flow.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';

/// The shop website's own plan (0.51): days left, and buying it in builds that may sell.
/// The free trial includes the website; after that it has its own 3/6/12-month plan.
class SitePlanTile extends StatefulWidget {
  const SitePlanTile({super.key});

  @override
  State<SitePlanTile> createState() => _SitePlanTileState();
}

class _SitePlanTileState extends State<SitePlanTile> {
  bool? _active;
  DateTime? _until;
  List<Map<String, dynamic>> _plans = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!Server.hasSession) return;
    try {
      final j = await Server.call('GET', '/shop');
      if (!mounted) return;
      final plans = [for (final p in (j['sitePlans'] as List? ?? const [])) if (p is Map) Map<String, dynamic>.from(p)];
      sitePlanItems = [for (final p in plans) sitePlanItem(p)];
      setState(() {
        _active = j['siteActive'] == true;
        final u = j['siteUntil'];
        _until = u is num ? DateTime.fromMillisecondsSinceEpoch(u.toInt()) : null;
        _plans = plans;
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    if (_active == null) return const SizedBox.shrink();
    final days = _until == null ? 0 : (_until!.difference(DateTime.now()).inHours / 24).ceil().clamp(0, 9999);
    final value = _active!
        ? context.tr('${num2(days, true)} روز مونده', '$days days left')
        : context.tr('تموم شده', 'Ended');
    return SGroup(
      footer: _active!
          ? (days <= 7 ? context.tr('زمان سایت رو به پایانه؛ بعدش سایت بسته می‌شه (اطلاعاتش ۳۰ روز می‌مونه).', 'The website’s time is almost up; then the site closes (its data waits 30 days).') : null)
          : context.tr('سایتت بسته‌ست و منتشر نمی‌شه. اطلاعاتش ۳۰ روز می‌مونه؛ با تمدید برمی‌گرده.', 'Your site is closed and can’t be published. Its data waits 30 days; renewing brings it back.'),
      children: [
        STile(
          icon: Icons.event_available_rounded,
          color: _active! ? (days <= 7 ? C.amberBar : const Color(0xFF34C759)) : C.red,
          title: context.tr('زمان سایت', 'Website plan'),
          value: value,
          onTap: Distribution.sells && _plans.isNotEmpty ? () => _sheet(context, fa) : null,
        ),
      ],
    );
  }

  void _sheet(BuildContext context, bool fa) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText(context.tr('پلن سایت فروشگاه', 'Store website plan'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
            const SizedBox(height: 4),
            AutoText(context.tr('از امروز، یا بعد از روزهایی که هنوز داری، حساب می‌شه. فقط با اشتراک فعال خریدنیه.', 'Starts today, or after the days you still have. Needs an active subscription.'),
                style: TextStyle(fontSize: 13.5, color: C.sub, height: 1.5)),
            const SizedBox(height: 12),
            for (final p in _plans)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Tap(
                  onTap: () {
                    Navigator.of(ctx).pop();
                    buy(context, sitePlanItem(p)).then((_) => _load());
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                    decoration: squircle(color: C.field, radius: 14),
                    child: Row(children: [
                      Expanded(child: AutoText(context.tr('${num2((p['months'] as num).toInt(), true)} ماهه', '${p['months']} months'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink))),
                      AutoText(money((p['price'] as num).toInt(), fa), style: TextStyle(fontSize: 14.5, color: C.sub)),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

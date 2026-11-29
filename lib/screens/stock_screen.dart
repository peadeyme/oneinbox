import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../sales_radar.dart' show waitingFor;
import '../settings_kit.dart';
import '../store/site.dart';
import '../store/store_screens.dart' show ProductEditor, ImportPostsScreen;
import '../theme.dart';
import '../widgets.dart';
import 'waitlist_screen.dart';

/// Below this many (but not zero), a variant is «running out».
const lowAt = 2;

String _v(String color, String size, bool fa) {
  final parts = [color, size].where((x) => x.isNotEmpty).map((x) => fa ? faDigits(x) : x).toList();
  return parts.isEmpty ? (fa ? 'موجودی' : 'Stock') : parts.join(' · ');
}

/// Stock: every product and variant, what's held for unpaid orders, goods in, history.
class StockScreen extends StatefulWidget {
  const StockScreen({super.key});

  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  String? _open;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final products = store.products;
    var low = 0, held = 0;
    for (final p in products) {
      if (p.variants.any((v) {
        final n = p.stockOf(v.$1, v.$2);
        return n > 0 && n < lowAt;
      })) {
        low++;
      }
      held += store.reservedTotal(p.id);
    }
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        child: Column(children: [
          BackHeader(
            title: context.tr('انبار', 'Stock'),
            trailing: Tap(
              onTap: () => pushPage(context, const ProductEditor(product: null)),
              label: context.tr('محصول جدید', 'New product'),
              child: SizedBox(width: 44, height: 44, child: Icon(Icons.add_circle_rounded, color: C.accent, size: 28)),
            ),
          ),
          Expanded(
            child: products.isEmpty
                ? ListView(padding: const EdgeInsets.all(16), children: [
                    EmptyState(
                      icon: Icons.warehouse_outlined,
                      title: context.tr('هنوز محصولی نیست', 'No products yet'),
                      body: context.tr('محصول با رنگ و سایز و تعدادش اضافه کن؛ با هر سفارش خودش کم می‌شه و با لغو برمی‌گرده.',
                          'Add products with colors, sizes and counts; each order takes from stock and a cancel puts it back.'),
                    ),
                    const SizedBox(height: 12),
                    PrimaryButton(label: context.tr('محصول جدید', 'New product'), icon: Icons.add_rounded, onTap: () => pushPage(context, const ProductEditor(product: null))),
                    const SizedBox(height: 10),
                    Tap(
                      onTap: () => pushPage(context, const ImportPostsScreen()),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: AutoText(context.tr('یا از پست‌های کانال تلگرامت بیار', 'Or bring them from your Telegram channel posts'),
                            textAlign: TextAlign.center, style: TextStyle(color: C.accent, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ])
                : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
                    Row(children: [
                      _stat(num2(products.length, fa), context.tr('محصول', 'Products')),
                      const SizedBox(width: 8),
                      _stat(num2(low, fa), context.tr('رو به اتمام', 'Running out'), alert: low > 0),
                      const SizedBox(width: 8),
                      _stat(num2(held, fa), context.tr('رزرو تا پرداخت', 'Held for payment')),
                    ]),
                    const SizedBox(height: 12),
                    for (final p in products) _product(context, p, fa),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
                      child: AutoText(
                        context.tr('با ثبت سفارش موجودی کم می‌شه و با لغو برمی‌گرده؛ سایت فروشگاهی هم همین عددها رو نشون می‌ده. زیر ${num2(lowAt, true)} عدد «رو به اتمام» حساب می‌شه.',
                            'Orders take from stock and cancels put it back; the online store shows the same numbers. Under $lowAt counts as running out.'),
                        style: TextStyle(fontSize: 12, color: C.sub, height: 1.6),
                      ),
                    ),
                  ]),
          ),
        ]),
      ),
    );
  }

  Widget _stat(String v, String k, {bool alert = false}) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: squircle(color: C.card, radius: 14),
          child: Column(children: [
            AutoText(v, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: alert ? C.amberText : C.ink)),
            AutoText(k, style: TextStyle(fontSize: 11.5, color: C.sub)),
          ]),
        ),
      );

  Widget _product(BuildContext context, SiteProduct p, bool fa) {
    final store = context.store;
    final open = _open == p.id;
    final total = p.totalStock;
    final waiting = waitingFor(store, p);
    final out = p.variants.where((v) => p.stockOf(v.$1, v.$2) <= 0).toList();
    final lows = p.variants.where((v) {
      final n = p.stockOf(v.$1, v.$2);
      return n > 0 && n < lowAt;
    }).toList();
    final String line;
    final Color lineColor;
    if (total <= 0) {
      line = waiting.isEmpty ? context.tr('تموم شده', 'Sold out') : context.tr('تموم شده · ${num2(waiting.length, true)} نفر منتظرن', 'Sold out · ${waiting.length} waiting');
      lineColor = C.red;
    } else if (out.isNotEmpty && p.variants.length > 1) {
      line = context.tr('${_v(out.first.$1, out.first.$2, true)} تموم شده${out.length > 1 ? ' و ${num2(out.length - 1, true)} مدل دیگه' : ''}',
          '${_v(out.first.$1, out.first.$2, false)} sold out${out.length > 1 ? ' and ${out.length - 1} more' : ''}');
      lineColor = C.amberText;
    } else if (lows.isNotEmpty) {
      line = context.tr('${_v(lows.first.$1, lows.first.$2, true)} فقط ${num2(p.stockOf(lows.first.$1, lows.first.$2), true)} عدد', '${_v(lows.first.$1, lows.first.$2, false)}: only ${p.stockOf(lows.first.$1, lows.first.$2)} left');
      lineColor = C.amberText;
    } else {
      line = p.variants.length > 1 ? context.tr('همه‌ی مدل‌ها موجود', 'Every option in stock') : context.tr('موجود', 'In stock');
      lineColor = C.sub;
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: squircle(color: C.card, radius: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Tap(
          scale: 0.99,
          onTap: () => setState(() => _open = open ? null : p.id),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  AutoText(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: C.ink)),
                  const SizedBox(height: 2),
                  AutoText(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: lineColor)),
                ]),
              ),
              AutoText(num2(total, fa), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: total <= 0 ? C.red : C.ink)),
              const SizedBox(width: 4),
              Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: C.sub3),
            ]),
          ),
        ),
        if (open) ...[
          Divider(height: 1, color: C.line),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
            child: AutoText(
              [
                if (p.price > 0) context.tr('فروش ${moneyShort(p.price, true)}', 'Price ${moneyShort(p.price, false)}'),
                if (p.cost > 0) context.tr('خرید ${moneyShort(p.cost, true)}', 'Cost ${moneyShort(p.cost, false)}'),
                if (p.cost > 0 && p.price > p.cost) context.tr('سود هر عدد ${moneyShort(p.price - p.cost, true)}', 'Profit each ${moneyShort(p.price - p.cost, false)}'),
                if (p.cost == 0) context.tr('قیمت خرید وارد نشده (برای حساب سود)', 'No cost price yet (for profit)'),
              ].join(' · '),
              style: TextStyle(fontSize: 12.5, color: C.sub),
            ),
          ),
          _grid(context, p, fa),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Row(children: [
              _btn(context, Icons.add_box_rounded, context.tr('ورود کالا', 'Goods in'), () => _goodsIn(context, p)),
              _btn(context, Icons.history_rounded, context.tr('تاریخچه', 'History'), () => _history(context, p)),
              _btn(context, Icons.edit_rounded, context.tr('ویرایش', 'Edit'), () => pushPage(context, ProductEditor(product: p))),
              if (waiting.isNotEmpty && total > 0) _btn(context, Icons.campaign_rounded, context.tr('خبر بده', 'Notify'), () => pushPage(context, WaitlistScreen())),
            ]),
          ),
        ],
      ]),
    );
  }

  Widget _btn(BuildContext context, IconData icon, String label, VoidCallback onTap) => Expanded(
        child: Tap(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(children: [
              Icon(icon, size: 20, color: C.accent),
              const SizedBox(height: 2),
              AutoText(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: C.accent)),
            ]),
          ),
        ),
      );

  /// Colors down, sizes across; tap a number to correct it.
  Widget _grid(BuildContext context, SiteProduct p, bool fa) {
    final store = context.store;
    final colors = p.colors.isEmpty ? [''] : p.colors.map((c) => c.name).toList();
    final sizes = p.sizes.isEmpty ? [''] : p.sizes;
    Widget cell(String c, String z) {
      final n = p.stockOf(c, z);
      final held = store.reservedOf(p.id, c, z);
      final color = n <= 0 ? C.red : (n < lowAt ? C.amberText : C.ink);
      return Tap(
        onTap: () => _setCount(context, p, c, z),
        child: Container(
          height: 46,
          margin: const EdgeInsets.all(2),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: n <= 0 ? C.redBg : (n < lowAt ? C.amberBg : C.group), borderRadius: BorderRadius.circular(10)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            AutoText(num2(n, fa), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
            if (held > 0) AutoText(context.tr('+${num2(held, true)} رزرو', '+$held held'), style: TextStyle(fontSize: 9.5, color: C.sub)),
          ]),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: {0: const IntrinsicColumnWidth()},
        children: [
          if (p.sizes.isNotEmpty)
            TableRow(children: [
              const SizedBox(),
              for (final z in sizes) Padding(padding: const EdgeInsets.only(bottom: 2), child: AutoText(fa ? faDigits(z) : z, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: C.sub))),
            ]),
          for (final c in colors)
            TableRow(children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: AutoText(c.isEmpty ? (p.sizes.isEmpty ? context.tr('موجودی', 'Stock') : '') : c, style: TextStyle(fontSize: 12.5, color: C.sub2)),
              ),
              for (final z in sizes) cell(c, z),
            ]),
        ],
      ),
    );
  }

  Future<void> _setCount(BuildContext context, SiteProduct p, String c, String z) async {
    final store = context.store;
    final fa = store.isFa;
    final ctrl = TextEditingController(text: '${p.stockOf(c, z)}');
    final v = await showCupertinoDialog<int>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText('${p.name} · ${_v(c, z, fa)}'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(controller: ctrl, autofocus: true, textAlign: TextAlign.center, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly]),
        ),
        actions: [
          CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop()),
          CupertinoDialogAction(isDefaultAction: true, child: AutoText(context.tr('ثبت شمارش', 'Save count')), onPressed: () => Navigator.of(ctx).pop(int.tryParse(ctrl.text.trim()))),
        ],
      ),
    );
    ctrl.dispose();
    if (v == null) return;
    store.setStock(p, c, z, v);
    HapticFeedback.selectionClick();
  }

  Future<void> _goodsIn(BuildContext context, SiteProduct p) async {
    final store = context.store;
    final fa = store.isFa;
    final variants = p.variants;
    var pick = variants.first;
    var qty = 1;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: C.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AutoText(context.tr('ورود کالا · ${p.name}', 'Goods in · ${p.name}'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              if (variants.length > 1)
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final v in variants)
                    Tap(
                      onTap: () => setS(() => pick = v),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                        decoration: BoxDecoration(color: pick == v ? C.accentSoft : C.field, borderRadius: BorderRadius.circular(11), border: Border.all(color: pick == v ? C.accent : Colors.transparent)),
                        child: AutoText('${_v(v.$1, v.$2, fa)} · ${num2(p.stockOf(v.$1, v.$2), fa)}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pick == v ? C.accent : C.ink)),
                      ),
                    ),
                ]),
              const SizedBox(height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                _round(Icons.remove_rounded, qty > 1, () => setS(() => qty--)),
                SizedBox(width: 64, child: AutoText(num2(qty, fa), textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800))),
                _round(Icons.add_rounded, true, () => setS(() => qty++)),
              ]),
              const SizedBox(height: 6),
              AutoText(context.tr('موجودی بعدش: ${num2(p.stockOf(pick.$1, pick.$2) + qty, true)}', 'After: ${p.stockOf(pick.$1, pick.$2) + qty}'),
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: C.sub)),
              const SizedBox(height: 14),
              PrimaryButton(label: context.tr('اضافه به انبار', 'Add to stock'), icon: Icons.check_rounded, onTap: () => Navigator.of(ctx).pop(true)),
            ]),
          ),
        ),
      ),
    );
    if (ok != true) return;
    final wasOut = p.totalStock <= 0;
    store.moveStock(p, pick.$1, pick.$2, qty, 'in');
    HapticFeedback.mediumImpact();
    if (!context.mounted) return;
    final w = waitingFor(store, p);
    if (wasOut && w.isNotEmpty) {
      toast(context, context.tr('${num2(w.length, true)} نفر منتظر این محصولن؛ از رادار یا لیست انتظار خبرشون کن', '${w.length} people are waiting for this — tell them from the radar or the waitlist'));
    }
  }

  Widget _round(IconData icon, bool on, VoidCallback tap) => Tap(
        onTap: on ? tap : null,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: on ? C.accentSoft : C.field, shape: BoxShape.circle),
          child: Icon(icon, color: on ? C.accent : C.sub3),
        ),
      );

  void _history(BuildContext context, SiteProduct p) {
    final store = context.store;
    final fa = store.isFa;
    final moves = store.stockMoves.where((m) => m.productId == p.id).toList().reversed.take(60).toList();
    String why(StockMove m) => switch (m.why) {
          'in' => context.tr('ورود کالا', 'Goods in'),
          'order' => context.tr('سفارش #${num2(m.orderNo ?? 0, true)}', 'Order #${m.orderNo ?? 0}'),
          'cancel' => context.tr('لغو سفارش #${num2(m.orderNo ?? 0, true)}', 'Canceled #${m.orderNo ?? 0}'),
          _ => context.tr('شمارش دستی', 'Counted by hand'),
        };
    pushPage(
      context,
      SettingsPage(title: context.tr('تاریخچه‌ی ${p.name}', '${p.name} history'), children: [
        if (moves.isEmpty)
          EmptyState(icon: Icons.history_rounded, title: context.tr('هنوز تغییری ثبت نشده', 'No changes yet'), body: context.tr('ورود کالا، فروش و لغو این‌جا میاد.', 'Goods in, sales and cancels show here.'))
        else
          SGroup(children: [
            for (final m in moves)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      AutoText('${why(m)} · ${_v(m.color, m.size, fa)}', style: TextStyle(fontSize: 14, color: C.ink)),
                      AutoText(ago(m.at, fa), style: TextStyle(fontSize: 12, color: C.sub)),
                    ]),
                  ),
                  AutoText('${m.delta > 0 ? '+' : '−'}${num2(m.delta.abs(), fa)}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: m.delta > 0 ? C.greenInk : C.red)),
                ]),
              ),
          ]),
      ]),
    );
  }
}

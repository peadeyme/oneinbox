import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../app_state.dart';
import '../books.dart';
import '../digits.dart';
import '../report_export.dart';
import '../seed.dart';
import '../settings_kit.dart';
import '../store/site.dart';
import '../store/store_screens.dart' show keepImage, parseMoney;
import '../sync/blobs.dart';
import '../team.dart';
import '../theme.dart';
import '../widgets.dart';
import 'home_shell.dart' show GlassTabBar;
import 'order_detail_screen.dart';
import 'team_widgets.dart';

/// «−۱۲۰٬۰۰۰ تومان»: the minus stays on the number's side.
String signedMoney(int v, bool fa) => v < 0 ? '−${money(-v, fa)}' : money(v, fa);

String _dayText(DateTime d, bool fa) {
  final n = DateTime.now();
  if (d.year == n.year && d.month == n.month && d.day == n.day) return fa ? 'امروز' : 'Today';
  return fa ? jalaliLabel(d, withYear: JMonth.of(d).year != JMonth.of(n).year) : englishDayLabel(d, withYear: d.year != n.year);
}

/// A day of the Persian calendar, on two wheels (month, day). [from]…[to]: the months offered.
Future<DateTime?> pickDay(BuildContext context, {DateTime? initial, int before = 24, int after = 12, String? title}) {
  final fa = context.isFa;
  var first = JMonth.of(DateTime.now());
  for (var i = 0; i < before; i++) {
    first = first.before;
  }
  final months = [first];
  for (var i = 0; i < before + after; i++) {
    months.add(months.last.next);
  }
  final start = initial ?? DateTime.now();
  var mi = months.indexOf(JMonth.of(start)).clamp(0, months.length - 1).toInt();
  var day = JMonth.of(start).day(start);
  final days = FixedExtentScrollController(initialItem: day - 1);
  return showModalBottomSheet<DateTime>(
    context: context,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final len = months[mi].length;
      if (day > len) day = len;
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AutoText(title ?? context.tr('کدوم روز؟', 'Which day?'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
            SizedBox(
              height: 190,
              child: Directionality(
                textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
                child: Row(children: [
                  Expanded(
                    child: CupertinoPicker(
                      itemExtent: 38,
                      scrollController: days,
                      onSelectedItemChanged: (i) => day = i + 1,
                      children: [for (var i = 1; i <= len; i++) Center(child: AutoText(num2(i, fa), style: TextStyle(fontSize: 17, color: C.ink)))],
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: CupertinoPicker(
                      itemExtent: 38,
                      scrollController: FixedExtentScrollController(initialItem: mi),
                      onSelectedItemChanged: (i) => set(() => mi = i),
                      children: [for (final m in months) Center(child: AutoText('${m.name} ${num2(m.year, fa).replaceAll('٬', '').replaceAll(',', '')}', style: TextStyle(fontSize: 17, color: C.ink)))],
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 8),
            PrimaryButton(
              label: context.tr('همین روز', 'This day'),
              onTap: () {
                final n = DateTime.now();
                final d = months[mi].start.add(Duration(days: day - 1, hours: 12));
                final today = d.year == n.year && d.month == n.month && d.day == n.day;
                Navigator.pop(ctx, today ? n : DateTime(d.year, d.month, d.day, 12));
              },
            ),
          ]),
        ),
      );
    }),
  );
}

Widget _moneyField(BuildContext context, TextEditingController c, String label, {bool focus = false, ValueChanged<String>? onChanged}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: squircle(color: C.field, radius: 14),
      child: Row(children: [
        AutoText(label, style: TextStyle(fontSize: 15, color: C.sub2)),
        const SizedBox(width: 12),
        Expanded(
          child: TextField(
            controller: c,
            autofocus: focus,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.end,
            inputFormatters: const [NumberInput()],
            onChanged: onChanged,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink),
            decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: '0', hintStyle: TextStyle(color: C.sub3)),
          ),
        ),
        const SizedBox(width: 6),
        AutoText(context.tr('تومان', 'Toman'), style: TextStyle(fontSize: 13, color: C.sub)),
      ]),
    );

Widget _textField(TextEditingController c, String hint) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: squircle(color: C.field, radius: 14),
      child: Directionality(
        textDirection: fieldDir(),
        child: TextField(
          controller: c,
          textDirection: fieldDir(),
          style: TextStyle(fontSize: 15, color: C.ink),
          decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf(hint), hintStyle: TextStyle(color: C.sub)),
        ),
      ),
    );

Widget _pick(String label, bool on, VoidCallback tap) => Tap(
      onTap: tap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: on ? C.accentSoft : C.field, borderRadius: BorderRadius.circular(12), border: Border.all(color: on ? C.accent : Colors.transparent)),
        child: AutoText(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: on ? C.accent : C.text2)),
      ),
    );

/// A sheet that stays above the keyboard.
Future<T?> _sheet<T>(BuildContext context, Widget Function(BuildContext ctx, StateSetter set) body) => showModalBottomSheet<T>(
      context: context,
      backgroundColor: C.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
              child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(18, 16, 18, 16), child: body(ctx, set)),
            ),
          ),
        ),
      ),
    );

/// «حساب‌وکتاب»: the month's real profit, what came in and went out, and who owes whom.
class BooksScreen extends StatefulWidget {
  const BooksScreen({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<BooksScreen> createState() => _BooksScreenState();
}

class _BooksScreenState extends State<BooksScreen> {
  JMonth _month = JMonth.of(DateTime.now());
  DateTime? _from, _to;
  bool _all = false;

  DateTime get _start => _from ?? _month.start;
  DateTime get _end => _to ?? _month.end;

  Future<void> _range() async {
    final a = await pickDay(context, initial: _start, after: 0, title: context.tr('از کدوم روز؟', 'From which day?'));
    if (a == null || !mounted) return;
    final b = await pickDay(context, initial: _from == null ? DateTime.now() : _to!.subtract(const Duration(days: 1)), after: 0, title: context.tr('تا کدوم روز؟', 'To which day?'));
    if (b == null || !mounted) return;
    final (x, y) = a.isBefore(b) ? (a, b) : (b, a);
    setState(() {
      _from = DateTime(x.year, x.month, x.day);
      _to = DateTime(y.year, y.month, y.day + 1);
    });
  }

  Widget _title(String t, {String? more, VoidCallback? onMore}) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(6, 20, 6, 8),
        child: Row(children: [
          Expanded(child: AutoText(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.sub))),
          if (more != null) Tap(onTap: onMore, child: AutoText(more, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.accent))),
        ]),
      );

  Widget _row(String label, int v, {bool minus = false, bool strong = false, String? note, VoidCallback? onTap}) {
    final fa = context.isFa;
    return Tap(
      scale: onTap == null ? 1 : 0.99,
      haptic: onTap != null,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(label, style: TextStyle(fontSize: 15, fontWeight: strong ? FontWeight.w800 : FontWeight.w500, color: C.ink)),
              if (note != null) AutoText(note, style: TextStyle(fontSize: 12, color: C.sub, height: 1.5)),
            ]),
          ),
          const SizedBox(width: 10),
          AutoText(minus && v != 0 ? signedMoney(-v, fa) : signedMoney(v, fa),
              style: TextStyle(fontSize: strong ? 17 : 15, fontWeight: strong ? FontWeight.w800 : FontWeight.w600, color: strong && v < 0 ? C.red : (minus && v > 0 ? C.text2 : C.ink))),
          if (onTap != null) Icon(Icons.chevron_right_rounded, size: 18, color: C.sub3),
        ]),
      ),
    );
  }

  Widget _action(IconData i, String label, VoidCallback tap) => Expanded(
        child: Tap(
          onTap: tap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: squircle(color: C.card, radius: 16),
            child: Column(children: [
              Icon(i, color: C.accent, size: 22),
              const SizedBox(height: 4),
              FittedBox(fit: BoxFit.scaleDown, child: AutoText(label, maxLines: 1, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.ink))),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    if (!store.can(Perm.reports)) return NoAccess(Perm.reports);
    final custom = _from != null;
    final b = Books.of(store.orders, store.book, _start, _end);
    final len = _end.difference(_start);
    final (ps, pe) = custom ? (_start.subtract(len), _start) : (_month.before.start, _month.start);
    // this month against the same days of the one before, not against all of it
    final now = DateTime.now();
    final running = !custom && _month == JMonth.of(now);
    final cut = ps.add(now.difference(_start));
    final old = Books.of(store.orders, store.book, ps, running && cut.isBefore(pe) ? cut : pe);
    final debts = Debts.of(store.orders, store.book, (id) => store.customer(id).show(fa));
    final due = debts.due(now).length;
    final missing = store.costsMissing();
    final o = b.order;
    final lines = _all ? b.lines : b.lines.take(6).toList();
    final outs = b.outBy.entries.toList()..sort((x, y) => y.value.compareTo(x.value));
    final maxOut = outs.isEmpty ? 1 : outs.first.value;
    final body = ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, widget.embedded ? GlassTabBar.reserved + 20 : 40), children: [
      Row(children: [
        Tap(
          label: context.tr('ماه قبل', 'Month before'),
          onTap: () => setState(() {
            if (custom) _month = JMonth.of(_from!);
            _from = _to = null;
            _month = _month.before;
          }),
          child: Padding(padding: const EdgeInsets.all(10), child: Icon(Icons.chevron_left_rounded, color: C.accent)),
        ),
        Expanded(
          child: Tap(
            onTap: _range,
            child: Column(children: [
              AutoText(
                custom
                    ? '${_dayText(_from!, fa)} ${fa ? 'تا' : 'to'} ${_dayText(_to!.subtract(const Duration(days: 1)), fa)}'
                    : '${_month.name} ${fa ? faDigits('${_month.year}') : _month.year}',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.ink),
              ),
              AutoText(custom ? context.tr('تاریخ دلخواه', 'Your own dates') : context.tr('بزن برای تاریخ دلخواه', 'Tap for your own dates'), style: TextStyle(fontSize: 12, color: C.sub)),
            ]),
          ),
        ),
        Tap(
          label: context.tr('ماه بعد', 'Next month'),
          onTap: !custom && _month == JMonth.of(now)
              ? null
              : () => setState(() {
                    if (custom) {
                      _from = _to = null;
                      _month = JMonth.of(now);
                    } else {
                      _month = _month.next;
                    }
                  }),
          child: Padding(padding: const EdgeInsets.all(10), child: Icon(custom ? Icons.close_rounded : Icons.chevron_right_rounded, color: !custom && _month == JMonth.of(now) ? C.sub3 : C.accent)),
        ),
      ]),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: squircle(color: C.card, radius: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AutoText(b.profit < 0 ? context.tr('ضرر', 'Loss') : context.tr('سود واقعی', 'Real profit'), style: TextStyle(fontSize: 13, color: C.sub)),
          const SizedBox(height: 2),
          AutoText(signedMoney(b.profit, fa), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: b.profit < 0 ? C.red : C.greenInk)),
          if (!old.empty)
            AutoText(
              custom
                  ? context.tr('همین‌قدر روزِ قبلش: ${signedMoney(old.profit, true)}', 'As many days before: ${signedMoney(old.profit, false)}')
                  : (running
                      ? context.tr('تا همین روزِ ${_month.before.name}: ${signedMoney(old.profit, true)}', 'By this day last month: ${signedMoney(old.profit, false)}')
                      : context.tr('${_month.before.name}: ${signedMoney(old.profit, true)}', 'The month before: ${signedMoney(old.profit, false)}')),
              style: TextStyle(fontSize: 13, color: C.sub2),
            ),
        ]),
      ),
      if (missing.isNotEmpty)
        Tap(
          scale: 0.99,
          onTap: () => pushPage(context, const MissingCostsScreen()),
          child: Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(12),
            decoration: squircle(color: C.amberBg, radius: 16),
            child: AutoText(
              o.salesNoCost > 0
                  ? context.tr('${money(o.salesNoCost, true)} از فروش این مدت قیمت خرید نداره و سودش تو این عدد نیست. بزن تا قیمت خریدشون رو بنویسی.', '${money(o.salesNoCost, false)} of these sales have no purchase price, so their profit isn’t in this. Tap to write them.')
                  : context.tr('${num2(missing.length, true)} محصول فروخته‌شده قیمت خرید نداره. بزن تا بنویسی.', '${missing.length} sold products have no purchase price. Tap to write them.'),
              style: TextStyle(fontSize: 13, color: C.amberText, height: 1.6),
            ),
          ),
        ),
      const SizedBox(height: 10),
      Row(children: [
        _action(Icons.remove_circle_outline_rounded, context.tr('خرج', 'Expense'), () => editEntry(context, k: 'out')),
        const SizedBox(width: 8),
        _action(Icons.add_circle_outline_rounded, context.tr('درآمد', 'Income'), () => editEntry(context, k: 'in')),
        const SizedBox(width: 8),
        if (store.can(Perm.stock)) ...[_action(Icons.inventory_2_outlined, context.tr('خرید کالا', 'Goods in'), () => pushPage(context, const GoodsInScreen())), const SizedBox(width: 8)],
        _action(Icons.handshake_outlined, context.tr('طلب و بدهی', 'Debts'), () => pushPage(context, const DebtsScreen())),
      ]),
      if (debts.owed.isNotEmpty || debts.owe.isNotEmpty)
        Tap(
          scale: 0.99,
          onTap: () => pushPage(context, const DebtsScreen()),
          child: Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(12),
            decoration: squircle(color: due > 0 ? C.amberBg : C.card, radius: 16),
            child: AutoText(
              [
                if (debts.owedSum > 0) context.tr('طلبت ${money(debts.owedSum, true)}', 'Owed to you ${money(debts.owedSum, false)}'),
                if (debts.oweSum > 0) context.tr('بدهیت ${money(debts.oweSum, true)}', 'You owe ${money(debts.oweSum, false)}'),
                if (due > 0) context.tr('${num2(due, true)} تاش موعدش رسیده', '$due due'),
              ].join(' · '),
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: due > 0 ? C.amberText : C.text2),
            ),
          ),
        ),
      _title(context.tr('سود از کجا اومده', 'Where it comes from')),
      Container(
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: squircle(color: C.card, radius: 18),
        child: Column(children: [
          _row(context.tr('فروش کالا', 'Goods sold'), o.sales, note: context.tr('تخفیف و برگشتی‌ها ازش کم شده', 'Discounts and refunds are off')),
          _row(context.tr('قیمت خریدشون', 'What they cost'), o.sales - o.salesNoCost - o.profit, minus: true),
          if (o.salesNoCost > 0) _row(context.tr('فروش بدون قیمت خرید', 'Sales with no cost price'), o.salesNoCost, minus: true, note: context.tr('سودش معلوم نیست، حساب نشده', 'Profit not known, left out')),
          _row(context.tr('کرایه‌ی ارسال از مشتری', 'Shipping from customers'), o.shipIn),
          _row(context.tr('هزینه‌ی واقعی ارسال', 'Real shipping cost'), o.shipCost,
              minus: true, note: o.shipUnknown == 0 ? null : context.tr('هزینه‌ی ${num2(o.shipUnknown, true)} سفارش رو ننوشتی؛ تو صفحه‌ی خود سفارش بنویس', '${o.shipUnknown} orders have none written; add it on the order')),
          if (b.otherIn > 0) _row(context.tr('درآمد دیگه', 'Other income'), b.otherIn),
          _row(context.tr('خرج‌ها', 'Expenses'), b.expenses, minus: true),
          Divider(height: 10, color: C.line2),
          _row(b.profit < 0 ? context.tr('ضرر', 'Loss') : context.tr('سود واقعی', 'Real profit'), b.profit, strong: true),
        ]),
      ),
      if (outs.isNotEmpty) ...[
        _title(context.tr('خرج کجا رفته', 'Where it went')),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: squircle(color: C.card, radius: 18),
          child: Column(children: [
            for (final e in outs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(children: [
                  Row(children: [
                    Expanded(
                      child: AutoText(
                        () {
                          final c = BookCat.out.firstWhere((c) => c.id == e.key, orElse: () => BookCat.out.last);
                          return '${fa ? c.fa : c.en}${c.profit ? '' : context.tr(' (تو سود حساب نیست)', ' (not in profit)')}';
                        }(),
                        style: TextStyle(fontSize: 14, color: C.ink),
                      ),
                    ),
                    AutoText(money(e.value, fa), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink)),
                  ]),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Container(height: 6, color: C.chip, alignment: AlignmentDirectional.centerStart, child: FractionallySizedBox(widthFactor: (e.value / maxOut).clamp(0.02, 1.0), child: Container(color: C.accent))),
                  ),
                ]),
              ),
          ]),
        ),
      ],
      _title(context.tr('پولی که جابه‌جا شده', 'Money that moved')),
      Container(
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: squircle(color: C.card, radius: 18),
        child: Column(children: [
          _row(context.tr('اومده', 'In'), b.cashIn),
          _row(context.tr('رفته', 'Out'), b.cashOut, minus: true, note: b.goodsOut > 0 ? context.tr('${money(b.goodsOut, true)}ش خرید کالاست', '${money(b.goodsOut, false)} of it goods') : null),
          _row(context.tr('مونده', 'Left'), b.cash, strong: true),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
            child: AutoText(context.tr('فقط از چیزهایی که این‌جا ثبت شده؛ موجودی حساب بانکیت نیست.', 'Only from what’s written here; it isn’t your bank balance.'), style: TextStyle(fontSize: 12, color: C.sub, height: 1.5)),
          ),
        ]),
      ),
      _title(context.tr('نوشته‌ها', 'Entries'), more: b.lines.length > 6 ? (_all ? context.tr('کمتر', 'Less') : context.tr('همه (${num2(b.lines.length, true)})', 'All (${b.lines.length})')) : null, onMore: () => setState(() => _all = !_all)),
      if (b.lines.isEmpty)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: squircle(color: C.card, radius: 18),
          child: AutoText(context.tr('هنوز خرجی ننوشتی. اجاره، تبلیغ، بسته‌بندی… هر چی خرج می‌کنی رو بزن «خرج» تا سود واقعیت معلوم بشه. به دستیار هم می‌تونی بگی: «۵۰۰ هزار تومن اجاره دادم».', 'Nothing written yet. Add rent, ads, packaging… so the real profit shows. You can also tell the assistant.'),
              style: TextStyle(fontSize: 14, color: C.text2, height: 1.7)),
        )
      else
        Container(
          decoration: squircle(color: C.card, radius: 18),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [for (final (d, e) in lines) _line(d, e, fa)]),
        ),
      const SizedBox(height: 14),
      Tap(
        scale: 0.98,
        onTap: () {
          store.audit('export', 'حساب‌وکتاب (اکسل)');
          exportBooks(context, store, b, name: custom ? null : '${_month.year}-${_month.month}');
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: squircle(color: C.card, radius: 16),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.table_view_rounded, color: Color(0xFF1D6F42), size: 20),
            const SizedBox(width: 8),
            AutoText(context.tr('اکسل این مدت برای حسابدار', 'Excel for the accountant'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF1D6F42))),
          ]),
        ),
      ),
    ]);
    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(bottom: false, child: Column(children: [BackHeader(title: context.tr('حساب‌وکتاب', 'Accounts')), Expanded(child: body)])),
    );
  }

  Widget _line(DateTime d, BookEntry e, bool fa) {
    final c = BookCat.of(e);
    return Tap(
      scale: 0.99,
      onTap: () => editEntry(context, entry: e),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText([fa ? c.fa : c.en, if (e.who.isNotEmpty) e.who].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
              AutoText([_dayText(d, fa), if (e.monthly) context.tr('هر ماه', 'monthly'), if (e.note.isNotEmpty) e.note, if (e.goods.isNotEmpty) e.goods.map((g) => '${g.name} ×${num2(g.qty, fa)}').join('، ')].join(' · '),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: C.sub)),
            ]),
          ),
          if (e.photo.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.image_outlined, size: 17, color: C.sub3)),
          const SizedBox(width: 8),
          AutoText('${e.isIn ? '+' : '−'}${money(e.amount, fa)}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: e.isIn ? C.greenInk : C.ink)),
        ]),
      ),
    );
  }
}

String? _photoFile(String p) {
  final f = SyncBlobs.isRef(p) ? SyncBlobs.localFor(SyncBlobs.shaOfRef(p)) : p;
  return f != null && f.isNotEmpty && File(f).existsSync() ? f : null;
}

/// A new line of the book, or an old one changed. k: 'out' | 'in' | 'owed' | 'owe'.
Future<void> editEntry(BuildContext context, {BookEntry? entry, String k = 'out', String who = ''}) async {
  final store = AppScope.read(context);
  final fa = store.isFa;
  final e = entry?.copy() ?? BookEntry(id: Seed.id('bk'), k: k, amount: 0, cat: k == 'out' ? '' : 'other', who: who, at: DateTime.now());
  final amount = TextEditingController(text: e.amount > 0 ? '${e.amount}' : '');
  final note = TextEditingController(text: e.note), person = TextEditingController(text: e.who);
  final title = switch (e.k) {
    'in' => context.tr('درآمد', 'Income'),
    'owed' => context.tr('طلب (باید بگیرم)', 'Owed to me'),
    'owe' => context.tr('بدهی (باید بدم)', 'I owe'),
    _ => context.tr('خرج', 'Expense'),
  };
  await _sheet<void>(context, (ctx, set) {
    final file = _photoFile(e.photo);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: AutoText(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: C.ink))),
        if (entry != null && (store.can(Perm.delete) || entry.by == store.myId))
          TextButton(
            onPressed: () async {
              final yes = await showCupertinoDialog<bool>(
                context: ctx,
                builder: (c) => CupertinoAlertDialog(
                  title: AutoText(context.tr('پاک بشه؟', 'Delete it?')),
                  content: e.goods.isEmpty ? null : AutoText(context.tr('موجودی انبار عوض نمی‌شه؛ اگه لازمه خودت درستش کن.', 'Stock doesn’t change; fix it yourself if needed.')),
                  actions: [
                    CupertinoDialogAction(onPressed: () => Navigator.pop(c, false), child: AutoText(context.tr('نه', 'No'))),
                    CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(c, true), child: AutoText(context.tr('پاک کن', 'Delete'))),
                  ],
                ),
              );
              if (yes != true) return;
              store.removeBook(entry);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: AutoText(context.tr('پاک کن', 'Delete'), style: TextStyle(color: C.red)),
          ),
      ]),
      const SizedBox(height: 10),
      _moneyField(context, amount, context.tr('مبلغ', 'Amount'), focus: entry == null),
      const SizedBox(height: 10),
      if (!e.isDebt) ...[
        Wrap(spacing: 6, runSpacing: 6, children: [for (final c in e.isIn ? BookCat.income : BookCat.out) _pick(fa ? c.fa : c.en, e.cat == c.id, () => set(() => e.cat = c.id))]),
        const SizedBox(height: 10),
      ],
      _textField(person, e.isDebt ? context.tr('کی؟ (اسم)', 'Who?') : context.tr('به کی؟ (اگه خواستی)', 'Who? (optional)')),
      const SizedBox(height: 8),
      _textField(note, context.tr('توضیح (اگه خواستی)', 'Note (optional)')),
      const SizedBox(height: 10),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        _pick('${context.tr('تاریخ:', 'Date:')} ${_dayText(e.at, fa)}', false, () async {
          final d = await pickDay(ctx, initial: e.at, after: 0);
          if (d != null) set(() => e.at = d);
        }),
        if (e.isDebt)
          _pick(e.due == null ? context.tr('موعد نداره', 'No due day') : '${context.tr('موعد:', 'Due:')} ${_dayText(e.due!, fa)}', e.due != null, () async {
            final d = await pickDay(ctx, initial: e.due ?? DateTime.now(), before: 0, title: context.tr('موعدش کیه؟', 'When is it due?'));
            if (d != null) set(() => e.due = d);
          }),
        if (!e.isDebt)
          _pick(context.tr('هر ماه تکرار بشه', 'Every month'), e.monthly, () => set(() {
                e.monthly = !e.monthly;
                e.until = null;
              })),
        if (file == null)
          _pick(context.tr('عکس فاکتور', 'Receipt photo'), false, () async {
            final f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 82, maxWidth: 1600);
            if (f == null) return;
            final kept = await keepImage(f.path);
            set(() => e.photo = kept);
          }),
      ]),
      if (e.monthly)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: AutoText(context.tr('هر ماه همین روز خودش حساب می‌شه. وقتی تموم شد، این‌جا خاموشش کن؛ ماه‌های قبل می‌مونن.', 'It counts every month on this day. Turn it off here when it ends; past months stay.'), style: TextStyle(fontSize: 12, color: C.sub, height: 1.6)),
        ),
      if (e.isDebt && e.due != null)
        Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 0), child: AutoText(context.tr('روز موعد، تو «کارهای امروز» یادت می‌ندازه.', '“Today’s jobs” reminds you that day.'), style: TextStyle(fontSize: 12, color: C.sub))),
      if (file != null) ...[
        const SizedBox(height: 10),
        Row(children: [
          Tap(
            onTap: () => Navigator.of(ctx).push(MaterialPageRoute<void>(
                builder: (_) => Scaffold(backgroundColor: Colors.black, appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white), body: InteractiveViewer(child: Center(child: Image.file(File(file))))))),
            child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(File(file), width: 84, height: 84, fit: BoxFit.cover)),
          ),
          TextButton(onPressed: () => set(() => e.photo = ''), child: AutoText(context.tr('بردار', 'Remove'), style: TextStyle(color: C.red))),
        ]),
      ],
      const SizedBox(height: 14),
      PrimaryButton(
        label: context.tr('ثبت', 'Save'),
        onTap: () {
          e.amount = parseMoney(amount.text);
          e.note = note.text.trim();
          e.who = person.text.trim();
          if (e.amount <= 0) return toast(ctx, context.tr('مبلغ رو بنویس', 'Write the amount'));
          if (e.isDebt && e.amount < e.paidSum) return toast(ctx, context.tr('از پولی که تا حالا داده شده کمتره', 'That’s less than what’s been paid'));
          if (e.isDebt && e.who.isEmpty && e.note.isEmpty) return toast(ctx, context.tr('بنویس مال کیه', 'Write whose it is'));
          if (e.cat.isEmpty) e.cat = 'other';
          // turned off: what it counted before stays, nothing after today
          if (entry != null && entry.monthly && !e.monthly && JMonth.of(e.at) != JMonth.of(DateTime.now())) {
            e.monthly = true;
            e.until = DateTime.now();
          }
          // the rent went up: from this month on; the months before keep what they were
          final month = JMonth.of(DateTime.now());
          if (entry != null && entry.monthly && e.monthly && e.until == null && (entry.amount != e.amount || entry.cat != e.cat) && JMonth.of(entry.at).minus(month) < 0) {
            final d = JMonth.of(entry.at).day(entry.at);
            store.saveBook(entry.copy()..until = month.start.subtract(const Duration(hours: 1)));
            store.saveBook(BookEntry.fromJson({...e.toJson(), 'id': Seed.id('bk'), 'at': month.start.add(Duration(days: (d < month.length ? d : month.length) - 1, hours: 12)).toIso8601String()}));
            showHint(context, context.tr('از این ماه عوض شد؛ ماه‌های قبل همون موندن', 'Changed from this month; past months stay'));
          } else {
            store.saveBook(e);
          }
          HapticFeedback.mediumImpact();
          Navigator.pop(ctx);
        },
      ),
    ]);
  });
  for (final c in [amount, note, person]) {
    Future.delayed(const Duration(milliseconds: 600), c.dispose);
  }
}

/// Who owes the shop and whom the shop owes: deposits' rest, cash on delivery, refunds, and what was written by hand.
class DebtsScreen extends StatelessWidget {
  const DebtsScreen({super.key});

  Future<void> _paid(BuildContext context, BookEntry e) async {
    final store = AppScope.read(context);
    final c = TextEditingController(text: '${e.left}');
    await _sheet<void>(context, (ctx, set) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoText(e.k == 'owed' ? context.tr('چقدرش رو گرفتی؟', 'How much did you get?') : context.tr('چقدرش رو دادی؟', 'How much did you pay?'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: C.ink)),
          const SizedBox(height: 12),
          _moneyField(context, c, context.tr('مبلغ', 'Amount')),
          const SizedBox(height: 14),
          PrimaryButton(
            label: context.tr('ثبت', 'Save'),
            onTap: () {
              final n = parseMoney(c.text);
              if (n <= 0) return;
              store.payDebt(e, n);
              HapticFeedback.mediumImpact();
              Navigator.pop(ctx);
            },
          ),
        ]));
    Future.delayed(const Duration(milliseconds: 600), c.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    if (!store.can(Perm.reports)) return NoAccess(Perm.reports);
    final d = Debts.of(store.orders, store.book, (id) => store.customer(id).show(fa));
    final now = DateTime.now();
    Widget row(DebtRow r, bool owed) {
      final late = r.due != null && !r.due!.isAfter(DateTime(now.year, now.month, now.day, 23, 59));
      final o = r.order;
      return Tap(
        scale: 0.99,
        onTap: () => o != null ? pushPage(context, OrderDetailScreen(orderId: o.id)) : editEntry(context, entry: r.entry),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(r.who.isEmpty ? '—' : r.who, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
                AutoText(
                  o != null
                      ? '${context.tr('سفارش #${num2(o.number, true)}', 'Order #${o.number}')} · ${owed ? (o.payBy == 'cod' ? context.tr('پرداخت موقع تحویل', 'cash on delivery') : context.tr('بقیه‌ی بیعانه', 'rest of a deposit')) : context.tr('برگشت پول', 'refund')}'
                      : [if (r.due != null) '${context.tr('موعد', 'due')} ${_dayText(r.due!, fa)}' else _dayText(r.since, fa), if (r.entry!.paidSum > 0) context.tr('از ${money(r.entry!.amount, true)}', 'of ${money(r.entry!.amount, false)}'), if (r.entry!.note.isNotEmpty) r.entry!.note].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: late ? C.red : C.sub),
                ),
              ]),
            ),
            AutoText(money(r.left, fa), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
            if (r.entry != null)
              TextButton(onPressed: () => _paid(context, r.entry!), child: AutoText(owed ? context.tr('گرفتم', 'Got it') : context.tr('دادم', 'Paid'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w700)))
            else
              Icon(Icons.chevron_right_rounded, color: C.sub3),
          ]),
        ),
      );
    }

    return SettingsPage(title: context.tr('طلب و بدهی', 'Debts'), children: [
      Row(children: [
        Expanded(child: _pick(context.tr('+ طلب جدید', '+ Owed to me'), true, () => editEntry(context, k: 'owed'))),
        const SizedBox(width: 8),
        Expanded(child: _pick(context.tr('+ بدهی جدید', '+ I owe'), true, () => editEntry(context, k: 'owe'))),
      ]),
      if (d.owed.isEmpty && d.owe.isEmpty)
        EmptyState(
            icon: Icons.handshake_outlined, title: context.tr('طلب و بدهی‌ای نیست', 'No debts'), body: context.tr('بقیه‌ی بیعانه‌ها و سفارش‌های پرداخت در محل خودشون این‌جا میان.', 'Deposits’ rest and cash-on-delivery orders show up here by themselves.')),
      if (d.owed.isNotEmpty)
        SGroup(header: context.tr('باید بگیری: ${money(d.owedSum, true)}', 'To get: ${money(d.owedSum, false)}'), children: [for (final r in d.owed) row(r, true)]),
      if (d.owe.isNotEmpty)
        SGroup(header: context.tr('باید بدی: ${money(d.oweSum, true)}', 'To pay: ${money(d.oweSum, false)}'), children: [for (final r in d.owe) row(r, false)]),
    ]);
  }
}

/// Goods bought: what, how many, for how much, from whom; into stock, with the average cost.
class GoodsInScreen extends StatefulWidget {
  const GoodsInScreen({super.key, this.product});
  final SiteProduct? product;

  @override
  State<GoodsInScreen> createState() => _GoodsInScreenState();
}

class _GoodsInScreenState extends State<GoodsInScreen> {
  final _supplier = TextEditingController(), _paid = TextEditingController();
  final _lines = <GoodsLine>[];
  bool _allPaid = true, _asked = false;
  DateTime? _due;
  String _photo = '';

  int get _sum => _lines.fold(0, (s, l) => s + l.sum);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    if (widget.product != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _add(widget.product!);
      });
    }
  }

  @override
  void dispose() {
    _supplier.dispose();
    _paid.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    final store = AppScope.read(context);
    final q = TextEditingController();
    final p = await _sheet<SiteProduct>(context, (ctx, set) {
      final l = store.products.where((p) => q.text.trim().isEmpty || p.name.contains(q.text.trim())).toList();
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AutoText(context.tr('کدوم محصول؟', 'Which product?'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: C.ink)),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: squircle(color: C.field, radius: 14),
          child: Directionality(
            textDirection: fieldDir(),
            child: TextField(controller: q, onChanged: (_) => set(() {}), textDirection: fieldDir(), decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf(context.tr('جستجو', 'Search')), hintStyle: TextStyle(color: C.sub))),
          ),
        ),
        const SizedBox(height: 6),
        if (l.isEmpty) Padding(padding: const EdgeInsets.all(12), child: AutoText(context.tr('محصولی نیست؛ اول تو انبار بسازش.', 'No product; add it in Stock first.'), style: TextStyle(color: C.sub))),
        for (final p in l.take(40))
          Tap(
            scale: 0.99,
            onTap: () => Navigator.pop(ctx, p),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
              child: Row(children: [
                Expanded(child: AutoText(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: C.ink))),
                AutoText(context.tr('${num2(p.totalStock, true)} تا', '${p.totalStock}'), style: TextStyle(fontSize: 13, color: C.sub)),
              ]),
            ),
          ),
      ]);
    });
    Future.delayed(const Duration(milliseconds: 600), q.dispose);
    if (p != null && mounted) await _add(p);
  }

  /// How many of each colour / size, and the price of one.
  Future<void> _add(SiteProduct p) async {
    final fa = context.isFa;
    final cost = TextEditingController(text: p.cost > 0 ? '${p.cost}' : '');
    final n = {for (final v in p.variants) v: TextEditingController()};
    final ok = await _sheet<bool>(
        context,
        (ctx, set) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AutoText(p.name, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: C.ink)),
              const SizedBox(height: 12),
              _moneyField(context, cost, context.tr('قیمت خرید هر عدد', 'Cost of one')),
              const SizedBox(height: 12),
              for (final e in n.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    Expanded(
                      child: AutoText([e.key.$1, e.key.$2].where((x) => x.isNotEmpty).map((x) => fa ? faDigits(x) : x).join(' · ').isEmpty ? context.tr('تعداد', 'How many') : [e.key.$1, e.key.$2].where((x) => x.isNotEmpty).map((x) => fa ? faDigits(x) : x).join(' · '),
                          style: TextStyle(fontSize: 15, color: C.ink)),
                    ),
                    Container(
                      width: 90,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: squircle(color: C.field, radius: 12),
                      child: TextField(
                        controller: e.value,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        inputFormatters: const [NumberInput(max: 5)],
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink),
                        decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: '0', hintStyle: TextStyle(color: C.sub3)),
                      ),
                    ),
                  ]),
                ),
              const SizedBox(height: 6),
              PrimaryButton(
                label: context.tr('اضافه کن', 'Add'),
                onTap: () {
                  if (n.values.every((c) => parseMoney(c.text) == 0)) return toast(ctx, context.tr('تعداد رو بنویس', 'Write how many'));
                  Navigator.pop(ctx, true);
                },
              ),
            ]));
    if (ok == true && mounted) {
      setState(() {
        for (final e in n.entries) {
          final q = parseMoney(e.value.text);
          if (q > 0) _lines.add(GoodsLine(pid: p.id, name: p.name, color: e.key.$1, size: e.key.$2, qty: q, cost: parseMoney(cost.text)));
        }
      });
    }
    Future.delayed(const Duration(milliseconds: 600), () {
      cost.dispose();
      for (final c in n.values) {
        c.dispose();
      }
    });
  }

  void _save() {
    final store = AppScope.read(context);
    final paid = _allPaid ? _sum : parseMoney(_paid.text);
    if (paid > _sum) return toast(context, context.tr('بیشتر از جمع خریده', 'That’s more than the total'));
    if (paid < _sum && _supplier.text.trim().isEmpty) return toast(context, context.tr('بنویس به کی بدهکاری', 'Write whom you owe'));
    store.goodsIn(List.of(_lines), supplier: _supplier.text.trim(), paid: paid, due: _due, photo: _photo);
    HapticFeedback.mediumImpact();
    showHint(context, context.tr('رفت تو انبار ✓', 'In stock ✓'));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    if (!store.can(Perm.stock)) return NoAccess(Perm.stock);
    final noCost = _lines.any((l) => l.cost == 0);
    // the money part is for who sees the reports; a stock keeper only counts the goods
    final money_ = store.can(Perm.reports);
    return SettingsPage(title: context.tr('خرید کالا', 'Goods in'), children: [
      SGroup(children: [
        for (final (i, l) in _lines.indexed)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  AutoText([l.name, l.color, l.size].where((x) => x.isNotEmpty).map((x) => fa ? faDigits(x) : x).join(' · '), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
                  AutoText(l.cost == 0 ? context.tr('${num2(l.qty, true)} تا · بدون قیمت خرید', '${l.qty} · no cost') : '${num2(l.qty, fa)} × ${money(l.cost, fa)}', style: TextStyle(fontSize: 13, color: C.sub)),
                ]),
              ),
              if (l.cost > 0) AutoText(money(l.sum, fa), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink)),
              IconButton(onPressed: () => setState(() => _lines.removeAt(i)), icon: Icon(Icons.remove_circle_outline_rounded, size: 20, color: C.sub3)),
            ]),
          ),
        STile(icon: Icons.add_rounded, color: C.accent, title: context.tr('افزودن محصول', 'Add a product'), onTap: _choose),
      ]),
      if (_lines.isNotEmpty) ...[
        if (_sum > 0) ...[
          SGroup(header: context.tr('از کی خریدی', 'Bought from'), children: [Padding(padding: const EdgeInsets.all(10), child: _textField(_supplier, context.tr('اسم فروشنده / تولیدی (اگه خواستی)', 'Supplier (optional)')))]),
          SGroup(header: context.tr('پولش: ${money(_sum, true)}', 'Total: ${money(_sum, false)}'), children: [
            SSwitch(icon: Icons.check_circle_rounded, color: const Color(0xFF34C759), title: context.tr('همه‌ش رو دادم', 'All paid'), value: _allPaid, onChanged: (v) => setState(() => _allPaid = v)),
            if (!_allPaid) ...[
              Padding(padding: const EdgeInsets.fromLTRB(10, 4, 10, 4), child: _moneyField(context, _paid, context.tr('الان دادم', 'Paid now'), onChanged: (_) => setState(() {}))),
              STile(
                icon: Icons.event_rounded,
                color: const Color(0xFFFF9500),
                title: context.tr('موعد بقیه‌ش', 'The rest is due'),
                value: _due == null ? context.tr('بدون موعد', 'No day') : _dayText(_due!, fa),
                onTap: () async {
                  final d = await pickDay(context, initial: _due, before: 0);
                  if (d != null && mounted) setState(() => _due = d);
                },
              ),
            ],
            STile(
              icon: Icons.image_rounded,
              color: const Color(0xFF34AADC),
              title: _photo.isEmpty ? context.tr('عکس فاکتور', 'Invoice photo') : context.tr('عکس فاکتور هست ✓', 'Invoice photo ✓'),
              onTap: () async {
                final f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 82, maxWidth: 1600);
                if (f == null) return;
                final kept = await keepImage(f.path);
                if (mounted) setState(() => _photo = kept);
              },
            ),
          ]),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 14),
          child: AutoText(
            [
              if (noCost) context.tr('بدون قیمت خرید، سود این کالاها حساب نمی‌شه.', 'Without a cost, their profit isn’t known.'),
              context.tr('اگه از قبل هم موجودی داشته باشی، قیمت خرید میانگین می‌شه. قیمت فروش عوض نمی‌شه.', 'With stock left from before, the cost becomes the average. Selling prices don’t change.'),
              if (_sum > 0 && !money_) context.tr('مبلغش تو حساب‌وکتاب فروشگاه نوشته نمی‌شه؛ به صاحب فروشگاه بگو.', 'The amount isn’t written in the shop’s accounts; tell the owner.'),
            ].join('\n'),
            style: TextStyle(fontSize: 13, color: C.sub, height: 1.6),
          ),
        ),
        PrimaryButton(label: context.tr('بره تو انبار', 'Put in stock'), icon: Icons.check_rounded, onTap: _save),
      ],
    ]);
  }
}

/// A7: products sold with no purchase price; writing it here also counts their past sales.
class MissingCostsScreen extends StatelessWidget {
  const MissingCostsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    if (!store.can(Perm.reports) || !store.can(Perm.stock)) return NoAccess(Perm.stock);
    final l = store.costsMissing();
    return SettingsPage(title: context.tr('قیمت خرید جامونده', 'Missing costs'), children: [
      if (l.isEmpty)
        EmptyState(icon: Icons.check_circle_outline_rounded, title: context.tr('همه قیمت خرید دارن', 'Every cost is written'), body: context.tr('سود همه‌ی فروش‌هات حساب می‌شه.', 'All your sales’ profit counts.'))
      else
        SGroup(
          footer: context.tr('قیمتی که بنویسی برای فروش‌های قبلیِ همین محصول هم حساب می‌شه. سفارشی که قیمت خرید داشته، عوض نمی‌شه.', 'It counts for this product’s past sales too. Orders that had a cost don’t change.'),
          children: [
            for (final (p, n) in l)
              STile(
                icon: Icons.sell_rounded,
                color: const Color(0xFFFF9500),
                title: p.name,
                subtitle: context.tr('${num2(n, true)} تا فروخته‌شده · قیمت فروش ${money(p.price, true)}', '$n sold · price ${money(p.price, false)}'),
                value: p.cost > 0 ? money(p.cost, fa) : null,
                onTap: () async {
                  final c = TextEditingController(text: p.cost > 0 ? '${p.cost}' : '');
                  await _sheet<void>(context, (ctx, set) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        AutoText(p.name, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: C.ink)),
                        const SizedBox(height: 12),
                        _moneyField(context, c, context.tr('هر عدد رو چند خریدی؟', 'Cost of one'), focus: true),
                        const SizedBox(height: 14),
                        PrimaryButton(
                          label: context.tr('ثبت', 'Save'),
                          onTap: () {
                            final v = parseMoney(c.text);
                            if (v <= 0) return;
                            p.cost = v;
                            store.saveProduct(p);
                            final k = store.fillCosts(p);
                            Navigator.pop(ctx);
                            toast(context, context.tr('برای ${num2(k, true)} تا فروش قبلی هم حساب شد', 'Counted for $k past sales too'));
                          },
                        ),
                      ]));
                  Future.delayed(const Duration(milliseconds: 600), c.dispose);
                },
              ),
          ],
        ),
    ]);
  }
}

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';

/// Your own wording for the messages Inzo sends to customers. Each one has a
/// Persian and an English version; Inzo picks the one in the customer's language.
class TemplatesScreen extends StatefulWidget {
  const TemplatesScreen({super.key});

  @override
  State<TemplatesScreen> createState() => _TemplatesScreenState();
}

class _TemplatesScreenState extends State<TemplatesScreen> {
  static const _items = [
    ('invoice', 'سرتیتر فاکتور', 'Invoice heading', '{order} {amount}'),
    ('payment', 'درخواست پرداخت', 'Payment request', '{amount}'),
    ('paid', 'تأیید پرداخت', 'Payment confirmed', '{order}'),
    ('shipping', 'ارسال سفارش', 'Order shipped', '{order} {carrier} {code} {link}'),
    ('delivered', 'تحویل سفارش', 'Order delivered', '{order}'),
    ('address', 'درخواست آدرس', 'Address request', ''),
  ];

  /// What goes out when the box is left empty (shown as its hint).
  static const _defaults = {
    'invoice.fa': 'فاکتور سفارش #{order} — مبلغ {amount} تومان',
    'invoice.en': 'Invoice for order #{order} — {amount} Toman',
    'payment.fa': 'لطفاً مبلغ {amount} تومان رو به کارت فروشگاه واریز کن و عکس رسید رو بفرست 🙏',
    'payment.en': 'Please pay {amount} Toman to the store’s card and send a photo of the receipt 🙏',
    'paid.fa': 'پرداخت سفارش #{order} تأیید شد ✅ ممنون از خریدت!',
    'paid.en': 'Payment for order #{order} confirmed ✅ Thank you!',
    'shipping.fa': 'سفارش #{order} با {carrier} ارسال شد 📦 کد رهگیری: {code}',
    'shipping.en': 'Order #{order} shipped with {carrier} 📦 Tracking code: {code}',
    'delivered.fa': 'سفارش #{order} تحویل داده شد 🎉',
    'delivered.en': 'Order #{order} was delivered 🎉',
    'address.fa': AppState.addressRequestFa,
    'address.en': AppState.addressRequestEn,
  };

  Widget _field(String key, String hint, bool ltr) {
    final store = context.store;
    final c = TextEditingController(text: store.settings.templates[key] ?? '');
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: squircle(color: C.field, radius: 14),
      child: Directionality(textDirection: ltr ? TextDirection.ltr : TextDirection.rtl, child: TextField(
        controller: c,
        minLines: 2,
        maxLines: 6,
        textDirection: ltr ? TextDirection.ltr : TextDirection.rtl,
        onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
        onChanged: (v) => store.updateSettings((x) => x.templates = {...x.templates, key: v}),
        style: TextStyle(fontSize: 15, color: C.ink, height: 1.5),
        decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hint, hintMaxLines: 6, hintStyle: TextStyle(color: C.sub, fontSize: 14, height: 1.5)),
      )),
    );
  }

  Widget _label(String t) => Padding(padding: const EdgeInsets.only(top: 10), child: AutoText(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: C.sub)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: context.tr('قالب پیام‌ها', 'Message templates')),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
              AutoText(
                context.tr('متن پیام‌هایی که برای مشتری فرستاده می‌شن رو خودت بنویس. خالی بذاری، همون متن کم‌رنگ فرستاده می‌شه. زبانش رو «زبان کار» تعیین می‌کنه (تنظیمات › ظاهر و زبان).',
                    'Write the messages sent to customers in your own words. Left empty, the faded text is sent. Their language follows your work language (Settings › Appearance and language).'),
                style: TextStyle(fontSize: 14, color: C.sub, height: 1.6),
              ),
              for (final it in _items) ...[
                const SizedBox(height: 20),
                AutoText(context.isFa ? it.$2 : it.$3, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
                if (it.$4.isNotEmpty) AutoText(context.tr('جای‌خالی‌ها: ${it.$4}', 'Placeholders: ${it.$4}'), style: TextStyle(fontSize: 12, color: C.accent)),
                // one box in your work language; both when you write to each customer in theirs
                if (context.store.settings.workLang != 'en') ...[
                  if (context.store.settings.workLang == 'auto') _label('فارسی'),
                  _field('${it.$1}.fa', _defaults['${it.$1}.fa']!, false),
                ],
                if (context.store.settings.workLang != 'fa') ...[
                  if (context.store.settings.workLang == 'auto') _label('English'),
                  _field('${it.$1}.en', _defaults['${it.$1}.en']!, true),
                ],
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

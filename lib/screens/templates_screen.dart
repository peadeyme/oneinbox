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

  Widget _field(String key, String hint, bool ltr) {
    final store = context.store;
    final c = TextEditingController(text: store.settings.templates[key] ?? '');
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(14)),
      child: TextField(
        controller: c,
        minLines: 2,
        maxLines: 6,
        textDirection: ltr ? TextDirection.ltr : TextDirection.rtl,
        onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
        onChanged: (v) => store.updateSettings((x) => x.templates = {...x.templates, key: v}),
        style: TextStyle(fontSize: 14.5, color: C.ink, height: 1.5),
        decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hint, hintStyle: TextStyle(color: C.sub3, fontSize: 13.5)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: context.tr('قالب پیام‌ها', 'Message templates')),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
              AutoText(
                context.tr('متن پیام‌هایی که برای مشتری فرستاده می‌شن رو خودت بنویس. خالی بذاری، متن پیش‌فرض فرستاده می‌شه. نسخه‌ی فارسی برای مشتری فارسی‌زبان (و فینگلیش)، و انگلیسی برای مشتری انگلیسی‌زبان.',
                    'Write the messages sent to customers in your own words. Leave empty to use the default. Persian goes to Persian (and Finglish) speakers, English to English speakers.'),
                style: TextStyle(fontSize: 13.5, color: C.sub, height: 1.6),
              ),
              for (final it in _items) ...[
                const SizedBox(height: 20),
                AutoText(context.isFa ? it.$2 : it.$3, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
                if (it.$4.isNotEmpty) AutoText(context.tr('جای‌خالی‌ها: ${it.$4}', 'Placeholders: ${it.$4}'), style: TextStyle(fontSize: 12, color: C.accent)),
                _field('${it.$1}.fa', 'فارسی', false),
                _field('${it.$1}.en', 'English', true),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

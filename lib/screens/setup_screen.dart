import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../ops.dart';
import '../data.dart';
import '../settings_kit.dart';
import '../store/store_screens.dart' show ProductsScreen;
import '../theme.dart';
import '../widgets.dart';
import 'logo_editor.dart';
import 'settings_screen.dart' show ConnectedAppsPage, openChannelConnect, pickAccountMode;
import '../media/voice_print.dart';
import 'tg_bot_tile.dart';
import 'voice_enroll_screen.dart';

/// The six steps to a ready shop. Each one is read from what's really set up,
/// and each can be skipped and done later from here.
class SetupStep {
  const SetupStep(this.id, this.titleFa, this.titleEn, this.done, this.skipped, this.hintFa, this.hintEn);
  final String id;
  final String titleFa;
  final String titleEn;
  final bool done;
  final bool skipped;
  final String hintFa;
  final String hintEn;

  bool get settled => done || skipped;

  static List<SetupStep> of(AppState store) {
    final s = store.settings;
    final skip = s.setupSkipped;
    final once = s.setupDone;
    final chats = s.tgConnected || s.waLinked || s.botTokens.values.any((t) => t.isNotEmpty);
    final shop = s.storeName.trim().isNotEmpty && s.storeName.trim() != 'فروشگاه من' && s.cardNumber.trim().length >= 16;
    final ship = s.shipMethods.isNotEmpty || s.shipTime.trim().isNotEmpty || s.shipCost.trim().isNotEmpty;
    final facts = ship && (s.returns.trim().isNotEmpty || s.sizing.trim().isNotEmpty);
    return [
      SetupStep('mode', 'حالت حساب', 'Account mode', s.modeChosen || once.contains('mode'), false,
          s.modeChosen ? (s.personal ? 'شخصی' : 'کسب‌وکار') : 'شخصی یا کسب‌وکار؟', s.modeChosen ? (s.personal ? 'Personal' : 'Business') : 'Personal or business?'),
      // connections show what's connected right now (not «was once»)
      SetupStep('ig', 'وصل کردن اینستاگرام', 'Connect Instagram', s.igLinked, skip.contains('ig'),
          s.igLinked ? '@${s.igUser} وصل شد' : 'دایرکت‌ها و کامنت‌های پیج بیزنس', s.igLinked ? '@${s.igUser} connected' : 'Your business page’s DMs and comments'),
      SetupStep('chats', 'تلگرام، واتس‌اپ، بله، روبیکا و ایتا', 'Telegram, WhatsApp, Bale, Rubika, Eitaa', chats, skip.contains('chats'),
          'هر کدوم که پیام مشتری ازش میاد', 'Whichever your customers write on'),
      SetupStep('shop', 'اطلاعات فروشگاه', 'Shop details', shop || once.contains('shop'), skip.contains('shop'), 'اسم، نوع کالا، شماره کارت', 'Name, what you sell, card number'),
      SetupStep('products', 'محصولات و موجودی', 'Products and stock', store.products.isNotEmpty || once.contains('products'), skip.contains('products'),
          store.products.isEmpty ? 'از پست‌های کانال بخون یا دستی اضافه کن' : '${faDigits('${store.products.length}')} محصول',
          store.products.isEmpty ? 'From your channel posts or by hand' : '${store.products.length} products'),
      SetupStep('facts', 'ارسال و آشنا کردن دستیار', 'Shipping and the assistant', facts || once.contains('facts'), skip.contains('facts'), 'روش‌های ارسال با قیمت و زمان، مرجوعی، سایزبندی', 'Couriers with price and time, returns, sizing'),
      // Z16 (19-12): the assistant learns your voice right at the start (3 sentences)
      SetupStep('voice', 'یاد دادن صدات به دستیار', 'Teach the assistant your voice', VoicePrint.I.enrolled || once.contains('voice'), skip.contains('voice'),
          'سه جمله بخون تا فقط به صدای خودت گوش بده', 'Read three sentences so it listens only to you'),
      // W9: new orders from your site and renewal notes come to you on Telegram
      SetupStep('bot', 'وصل کردن ربات تلگرام اینزو', 'Link Inzo’s Telegram bot', TgBotTile.linked || once.contains('bot'), skip.contains('bot'),
          'خبر سفارش جدید سایت، کد ورود و یادآوری تمدید', 'New site orders, login codes and renewal notes'),
    ];
  }

  /// Remember the steps done on this device for the whole account, so every
  /// device of this number shows the same progress. Call outside build.
  static void remember(AppState store) {
    final s = store.settings;
    // panel › رشد: the setup funnel (each step counted once per device)
    final all = of(store);
    for (final x in all) {
      if (x.done) Ops.setupDone(x.id);
    }
    if (all.every((x) => x.settled)) Ops.setupDone('ready');
    final add = [for (final x in of(store)) if (x.done && x.id != 'ig' && x.id != 'chats' && !s.setupDone.contains(x.id)) x.id];
    if (add.isEmpty) return;
    store.updateSettings((b) => b.setupDone = [...b.setupDone, ...add]);
  }

  /// (settled, out of n+1) — the last is «ready», settled when the others are.
  static (int, int) progress(AppState store) {
    final l = of(store);
    final n = l.where((x) => x.settled).length;
    // the last step, «ready», is settled when all the others are
    return (n == l.length ? l.length + 1 : n, l.length + 1);
  }
}

void _openStep(BuildContext context, String id) {
  switch (id) {
    case 'mode':
      pickAccountMode(context);
    case 'ig':
      openChannelConnect(context, Channel.ig);
    case 'chats':
      pushPage(context, const ConnectedAppsPage());
    case 'shop':
      pushPage(context, const SetupShopScreen());
    case 'products':
      pushPage(context, const ProductsScreen());
    case 'facts':
      pushPage(context, const SetupFactsScreen());
    case 'voice':
      pushPage(context, const VoiceEnrollScreen());
    case 'bot':
      pushPage(context, const _BotPage());
  }
}

/// W9: the Telegram bot row on its own page (from the checklist).
class _BotPage extends StatelessWidget {
  const _BotPage();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.tr('ربات تلگرام اینزو', 'Inzo’s Telegram bot'))),
        body: ListView(padding: const EdgeInsets.all(16), children: const [TgBotTile()]),
      );
}

/// In «All», until the shop is ready (or the card is closed; it stays in Settings).
class SetupCard extends StatelessWidget {
  const SetupCard({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    WidgetsBinding.instance.addPostFrameCallback((_) => SetupStep.remember(store));
    if (store.settings.setupHidden) return const SizedBox.shrink();
    final (n, of) = SetupStep.progress(store);
    if (n >= of) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Tap(
        scale: 0.99,
        onTap: () => pushPage(context, const SetupScreen()),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
          decoration: squircle(color: C.accentSoft, radius: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.rocket_launch_rounded, size: 18, color: C.accent),
              const SizedBox(width: 8),
              Expanded(
                child: AutoText(context.tr('راه‌اندازی فروشگاه · ${num2(n, true)} از ${num2(of, true)}', 'Set up your shop · $n of $of'),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: C.accent)),
              ),
              Tap(
                onTap: () {
                  store.updateSettings((x) => x.setupHidden = true);
                  toast(context, context.tr('از تنظیمات ← کسب‌وکار هم در دسترسه', 'Still in Settings → Business'));
                },
                label: context.tr('بستن', 'Close'),
                child: SizedBox(width: 32, height: 28, child: Icon(Icons.close_rounded, size: 18, color: C.accent)),
              ),
            ]),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(value: n / of, minHeight: 5, backgroundColor: C.card, valueColor: AlwaysStoppedAnimation(C.accent)),
            ),
          ]),
        ),
      ),
    );
  }
}

class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    WidgetsBinding.instance.addPostFrameCallback((_) => SetupStep.remember(store));
    final fa = store.isFa;
    final steps = SetupStep.of(store);
    final (n, of) = SetupStep.progress(store);
    final ready = n >= of;
    final next = steps.where((x) => !x.settled).firstOrNull;
    return SettingsPage(title: context.tr('راه‌اندازی فروشگاه', 'Set up your shop'), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AutoText(context.tr('${num2(n, true)} از ${num2(of, true)} انجام شد', '$n of $of done'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.accent)),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(value: n / of, minHeight: 6, backgroundColor: C.card, valueColor: AlwaysStoppedAnimation(C.accent)),
          ),
          const SizedBox(height: 10),
          AutoText(context.tr('چند قدم کوتاه. هر کدوم رو می‌تونی رد کنی و بعداً از همین‌جا ادامه بدی.', 'A few short steps. Skip any and come back to it here.'),
              style: TextStyle(fontSize: 13.5, color: C.sub, height: 1.6)),
        ]),
      ),
      SGroup(children: [
        for (var i = 0; i < steps.length; i++) _stepRow(context, i + 1, steps[i], fa),
        _readyRow(context, ready, fa),
      ]),
      if (next != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
          child: PrimaryButton(
            label: context.tr('ادامه: ${next.titleFa}', 'Next: ${next.titleEn}'),
            icon: Icons.arrow_back_rounded,
            onTap: () => _openStep(context, next.id),
          ),
        ),
    ]);
  }

  Widget _stepRow(BuildContext context, int no, SetupStep st, bool fa) {
    final store = context.store;
    return Tap(
      scale: 0.99,
      onTap: () => _openStep(context, st.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: st.done ? C.greenBg : (st.skipped ? C.chip : C.accentSoft), shape: BoxShape.circle),
            child: st.done
                ? Icon(Icons.check_rounded, size: 17, color: C.greenInk)
                : AutoText(num2(no, fa), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: st.skipped ? C.sub : C.accent)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(fa ? st.titleFa : st.titleEn, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: st.skipped && !st.done ? C.sub : C.ink)),
              AutoText(st.skipped && !st.done ? context.tr('رد شد · بزن تا انجامش بدی', 'Skipped · tap to do it') : (fa ? st.hintFa : st.hintEn),
                  style: TextStyle(fontSize: 12.5, color: C.sub)),
            ]),
          ),
          if (!st.settled)
            Tap(
              onTap: () {
                HapticFeedback.selectionClick();
                store.updateSettings((x) => x.setupSkipped = [...x.setupSkipped, st.id]);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: AutoText(context.tr('رد کن', 'Skip'), style: TextStyle(fontSize: 13, color: C.sub2, fontWeight: FontWeight.w600)),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _readyRow(BuildContext context, bool ready, bool fa) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: ready ? C.greenBg : C.chip, shape: BoxShape.circle),
            child: ready ? Icon(Icons.check_rounded, size: 17, color: C.greenInk) : AutoText(num2(6, fa), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: C.sub)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(context.tr('آماده‌ای!', 'You’re ready!'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: ready ? C.ink : C.sub)),
              const SizedBox(height: 2),
              AutoText(
                context.tr(
                  'بالای «همه» رادار فروش نشون می‌ده کجا پول مونده. تو هر چت «/ai» بنویس تا جواب آماده بشه. دستیار پایین صفحه کارهای کلی رو با صدا یا متن انجام می‌ده.',
                  'The sales radar at the top of «All» shows where money is waiting. Type «/ai» in any chat for a ready reply. The assistant at the bottom does the rest by voice or text.',
                ),
                style: TextStyle(fontSize: 12.5, color: C.sub, height: 1.6),
              ),
            ]),
          ),
        ]),
      );
}

const _shopTypes = [
  ('پوشاک', 'Clothing'),
  ('کیف و کفش', 'Bags & shoes'),
  ('آرایشی', 'Beauty'),
  ('اکسسوری', 'Accessories'),
  ('دیجیتال', 'Electronics'),
  ('خوراکی', 'Food'),
  ('سایر', 'Other'),
];

/// Step 3: name, what you sell, the card customers pay to.
class SetupShopScreen extends StatelessWidget {
  const SetupShopScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final s = store.settings;
    return SettingsPage(title: context.tr('اطلاعات فروشگاه', 'Shop details'), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
        child: AutoText(
          context.tr('دستیار با این‌ها برای مشتری‌ها می‌نویسه، و فاکتور و درخواست پرداخت با یه ضربه می‌ره.', 'The assistant writes to customers with these, and invoices and payment requests go in one tap.'),
          style: TextStyle(fontSize: 13.5, color: C.sub, height: 1.6),
        ),
      ),
      SGroup(children: [
        SField(label: context.tr('اسم فروشگاه', 'Shop name'), initial: s.storeName == 'فروشگاه من' ? '' : s.storeName, onChanged: (v) => store.updateSettings((x) => x.storeName = v.trim().isEmpty ? 'فروشگاه من' : v.trim())),
        const ShopLogoTile(),
      ]),
      SGroup(header: context.tr('چی می‌فروشی؟', 'What do you sell?'), children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (f, e) in _shopTypes)
              Tap(
                onTap: () {
                  HapticFeedback.selectionClick();
                  store.updateSettings((x) => x.shopType = x.shopType == f ? '' : f);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(color: s.shopType == f ? C.accentSoft : C.field, borderRadius: BorderRadius.circular(12), border: Border.all(color: s.shopType == f ? C.accent : Colors.transparent)),
                  child: AutoText(fa ? f : e, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: s.shopType == f ? C.accent : C.ink)),
                ),
              ),
          ]),
        ),
      ]),
      SGroup(
        header: context.tr('کارت برای واریز', 'Card for payments'),
        footer: context.tr('فقط روی گوشی خودت ذخیره می‌شه و توی درخواست پرداخت برای مشتری می‌ره.', 'Kept on your phone only, and sent to customers in payment requests.'),
        children: [
          SField(
            label: context.tr('شماره کارت', 'Card number'),
            initial: s.cardNumber,
            ltr: true,
            keyboard: TextInputType.number,
            formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(16)],
            onChanged: (v) => store.updateSettings((x) => x.cardNumber = v),
          ),
          SField(label: context.tr('به نام', 'Card holder'), initial: s.cardHolder, onChanged: (v) => store.updateSettings((x) => x.cardHolder = v)),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 20),
        child: PrimaryButton(label: context.tr('ذخیره', 'Save'), icon: Icons.check_rounded, onTap: () => Navigator.of(context).pop()),
      ),
    ]);
  }
}

/// «About my business»: in the seller's own words, saved and editable any time.
/// The assistant, the smart DM, captions and the weekly plan all read it.
class BizAboutScreen extends StatelessWidget {
  const BizAboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    return SettingsPage(title: context.tr('درباره‌ی کسب‌وکار من', 'About my business'), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
        child: AutoText(
          context.tr(
              'به زبون خودت بنویس؛ هوش مصنوعی (دستیار، دایرکت هوشمند، کپشن و برنامه‌ی هفتگی) از روی همین پیشنهاد می‌ده. هر وقت خواستی کم و زیادش کن.\n\nمثلاً:\n• چی می‌فروشی و از کجا (تولید خودمون، وارداتی…)\n• مشتری‌هات کیان (سن، شهر، سلیقه)\n• لحن (صمیمی، رسمی، شوخ)\n• هدفت (فروش بیشتر، فالوور، برند)\n• چی برات مهمه (کیفیت، قیمت، ارسال سریع…)\n• چی رو هیچ‌وقت نباید گفت',
              'Write it in your own words; the AI (assistant, smart DM, captions, weekly plan) suggests from it. Edit it any time.\n\nFor example:\n• What you sell and where it comes from\n• Who your customers are (age, city, taste)\n• Tone (friendly, formal, playful)\n• Your goal (more sales, followers, brand)\n• What matters to you (quality, price, fast shipping…)\n• What should never be said'),
          style: TextStyle(fontSize: 13.5, color: C.sub, height: 1.7),
        ),
      ),
      SGroup(children: [
        SField(label: context.tr('درباره‌ی کسب‌وکارت…', 'About your business…'), initial: s.bizAbout, lines: 10, onChanged: (v) => store.updateSettings((x) => x.bizAbout = v.length > 1500 ? v.substring(0, 1500) : v)),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 20),
        child: PrimaryButton(label: context.tr('ذخیره', 'Save'), icon: Icons.check_rounded, onTap: () => Navigator.of(context).pop()),
      ),
    ]);
  }
}

/// Step 5: what the assistant and /ai should know when customers ask.
class SetupFactsScreen extends StatelessWidget {
  const SetupFactsScreen({super.key});


  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    return SettingsPage(title: context.tr('ارسال و آشنا کردن دستیار', 'Shipping and the assistant'), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
        child: AutoText(
          context.tr('مشتری‌ها اینا رو زیاد می‌پرسن. دستیار و «/ai» جواب‌ها رو از همین‌جا می‌نویسن؛ هر کدوم رو خالی بذاری، حدس نمی‌زنن.',
              'Customers ask these a lot. The assistant and «/ai» answer from here; anything left empty is never guessed.'),
          style: TextStyle(fontSize: 13.5, color: C.sub, height: 1.6),
        ),
      ),
      SGroup(header: context.tr('درباره‌ی کسب‌وکار', 'About the business'), children: [
        STile(
          icon: Icons.storefront_outlined,
          color: const Color(0xFFFF9500),
          title: context.tr('درباره‌ی کسب‌وکار من', 'About my business'),
          subtitle: s.bizAbout.trim().isEmpty ? context.tr('چی می‌فروشی، به کی، با چه لحنی…', 'What you sell, to whom, in what tone…') : s.bizAbout.trim().replaceAll('\n', ' '),
          onTap: () => pushPage(context, const BizAboutScreen()),
        ),
      ]),
      SGroup(
        header: context.tr('ارسال', 'Shipping'),
        footer: context.tr('همین روش‌ها توی فرم سفارش، فاکتور، چاپ، پیام «ارسال شد» و جواب‌های دستیار استفاده می‌شن.', 'The same couriers are used in the order form, invoices, printing, the “shipped” message and the assistant’s answers.'),
        children: [
          STile(
            icon: Icons.local_shipping_rounded,
            color: const Color(0xFF30B0C7),
            title: context.tr('روش‌ها، قیمت و زمان ارسال', 'Couriers, price and time'),
            subtitle: s.shipMethods.isEmpty ? context.tr('هنوز تعیین نشده', 'Not set yet') : s.shipSummaryFa(),
            onTap: () => pushPage(context, const ShippingScreen()),
          ),
        ],
      ),
      SGroup(header: context.tr('مرجوعی و تعویض', 'Returns and exchanges'), children: [
        SField(label: context.tr('مثلاً تا ۷ روز تعویض سایز، هزینه‌ی ارسال با مشتری', 'e.g. size exchange within 7 days'), initial: s.returns, lines: 2, onChanged: (v) => store.updateSettings((x) => x.returns = v)),
      ]),
      SGroup(header: context.tr('سایزبندی', 'Sizing'), children: [
        SField(label: context.tr('مثلاً سایز ۳۸ مناسب قد ۱۶۰ و وزن ۵۵', 'e.g. size 38 fits 160 cm / 55 kg'), initial: s.sizing, lines: 2, onChanged: (v) => store.updateSettings((x) => x.sizing = v)),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 20),
        child: PrimaryButton(label: context.tr('ذخیره', 'Save'), icon: Icons.check_rounded, onTap: () => Navigator.of(context).pop()),
      ),
    ]);
  }
}


/// Settings → Shipping (and setup step 5): the couriers the shop uses, each with its price, time
/// and tracking link; free shipping above an amount. One list for the order form, invoices,
/// printing, the «shipped» message and the assistant.
class ShippingScreen extends StatelessWidget {
  const ShippingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final s = store.settings;
    return SettingsPage(title: context.tr('روش ارسال', 'Shipping'), children: [
      for (final e in AppState.carriers.entries) _carrier(context, e.key, fa ? e.value.$1 : e.value.$2),
      SGroup(
        header: context.tr('ارسال رایگان', 'Free shipping'),
        footer: context.tr('برای سفارش‌های بالای این مبلغ، هزینه‌ی ارسال خودکار صفر می‌شه. خالی = هیچ‌وقت.', 'Orders above this amount ship free automatically. Empty = never.'),
        children: [
          SField(
            label: context.tr('برای خرید بالای (تومان)', 'For orders above (Toman)'),
            initial: s.freeShipOver > 0 ? '${s.freeShipOver}' : '',
            ltr: true,
            keyboard: TextInputType.number,
            formatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (v) => store.updateSettings((x) => x.freeShipOver = int.tryParse(v) ?? 0),
          ),
        ],
      ),
    ]);
  }

  Widget _carrier(BuildContext context, String id, String name) {
    final store = context.store;
    final s = store.settings;
    final m = store.shipOpt(id);
    final on = m != null;
    void edit(void Function(ShipOpt o) f) => store.updateSettings((x) {
          final i = x.shipMethods.indexWhere((e) => e.id == id);
          if (i >= 0) f(x.shipMethods[i]);
        });
    return SGroup(children: [
      SSwitch(
        icon: Icons.local_shipping_rounded,
        color: on ? const Color(0xFF30B0C7) : const Color(0xFF8E8E93),
        title: name,
        value: on,
        onChanged: (v) => store.updateSettings((x) {
          if (v) {
            x.shipMethods = [...x.shipMethods, ShipOpt(id: id)];
            if (x.shipMethods.length == 1) x.carrier = id;
          } else {
            x.shipMethods = x.shipMethods.where((e) => e.id != id).toList();
            if (x.carrier == id && x.shipMethods.isNotEmpty) x.carrier = x.shipMethods.first.id;
          }
        }),
      ),
      if (on) ...[
        SField(
          key: ValueKey('price-$id'),
          label: context.tr('هزینه (تومان، ۰ = رایگان)', 'Price (Toman, 0 = free)'),
          initial: m.price > 0 ? '${m.price}' : '',
          ltr: true,
          keyboard: TextInputType.number,
          formatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (v) => edit((o) => o.price = int.tryParse(v) ?? 0),
        ),
        SField(
          key: ValueKey('time-$id'),
          label: context.tr('چقدر طول می‌کشه (مثلاً ۲ تا ۴ روز کاری)', 'How long (e.g. 2–4 working days)'),
          initial: m.time,
          onChanged: (v) => edit((o) => o.time = v),
        ),
        if (id != 'peyk')
          SField(
            key: ValueKey('link-$id'),
            label: context.tr('لینک پیگیری ({code} = کد رهگیری)', 'Tracking link ({code} = tracking code)'),
            initial: s.trackLinks[id] ?? '',
            ltr: true,
            onChanged: (v) => store.updateSettings((x) => x.trackLinks = {...x.trackLinks, id: v.trim()}),
          ),
      ],
    ]);
  }
}

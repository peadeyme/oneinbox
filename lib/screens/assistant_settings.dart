import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/privacy.dart';
import '../ai/sales_agent.dart';
import '../app_state.dart';
import '../assistant/companion.dart';
import '../assistant/help_screen.dart';
import '../assistant/prefs.dart';
import '../data.dart';
import '../media/voice_model.dart';
import '../media/voice_print.dart';
import '../settings_kit.dart';
import '../server.dart' show ApiError;
import '../theme.dart';
import '../widgets.dart';
import '../assistant/practice.dart';
import 'chat_screen.dart';
import 'receipt_review_screen.dart';
import 'sales_center.dart';
import 'setup_screen.dart' show BizAboutScreen;
import 'subscription_screen.dart';
import 'templates_screen.dart';
import 'tg_bot_tile.dart';
import 'voice_enroll_screen.dart' show VoicePrintTile;

// 0.85 (23-12, previews ۵۳ and ۵۶): «دستیار و فروشنده» — two cards (the voice assistant for the
// shop, the seller for customers), then what both share.

const _green = Color(0xFF1E8E5A);
const _orange = Color(0xFFB85C00);
const _indigo = Color(0xFF5A4BDB);
const _blue = Color(0xFF2271C3);

/// Everything the seller's server side needs to hear after a change.
void _sellerChanged(AppState store, void Function(BusinessSettings) f) {
  store.updateSettings(f);
  unawaited(SalesAgent.syncPack(store, force: true).then((_) => SalesAgent.live(store)));
}

/// How far it goes by itself: 'off' (only suggests) · 'answer' · 'sell'.
String sellerLevel(BusinessSettings s) => s.salesAgent ? 'sell' : (s.autoMode == 'off' ? 'off' : 'answer');

/// Selling to the end while Inzo is closed keeps the open sale on Inzo's server: said plainly, asked once.
Future<bool> askSalesKeep(BuildContext context) async {
  final store = context.store;
  if (store.settings.salesKeep) return true;
  final yes = await showCupertinoDialog<bool>(
    context: context,
    builder: (c) => CupertinoAlertDialog(
      title: AutoText(context.tr('وقتی اینزو بسته‌ست هم کامل بفروشه؟', 'Sell to the end while Inzo is closed?')),
      content: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: AutoText(
          context.tr('برای این کار شماره کارتت، و شماره و آدرس مشتری تا آخر همون سفارش رمزشده روی سرور اینزو می‌مونه (حداکثر ۳۰ روز) و برای هوش مصنوعی فرستاده نمی‌شه.\nاگه نه، وقتی اینزو بسته‌ست فقط جواب می‌ده و سفارش رو برات یادداشت می‌کنه.',
              'For this, your card number and the customer’s phone and address stay encrypted on Inzo’s server until that order is over (30 days at most); they’re never sent to the AI.\nIf not, while Inzo is closed it only answers and notes the order for you.'),
          style: const TextStyle(height: 1.6),
        ),
      ),
      actions: [
        CupertinoDialogAction(child: AutoText(context.tr('نه', 'No')), onPressed: () => Navigator.of(c).pop(false)),
        CupertinoDialogAction(isDefaultAction: true, child: AutoText(context.tr('آره، قبول دارم', 'Yes, I agree')), onPressed: () => Navigator.of(c).pop(true)),
      ],
    ),
  );
  if (yes == true) _sellerChanged(store, (x) => x.salesKeep = true);
  return yes == true;
}

/// L4 / L5 (24-12): pictures and voices go to the AI: its own yes, said plainly (the general one is
/// about words).
Future<void> askSalesSee(BuildContext context) async {
  final store = context.store;
  if (!await AiPrivacy.ensure(fa: store.isFa) || !context.mounted) return;
  final yes = await showCupertinoDialog<bool>(
    context: context,
    builder: (c) => CupertinoAlertDialog(
      title: AutoText(context.tr('عکس و ویس مشتری رو هم بفهمه؟', 'Understand customers’ photos and voices too?')),
      content: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: AutoText(
          context.tr(
              'عکسی که مشتری می‌فرسته (کوچیک‌شده) و ویسش برای همون سرویس هوش مصنوعی فرستاده می‌شه که جواب‌ها رو می‌نویسه، تا بفهمه کدوم محصول رو می‌خواد. اینزو نگهشون نمی‌داره. درباره‌ی خود آدم توی عکس هیچ‌وقت چیزی نمی‌پرسه. عکس رسید برای این کار فرستاده می‌شه ولی مبلغش ازش خونده نمی‌شه.\nهزینه‌ی هوش مصنوعیش از یه جواب متنی بیشتره.',
              'The photo a customer sends (made small) and their voice go to the same AI service that writes the answers, to tell which product they want. Inzo doesn’t keep them, and never asks about the person in a photo.\nIt uses more AI than a text answer.'),
          style: const TextStyle(height: 1.6),
        ),
      ),
      actions: [
        CupertinoDialogAction(child: AutoText(context.tr('نه', 'No')), onPressed: () => Navigator.of(c).pop(false)),
        CupertinoDialogAction(isDefaultAction: true, child: AutoText(context.tr('آره، قبول دارم', 'Yes, I agree')), onPressed: () => Navigator.of(c).pop(true)),
      ],
    ),
  );
  if (yes == true) _sellerChanged(store, (x) => x.salesSee = true);
}

Future<void> setSellerLevel(BuildContext context, String v) async {
  final store = context.store;
  // on = customers' words go to AI: asked first (App Store 5.1.2(i))
  if (v != 'off' && !await AiPrivacy.ensure(fa: store.isFa)) return;
  _sellerChanged(store, (x) {
    x.salesAgent = v == 'sell';
    if (v == 'off') x.autoMode = 'off';
    if (v == 'answer' && x.autoMode == 'off') x.autoMode = 'sure';
  });
  if (v == 'sell' && store.settings.salesAlways && context.mounted) await askSalesKeep(context);
}

class AssistantHubPage extends StatefulWidget {
  const AssistantHubPage({super.key, this.hours});

  /// The business-hours page (it lives in the settings file).
  final Widget Function()? hours;

  @override
  State<AssistantHubPage> createState() => _AssistantHubPageState();
}

class _AssistantHubPageState extends State<AssistantHubPage> {
  @override
  void initState() {
    super.initState();
    Future.wait([AsstPrefs.load(), Companion.loadPtt()]).then((_) {
      if (mounted) setState(() {});
    });
  }

  Widget _card({required IconData icon, required String title, required String sub, required String line, required VoidCallback onTap, Widget? trailing}) => Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.all(14),
        decoration: squircle(color: C.card, radius: 22),
        child: Column(children: [
          Row(children: [
            Container(width: 46, height: 46, decoration: squircle(color: C.accentSoft, radius: 15), child: Icon(icon, size: 25, color: C.accent)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.ink)),
                AutoText(sub, style: TextStyle(fontSize: 14, height: 1.5, color: C.sub)),
              ]),
            ),
            if (trailing != null) trailing,
          ]),
          const SizedBox(height: 12),
          Tap(
            scale: 0.985,
            onTap: onTap,
            label: title,
            child: Container(
              constraints: const BoxConstraints(minHeight: 46),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                Expanded(child: AutoText(line, style: TextStyle(fontSize: 14, height: 1.5, fontWeight: FontWeight.w600, color: C.ink))),
                Icon(Icons.chevron_right_rounded, size: 21, color: C.sub),
              ]),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    final fa = store.isFa;
    final sub = store.subscription;
    final v = VoicePrint.I;
    final used = sub.aiPerMonth == 0 ? 0 : (sub.aiUsed * 100 / sub.aiPerMonth).round().clamp(0, 100).toInt();
    final open = SalesAgent.openSales(store).length;
    final wait = SalesAgent.toConfirm(store).length;
    final level = sellerLevel(s);
    return SettingsPage(title: context.tr('دستیار و فروشنده', 'Assistant and seller'), children: [
      _card(
        icon: Icons.auto_awesome_rounded,
        title: context.tr('دستیار صوتی', 'Voice assistant'),
        sub: context.tr('برای خودت؛ با صدات برنامه رو می‌گردونه', 'For you; runs Inzo by voice'),
        line: '${v.enrolled ? (v.on ? context.tr('فقط به صدای خودت', 'Only your voice') : context.tr('به همه‌ی صداها', 'Every voice')) : context.tr('صدات هنوز ثبت نشده', 'Your voice isn’t taught yet')} · ${Companion.ptt ? context.tr('وقتی نگهش داری گوش می‌ده', 'listens while held') : context.tr('همیشه گوش می‌ده', 'always listens')}',
        onTap: () async {
          await Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const VoiceAssistantPage()));
          if (mounted) setState(() {});
        },
      ),
      _card(
        icon: Icons.storefront_rounded,
        title: context.tr('فروشنده‌ی هوشمند', 'Smart seller'),
        sub: context.tr('برای مشتری‌ها؛ حرف می‌زنه و می‌فروشه', 'For customers; talks and sells'),
        line: switch (level) {
          'off' => context.tr('خاموشه؛ خودت جواب می‌دی', 'Off; you answer'),
          'answer' => context.tr('سؤال‌ها رو جواب می‌ده؛ فروش با خودت', 'Answers questions; you sell'),
          _ => open + wait == 0
              ? context.tr('روشنه؛ الان فروش بازی نیست', 'On; no open sales now')
              : context.tr('${num2(open, true)} فروش باز · ${num2(wait, true)} رسید منتظر تو', '$open open sales · $wait receipts for you'),
        },
        onTap: () => pushPage(context, const SalesCenterPage()),
        trailing: Tap(
          onTap: () => setSellerLevel(context, level == 'off' ? 'sell' : 'off'),
          label: context.tr('فروشنده‌ی هوشمند', 'Smart seller'),
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: OiSwitch(value: level != 'off')),
        ),
      ),
      SGroup(
        header: context.tr('برای هر دو', 'For both'),
        children: [
          STile(
            icon: Icons.info_outline_rounded,
            color: _blue,
            title: context.tr('درباره‌ی کسب‌وکار من', 'About my business'),
            subtitle: s.bizAbout.trim().isEmpty ? context.tr('هر چی کامل‌تر، جواب‌ها دقیق‌تر', 'The fuller, the sharper the answers') : s.bizAbout.trim().replaceAll('\n', ' '),
            onTap: () => pushPage(context, const BizAboutScreen()),
          ),
          if (widget.hours != null)
            STile(icon: Icons.schedule_rounded, color: _green, title: context.tr('ساعت کاری', 'Business hours'), value: s.hoursOn ? '${hhmm(s.fromMin, fa)}–${hhmm(s.toMin, fa)}' : context.tr('خاموش', 'Off'), onTap: () => pushPage(context, widget.hours!())),
          STile(icon: Icons.edit_note_rounded, color: _orange, title: context.tr('قالب پیام‌ها', 'Message templates'), onTap: () => pushPage(context, TemplatesScreen())),
          STile(icon: Icons.bolt_rounded, color: _indigo, title: context.tr('مصرف این ماه', 'This month'), value: '${num2(used, fa)}٪', onTap: () => pushPage(context, SubscriptionScreen())),
        ],
      ),
      SGroup(
        header: context.tr('پیام خوش‌آمد', 'Welcome message'),
        footer: context.tr('برای مشتری‌ای که اولین بار پیام می‌ده فرستاده می‌شه.', 'Sent to customers who message you for the first time.'),
        children: [
          SSwitch(icon: Icons.waving_hand_rounded, color: _orange, title: context.tr('ارسال پیام خوش‌آمد', 'Send a welcome message'), value: s.welcomeOn, onChanged: (x) => store.updateSettings((b) => b.welcomeOn = x)),
          if (s.welcomeOn) SField(label: context.tr('متن پیام', 'Message'), initial: s.welcomeMsg, lines: 2, onChanged: (x) => store.updateSettings((b) => b.welcomeMsg = x)),
        ],
      ),
    ]);
  }
}

/// One choice out of a few: a title, a line under it, a ✓.
Widget _pick(String title, String? sub, bool on, VoidCallback onTap, {IconData icon = Icons.radio_button_unchecked_rounded}) => STile(
      leading: Icon(on ? Icons.radio_button_checked_rounded : icon, size: 25, color: on ? C.accent : C.sub3),
      icon: icon,
      color: C.accent,
      title: title,
      subtitle: sub,
      trailing: const SizedBox.shrink(),
      onTap: onTap,
    );

class SellerSettingsPage extends StatelessWidget {
  const SellerSettingsPage({super.key});

  Future<void> _one(BuildContext context, List<int> opts, int now, String Function(int) label, void Function(int) pick) async {
    final v = await showCupertinoModalPopup<int>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        actions: [for (final o in opts) CupertinoActionSheetAction(isDefaultAction: o == now, onPressed: () => Navigator.of(ctx).pop(o), child: AutoText(label(o)))],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(ctx).pop(), child: AutoText(context.tr('انصراف', 'Cancel'))),
      ),
    );
    if (v != null) pick(v);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    final fa = store.isFa;
    final level = sellerLevel(s);
    final sell = level == 'sell';
    String hours(int v) => context.tr('${num2(v, true)} ساعت', '$v h');
    String pct(int v) => v == 0 ? context.tr('تخفیف نده', 'None') : '${num2(v, fa)}٪';
    void set(void Function(BusinessSettings) f) => _sellerChanged(store, f);
    void news(String k, bool on) => set((x) => x.salesNews = [...x.salesNews.where((e) => e != k), if (on) k]);
    final dep = s.salesDeposit;
    return SettingsPage(title: context.tr('فروشنده‌ی هوشمند', 'Smart seller'), children: [
      if (sell && s.cardNumber.trim().isEmpty)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
          decoration: squircle(color: C.amberBg, radius: 18),
          child: AutoText(context.tr('یه چیز مونده: شماره کارت رو ننوشتی. بدون اون فروش وسط راه می‌مونه.', 'One thing left: your card number. Without it a sale stops half way.'), style: TextStyle(fontSize: 14, height: 1.6, fontWeight: FontWeight.w600, color: C.amberText)),
        ),
      SGroup(
        header: context.tr('چقدر خودش جلو بره', 'How far it goes by itself'),
        footer: context.tr('فقط با اطلاعات فروشگاه و محصول‌های خودت حرف می‌زنه. شکایت، مرجوعی یا هر جا مطمئن نباشه، چت رو به تو می‌سپاره.', 'It only uses your shop’s facts and products. Complaints, returns or anything it isn’t sure of go to you.'),
        children: [
          _pick(context.tr('فقط پیشنهاد بده', 'Only suggest'), context.tr('جواب رو آماده می‌کنه، خودت می‌فرستی', 'Prepares the answer; you send it'), level == 'off', () => setSellerLevel(context, 'off')),
          _pick(context.tr('جواب بده', 'Answer'), context.tr('سؤال‌ها رو جواب می‌ده، سفارش رو می‌سپره به تو', 'Answers questions, leaves orders to you'), level == 'answer', () => setSellerLevel(context, 'answer')),
          _pick(context.tr('کامل بفروشه', 'Sell'), context.tr('از سلام تا گرفتن رسید؛ تأیید پول با خودته', 'From hello to the receipt; you confirm the money'), sell, () => setSellerLevel(context, 'sell')),
        ],
      ),
      if (level == 'answer')
        SGroup(header: context.tr('وقتی مطمئن نیست', 'When it isn’t sure'), children: [
          _pick(context.tr('چیزی نفرسته', 'Send nothing'), context.tr('فقط گفتگو رو به تو می‌سپاره', 'Just hands you the chat'), s.autoMode == 'sure', () => store.updateSettings((x) => x.autoMode = 'sure')),
          _pick(context.tr('بگه بررسی می‌کنه', 'Say it will check'), context.tr('و گفتگو رو به تو می‌سپاره', 'and hands you the chat'), s.autoMode == 'always', () => store.updateSettings((x) => x.autoMode = 'always')),
        ]),
      if (sell) ...[
        SGroup(
          header: context.tr('چطور حرف بزنه', 'How it talks'),
          footer: s.salesStyle.isEmpty ? null : context.tr('لحن فروشگاهت: ${s.salesStyle}', 'Your shop’s way: ${s.salesStyle}'),
          children: [
            _pick(context.tr('صمیمی', 'Warm'), null, s.salesTone != 'formal', () => set((x) => x.salesTone = 'warm')),
            _pick(context.tr('رسمی', 'Formal'), null, s.salesTone == 'formal', () => set((x) => x.salesTone = 'formal')),
            const StyleTile(),
          ],
        ),
        SGroup(
          header: context.tr('چی رو بفهمه', 'What it understands'),
          children: [
            SSwitch(
              icon: Icons.image_search_rounded,
              color: _blue,
              title: context.tr('عکس و ویس مشتری', 'Customers’ photos and voices'),
              subtitle: context.tr('عکس محصول رو با محصول‌هات تطبیق می‌ده، ویس رو به متن', 'Matches a product photo to your products, turns voice to text'),
              value: s.salesSee,
              onChanged: (v) => v ? askSalesSee(context) : set((x) => x.salesSee = false),
            ),
            SSwitch(
              icon: Icons.add_shopping_cart_rounded,
              color: _green,
              title: context.tr('یه چیز هم‌خونی پیشنهاد بده', 'Offer something that goes with it'),
              subtitle: context.tr('فقط یه بار، بعد از اینکه انتخابش رو کرد', 'Once, after they’ve chosen'),
              value: s.salesPair,
              onChanged: (v) => set((x) => x.salesPair = v),
            ),
          ],
        ),
        SGroup(children: [
          STile(icon: Icons.school_rounded, color: _indigo, title: context.tr('چیزهایی که یاد گرفته', 'What it has learnt'), value: num2(s.sellerAnswers.length, fa), onTap: () => pushPage(context, const SellerAnswersPage())),
          STile(icon: Icons.timeline_rounded, color: _indigo, title: context.tr('فروش‌های باز', 'Open sales'), value: num2(SalesAgent.openSales(store).length, fa), onTap: () => pushPage(context, const OpenSalesPage())),
          STile(icon: Icons.receipt_long_rounded, color: _green, title: context.tr('رسیدهای منتظر تأیید', 'Receipts to confirm'), value: num2(SalesAgent.toConfirm(store).length, fa), onTap: () => pushPage(context, const ReceiptReviewScreen())),
          STile(icon: Icons.forum_rounded, color: _blue, title: context.tr('امتحانش کن', 'Try it'), subtitle: context.tr('خودت جای مشتری حرف بزن؛ چیزی ثبت نمی‌شه', 'Talk as a customer; nothing is placed'), onTap: () => pushPage(context, const SellerTryPage())),
        ]),
        SGroup(header: context.tr('پرداخت', 'Payment'), children: [
          SField(
            label: context.tr('شماره کارت', 'Card number'),
            initial: s.cardNumber,
            ltr: true,
            keyboard: TextInputType.number,
            formatters: [FilteringTextInputFormatter.allow(RegExp('[0-9۰-۹ ]')), LengthLimitingTextInputFormatter(19)],
            onChanged: (v) => store.updateSettings((x) => x.cardNumber = v),
          ),
          SField(label: context.tr('به نام', 'Card holder'), initial: s.cardHolder, onChanged: (v) => store.updateSettings((x) => x.cardHolder = v)),
          STile(
            icon: Icons.percent_rounded,
            color: _orange,
            title: context.tr('حداکثر تخفیف', 'Max discount'),
            subtitle: context.tr('فقط وقتی مشتری چونه بزنه', 'Only when the customer haggles'),
            value: pct(s.salesMaxOff),
            onTap: () => _one(context, const [0, 5, 10, 15], s.salesMaxOff, pct, (v) => set((x) => x.salesMaxOff = v)),
          ),
          STile(
            icon: Icons.timer_outlined,
            color: _indigo,
            title: context.tr('نگه داشتن سفارش بدون پرداخت', 'Hold an unpaid order'),
            value: hours(s.salesHoldHours),
            onTap: () => _one(context, const [24, 48, 72], s.salesHoldHours, hours, (v) => set((x) => x.salesHoldHours = v)),
          ),
        ]),
        SGroup(
          header: context.tr('محصول‌های تحویل حضوری', 'Products handed over in person'),
          footer: s.salesInPerson == 'deposit'
              ? context.tr('مثال: محصول ۱ میلیونی، ${num2(dep * 10, true)} هزار تومن الان و بقیه موقع تحویل. «تحویل حضوری» رو توی صفحه‌ی خود محصول روشن کن.', 'Example: 1,000,000 → ${dep * 10},000 now, the rest on delivery. Turn on “In person” on the product’s page.')
              : context.tr('مشتری موقع گرفتن محصول پول می‌ده. «تحویل حضوری» رو توی صفحه‌ی خود محصول روشن کن.', 'Paid when it’s handed over. Turn on “In person” on the product’s page.'),
          children: [
            _pick(context.tr('بیعانه بگیره', 'Take a deposit'), null, s.salesInPerson == 'deposit', () => set((x) => x.salesInPerson = 'deposit')),
            if (s.salesInPerson == 'deposit')
              STile(
                icon: Icons.pie_chart_outline_rounded,
                color: _green,
                title: context.tr('چقدر بیعانه؟', 'How much?'),
                value: '${num2(dep, fa)}٪',
                onTap: () => _one(context, const [10, 20, 30, 40, 50, 70], dep, (v) => '${num2(v, fa)}٪', (v) => set((x) => x.salesDeposit = v)),
              ),
            _pick(context.tr('موقع تحویل پول بگیره', 'Paid on delivery'), null, s.salesInPerson == 'cod', () => set((x) => x.salesInPerson = 'cod')),
          ],
        ),
        SGroup(
          header: context.tr('وقتی خودت جواب دادی، کی برگرده؟', 'When you answer yourself, when is it back?'),
          footer: context.tr('هیچ چتی برای همیشه ول نمی‌شه، مگه خودت بخوای. تأیید پرداخت و کد رهگیری «جواب دادن» حساب نمی‌شه.', 'No chat is left for good unless you want it. Confirming a payment or a tracking code doesn’t count as answering.'),
          children: [
            for (final (v, f, e) in [
              (30, '۳۰ دقیقه بعد از آخرین پیامت', '30 minutes after your last message'),
              (120, '۲ ساعت بعد از آخرین پیامت', '2 hours after your last message'),
              (0, 'فقط وقتی خودم بگم', 'Only when I say so'),
            ])
              _pick(context.tr(f, e), null, s.salesBack == v, () => set((x) => x.salesBack = v)),
          ],
        ),
        SGroup(
          header: context.tr('خبرها تو تلگرام', 'News in Telegram'),
          footer: context.tr('از طریق ربات تلگرام اینزو؛ وقتی اینزو بسته‌ست هم می‌رسه. فقط اسم مشتری، شماره‌ی سفارش و مبلغ؛ بدون شماره، آدرس و عکس رسید.', 'Through Inzo’s Telegram bot, also while Inzo is closed. Only the customer’s name, the order number and the amount — never a phone, an address or the receipt.'),
          children: [
            SSwitch(icon: Icons.send_rounded, color: const Color(0xFF2AABEE), title: context.tr('با ربات تلگرام اینزو خبرم کن', 'Tell me through Inzo’s bot'), value: s.salesBot, onChanged: (v) => set((x) => x.salesBot = v)),
            if (s.salesBot) ...[
              const TgBotTile(),
              for (final (k, f, e) in [
                ('placed', 'سفارش ثبت شد', 'An order was placed'),
                ('receipt', 'رسید اومد', 'A receipt came in'),
                ('handoff', 'چت رو به من سپرد', 'It handed me a chat'),
                ('gaveup', 'مشتری منصرف شد (با دلیل)', 'A customer gave up (and why)'),
                ('done', 'فروش کامل شد', 'A sale was completed'),
              ])
                SSwitch(icon: Icons.notifications_none_rounded, color: _indigo, title: context.tr(f, e), value: s.salesNews.contains(k), onChanged: (v) => news(k, v)),
              if (store.hasTeam)
                SSwitch(
                  icon: Icons.groups_rounded,
                  color: _green,
                  title: context.tr('به عضوهایی که رسید تأیید می‌کنن هم بگو', 'Tell members who confirm receipts, too'),
                  subtitle: context.tr('سفارش، رسید و فروش کامل؛ تو تلگرام خودشون، بعد از وصل کردن ربات', 'Orders, receipts and finished sales; in their own Telegram, once they link the bot'),
                  value: s.salesTeamNews,
                  onChanged: (v) => set((x) => x.salesTeamNews = v),
                ),
            ],
          ],
        ),
        SGroup(
          header: context.tr('کجا جواب بده', 'Where it answers'),
          footer: context.tr('تلگرام حساب شخصیه: برای اینکه محدودش نکنه، هر چت یک جواب در ${num2(AppState.tgAutoGapMinutes, true)} دقیقه و حداکثر ${num2(AppState.tgAutoPerHour, true)} تا در ساعت. بقیه تو نوبت می‌مونن و هیچی گم نمی‌شه.\nبله و روبیکا: فعلاً جواب نمی‌ده.', 'Telegram is a personal account: to keep it safe, one answer per chat every ${AppState.tgAutoGapMinutes} minutes and at most ${AppState.tgAutoPerHour} an hour; the rest wait their turn.\nBale and Rubika: not yet.'),
          children: [
            SSwitch(
              icon: Icons.cloud_done_rounded,
              color: _green,
              title: context.tr('اینستاگرام، وقتی اینزو بسته‌ست هم', 'Instagram, also when Inzo is closed'),
              subtitle: context.tr('محصول‌ها، قیمت‌ها و موجودی برای این کار روی سرور اینزو می‌مونه', 'Products, prices and stock are kept on Inzo’s server for this'),
              value: s.salesAlways,
              onChanged: (v) => set((x) => x.salesAlways = v),
            ),
            if (s.salesAlways)
              SSwitch(
                icon: Icons.lock_rounded,
                color: _indigo,
                title: context.tr('اون موقع هم تا آخر بفروشه', 'Sell to the end then, too'),
                subtitle: context.tr('آدرس بگیره، شماره کارت بده و رسید رو برات نگه داره؛ مشخصات سفارش رمزشده می‌مونه و بعدش پاک می‌شه', 'Takes the address, gives your card number and keeps the receipt for you; the order’s details stay encrypted and are erased after'),
                value: s.salesKeep,
                onChanged: (v) {
                  if (v) {
                    askSalesKeep(context);
                  } else {
                    set((x) => x.salesKeep = false);
                  }
                },
              ),
            SSwitch(icon: Icons.send_rounded, color: const Color(0xFF2AABEE), title: context.tr('تلگرام، وقتی اینزو بازه', 'Telegram, while Inzo is open'), value: s.tgAutomate, onChanged: (v) => store.updateSettings((x) => x.tgAutomate = v)),
          ],
        ),
        SGroup(header: context.tr('بیشتر', 'More'), children: [
          STile(
            icon: Icons.filter_alt_rounded,
            color: _indigo,
            title: context.tr('کی جواب بده', 'When to answer'),
            value: _mode(context, s.salesMode),
            onTap: () {
              const modes = ['buy', 'dm', 'all'];
              _one(context, const [0, 1, 2], modes.indexOf(s.salesMode).clamp(0, 2).toInt(), (v) => _mode(context, modes[v]), (v) => set((x) => x.salesMode = modes[v]));
            },
          ),
          SSwitch(
            icon: Icons.notifications_active_outlined,
            color: _orange,
            title: context.tr('یه یادآوری مؤدبانه', 'One polite reminder'),
            subtitle: context.tr('مشتری وسط خرید ساکت شد: یه بار، ۳ ساعت بعد، بین ۱۰ تا ۲۱ (اینستاگرام)', 'A customer went quiet in the middle: once, 3 hours later, between 10 and 21 (Instagram)'),
            value: s.salesNudge,
            onChanged: (v) => set((x) => x.salesNudge = v),
          ),
          SSwitch(
            icon: Icons.smart_toy_outlined,
            color: _indigo,
            title: context.tr('بگو که جواب خودکاره', 'Say replies are automatic'),
            subtitle: context.tr('خاموش هم باشه، اگه مشتری بپرسه رباته یا نه، راستش رو می‌گه', 'Even when off, it tells the truth if a customer asks'),
            value: s.salesTell,
            onChanged: (v) => set((x) => x.salesTell = v),
          ),
        ]),
      ],
    ]);
  }

  static String _mode(BuildContext context, String m) => switch (m) {
        'dm' => context.tr('فقط بعد از دایرکت هوشمند', 'Only after smart DM'),
        'all' => context.tr('همه‌ی دایرکت‌ها', 'Every DM'),
        _ => context.tr('فقط سؤال‌های خرید', 'Buying questions only'),
      };
}

/// L7 (24-12): «از جواب‌های خودم یاد بگیر»: two lines on how you talk, made once from your own answers;
/// you see them, change them, or take them away.
class StyleTile extends StatefulWidget {
  const StyleTile({super.key});

  @override
  State<StyleTile> createState() => _StyleTileState();
}

class _StyleTileState extends State<StyleTile> {
  bool _busy = false;

  Future<void> _learn() async {
    final store = context.store;
    if (_busy) return;
    if (store.settings.salesStyle.isNotEmpty) {
      final v = await SellerAnswersPage.ask(context, context.tr('لحن فروشگاهت', 'Your shop’s way'), text: store.settings.salesStyle, hint: context.tr('خالی = همون لحن معمولی', 'Empty = the usual tone'));
      if (v != null) _sellerChanged(store, (x) => x.salesStyle = v);
      return;
    }
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (c) => CupertinoAlertDialog(
        title: AutoText(context.tr('از جواب‌های خودت یاد بگیره؟', 'Learn from your own answers?')),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: AutoText(
            context.tr('۵۰ جواب آخری که خودت به مشتری‌ها دادی (بدون شماره، آدرس و لینک) یه بار برای هوش مصنوعی فرستاده می‌شه تا دو خط درباره‌ی لحنت بنویسه. حرف مشتری‌ها فرستاده نمی‌شه.',
                'Your last 50 answers to customers (without numbers, addresses and links) go to the AI once, to write two lines about how you talk. Customers’ words aren’t sent.'),
            style: const TextStyle(height: 1.6),
          ),
        ),
        actions: [
          CupertinoDialogAction(child: AutoText(context.tr('نه', 'No')), onPressed: () => Navigator.of(c).pop(false)),
          CupertinoDialogAction(isDefaultAction: true, child: AutoText(context.tr('آره', 'Yes')), onPressed: () => Navigator.of(c).pop(true)),
        ],
      ),
    );
    if (ok != true || !mounted || !await AiPrivacy.ensure(fa: store.isFa) || !mounted) return;
    setState(() => _busy = true);
    try {
      final t = await SalesAgent.learnStyle(store);
      if (t != null) _sellerChanged(store, (x) => x.salesStyle = t);
      if (mounted) toast(context, t == null ? context.tr('هنوز جواب کافی از خودت اینجا نیست', 'Not enough of your own answers here yet') : context.tr('یاد گرفت؛ پایین همین‌جا ببینش', 'Learnt — see it below'));
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, context.tr('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final has = context.store.settings.salesStyle.isNotEmpty;
    return STile(
      icon: Icons.record_voice_over_rounded,
      color: _orange,
      title: has ? context.tr('عوض کردن لحن', 'Change the tone') : context.tr('از جواب‌های خودم یاد بگیر', 'Learn from my own answers'),
      trailing: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : null,
      onTap: _learn,
    );
  }
}

/// S18: what the seller is doing right now.
class OpenSalesPage extends StatelessWidget {
  const OpenSalesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final l = SalesAgent.openSales(store);
    return SettingsPage(title: context.tr('فروش‌های باز', 'Open sales'), children: [
      if (l.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 40),
          child: Center(child: AutoText(context.tr('الان فروش بازی نیست', 'No open sales right now'), style: TextStyle(fontSize: 15, color: C.sub))),
        )
      else
        SGroup(children: [
          for (final (c, st) in l)
            STile(
              leading: SizedBox(width: 40, height: 40, child: Stack(alignment: Alignment.center, children: [
                CircularProgressIndicator(value: st == SaleStage.placed ? 1 : (st.index + 1) / 4, strokeWidth: 3, color: C.accent, backgroundColor: C.line),
                AutoText(num2(st == SaleStage.placed ? 4 : st.index + 1, fa), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink)),
              ])),
              icon: Icons.person_rounded,
              color: _indigo,
              title: store.customer(c.customerId).show(fa),
              subtitle: '${switch (st) {
                SaleStage.address => context.tr('منتظر شماره و آدرس', 'Waiting for the phone and address'),
                SaleStage.confirm => context.tr('منتظر «تأیید» مشتری', 'Waiting for the customer’s yes'),
                SaleStage.pay => context.tr('منتظر واریز و رسید', 'Waiting for the payment and receipt'),
                SaleStage.receipt => context.tr('رسید منتظر تأیید توئه', 'The receipt waits for you'),
                SaleStage.placed => context.tr('ثبت شد؛ پول موقع تحویل', 'Placed; paid on delivery'),
              }}${store.sellerPaused(c) ? context.tr(' · خودت جواب می‌دی', ' · you’re answering') : ''}',
              onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => ChatScreen(conversationId: c.id))),
            ),
        ]),
    ]);
  }
}

/// «امتحانش کن»: you play the customer; the real model, the real products, but no order, no
/// message to anyone.
class SellerTryPage extends StatefulWidget {
  const SellerTryPage({super.key});

  @override
  State<SellerTryPage> createState() => _SellerTryPageState();
}

class _SellerTryPageState extends State<SellerTryPage> {
  final _in = TextEditingController();
  final _scroll = ScrollController();
  final _talk = <(bool, String)>[];
  bool _busy = false;

  @override
  void dispose() {
    _in.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final t = _in.text.trim();
    if (t.isEmpty || _busy) return;
    final store = context.store;
    if (!await AiPrivacy.ensure(fa: store.isFa) || !mounted) return;
    _in.clear();
    setState(() {
      _talk.add((true, t));
      _busy = true;
    });
    final out = await SalesAgent.tryOut(store, _talk);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _talk.add((false, out));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: Motion.d(260), curve: kEase);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.canvas,
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: context.tr('امتحانش کن', 'Try it')),
          Expanded(
            child: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 20),
                  child: AutoText(context.tr('تو جای مشتری بنویس، مثلاً «این مانتو موجوده؟». چیزی ثبت یا فرستاده نمی‌شه؛ فقط از سهم هوش مصنوعیت کم می‌شه.', 'Write as a customer. Nothing is placed or sent; it only uses your AI allowance.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.6, color: C.sub)),
                ),
              ),
              for (final (me, t) in _talk)
                Align(
                  alignment: me ? Alignment.centerLeft : Alignment.centerRight,
                  child: Container(
                    margin: EdgeInsets.only(bottom: 8, left: me ? 0 : 44, right: me ? 44 : 0),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(color: me ? C.card : C.mineBubble, borderRadius: BorderRadius.circular(18)),
                    child: AutoText(t, textDirection: dirOf(t), style: TextStyle(fontSize: 16, height: 1.55, color: C.ink)),
                  ),
                ),
              if (_busy) const Padding(padding: EdgeInsets.all(12), child: Center(child: CupertinoActivityIndicator())),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Row(children: [
              Expanded(
                child: Directionality(
                  textDirection: fieldDir(),
                  child: TextField(
                    controller: _in,
                    minLines: 1,
                    maxLines: 4,
                    onSubmitted: (_) => _send(),
                    style: TextStyle(fontSize: 16, color: C.ink),
                    decoration: InputDecoration(
                      hintText: context.tr('جای مشتری بنویس…', 'Write as a customer…'),
                      hintStyle: TextStyle(color: C.sub),
                      filled: true,
                      fillColor: C.card,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Tap(
                onTap: _send,
                label: context.tr('بفرست', 'Send'),
                child: Container(width: 46, height: 46, decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle), child: const Icon(Icons.arrow_upward_rounded, color: Colors.white)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class VoiceAssistantPage extends StatefulWidget {
  const VoiceAssistantPage({super.key});

  @override
  State<VoiceAssistantPage> createState() => _VoiceAssistantPageState();
}

class _VoiceAssistantPageState extends State<VoiceAssistantPage> {
  // (opened straight from Settings in personal mode)
  @override
  void initState() {
    super.initState();
    Future.wait([AsstPrefs.load(), Companion.loadPtt()]).then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _set(void Function() f) async {
    setState(f);
    await AsstPrefs.save();
  }

  Future<void> _ptt(bool v) async {
    await Companion.I.setPtt(v);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // personal: no shop's reminders, no practice on a sample shop
    final personal = context.store.settings.personal;
    return SettingsPage(title: context.tr('دستیار صوتی', 'Voice assistant'), children: [
      SGroup(header: context.tr('چطور گوش بده', 'How it listens'), children: [
        _pick(context.tr('همیشه گوش بده', 'Always listen'), context.tr('تا روشنه، هر لحظه می‌تونی حرف بزنی', 'While it’s on you can talk any time'), !Companion.ptt, () => _ptt(false)),
        _pick(context.tr('فقط وقتی نگهش داشتم', 'Only while I hold it'), context.tr('برای ماشین، جای شلوغ و موزیک', 'For the car, a busy place and music'), Companion.ptt, () => _ptt(true)),
      ]),
      SGroup(
        header: context.tr('صدای تو', 'Your voice'),
        footer: context.tr('با ثبت صدات، موزیک و حرف بقیه رو نادیده می‌گیره. موزیک خیلی بلند هنوز می‌تونه گیجش کنه؛ اون‌جا نگهش دار و حرف بزن.', 'With your voice taught, it ignores music and other people. Very loud music can still confuse it: hold it and talk.'),
        children: const [VoicePrintTile()],
      ),
      SGroup(
        header: context.tr('قبل از انجام دادن بپرسه', 'Asks first'),
        footer: context.tr('فرستادن پیام، پول، حذف، انتشار و خروج هیچ‌وقت بدون «آره»ی تو انجام نمی‌شه. این رو نمی‌شه خاموش کرد.', 'Sending, money, deleting, publishing and signing out never happen without your yes. This can’t be turned off.'),
        children: [
          STile(icon: Icons.verified_user_rounded, color: _green, title: context.tr('پیام، پول، حذف، انتشار، خروج', 'Messages, money, delete, publish, sign out'), value: context.tr('همیشه', 'Always')),
        ],
      ),
      SGroup(header: context.tr('نشانگر', 'The pointer'), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(children: [
            Expanded(child: AutoText(context.tr('سرعت حرکت', 'Speed'), style: TextStyle(fontSize: 16, color: C.ink))),
            CupertinoSlidingSegmentedControl<int>(
              groupValue: AsstPrefs.speed,
              children: {
                0: AutoText(context.tr('آروم', 'Slow'), style: const TextStyle(fontSize: 14)),
                1: AutoText(context.tr('معمولی', 'Normal'), style: const TextStyle(fontSize: 14)),
                2: AutoText(context.tr('سریع', 'Fast'), style: const TextStyle(fontSize: 14)),
              },
              onValueChanged: (v) => _set(() => AsstPrefs.speed = v ?? 1),
            ),
          ]),
        ),
        SSwitch(icon: Icons.vibration_rounded, color: _indigo, title: context.tr('لرزش ریز موقع زدن', 'A small buzz when it presses'), value: AsstPrefs.buzz, onChanged: (v) => _set(() => AsstPrefs.buzz = v)),
      ]),
      SGroup(
        header: context.tr('جواب دادن', 'Its answers'),
        footer: context.tr('معمولاً فقط نشون می‌ده. بگو «صداتو فعال کن» تا نیم ساعت با صدا هم جواب بده، «ساکت شو» تا ساکت بشه. «بلند بخون» پیام‌ها رو برات می‌خونه؛ رمز و شماره کارت رو نمی‌خونه مگه خودت بخوای.',
            'It usually only shows. Say “turn on your voice” and it also speaks for half an hour; “be quiet” stops it. “Read aloud” reads your messages; passwords and card numbers only if you ask.'),
        children: [
          SSwitch(
            icon: Icons.record_voice_over_rounded,
            color: _indigo,
            title: context.tr('با صدا هم جواب بده', 'Answer aloud too'),
            subtitle: AsstPrefs.talks
                ? context.tr('تا ساعت ${hhmm(AsstPrefs.talkUntil!.hour * 60 + AsstPrefs.talkUntil!.minute, true)}، بعد خودش ساکت می‌شه', 'Until ${hhmm(AsstPrefs.talkUntil!.hour * 60 + AsstPrefs.talkUntil!.minute, false)}, then quiet by itself')
                : (Companion.canSpeak(context.isFa) ? context.tr('هر بار نیم ساعت', 'Half an hour each time') : context.tr('صدا هنوز روی گوشیت نیومده', 'The voice isn’t on your phone yet')),
            value: AsstPrefs.talks,
            onChanged: (v) async {
              final store = AppScope.read(context);
              await AsstPrefs.talk(v);
              if (v && !PhoneVoice.I.ready) unawaited(store.ensureSttModel());
              if (mounted) setState(() {});
            },
          ),
          if (Companion.canSpeak(context.isFa))
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Row(children: [
                Expanded(child: AutoText(context.tr('کدوم صدا', 'Which voice'), style: TextStyle(fontSize: 16, color: C.ink))),
                CupertinoSlidingSegmentedControl<int>(
                  groupValue: AsstPrefs.voice,
                  children: {for (var i = 0; i < 2; i++) i: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: AutoText(context.tr('صدای ${num2(i + 1, true)}', 'Voice ${i + 1}'), style: const TextStyle(fontSize: 14)))},
                  onValueChanged: (v) async {
                    await _set(() => AsstPrefs.voice = v ?? 0);
                    await Companion.I.sample();
                  },
                ),
              ]),
            ),
        ],
      ),
      if (!personal) SGroup(
        header: context.tr('یادآوری به‌موقع', 'A word at the right time'),
        footer: context.tr('رسیدی که یک ساعته مونده، مشتری‌ای که خیلی وقته منتظره، یا محصولی که داره تموم می‌شه. هر بار فقط یکی، و نه پشت سر هم.', 'A receipt an hour old, a customer waiting long, or stock running out. One at a time, never in a row.'),
        children: [SSwitch(icon: Icons.tips_and_updates_rounded, color: _orange, title: context.tr('خودش یادآوری کنه', 'It may speak up'), value: AsstPrefs.nudges, onChanged: (v) => _set(() => AsstPrefs.nudges = v))],
      ),
      SGroup(
        header: context.tr('خودش خاموش بشه', 'Turns itself off'),
        footer: context.tr('بعد از این مدت سکوت خاموش می‌شه؛ میکروفون و باتری بیخودی روشن نمی‌مونن.', 'After this long without a word; the microphone and battery aren’t left running.'),
        children: [
          for (final (v, f, e) in [(2, '۲ دقیقه', '2 minutes'), (5, '۵ دقیقه', '5 minutes'), (0, 'هیچ‌وقت', 'Never')])
            _pick(context.tr(f, e), null, AsstPrefs.idle == v, () => _set(() => AsstPrefs.idle = v)),
        ],
      ),
      SGroup(children: [
        if (!personal) STile(icon: Icons.sports_esports_rounded, color: _green, title: context.tr('تمرین یک‌دقیقه‌ای', 'One-minute practice'), subtitle: context.tr('پنج تا کار با یه فروشگاه نمونه؛ چیزی واقعاً عوض نمی‌شه', 'Five things on a sample shop; nothing really changes'), onTap: () => pushPage(context, const PracticePage())),
        STile(icon: Icons.school_rounded, color: _blue, title: context.tr('اسم‌ها و کلمه‌هایی که یاد گرفته', 'Names and words it has learnt'), onTap: () => pushPage(context, const LearntWordsPage())),
        STile(icon: Icons.record_voice_over_rounded, color: _indigo, title: context.tr('چی می‌تونم بگم؟ · حالت تست', 'What can I say? · test mode'), onTap: () => pushPage(context, const AssistantHelpScreen())),
      ]),
    ]);
  }
}

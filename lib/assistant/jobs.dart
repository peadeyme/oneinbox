import 'package:flutter/cupertino.dart';

import '../ai/sales_agent.dart';
import '../ai/seller_brain.dart' show ProductFinder, FindItem;
import '../ai/seller_report.dart';
import '../app_state.dart';
import '../channels/social.dart';
import '../books.dart';
import '../data.dart';
import '../seed.dart';
import '../screens/customer_detail_screen.dart';
import '../screens/sales_center.dart';
import '../store/site.dart';
import '../store/store_screens.dart';
import '../team.dart';
import 'brain.dart';
import 'did.dart';
import 'studio_jobs.dart';

/// C12 (24-12): «هر کاری بکنه». Everything the assistant can do in Inzo is a row here: what it's
/// called, what you can say for it, whether it waits for your «آره», who on a team may do it. The
/// smart model gets its tools from this table, the help page is made from it, and
/// test/jobs_test.dart fails when the app gets something new to do without a row (a row may say
/// «by hand only», with the reason).
enum JobNeeds {
  /// Only shows or opens something.
  none,

  /// Changes something, sends, publishes, touches prices or money: shown first, done after «آره».
  yes,

  /// Never by the assistant: it opens the page and says why.
  hand,
}

class AsstJobDef {
  const AsstJobDef(this.id, this.area, this.fa, this.en, this.say,
      {this.needs = JobNeeds.none, this.perm, this.tool, this.args = const {}, this.need = const [], this.covers = const [], this.why = '', this.whyEn = ''});

  final String id;

  /// 'chat' | 'product' | 'order' | 'seller' | 'studio' | 'page' | 'ask' | 'app'
  final String area;
  final String fa, en;

  /// What you can say (the first ones are on the help page; all of them are tested).
  final List<String> say;
  final JobNeeds needs;

  /// Which team permission it takes (null = anyone).
  final String? perm;

  /// For the smart model: when to use it (null = the phone's own rules do it).
  final String? tool;
  final Map<String, Object> args;
  final List<String> need;

  /// The app's own functions this stands for (checked by the test).
  final List<String> covers;
  final String why, whyEn;
}

/// What a job gives back: a line, maybe more under it, maybe a question to say yes to.
class JobOut {
  JobOut(this.say, {this.note = '', this.items = const [], this.ask, this.chips = const [], this.open, this.data, this.bad = false, this.copy = '', this.target});

  /// E1: the row the pointer presses first, when its list is on screen.
  final String? target;

  final String say, note;
  final List<AsstItem> items;
  final JobAsk? ask;

  /// Next steps: what the button says, what it means.
  final List<(String, String)> chips;
  final void Function(NavigatorState nav)? open;

  /// For the smart model, when it asked (null = [say]).
  final Map<String, dynamic>? data;

  /// Not done (not found, not allowed…).
  final bool bad;

  /// The text «کپی» copies.
  final String copy;
}

class JobAsk {
  JobAsk(this.preview, this.run, {this.yes, this.yesEn});

  /// What will change, before → after.
  final String preview;
  final String? yes, yesEn;
  final Future<JobDone> Function() run;
}

class JobDone {
  JobDone(this.say, {this.undo, this.ok = true, this.chips = const []});
  final String say;
  final void Function()? undo;
  final bool ok;
  final List<(String, String)> chips;
}

/// What was last talked about, so «همون»، «قیمتش»، «اون یکی» mean something (D3).
class JobMemory {
  JobMemory._();
  static DateTime _at = DateTime(2000);
  static bool get _fresh => DateTime.now().difference(_at).inMinutes < 10;

  static String? _product, _order;
  static (String, Map<String, dynamic>)? _last;
  static List<(String, Map<String, dynamic>)> _others = [];
  static String _sent = '';
  static DateTime _sentAt = DateTime(2000);

  static void product(String id) {
    _product = id;
    _at = DateTime.now();
  }

  static void order(String id) {
    _order = id;
    _at = DateTime.now();
  }

  static String? get lastProduct => _fresh ? _product : null;
  static String? get lastOrder => _fresh ? _order : null;

  /// The job just done, and what else it could have meant («نه، اون یکی»).
  static void did(String id, Map<String, dynamic> args, [List<(String, Map<String, dynamic>)> others = const []]) {
    _last = (id, args);
    _others = others;
    _at = DateTime.now();
  }

  static (String, Map<String, dynamic>)? get last => _fresh ? _last : null;
  static (String, Map<String, dynamic>)? other() => _fresh && _others.isNotEmpty ? _others.removeAt(0) : null;

  /// The message you last sent through the assistant («همون رو برای رضا هم بفرست»).
  static void sent(String text) {
    if (text.trim().isEmpty) return;
    _sent = text.trim();
    _sentAt = DateTime.now();
  }

  static String get lastSent => DateTime.now().difference(_sentAt).inMinutes < 30 ? _sent : '';

  static void clear() {
    _product = _order = null;
    _last = null;
    _others = [];
    _sent = '';
  }
}

class AsstJobs {
  AsstJobs._();

  static const _str = {'type': 'string'};
  static const _int = {'type': 'integer'};
  static const _bool = {'type': 'boolean'};

  static const all = <AsstJobDef>[
    // ───── products and stock ─────
    AsstJobDef('product_price', 'product', 'عوض کردن قیمت محصول', 'Change a price', ['قیمت مانتو کرم رو بکن ۹۰۰ تومن', 'مانتو کرم رو بذار یک میلیون و دویست', 'قیمتش رو بکن ۸۵۰ هزار تومن'],
        needs: JobNeeds.yes, perm: Perm.stock, tool: 'Change a product’s price. price in Toman (full number: 900 thousand = 900000).', args: {'product': _str, 'price': _int}, need: ['product', 'price'], covers: ['saveProduct']),
    AsstJobDef('product_stock', 'product', 'موجودی و تموم شدن', 'Stock', ['سایز ۳۸ مانتو کرم تموم شد', 'مانتو کرم تموم شد', 'موجودی مانتو کرم سایز ۴۰ رو بکن ۵', '۱۰ تا مانتو کرم سایز ۳۸ اضافه کن'],
        needs: JobNeeds.yes, perm: Perm.stock, tool: 'Set how many are in stock (n), or add to it (add). Sold out = n 0. Without color/size it means all variants.', args: {'product': _str, 'color': _str, 'size': _str, 'n': _int, 'add': _int}, need: ['product'], covers: ['setStock', 'moveStock', 'logStockEdit', 'goodsIn', 'fillCosts']),
    AsstJobDef('product_active', 'product', 'فروختن یا نفروختن یه محصول', 'Sell it or not', ['مانتو کرم رو دیگه نفروش', 'مانتو کرم رو دوباره بفروش'],
        needs: JobNeeds.yes, perm: Perm.stock, tool: 'Stop or start selling a product (it isn’t deleted).', args: {'product': _str, 'on': _bool}, need: ['product', 'on'], covers: ['saveProduct']),
    AsstJobDef('product_open', 'product', 'باز کردن یه محصول', 'Open a product', ['محصول مانتو کرم رو باز کن'], perm: Perm.stock, tool: 'Open a product’s page.', args: {'product': _str}, need: ['product']),
    AsstJobDef('product_find', 'product', 'قیمت و موجودی یه محصول', 'Price and stock', ['مانتو کرم چی داریم؟'], tool: 'Look up products: price, colours, sizes, what’s in stock.', args: {'query': _str}, need: ['query']),
    AsstJobDef('discount_make', 'product', 'ساختن کد تخفیف', 'Make a discount code', ['یه کد تخفیف ۱۰ درصدی بساز', 'کد تخفیف ۲۰ درصدی بساز به اسم YALDA'],
        needs: JobNeeds.yes, perm: Perm.settings, tool: 'Make a discount code for the shop’s website (percent 1–90).', args: {'percent': _int, 'code': _str, 'days': _int}, need: ['percent'], covers: ['saveSite']),
    AsstJobDef('product_delete', 'product', 'حذف محصول', 'Delete a product', ['محصول مانتو کرم رو حذف کن'],
        needs: JobNeeds.yes, perm: Perm.stock, tool: 'Delete a product (prefer product_active off when they only want to stop selling it).', args: {'product': _str}, need: ['product'], covers: ['deleteProduct']),
    // ───── orders ─────
    AsstJobDef('order_sent', 'order', 'زدن «ارسال شد» با کد رهگیری', 'Mark as shipped', ['سفارش مریم رو بزن ارسال شد کد ۱۲۳۴۵۶۷۸', 'سفارش ۱۲ ارسال شد'],
        needs: JobNeeds.yes, perm: Perm.orders, tool: 'Mark an order shipped, with its tracking code. who = the customer’s name or the order number.', args: {'who': _str, 'code': _str}, need: ['who'], covers: ['setOrderStatus', 'setTracking']),
    AsstJobDef('order_delivered', 'order', 'زدن «تحویل شد»', 'Mark as delivered', ['سفارش مریم تحویل شد'], needs: JobNeeds.yes, perm: Perm.orders, tool: 'Mark an order delivered.', args: {'who': _str}, need: ['who'], covers: ['setOrderStatus']),
    AsstJobDef('order_cancel', 'order', 'لغو سفارش', 'Cancel an order', ['سفارش مریم رو لغو کن'], needs: JobNeeds.yes, perm: Perm.orders, tool: 'Cancel an unpaid order (its stock goes back).', args: {'who': _str}, need: ['who'], covers: ['setOrderStatus']),
    AsstJobDef('order_ship_cost', 'order', 'هزینه‌ی واقعی ارسال یه سفارش', 'What shipping an order cost', ['هزینه‌ی پست سفارش مریم ۴۵ هزار تومن شد'],
        needs: JobNeeds.yes, perm: Perm.reports, tool: 'Write what shipping an order really cost the shop.', args: {'who': _str, 'amount': _int}, need: ['who', 'amount'], covers: ['setShipCost']),
    AsstJobDef('order_open', 'order', 'دیدن سفارش یه نفر', 'Open an order', ['سفارش مریم رو نشون بده'], tool: 'Open a customer’s order.', args: {'who': _str}, need: ['who']),
    AsstJobDef('money_ok', 'order', 'تأیید پول', 'Confirm a payment', ['پول مریم رسید تأییدش کن'],
        needs: JobNeeds.hand, perm: Perm.receipts, tool: 'The money arrived / confirm a payment or register a receipt: opens the receipts for the user, who confirms by hand.', args: {'who': _str}, why: 'من حساب بانکیت رو نمی‌بینم؛ رسیدها رو باز می‌کنم، خودت ببین و تأیید کن', whyEn: 'I can’t see your bank account — I’ll open the receipts, you check and confirm', covers: ['restPaid', 'restNotPaid', 'addReturn', 'neverPaid', 'payDebt', 'registerReceipt', 'setOrderMoney', 'applyPurchase']),
    // ───── the smart seller ─────
    AsstJobDef('seller_on', 'seller', 'خاموش و روشن کردن فروشنده', 'Seller on / off', ['فروشنده رو تا شب خاموش کن', 'فروشنده رو روشن کن', 'فروشنده رو تا ساعت ۵ خاموش کن'],
        needs: JobNeeds.yes, perm: Perm.settings, tool: 'Turn the smart seller on or off; until = ISO local time it comes back by itself (empty = until told).', args: {'on': _bool, 'until': _str}, need: ['on'], covers: ['updateSettings']),
    AsstJobDef('seller_discount', 'seller', 'سقف تخفیف فروشنده', 'The seller’s discount', ['به هیچ‌کس تخفیف نده', 'تا ۵ درصد تخفیف بده'],
        needs: JobNeeds.yes, perm: Perm.settings, tool: 'The most the smart seller may take off (0–15 percent).', args: {'percent': _int}, need: ['percent'], covers: ['updateSettings']),
    AsstJobDef('seller_report', 'seller', 'فروشنده چی فروخته', 'What the seller sold', ['فروشنده الان چی فروخته؟', 'فروشنده امروز چند تا فروخته'], perm: Perm.reports, tool: 'What the smart seller did (today / week): chats, sales, amount, what waits for you.', args: {'week': _bool}),
    AsstJobDef('seller_center', 'seller', 'باز کردن مرکز فروش', 'Open the sales centre', ['مرکز فروش رو باز کن'], tool: 'Open the sales centre page.'),
    AsstJobDef('chat_mine', 'seller', 'خودم جواب این چت رو می‌دم', 'I’ll take this chat', ['چت مریم رو خودم می‌گیرم', 'این چت رو خودم جواب می‌دم'], tool: 'The shop answers this customer itself; the smart seller stays out.', args: {'who': _str}, covers: ['setAiOwner']),
    AsstJobDef('chat_seller', 'seller', 'سپردن چت به فروشنده', 'Give a chat to the seller', ['چت مریم رو بسپار به فروشنده', 'این چت رو بسپار به فروشنده'], tool: 'Give this customer’s chat back to the smart seller.', args: {'who': _str}, covers: ['setAiOwner']),
    AsstJobDef('seller_teach', 'seller', 'یاد دادن یه جواب به فروشنده', 'Teach the seller an answer', ['به فروشنده یاد بده مانتو کرم آب نمی‌ره'],
        needs: JobNeeds.yes, perm: Perm.settings, tool: 'Teach the smart seller a fact of the shop (question may be empty).', args: {'fact': _str, 'question': _str}, need: ['fact'], covers: ['updateSettings']),
    // ───── the Studio ─────
    AsstJobDef('caption', 'studio', 'نوشتن کپشن', 'Write a caption', ['برام کپشن بنویس', 'یه کپشن برای مانتو کرم بنویس'], tool: 'Write an Instagram caption (3 versions) for a product or an idea.', args: {'about': _str, 'how': _str}),
    AsstJobDef('caption_change', 'studio', 'عوض کردن کپشن', 'Change the caption', ['کپشن رو صمیمی‌تر کن', 'کپشن رو کوتاه‌تر کن', 'قیمتش رو از کپشن بردار'], tool: 'Change the caption just written: warmer, shorter, longer, sell, noprice, notags, or free words in how.', args: {'how': _str}, need: ['how']),
    AsstJobDef('caption_use', 'studio', 'گذاشتن کپشن روی پست', 'Use the caption', ['بذارش رو پست', 'کپشن رو بذار رو پست'], perm: Perm.publish, tool: 'Open the post composer with the caption just written.', args: {'at': _str}),
    AsstJobDef('post_new', 'studio', 'پست تازه و زمان‌بندی', 'New post, scheduling', ['یه پست جدید بذار', 'اینو ساعت ۹ شب بذار'], perm: Perm.publish, tool: 'Open the composer (publishing itself is the user’s tap). at = ISO local time to schedule; kind = post, reel or story; tg = yes to post on the Telegram channel too.', args: {'at': _str, 'kind': _str, 'tg': _str}, covers: ['publish']),
    AsstJobDef('post_move', 'studio', 'عوض کردن زمان یه پست', 'Move a scheduled post', ['پست زمان‌بندی‌شده رو بنداز برای فردا', 'بندازش برای شنبه ساعت ۹ شب'], needs: JobNeeds.yes, perm: Perm.publish, tool: 'Move the nearest (or last mentioned) scheduled post to another time. at = ISO local time; day = yes when only a day was said (keep the hour).', args: {'at': _str, 'day': _str}, need: ['at'], covers: ['moveScheduled']),
    AsstJobDef('scheduled', 'studio', 'پست‌های زمان‌بندی‌شده', 'What’s scheduled', ['چی زمان‌بندی کردم؟'], perm: Perm.publish, tool: 'The scheduled posts.', covers: ['scheduled', 'cancelScheduled']),
    AsstJobDef('week_plan', 'studio', 'برنامه‌ی هفته', 'A plan for the week', ['برنامه‌ی این هفته رو بچین'], tool: 'Make the 7-day content plan.'),
    AsstJobDef('week_idea', 'studio', 'یه ایده‌ی دیگه برای یه روز', 'Another idea for a day', ['برای شنبه یه ایده‌ی دیگه بده'], tool: 'Another idea for one day of the weekly plan (day = Persian weekday name).', args: {'day': _str}, need: ['day']),
    AsstJobDef('reel_script', 'studio', 'سناریوی ریلز', 'A reel script', ['سناریوی ریلز بنویس', 'یه سناریوی ریلز برای مانتو کرم بنویس'], tool: 'Write a reel script: hook, shots, on-screen text, last line.', args: {'about': _str}),
    AsstJobDef('photo_tool', 'studio', 'کارهای عکس', 'Photo tools', ['پس‌زمینه‌ی عکس رو بردار', 'کیفیت عکس رو بهتر کن', 'متن داخل عکس رو دربیار', 'این ویس رو به متن تبدیل کن'], tool: 'Photo and voice tools: bg, sharp, scan, voice, translate, speak.', args: {'what': _str}, need: ['what']),
    // ───── the Instagram page ─────
    AsstJobDef('page_report', 'page', 'آنالیز پیج', 'Analyse my page', ['پیجمو آنالیز کن', 'پیجم چطوره؟'], tool: 'What goes well on the Instagram page, what doesn’t, three things to do, with the numbers.'),
    AsstJobDef('page_best', 'page', 'بهترین پست‌ها', 'Best posts', ['بهترین پستم کدومه؟'], tool: 'The best posts and why.'),
    AsstJobDef('page_time', 'page', 'بهترین وقت پست', 'Best time to post', ['کی پست بذارم؟'], tool: 'The best day and hour to post.'),
    AsstJobDef('page_change', 'page', 'نسبت به قبل', 'Compared to before', ['پیجم نسبت به ماه پیش چطوره؟'], tool: 'The last 30 days of posts against the 30 before.'),
    AsstJobDef('dm_next', 'page', 'دایرکت هوشمند برای پست بعدی', 'Smart DM for the next post', ['دایرکت هوشمند بذار برای پست جدید که شب می‌ذارم', 'برای ریلز بعدی دایرکت هوشمند بذار'],
        needs: JobNeeds.yes, perm: Perm.automation, tool: 'Smart DM for the post that isn’t out yet. word = what people comment, text = what they get in DM, from = ISO local time it counts from, kind = post/reel.', args: {'word': _str, 'text': _str, 'from': _str, 'kind': _str}, covers: ['saveAutomation']),
    AsstJobDef('dm_post', 'page', 'دایرکت هوشمند برای پستی که گذاشتی', 'Smart DM for a post', ['برای آخرین پستم دایرکت هوشمند بذار', 'برای ریلز دیروز دایرکت هوشمند بذار'],
        needs: JobNeeds.yes, perm: Perm.automation, tool: 'Smart DM for a post already out. which = last, yesterday, reel, or words of its caption.', args: {'which': _str, 'word': _str, 'text': _str}, covers: ['saveAutomation']),
    AsstJobDef('dm_off', 'page', 'خاموش و روشن کردن دایرکت هوشمند', 'Smart DM on / off', ['دایرکت هوشمند رو خاموش کن', 'دایرکت هوشمند آخرین پست رو خاموش کن'], needs: JobNeeds.yes, perm: Perm.automation, tool: 'Turn smart DM rules off or on (which: all, last…).', args: {'on': _bool, 'which': _str}, covers: ['setAutomationActive', 'deleteAutomation']),
    AsstJobDef('dm_wrong', 'page', 'دایرکت هوشمند روی پست اشتباه نشسته', 'Wrong post for the smart DM', ['این پست نبود، دایرکت هوشمند رو بذار برای بعدی'], needs: JobNeeds.yes, perm: Perm.automation, tool: 'The next-post rule landed on the wrong post: take it off and wait for the next one.', covers: ['nextWrong']),
    AsstJobDef('dm_stats', 'page', 'آمار دایرکت هوشمند', 'Smart DM numbers', ['چند نفر دایرکت گرفتن؟'], tool: 'How many people got a smart DM.'),
    AsstJobDef('comments_answer', 'page', 'جواب دادن کامنت‌ها', 'Answer comments', ['کامنت‌های بی‌جواب رو جواب بده'], needs: JobNeeds.yes, perm: Perm.reply, tool: 'Prepare answers for comments nobody answered.', covers: ['replyComment']),
    AsstJobDef('comments_price', 'page', 'کی قیمت پرسیده', 'Who asked the price', ['کی قیمت پرسیده؟'], tool: 'Comments that ask the price.'),
    AsstJobDef('comment_hide', 'page', 'مخفی یا حذف کردن کامنت', 'Hide or delete a comment', ['این کامنت رو حذف کن'], perm: Perm.reply, tool: 'Open the comments to hide or delete one (the user picks which).', covers: ['hideComment', 'deleteComment']),
    AsstJobDef('page_welcome', 'page', 'خوش‌آمد و دکمه‌های شروع اینستاگرام', 'Instagram welcome and starters', ['پیام خوش‌آمد اینستاگرام رو باز کن'], perm: Perm.automation, tool: 'Open the Instagram welcome message / ice breakers page.', covers: ['setWelcome', 'saveIceBreakers']),
    // ───── questions about the shop ─────
    AsstJobDef('sales_why', 'ask', 'چرا فروش کم یا زیاد شده', 'Why sales went up or down', ['چرا فروش این هفته کمتره؟'], perm: Perm.reports, tool: 'Why sales changed: this period against the one before, with the numbers behind it.', args: {'month': _bool}),
    AsstJobDef('product_drop', 'ask', 'کدوم محصول رو دیگه نیارم', 'What not to restock', ['کدوم محصول رو دیگه نیارم؟'], perm: Perm.reports, tool: 'Products that don’t sell.'),
    AsstJobDef('product_top', 'ask', 'پرفروش‌ترین‌ها', 'Best sellers', ['پرفروش‌ترین محصولم چیه؟'], perm: Perm.reports, tool: 'Best-selling products.'),
    // ───── «حساب‌وکتاب» ─────
    AsstJobDef('book_add', 'ask', 'نوشتن خرج یا درآمد', 'Write an expense', ['۵۰۰ هزار تومن اجاره دادم', 'یک میلیون و دویست هزار تومن خرج تبلیغ شد'],
        needs: JobNeeds.yes, perm: Perm.reports, tool: 'Write an expense (or other income: income=true) in the cash book. cat = rent, salary, ads, pack, ship, bills, tools, fee, goods, own, other. Never customers’ payments.', args: {'amount': _int, 'cat': _str, 'note': _str, 'income': _bool}, need: ['amount'], covers: ['saveBook', 'removeBook']),
    AsstJobDef('book_month', 'ask', 'سود و خرج ماه', 'The month’s profit', ['این ماه چقدر سود کردم؟', 'ماه پیش چقدر خرج داشتم؟'], perm: Perm.reports, tool: 'Real profit, expenses and sales of this Persian month (back=1: the one before).', args: {'back': _int}),
    AsstJobDef('book_debts', 'ask', 'طلب و بدهی', 'Who owes whom', ['کی بهم بدهکاره؟', 'بدهی‌هام چقدره؟'], perm: Perm.reports, tool: 'Who owes the shop and whom it owes.'),
    // ───── chats (the phone's own rules do most of these) ─────
    AsstJobDef('chat_open', 'chat', 'باز کردن چت', 'Open a chat', ['چت سارا رو باز کن'], covers: ['markRead', 'openOnDesktop']),
    AsstJobDef('chat_write', 'chat', 'نوشتن و فرستادن پیام', 'Write and send', ['به سارا بگو سفارشتون فردا ارسال می‌شه'], needs: JobNeeds.yes, perm: Perm.reply, covers: ['send', 'sendHeld', 'sendMedia', 'sendPhoto', 'sendAlbum', 'forwardMessage', 'scheduleMessage', 'editMessage', 'react', 'resend']),
    AsstJobDef('chat_same', 'chat', 'همون پیام برای یکی دیگه', 'The same to someone else', ['همون رو برای رضا هم بفرست'], needs: JobNeeds.yes, perm: Perm.reply, tool: 'Send the message just sent to one more customer.', args: {'who': _str}, need: ['who'], covers: ['send']),
    AsstJobDef('chat_remind', 'chat', 'یادآوری', 'Remind me', ['فردا یادم بنداز به سارا پیام بدم'], covers: ['remind', 'unremind', 'setFollowUp']),
    AsstJobDef('chat_tidy', 'chat', 'آرشیو، سنجاق، بی‌صدا', 'Archive, pin, mute', ['این چت رو آرشیو کن'], covers: ['toggleArchive', 'togglePin', 'toggleMute', 'setUnread', 'togglePersonal', 'pinMessage', 'saveFolder']),
    AsstJobDef('chat_pay', 'chat', 'فاکتور و درخواست پرداخت', 'Invoice and payment request', ['براش فاکتور بزن'], needs: JobNeeds.yes, perm: Perm.orders, covers: ['createOrder', 'changeOrder', 'sendPaymentRequest', 'setShipping']),
    AsstJobDef('customer_note', 'chat', 'یادداشت و برچسب مشتری', 'Customer notes and tags', ['پروفایل سارا رو باز کن'], tool: 'Open a customer’s page (notes, tags, orders).', args: {'who': _str}, covers: ['setNote', 'addTag', 'removeTag', 'updateCustomer', 'saveAddressFrom', 'addTeamNote', 'deleteTeamNote', 'assign']),
    AsstJobDef('chat_delete', 'chat', 'حذف چت', 'Delete a chat', ['چت سارا رو حذف کن'], needs: JobNeeds.yes, perm: Perm.delete, tool: 'Delete a customer’s chat (it can’t be undone).', args: {'who': _str}, need: ['who'], covers: ['deleteConversation', 'deleteMessage']),
    AsstJobDef('waitlist', 'chat', 'لیست «خبرم کن»', 'Waitlist', ['لیست انتظار رو باز کن'], tool: 'Open the waitlist.', covers: ['addToWaitlist', 'removeWait', 'markWaitNotified']),
    AsstJobDef('campaign', 'chat', 'پیام همگانی', 'Message to many', ['پیام همگانی رو باز کن'], perm: Perm.reply, tool: 'Open the message-to-many page (it paces itself).', covers: ['startCampaign', 'pauseCampaign', 'cancelCampaign']),
    // ───── the app itself ─────
    AsstJobDef('app_go', 'app', 'رفتن به هر صفحه', 'Go anywhere', ['برو تنظیمات', 'برو تب اینستا'], covers: ['desk', 'toggleLang', 'setLang', 'setWorkLang', 'snoozeRadar', 'unsnoozeRadar', 'addQuickReply', 'removeQuickReply', 'addMedia', 'removeMedia', 'deleteFolder', 'pullRefresh', 'saveAi', 'lockNow', 'markNoteSeen']),
    AsstJobDef('app_card', 'app', 'شماره کارت فروشگاه', 'The shop’s card number', ['شماره کارت فروشگاه رو عوض کن'], needs: JobNeeds.hand, why: 'شماره کارت رو فقط خودت وارد کن؛ صفحه‌ش رو باز می‌کنم', whyEn: 'Enter the card number yourself — I’ll open the page'),
    AsstJobDef('app_account', 'app', 'حساب، رمز، عضوها، اتصال‌ها', 'Account, passwords, members, connections', ['حسابم رو حذف کن'],
        needs: JobNeeds.hand, why: 'کارهای حساب، رمز و عضوها فقط با دست خودته؛ صفحه‌ش رو باز می‌کنم', whyEn: 'Account, passwords and members are by hand only — I’ll open the page',
        covers: ['deleteAccountAndData', 'resetShopData', 'removeSite', 'removeChannel', 'signOut', 'signIn', 'switchMode', 'disconnectTelegram', 'disconnectSocial', 'disconnectBot', 'startBot', 'startSocial', 'startTelegram', 'connectUrl', 'disconnect']),
  ];

  /// 0.88.2: what belongs to a shop (hidden and answered «برای کسب‌وکاره» in personal mode).
  static const _bizAreas = {'product', 'order', 'seller', 'page', 'ask'};
  static const _bizIds = {'chat_pay', 'waitlist', 'campaign', 'app_card', 'week_plan', 'week_idea'};
  static bool forShop(AsstJobDef j) => _bizAreas.contains(j.area) || _bizIds.contains(j.id);

  /// Jobs this account has: all of them, or (personal) only those with nothing of a shop.
  static Iterable<AsstJobDef> allOf(bool personal) => personal ? all.where((j) => !forShop(j)) : all;

  /// The answer to a shop's job in personal mode.
  static String notHere(bool fa) =>
      fa ? 'این مال حالت کسب‌وکاره؛ الان روی حالت شخصی هستی' : 'That’s for business mode — you’re in personal mode';

  static AsstJobDef? byId(String id) {
    for (final j in all) {
      if (j.id == id) return j;
    }
    return null;
  }

  /// The smart model's tool, straight from the table: one tool with every job on a line of its own
  /// (fifty tools of their own would cost ten times the words, every question).
  static Map<String, dynamic> tool({bool personal = false}) => {
        'type': 'function',
        'function': {
          'name': 'do_jobs',
          'description': '${personal ? 'Do something in the app: chats, captions, posts, photo tools. The user has no shop. ' : 'Do something in the shop’s app: products, prices, stock, orders, the smart seller, captions, posts, the Instagram page, smart DMs, comments, questions about sales. '}'
              'One step, or several in order when the sentence asks for more than one thing. Anything that changes something is shown to the user first, so call it right away. Never invent a price, a code or a name: leave it out if it wasn’t said. Jobs, as id(args) — when:\n'
              '${[for (final j in allOf(personal)) if (j.tool != null) '${j.id}(${[for (final k in j.args.keys) j.need.contains(k) ? '$k*' : k].join(', ')}) — ${j.tool}'].join('\n')}',
          'parameters': {
            'type': 'object',
            'properties': {
              'steps': {
                'type': 'array',
                'items': {
                  'type': 'object',
                  'properties': {
                    'job': {'type': 'string', 'enum': [for (final j in allOf(personal)) if (j.tool != null) j.id]},
                    'args': {'type': 'object'},
                  },
                  'required': ['job'],
                },
              },
            },
            'required': ['steps'],
          },
        },
      };

  /// The model's steps → what to show. Args it made up (a wrong type, an unknown key) are dropped.
  static Future<JobOut> steps(AppState store, Object? raw, {required bool fa, String? chatId}) {
    final l = <(String, Map<String, dynamic>)>[];
    for (final x in (raw as List? ?? const []).whereType<Map>()) {
      final j = byId('${x['job']}');
      if (j == null) continue;
      final a = <String, dynamic>{};
      for (final e in ((x['args'] as Map?) ?? const {}).entries) {
        final want = j.args['${e.key}'];
        if (want == null || e.value == null) continue;
        final type = (want as Map)['type'];
        if (type == 'integer') {
          final v = e.value is num ? (e.value as num).toInt() : int.tryParse('${e.value}'.replaceAll(RegExp(r'[,٬،]'), ''));
          if (v != null) a['${e.key}'] = v;
        } else if (type == 'boolean') {
          a['${e.key}'] = e.value == true || e.value == 'true';
        } else {
          a['${e.key}'] = '${e.value}';
        }
      }
      l.add((j.id, a));
    }
    return plan(store, l, fa: fa, chatId: chatId);
  }

  // ───────────── running one ─────────────

  static Future<JobOut> run(AppState store, String id, Map<String, dynamic> a, {required bool fa, String? chatId, bool remember = true}) async {
    String t(String f, String e) => fa ? f : e;
    final j = byId(id);
    if (j == null) return JobOut(t('این کار رو بلد نیستم', 'I can’t do that'), bad: true);
    if (store.settings.personal && forShop(j)) return JobOut(notHere(fa), bad: true);
    if (j.perm != null && !store.can(j.perm!)) return JobOut(t('اجازه‌ی این کار رو نداری؛ از صاحب فروشگاه بخواه', 'You don’t have permission — ask the owner'), bad: true);
    if (j.needs == JobNeeds.hand) return _hand(store, j, a, fa);
    if (remember) JobMemory.did(id, a);
    final j2 = _J(store, fa, chatId, a);
    return switch (id) {
      'product_price' => j2.price(),
      'product_delete' => j2.delete(),
      'product_stock' => j2.stock(),
      'product_active' => j2.active(),
      'product_open' => j2.openProduct(),
      'product_find' => j2.find(),
      'discount_make' => j2.discount(),
      'order_sent' || 'order_delivered' || 'order_cancel' || 'order_open' => j2.order(id),
      'seller_on' => j2.sellerOn(),
      'seller_discount' => j2.sellerOff(),
      'seller_report' => j2.sellerReport(),
      'seller_center' => JobOut(t('باشه', 'OK'), open: (n) => n.push(CupertinoPageRoute<void>(builder: (_) => const SalesCenterPage()))),
      'chat_mine' || 'chat_seller' => j2.owner(id == 'chat_mine' ? 'me' : 'ai'),
      'seller_teach' => j2.teach(),
      'sales_why' => j2.why(),
      'book_add' => j2.bookAdd(),
      'book_month' => j2.bookMonth(),
      'book_debts' => j2.debts(),
      'order_ship_cost' => j2.shipCost(),
      'product_drop' => j2.slow(),
      'product_top' => j2.top(),
      'chat_same' => j2.same(),
      'chat_delete' => j2.deleteChat(),
      'comment_hide' => JobOut(t('کامنت‌ها رو باز کردم؛ روی خودش بزن و مخفی یا حذف رو انتخاب کن', 'The comments are open; tap the one to hide or delete'), open: (n) => n.push(CupertinoPageRoute<void>(builder: (_) => AppPages.comments()))),
      'customer_note' => j2.customer(),
      'waitlist' => JobOut(t('باشه', 'OK'), open: (n) => n.push(CupertinoPageRoute<void>(builder: (_) => AppPages.waitlist()))),
      'campaign' => JobOut(t('باشه', 'OK'), open: (n) => n.push(CupertinoPageRoute<void>(builder: (_) => AppPages.campaign()))),
      _ => await StudioJobs(store, fa, a).run(id) ?? JobOut(t('این کار رو با اسمش بگو', 'Say it by its name'), bad: true),
    };
  }

  static JobOut _hand(AppState store, AsstJobDef j, Map<String, dynamic> a, bool fa) {
    final open = switch (j.id) {
      'money_ok' => (NavigatorState n) => n.push(CupertinoPageRoute<void>(builder: (_) => AppPages.receipts())),
      'app_card' => (NavigatorState n) => n.push(CupertinoPageRoute<void>(builder: (_) => AppPages.payment())),
      'app_account' => (NavigatorState n) => n.push(CupertinoPageRoute<void>(builder: (_) => AppPages.account())),
      _ => null,
    };
    return JobOut(fa ? j.why : j.whyEn, open: open == null ? null : (n) => open(n), bad: open == null);
  }

  // ───────────── several, with one yes (D2, C11) ─────────────

  /// Shows every step, one «آره» for all of them; done one after the other, each with its ✓ and a way back.
  static Future<JobOut> plan(AppState store, List<(String, Map<String, dynamic>)> steps, {required bool fa, String? chatId}) async {
    String t(String f, String e) => fa ? f : e;
    final list = <(AsstJobDef, Map<String, dynamic>)>[];
    for (final (id, a) in steps.take(6)) {
      final j = byId(id);
      if (j == null) return JobOut(t('یکی از این کارها رو بلد نیستم؛ جدا جدا بگو', 'I can’t do one of these — say them one by one'), bad: true);
      if (store.settings.personal && forShop(j)) return JobOut(notHere(fa), bad: true);
      if (j.needs == JobNeeds.hand) return _hand(store, j, a, fa);
      list.add((j, a));
    }
    if (list.isEmpty) return JobOut(t('نفهمیدم چی کارها رو بکنم', 'I didn’t get what to do'), bad: true);
    if (list.length == 1) return run(store, list.first.$1.id, list.first.$2, fa: fa, chatId: chatId);
    final lines = [for (var i = 0; i < list.length; i++) '${fa ? faDigits('${i + 1}') : i + 1}. ${describe(store, list[i].$1, list[i].$2, fa)}'];
    return JobOut(
      t('این ${faDigits('${list.length}')} تا کار رو انجام بدم؟', 'Do these ${list.length} things?'),
      ask: JobAsk(lines.join('\n'), () async {
        final said = <String>[];
        final chips = <(String, String)>[];
        void Function(NavigatorState)? open;
        PlanRun.start([for (final x in list) fa ? x.$1.fa : x.$1.en]);
        for (final (j, a) in list) {
          if (PlanRun.stopped) {
            said.add(t('بقیه رو انجام ندادم', 'I didn’t do the rest'));
            break;
          }
          final o = await run(store, j.id, a, fa: fa, chatId: chatId);
          var ok = !o.bad;
          var line = o.say;
          if (o.ask != null) {
            final d = await o.ask!.run();
            ok = d.ok;
            line = d.say;
            if (d.ok && d.say.isNotEmpty) AsstLog.add(d.say, undo: d.undo);
            chips.addAll(d.chips);
          } else {
            chips.addAll(o.chips);
          }
          if (o.open != null) open = o.open;
          PlanRun.step(ok);
          said.add('${ok ? '✓' : '✗'} $line');
          if (!ok) {
            said.add(t('همین‌جا نگه داشتم', 'I stopped here'));
            break;
          }
        }
        PlanRun.end();
        final n = AppPages.nav?.call();
        if (open != null && n != null) open(n);
        return JobDone(said.join('\n'), chips: chips.take(4).toList());
      }, yes: 'آره، همه رو', yesEn: 'Yes, all'),
    );
  }

  /// One line that says what a step will do («کپشن برای مانتو کرم»).
  static String describe(AppState store, AsstJobDef j, Map<String, dynamic> a, bool fa) {
    final what = [
      for (final k in const ['product', 'about', 'who', 'which', 'query', 'fact']) if ('${a[k] ?? ''}'.trim().isNotEmpty) '${a[k]}',
      if (a['price'] is num) money((a['price'] as num).toInt(), fa),
      if (a['amount'] is num) money((a['amount'] as num).toInt(), fa),
      if (a['percent'] is num) '${fa ? faDigits('${a['percent']}') : a['percent']}٪',
      if ('${a['at'] ?? a['from'] ?? ''}'.isNotEmpty && DateTime.tryParse('${a['at'] ?? a['from']}') != null) StudioJobs.when(DateTime.parse('${a['at'] ?? a['from']}'), fa),
    ];
    return '${fa ? j.fa : j.en}${what.isEmpty ? '' : ': ${what.join(' · ')}'}';
  }

  /// The answer the assistant shows for it (and does after «آره»).
  static AsstReply reply(AppState store, JobOut o, {required bool fa, String area = ''}) => AsstReply(
        o.say,
        items: o.items,
        note: o.note,
        chips: o.chips,
        open: o.open,
        copy: o.copy,
        unsure: false,
        studio: area == 'studio' || area == 'page',
        confirm: o.ask == null
            ? null
            : AsstConfirm(
                title: o.say,
                preview: o.ask!.preview,
                recipients: const [],
                yes: fa ? o.ask!.yes : o.ask!.yesEn,
                run: () async {
                  final d = await o.ask!.run();
                  if (d.ok && d.undo != null) AsstLog.add(d.say.split('\n').first, undo: d.undo);
                  AsstReply.after = d.chips;
                  return d.say;
                },
              ),
      )
        ..target = o.target;
}

/// «۲ از ۳» for a plan being done (E3): the bar at the bottom shows it; «بسه» stops it after the step under way.
class PlanRun {
  PlanRun._();
  static final I = ValueNotifier<({List<String> steps, int done, bool failed})?>(null);
  static bool stopped = false;
  static DateTime _from = DateTime(2000);

  static void start(List<String> steps) {
    stopped = false;
    _from = DateTime.now();
    I.value = (steps: steps, done: 0, failed: false);
  }

  /// Everything of this run that can be taken back, last first («برگردون»).
  static List<AsstDid> get undoable => AsstLog.items.where((d) => d.canUndo && !d.at.isBefore(_from)).toList().reversed.toList();

  static void undoAll() {
    for (final d in undoable) {
      AsstLog.revert(d);
    }
    I.value = null;
  }

  static void step(bool ok) {
    final v = I.value;
    if (v != null) I.value = (steps: v.steps, done: v.done + (ok ? 1 : 0), failed: !ok);
  }

  static void stop() => stopped = true;

  static void end() {
    final v = I.value;
    Future<void>.delayed(Duration(milliseconds: undoable.isEmpty ? 1800 : 6000), () {
      if (I.value == v) I.value = null;
    });
  }
}

/// Pages the jobs open, given by the app (so this file doesn't pull every screen in).
class AppPages {
  static NavigatorState? Function()? nav;
  static Widget Function() waitlist = _none, campaign = _none, receipts = _none, payment = _none, account = _none, comments = _none, books = _none, debts = _none;
  static Widget _none() => const SizedBox();
}

/// The jobs about products, orders, the seller and the shop's numbers.
class _J {
  _J(this.store, this.fa, this.chatId, this.a);
  final AppState store;
  final bool fa;
  final String? chatId;
  final Map<String, dynamic> a;

  String t(String f, String e) => fa ? f : e;
  String s(String k) => '${a[k] ?? ''}'.trim();
  int? n(String k) => a[k] is num ? (a[k] as num).toInt() : int.tryParse(ProductFinder.digits(s(k)).replaceAll(RegExp(r'[^\d-]'), ''));
  String d(Object x) => fa ? faDigits('$x') : '$x';

  /// The product they mean; more than one that fits as well → «کدوم؟».
  (SiteProduct?, JobOut?) _product([String key = 'product']) {
    final q = s(key);
    if (q.isEmpty || RegExp(r'^(اون|این|همون|همین|it|that)( محصول)?$').hasMatch(q)) {
      final last = JobMemory.lastProduct;
      final p = last == null ? null : store.productById(last);
      return p != null ? (p, null) : (null, JobOut(t('کدوم محصول؟ اسمش رو بگو', 'Which product? Say its name'), bad: true));
    }
    final all = store.products;
    final exact = all.where((p) => ProductFinder.norm(p.name) == ProductFinder.norm(q)).firstOrNull;
    if (exact != null) {
      JobMemory.product(exact.id);
      return (exact, null);
    }
    final r = ProductFinder.rank([for (final p in all) FindItem(id: p.id, name: p.name, category: p.category, colors: [for (final c in p.colors) c.name], sizes: p.sizes, price: p.price, inStock: p.inStock)], [(q, 1.0)]);
    if (r.isEmpty || r.first.$2 < 3) return (null, JobOut(t('«$q» رو تو محصول‌ها پیدا نکردم', 'I couldn’t find “$q” among the products'), bad: true));
    final close = [for (final x in r) if (x.$2 >= r.first.$2 * 0.88) x.$1].take(4).toList();
    if (close.length > 1) {
      return (
        null,
        JobOut(t('کدوم محصول؟', 'Which product?'), chips: [for (final x in close) (x.name, _again(key, x.name))], bad: true, data: {'error': 'more than one fits; ask which', 'products': [for (final x in close) x.name]}),
      );
    }
    JobMemory.product(r.first.$1.id);
    return (store.productById(r.first.$1.id), null);
  }

  /// The same job with this in place of what was said (for a «کدوم؟» button).
  String _again(String key, String value) {
    final last = JobMemory.last;
    if (last == null) return value;
    return 'job:${last.$1}:${[for (final e in {...a, key: value}.entries) if ('${e.value}'.isNotEmpty) '${e.key}=${'${e.value}'.replaceAll(RegExp('[;=]'), ' ')}'].join(';')}';
  }

  /// «آرش» is «ارش» is «Arash»: a name as it's said against a name as it's written.
  static double _name(String q, String x) {
    if (x.trim().isEmpty) return 0;
    var v = AssistantBrain.like(q, x);
    final n = AssistantBrain.like(ProductFinder.norm(q), ProductFinder.norm(x));
    if (n > v) v = n;
    // «مریم» of «مریم احمدی»
    if (ProductFinder.norm(x).split(' ').contains(ProductFinder.norm(q)) && v < 0.92) v = 0.92;
    final w = AssistantBrain.sounds(q, x);
    return w > v ? w * 0.95 : v;
  }

  JobOut price() {
    final (p, no) = _product();
    if (p == null) return no!;
    var v = n('price') ?? 0;
    // «۹۰۰» for something that costs 850,000 is 900,000
    if (v > 0 && v < 10000 && (p.price == 0 || p.price >= 20000)) v *= 1000;
    if (v <= 0) return JobOut(t('چند بذارم؟', 'How much?'), bad: true);
    final before = p.price;
    if (v == before) return JobOut(t('همین الان هم ${money(v, true)} هست', 'It’s already ${money(v, false)}'));
    final odd = before > 0 && (v > before * 3 || v < before / 3);
    return JobOut(
      t('قیمت «${p.name}» عوض بشه؟', 'Change the price of “${p.name}”?'),
      ask: JobAsk('${money(before, fa)} ← ${money(v, fa)}${odd ? '\n${t('⚠️ خیلی با قبل فرق داره؛ مطمئنی؟', '⚠️ Very different from before — sure?')}' : ''}', () async {
        p.price = v;
        store.saveProduct(p);
        return JobDone(t('قیمت «${p.name}» شد ${money(v, true)}', '“${p.name}” is now ${money(v, false)}'), undo: () {
          p.price = before;
          store.saveProduct(p);
        });
      }, yes: 'آره، عوض کن', yesEn: 'Yes, change it'),
    );
  }

  static bool _like(String a, String b) {
    final x = ProductFinder.norm(a), y = ProductFinder.norm(b);
    return x == y || (x.length >= 3 && y.length >= 3 && (x.startsWith(y) || y.startsWith(x)));
  }

  JobOut stock() {
    final (p, no) = _product();
    if (p == null) return no!;
    var color = s('color'), size = s('size');
    // «مانتو لینن مشکی تموم شد»: the word that isn't in its name is its colour
    final rest = ProductFinder.tokens(s('product')).where((w) => !ProductFinder.tokens(p.name).contains(w)).toList();
    if (color.isEmpty) color = p.colors.map((c) => c.name).where((c) => ProductFinder.tokens(c).any(rest.contains)).firstOrNull ?? '';
    if (size.isEmpty) size = p.sizes.where((z) => rest.contains(ProductFinder.norm(z))).firstOrNull ?? '';
    final vs = p.variants.where((v) => (color.isEmpty || _like(v.$1, color)) && (size.isEmpty || _like(v.$2, size))).toList();
    if (vs.isEmpty) return JobOut(t('«${p.name}» این رنگ یا سایز رو نداره', '“${p.name}” has no such colour or size'), bad: true);
    final to = n('n'), add = n('add');
    if (to == null && add == null) return JobOut(t('چندتا؟', 'How many?'), bad: true);
    if ((to ?? 0) > 0 && vs.length > 1 || (add ?? 0) != 0 && vs.length > 1) {
      return JobOut(t('کدوم رنگ یا سایز؟', 'Which colour or size?'),
          chips: [for (final v in vs.take(6)) ([v.$1, v.$2].where((x) => x.isNotEmpty).join(' '), 'job:product_stock:product=${p.name};color=${v.$1};size=${v.$2}${to != null ? ';n=$to' : ''}${add != null ? ';add=$add' : ''}')], bad: true);
    }
    final before = {for (final v in vs) v: p.stockOf(v.$1, v.$2)};
    final after = {for (final v in vs) v: ((add != null ? before[v]! + add : to!).clamp(0, 99999)).toInt()};
    String name((String, String) v) => [v.$1, v.$2].where((x) => x.isNotEmpty).join(' ');
    return JobOut(
      after.values.every((x) => x == 0) ? t('«${p.name}» تموم شده بزنم؟', 'Mark “${p.name}” sold out?') : t('موجودی «${p.name}» عوض بشه؟', 'Change the stock of “${p.name}”?'),
      ask: JobAsk([for (final v in vs.take(8)) '${name(v).isEmpty ? t('موجودی', 'Stock') : d(name(v))}: ${d(before[v]!)} ← ${d(after[v]!)}'].join('\n'), () async {
        for (final v in vs) {
          store.setStock(p, v.$1, v.$2, after[v]!);
        }
        return JobDone(t('موجودی «${p.name}» درست شد', 'Stock of “${p.name}” updated'), undo: () {
          for (final v in vs) {
            store.setStock(p, v.$1, v.$2, before[v]!);
          }
        });
      }),
    );
  }

  JobOut active() {
    final (p, no) = _product();
    if (p == null) return no!;
    final on = a['on'] == true;
    if (p.active == on) return JobOut(on ? t('همین الان هم فروخته می‌شه', 'It’s already on sale') : t('همین الان هم فروخته نمی‌شه', 'It’s already off'));
    return JobOut(on ? t('«${p.name}» دوباره فروخته بشه؟', 'Sell “${p.name}” again?') : t('«${p.name}» دیگه فروخته نشه؟', 'Stop selling “${p.name}”?'),
        ask: JobAsk(t('فروشنده، سایت و سفارش‌ها هم همین رو می‌بینن. چیزی حذف نمی‌شه.', 'The seller, the site and orders follow. Nothing is deleted.'), () async {
          p.active = on;
          store.saveProduct(p);
          return JobDone(on ? t('«${p.name}» دوباره فروخته می‌شه', '“${p.name}” is on sale again') : t('«${p.name}» دیگه فروخته نمی‌شه', '“${p.name}” is off sale'), undo: () {
            p.active = !on;
            store.saveProduct(p);
          });
        }));
  }

  JobOut delete() {
    final (p, no) = _product();
    if (p == null) return no!;
    return JobOut(t('محصول «${p.name}» حذف بشه؟', 'Delete “${p.name}”?'),
        ask: JobAsk(t('اگه فقط نمی‌خوای فروخته بشه، حذفش نکن؛ بگو «دیگه نفروش»', 'If you only want to stop selling it, say “stop selling it” instead'), () async {
          final at = store.products.indexWhere((x) => x.id == p.id);
          store.deleteProduct(p);
          return JobDone(t('«${p.name}» حذف شد', '“${p.name}” deleted'), undo: () {
            store.products.insert(at.clamp(0, store.products.length), p);
            store.saveProduct(p);
          });
        }, yes: 'آره، حذفش کن', yesEn: 'Yes, delete'),
        chips: [(t('فقط دیگه نفروش', 'Just stop selling'), 'job:product_active:product=${p.name};on=false')]);
  }

  JobOut openProduct() {
    final (p, no) = _product();
    if (p == null) return no!;
    return JobOut(t('باشه', 'OK'), open: (nav) => nav.push(CupertinoPageRoute<void>(builder: (_) => ProductEditor(product: p))));
  }

  JobOut find() {
    final q = s('query').isEmpty ? s('product') : s('query');
    final r = ProductFinder.rank([for (final p in store.products.where((p) => p.active)) FindItem(id: p.id, name: p.name, category: p.category, colors: [for (final c in p.colors) c.name], sizes: p.sizes, description: p.description, price: p.price, inStock: p.inStock)], [(q, 1.0)]).take(5).toList();
    if (r.isEmpty) return JobOut(t('چیزی شبیه «$q» پیدا نکردم', 'Nothing like “$q”'), bad: true);
    final ps = [for (final x in r) store.productById(x.$1.id)!];
    JobMemory.product(ps.first.id);
    String line(SiteProduct p) => '${p.name}: ${money(p.price, fa)} · ${p.inStock ? t('${d(p.totalStock)} تا موجود', '${p.totalStock} in stock') : t('تموم شده', 'sold out')}';
    return JobOut(line(ps.first), note: ps.length > 1 ? ps.skip(1).map(line).join('\n') : '', data: {
      'products': [for (final p in ps) {'name': p.name, 'price': p.price, 'stock': {for (final v in p.variants.take(20)) [v.$1, v.$2].where((x) => x.isNotEmpty).join(' '): p.stockOf(v.$1, v.$2)}}]
    });
  }

  JobOut discount() {
    final site = store.site;
    if (site == null) return JobOut(t('کد تخفیف مال سایت فروشگاهه و هنوز سایتی نساختی', 'Discount codes are for the shop’s website, and there isn’t one yet'), bad: true);
    final pc = n('percent') ?? 0;
    if (pc < 1 || pc > 90) return JobOut(t('چند درصد؟ (۱ تا ۹۰)', 'What percent? (1–90)'), bad: true);
    var code = s('code').toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (code.isEmpty) code = 'INZO$pc';
    for (var i = 2; site.discounts.any((x) => x.code == code); i++) {
      code = '${code.replaceAll(RegExp(r'-\d+$'), '')}-$i';
    }
    final days = n('days') ?? 0;
    final ends = days > 0 ? DateTime.now().add(Duration(days: days)) : null;
    return JobOut(t('این کد تخفیف ساخته بشه؟', 'Make this code?'), ask: JobAsk('$code · ${d(pc)}٪${ends == null ? '' : ' · ${t('تا ${d(days)} روز', 'for $days days')}'}', () async {
      final c = DiscountCode(code: code, percent: pc, expires: ends);
      site.discounts.add(c);
      store.saveSite();
      return JobDone(t('کد $code ساخته شد', 'Code $code is ready'), undo: () {
        site.discounts.remove(c);
        store.saveSite();
      });
    }));
  }

  // ───── orders ─────

  (Order?, JobOut?) _order({bool Function(Order o)? ok}) {
    final q = ProductFinder.digits(s('who'));
    if (q.isEmpty || RegExp(r'^(اون|این|همون|همین)').hasMatch(q)) {
      final o = store.orders.where((x) => x.id == JobMemory.lastOrder).firstOrNull ?? (chatId == null ? null : store.ordersOf(store.conversation(chatId!)?.customerId ?? '').firstOrNull);
      return o != null ? (o, null) : (null, JobOut(t('سفارش کی؟ اسم یا شماره‌ش رو بگو', 'Whose order? Say the name or number'), bad: true));
    }
    final no = int.tryParse(q.replaceAll(RegExp(r'\D'), ''));
    final byNo = no == null ? null : store.orders.where((o) => o.number == no).firstOrNull;
    if (byNo != null) {
      JobMemory.order(byNo.id);
      return (byNo, null);
    }
    final near = <(Order, double)>[];
    for (final o in store.sortedOrders) {
      final c = store.customer(o.customerId);
      var v = 0.0;
      for (final x in [c.name, c.nameEn, o.shipName]) {
        final l = _name(q, x);
        if (l > v) v = l;
      }
      if (v >= 0.7) near.add((o, v));
    }
    if (near.isEmpty) return (null, JobOut(t('سفارشی به اسم «${s('who')}» پیدا نکردم', 'No order for “${s('who')}”'), bad: true));
    // the ones this can be done to first, then the closest name, then the newest
    final can = ok == null ? near : near.where((x) => ok(x.$1)).toList();
    final l = can.isEmpty ? near : can;
    l.sort((x, y) => (x.$2 - y.$2).abs() > 0.08 ? y.$2.compareTo(x.$2) : y.$1.createdAt.compareTo(x.$1.createdAt));
    final people = {for (final x in l) if (x.$2 >= l.first.$2 - 0.05) x.$1.customerId};
    if (people.length > 1) {
      return (null, JobOut(t('سفارش کدوم؟', 'Whose order?'), chips: [for (final x in l.take(4)) ('${store.customer(x.$1.customerId).show(fa)} #${d(x.$1.number)}', _again('who', '${x.$1.number}'))], bad: true));
    }
    JobMemory.order(l.first.$1.id);
    // «نه، اون یکی»: their other order
    if (l.length > 1) {
      final last = JobMemory.last;
      if (last != null) JobMemory.did(last.$1, last.$2, [for (final x in l.skip(1).take(3)) (last.$1, {...last.$2, 'who': '${x.$1.number}'})]);
    }
    return (l.first.$1, null);
  }

  JobOut order(String id) {
    final (o, no) = _order(
        ok: switch (id) {
      'order_sent' => (o) => o.status == OrderStatus.paid || o.payBy == 'cod' && o.status == OrderStatus.pending,
      'order_delivered' => (o) => o.status == OrderStatus.shipped,
      'order_cancel' => (o) => o.status == OrderStatus.pending,
      _ => null,
    });
    if (o == null) return no!;
    final who = store.customer(o.customerId).show(fa);
    final head = t('سفارش #${d(o.number)} $who', 'Order #${o.number} · $who');
    if (id == 'order_open') return JobOut(t('باشه', 'OK'), target: 'order:${o.id}', open: (n) => n.push(CupertinoPageRoute<void>(builder: (_) => AppPagesOrder.build(o.id))));
    final (OrderStatus to, String q, String said) = switch (id) {
      'order_sent' => (OrderStatus.shipped, t('$head ارسال شد؟', '$head shipped?'), t('$head ارسال شد', '$head marked shipped')),
      'order_delivered' => (OrderStatus.delivered, t('$head تحویل شد؟', '$head delivered?'), t('$head تحویل شد', '$head delivered')),
      _ => (OrderStatus.canceled, t('$head لغو بشه؟', 'Cancel $head?'), t('$head لغو شد', '$head cancelled')),
    };
    if (o.status == to) return JobOut(t('همین الان هم «${to.label(true)}» هست', 'It’s already “${to.label(false)}”'));
    // money is only ever confirmed by hand
    if (id == 'order_sent' && o.status == OrderStatus.pending && o.payBy != 'cod') {
      return JobOut(t('پول این سفارش هنوز تأیید نشده؛ اول خودت تأییدش کن', 'This order isn’t paid yet — confirm the money first'), open: (n) => n.push(CupertinoPageRoute<void>(builder: (_) => AppPagesOrder.build(o.id))));
    }
    if (id == 'order_cancel' && o.status != OrderStatus.pending) return JobOut(t('این سفارش پرداخت شده؛ لغو و برگشت پولش با خودته', 'This one is paid — cancelling and refunding is yours to do'), open: (n) => n.push(CupertinoPageRoute<void>(builder: (_) => AppPagesOrder.build(o.id))));
    final code = ProductFinder.digits(s('code')).replaceAll(RegExp(r'[^A-Za-z0-9-]'), '');
    final before = o.status, track = o.tracking;
    return JobOut(q, ask: JobAsk([
      '${before.label(fa)} ← ${to.label(fa)}',
      if (id == 'order_sent') code.isEmpty ? t('بدون کد رهگیری', 'No tracking code') : t('کد رهگیری: ${d(code)}', 'Tracking: $code'),
      if (store.settings.orderNotify) t('به مشتری هم خبر داده می‌شه', 'The customer is told too'),
    ].join('\n'), () async {
      if (code.isNotEmpty) store.setTracking(o, code);
      store.setOrderStatus(o, to);
      return JobDone(said, undo: store.settings.orderNotify || id == 'order_cancel'
          ? null // the customer already heard it
          : () {
              store.setTracking(o, track);
              store.setOrderStatus(o, before);
            });
    }));
  }

  // ───── the smart seller (D5) ─────

  JobOut sellerOn() {
    final on = a['on'] == true;
    final back = on ? null : DateTime.tryParse(s('until'))?.toLocal();
    final set = store.settings;
    if (on && !set.salesReady && !set.salesAgent && store.products.where((p) => p.active && p.price > 0).isEmpty) {
      return JobOut(t('اول چند تا محصول با قیمت بذار تا فروشنده چیزی برای فروش داشته باشه', 'Add a few products with prices first'), bad: true);
    }
    if (set.salesAgent == on && back == null) return JobOut(on ? t('فروشنده همین الان روشنه', 'The seller is already on') : t('فروشنده همین الان خاموشه', 'The seller is already off'));
    return JobOut(
      on ? t('فروشنده روشن بشه؟', 'Turn the seller on?') : t('فروشنده خاموش بشه؟', 'Turn the seller off?'),
      ask: JobAsk(
          on
              ? t('از الان خودش جواب مشتری‌ها رو می‌ده', 'It answers customers from now')
              : back == null
                  ? t('تا خودت بگی خاموش می‌مونه؛ چت‌ها منتظر تو می‌مونن', 'Off until you say so; chats wait for you')
                  : t('تا ${StudioJobs.when(back, true)}، بعد خودش روشن می‌شه', 'Until ${StudioJobs.when(back, false)}, then it comes back'), () async {
        store.updateSettings((x) {
          x.salesAgent = on;
          x.salesOffUntil = on ? null : back;
        });
        SalesAgent.live(store);
        SalesAgent.syncPack(store, force: true);
        return JobDone(on ? t('فروشنده روشن شد', 'The seller is on') : t('فروشنده خاموش شد', 'The seller is off'), undo: () {
          store.updateSettings((x) {
            x.salesAgent = !on;
            x.salesOffUntil = null;
          });
          SalesAgent.live(store);
          SalesAgent.syncPack(store, force: true);
        });
      }),
    );
  }

  JobOut sellerOff() {
    final p = (n('percent') ?? 0).clamp(0, 15).toInt();
    final before = store.settings.salesMaxOff;
    if (before == p) return JobOut(p == 0 ? t('همین الان هم تخفیف نمی‌ده', 'It already gives no discount') : t('همین الان سقفش ${d(p)}٪ هست', 'It’s already $p%'));
    return JobOut(p == 0 ? t('فروشنده به هیچ‌کس تخفیف نده؟', 'No discounts from the seller?') : t('فروشنده تا ${d(p)}٪ تخفیف بده؟', 'Let it take up to $p% off?'),
        ask: JobAsk(t('سقف تخفیف: ${d(before)}٪ ← ${d(p)}٪', 'Limit: $before% → $p%'), () async {
          store.updateSettings((x) => x.salesMaxOff = p);
          SalesAgent.syncPack(store, force: true);
          return JobDone(p == 0 ? t('دیگه تخفیف نمی‌ده', 'No more discounts') : t('سقف تخفیف شد ${d(p)}٪', 'The limit is $p%'), undo: () => store.updateSettings((x) => x.salesMaxOff = before));
        }));
  }

  JobOut sellerReport() {
    final r = SellerReport.of(store, days: a['week'] == true ? 7 : 1);
    final when = a['week'] == true ? t('این هفته', 'This week') : t('امروز', 'Today');
    return JobOut(
      r.sold.isEmpty
          ? t('$when هنوز چیزی نفروخته؛ ${d(r.chats)} نفر رو جواب داده', '$when: no sale yet, ${r.chats} answered')
          : t('$when ${d(r.sold.length)} سفارش گرفته، ${money(r.amount, true)}', '$when: ${r.sold.length} orders, ${money(r.amount, false)}'),
      note: [
        if (r.waiting > 0) t('${d(r.waiting)} رسید منتظر توئه', '${r.waiting} receipts wait for you'),
        if (r.open > 0) t('${d(r.open)} خرید نیمه‌کاره', '${r.open} open sales'),
        if (r.asks > 0) t('${d(r.asks)} سؤال داره که جوابش رو فقط تو می‌دونی', '${r.asks} questions only you can answer'),
      ].join('\n'),
      chips: [(t('مرکز فروش', 'Sales centre'), 'job:seller_center:')],
      data: {'chats': r.chats, 'orders': r.sold.length, 'amount': r.amount, 'receipts_waiting': r.waiting, 'open': r.open},
    );
  }

  Conversation? _chat() {
    final q = s('who');
    if (q.isEmpty || RegExp(r'^(این|همین|اون|همون)').hasMatch(q)) return chatId == null ? null : store.conversation(chatId!);
    Conversation? best;
    var v = 0.0;
    for (final c in store.sortedConversations.where((c) => c.isPrivate)) {
      final cust = store.customer(c.customerId);
      for (final x in [cust.name, cust.nameEn, cust.handle ?? '']) {
        final l = _name(q, x);
        if (l > v + 0.02) {
          v = l;
          best = c;
        }
      }
    }
    return v >= 0.7 ? best : null;
  }

  JobOut owner(String who) {
    final c = _chat();
    if (c == null) return JobOut(t('چت کی؟ اسمش رو بگو', 'Whose chat? Say the name'), bad: true);
    final name = store.customer(c.customerId).show(fa);
    final before = c.aiOwner;
    if (who == 'ai' && !store.settings.salesAgent) return JobOut(t('فروشنده خاموشه؛ اول روشنش کن', 'The seller is off — turn it on first'), chips: [(t('روشنش کن', 'Turn it on'), 'job:seller_on:on=true')], bad: true);
    void go() {
      store.setAiOwner(c, who);
      AsstLog.add(who == 'me' ? t('چت $name با خودته', '$name’s chat is yours') : t('چت $name رفت برای فروشنده', '$name’s chat is the seller’s'), undo: () => store.setAiOwner(c, before));
    }

    // done when it's shown, never while it's only being thought about
    return JobOut(who == 'me' ? t('چت $name با خودته؛ فروشنده کاری نداره', '$name’s chat is yours; the seller stays out') : t('چت $name رو سپردم به فروشنده', '$name’s chat is the seller’s now'), open: (_) => go());
  }

  JobOut teach() {
    final f = s('fact');
    if (f.length < 4) return JobOut(t('چی یادش بدم؟', 'What should I teach it?'), bad: true);
    final (p, _) = _guess(f);
    return JobOut(t('به فروشنده یاد بدم؟', 'Teach the seller?'), ask: JobAsk('${s('question').isEmpty ? '' : '${s('question')}\n'}«$f»${p == null ? '' : '\n${t('درباره‌ی', 'About')} ${p.name}'}', () async {
      final before = [...store.settings.sellerAnswers];
      SalesAgent.learn(store, s('question'), f, pid: p?.id ?? '');
      SalesAgent.syncPack(store, force: true);
      return JobDone(t('یاد گرفت؛ از این به بعد همین رو می‌گه', 'Learnt — it will say this from now on'), undo: () => store.updateSettings((x) => x.sellerAnswers = before));
    }));
  }

  (SiteProduct?, double) _guess(String text) {
    final r = ProductFinder.rank([for (final p in store.products) FindItem(id: p.id, name: p.name, category: p.category)], [(text, 1.0)]);
    return r.isEmpty || r.first.$2 < 5 ? (null, 0) : (store.productById(r.first.$1.id), r.first.$2);
  }

  // ───── the shop's numbers (D4): only what's in the shop's own data, with where it comes from ─────

  JobOut why() {
    final span = a['month'] == true ? 30 : 7;
    final now = DateTime.now();
    List<Order> between(int from, int to) => store.orders.where((o) {
          final x = now.difference(o.paidAt ?? o.createdAt).inHours / 24;
          return o.status.isRevenue && x >= from && x < to;
        }).toList();
    final cur = between(0, span), old = between(span, span * 2);
    int sum(List<Order> l) => l.fold(0, (x, o) => x + (o.received > 0 ? o.received : 0));
    final a1 = sum(cur), a0 = sum(old);
    final name = span == 7 ? t('این ۷ روز', 'These 7 days') : t('این ۳۰ روز', 'These 30 days');
    if (cur.length + old.length < 4) {
      return JobOut(t('هنوز سفارش کافی برای مقایسه نیست (${d(cur.length + old.length)} تا)', 'Not enough orders to compare yet (${cur.length + old.length})'), data: {'orders_now': cur.length, 'orders_before': old.length});
    }
    int chats(int from, int to) => store.conversations.where((c) => c.messages.any((m) {
          final x = now.difference(m.at).inHours / 24;
          return m.sender == Sender.customer && x >= from && x < to;
        })).length;
    final c1 = chats(0, span), c0 = chats(span, span * 2);
    Map<String, int> by(List<Order> l) {
      final m = <String, int>{};
      for (final o in l) {
        for (final i in o.items) {
          m[i.name] = (m[i.name] ?? 0) + i.price * i.qty;
        }
      }
      return m;
    }

    final b1 = by(cur), b0 = by(old);
    final diff = {for (final k in {...b1.keys, ...b0.keys}) k: (b1[k] ?? 0) - (b0[k] ?? 0)}.entries.toList()..sort((x, y) => a1 < a0 ? x.value.compareTo(y.value) : y.value.compareTo(x.value));
    final gone = [for (final e in diff.take(3)) if (a1 < a0 && e.value < 0 && store.products.any((p) => p.name == e.key && !p.inStock)) e.key];
    final lines = [
      t('سفارش‌ها: ${d(old.length)} ← ${d(cur.length)}', 'Orders: ${old.length} → ${cur.length}'),
      if (old.isNotEmpty && cur.isNotEmpty) t('میانگین هر سفارش: ${money(a0 ~/ old.length, true)} ← ${money(a1 ~/ cur.length, true)}', 'Average order: ${money(a0 ~/ old.length, false)} → ${money(a1 ~/ cur.length, false)}'),
      if (c0 > 0) t('آدم‌هایی که پیام دادن: ${d(c0)} ← ${d(c1)}', 'People who wrote: $c0 → $c1'),
      if (diff.isNotEmpty && diff.first.value != 0) t('بیشترین فرق از «${diff.first.key}» اومده (${diff.first.value < 0 ? '−' : '+'}${money(diff.first.value.abs(), true)})', 'Most of it is “${diff.first.key}” (${money(diff.first.value, false)})'),
      if (gone.isNotEmpty) t('«${gone.join('»، «')}» تموم شده', '“${gone.join('”, “')}” is sold out'),
    ];
    final pct = a0 == 0 ? 0 : ((a1 - a0) * 100 / a0).round();
    return JobOut(
      pct == 0 ? t('$name تقریباً مثل قبلشه: ${money(a1, true)}', '$name are about the same: ${money(a1, false)}') : t('$name ${d(pct.abs())}٪ ${pct < 0 ? 'کمتر' : 'بیشتر'} از قبلشه: ${money(a0, true)} ← ${money(a1, true)}', '$name: ${pct.abs()}% ${pct < 0 ? 'less' : 'more'} than before'),
      note: '${lines.join('\n')}\n\n${t('از کجا فهمیدم: ${d(cur.length + old.length)} سفارش پرداخت‌شده‌ی همین برنامه', 'From: ${cur.length + old.length} paid orders in Inzo')}',
      chips: [(span == 7 ? t('ماه رو بگو', 'The month') : t('هفته رو بگو', 'The week'), 'job:sales_why:month=${span == 7}'), (t('کدوم رو دیگه نیارم؟', 'What not to restock?'), 'job:product_drop:')],
      data: {'now': a1, 'before': a0, 'orders_now': cur.length, 'orders_before': old.length, 'people_now': c1, 'people_before': c0, 'by_product_change': {for (final e in diff.take(5)) e.key: e.value}, 'sold_out': gone},
    );
  }

  JobOut bookAdd() {
    final amount = (a['amount'] as num?)?.toInt() ?? 0;
    if (amount <= 0) return JobOut(t('مبلغش چقدر بود؟', 'How much was it?'), bad: true);
    final income = a['income'] == true;
    final list = income ? BookCat.income : BookCat.out;
    final cat = list.firstWhere((c) => c.id == s('cat'), orElse: () => income ? list.first : list.last);
    final name = fa ? cat.fa : cat.en;
    return JobOut(income ? t('این درآمد رو بنویسم؟', 'Write this income?') : t('این خرج رو بنویسم؟', 'Write this expense?'),
        ask: JobAsk(['${money(amount, fa)} · $name', if (s('note').isNotEmpty) s('note'), t('تاریخ: امروز', 'Date: today')].join('\n'), () async {
          final e = BookEntry(id: Seed.id('bk'), k: income ? 'in' : 'out', amount: amount, cat: cat.id, note: s('note'), at: DateTime.now());
          store.saveBook(e);
          return JobDone(t('نوشتم: ${money(amount, true)} $name', 'Written: ${money(amount, false)} $name'), undo: () => store.removeBook(e));
        }));
  }

  JobOut bookMonth() {
    var m = JMonth.of(DateTime.now());
    if (((a['back'] as num?)?.toInt() ?? 0) > 0) m = m.before;
    final b = Books.of(store.orders, store.book, m.start, m.end), old = Books.of(store.orders, store.book, m.before.start, m.before.end);
    final name = t(m.name, 'Persian month ${m.month}');
    if (b.empty) return JobOut(t('تو $name هنوز چیزی ثبت نشده', 'Nothing is written for this month yet'));
    final missing = b.order.itemsNoCost;
    return JobOut(
      b.profit >= 0 ? t('سود $name: ${money(b.profit, true)}', 'Profit this month: ${money(b.profit, false)}') : t('$name ${money(-b.profit, true)} ضرر بوده', 'A loss of ${money(-b.profit, false)}'),
      note: [
        t('فروش: ${money(b.order.sales, true)}', 'Sales: ${money(b.order.sales, false)}'),
        t('خرج: ${money(b.expenses, true)}', 'Expenses: ${money(b.expenses, false)}'),
        if (!old.empty) t('سود ماه قبلش: ${money(old.profit, true)}', 'The month before: ${money(old.profit, false)}'),
        if (missing > 0) t('${d(missing)} قلم قیمت خرید نداره و سودش تو این عدد نیست', '$missing items have no purchase price and aren’t in it'),
      ].join('\n'),
      open: null,
      data: {'profit': b.profit, 'sales': b.order.sales, 'expenses': b.expenses, 'expenses_by': b.outBy, 'profit_before': old.empty ? null : old.profit, 'items_without_cost': missing},
      chips: [(t('طلب و بدهی', 'Debts'), 'job:book_debts:')],
    );
  }

  JobOut debts() {
    final x = Debts.of(store.orders, store.book, (id) => store.customer(id).show(fa));
    if (x.owed.isEmpty && x.owe.isEmpty) return JobOut(t('طلب و بدهی‌ای ثبت نشده', 'No debts are written'));
    String line(DebtRow r) => '• ${r.who.isEmpty ? '—' : r.who}: ${money(r.left, fa)}';
    return JobOut(
      t('طلبت ${money(x.owedSum, true)}، بدهیت ${money(x.oweSum, true)}', 'Owed to you ${money(x.owedSum, false)}, you owe ${money(x.oweSum, false)}'),
      note: [
        if (x.owed.isNotEmpty) ...[t('باید بگیری:', 'To get:'), ...x.owed.take(5).map(line)],
        if (x.owe.isNotEmpty) ...[t('باید بدی:', 'To pay:'), ...x.owe.take(5).map(line)],
      ].join('\n'),
      open: (n) => n.push(CupertinoPageRoute<void>(builder: (_) => AppPages.debts())),
      data: {'owed_to_shop': x.owedSum, 'shop_owes': x.oweSum, 'who_owes': {for (final r in x.owed.take(8)) r.who: r.left}},
    );
  }

  JobOut shipCost() {
    final amount = (a['amount'] as num?)?.toInt() ?? 0;
    final (o, no) = _order(ok: (o) => o.status.isRevenue);
    if (o == null) return no!;
    if (amount <= 0) return JobOut(t('هزینه‌ی ارسالش چقدر شد؟', 'What did it cost?'), bad: true);
    final was = o.shipCost;
    final head = t('سفارش #${d(o.number)} ${store.customer(o.customerId).show(true)}', 'Order #${o.number} · ${store.customer(o.customerId).show(false)}');
    return JobOut(t('هزینه‌ی ارسال $head رو بنویسم؟', 'Write the shipping cost of $head?'),
        ask: JobAsk('${was > 0 ? money(was, fa) : t('ننوشته', 'not written')} ← ${money(amount, fa)}', () async {
          store.setShipCost(o, amount);
          return JobDone(t('نوشتم: ارسال $head ${money(amount, true)}', 'Written: ${money(amount, false)}'), undo: () => store.setShipCost(o, was));
        }));
  }

  JobOut slow() {
    final now = DateTime.now();
    final sold = <String, int>{};
    var first = now;
    for (final o in store.orders.where((o) => o.status.isRevenue)) {
      if (o.createdAt.isBefore(first)) first = o.createdAt;
      if (now.difference(o.createdAt).inDays >= 60) continue;
      for (final i in o.items) {
        sold[i.productId] = (sold[i.productId] ?? 0) + i.qty;
      }
    }
    if (now.difference(first).inDays < 21) return JobOut(t('هنوز زوده؛ دست‌کم سه هفته فروش لازمه تا بشه گفت', 'Too early — at least three weeks of sales are needed'));
    final l = store.products.where((p) => p.active && p.totalStock > 0).toList()..sort((x, y) => (sold[x.id] ?? 0) != (sold[y.id] ?? 0) ? (sold[x.id] ?? 0) - (sold[y.id] ?? 0) : y.totalStock * y.price - x.totalStock * x.price);
    final bad = l.where((p) => (sold[p.id] ?? 0) == 0).take(5).toList();
    final show = bad.isEmpty ? l.take(3).toList() : bad;
    if (show.isEmpty) return JobOut(t('محصول موجودی نداری که نفروخته باشه', 'Nothing in stock is stuck'));
    return JobOut(bad.isEmpty ? t('همه یه فروشی داشتن؛ این‌ها از بقیه کمتر', 'Everything sold a little; these the least') : t('این‌ها تو ۶۰ روز هیچ فروشی نداشتن', 'These sold nothing in 60 days'),
        note: '${[for (final p in show) '${p.name}: ${t('فروش ${d(sold[p.id] ?? 0)}، مونده ${d(p.totalStock)} تا (${money(p.totalStock * (p.cost > 0 ? p.cost : p.price), true)})', 'sold ${sold[p.id] ?? 0}, ${p.totalStock} left')}'].join('\n')}\n\n${t('از کجا فهمیدم: سفارش‌های پرداخت‌شده‌ی ۶۰ روز گذشته', 'From: paid orders of the last 60 days')}',
        data: {'products': [for (final p in show) {'name': p.name, 'sold_60d': sold[p.id] ?? 0, 'left': p.totalStock}]});
  }

  JobOut top() {
    final m = <String, (int, int)>{};
    for (final o in store.orders.where((o) => o.status.isRevenue && DateTime.now().difference(o.createdAt).inDays < 30)) {
      for (final i in o.items) {
        final x = m[i.name] ?? (0, 0);
        m[i.name] = (x.$1 + i.qty, x.$2 + i.qty * i.price);
      }
    }
    if (m.isEmpty) return JobOut(t('تو ۳۰ روز گذشته فروشی ثبت نشده', 'No sales in the last 30 days'));
    final l = m.entries.toList()..sort((x, y) => y.value.$1 - x.value.$1);
    return JobOut(t('پرفروش‌ترینت «${l.first.key}» بوده: ${d(l.first.value.$1)} تا', 'Best seller: “${l.first.key}”, ${l.first.value.$1}'),
        note: [for (final e in l.skip(1).take(4)) '${e.key}: ${d(e.value.$1)} ${t('تا', '')} · ${money(e.value.$2, fa)}'].join('\n'), data: {'top_30d': {for (final e in l.take(6)) e.key: e.value.$1}});
  }

  // ───── chats ─────

  /// D3: «همون رو برای رضا هم بفرست».
  JobOut same() {
    final text = JobMemory.lastSent;
    if (text.isEmpty) return JobOut(t('پیامی که همین الان فرستاده باشی یادم نیست؛ متنش رو بگو', 'I don’t have a message you just sent — say the text'), bad: true);
    final c = _chat();
    if (c == null) return JobOut(t('«${s('who')}» رو پیدا نکردم', 'I couldn’t find “${s('who')}”'), bad: true);
    final name = store.customer(c.customerId).show(fa);
    return JobOut(t('برای $name هم بفرستم؟', 'Send it to $name too?'), ask: JobAsk(text, () async {
      store.send(c, text);
      return JobDone(t('برای $name هم رفت ✓', 'Sent to $name too ✓'));
    }, yes: 'بفرست', yesEn: 'Send'));
  }

  JobOut deleteChat() {
    final c = _chat();
    if (c == null) return JobOut(t('چت کی؟ اسمش رو بگو', 'Whose chat? Say the name'), bad: true);
    final name = store.customer(c.customerId).show(fa);
    return JobOut(t('چت $name حذف بشه؟', 'Delete $name’s chat?'),
        ask: JobAsk(t('برگشت نداره. اگه فقط جلوی چشم نباشه کافیه، آرشیوش کن.', 'This can’t be undone. If you only want it out of the way, archive it.'), () async {
          store.deleteConversation(c);
          return JobDone(t('چت $name حذف شد', '$name’s chat is deleted'));
        }, yes: 'آره، حذفش کن', yesEn: 'Yes, delete'),
        chips: [if (!c.archived) (t('آرشیوش کن', 'Archive it'), t('چت $name رو آرشیو کن', 'archive $name’s chat'))]);
  }

  JobOut customer() {
    final c = _chat();
    if (c == null) return JobOut(t('پروفایل کی؟', 'Whose page?'), bad: true);
    return JobOut(t('باشه', 'OK'), open: (n) => n.push(CupertinoPageRoute<void>(builder: (_) => CustomerDetailScreen(customerId: c.customerId, conversationId: c.id))));
  }
}

/// An order's page (kept apart: the detail screen uses the assistant too).
class AppPagesOrder {
  static Widget Function(String id) build = (_) => const SizedBox();
}

/// Is this chat one the social adapter can answer in? (used by the seller's centre)
bool socialLive(AppState store, Conversation c) {
  final a = store.hub.adapterFor(c.channel);
  return a is! SocialAdapter || a.isLive;
}

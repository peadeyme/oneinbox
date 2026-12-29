import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:inzo/ai/seller_report.dart';
import 'package:inzo/app_state.dart';
import 'package:inzo/assistant/brain.dart';
import 'package:inzo/assistant/companion.dart';
import 'package:inzo/assistant/did.dart';
import 'package:inzo/assistant/job_talk.dart';
import 'package:inzo/assistant/jobs.dart';
import 'package:inzo/assistant/nudge.dart';
import 'package:inzo/data.dart';
import 'package:inzo/media/text_scan.dart';
import 'package:inzo/receipt_check.dart';
import 'package:inzo/screens/receipt_review_screen.dart' show SlideToConfirm;
import 'package:inzo/store/site.dart';
import 'package:inzo/team.dart';

import 'commands_test.dart' as said;

/// C12 (24-12): the assistant's job table. What it says it can do, it really understands and does;
/// anything new the app can do needs a row (or a reason why not); what's by hand only stays so.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  bool product(String n) => n.contains('مانتو');
  final ctx = JobTalkCtx(product: product, lastJob: 'caption', captionFresh: true, sent: true, now: DateTime(2026, 12, 24, 15));
  final plain = JobTalkCtx(product: product, now: DateTime(2026, 12, 24, 15));

  test('every example on the help page is understood, and means its own job', () {
    final bad = <String>[];
    for (final j in AsstJobs.all) {
      if (j.tool == null && j.id != 'app_card' && j.id != 'app_account') continue; // the phone's own rules do these (commands_test)
      for (final s in j.say) {
        final h = JobTalk.one(s, ctx);
        if (h?.$1 != j.id) bad.add('«$s» → ${h?.$1} (want ${j.id})');
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('with what it needs', () {
    Map<String, dynamic>? a(String s, [JobTalkCtx? c]) => JobTalk.one(s, c ?? plain)?.$2;
    expect(a('قیمت مانتو کرم رو بکن ۹۰۰ تومن'), {'product': 'مانتو کرم', 'price': 900});
    expect(a('قیمت مانتو کرم رو بکن ۱٬۲۵۰٬۰۰۰ تومان')!['price'], 1250000);
    expect(a('مانتو کرم رو بذار یک میلیون و دویست')!['price'], 1200000);
    expect(a('قیمت مانتو کرم رو نهصد و پنجاه هزار تومن بکن')!['price'], 950000);
    expect(a('قیمتش رو بکن ۸۵۰ هزار تومن'), {'product': '', 'price': 850000});
    expect(a('سایز ۳۸ مانتو کرم تموم شد'), {'product': 'مانتو کرم', 'size': '38', 'n': 0});
    expect(a('موجودی مانتو کرم سایز ۴۰ رو بکن ۵'), {'product': 'مانتو کرم', 'size': '40', 'n': 5});
    expect(a('ده تا مانتو کرم سایز ۳۸ اضافه کن'), {'product': 'مانتو کرم', 'size': '38', 'add': 10});
    expect(a('سفارش مریم رو بزن ارسال شد، کد ۱۲۳۴۵۶۷۸'), {'who': 'مریم', 'code': '12345678'});
    expect(a('کد تخفیف ۲۰ درصدی بساز به اسم YALDA'), {'percent': 20, 'code': 'YALDA'});
    expect(a('به هیچ‌کس تخفیف نده'), {'percent': 0});
    expect(a('تا ۵ درصد تخفیف بده'), {'percent': 5});
    expect(a('فروشنده رو تا شب خاموش کن'), {'on': false, 'until': DateTime(2026, 12, 24, 21).toIso8601String()});
    expect(a('چت مریم رو خودم می‌گیرم'), {'who': 'مریم'});
    expect(a('یه کپشن برای مانتو کرم بنویس'), {'about': 'مانتو کرم'});
    expect(a('پیجمو آنالیز کن'), <String, dynamic>{});
    final dm = a('دایرکت هوشمند بذار برای پست جدید که شب می‌ذارم، هر کی نوشت قیمت');
    expect(dm!['word'], 'قیمت');
    // «شب» starts at six: a post at eight isn't missed
    expect(dm['from'], DateTime(2026, 12, 24, 18).toIso8601String());
    expect(a('برای ریلز بعدی دایرکت هوشمند بذار')!['kind'], 'reel');
    expect(a('برای آخرین پستم دایرکت هوشمند بذار')!['which'], 'last');
    expect(a('دایرکت هوشمند آخرین پست رو خاموش کن'), {'on': false, 'which': 'last'});
    expect(a('به فروشنده یاد بده مانتو کرم آب نمی‌ره')!['fact'], 'مانتو کرم آب نمی‌ره');
  });

  test('a scheduled post at another time (C7)', () {
    final now = DateTime(2026, 12, 24, 15);
    final c = JobTalkCtx(product: product, now: now);
    expect(JobTalk.one('پست زمان‌بندی‌شده رو بنداز برای فردا', c), isNotNull);
    expect(JobTalk.one('بندازش برای فردا', c)!.$2['day'], 'yes');
    expect(JobTalk.one('بندازش برای سه‌شنبه', c)!.$2['day'], 'yes');
    final h = JobTalk.one('بندازش برای شنبه ساعت ۹ شب', c)!;
    expect([h.$1, h.$2['at'], h.$2['day']], ['post_move', DateTime(2026, 12, 26, 21).toIso8601String(), null]);
    expect(JobTalk.one('یه پست بذار ساعت ۹ شب', c)?.$1, isNot('post_move'));
    expect(JobTalk.one('یه پست تو تلگرام هم ساعت ۹ شب بذار', c)?.$2['tg'], 'yes');
  });

  test('times said out loud', () {
    final n = DateTime(2026, 12, 24, 15); // a Thursday
    DateTime? p(String s) => JobTime.parse(s, now: n);
    expect(p('ساعت ۹ شب'), DateTime(2026, 12, 24, 21));
    expect(p('ساعت نه شب'), DateTime(2026, 12, 24, 21));
    expect(p('ساعت ۹'), DateTime(2026, 12, 24, 21));
    expect(p('فردا ساعت ۸ صبح'), DateTime(2026, 12, 25, 8));
    expect(p('امشب ساعت ۱۰ و نیم'), DateTime(2026, 12, 24, 22, 30));
    expect(p('نیم ساعت دیگه'), DateTime(2026, 12, 24, 15, 30));
    expect(p('دو ساعت دیگه'), DateTime(2026, 12, 24, 17));
    expect(p('سه‌شنبه عصر'), DateTime(2026, 12, 29, 18));
    expect(p('شنبه'), DateTime(2026, 12, 26, 9));
    expect(p('ساعت ۲ بعد از ظهر'), DateTime(2026, 12, 25, 14));
    expect(p('سلام خوبی'), isNull);
  });

  test('a whole plan in one sentence (C11), and two things joined by «و» that are one', () {
    final p = JobTalk.plan('یه کپشن برای مانتو کرم بنویس، ساعت ۹ شب بذارش، دایرکت هوشمندش رو هم روشن کن', plain)!;
    expect([for (final x in p) x.$1], ['caption', 'post_new', 'dm_next']);
    expect(p[1].$2['at'], DateTime(2026, 12, 24, 21).toIso8601String());
    expect(p[2].$2['from'], DateTime(2026, 12, 24, 21).toIso8601String());
    expect(JobTalk.plan('مانتو کرم رو بذار یک میلیون و دویست', plain), isNull);
    expect(JobTalk.plan('سلام خوبی و چه خبر', plain), isNull);
  });

  test('it never takes a sentence that was for something else', () {
    // the 450 ways of saying things in commands_test: chats, messages, tabs, buttons…
    const mine = {'رسید', 'فیش', 'سفارش', 'پروفایل', 'همگانی', 'انتظار'};
    final bad = <String>[];
    for (final (chat, xs) in [(false, said.onList), (true, said.inChat)]) {
      for (final (_, s, want) in xs) {
        final h = JobTalk.one(s, JobTalkCtx(product: product, inChat: chat, now: DateTime(2026, 12, 24, 15)));
        if (h != null && !mine.any(s.contains)) bad.add('«$s» → ${h.$1} (was $want)');
        if (JobTalk.plan(s, JobTalkCtx(product: product, inChat: chat)) != null) bad.add('«$s» → a plan');
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
    for (final s in ['براش بنویس قیمت مانتو رو بکن ۹۰۰', 'به سارا بگو سفارش مریم ارسال شد', 'بنویس کپشن قشنگی بود', 'به همه بگو تخفیف نده']) {
      expect(JobTalk.one(s, ctx), isNull, reason: s);
    }
  });

  // ───── nothing new without a row ─────

  test('everything the app can do has a row (or a reason)', () {
    final covered = {for (final j in AsstJobs.all) ...j.covers};
    Set<String> of(String file, String cls, RegExp re) {
      final s = File(file).readAsStringSync();
      return {for (final m in re.allMatches(s.substring(s.indexOf('class $cls')))) m[1]!};
    }

    // these only read, answer the app itself, or are parts of the ones above
    const inside = {
      'addSystemNote', 'addressRequestText', 'applyServerUser', 'applySynced', 'askedToPay', 'audit', 'blobArrived', 'botPhoto', 'botSay', 'campaignEligible', 'can', 'cancelHeld', 'cardLock', 'carrierName', 'checkHeld', 'closeDesktopChat', 'conversation',
      'customer', 'customerLang', 'dispose', 'ensureConversation', 'ensureCustomer', 'ensureSttModel', 'enterDemo', 'exitDemo', 'flushHeld', 'handToPeople', 'heldAnswers', 'holdMedia', 'importSiteOrder', 'inFolder', 'invoiceText', 'isConnected', 'isNewCustomer',
      'isPerson', 'liveTick', 'load', 'markSitePublished', 'mayDelete', 'needsYou', 'newCustomerConversation', 'notifyListeners', 'orderItemsText', 'paymentRequestText', 'personalize', 'receiptSeenBefore', 'receive', 'refreshAccount', 'refreshNotes',
      'refreshSocial', 'reservedOf', 'reservedTotal', 'resetDemo', 'sellerPaused', 'sendAuto', 'sendMode', 'sessionLost', 'setDraftProgress', 'setTeam', 'setTyping', 'shipFeeFor', 'spendAi', 'spendReply', 'syncApplied', 'syncWithServer',
      'telegramConnected', 'telegramIs', 'telegramResync', 'tgAutoOk', 'totalSpent', 'touch', 'tpl', 'tr', 'trackingText', 'trim', 'waitKey', 'whoSent', 'writeFaFor',
      // the page: reading, and what the ones above are made of
      'pf', 'status', 'conversations', 'pic', 'enrich', 'messages', 'attachmentUrl', 'lookup', 'tags', 'storyInsights', 'read', 'upload', 'events', 'recentComments', 'postComments', 'media', 'insights', 'publishLimit', 'automations', 'rulePeople', 'iceBreakers', 'welcome',
    };
    final has = {
      ...of('lib/app_state.dart', 'AppState extends ChangeNotifier', RegExp(r'^  (?:static )?(?:Future<[^=;{]*?>|void|bool|Order\??|String\??|int|Conversation\??|Customer) ([a-z]\w*)\(', multiLine: true)),
      ...of('lib/social/social_api.dart', 'SocialApi', RegExp(r'^  static (?:Future<.*?>+|\w+) (\w+)\(', multiLine: true)),
    };
    final missing = has.difference(covered).difference(inside);
    expect(missing, isEmpty, reason: 'new things the app can do: add a row to AsstJobs.all (what to say for it, does it need a yes, who may), or say here why not: $missing');
    // and a row doesn't stand for something that's gone
    expect(covered.difference(has), isEmpty, reason: 'rows for things the app no longer has');
  });

  test('money, passwords, the card, the account, members: by hand only', () {
    for (final id in ['money_ok', 'app_card', 'app_account']) {
      expect(AsstJobs.byId(id)!.needs, JobNeeds.hand, reason: id);
    }
    for (final j in AsstJobs.all) {
      if (j.covers.any({'publish', 'registerReceipt', 'deleteAccountAndData'}.contains)) expect(j.needs == JobNeeds.hand || j.id == 'post_new', isTrue, reason: j.id);
      if (j.needs == JobNeeds.hand) expect(j.why, isNotEmpty, reason: j.id);
    }
    // one tool for the model, every job in it, small enough to send with every question
    final t = AsstJobs.tool()['function'] as Map;
    final d = '${t['description']}';
    for (final j in AsstJobs.all.where((j) => j.tool != null)) {
      expect(d, contains('${j.id}('));
    }
    expect(d.length, lessThan(9000));
  });

  // ───── doing them ─────

  AppState shop() {
    final st = AppState();
    final now = DateTime.now();
    st.customers.add(Customer(id: 'u1', name: 'مریم احمدی', nameEn: 'Maryam', tint: 1, ink: 1, createdAt: now));
    st.customers.add(Customer(id: 'u2', name: 'رضا', nameEn: 'Reza', tint: 1, ink: 1, createdAt: now));
    for (final (id, u) in [('c1', 'u1'), ('c2', 'u2')]) {
      st.conversations.add(Conversation(id: id, customerId: u, channel: Channel.ig, messages: [Message(id: 'm$id', sender: Sender.customer, kind: MsgKind.text, text: 'قیمت مانتو کرم چنده؟', at: now.subtract(const Duration(hours: 4)))], unread: 1));
    }
    st.products.add(SiteProduct(id: 'p1', name: 'مانتو کرم', price: 850000, colors: [SiteColor('کرم', 1), SiteColor('مشکی', 2)], sizes: ['38', '40'], stock: {'کرم|38': 3, 'کرم|40': 2, 'مشکی|38': 1, 'مشکی|40': 0}));
    st.products.add(SiteProduct(id: 'p2', name: 'شال بافت', price: 420000, stock: {'|': 4}));
    JobMemory.clear();
    AsstLog.items.clear();
    return st;
  }

  Future<JobOut> run(AppState st, String s, {String? chat}) async {
    final h = JobTalk.one(s, JobTalkCtx(product: (n) => st.products.any((p) => p.name.split(' ').any(n.contains)), sent: JobMemory.lastSent.isNotEmpty))!;
    return AsstJobs.run(st, h.$1, h.$2, fa: true, chatId: chat);
  }

  test('a price: before → after, only after «آره», and back again (D1)', () async {
    final st = shop();
    final o = await run(st, 'قیمت مانتو کرم رو بکن ۹۰۰ تومن');
    expect(st.productById('p1')!.price, 850000);
    expect(o.ask!.preview, contains('۸۵۰٬۰۰۰'));
    expect(o.ask!.preview, contains('۹۰۰٬۰۰۰'));
    final d = await o.ask!.run();
    expect(st.productById('p1')!.price, 900000);
    d.undo!();
    expect(st.productById('p1')!.price, 850000);
    // very different: said before the yes
    expect((await run(st, 'قیمت مانتو کرم رو بکن ۹۰ هزار تومن')).ask!.preview, contains('⚠️'));
    // «قیمتش» is the one just talked about (D3)
    final o2 = await run(st, 'قیمتش رو بکن ۸۸۰ هزار تومن');
    expect(o2.say, contains('مانتو کرم'));
    // one that isn't there isn't guessed
    expect((await AsstJobs.run(st, 'product_price', {'product': 'دوچرخه', 'price': 5}, fa: true)).bad, isTrue);
  });

  test('stock, by size and by colour', () async {
    final st = shop();
    final p = st.productById('p1')!;
    final o = await run(st, 'سایز ۳۸ مانتو کرم تموم شد');
    await o.ask!.run();
    expect([p.stockOf('کرم', '38'), p.stockOf('مشکی', '38'), p.stockOf('کرم', '40')], [0, 0, 2]);
    // a number for more than one: which? (never spread over all of them)
    final q = await AsstJobs.run(st, 'product_stock', {'product': 'مانتو کرم', 'n': 5}, fa: true);
    expect(q.ask, isNull);
    expect(q.chips, isNotEmpty);
    final one = JobTalk.command(q.chips.first.$2)!;
    await (await AsstJobs.run(st, one.$1, one.$2, fa: true)).ask!.run();
    expect(p.stockOf('کرم', '38'), 5);
  });

  test('an order: sent with its code; unpaid isn’t sent; money only by hand', () async {
    final st = shop();
    final o = st.createOrder('u1', [OrderItem(productId: 'p1', name: 'مانتو کرم', nameEn: '', price: 850000, qty: 1, color: 'کرم', size: '40')]);
    var r = await run(st, 'سفارش مریم رو بزن ارسال شد کد ۱۲۳۴۵۶۷۸');
    expect(r.ask, isNull);
    expect(o.status, OrderStatus.pending);
    r = await run(st, 'پول مریم رسید تأییدش کن');
    expect(r.ask, isNull);
    expect(o.status, OrderStatus.pending, reason: 'never by the assistant');
    st.setOrderStatus(o, OrderStatus.paid);
    r = await run(st, 'سفارش مریم رو بزن ارسال شد کد ۱۲۳۴۵۶۷۸');
    await r.ask!.run();
    expect(o.status, OrderStatus.shipped);
    expect(o.tracking, '12345678');
  });

  test('the seller by voice (D5)', () async {
    final st = shop();
    var o = await run(st, 'فروشنده رو روشن کن');
    await o.ask!.run();
    expect(st.settings.salesAgent, isTrue);
    o = await run(st, 'فروشنده رو تا دو ساعت دیگه خاموش کن');
    await o.ask!.run();
    expect(st.settings.salesAgent, isFalse);
    expect(st.settings.salesOffUntil!.difference(DateTime.now()).inMinutes, inInclusiveRange(110, 121));
    st.updateSettings((s) => s.salesMaxOff = 10);
    o = await run(st, 'به هیچ‌کس تخفیف نده');
    await o.ask!.run();
    expect(st.settings.salesMaxOff, 0);
    // nothing happens while it's only being thought about
    o = await run(st, 'چت مریم رو خودم می‌گیرم');
    expect(st.conversation('c1')!.aiOwner, isNull);
    expect(o.open, isNotNull);
  });

  test('a member’s assistant does only what the member may', () async {
    final st = shop();
    st.setTeam(Team(me: 'm2', role: 'operator', perms: const [Perm.reply], ownerId: 'o1', members: const []));
    for (final s in ['قیمت مانتو کرم رو بکن ۹۰۰ تومن', 'سایز ۳۸ مانتو کرم تموم شد', 'به هیچ‌کس تخفیف نده', 'چرا فروش این هفته کمتره؟']) {
      final o = await run(st, s);
      expect(o.bad, isTrue, reason: s);
      expect(o.ask, isNull, reason: s);
    }
  });

  test('a plan: one yes, every step, stops where it can’t go on (D2)', () async {
    final st = shop();
    final o = await AsstJobs.steps(st, [
      {'job': 'product_price', 'args': {'product': 'مانتو کرم', 'price': '900000', 'made_up': 'x'}},
      {'job': 'product_active', 'args': {'product': 'شال بافت', 'on': false}},
      {'job': 'order_sent', 'args': {'who': 'کسی که نیست'}},
      {'job': 'seller_discount', 'args': {'percent': 5}},
    ], fa: true);
    expect(st.productById('p1')!.price, 850000);
    expect(o.ask!.preview.split('\n').length, 4);
    final d = await o.ask!.run();
    expect(st.productById('p1')!.price, 900000);
    expect(st.productById('p2')!.active, isFalse);
    expect(st.settings.salesMaxOff, 0, reason: 'after a step that failed, nothing more is done');
    expect(d.say, contains('همین‌جا نگه داشتم'));
    PlanRun.undoAll();
    expect([st.productById('p1')!.price, st.productById('p2')!.active], [850000, true]);
  });

  test('through the assistant itself: no AI needed, and «همون رو برای رضا هم»', () async {
    final st = shop();
    final t0 = DateTime.now();
    final (r, how) = await Companion.think(st, 'قیمت مانتو کرم رو بکن ۹۰۰ تومن', true);
    expect(how, 'action');
    expect(r.confirm, isNotNull);
    // V5: a simple command is answered in well under two seconds
    expect(DateTime.now().difference(t0).inMilliseconds, lessThan(1500));
    JobMemory.sent('سفارشتون فردا ارسال می‌شه');
    final (r2, _) = await Companion.think(st, 'همون رو برای رضا هم بفرست', true);
    expect(r2.confirm!.preview, 'سفارشتون فردا ارسال می‌شه');
    expect(r2.say, contains('رضا'));
    // a chat command still goes its own way
    final (r3, _) = await Companion.think(st, 'چت مریم رو باز کن', true);
    expect(r3.openConv, 'c1');
    expect(AsstReply.after, isEmpty);
  });

  test('real questions: only the shop’s own numbers (D4)', () async {
    final st = shop();
    expect((await run(st, 'چرا فروش این هفته کمتره؟')).say, contains('کافی'));
    Order sold(int daysAgo, String p, int price) {
      final o = Order(id: 'o$daysAgo$p${st.orders.length}', number: 100 + st.orders.length, customerId: 'u1', items: [OrderItem(productId: p, name: st.productById(p)!.name, nameEn: '', price: price, qty: 1, color: '', size: '')], status: OrderStatus.paid, createdAt: DateTime.now().subtract(Duration(days: daysAgo)));
      st.orders.add(o);
      return o;
    }

    for (final d in [8, 9, 10, 11]) {
      sold(d, 'p1', 850000);
    }
    sold(1, 'p2', 420000);
    final o = await run(st, 'چرا فروش این هفته کمتره؟');
    expect(o.say, contains('کمتر'));
    expect(o.note, contains('مانتو کرم'));
    expect(o.note, contains('از کجا فهمیدم'));
    sold(40, 'p2', 420000);
    final top = await run(st, 'پرفروش‌ترین محصولم چیه؟');
    expect(top.say, contains('مانتو کرم'));
  });

  // ───── the seller's side ─────

  test('a receipt: what matches and what doesn’t (L12)', () {
    final st = AppState();
    st.settings.cardNumber = '6037 9911 2233 4455';
    final info = parseReceipt(['انتقال وجه موفق', 'مبلغ ۸۵۰٬۰۰۰ تومان', 'کارت مقصد', '6037-99**-****-4455', 'تاریخ ۱۴۰۵/۱۰/۰۳', 'شماره پیگیری ۱۲۳۴۵۶۷۸']);
    expect(info.amount, 850000);
    expect(info.card, '4455');
    expect(info.date, DateTime(2026, 12, 24));
    expect(info.tracking, '12345678');
    final o = Order(id: 'x', number: 7, customerId: 'u', items: [OrderItem(productId: 'p', name: 'x', nameEn: 'x', price: 900000, qty: 1, color: '', size: '')], status: OrderStatus.pending, createdAt: DateTime(2026, 12, 24, 10))
      ..receiptAmount = 850000
      ..receiptCard = '1111'
      ..receiptDate = DateTime(2026, 12, 20)
      ..payRef = '12345678';
    final c = receiptChecks(st, o);
    expect([for (final x in c) x.$1], [false, false, false, true]);
    expect(c.first.$2, contains('۵۰٬۰۰۰'));
    o
      ..receiptAmount = 900000
      ..receiptCard = '4455'
      ..receiptDate = DateTime(2026, 12, 24);
    expect([for (final x in receiptChecks(st, o)) x.$1], [true, true, true, true]);
  });

  test('jalali days', () {
    expect(jalaliDate(1405, 1, 1), DateTime(2026, 3, 21));
    expect(jalaliDate(1403, 12, 30), DateTime(2025, 3, 20));
    expect(jalaliDate(1405, 13, 1), isNull);
  });

  test('ready or not (K9), and one word at the right time (D6)', () async {
    final st = AppState();
    expect(SellerReady.of(st).can, isFalse);
    st.products.add(SiteProduct(id: 'p1', name: 'مانتو', price: 850000, stock: {'|': 2}));
    st.settings.cardNumber = '6037991122334455';
    expect(SellerReady.of(st).can, isTrue);
    expect(SellerReady.of(st).score, inInclusiveRange(55, 75));
    expect(AsstNudge.pick(st), isNull);
    final o = Order(id: 'x', number: 7, customerId: 'u', items: const [], status: OrderStatus.pending, createdAt: DateTime.now().subtract(const Duration(hours: 5)))..receiptAt = DateTime.now().subtract(const Duration(hours: 2));
    st.orders.add(o);
    final n = AsstNudge.pick(st)!;
    expect(n.key, 'receipt:x');
    expect(await AsstNudge.due(n), DateTime.now().hour >= 9 && DateTime.now().hour < 23);
    await AsstNudge.said(n);
    expect(await AsstNudge.due(n), isFalse);
  });

  testWidgets('the slide needs to go all the way (K2)', (tester) async {
    var done = 0;
    await tester.pumpWidget(MaterialApp(home: AppScope(notifier: AppState(), child: Scaffold(body: Center(child: SizedBox(width: 320, child: SlideToConfirm(label: 'پول نشسته', onDone: () => done++)))))));
    await tester.drag(find.byType(SlideToConfirm), const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(done, 0);
    await tester.drag(find.byType(SlideToConfirm), const Offset(330, 0));
    await tester.pumpAndSettle();
    expect(done, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}

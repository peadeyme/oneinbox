import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inzo/app_state.dart';
import 'package:inzo/assistant/brain.dart';
import 'package:inzo/assistant/chat_ai.dart';
import 'package:inzo/assistant/help_screen.dart';
import 'package:inzo/assistant/jobs.dart';
import 'package:inzo/data.dart';
import 'package:inzo/sales_radar.dart';
import 'package:inzo/screens/assistant_screen.dart';
import 'package:inzo/screens/assistant_settings.dart';
import 'package:inzo/screens/contacts_screen.dart';
import 'package:inzo/screens/customer_detail_screen.dart';
import 'package:inzo/screens/onboarding_screen.dart';
import 'package:inzo/screens/privacy_screen.dart';
import 'package:inzo/screens/settings_screen.dart';
import 'package:inzo/screens/studio_screen.dart';
import 'package:inzo/screens/subscription_screen.dart';
import 'package:inzo/seed.dart';
import 'package:inzo/store/site.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 0.88.2 (27-12): personal mode has nothing of a shop, in what it shows and in what it does —
/// also on a phone that was a shop yesterday (its orders and products are still kept for a week).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  AppState me() {
    final st = AppState();
    final now = DateTime.now();
    st.customers.add(Customer(id: 'u1', name: 'سارا احمدی', nameEn: 'Sara Ahmadi', tint: 0xFFEEEEEE, ink: 0xFF111111, createdAt: now, tags: ['vip', 'friend'], address: 'تهران'));
    st.conversations.add(Conversation(id: 'tg:1', customerId: 'u1', channel: Channel.tg, unread: 1, messages: [
      Message(id: 'm1', sender: Sender.customer, kind: MsgKind.text, text: 'سلام خوبی؟', at: now.subtract(const Duration(minutes: 20))),
    ]));
    st.products.add(SiteProduct(id: 'p1', name: 'مانتو کرم', price: 850000, stock: {'|': 1}));
    st.orders.add(Order(id: 'o1', number: 1005, customerId: 'u1', items: [OrderItem(productId: 'p1', name: 'مانتو کرم', nameEn: 'Coat', price: 850000, qty: 1)], createdAt: now.subtract(const Duration(hours: 5)), status: OrderStatus.pending));
    st.quickReplies = Seed.starterReplies();
    st.settings
      ..personal = true
      ..modeChosen = true
      ..salesAgent = true
      ..storeName = 'بوتیک نمونه';
    return st;
  }

  // the words of a shop, in Persian
  final shop = RegExp('مشتری|سفارش|رسید (?:پرداخت|کارت|منتظر|بفرست)|رسیدها|فاکتور|انبار|محصول|خریدار|فروشنده|فروش|بوتیک نمونه|مانتو|دایرکت هوشمند');

  Future<List<String>> words(WidgetTester t, AppState st, Widget page) async {
    t.view.physicalSize = const Size(800, 6000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(AppScope(
      notifier: st,
      child: MaterialApp(
        locale: const Locale('fa'),
        supportedLocales: const [Locale('fa'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: page,
      ),
    ));
    await t.pump(const Duration(milliseconds: 600));
    while (t.takeException() != null) {} // (no plugins here; this looks at the words)
    final out = <String>[
      for (final w in t.widgetList<Text>(find.byType(Text))) w.data ?? w.textSpan?.toPlainText() ?? '',
      for (final w in t.widgetList<TextField>(find.byType(TextField))) ...[w.decoration?.hintText ?? '', w.controller?.text ?? ''],
    ];
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 25));
    while (t.takeException() != null) {}
    return out;
  }

  final pages = <String, Widget Function()>{
    'contacts': () => const ContactsScreen(),
    'a person': () => CustomerDetailScreen(customerId: 'u1'),
    'settings': () => SettingsScreen(),
    'studio': () => const StudioScreen(),
    'the assistant': () => const AssistantScreen(),
    'the assistant in the studio': () => const Scaffold(body: AssistantScreen(embedded: true)),
    'its settings': () => const VoiceAssistantPage(),
    'its help': () => const AssistantHelpScreen(),
    'subscription': () => SubscriptionScreen(),
    'folders': () => FoldersPage(),
    'quick replies': () => QuickRepliesScreen(),
    'media': () => MediaLibraryPage(),
    'connected apps': () => const ConnectedAppsPage(),
    'first steps': () => OnboardingScreen(),
    'privacy': () => const PrivacyCenter(),
  };
  for (final e in pages.entries) {
    testWidgets('no word of a shop: ${e.key}', (t) async {
      final l = await words(t, me(), e.value());
      expect(l, isNotEmpty);
      expect([for (final x in l) if (shop.hasMatch(x)) x], isEmpty);
    });
  }

  test('a new person gets the welcome from a shop, never in personal mode', () async {
    for (final personal in [false, true]) {
      final st = me()
        ..settings.personal = personal
        ..settings.salesAgent = false;
      expect(st.settings.welcomeOn, isTrue);
      final c = Conversation(id: 'x9', customerId: 'u1', channel: Channel.tg, messages: []);
      st.conversations.add(c);
      st.receive(c, Message(id: 'n1', sender: Sender.customer, kind: MsgKind.text, text: 'سلام', at: DateTime.now()));
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(c.messages.length, personal ? 1 : 2, reason: 'personal: $personal');
    }
  });

  test('today: who waits, not who owes', () {
    final r = SalesRadar(me());
    expect({for (final i in r.items) i.kind}, {RadarKind.waiting});
    expect(r.todaySales, 0);
  });

  test('the assistant: no job of a shop, said once and nothing opens', () async {
    final st = me();
    final ids = {for (final j in AsstJobs.allOf(true)) j.id};
    expect(ids.intersection({'product_price', 'order_sent', 'seller_on', 'chat_pay', 'campaign', 'dm_next', 'page_report', 'sales_why', 'app_card', 'money_ok', 'waitlist', 'week_plan'}), isEmpty);
    expect(ids.containsAll({'chat_open', 'chat_write', 'chat_remind', 'caption', 'post_new', 'app_go'}), isTrue);
    final tool = '${AsstJobs.tool(personal: true)}';
    expect(tool.contains('product_price'), isFalse);
    expect(tool.contains('smart seller'), isFalse);
    expect('${AsstJobs.tool()}'.contains('product_price'), isTrue);
    for (final id in ['product_price', 'money_ok', 'seller_report', 'campaign']) {
      final o = await AsstJobs.run(st, id, {'product': 'مانتو', 'price': 1}, fa: true);
      expect(o.say, AsstJobs.notHere(true), reason: id);
      expect(o.open, isNull, reason: id);
    }
    expect((await AsstJobs.plan(st, [('caption', {}), ('order_sent', {'who': 'سارا'})], fa: true)).say, AsstJobs.notHere(true));
    expect(st.products.first.price, 850000);
  });

  test('… and what it says and does with sentences', () {
    final st = me();
    AsstReply say(String s, {String? chat}) => AssistantBrain(st, chatId: chat, fa: true).handle(s);
    for (final s in ['فروش امروز چقدره؟', 'کی رسید فرستاده؟', 'رسیدها رو نشون بده', 'برو سفارش‌ها', 'چی تموم شده؟']) {
      final r = say(s);
      expect(r.say, AsstJobs.notHere(true), reason: s);
      expect(r.goTo, isNull, reason: s);
    }
    expect(say('براش فاکتور بزن', chat: 'tg:1').tool, isNull);
    final today = say('خلاصه امروز');
    expect([for (final i in today.items) i.title].any(shop.hasMatch), isFalse);
    // everything else goes on as it was
    expect(say('چت سارا رو باز کن').openConv, 'tg:1');
    expect(say('برو تنظیمات').goTo, 'settings');
  });

  test('a shop keeps all of it', () {
    final st = me()..settings.personal = false;
    expect(AsstJobs.allOf(false).length, AsstJobs.all.length);
    expect(AssistantBrain(st, fa: true).handle('فروش امروز چقدره؟').say, isNot(AsstJobs.notHere(true)));
    expect(SalesRadar(st).items.any((i) => i.kind == RadarKind.unpaid), isTrue);
    expect(st.readyReplies.length, st.quickReplies.length);
  });

  test('small things: tags, ready replies, the three answers', () {
    final st = me();
    expect(shownTags(st.customers.last.tags, true), ['friend']);
    expect(shownTags(st.customers.last.tags, false), ['vip', 'friend']);
    expect(tagIdeas(true).any(kTagLabels.containsKey), isFalse);
    expect(st.readyReplies, isEmpty, reason: 'price, shipping and size are a shop\'s');
    st.quickReplies.add(QuickReply(id: 'mine', shortcut: 'آدرس', text: 'خیابون ما'));
    expect([for (final q in st.readyReplies) q.id], ['mine']);
    expect(ChatAi.threeFor(st, st.conversations.last).contains('مشتری'), isFalse);
  });
}

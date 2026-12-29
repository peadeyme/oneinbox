import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:inzo/app_state.dart';
import 'package:inzo/assistant/brain.dart';
import 'package:inzo/assistant/companion.dart';
import 'package:inzo/assistant/companion_ui.dart';
import 'package:inzo/assistant/pointer.dart';
import 'package:inzo/data.dart';
import 'package:inzo/screens/chat_pieces.dart';
import 'package:inzo/screens/chat_screen.dart';
import 'package:inzo/screens/home_shell.dart';
import 'package:inzo/screens/settings_screen.dart';
import 'package:inzo/screens/assistant_settings.dart';
import 'package:inzo/ai/sales_agent.dart';
import 'package:inzo/screens/today_screen.dart';
import 'package:inzo/screens/contacts_screen.dart';
import 'package:inzo/screens/studio_screen.dart';
import 'package:inzo/screens/onboarding_screen.dart';
import 'package:inzo/screens/orders_screen.dart';
import 'package:inzo/screens/order_detail_screen.dart';
import 'package:inzo/screens/stock_screen.dart';
import 'package:inzo/screens/sales_screen.dart';
import 'package:inzo/screens/campaign_screen.dart';
import 'package:inzo/screens/customer_detail_screen.dart';
import 'package:inzo/screens/waitlist_screen.dart';
import 'package:inzo/screens/setup_screen.dart';
import 'package:inzo/screens/team_screen.dart';
import 'package:inzo/screens/health_screen.dart';
import 'package:inzo/screens/assistant_screen.dart';
import 'package:inzo/screens/templates_screen.dart';
import 'package:inzo/screens/subscription_screen.dart';
import 'package:inzo/screens/proxy_screen.dart';
import 'package:inzo/screens/receipt_review_screen.dart';
import 'package:inzo/screens/sales_center.dart';
import 'package:inzo/assistant/jobs.dart';
import 'package:inzo/assistant/help_screen.dart';
import 'package:inzo/assistant/practice.dart';
import 'package:inzo/social/caption_sheet.dart';
import 'package:inzo/books.dart';
import 'package:inzo/screens/books_screen.dart';
import 'package:inzo/screens/reports_screen.dart';
import 'package:inzo/social/my_page.dart';
import 'package:inzo/social/page_manager.dart';
import 'package:inzo/social/post_composer.dart';
import 'package:inzo/social/social_api.dart';
import 'package:inzo/store/site.dart';
import 'package:inzo/store/store_screens.dart';
import 'package:inzo/team.dart';
import 'package:inzo/net/net.dart';
import 'package:inzo/theme.dart';

/// Pictures of the real screens with made-up data (looked at before a build; not a pass/fail test).
Future<void> fonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      if (File(f).existsSync()) l.addFont(File(f).readAsBytes().then((b) => ByteData.view(b.buffer)));
    }
    await l.load();
  }

  final pub = File('pubspec.yaml').readAsStringSync();
  for (final m in RegExp(r'- family: (\S+)\n((?:\s+(?:fonts:|- asset: .*|weight: .*|style: .*)\n)+)').allMatches(pub)) {
    await load(m[1]!, [for (final a in RegExp(r'asset: (\S+)').allMatches(m[2]!)) a[1]!]);
  }
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? '';
  await load('MaterialIcons', ['$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
}

final _root = GlobalKey();

Future<void> shot(WidgetTester t, String name) async {
  await t.runAsync(() async {
    final b = _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1.5);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    Directory('build/shots').createSync(recursive: true);
    File('build/shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
  Object? e;
  while ((e = t.takeException()) != null) {
    // ignore: avoid_print
    print('PROBLEM in $name: ${e.toString().split('\n').first}');
  }
}

AppState shop() {
  final st = AppState();
  final now = DateTime.now();
  void add(String id, String name, Channel ch, List<(bool, String, int)> ms, {int unread = 0, bool special = false, String kind = 'private'}) {
    st.customers.add(Customer(id: 'u$id', name: name, nameEn: name, tint: 0xFFE8E2FF, ink: 0xFF4A3BC0, createdAt: now.subtract(const Duration(days: 60)))..special = special ? 'saved' : null);
    st.conversations.add(Conversation(id: id, customerId: 'u$id', channel: ch, unread: unread, messages: [
      for (final (i, m) in ms.indexed)
        Message(id: '$id$i', sender: m.$1 ? Sender.me : Sender.customer, kind: MsgKind.text, text: m.$2, at: now.subtract(Duration(minutes: m.$3))),
    ])..kind = kind);
  }

  add('a', 'مریم نمونه', Channel.ig, [(false, 'سلام وقتتون بخیر', 50), (false, 'مانتو مشکی سایز ۴۲ موجوده؟ قیمتش چنده؟', 44)], unread: 2);
  add('b', 'Sample Shop', Channel.tg, [(true, 'ارسال شد', 190), (false, 'Do you have this in blue? size M', 180)], unread: 1);
  add('c', 'رضا آزمایشی', Channel.ig, [(false, 'فاکتور رو بفرستید لطفا', 3000), (true, 'چشم، الان می‌فرستم', 2990)]);
  add('d', 'پیام‌های ذخیره‌شده', Channel.tg, [(true, 'لیست خرید', 500)], special: true, kind: 'saved');
  add('e', 'زهرا امتحانی', Channel.tg, [(false, 'ریلز', 60)]);
  add('f', 'علی مثال', Channel.tg, [(false, 'کی می‌رسه؟', 1500)], unread: 1);
  st.orders.add(Order(id: 'o1', number: 1005, customerId: 'uc', items: [OrderItem(productId: '', name: 'کیف چرم', nameEn: 'Leather bag', price: 1200000, qty: 1)], createdAt: now.subtract(const Duration(days: 2))));
  st.settings
    ..storeName = 'فروشگاه نمونه'
    ..cardNumber = '6037991122334455'
    ..cardHolder = 'نام نمونه';
  st.account = Account(phone: '09120000000', since: DateTime(2026, 5, 1));
  st.settings.setupHidden = true;
  return st;
}

void main() {
  setUpAll(fonts);

  Future<AppState> open(WidgetTester t, Widget page, {bool dark = false, Size size = const Size(390, 844), double text = 1, AppState? with_}) async {
    SharedPreferences.setMockInitialValues({'asst_hint_n': 9, 'vp_offered': true});
    C.dark = dark;
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    t.view.padding = const FakeViewPadding(top: 94, bottom: 68);
    addTearDown(t.view.reset);
    final st = with_ ?? shop();
    await t.pumpWidget(RepaintBoundary(
      key: _root,
      child: AppScope(
        notifier: st,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          locale: Locale(st.lang),
          supportedLocales: const [Locale('fa'), Locale('en')],
          localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
          navigatorKey: Companion.nav = GlobalKey<NavigatorState>(),
          home: page,
          builder: (context, child) => Directionality(
            textDirection: TextDirection.ltr,
            child: Stack(children: [
              MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
              const CompanionHud(),
              const Positioned.fill(child: AsstPointerLayer()),
            ]),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 120));
    }
    return st;
  }

  Future<void> settle(WidgetTester t, [int n = 8]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 25));
    InzoNet.I.stop();
    Object? e;
    while ((e = t.takeException()) != null) {
      // ignore: avoid_print
      print('PROBLEM at the end: ${e.toString().split('\n').first}');
    }
  }

  void pic(String name, Future<void> Function(WidgetTester t) body) => testWidgets(name, (t) async {
        final old = FlutterError.onError;
        FlutterError.onError = (d) {
          // ignore: avoid_print
          print('PROBLEM in $name: ${d.exceptionAsString().split('\n').first}');
        };
        try {
          await body(t);
          await end(t);
        } finally {
          FlutterError.onError = old;
        }
      });

  for (final dark in [false, true]) {
    final s = dark ? '-dark' : '';
    pic('list$s', (t) async {
      await open(t, HomeShell(), dark: dark);
      await shot(t, 'list$s');
    });
    pic('today$s', (t) async {
      await open(t, const TodayScreen(), dark: dark);
      await shot(t, 'today$s');
    });
    pic('chat$s', (t) async {
      await open(t, ChatScreen(conversationId: 'c'), dark: dark);
      await shot(t, 'chat$s');
      final st = AppScope.read(t.element(find.byType(ChatScreen)));
      previewPayment(t.element(find.byType(ChatScreen)), st.conversation('c')!, st.orders.first);
      await settle(t);
      await shot(t, 'payment$s');
    });
    pic('chatseller$s', (t) async {
      final st = shop();
      st.settings.salesAgent = true;
      await open(t, ChatScreen(conversationId: 'a'), dark: dark, with_: st);
      await shot(t, 'chat-seller$s');
      await t.tap(find.bySemanticsLabel(RegExp('هوش مصنوعی و ابزارها')).first, warnIfMissed: false);
      await settle(t);
      await shot(t, 'ai-sheet$s');
    });
    pic('settings$s', (t) async {
      await open(t, SettingsScreen(), dark: dark);
      await shot(t, 'settings$s');
      await t.enterText(find.byType(TextField).first, 'کارت');
      await settle(t);
      await shot(t, 'settings-search$s');
    });
  }

  // 0.88.2: the same phone in personal mode
  AppState personal() => shop()
    ..settings.personal = true
    ..settings.modeChosen = true
    ..settings.salesAgent = true;
  final mine = <String, Widget Function()>{
    'list': () => HomeShell(),
    'contacts': () => const ContactsScreen(),
    'person': () => CustomerDetailScreen(customerId: 'uc', conversationId: 'c'),
    'studio': () => const StudioScreen(),
    'settings': () => SettingsScreen(),
    'assistant': () => const AssistantScreen(),
    'voice': () => const VoiceAssistantPage(),
    'subscription': () => SubscriptionScreen(),
    'help': () => const AssistantHelpScreen(),
    'chat': () => ChatScreen(conversationId: 'c'),
  };
  for (final e in mine.entries) {
    pic('personal ${e.key}', (t) async {
      await open(t, e.value(), with_: personal());
      await shot(t, 'me-${e.key}');
    });
  }
  pic('personal sheet', (t) async {
    await open(t, ChatScreen(conversationId: 'c'), with_: personal());
    await t.tap(find.bySemanticsLabel(RegExp('هوش مصنوعی و ابزارها')).first, warnIfMissed: false);
    await settle(t);
    await shot(t, 'me-sheet');
  });
  pic('personal first steps', (t) async {
    final st = shop();
    await open(t, OnboardingScreen(), with_: st);
    for (final i in [0, 1, 2]) {
      await shot(t, 'me-first$i');
      if (i == 1) {
        await t.tap(find.text('شخصی').first, warnIfMissed: false);
        await settle(t, 3);
        await shot(t, 'me-first1-picked');
      }
      if (i < 2) {
        await t.tap(find.text('بعدی').first, warnIfMissed: false);
        await settle(t);
      }
    }
  });

  pic('big text, small phone', (t) async {
    await open(t, HomeShell(), size: const Size(340, 640), text: 1.35);
    await shot(t, 'list-small-big');
  });
  pic('today big', (t) async {
    await open(t, const TodayScreen(), size: const Size(340, 640), text: 1.35);
    await shot(t, 'today-small-big');
  });
  pic('chat big', (t) async {
    final st = shop();
    st.settings.salesAgent = true;
    await open(t, ChatScreen(conversationId: 'c'), size: const Size(340, 640), text: 1.35, with_: st);
    await shot(t, 'chat-small-big');
  });
  pic('more menu', (t) async {
    await open(t, HomeShell());
    await t.tap(find.byIcon(Icons.more_horiz_rounded).first);
    await settle(t);
    await shot(t, 'more');
  });
  pic('today end and list', (t) async {
    await open(t, const TodayScreen());
    await t.tap(find.byIcon(Icons.format_list_bulleted_rounded));
    await settle(t);
    await shot(t, 'today-list');
    await t.tap(find.byIcon(Icons.view_carousel_outlined));
    await settle(t);
    for (var i = 0; i < 8 && find.text('بعداً').evaluate().isNotEmpty; i++) {
      await t.tap(find.text('بعداً').first, warnIfMissed: false);
      await settle(t);
    }
    await shot(t, 'today-end');
  });
  pic('held', (t) async {
    final st = await open(t, ChatScreen(conversationId: 'c'));
    st.sendPaymentRequest(st.conversation('c')!, 1200000, order: st.orders.first);
    await settle(t);
    await shot(t, 'held');
    st.cancelHeld();
    await settle(t, 3);
  });
  final more = <String, Widget Function(AppState)>{
    'orders': (_) => OrdersScreen(),
    'order': (_) => OrderDetailScreen(orderId: 'o1'),
    'stock': (_) => const StockScreen(),
    'sales': (_) => SalesScreen(),
    'campaign': (_) => CampaignScreen(),
    'customer': (_) => CustomerDetailScreen(customerId: 'uc', conversationId: 'c'),
    'waitlist': (_) => WaitlistScreen(),
    'setup': (_) => const SetupScreen(),
    'team': (_) => const TeamScreen(),
    'support': (_) => const HealthScreen(),
    'assistant-page': (_) => const AssistantScreen(),
    'templates': (_) => const TemplatesScreen(),
    'subscription': (_) => SubscriptionScreen(),
    'proxy': (_) => const ProxyScreen(),
    'receipts': (_) => const ReceiptReviewScreen(),
    'apps': (_) => const ConnectedAppsPage(),
    'hub': (st) => AssistantHubPage(hours: () => const SizedBox()),
    'voice': (_) => const VoiceAssistantPage(),
    'try': (_) => const SellerTryPage(),
  };
  for (final e in more.entries) {
    pic(e.key, (t) async {
      final st = shop();
      await open(t, e.value(st), with_: st);
      await shot(t, 'p-${e.key}');
    });
  }
  for (final dark in [false, true]) {
    pic('seller settings $dark', (t) async {
      final st = shop();
      st.settings
        ..salesAgent = true
        ..salesBot = true
        ..cardNumber = dark ? '6037991122334455' : '';
      await open(t, const SellerSettingsPage(), size: const Size(390, 2600), dark: dark, with_: st);
      await shot(t, 'seller-settings${dark ? '-dark' : ''}');
    });
  }
  // 0.86: the sales centre, receipts, what it remembers, practice, the caption sheet, the keys
  AppState selling() {
    final st = shop();
    final now = DateTime.now();
    st.settings
      ..salesAgent = true
      ..salesPair = true;
    st.site = StoreSite(mode: 'built', name: 'فروشگاه نمونه', subdomain: 'sample', category: '')..products.addAll([
          SiteProduct(id: 'p1', name: 'مانتو کتان کرم', price: 1250000, sizes: ['38', '40'], stock: {'|38': 3, '|40': 2}),
          SiteProduct(id: 'p2', name: 'شال نخی', price: 390000, stock: {'': 12}),
        ]);
    OrderItem i() => OrderItem(productId: 'p1', name: 'مانتو کتان کرم', nameEn: 'Coat', price: 1250000, qty: 1, size: '38');
    st.orders.addAll([
      Order(id: 'o9', number: 1009, customerId: 'ue', items: [i()], createdAt: now.subtract(const Duration(hours: 1)))
        ..by = 'ai'
        ..receiptAmount = 1000000
        ..receiptDate = now.subtract(const Duration(hours: 1))
        ..receiptCard = '1111'
        ..receiptAt = now,
      Order(id: 'o8', number: 1008, customerId: 'uf', items: [i()], createdAt: now.subtract(const Duration(hours: 3)))
        ..by = 'ai'
        ..dueNow = 375000,
      Order(id: 'o7', number: 1007, customerId: 'uc', items: [i()], createdAt: now.subtract(const Duration(hours: 5)), status: OrderStatus.paid, paidAt: now)..by = 'ai',
    ]);
    st.customers.firstWhere((c) => c.id == 'ua').memory = {'size': '۳۸', 'color': 'کرم', 'taste': 'ساده و گشاد'};
    st.conversation('a')!.messages.add(Message(id: 'ax', sender: Sender.bot, kind: MsgKind.text, text: 'بله، مانتو کتان کرم سایز ۳۸ موجوده؛ ۱٬۲۵۰٬۰۰۰ تومن 🌸', at: now.subtract(const Duration(minutes: 40)))
      ..used = ['مانتو کتان کرم']);
    st.team = Team(me: 'o1', role: 'owner', perms: const [], ownerId: 'o1', members: [
      TeamMember(id: 'm1', name: 'همکار یک', role: 'operator', perms: const ['reply', 'allChats', 'orders']),
      TeamMember(id: 'm2', name: 'همکار دو', role: 'admin', perms: const []),
      TeamMember(id: 'm3', name: 'همکار سه', role: 'content', perms: const ['publish', 'automation'], status: 'invited'),
    ]);
    return st;
  }

  final now86 = <String, Widget Function(AppState)>{
    'center': (_) => const SalesCenterPage(),
    'answers': (_) => const SellerAnswersPage(),
    'week': (_) => const SellerWeekPage(),
    'ready': (_) => const SellerSetupPage(),
    'receipts': (_) => const ReceiptReviewScreen(),
    'customer': (_) => CustomerDetailScreen(customerId: 'ua', conversationId: 'a'),
    'chat': (_) => ChatScreen(conversationId: 'a'),
    'team': (_) => const TeamScreen(),
    'practice': (_) => const PracticePage(),
    'learnt': (_) => const LearntWordsPage(),
    'help': (_) => const AssistantHelpScreen(),
    'assistant': (_) => const AssistantScreen(),
    'composer': (_) => const PostComposerScreen(caption: 'مانتو کتان کرم، سبک و خنک برای هر روز.'),
    'pay': (_) => const StorePaymentScreen(),
  };
  for (final e in now86.entries) {
    for (final (tag, dark, size, text) in [('', false, const Size(390, 844), 1.0), ('-dark', true, const Size(390, 844), 1.0), ('-big', false, const Size(360, 640), 1.4)]) {
      pic('n-${e.key}$tag', (t) async {
        final st = selling();
        await open(t, e.value(st), with_: st, dark: dark, size: size, text: text);
        await shot(t, 'n-${e.key}$tag');
      });
    }
  }
  // E8: Studio › دستیار and the caption box with the keyboard open: nothing empty above the keys
  for (final (tag, size) in const [('', Size(390, 844)), ('-small', Size(360, 640))]) {
    pic('n-keyboard$tag', (t) async {
      final st = selling();
      await open(t, HomeShell(), with_: st, size: size);
      await t.tap(find.text('استودیو').last, warnIfMissed: false);
      await settle(t);
      await t.tap(find.text('دستیار').last, warnIfMissed: false);
      await settle(t);
      t.view.viewInsets = const FakeViewPadding(bottom: 300 * 2);
      await settle(t);
      await shot(t, 'n-keyboard$tag');
      t.view.viewInsets = FakeViewPadding.zero;
      await t.tap(find.text('انتشار').first, warnIfMissed: false);
      await settle(t);
      t.view.viewInsets = const FakeViewPadding(bottom: 300 * 2);
      await settle(t);
      await shot(t, 'n-keyboard-post$tag');
      t.view.viewInsets = FakeViewPadding.zero;
      await settle(t);
    });
  }
  for (final dark in [false, true]) {
    pic('n-sheets $dark', (t) async {
      final st = selling();
      await open(t, const AssistantScreen(), with_: st, dark: dark);
      final x = t.element(find.byType(AssistantScreen));
      CaptionSheet.open(x);
      await settle(t);
      await shot(t, 'n-caption${dark ? '-dark' : ''}');
    });
    pic('n-states $dark', (t) async {
      final st = selling();
      await open(t, HomeShell(), with_: st, dark: dark);
      final c = Companion.I;
      final d = dark ? '-dark' : '';
      c.on = true;
      AsstPointer.I.show(const Size(390, 844));
      c.phase = CompanionPhase.listening;
      c.notifyListeners();
      await settle(t);
      await shot(t, 'n-listen$d');
      c.phase = CompanionPhase.thinking;
      c.notifyListeners();
      await settle(t);
      await shot(t, 'n-think$d');
      c.phase = CompanionPhase.listening;
      PlanRun.start(['کپشن برای مانتو کرم', 'پست · امشب ساعت ۹', 'دایرکت هوشمند']);
      PlanRun.step(true);
      await settle(t);
      await shot(t, 'n-plan$d');
      PlanRun.I.value = null;
      c.card = CompanionCard(title: 'قیمت مانتو کتان کرم عوض بشه؟', sub: '۱٬۲۵۰٬۰۰۰ ← ۹۰۰٬۰۰۰ تومان', onYes: () async => '', chips: const [('فقط سایز ۳۸', 'x')], fa: true);
      c.notifyListeners();
      await settle(t);
      await shot(t, 'n-yes$d');
      c.card = null;
      c.on = false;
      AsstPointer.I.hide();
      c.notifyListeners();
    });
  }
  pic('open sales', (t) async {
    final st = shop();
    st.settings.salesAgent = true;
    OrderItem i() => OrderItem(productId: '', name: 'مانتو', nameEn: 'Coat', price: 900000, qty: 1);
    SalesAgent.drafts['a'] = SaleDraft([i()], '', 0, 0);
    st.orders.add(Order(id: 'o9', number: 1009, customerId: 'ue', items: [i()], createdAt: DateTime.now())
      ..by = 'ai'
      ..receiptAt = DateTime.now());
    st.orders.add(Order(id: 'o8', number: 1008, customerId: 'uf', items: [i()], createdAt: DateTime.now())
      ..by = 'ai'
      ..dueNow = 270000);
    await open(t, const OpenSalesPage(), with_: st);
    await shot(t, 'open-sales');
    await open(t, ChatScreen(conversationId: 'a'), with_: st);
    await shot(t, 'chat-stage');
    SalesAgent.drafts.clear();
  });
  pic('create order', (t) async {
    await open(t, ChatScreen(conversationId: 'a'));
    showCreateOrderSheet(t.element(find.byType(ChatScreen)), 'ua');
    await settle(t);
    await shot(t, 'p-neworder');
  });
  pic('tabs', (t) async {
    await open(t, HomeShell());
    for (final (i, n) in const ['مخاطبین', 'استودیو', 'تنظیمات'].indexed) {
      await t.tap(find.text(n).last, warnIfMissed: false);
      await settle(t);
      await shot(t, 'p-tab$i');
    }
  });
  pic('english', (t) async {
    final st = shop();
    st.setLang('en');
    await open(t, HomeShell(), with_: st);
    await shot(t, 'en-list');
  });
  pic('english chat', (t) async {
    final st = shop();
    st.setLang('en');
    st.settings.salesAgent = true;
    await open(t, ChatScreen(conversationId: 'c'), with_: st);
    await shot(t, 'en-chat');
  });
  pic('english today', (t) async {
    final st = shop();
    st.setLang('en');
    await open(t, const TodayScreen(), with_: st);
    await shot(t, 'en-today');
  });

  pic('assistant', (t) async {
    await open(t, HomeShell());
    final c = Companion.I;
    c.on = true;
    c.phase = CompanionPhase.listening;
    AsstPointer.I.show(const Size(390, 844));
    c.tell('یادآوری رفت', ms: 60000, done: true);
    await settle(t);
    await shot(t, 'asst-done');
    c.clearSaid();
    c.card = CompanionCard(title: 'کدوم؟ بگو «اولی، دومی…» یا بزن روش', pick: true, items: const [
      AsstItem(title: 'مریم نمونه', subtitle: 'اینستاگرام', convId: 'a'),
      AsstItem(title: 'علی مثال', subtitle: 'تلگرام', convId: 'f'),
    ]);
    c.notifyListeners();
    await settle(t);
    await shot(t, 'asst-which');
    c.card = null;
    c.on = false;
    AsstPointer.I.hide();
    c.offUntil = DateTime.now().add(const Duration(minutes: 5));
    c.notifyListeners();
    await settle(t);
    await shot(t, 'asst-off');
    c.offUntil = null;
  });

  // ───── 0.89: accounts, the page, the smart DM ─────
  AppState money() {
    final st = shop();
    final now = DateTime.now();
    DateTime ago(int d) => now.subtract(Duration(days: d));
    st.looseProducts = [SiteProduct(id: 'p1', name: 'مانتو کتان', price: 1450000, cost: 800000), SiteProduct(id: 'p2', name: 'کیف چرم', price: 1200000)];
    for (final p in st.looseProducts) {
      st.setStock(p, '', '', 7);
    }
    st.orders = [
      Order(id: 'm1', number: 1010, customerId: 'ua', items: [OrderItem(productId: 'p1', name: 'مانتو کتان', nameEn: 'Coat', price: 1450000, qty: 2, cost: 800000)], status: OrderStatus.shipped, createdAt: ago(1), paidAt: ago(1), shipFee: 85000)..shipCost = 72000,
      Order(id: 'm2', number: 1011, customerId: 'uc', items: [OrderItem(productId: 'p2', name: 'کیف چرم', nameEn: 'Bag', price: 1200000, qty: 1)], status: OrderStatus.paid, createdAt: now, paidAt: now)..dueNow = 300000,
      Order(id: 'm3', number: 1012, customerId: 'uf', items: [OrderItem(productId: 'p1', name: 'مانتو کتان', nameEn: 'Coat', price: 1450000, qty: 1, cost: 800000)], status: OrderStatus.canceled, createdAt: ago(1), paidAt: ago(1))..canceledAt = now.add(const Duration(minutes: 1)),
    ];
    st.book = [
      BookEntry(id: 'x1', k: 'out', amount: 900000, cat: 'ads', who: 'بلاگر نمونه', at: ago(1)),
      BookEntry(id: 'x2', k: 'out', amount: 350000, cat: 'pack', at: now, note: 'پاکت و چسب'),
      BookEntry(id: 'x3', k: 'out', amount: 4000000, cat: 'goods', at: now, who: 'تولیدی نمونه', goods: [GoodsLine(pid: 'p1', name: 'مانتو کتان', qty: 5, cost: 800000)]),
      BookEntry(id: 'x4', k: 'owe', amount: 2500000, cat: 'goods', who: 'تولیدی نمونه', at: now, due: now),
    ];
    return st;
  }

  for (final dark in [false, true]) {
    pic('books ${dark ? 'dark' : ''}', (t) async {
      await open(t, const BooksScreen(), with_: money(), dark: dark, size: const Size(390, 1900));
      await settle(t);
      await shot(t, 'k-books${dark ? '-dark' : ''}');
    });
  }
  pic('books small', (t) async {
    await open(t, SalesScreen(), with_: money(), size: const Size(360, 720), text: 1.25);
    await t.tap(find.text('حساب‌وکتاب').last, warnIfMissed: false);
    await settle(t);
    await shot(t, 'k-sales-small');
  });
  pic('debts', (t) async {
    await open(t, const DebtsScreen(), with_: money());
    await settle(t);
    await shot(t, 'k-debts');
  });
  pic('expense', (t) async {
    await open(t, const BooksScreen(), with_: money());
    editEntry(t.element(find.byType(BooksScreen)));
    await settle(t);
    await shot(t, 'k-expense');
  });
  pic('goods in', (t) async {
    await open(t, GoodsInScreen(product: SiteProduct(id: 'p1', name: 'مانتو کتان', price: 1450000, cost: 800000, sizes: ['38', '40'])), with_: money());
    await settle(t);
    await shot(t, 'k-goods');
  });
  for (final (id, n) in const [('m1', 'paid'), ('m2', 'deposit'), ('m3', 'canceled')]) {
    pic('order $n', (t) async {
      await open(t, OrderDetailScreen(orderId: id), with_: money(), size: const Size(390, 1500));
      await settle(t);
      await shot(t, 'k-order-$n');
    });
  }
  pic('return', (t) async {
    await open(t, OrderDetailScreen(orderId: 'm1'), with_: money(), size: const Size(390, 1500));
    await t.tap(find.text('ثبت مرجوعی یا برگشت پول'), warnIfMissed: false);
    await settle(t);
    await shot(t, 'k-return');
  });
  pic('reports', (t) async {
    await open(t, ReportsScreen(), with_: money(), size: const Size(390, 1900));
    await settle(t);
    await settle(t);
    await shot(t, 'k-reports');
  });
  pic('page', (t) async {
    MyPageScreen.shown = true;
    final now = DateTime.now();
    SocialMedia p(int i, String type, String cap, int likes, int comments, {int saves = 0, int shares = 0}) =>
        SocialMedia(id: 'm$i', type: type, caption: cap, likes: likes, comments: comments, views: likes * 11, saves: saves, shares: shares, at: now.subtract(Duration(days: i * 3)));
    SocialApi.lastMedia = SocialMediaList([p(0, 'reel', 'مانتو کتان تازه رسید', 320, 41, saves: 60, shares: 22), p(1, 'post', 'راهنمای سایز', 90, 6, saves: 30), p(2, 'reel', 'پشت صحنه‌ی بسته‌بندی', 210, 12), p(3, 'post', 'تخفیف آخر هفته', 70, 3), p(4, 'post', 'کیف چرم', 60, 9), p(5, 'post', 'ست پاییزه', 50, 2)], const [], 'sample.shop', followers: 4120);
    SocialApi.lastAutos = [Automation(id: 'r1', postId: 'm0', dms: ['x'], stats: const {'sent': 31, 'people': 30, 'failed': 2})];
    await open(t, const MyPageScreen(), with_: money(), size: const Size(390, 1900));
    await settle(t);
    await shot(t, 'k-page');
    MyPageScreen.shown = false;
  });
  pic('smart dm', (t) async {
    await open(t, AutomationEditor(initial: Automation(id: 'r1', name: 'قیمت مانتو', postId: 'm0', postTitle: 'مانتو کتان تازه رسید', keywords: ['قیمت', 'چنده'], exclude: ['مرسی'], replies: ['دایرکتت رو چک کن 💌'], dms: ['سلام {{first_name}} 👋 قیمت این مانتو ۱٬۴۵۰٬۰۰۰ تومنه'], cardTitle: 'مانتو کتان', cardSub: '۱٬۴۵۰٬۰۰۰ تومان · موجود', pid: 'p1', buttonTitle: 'خرید', buttonUrl: 'https://x.ir', followersOnly: true, stats: const {'triggered': 40, 'sent': 31, 'people': 30, 'failed': 2, 'clicks': 9})),
        with_: money(), size: const Size(390, 3300));
    await settle(t);
    await shot(t, 'k-dm');
  });
}

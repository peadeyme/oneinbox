import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:inzo/app_state.dart';
import 'package:inzo/assistant/chat_ai.dart';
import 'package:inzo/assistant/pointer.dart';
import 'package:inzo/data.dart';
import 'package:inzo/digits.dart';
import 'package:inzo/msg_text.dart';
import 'package:inzo/sales_radar.dart';
import 'package:inzo/screens/inbox_screen.dart' show searchKey;
import 'package:inzo/screens/today_screen.dart';
import 'package:inzo/widgets.dart';

/// 0.82 (22-12): the rules behind the fixes from the phone test and the 200-path walk.
void main() {
  TextEditingValue v(String s) => TextEditingValue(text: s, selection: TextSelection.collapsed(offset: s.length));

  test('number boxes take Persian and Arabic digits', () {
    const f = NumberInput(max: 16);
    expect(f.formatEditUpdate(v(''), v('۶۰۳۷')).text, '6037');
    expect(f.formatEditUpdate(v(''), v('٦٠٣٧ 9911-۲۲')).text, '6037991122');
    expect(f.formatEditUpdate(v(''), v('۱' * 20)).text.length, 16);
    expect(const LatinDigits().formatEditUpdate(v(''), v('AB۱۲')).text, 'AB12');
  });

  test('a greeting uses a name only when it is one', () {
    expect(Customer.greetName('سارا احمدی'), 'سارا');
    expect(Customer.greetName('خانم مریم کریمی'), 'مریم');
    expect(Customer.greetName('Ms Ziba N'), 'Ziba');
    for (final x in ['پیام‌های ذخیره‌شده', 'Saved Messages', 'گالری نمونه | کیف و کفش', 'demo__shop1', '✨', 'R', 'Ms', '', 'فروشگاه سارا', 'user123']) {
      expect(Customer.greetName(x), '', reason: x);
    }
  });

  test('a campaign without a name has no «سلام  جان»', () {
    expect(AppState.personalize('سلام {نام} جان، حراج شروع شد', ''), 'سلام، حراج شروع شد');
    expect(AppState.personalize('سلام {نام} جان، حراج', 'سارا'), 'سلام سارا جان، حراج');
  });

  test('search: ي/ك, digits and half-spaces are the same', () {
    expect(searchKey('علي كريمي'), searchKey('علی کریمی'));
    expect(searchKey('سفارش ۱۰۰۵'), 'سفارش 1005');
    expect(searchKey('می‌خوام'), 'می خوام');
  });

  test('a deposit: only that much is due; on delivery: nothing yet', () {
    final o = Order(id: 'x', number: 1, customerId: 'c', items: [OrderItem(productId: '', name: 'm', nameEn: 'm', price: 1000000, qty: 1)], createdAt: DateTime.now());
    expect(o.due, 1000000);
    expect(o.isDeposit, false);
    o.dueNow = 300000;
    expect(o.due, 300000);
    expect(o.isDeposit, true);
    final back = Order.fromJson(o.toJson());
    expect(back.due, 300000);
    o.payBy = 'cod';
    expect(o.due, 0);
  });

  test('an order number is not a hashtag', () {
    expect(detectLinks('سفارش #۱۰۰۵ به مبلغ'), isEmpty);
    expect(detectLinks('order #1005'), isEmpty);
    expect(detectLinks('ببین #مانتو').single.type, 'hashtag');
  });

  test('three replies are read however the model numbers them', () {
    expect(ChatAi.split3('1| سلام، موجوده.\n2| سلام عزیزم 🌸\n3| بله'), ['سلام، موجوده.', 'سلام عزیزم 🌸', 'بله']);
    expect(ChatAi.split3('۱) یک جواب\n۲) دو جواب\n۳) سه جواب'), ['یک جواب', 'دو جواب', 'سه جواب']);
    expect(ChatAi.split3('سلام، بله موجوده'), ['سلام، بله موجوده']);
  });

  Future<AppState> shop() async {
    SharedPreferences.setMockInitialValues({});
    final st = AppState();
    final now = DateTime.now();
    for (var i = 0; i < 19; i++) {
      st.customers.add(Customer(id: 'u$i', name: 'مشتری شماره $i', nameEn: 'Customer $i', tint: 0xFFEEEEEE, ink: 0xFF111111, createdAt: now));
      st.conversations.add(Conversation(id: 'c$i', customerId: 'u$i', channel: Channel.tg, unread: 1, messages: [
        Message(id: 'm$i', sender: Sender.customer, kind: MsgKind.text, text: 'قیمتش چنده؟', at: now.subtract(Duration(minutes: 5 + i))),
      ]));
    }
    st.customers.add(Customer(id: 'me', name: 'پیام‌های ذخیره‌شده', nameEn: 'Saved Messages', tint: 0xFFEEEEEE, ink: 0xFF111111, createdAt: now)..special = 'saved');
    st.conversations.add(Conversation(id: 'saved', customerId: 'me', channel: Channel.tg, messages: [])..kind = 'saved');
    st.orders.add(Order(id: 'o1', number: 1005, customerId: 'me', items: [], createdAt: now.subtract(const Duration(days: 2)), status: OrderStatus.pending));
    return st;
  }

  test('today: one number everywhere, no Saved Messages, «later» comes back with a new message', () async {
    final st = await shop();
    final r = SalesRadar(st);
    expect(r.of(RadarKind.waiting).length, 19);
    expect(r.waiting, 19);
    expect(r.of(RadarKind.unpaid), isEmpty);
    expect(r.unpaid, 0);
    final c = st.conversation('c3')!;
    st.snoozeRadar(st.waitKey(c)!);
    expect(st.needsYou(c), isFalse);
    expect(SalesRadar(st).of(RadarKind.waiting).length, 18);
    c.messages.add(Message(id: 'm3b', sender: Sender.customer, kind: MsgKind.text, text: 'هستی؟', at: DateTime.now()));
    expect(st.needsYou(c), isTrue);
  });

  test('a payment request waits 5 seconds and can be cancelled', () async {
    final st = await shop();
    final c = st.conversation('c1')!;
    final n = c.messages.length;
    st.settings.cardNumber = '۶۰۳۷۹۹۱۱۲۲۳۳۴۴۵۵';
    st.sendPaymentRequest(c, 120000);
    expect(c.messages.length, n + 2);
    expect(c.messages.last.text, '6037991122334455');
    expect(st.held.value, isNotNull);
    st.cancelHeld();
    expect(c.messages.length, n);
    expect(st.held.value, isNull);
    expect(st.needsYou(c), isTrue);
    // no card set: the text doesn't promise one
    st.settings.cardNumber = '';
    expect(st.paymentRequestText(1000, true), isNot(contains('شماره کارت')));
  });

  testWidgets('the assistant can’t find or tap its own bar (F1)', (t) async {
    final h = t.ensureSemantics();
    var app = 0, own = 0;
    await t.pumpWidget(MaterialApp(
      home: Stack(children: [
        Positioned.fill(child: Center(child: GestureDetector(onTap: () => app++, child: const SizedBox(width: 200, height: 60, child: Text('پرداخت'))))),
        Positioned.fill(
          child: AsstOwn(
            child: Center(child: GestureDetector(onTap: () => own++, child: Container(width: 240, height: 80, color: const Color(0x11000000), child: const Text('براش فاکتور بفرست')))),
          ),
        ),
      ]),
    ));
    await t.pumpAndSettle();
    expect(AsstScreen.best('فاکتور')?.$1 ?? '', isNot(contains('فاکتور')));
    final at = t.getCenter(find.text('پرداخت'));
    await t.runAsync(() => AsstScreen.tapAt(at));
    await t.pump();
    expect(app, 1);
    expect(own, 0);
    // your own finger still reaches the bar
    await t.tap(find.text('براش فاکتور بفرست'));
    expect(own, 1);
    h.dispose();
  });

  testWidgets('the lifted message starts exactly where it is (F17)', (t) async {
    final k = GlobalKey();
    await t.pumpWidget(MaterialApp(home: Align(alignment: Alignment.topRight, child: Transform.scale(scale: 0.95, child: SizedBox(key: k, width: 300, height: 80)))));
    final r = rectOf(k)!;
    expect(r.width, 300);
    expect(r.right, closeTo(800, 0.01));
  });

  Future<void> open(WidgetTester t, AppState st, Widget page, {double scale = 1, Size size = const Size(360, 720)}) async {
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(AppScope(
      notifier: st,
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
          child: Directionality(textDirection: TextDirection.ltr, child: page),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 600));
  }

  for (final scale in [1.0, 1.35]) {
    testWidgets('today on a small phone, text ×$scale: opens, later, the end', (t) async {
      final st = await shop();
      await open(t, st, const TodayScreen(), scale: scale);
      expect(t.takeException(), isNull);
      expect(find.text('بعداً'), findsWidgets);
      await t.ensureVisible(find.text('بعداً').first);
      await t.tap(find.text('بعداً').first);
      await t.pump(const Duration(milliseconds: 600));
      expect(SalesRadar(st).of(RadarKind.waiting).length, 18);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });
  }
}

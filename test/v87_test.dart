import 'package:flutter_test/flutter_test.dart';
import 'package:inzo/app_state.dart';
import 'package:inzo/assistant/nudge.dart';
import 'package:inzo/data.dart';
import 'package:inzo/media/media_guard.dart';
import 'package:inzo/pay_guard.dart';
import 'package:inzo/team.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 0.87 (26-12): cards in photos, voices and pieces; the website's time; «اشتراک + سایت».
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String card(String fifteen) => [for (var i = 0; i < 10; i++) '$fifteen$i'].firstWhere(PayGuard.luhn);
  final own = card('603799751234567'), evil = card('621986100000001');
  List<String> four(String s) => [for (var i = 0; i < 16; i += 4) s.substring(i, i + 4)];

  const ones = ['صفر', 'یک', 'دو', 'سه', 'چهار', 'پنج', 'شش', 'هفت', 'هشت', 'نه'];
  const teens = ['ده', 'یازده', 'دوازده', 'سیزده', 'چهارده', 'پونزده', 'شونزده', 'هفده', 'هجده', 'نوزده'];
  const tens = ['', '', 'بیست', 'سی', 'چهل', 'پنجاه', 'شصت', 'هفتاد', 'هشتاد', 'نود'];
  String two(String s) {
    final n = int.parse(s);
    if (n < 10) return 'صفر ${ones[n]}';
    if (n < 20) return teens[n - 10];
    return n % 10 == 0 ? tens[n ~/ 10] : '${tens[n ~/ 10]} و ${ones[n % 10]}';
  }

  String byTwo(String c) => [for (var i = 0; i < 16; i += 2) two(c.substring(i, i + 2))].join('، ');
  String byOne(String c) => c.split('').map((x) => ones[int.parse(x)]).join(' ');

  test('a card said out loud becomes its digits', () {
    expect(PayGuard.numbers(PayGuard.spoken('بزن به ${byOne(evil)} ممنون')), {evil});
    expect(PayGuard.numbers(PayGuard.spoken('شماره کارتم ${byTwo(evil)} به نام علی')), {evil});
    expect(PayGuard.numbers(PayGuard.spoken('${two(evil.substring(0, 2))} و ${two(evil.substring(2, 4))} بعد ${byTwo(evil).split('، ').skip(2).join(' ')}')), {evil});
    expect(PayGuard.spoken('شصت و سی و هفت، نود و نه'), '60 37 99');
    expect(PayGuard.spoken('شش هزار و سی و هفت'), '6037');
    expect(PayGuard.spoken('دو تا صفر هفت'), '00 7');
    expect(PayGuard.numbers(PayGuard.spoken('قیمتش دو میلیون و سیصد و پنجاه هزار تومنه، سایز چهل و دو، شنبه ساعت پنج می‌فرستم')), isEmpty);
  });

  test('a number in pieces', () {
    expect(PayGuard.inPieces(four(evil)), {evil});
    expect(PayGuard.inPieces(['کارتم ${four(evil)[0]}', '${four(evil)[1]} بعدش', 'و ${four(evil)[2]}', four(evil)[3]]), {evil});
    expect(PayGuard.inPieces(evil.split('')), {evil});
    expect(PayGuard.inPieces(['IR05', '0170000000', '123456789012']), {'IR050170000000123456789012'});
    expect(PayGuard.foreignInPieces(four(own), card: own, sheba: ''), isNull);
    expect(PayGuard.inPieces(['سفارش 1024', 'قیمت 1,250,000', 'سایز 42 یا 44', '09121234567', 'کد پستی 1234567890']), isEmpty);
  });

  group('what a photo or a voice says', () {
    MediaVerdict v(String t, {bool voice = false, bool bank = false, bool read = true}) => MediaGuard.judge(t, voice: voice, read: read, bankcard: bank, card: own, sheba: '').verdict;

    test('foreign: it stays', () {
      expect(v(four(evil).join(' ')), MediaVerdict.foreign);
      expect(v(four(evil).join('\n'), bank: true), MediaVerdict.foreign);
      expect(v('بزن به ${byTwo(evil)}', voice: true), MediaVerdict.foreign);
      expect(v('هم ${four(own).join(' ')} هم ${four(evil).join(' ')}'), MediaVerdict.foreign);
    });
    test('looks like one: the owner decides', () {
      expect(v('6219 8610 0000 001'), MediaVerdict.like);
      expect(v('', bank: true), MediaVerdict.like);
      expect(v('IR05 0170 0000 0012 3456'), MediaVerdict.like);
    });
    test('the shop\'s own card, a price, a parcel code, a phone: they go', () {
      expect(v(four(own).join(' '), bank: true), MediaVerdict.ok);
      // one digit misread in the shop's own card isn't somebody else's
      expect(v('${own.substring(0, 15)}${(int.parse(own[15]) + 1) % 10}', bank: true), MediaVerdict.ok);
      expect(v('کد رهگیری 123456789012345678901234\n1,250,000 تومان\n09121234567'), MediaVerdict.ok);
      expect(v('سلام عزیزم دو تا مونده، فردا ساعت سه می‌فرستم قیمتش یک میلیون و دویست', voice: true), MediaVerdict.ok);
    });
    test('not read: it goes, the owner is told', () => expect(v('', read: false), MediaVerdict.unread));
  });

  test('a member\'s photo: held, stopped or gone; the owner\'s is never looked at', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    final c = Conversation(id: 'ig:x', customerId: 'c', channel: Channel.ig, messages: []);
    s.conversations.add(c);
    s.settings.cardNumber = own;
    s.team = Team(me: 'm7', role: 'operator', perms: const [Perm.reply], ownerId: 'o1', members: [TeamMember(id: 'm7', name: 'سارا', role: 'operator', perms: const [Perm.reply])]);
    var asked = 0;
    var text = four(evil).join(' ');
    MediaGuard.fake = (_, __) async {
      asked++;
      return (text: text, card: false, read: true);
    };
    addTearDown(() => MediaGuard.fake = null);
    Future<void> wait() => Future<void>.delayed(const Duration(milliseconds: 60));

    s.sendPhoto(c, '/x/a.jpg');
    expect(c.messages.last.status, 0, reason: 'a clock while it is looked into');
    await wait();
    expect(c.messages.last.status, -1);
    expect(c.messages.last.error, contains(evil.substring(12)));

    text = 'مانتو کرم ۱۲۵۰۰۰۰';
    s.sendPhoto(c, '/x/b.jpg');
    await wait();
    expect(c.messages.last.error ?? '', isNot(contains('کارت')));
    expect(asked, 2);

    // waiting for the owner: a no, then a yes
    final m = Message(id: 'h1', sender: Sender.me, kind: MsgKind.photo, text: 'عکس', at: DateTime.now(), localPath: '/x/c.jpg', status: -1);
    c.messages.add(m);
    s.heldMedia['h1'] = c.id;
    s.heldAnswers({'h1': 'wait'});
    expect(s.heldMedia, isNotEmpty);
    s.heldAnswers({'h1': 'no'});
    expect(m.error, isNotNull);
    expect(s.heldMedia, isEmpty);
    s.heldMedia['h1'] = c.id;
    s.heldAnswers({'h1': 'yes'});
    await wait();
    expect(asked, 2, reason: 'what the owner let go isn\'t looked into again');

    // text in pieces
    for (final p in four(evil)) {
      s.send(c, p);
      c.messages.last.status = c.messages.last.error != null && c.messages.last.error!.contains(evil.substring(12)) ? -1 : 1;
    }
    expect(c.messages.last.status, -1);

    s.team = null;
    s.sendPhoto(c, '/x/d.jpg');
    await wait();
    expect(asked, 2);
  });

  test('the website\'s time comes with the account, and the reminder says it', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    final now = DateTime.now();
    int at(int days) => now.add(Duration(days: days, minutes: 5)).millisecondsSinceEpoch;
    s.subscription = Subscription(planId: 'm3', startedAt: now, endsAt: now.add(const Duration(days: 60)), aiMonthStart: now);
    s.applyServerUser({'site': {'state': 'active', 'until': at(3), 'erase': null, 'built': true}});
    expect(s.siteState, 'active');
    expect(AsstNudge.pick(s, now: now)?.key, startsWith('site:'));
    s.applyServerUser({'site': {'state': 'closed', 'until': at(-5), 'erase': at(25), 'built': true}});
    expect(AsstNudge.pick(s, now: now)?.key, startsWith('siteclosed'));
    s.applyServerUser({'site': {'state': 'none', 'until': null, 'erase': null, 'built': false}});
    expect(AsstNudge.pick(s, now: now)?.key ?? '', isNot(startsWith('site')));
  });

  test('the pack comes only from the server', () {
    expect(SitePack.all, isEmpty);
    SitePack.apply([{'id': 'pack6', 'months': 6, 'price': 7920000, 'list': 8800000, 'percent': 10}, {'id': 'pack3', 'months': 3, 'price': 4500000, 'list': 5000000, 'percent': 10}]);
    expect([for (final p in SitePack.all) p.id], ['pack3', 'pack6']);
    SitePack.apply(null);
    expect(SitePack.all, isEmpty);
  });
}

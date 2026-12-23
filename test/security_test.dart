import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:inzo/app_state.dart';
import 'package:inzo/data.dart';
import 'package:inzo/pay_guard.dart';
import 'package:inzo/secrets.dart';
import 'package:inzo/team.dart';

/// 0.83 (23-12): the rules that keep a shop its owner's (the server's half: server/tests/security.php).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String card(String fifteen) => [for (var i = 0; i < 10; i++) '$fifteen$i'].firstWhere(PayGuard.luhn);
  final own = card('603799751234567'), evil = card('621986100000001');
  String fa(String s) => s.split('').map((c) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(c)]).join();
  List<String> four(String s) => [for (var i = 0; i < 16; i += 4) s.substring(i, i + 4)];

  test('a card is found however it is written', () {
    for (final t in [evil, four(evil).join(' '), four(evil).join('-'), four(evil).join('\n'), fa(evil), 'بزن به ${four(fa(evil)).join(' ')} مرسی', evil.split('').join('.'), '۰۹۱۲۱۲۳۴۵۶۷ $evil']) {
      expect(PayGuard.numbers(t), {evil}, reason: t);
    }
  });

  test('phones, prices, post codes and tracking numbers are not cards', () {
    for (final t in ['۰۹۱۲۱۲۳۴۵۶۷', '1,250,000 تومان', 'کد پستی 1234567890 موبایل 09121234567', 'کد رهگیری 123456789012345678901234', 'سفارش 1056 — 1404/10/02 12:33']) {
      expect(PayGuard.numbers(t), isEmpty, reason: t);
    }
  });

  test('the shop\'s own card and Sheba pass, any other does not', () {
    expect(PayGuard.foreign('کارت $own', card: four(own).join(' '), sheba: ''), isNull);
    expect(PayGuard.foreign('کارت $evil', card: own, sheba: ''), evil);
    expect(PayGuard.foreign('IR050170000000123456789012', card: own, sheba: '050170000000123456789012'), isNull);
    expect(PayGuard.foreign('IR050170000000123456789012', card: own, sheba: ''), 'IR050170000000123456789012');
  });

  Team team(String role, List<String> perms) => Team(me: role == 'owner' ? 'o1' : 'm7', role: role, perms: perms, ownerId: 'o1', members: [TeamMember(id: 'm7', name: 'سارا', role: role, perms: perms)]);

  test('«پاک کردن» is nobody\'s until it is given', () {
    expect(team('owner', []).can(Perm.delete), isTrue);
    expect(team('admin', []).can(Perm.delete), isFalse);
    expect(team('admin', []).can(Perm.settings), isTrue);
    expect(team('admin', [Perm.delete]).can(Perm.delete), isTrue);
    expect(team('operator', [Perm.reply]).can(Perm.publish), isFalse);
    expect(TeamRole.defaults('content'), [Perm.publish]);
  });

  test('a member\'s phone: no deleting, no foreign card; the owner\'s does both', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    final c = s.conversations.isNotEmpty ? s.conversations.first : Conversation(id: 'ig:x', customerId: 'c', channel: Channel.ig, messages: []);
    if (!s.conversations.contains(c)) s.conversations.add(c);
    s.settings.cardNumber = own;
    final m = Message(id: 't1', sender: Sender.customer, kind: MsgKind.text, text: 'رسید', at: DateTime.now());
    c.messages.add(m);
    s.team = team('operator', [Perm.reply]);
    s.deleteMessage(c, m, forEveryone: false);
    expect(c.messages.contains(m), isTrue);
    s.editMessage(c, m, 'چیز دیگه');
    expect(m.text, 'رسید');
    s.team = team('admin', [Perm.delete]);
    m.paid = true;
    s.deleteMessage(c, m, forEveryone: false);
    expect(c.messages.contains(m), isTrue, reason: 'a registered receipt is the owner\'s');
    m.paid = false;
    s.team = team('operator', [Perm.reply]);
    s.deleteConversation(c);
    expect(s.conversations.contains(c), isTrue);
    expect(s.cardLock('به $evil بزن'), isNotNull);
    expect(s.cardLock('به $own بزن'), isNull);
    // the last door every message goes through
    s.send(c, 'کارت $evil');
    expect(c.messages.last.status, -1);
    expect(c.messages.last.error, contains(evil.substring(12)));
    // what never went out may go
    s.deleteMessage(c, c.messages.last);
    expect(c.messages.any((x) => x.text.contains(evil)), isFalse);
    s.team = null;
    expect(s.cardLock('به $evil بزن'), isNull);
    s.deleteMessage(c, m, forEveryone: false);
    expect(c.messages.contains(m), isFalse);
  });

  test('without a phone\'s safe, keys stay readable (nobody is signed out)', () async {
    SharedPreferences.setMockInitialValues({'inzo_session': 'tok'});
    expect(await Secrets.read('inzo_session'), 'tok');
    await Secrets.write('sync.key', 'k');
    expect((await SharedPreferences.getInstance()).getString('sync.key'), 'k');
    await Secrets.write('sync.key', null);
    expect(await Secrets.read('sync.key'), isNull);
  });
}

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter_test/flutter_test.dart';
import 'package:inzo/ai/privacy.dart';
import 'package:inzo/ai/private_words.dart';
import 'package:inzo/app_state.dart';
import 'package:inzo/assistant/companion.dart';
import 'package:inzo/assistant/pointer_motion.dart';
import 'package:inzo/assistant/prefs.dart';
import 'package:inzo/assistant/read_aloud.dart';
import 'package:inzo/channels/tg_notes.dart';
import 'package:inzo/data.dart';
import 'package:inzo/media/name_bias.dart';
import 'package:inzo/media/voice_model.dart';
import 'package:inzo/media/voice_words.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 0.88 (26-12): what the AI may see and write, names in Telegram groups, the pointer, the voice.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('what goes to the AI', () {
    test('passwords, codes, e-mails and cards are hidden; the rest stays', () {
      expect(PrivateWords.hide('رمزش Pedram@1234 هست'), 'رمزش [رمز] هست');
      expect(PrivateWords.hide('پسورد اپل آیدی: hellokitty'), 'پسورد اپل آیدی: [رمز]');
      expect(PrivateWords.hide('رمز:\nabcdefgh\nمرسی'), 'رمز:\n[رمز]\nمرسی');
      expect(PrivateWords.hide('کد تایید ۱۲۳۴۵ اومد'), 'کد تایید [رمز] اومد');
      expect(PrivateWords.hide('Your login code: 48219'), 'Your login code: [رمز]');
      expect(PrivateWords.hide('ali.r@gmail.com'), '[ایمیل]');
      expect(PrivateWords.hide('شماره کارت 6037 9912 3456 7890'), 'شماره کارت [شماره]');
      for (final s in ['قرمز سایز ۴۲ دارید؟ ۴۵۰۰۰۰ تومن', 'کد رهگیری ۱۲۳۴۵۶۷۸', 'کد تخفیف OFF20', 'مدل iPhone15ProMax دارید', 'لینک https://x.com/Ab12Cd34', 'رمزارز ۲۰ تا']) {
        expect(PrivateWords.hide(s), s);
      }
    });

    test('a short answer after «رمزش چیه؟» is the password', () {
      expect(AiPrivacy.redactAll(['رمزش چیه؟', '۴۸۲۱۹', 'مرسی']), ['رمزش چیه؟', '[رمز]', 'مرسی']);
      expect(AiPrivacy.redactAll(['سایزت چنده؟', '۴۲']), ['سایزت چنده؟', '۴۲']);
    });

    test('a draft\'s private parts come back where they were', () {
      final (sent, kept) = PrivateWords.wrap('ایمیلم a.b@c.com و رمزش Ab12345!');
      expect(sent, isNot(contains('a.b@c.com')));
      expect(sent, isNot(contains('Ab12345')));
      expect(PrivateWords.back(sent, kept), 'ایمیلم a.b@c.com و رمزش Ab12345!');
      expect(PrivateWords.back('⟦۱⟧ و ⟦۱⟧', kept), isNull);
      expect(PrivateWords.back('هیچی', kept), isNull);
    });
  });

  group('«بهترش کن» only rewrites', () {
    const draft = 'که باشه من چک میکنم و بهشون خبر میدم در اولسن فرصت میگم جدیدش رو ارسال کنن خدمتتون';
    test('a refusal never lands in the box', () {
      expect(AiAnswer.rewritten(draft, 'این مشخصات حساس اپل آیدی هست و نمی‌تونم انجام بدم.'), isNull);
      expect(AiAnswer.rewritten(draft, "I'm sorry, I can't assist with that request."), isNull);
      expect(AiAnswer.rewritten(draft, 'باشه، من چک می‌کنم و بهشون خبر می‌دم.'), 'باشه، من چک می‌کنم و بهشون خبر می‌دم.');
    });
    test('a question stays a question, and prices stay as they were', () {
      expect(AiAnswer.rewritten('فردا میرسه؟', 'بله، فردا می‌رسه.'), isNull);
      expect(AiAnswer.rewritten('فردا میرسه؟', 'فردا به دستم می‌رسه؟'), isNotNull);
      expect(AiAnswer.rewritten('قیمتش 450000 تومنه', 'قیمتش ۴۵۰٬۰۰۰ تومان است.'), isNotNull);
      expect(AiAnswer.rewritten('قیمتش 450000 تومنه', 'قیمتش ۵۴۰٬۰۰۰ تومان است.'), isNull);
    });
    test('a shop saying no isn\'t the model refusing', () {
      expect(AiAnswer.refused('متأسفانه این رنگ موجود نیست'), isFalse);
      expect(AiAnswer.refused('فردا نمی‌تونم بفرستم، پس‌فردا می‌فرستم'), isFalse);
      expect(AiAnswer.refused('به عنوان یک هوش مصنوعی اجازه ندارم'), isTrue);
    });
  });

  group('Telegram groups', () {
    String user(int id) => {1: 'سارا', 2: 'علی', 3: 'رضا'}[id] ?? '؟';
    String? fa(Map<String, Object?> c, {bool me = false, int from = 1, bool channel = false}) => tgNote(c, who: 'سارا', me: me, user: user, fromUser: from, channel: channel)?.fa;
    test('what happened, in its own words', () {
      expect(fa({'@type': 'messageChatAddMembers', 'member_user_ids': [2, 3]}), 'سارا علی، رضا رو اضافه کرد');
      expect(fa({'@type': 'messageChatAddMembers', 'member_user_ids': [1]}), 'سارا به گروه پیوست');
      expect(fa({'@type': 'messageChatDeleteMember', 'user_id': 1}), 'سارا از گروه رفت');
      expect(fa({'@type': 'messageChatDeleteMember', 'user_id': 2}), 'سارا علی رو حذف کرد');
      expect(fa({'@type': 'messageChatChangeTitle', 'title': 'همکارا'}, me: true), 'شما اسم گروه رو به «همکارا» عوض کردید');
      expect(fa({'@type': 'messageChatDeletePhoto'}), 'سارا عکس گروه رو برداشت');
      expect(fa({'@type': 'messageForumTopicIsClosedToggled', 'is_closed': true}), 'سارا موضوع رو بست');
      expect(fa({'@type': 'messageChatChangePhoto'}, channel: true), 'عکس کانال عوض شد');
      expect(fa({'@type': 'messageSomethingNew'}), isNull);
    });

    test('who wrote it is kept with the message', () {
      final m = Message(id: 'tg:-1:2', sender: Sender.customer, kind: MsgKind.text, text: 'سلام', at: DateTime(2026))
        ..fromId = 'u1'
        ..fromName = 'سارا محمدی'
        ..fromFirst = 'سارا'
        ..forwarded = 'کانال ما'
        ..quotePart = 'سل';
      final n = Message.fromJson(m.toJson());
      expect([n.fromId, n.fromName, n.fromFirst, n.forwarded, n.quotePart], ['u1', 'سارا محمدی', 'سارا', 'کانال ما', 'سل']);
      final plain = Message(id: 'a', sender: Sender.customer, kind: MsgKind.text, text: 'x', at: DateTime(2026)).toJson();
      expect(plain.keys.where((k) => const {'fid', 'fn', 'fw', 'qp', 'nw'}.contains(k)), isEmpty);
    });
  });

  group('the pointer moves in one piece', () {
    test('it arrives, doesn\'t run past, and never jumps', () {
      final m = PointerMotion()..place(Offset.zero);
      const goal = Offset(300, 400);
      var t = 0.0, biggest = 0.0, far = 0.0;
      while (!m.still || t < 0.1) {
        final was = m.pos;
        m.step(goal, 1 / 60, 15.5);
        biggest = math.max(biggest, (m.pos - was).distance);
        far = math.max(far, m.pos.dx * 0.6 + m.pos.dy * 0.8);
        t += 1 / 60;
        expect(t, lessThan(2));
      }
      expect(m.pos, goal);
      expect(far, lessThan(500.5));
      expect(biggest, lessThan(60));
    });

    test('a new goal on the way doesn\'t stop it', () {
      final m = PointerMotion()..place(Offset.zero);
      for (var i = 0; i < 12; i++) {
        m.step(const Offset(300, 0), 1 / 60, 15.5);
      }
      final before = m.speed;
      m.step(const Offset(300, 120), 1 / 60, 15.5);
      expect(m.speed, greaterThan(before * 0.7));
    });

    test('small noise doesn\'t move the ring, and the logo ends on a whole turn', () {
      expect(SoftValue.heard(0.15), 0);
      final s = SoftSpin();
      for (var i = 0; i < 50; i++) {
        s.step(true, 1 / 60);
      }
      var last = s.angle;
      for (var i = 0; i < 300 && s.angle != 0; i++) {
        s.step(false, 1 / 60);
        if (s.angle != 0) {
          expect((s.angle - last).abs(), lessThan(0.2));
          last = s.angle;
        }
      }
      expect(s.angle, 0);
      final turns = last / (2 * math.pi);
      expect((turns - turns.round()).abs(), lessThan(0.01));
    });
  });

  group('its voice', () {
    test('what you say about it', () {
      for (final (s, a) in [
        ('صداتو فعال کن', VoiceAsk.on), ('حرف بزن', VoiceAsk.on), ('دستم بنده', VoiceAsk.on), ('ساکت شو', VoiceAsk.off), ('صداتو قطع کن', VoiceAsk.off),
        ('دستم بنده، نمی‌تونم نگاه کنم، بهم بگو چی نوشته', VoiceAsk.read), ('بلند بخون', VoiceAsk.read), ('پیام سارا رو بخون', VoiceAsk.read), ('پیام‌های جدید رو بخون', VoiceAsk.read), //
      ]) {
        expect(VoiceAsk.of(s), a, reason: s);
      }
      for (final s in ['سفارش آخرش رو بخون', 'قیمت مانتو چنده', 'سارا رو باز کن', 'بهش بگو حرف نزن', 'ویسش رو پخش کن', 'بعدی', 'بسه', 'چی نوشته']) {
        expect(VoiceAsk.of(s), isNull, reason: s);
      }
      expect(VoiceAsk.of('بعدی', reading: true), VoiceAsk.next);
      expect(VoiceAsk.of('بسه', reading: true), VoiceAsk.enough);
      expect(VoiceAsk.of('آروم‌تر', reading: true), VoiceAsk.slower);
      expect(VoiceAsk.of('رمزش رو هم بخون', reading: true), VoiceAsk.secret);
      expect(VoiceAsk.rest('دستم بنده، چند نفر منتظرن'), 'چند نفر منتظرن');
      expect(VoiceAsk.rest('چند نفر منتظرن'), isNull);
    });

    test('half an hour, also after the app was closed', () async {
      SharedPreferences.setMockInitialValues({});
      await AsstPrefs.load();
      expect(AsstPrefs.talks, isFalse);
      await AsstPrefs.talk(true);
      AsstPrefs.talkUntil = null;
      await AsstPrefs.load();
      expect(AsstPrefs.talks, isTrue);
      expect(AsstPrefs.talkUntil!.difference(DateTime.now()).inMinutes, inInclusiveRange(29, 30));
      AsstPrefs.talkUntil = DateTime.now().subtract(const Duration(seconds: 1));
      expect(AsstPrefs.talks, isFalse);
      await AsstPrefs.talk(false);
    });

    test('one voice only: never the server\'s or another speaker\'s', () {
      expect(PhoneVoice.speaker, 2);
      expect(Companion.canSpeak(false), isFalse);
      expect(Companion.canSpeak(true), PhoneVoice.I.ready);
      expect(File('lib/assistant/companion.dart').readAsStringSync(), isNot(contains('Tools.speak')));
      expect(File('lib/screens/assistant_settings.dart').readAsStringSync(), isNot(contains('Which voice')));
    });

    test('messages are read with the name, and secrets are only named', () {
      SharedPreferences.setMockInitialValues({});
      final s = AppState();
      final cust = s.ensureCustomer('tg:9', 'سارا');
      final c = s.ensureConversation('tg:9', cust.id, Channel.tg);
      Message msg(String t, Sender who, int min, {MsgKind kind = MsgKind.text}) => Message(id: 'm$min', sender: who, kind: kind, text: t, at: DateTime(2026, 1, 1, 10, min));
      c.messages.addAll([msg('قدیمی', Sender.customer, 0), msg('باشه', Sender.me, 1), msg('سلام', Sender.customer, 2), msg('عکس', Sender.customer, 3, kind: MsgKind.photo), msg('رمزش Ab12345! هست', Sender.customer, 4)]);
      final x = ReadAloud.item(s, c, true)!;
      expect(x.text, startsWith('سارا نوشته: سلام'));
      expect(x.text, contains('یه عکس فرستاده'));
      expect(x.text, isNot(contains('قدیمی')));
      expect(x.text, isNot(contains('Ab12345')));
      expect(x.whole, contains('Ab12345'));
      expect(x.hides, isTrue);
    });

    test('numbers, phones and Latin words are said as words', () {
      expect(numberWords(12300000), 'دوازده میلیون و سیصد هزار');
      expect(numberWords(1000), 'هزار');
      expect(sayable('قیمتش 1,250,000 تومانه؟'), 'قیمتش یک میلیون و دویست و پنجاه هزار تومنه؟');
      expect(sayable('سایز XL · ساعت 14:30 🌸'), 'سایز ایکس لارج، ساعت چهارده و نیم');
      expect(sayable('۰۹۱۲ ۳۴۵ ۶۷۰۸'), 'صفر نهصد و دوازده، سیصد و چهل و پنج، شصت و هفت، صفر هشت');
      expect(sayable('سفارش #۱۰۲۴'), 'سفارش شماره هزار و بیست و چهار');
      expect(clausesOf('سلام. خوبی؟'), ['سلام.', 'خوبی؟']);
      expect(clausesOf(List.filled(40, 'کلمه').join(' ')).every((x) => x.length <= 90), isTrue);
    });

    test('spoken Persian on top of the model\'s reading', () {
      expect(spokenReading('من دستیار اینزو هستم', 'man dastyAr ?inzu hastam'), 'man dastyAr-e ?inzo hastam');
      expect(spokenReading('قیمت مانتو چنده', 'qeymat-e mAnto-ye Cande'), 'qeymat-e mAnto Cande');
      expect(spokenReading('چهل و دو', 'Cehel va do'), 'Cehelo do');
      expect(spokenReading('سلام خوبی', 'salAm'), 'salAm', reason: 'not word for word: left alone');
      expect(voiceSymbols.length, 84);
      // checked against the original program, number for number
      expect(soundsOf('سلام، من دستیار اینزو هستم.', (t) => t == 'سلام' ? 'salAm' : 'man dastyAr ?inzu hastam'),
          [1, 27, 79, 35, 167, 32, 5, 32, 163, 33, 3, 20, 79, 27, 19, 37, 167, 45, 248, 3, 51, 33, 28, 165, 3, 31, 79, 27, 19, 163, 32, 6, 2]);
      expect(soundsOf('🌸', (t) => t), isEmpty);
    });
  });

  test('«اینزو» is known, however it was heard', () {
    for (final s in ['اینزا رو باز کن', 'این زو رو باز کن', 'انزو رو باز کن']) {
      expect(NameBias.brandText(s), 'اینزو رو باز کن');
    }
    expect(NameBias.brandText('این رو باز کن'), 'این رو باز کن');
    expect(NameBias.brandText('از اینجا بزن'), 'از اینجا بزن');
  });
}

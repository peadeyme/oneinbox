import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:inzo/assistant/brain.dart';
import 'package:inzo/assistant/companion.dart';
import 'package:inzo/assistant/hearing.dart';
import 'package:inzo/ai/sales_agent.dart';
import 'package:inzo/media/name_bias.dart';

/// Pedram's real cases (13-12): the names it couldn't find, the ordinals it missed.
void main() {
  setUpAll(() => SharedPreferences.setMockInitialValues({}));

  group('names sound alike across Persian and Latin', () {
    final same = <(String, String)>[
      ('ماهکو', 'Maahak'),
      ('ماکو', 'Maahak'),
      ('ایسل', 'Aysal Norouzi'),
      ('صبحان زینالی', 'sobhan__zeynalii'),
      ('اجر فروش', 'AjorForoush'),
      ('پیدی', 'peadey'),
      ('کوثر', 'KOSAR'),
      ('وحید', 'Vahid'),
      ('پویان', 'Pouyan'),
      ('نیلوفر سلیمیان', 'niloofar salimian'),
    ];
    for (final (said, name) in same) {
      test('$said ≈ $name', () => expect(AssistantBrain.sounds(name, said), greaterThan(0.85)));
    }
    final apart = <(String, String)>[('وحید', 'Maahak'), ('نیلوفر', 'peadey'), ('کوثر', 'AjorForoush')];
    for (final (said, name) in apart) {
      test('$said ≠ $name', () => expect(AssistantBrain.sounds(name, said), lessThan(0.5)));
    }
  });

  group('canan bug (16-12): command words are never a name', () {
    for (final said in ['پیامارو چک کن', 'سفارشا رو باز کن', 'تیک رسید رو بزن', 'برو تو تنظیمات و صدا رو روشن کن', 'چت آخر رو باز کنی']) {
      test('«$said» ≠ canan', () => expect(AssistantBrain.soundsIn('canan', said), isFalse));
    }
    test('«ویس بگیر» ≠ bagheri', () => expect(AssistantBrain.soundsIn('bagheri', 'ویس بگیر'), isFalse));
    test('«براش ویس بگیر» ≠ bagheri', () => expect(AssistantBrain.soundsIn('bagheri', 'براش ویس بگیر'), isFalse));
    test('«پیوی باقری رو باز کن» = bagheri', () => expect(AssistantBrain.soundsIn('bagheri', 'پیوی باقری رو باز کن'), isTrue));
    test('«برو چت سوم رو باز کن» ≠ hesam1', () => expect(AssistantBrain.soundsIn('hesam1', 'برو چت سوم رو باز کن'), isFalse));
    test('«برو چت سوم رو باز کن» = 3rd', () => expect(Hearing.ordinal('برو چت سوم رو باز کن'), 3));
    test('«برو تو پیوی دومی» = 2nd', () => expect(Hearing.ordinal('برو تو پیوی دومی'), 2));
    test('«پیوی حسام رو باز کن» = hesam1', () => expect(AssistantBrain.soundsIn('hesam1', 'پیوی حسام رو باز کن'), isTrue));
    test('«پیوی کنان رو باز کن» = canan', () => expect(AssistantBrain.soundsIn('canan', 'پیوی کنان رو باز کن'), isTrue));
    test('«پیوی ماهکو باز کن» = Maahak', () => expect(AssistantBrain.soundsIn('Maahak', 'پیوی ماهکو باز کن'), isTrue));
    test('«نیما رو باز کن» = nima', () => expect(AssistantBrain.soundsIn('nima', 'نیما رو باز کن'), isTrue));
    test('«پیامای نیلوفر» = niloofar', () => expect(AssistantBrain.soundsIn('niloofar salimian', 'پیامای نیلوفر سلیمیان'), isTrue));
  });

  group('V4: a whole command ends listening at once', () {
    for (final t in ['چت سوم رو باز کن', 'تیک رسید رو بزن', 'برو تب اینستا رو باز کن', 'دستیار خاموش شو']) {
      test('«$t» is whole', () => expect(Companion.complete(t), isTrue));
    }
    for (final t in ['به سومی بگو فردا باز کن', 'براش بنویس پیوی رو باز کن', 'چت سوم', 'باز کن']) {
      test('«$t» may go on', () => expect(Companion.complete(t), isFalse));
    }
  });

  group('hearing', () {
    test('«B ایسل» = «پیوی ایسل»', () => expect(Hearing.fix(AssistantBrain.norm('B ایسل رو باز کن')), startsWith('پیوی ایسل')));
    test('«بسکان» = «باز کن»', () => expect(AssistantBrain.fixOpen('دومی بسکان'), 'دومی باز کن'));
  });

  group('ordinals', () {
    test('دومی بسکان', () => expect(Hearing.ordinal(AssistantBrain.fixOpen('دومی بسکان')), 2));
    test('دومی (two misheard words after)', () => expect(Hearing.ordinal('دومی بسکان رو'), 2));
    test('چت دوم رو باز کن', () => expect(Hearing.ordinal('چت دوم رو باز کن'), 2));
    test('تو این صفحه پیوی سوم رو باز کن', () => expect(Hearing.ordinal('تو این صفحه پیوی سوم رو باز کن'), 3));
    test('آخری', () => expect(Hearing.ordinal('آخری'), -1));
    test('چت پنجمو باز کن', () => expect(Hearing.ordinal('چت پنجمو باز کن'), 5));
    test('دومیو', () => expect(Hearing.ordinal('دومیو'), 2));
    test('«کت پنجم» = «چت پنجم»', () => expect(Hearing.ordinal(Hearing.fix(AssistantBrain.norm('کت پنجم رو باز کن'))), 5));
    test('not an ordinal', () => expect(Hearing.ordinal('ماهک رو باز کن'), isNull));
  });

  group('smart seller', () {
    test('a clear yes places the order, a yes with a «but» doesn\'t (S7)', () {
      for (final x in ['تأیید', 'بله ممنون', 'آره همینو ثبت کن', 'اوکی مرسی', 'درسته ثبتش کن 🌸', 'ok thanks']) {
        expect(SalesAgent.isYes(x), isTrue, reason: x);
      }
      for (final x in ['بله ولی سایز ۴۰', 'آره؟', 'نه', 'ممنون', 'تایید نمی‌کنم', 'بله قرمزش رو می‌خوام']) {
        expect(SalesAgent.isYes(x), isFalse, reason: x);
      }
    });
    test('«سلام ادمین جان» isn\'t asking for a person (S23)', () {
      for (final x in ['اپراتور', 'با ادمین حرف بزنم', 'می‌خوام با یه آدم واقعی صحبت کنم', 'منو به پشتیبان وصل کنید']) {
        expect(SalesAgent.wantsPerson(x), isTrue, reason: x);
      }
      for (final x in ['سلام ادمین جان، قیمتش؟', 'مرسی ادمین مهربون', 'این برای انسان قد بلند خوبه؟']) {
        expect(SalesAgent.wantsPerson(x), isFalse, reason: x);
      }
    });
    test('text and action are split', () {
      final (say, a) = SalesAgent.parseReply('حتما، کرمش موجوده 🌸\nACTION {"a":"summary","items":[{"p":"P2","color":"کرم","size":"38","qty":1}],"ship":"post"}');
      expect(say, 'حتما، کرمش موجوده 🌸');
      expect(a?['a'], 'summary');
      expect((a?['items'] as List).length, 1);
    });
    test('no action', () {
      final (say, a) = SalesAgent.parseReply('سلام! چه کمکی از دستم برمیاد؟');
      expect(say, 'سلام! چه کمکی از دستم برمیاد؟');
      expect(a, isNull);
    });
    test('broken json is dropped, text kept', () {
      final (say, a) = SalesAgent.parseReply('باشه\nACTION {"a":"summary", oops}');
      expect(say, 'باشه');
      expect(a, isNull);
    });
    test('C20: JSON answer → only reply goes out', () {
      final (say, a) = SalesAgent.parseReply('{"reply":"موجوده 🌸 کدوم رنگ؟","action":null}');
      expect(say, 'موجوده 🌸 کدوم رنگ؟');
      expect(a, isNull);
    });
    test('C20: JSON with a photo action', () {
      final (say, a) = SalesAgent.parseReply('```json\n{"reply":"الان می‌فرستم","action":{"a":"photo","p":"P1"}}\n```');
      expect(say, 'الان می‌فرستم');
      expect(a?['a'], 'photo');
    });
    test('C20: its own thinking is dropped', () {
      final (say, _) = SalesAgent.parseReply('مشتری می‌پرسه چه رنگ‌هایی داره. چون هنوز نگفته، سؤال می‌پرسم.\n\nمشکی و سفید موجوده. کدوم رو می‌پسندید؟');
      expect(say, 'مشکی و سفید موجوده. کدوم رو می‌پسندید؟');
    });
    test('C23: stock counts are dropped', () {
      final (say, _) = SalesAgent.parseReply('مشکی (۳ عدد) و سفید (2 عدد) داریم');
      expect(say, 'مشکی و سفید داریم');
    });
  });

  group('name bias (item 25)', () {
    setUp(() {
      NameBias.source = () => ['صبحان زینالی', 'آیسل نوروزی', 'Maahak', 'طاها'];
      NameBias.refresh();
    });
    test('سبحان → صبحان', () => expect(NameBias.apply(['به', 'سبحان', 'بگو']), ['به', 'صبحان', 'بگو']));
    test('ایسل → آیسل', () => expect(NameBias.apply(['ایسل']), ['آیسل']));
    test('تاها → طاها', () => expect(NameBias.apply(['تاها']), ['طاها']));
    test('common words stay', () => expect(NameBias.apply(['سلام', 'صد', 'تومن']), ['سلام', 'صد', 'تومن']));
    test('unrelated words stay', () => expect(NameBias.apply(['فردا', 'میام']), ['فردا', 'میام']));
  });

  group('0.80 (21-12): write / ordinals / voice words / chit-chat', () {
    for (final said in ['براش بنویس ممنونم', 'بنویس براش ممنونم', 'ش بنویس ممنونم', 'برا ش بنویس ممنونم', 'بهش بگو که ممنونم', 'بنویس: ممنونم', 'براشبنویس ممنونم']) {
      test('«$said» → «ممنونم»', () => expect(AssistantBrain.cleanCompose(said), 'ممنونم'));
    }
    test('a real message stays whole', () => expect(AssistantBrain.cleanCompose('سلام وقت بخیر'), 'سلام وقت بخیر'));
    for (final (said, n) in [('چت اول رو باز کن', 1), ('چت اولل رو باز کن', 1), ('اولل', 1), ('چت اولو باز کن', 1), ('دووم رو باز کن', 2), ('پیوی سووم', 3)]) {
      test('«$said» = $n', () => expect(Hearing.ordinal(AssistantBrain.fixOpen(Hearing.fix(AssistantBrain.norm(said)))), n));
    }
    test('chit-chat before a command is dropped', () => expect(AssistantBrain.commandPart('سلام سلام خوبی خوش اومدی، خب چت اول رو باز کن'), 'چت اول رو باز کن'));
    test('a message to write keeps its greeting', () => expect(AssistantBrain.commandPart('براش بنویس سلام، خوبی'), 'براش بنویس سلام، خوبی'));
  });
}

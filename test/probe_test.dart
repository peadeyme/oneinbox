// ignore_for_file: avoid_print
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:inzo/app_state.dart';
import 'package:inzo/data.dart';
import 'package:inzo/assistant/brain.dart';
import 'package:inzo/assistant/pointer.dart';

String kind(AsstReply r) {
  if (r.compose != null) return 'write:${r.compose!.convId}:${r.compose!.text}';
  if (r.voice != null) return 'voice:${r.voice!.convId}';
  if (r.openConv != null) return 'open:${r.openConv}';
  if (r.toggle != null) return 'toggle:${r.toggle!.$1}:${r.toggle!.$2}';
  if (r.presses.isNotEmpty) return 'tool:${r.presses.last}';
  if (r.goTo != null) return 'go:${r.goTo}';
  if (r.press != null) return 'press:${r.press}';
  if (r.rewrite != null) return 'rewrite:${r.rewrite}';
  if (r.scroll != null) return 'scroll:${r.scroll}';
  if (r.back) return 'back';
  if (r.askOff) return 'askoff';
  if (r.stopPlay) return 'stopplay';
  if (r.playVoice != null) return 'play';
  if (r.confirm != null) return 'confirm:${r.confirm!.yes}';
  if (r.unsure) return 'model';
  return 'say:${r.say}';
}

void main() {
  SharedPreferences.setMockInitialValues({});
  testWidgets('probe', (tester) async {
    final st = AppState();
    final now = DateTime.now();
    void add(String id, String name, String en, String ch, {String? handle}) {
      st.customers.add(Customer(id: 'u$id', name: name, nameEn: en, tint: 1, ink: 1, createdAt: now, phone: '09120000000', address: 'تهران')..handle = handle);
      st.conversations.add(Conversation(id: id, customerId: 'u$id', channel: Channel.byId(ch), messages: [
        Message(id: 'm$id', sender: Sender.customer, kind: MsgKind.text, text: 'قیمتش چنده؟', at: now.subtract(Duration(minutes: 5 * st.conversations.length + 1))),
      ], unread: 1));
    }
    add('sara', 'سارا احمدی', 'Sara Ahmadi', 'ig');
    add('ali', 'علی رضایی', 'Ali Rezaei', 'tg');
    add('sobhan', 'sobhan__zeynalii', 'sobhan__zeynalii', 'ig', handle: 'sobhan__zeynalii');
    add('ajor', 'AjorForoush', 'AjorForoush', 'ig', handle: 'ajorforoush');
    add('maahak', 'Maahak', 'Maahak', 'tg');
    add('nil', 'niloofar salimian', 'niloofar salimian', 'ig', handle: 'niloofar.salimian');
    add('hesam', 'hesam1', 'hesam1', 'tg');
    add('nima', 'nimabashirri', 'nimabashirri', 'ig', handle: 'nimabashirri');
    final vis = ['sara', 'ali', 'sobhan', 'ajor', 'maahak'];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [
      const SizedBox(height: 60),
      for (final id in vis) AsstTarget(id: 'chat:$id', child: SizedBox(height: 64, width: 400, child: Text(id))),
    ]))));
    await tester.pump(const Duration(milliseconds: 500));
    print('VIS ${AsstTarget.visibleIds('chat:')}');
    const L = <(String, String, String)>[
      // group, said, expected (| = any of)
      ('شماره', 'چت اول رو باز کن', 'open:sara'),
      ('شماره', 'چت اولو باز کن', 'open:sara'),
      ('شماره', 'اولی رو باز کن', 'open:sara'),
      ('شماره', 'اولی', 'open:sara'),
      ('شماره', 'چت اولل رو باز کن', 'open:sara'),
      ('شماره', 'چت اول', 'open:sara'),
      ('شماره', 'برو تو چت اول', 'open:sara'),
      ('شماره', 'اولین چت رو باز کن', 'open:sara'),
      ('شماره', 'چت اولی رو باز کن', 'open:sara'),
      ('شماره', 'نفر اول رو باز کن', 'open:sara'),
      ('شماره', 'برو چت اول', 'open:sara'),
      ('شماره', 'باز کن چت اول رو', 'open:sara'),
      ('شماره', 'بازش کن اولی رو', 'open:sara'),
      ('شماره', 'اون اولی رو باز کن', 'open:sara'),
      ('شماره', 'چت شماره یک رو باز کن', 'open:sara'),
      ('شماره', 'چت یکم رو باز کن', 'open:sara'),
      ('شماره', 'اولین نفر رو باز کن', 'open:sara'),
      ('شماره', 'پیام اول رو باز کن', 'open:sara'),
      ('شماره', 'برو روی اولی', 'open:sara'),
      ('شماره', 'لطفا چت اول رو باز کن', 'open:sara'),
      ('شماره', 'دومی', 'open:ali'),
      ('شماره', 'چت دوم رو باز کن', 'open:ali'),
      ('شماره', 'پیوی دوم رو باز کن', 'open:ali'),
      ('شماره', 'برو تو پیوی دومی', 'open:ali'),
      ('شماره', 'چت دومی رو باز کن', 'open:ali'),
      ('شماره', 'دومی رو بزن', 'open:ali'),
      ('شماره', 'چت شماره ۲ رو باز کن', 'open:ali'),
      ('شماره', 'شماره دو رو باز کن', 'open:ali'),
      ('شماره', 'نفر دوم', 'open:ali'),
      ('شماره', 'دومی بسکان', 'open:ali'),
      ('شماره', 'دومین چت', 'open:ali'),
      ('شماره', 'سومی رو باز کن', 'open:sobhan'),
      ('شماره', 'چت سوم رو باز کن', 'open:sobhan'),
      ('شماره', 'تو این صفحه پیوی سوم رو باز کن', 'open:sobhan'),
      ('شماره', 'از همین صفحه سومی رو باز کن', 'open:sobhan'),
      ('شماره', 'کت سوم رو باز کن', 'open:sobhan'),
      ('شماره', 'چهارمی', 'open:ajor'),
      ('شماره', 'چت چهارم رو باز کن', 'open:ajor'),
      ('شماره', 'چت چارم رو باز کن', 'open:ajor'),
      ('شماره', 'پنجمی رو باز کن', 'open:maahak'),
      ('شماره', 'آخری رو باز کن', 'open:maahak'),
      ('شماره', 'چت آخر رو باز کن', 'open:maahak'),
      ('شماره', 'آخرین چت رو باز کن', 'open:maahak'),
      ('شماره', 'چت پنجمو باز کن', 'open:maahak'),
      ('اسم', 'چت سارا رو باز کن', 'open:sara'),
      ('اسم', 'سارا رو باز کن', 'open:sara'),
      ('اسم', 'پیوی سارا', 'open:sara'),
      ('اسم', 'برو تو چت سارا', 'open:sara'),
      ('اسم', 'پیوی سارا احمدی رو باز کن', 'open:sara'),
      ('اسم', 'دایرکت سارا رو باز کن', 'open:sara'),
      ('اسم', 'دایرکت سارا باز کن', 'open:sara'),
      ('اسم', 'برو پیوی سارا', 'open:sara'),
      ('اسم', 'باز کن چت سارا رو', 'open:sara'),
      ('اسم', 'پیام های سارا رو باز کن', 'open:sara'),
      ('اسم', 'برو پیش سارا', 'open:sara'),
      ('اسم', 'چت سارا احمدی', 'open:sara'),
      ('اسم', 'چت علی رو باز کن', 'open:ali'),
      ('اسم', 'پیوی علی رضایی', 'open:ali'),
      ('اسم', 'علی رو بیار', 'open:ali'),
      ('اسم', 'برو به چت علی', 'open:ali'),
      ('اسم', 'چت علی تو تلگرام رو باز کن', 'open:ali'),
      ('اسم', 'سبحان زینلی رو باز کن', 'open:sobhan'),
      ('اسم', 'پیوی سبحان رو باز کن', 'open:sobhan'),
      ('اسم', 'صبحان زینالی رو باز کن', 'open:sobhan'),
      ('اسم', 'چت سبحان', 'open:sobhan'),
      ('اسم', 'اجر فروش رو باز کن', 'open:ajor'),
      ('اسم', 'آجر فروش رو باز کن', 'open:ajor'),
      ('اسم', 'پیوی اجرفروش رو باز کن', 'open:ajor'),
      ('اسم', 'دایرکت اجر فروش رو باز کن', 'open:ajor'),
      ('اسم', 'پیوی ماهکو باز کن', 'open:maahak'),
      ('اسم', 'ماهک رو باز کن', 'open:maahak'),
      ('اسم', 'چت ماهک', 'open:maahak'),
      ('اسم', 'نیلوفر رو باز کن', 'open:nil'),
      ('اسم', 'پیوی نیلوفر سلیمیان رو باز کن', 'open:nil'),
      ('اسم', 'چت نیلوفر', 'open:nil'),
      ('اسم', 'حسام رو باز کن', 'open:hesam'),
      ('اسم', 'پیوی حسام', 'open:hesam'),
      ('اسم', 'نیما بشیری رو باز کن', 'open:nima'),
      ('اسم', 'همین پی نیما بشیری تو اینستاگرام', 'open:nima'),
      ('اسم', 'پیوی نیما بشیری', 'open:nima'),
      ('غریبه', 'چت کامبیز رو باز کن', 'say:*|model'),
      ('غریبه', 'پیوی فرهاد مرادی رو باز کن', 'say:*|model'),
      ('غریبه', 'چت ژاله رو باز کن', 'say:*|model'),
      ('غریبه', 'پیوی تهمینه', 'say:*|model'),
      ('تب و صفحه', 'برو تب اینستا', 'go:chats:ig'),
      ('تب و صفحه', 'تب اینستا', 'go:chats:ig'),
      ('تب و صفحه', 'برو اینستا', 'go:chats:ig'),
      ('تب و صفحه', 'تب اینستاگرام رو باز کن', 'go:chats:ig'),
      ('تب و صفحه', 'برو تو اینستاگرام', 'go:chats:ig'),
      ('تب و صفحه', 'اینستا رو نشون بده', 'go:chats:ig'),
      ('تب و صفحه', 'بزن اینستا', 'go:chats:ig'),
      ('تب و صفحه', 'برو تب تلگرام', 'go:chats:tg'),
      ('تب و صفحه', 'تلگرام رو باز کن', 'go:chats:tg'),
      ('تب و صفحه', 'تب تلگرام', 'go:chats:tg'),
      ('تب و صفحه', 'تب همه', 'go:chats:all'),
      ('تب و صفحه', 'برو تب همه', 'go:chats:all'),
      ('تب و صفحه', 'برو تنظیمات', 'go:settings*'),
      ('تب و صفحه', 'تنظیمات رو باز کن', 'go:settings*'),
      ('تب و صفحه', 'تنظیمات', 'go:settings*'),
      ('تب و صفحه', 'برو سفارش ها', 'go:orders*'),
      ('تب و صفحه', 'سفارشا رو باز کن', 'go:orders*'),
      ('تب و صفحه', 'سفارش ها رو نشون بده', 'go:orders*'),
      ('تب و صفحه', 'مخاطبین رو باز کن', 'go:contacts*'),
      ('تب و صفحه', 'برو مخاطبین', 'go:contacts*'),
      ('تب و صفحه', 'برو استودیو', 'go:studio*'),
      ('تب و صفحه', 'استودیو رو باز کن', 'go:studio*'),
      ('تب و صفحه', 'رادار', 'go:radar'),
      ('تب و صفحه', 'رادار رو باز کن', 'go:radar'),
      ('تب و صفحه', 'کیا منتظرن', 'go:radar'),
      ('تب و صفحه', 'چند نفر منتظرن', 'go:radar'),
      ('تب و صفحه', 'کیا جواب نگرفتن', 'go:radar'),
      ('تب و صفحه', 'لیست کامل رو نشون بده', 'go:radar'),
      ('تب و صفحه', 'برو گفتگوها', 'go:chats*'),
      ('تب و صفحه', 'برو چت ها', 'go:chats*'),
      ('تب و صفحه', 'برو صفحه اصلی', 'go:chats*'),
      ('تب و صفحه', 'برو پایین', 'scroll:down'),
      ('تب و صفحه', 'اسکرول کن پایین', 'scroll:down'),
      ('تب و صفحه', 'برو بالا', 'scroll:top|scroll:up'),
      ('تب و صفحه', 'برگرد', 'back'),
      ('تب و صفحه', 'برگرد عقب', 'back'),
      ('حرف + دستور', 'سلام سلام خوبی خوش اومدی، خب چت اول رو باز کن', 'open:sara'),
      ('حرف + دستور', 'سلام سلام خوبی خوش اومدی خب چت اول رو باز کن', 'open:sara'),
      ('حرف + دستور', 'سلام خوبی چت اول رو باز کن', 'open:sara'),
      ('حرف + دستور', 'خب چت اول رو باز کن', 'open:sara'),
      ('حرف + دستور', 'حالا چت اول رو باز کن', 'open:sara'),
      ('حرف + دستور', 'آره داداش بیا بشین خب چت اول رو باز کن', 'open:sara'),
      ('حرف + دستور', 'ببین چت اول رو باز کن', 'open:sara'),
      ('حرف + دستور', 'مرسی حالا چت سارا رو باز کن', 'open:sara'),
      ('حرف + دستور', 'باشه بهت زنگ میزنم خب چت سارا رو باز کن', 'open:sara'),
      ('حرف + دستور', 'عزیزم یه لحظه چت اول رو باز کن', 'open:sara'),
      ('حرف + دستور', 'سلام خوبی خب برو تب اینستا', 'go:chats:ig'),
      ('حرف + دستور', 'چطوری خوبی برو تب اینستا', 'go:chats:ig'),
      ('حرف + دستور', 'نه بابا بعد برو تب اینستا', 'go:chats:ig'),
      ('حرف + دستور', 'یه لحظه صبر کن برو تب اینستا', 'go:chats:ig'),
      ('حرف (دستور نیست)', 'آره دیروز رفتم اونجا خیلی شلوغ بود', 'model|say:*'),
      ('حرف (دستور نیست)', 'نه بابا کی گفته', 'model|say:*'),
      ('حرف (دستور نیست)', 'به مامان بگو شام چی داریم', 'model|say:*'),
      ('حرف (دستور نیست)', 'امروز هوا خیلی سرده', 'model|say:*'),
      ('حرف (دستور نیست)', 'بچه ها بیاین ناهار', 'model|say:*'),
      ('حرف (دستور نیست)', 'ماشین رو کجا پارک کردی', 'model|say:*'),
      ('حرف (دستور نیست)', 'باز این کارو کردی', 'model|say:*'),
      ('حرف (دستور نیست)', 'اولین باره میبینمش', 'model|say:*'),
      ('حرف (دستور نیست)', 'چند تا نون بگیر', 'model|say:*'),
      ('حرف (دستور نیست)', 'در رو باز کن مهمون اومد', 'model|say:*'),
      ('نوشتن از لیست', 'به علی بگو فردا میفرستم', 'write:ali:فردا میفرستم'),
      ('نوشتن از لیست', 'به علی بنویس فردا میفرستم', 'write:ali:فردا میفرستم'),
      ('نوشتن از لیست', 'برای علی بنویس فردا میفرستم', 'write:ali:فردا میفرستم'),
      ('نوشتن از لیست', 'به دومی بگو فردا میفرستم', 'write:ali:فردا میفرستم'),
      ('نوشتن از لیست', 'به نفر دوم بگو فردا میفرستم', 'write:ali:فردا میفرستم'),
      ('نوشتن از لیست', 'واسه علی بنویس فردا میفرستم', 'write:ali:فردا میفرستم'),
      ('نوشتن از لیست', 'بنویس به علی فردا میفرستم', 'write:ali:فردا میفرستم'),
      ('نوشتن از لیست', 'به علی پیام بده فردا میفرستم', 'write:ali:فردا میفرستم'),
      ('نوشتن از لیست', 'علی رو بگو فردا میفرستم', 'write:ali:فردا میفرستم'),
      ('نوشتن از لیست', 'به علی رضایی بگو که فردا میفرستم', 'write:ali:فردا میفرستم'),
      ('پرسش', 'امروز چقدر فروختیم', 'say:*|go:*'),
      ('پرسش', 'فروش امروز', 'say:*|go:*'),
      ('پرسش', 'چند تا سفارش دارم', 'say:*|go:*'),
      ('پرسش', 'سفارش های ارسال نشده', 'say:*|go:*'),
      ('پرسش', 'موجودی ها چطوره', 'say:*|go:*'),
      ('پرسش', 'چه خبر', 'say:*|go:*'),
      ('پرسش', 'چند تا پیام نخونده دارم', 'say:*|go:*'),
      ('پرسش', 'رسیدها رو نشون بده', 'say:*|go:*'),
      ('ویس', 'برای علی ویس بگیر', 'voice:ali'),
      ('ویس', 'به علی ویس بفرست', 'voice:ali'),
      ('ویس', 'ویس بگیر برای علی', 'voice:ali'),
    ];
    const C = <(String, String, String)>[
      ('نوشتن در چت', 'براش بنویس ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'بنویس براش ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'بنویس ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'ش بنویس ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'برا ش بنویس ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'بهش بگو ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'بهش بنویس ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'براش بنویس که ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'واسش بنویس ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'راش بنویس ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'بگو بهش ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'بهش بگو که ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'براش تایپ کن ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'جواب بده ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'بنویس واسش ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'یه پیام بهش بده بگو ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'بنویس بهش ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'براش بفرست ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'خب براش بنویس ممنونم', 'write:sara:ممنونم'),
      ('نوشتن در چت', 'براشبنویس ممنونم', 'write:sara:ممنونم'),
      ('متن شبیه دستور', 'براش بنویس ویس بفرست برام', 'write:sara:ویس بفرست برام'),
      ('متن شبیه دستور', 'براش بنویس آدرست رو بفرست', 'write:sara:آدرست رو بفرست'),
      ('متن شبیه دستور', 'براش بنویس شماره ش چیه', 'write:sara:شماره ش چیه'),
      ('متن شبیه دستور', 'براش بنویس زنگ بزن بهم', 'write:sara:زنگ بزن بهم'),
      ('متن شبیه دستور', 'براش بنویس فاکتور بفرست', 'write:sara:فاکتور بفرست'),
      ('متن شبیه دستور', 'براش بنویس بفرست برام عکسشو', 'write:sara:بفرست برام عکسشو'),
      ('متن شبیه دستور', 'براش بنویس بگو ببینم کدوم رنگ رو میخوای', 'write:sara:بگو ببینم کدوم رنگ رو میخوای'),
      ('متن شبیه دستور', 'براش بنویس یه لحظه صبر کن', 'write:sara:یه لحظه صبر کن'),
      ('متن شبیه دستور', 'براش بنویس یه رنگ دیگه هم داریم', 'write:sara:یه رنگ دیگه هم داریم'),
      ('متن شبیه دستور', 'براش بنویس برو تو سایت سفارش ثبت کن', 'write:sara:برو تو سایت سفارش ثبت کن'),
      ('متن شبیه دستور', 'براش بنویس سلام خوبی', 'write:sara:سلام خوبی'),
      ('متن شبیه دستور', 'براش بنویس سلام خوبی خب کی میای', 'write:sara:سلام خوبی خب کی میای'),
      ('متن شبیه دستور', 'براش بنویس سایز ۳۸ موجوده', 'write:sara:سایز ۳۸ موجوده'),
      ('متن شبیه دستور', 'براش بنویس رسیدتون تایید شد', 'write:sara:رسیدتون تایید شد'),
      ('متن شبیه دستور', 'بهش بگو همه رنگ ها موجوده', 'write:sara:همه رنگ ها موجوده'),
      ('متن شبیه دستور', 'بهش بگو عکس بفرست ببینم', 'write:sara:عکس بفرست ببینم'),
      ('متن شبیه دستور', 'براش بنویس یادم بنداز فردا بفرستم', 'write:sara:یادم بنداز فردا بفرستم'),
      ('متن شبیه دستور', 'بهش بگو سفارشت آخر هفته میرسه', 'write:sara:سفارشت آخر هفته میرسه'),
      ('متن شبیه دستور', 'براش بنویس باز کن بسته رو ببین', 'write:sara:باز کن بسته رو ببین'),
      ('ابزار چت', 'ویس بگیر', 'voice:sara'),
      ('ابزار چت', 'براش ویس بفرست', 'voice:sara'),
      ('ابزار چت', 'ویس بگیر براش', 'voice:sara'),
      ('ابزار چت', 'یه ویس براش بگیر', 'voice:sara'),
      ('ابزار چت', 'فاکتور بزن', 'tool:فاکتور'),
      ('ابزار چت', 'براش فاکتور بزن', 'tool:فاکتور'),
      ('ابزار چت', 'فاکتور بفرست', 'tool:فاکتور'),
      ('ابزار چت', 'سفارش ثبت کن', 'tool:سفارش'),
      ('ابزار چت', 'براش سفارش ثبت کن', 'tool:سفارش'),
      ('ابزار چت', 'آدرس بگیر ازش', 'tool:آدرس'),
      ('ابزار چت', 'آدرس بخواه', 'tool:آدرس'),
      ('ابزار چت', 'یه عکس بفرست براش', 'tool:کتابخانه'),
      ('ابزار چت', 'رسمی ترش کن', 'rewrite:formal'),
      ('ابزار چت', 'رسمیش کن', 'rewrite:formal'),
      ('ابزار چت', 'صمیمی ترش کن', 'rewrite:friendly'),
      ('ابزار چت', 'کوتاه ترش کن', 'rewrite:shorter'),
      ('ابزار چت', 'کوتاهش کن', 'rewrite:shorter'),
      ('ابزار چت', 'بهترش کن', 'rewrite:better'),
      ('ابزار چت', 'مودبانه ترش کن', 'rewrite:better'),
      ('ابزار چت', 'به انگلیسی ترجمه کن', 'rewrite:en'),
      ('ابزار چت', 'برگرد', 'back|go:chats'),
      ('ابزار چت', 'دربیا', 'back|go:chats'),
      ('ابزار چت', 'بیا بیرون', 'back|go:chats'),
      ('ابزار چت', 'بهش زنگ بزن', 'confirm:زنگ بزن'),
      ('ابزار چت', 'آدرسش چیه', 'say:آدرس*'),
      ('ابزار چت', 'چندتا سفارش داشته', 'say:*هنوز*|say:سارا*'),
      ('ابزار چت', 'چقدر خرید کرده', 'say:*هنوز*|say:سارا*'),
      ('ابزار چت', 'بس کن', 'askoff'),
      ('ابزار چت', 'خلاصه این چت رو بگو', 'model|say:*'),
      ('از چت به چت', 'چت علی رو باز کن', 'open:ali'),
      ('از چت به چت', 'برو پیوی علی', 'open:ali'),
      ('از چت به چت', 'برو تو چت علی', 'open:ali'),
      ('از چت به چت', 'برو تب تلگرام', 'go:chats:tg'),
      ('از چت به چت', 'به علی بگو رسید', 'write:ali:رسید'),
      ('حرف وسط چت', 'آره دیروز رفتم اونجا خیلی شلوغ بود', 'model|say:*'),
      ('حرف وسط چت', 'بگو ببینم کی میای خونه', 'model|say:*'),
      ('حرف وسط چت', 'به مامان بگو شام چی داریم', 'model|say:*'),
      ('حرف وسط چت', 'بهش بگو خودت میدونی مامان', 'model|say:*'),
    ];
    final tot = <String, List<int>>{};
    void run(List<(String, String, String)> xs, String? chat) {
      for (final (g, said, want) in xs) {
        AssistantBrain.lastChoices = [];
        AssistantBrain.lastList = [];
        AssistantBrain.pendingWrite = null;
        AssistantBrain.pendingVoice = false;
        AssistantBrain.offer = null;
        String got;
        try {
          got = kind(AssistantBrain(st, chatId: chat, fa: true).handle(said));
        } catch (e) {
          got = 'CRASH $e';
        }
        final ok = want.split('|').any((w) => w.endsWith('*') ? got.startsWith(w.substring(0, w.length - 1)) : got == w);
        final t = tot.putIfAbsent(g, () => [0, 0, 0]);
        final r = ok ? 0 : (got == 'model' ? 1 : 2);
        t[r]++;
        print('${['OK', 'MODEL', 'WRONG'][r]}\t$g\t$said\t→ $got${ok ? '' : '\t(want $want)'}');
      }
    }

    // ── multi-turn / side effects ──
    void reset() { AssistantBrain.lastChoices = []; AssistantBrain.lastList = []; AssistantBrain.pendingWrite = null; AssistantBrain.pendingVoice = false; AssistantBrain.offer = null; }
    AsstReply h(String x, [String? chat]) => AssistantBrain(st, chatId: chat, fa: true).handle(x);
    reset();
    print('T2 A1 ${kind(h('براش بنویس', 'sara'))} pending=${AssistantBrain.pendingWrite}');
    print('T2 A2 early ${kind(h('سلام فردا میفرستم برات', 'sara'))} pending=${AssistantBrain.pendingWrite}');
    print('T2 A3 final ${kind(h('سلام فردا میفرستم برات عزیزم', 'sara'))}');
    reset();
    final sc = st.conversation('sara')!;
    print('T2 B0 followUp=${sc.followUp} tags=${st.customer('usara').tags}');
    print('T2 B1 ${h('یادم بنداز فردا ساعت ۵', 'sara').say} followUp=${sc.followUp}');
    print('T2 B2 ${h('براش بنویس یادم بنداز فردا بفرستم', 'sara').say} followUp=${sc.followUp}');
    print('T2 B3 ${h('برچسب مشتری خوب بزن', 'sara').say} tags=${st.customer('usara').tags}');
    reset();
    print('T2 C1 ${kind(h('برای یکی ویس بگیر'))} pv=${AssistantBrain.pendingVoice}');
    print('T2 C2 early ${kind(h('همون علی رضایی دیگه'))} pv=${AssistantBrain.pendingVoice}');
    print('T2 C3 final ${kind(h('همون علی رضایی دیگه'))}');
    reset();
    print('T2 D1 ${kind(h('منتظرها کیان'))} ');
    for (final x in ['کیا منتظرن', 'اولی', 'دومی', 'بعدی', 'برو تو اولی', 'همون رو باز کن', 'بعدی رو باز کن', 'قبلی', 'نفر بعد']) { print('T2 E $x → ${kind(h(x))}'); }
    reset();
    for (final x in ['چت سارا رو باز کن و بنویس سلام', 'چت علی رو باز کن براش بنویس فردا میفرستم', 'پیوی دوم رو باز کن و بگو رسید', 'چت اول رو باز کن بعد ویس بگیر', 'برو تب اینستا اولی رو باز کن', 'به سارا و علی بگو فردا تعطیلیم', 'به همه منتظرها بگو فردا تعطیلیم']) { print('T2 F $x → ${kind(h(x))}'); }
    run(L, null);
    run(C, 'sara');
    tot.forEach((g, t) => print('SUM\t$g\tok ${t[0]}\tmodel ${t[1]}\twrong ${t[2]}'));
  });
}

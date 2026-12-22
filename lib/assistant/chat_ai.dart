import 'dart:math';

import '../app_state.dart';
import '../data.dart';
import '../ai/privacy.dart';
import '../server.dart';
import 'smart.dart';

/// «/ai» inside a chat: writes a message for this customer into the box (never
/// sent on its own), or explains something (summary, translation) on a card.
/// Only this chat's last messages go to the model, through Inzo's server.
class ChatAi {
  static bool get available => SmartAssistant.available;

  /// Summary / translation / «what does she want?»: a card, not a message.
  static bool explains(String ask) => RegExp(r'(خلاصه|تحلیل|ترجمه|معنی|چی میگه|چی می گه|چی خواسته|summar|translat|explain|what does|meaning)', caseSensitive: false).hasMatch(ask);

  /// ✦: three versions of one reply.
  static const threeAsk = 'به آخرین پیام مشتری سه جواب جدا بنویس. دقیقاً سه خط و هر خط با شماره و علامت | شروع بشه:\n'
      '1| جواب عادی و روشن\n2| همون جواب، صمیمی و گرم\n3| همون جواب، خیلی کوتاه\n'
      'فقط متن خود جواب‌ها، بدون توضیح و بدون اسم لحن. اگه چیزی رو نمی‌دونی حدس نزن، بپرس.';

  static List<String> split3(String out) {
    final parts = out
        .split(RegExp(r'(?:^|\n)\s*[1-3۱-۳]\s*[|│)\].:ـ-]\s*'))
        .map((x) => x.trim().replaceAll(RegExp(r'^["«“]+|["»”]+$'), '').trim())
        .where((x) => x.isNotEmpty)
        .toList();
    final seen = <String>{};
    return [for (final p in parts) if (seen.add(p)) p].take(3).toList();
  }

  /// [onPiece] gets the answer so far while it's being written (word by word).
  static Future<String> run(AppState store, Conversation c, String ask, {required bool fa, String? draft, void Function(String soFar)? onPiece, String feature = 'chat'}) async {
    if (store.settings.aiOff) throw ApiError(403, 'ai_off', fa ? 'هوش مصنوعی رو از «حریم خصوصی» خاموش کردی' : 'AI is off (Privacy)');
    if (!await AiPrivacy.ensure(fa: store.isFa)) throw ApiError(403, 'no_consent', fa ? 'بدون موافقتت چیزی برای هوش مصنوعی فرستاده نمی‌شه' : 'Nothing goes to AI without your OK');
    final write = !explains(ask);
    final cust = store.customer(c.customerId);
    final msgs = c.messages.where((m) => !m.service && m.sender != Sender.system).toList();
    final last = msgs.sublist(max(0, msgs.length - 20));
    final lines = last.map((m) {
      final who = m.mine ? 'فروشنده' : cust.first(true);
      var body = m.kind == MsgKind.text ? m.text.replaceAll('\n', ' ') : '[${m.kind.name}]${m.text.trim().isEmpty ? '' : ' ${m.text.replaceAll('\n', ' ')}'}';
      // the customer's phone, address and numbers stay on the device
      if (!m.mine) body = AiPrivacy.redact(body);
      return '$who: ${body.length > 400 ? '${body.substring(0, 400)}…' : body}';
    }).join('\n');
    // a friend's chat (marked, or personal mode): no shop, no products, no prices
    final friend = c.personal || store.settings.personal;
    final products = friend ? '' : store.products.where((p) => p.active).take(20).map((p) {
      final left = p.stock.values.fold<int>(0, (a, b) => a + b);
      return '${p.name}: ${p.price} تومان${p.stock.isEmpty ? '' : (left > 0 ? ' (موجود)' : ' (ناموجود)')}';
    }).join('، ');
    // Saved Messages, a group or a channel: the seller's own notes, no customer to answer
    final notes = !c.isPrivate || c.kind == 'saved' || cust.special != null;
    final prompt = [
      if (notes)
        'این ${c.kind == 'saved' ? 'Saved Messages (یادداشت‌های خود فروشنده)' : 'یک گروه/کانال'} هست، نه چت با مشتری. متن رو برای خود فروشنده بنویس، کامل و بدون جای خالی «…». پیام‌های اخیرش:'
      else
        'گفتگو با ${cust.show(true)} در ${c.channel.nameFa}:',
      lines.isEmpty ? '(هنوز پیامی نیست)' : lines,
      if (products.isNotEmpty) '\nمحصولات فروشگاه: $products',
      if (friend) '\nاین چت شخصی و دوستانه‌ست، نه با مشتری: خودمونی و کوتاه جواب بده، هیچ محصول، قیمت یا پیشنهاد خریدی نیار.',
      if (!friend && !notes)
        '\nاگه پیام‌ها خودمونی یا شخصی‌ان (احوال‌پرسی، دعوت، شوخی) و ربطی به خرید ندارن، دوستانه و کوتاه جواب بده و محصول یا قیمت نیار.',
      if (fa) '\nعددها رو با رقم فارسی بنویس (مثل ۲٬۰۰۰٬۰۰۰).',
      if (!friend && store.settings.shopFactsFa().isNotEmpty) '\nاطلاعات فروشگاه (${store.settings.storeName}): ${store.settings.shopFactsFa()}',
      if (draft != null && draft.trim().isNotEmpty) '\nپیش‌نویس الان: $draft',
      '\nدرخواست فروشنده: ${ask.trim().isEmpty ? (notes ? 'یه متن کوتاه و کاربردی از روی همین یادداشت‌ها بنویس' : 'یه جواب مناسب به آخرین پیام مشتری بنویس') : ask.trim()}',
    ].join('\n');
    final body = {
      'task': write ? 'write' : 'explain',
      'lang': fa ? 'fa' : 'en',
      'mode': 'chat',
      // which button asked: its cost and daily cap are its own (panel › صدا و هوش مصنوعی)
      'feature': feature,
      'messages': [
        {'role': 'user', 'content': prompt},
      ],
    };
    var text = '';
    if (onPiece != null) {
      final b = StringBuffer();
      await for (final j in Server.stream('/assistant/chat', {...body, 'stream': true})) {
        final t = j['t'] as String?;
        if (t != null && t.isNotEmpty) {
          b.write(t);
          onPiece(b.toString());
        }
      }
      text = b.toString().trim();
    } else {
      final j = await Server.call('POST', '/assistant/chat', body: body, wait: const Duration(seconds: 45));
      text = ((j['message'] as Map?)?['content'] ?? '').toString().trim();
    }
    if (text.isEmpty) throw ApiError(502, 'empty', fa ? 'جوابی نیومد؛ دوباره امتحان کن' : 'No answer — try again');
    // a message, not a message about a message
    if (write) text = text.replaceAll(RegExp(r'^["«“]+|["»”]+$'), '').trim();
    if (fa && write) text = faNumbers(text);
    return text;
  }
}

final _url = RegExp(r'(https?://\S+|www\.\S+|\S+@\S+\.\S+|@[A-Za-z0-9_.]+)');

/// Latin digits in a Persian message become Persian ones («2,000,000» → «۲٬۰۰۰٬۰۰۰»);
/// links, emails and @usernames stay as they are.
String faNumbers(String s) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  String conv(String part) => part
      .replaceAllMapped(RegExp(r'(?<=\d),(?=\d{3})'), (_) => '٬')
      .replaceAllMapped(RegExp(r'\d'), (m) => fa[int.parse(m[0]!)]);
  final b = StringBuffer();
  var at = 0;
  for (final m in _url.allMatches(s)) {
    b.write(conv(s.substring(at, m.start)));
    b.write(m[0]);
    at = m.end;
  }
  b.write(conv(s.substring(at)));
  return b.toString();
}

import '../data.dart';

/// Rule-based stand-in for the real AI (stage 6). Same interface the real
/// model will use later: suggest a reply, decide if it can auto-answer, summarize.
class FakeAI {
  static bool _has(String t, List<String> words) {
    final s = t.toLowerCase();
    return words.any((w) => s.contains(w));
  }

  static Product? _product(String text, List<Product> products) {
    for (final p in products) {
      if (_has(text, p.keywords)) return p;
    }
    return null;
  }

  static String _money(int v, bool fa) {
    final s = v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
    if (!fa) return '$s Toman';
    const d = '۰۱۲۳۴۵۶۷۸۹';
    return '${s.replaceAllMapped(RegExp(r'\d'), (m) => d[int.parse(m[0]!)])} تومان';
  }

  /// Can the assistant answer this message confidently on its own?
  static bool canAutoAnswer(String text) =>
      !_has(text, ['عمده', 'تخفیف', 'wholesale', 'discount', 'فاکتور', 'invoice', 'مرجوع', 'return']);

  /// A suggested reply to the customer's last message.
  static String suggest({
    required String customerText,
    required String firstName,
    required List<Product> products,
    required bool fa,
    required bool formal,
  }) {
    final hi = fa ? (formal ? 'سلام، وقت بخیر.' : 'سلام $firstName جان!') : (formal ? 'Hello,' : 'Hi $firstName!');
    final p = _product(customerText, products);

    if (_has(customerText, ['عمده', 'wholesale', 'تخفیف', 'discount'])) {
      return fa
          ? '$hi برای خرید عمده تخفیف ویژه داریم. ${formal ? 'لطفاً تعداد و مدل مدنظرتون رو بفرمایید' : 'تعداد و مدل مدنظرت رو بگو'} تا قیمت دقیق رو اعلام کنیم.'
          : '$hi we offer special prices for wholesale orders. Tell us the models and quantities and we will send an exact quote.';
    }
    if (_has(customerText, ['فاکتور', 'invoice'])) {
      return fa
          ? '$hi ${formal ? 'فاکتور سفارشتون همین الان براتون ارسال می‌شه.' : 'فاکتورت رو همین الان برات می‌فرستم.'}'
          : '$hi I am sending your invoice right now.';
    }
    if (_has(customerText, ['ارسال', 'شیراز', 'مشهد', 'تهران', 'پست', 'ship', 'delivery'])) {
      final tail = p != null && p.stock > 0
          ? (fa ? ' ${p.name} هم موجوده.' : ' ${p.nameEn} is in stock too.')
          : '';
      return fa
          ? '$hi ارسال به شهرستان‌ها ۲ تا ۳ روز کاری طول می‌کشه و برای خرید بالای ۲ میلیون رایگانه.$tail ${formal ? 'در صورت تمایل اطلاعات پرداخت ارسال شود؟' : 'اطلاعات پرداخت رو برات بفرستم؟'}'
          : '$hi delivery takes 2–3 business days and is free over 2M Toman.$tail Shall I send the payment details?';
    }
    if (p != null) {
      if (p.stock <= 0) {
        return fa
            ? '$hi متأسفانه ${p.name} فعلاً تموم شده. ${formal ? 'به محض شارژ اطلاع‌رسانی می‌کنیم.' : 'شارژ شد خبرت می‌کنم 🙏'}'
            : '$hi sorry, the ${p.nameEn} is out of stock right now. We will let you know when it is back.';
      }
      return fa
          ? '$hi ${p.name} موجوده و قیمتش ${_money(p.price, true)}ه. ${formal ? 'در صورت تمایل اطلاعات پرداخت ارسال شود؟' : 'اطلاعات پرداخت رو برات بفرستم؟'}'
          : '$hi the ${p.nameEn} is in stock at ${_money(p.price, false)}. Shall I send the payment details?';
    }
    if (_has(customerText, ['ممنون', 'مرسی', 'thanks', 'thank'])) {
      return fa ? (formal ? 'خواهش می‌کنم، خوشحالیم که راضی بودید.' : 'خواهش می‌کنم $firstName جان 💜') : 'You are welcome, $firstName!';
    }
    return fa
        ? '$hi ${formal ? 'ممنون از پیامتون. چطور می‌تونم کمکتون کنم؟' : 'چطور می‌تونم کمکت کنم؟'}'
        : '$hi thanks for your message. How can I help?';
  }

  /// One-paragraph summary of the conversation.
  static String summarize(Conversation c, String customerName, bool fa) {
    final fromCustomer = c.messages.where((m) => m.sender == Sender.customer).length;
    final last = c.lastFromCustomer?.show(fa) ?? '';
    final handed = c.messages.any((m) => m.kind == MsgKind.handoff);
    final paid = c.messages.any((m) => m.kind == MsgKind.photo && m.paid);
    if (fa) {
      return '$customerName تا الان $fromCustomer پیام فرستاده. آخرین درخواستش: «$last».'
          '${handed ? ' ربات یه جا مطمئن نبوده و گفتگو به تو سپرده شده.' : ''}'
          '${paid ? ' پرداختش ثبت شده.' : ''}'
          '${c.awaitingReply ? ' الان منتظر جواب توئه.' : ' فعلاً منتظر جوابی نیست.'}';
    }
    return '$customerName sent $fromCustomer messages. Latest request: "$last".'
        '${handed ? ' The assistant was unsure at one point and handed it to you.' : ''}'
        '${paid ? ' Payment is recorded.' : ''}'
        '${c.awaitingReply ? ' Waiting for your reply now.' : ' Nothing pending.'}';
  }
}

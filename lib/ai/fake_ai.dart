import '../data.dart';

/// Rule-based stand-in for the real AI (stage 6). Same interface the real
/// model will use later: suggest a reply, decide if it can auto-answer, summarize.
class FakeAI {
  static bool _has(String t, List<String> words) {
    final s = t.toLowerCase();
    return words.any((w) => s.contains(w));
  }

  /// A suggested reply to the customer's last message.
  /// It never invents stock or prices — those come from you (or the real AI with your catalog later).
  static String suggest({
    required String customerText,
    required String firstName,
    required bool fa,
    required bool formal,
  }) {
    final hi = fa ? (formal ? 'سلام، وقت بخیر.' : 'سلام $firstName جان!') : (formal ? 'Hello,' : 'Hi $firstName!');
    if (_has(customerText, ['عمده', 'wholesale', 'تخفیف', 'discount'])) {
      return fa
          ? '$hi برای خرید عمده شرایط ویژه داریم. ${formal ? 'لطفاً تعداد و مدل مدنظرتون رو بفرمایید' : 'تعداد و مدل مدنظرت رو بگو'} تا قیمت دقیق اعلام کنیم.'
          : '$hi we have special terms for wholesale. Tell us the models and quantities and we will send an exact quote.';
    }
    if (_has(customerText, ['فاکتور', 'invoice'])) {
      return fa ? '$hi ${formal ? 'فاکتور سفارشتون همین الان ارسال می‌شه.' : 'فاکتورت رو همین الان برات می‌فرستم.'}' : '$hi I am sending your invoice right now.';
    }
    if (_has(customerText, ['ارسال', 'شیراز', 'مشهد', 'تهران', 'پست', 'ship', 'delivery'])) {
      return fa
          ? '$hi ارسال با پست پیشتاز انجام می‌شه و معمولاً ۲ تا ۴ روز کاری طول می‌کشه 📦'
          : '$hi we ship by express post; it usually takes 2–4 business days 📦';
    }
    if (_has(customerText, ['موجود', 'دارید', 'هست', 'available', 'in stock', 'do you have'])) {
      return fa
          ? '$hi ${formal ? 'الان موجودی رو بررسی می‌کنم و خدمتتون اطلاع می‌دم.' : 'الان موجودی رو چک می‌کنم و خبرت می‌کنم 🌸'}'
          : '$hi let me check the stock and get right back to you.';
    }
    if (_has(customerText, ['قیمت', 'چنده', 'price', 'how much'])) {
      return fa
          ? '$hi ${formal ? 'لطفاً مدل و سایز مدنظرتون رو بفرمایید تا قیمت دقیق اعلام کنم.' : 'مدل و سایز مدنظرت رو بگو تا قیمت دقیق بدم.'}'
          : '$hi tell me the model and size and I will give you the exact price.';
    }
    if (_has(customerText, ['ممنون', 'مرسی', 'thanks', 'thank'])) {
      return fa ? (formal ? 'خواهش می‌کنم، خوشحالیم که راضی بودید.' : 'خواهش می‌کنم $firstName جان 💜') : 'You are welcome, $firstName!';
    }
    return fa ? '$hi ${formal ? 'چطور می‌تونم کمکتون کنم؟' : 'چطور می‌تونم کمکت کنم؟'}' : '$hi how can I help?';
  }

  /// The assistant only auto-answers questions it can answer without inventing facts.
  static bool canAutoAnswer(String text) =>
      _has(text, ['ارسال', 'پست', 'ship', 'delivery', 'ممنون', 'مرسی', 'thanks']) && !_has(text, ['عمده', 'wholesale', 'فاکتور', 'invoice', 'مرجوع']);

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

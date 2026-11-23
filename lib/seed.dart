import 'data.dart';

/// Sample shop for the App Review test account (and the hidden presentation tool).
class Seed {
  static int _n = 0;
  static String id(String p) => '$p${DateTime.now().microsecondsSinceEpoch}${_n++}';

  static List<QuickReply> quickReplies() => [
        QuickReply(id: 'q1', shortcut: 'قیمت', text: 'قیمت به‌روز همه‌ی محصولات توی هایلایت پیج هست؛ اگه مدل خاصی مدنظرتونه بفرمایید تا دقیق بگم 🌸'),
        QuickReply(id: 'q2', shortcut: 'ارسال', text: 'ارسال به تهران ۱ تا ۲ روز و شهرستان‌ها ۲ تا ۴ روز کاری با پست پیشتاز انجام می‌شه 📦'),
        QuickReply(id: 'q3', shortcut: 'کارت', text: 'شماره کارت برای واریز: ۶۰۳۷-۹۹۷۵-۱۲۳۴-۵۶۷۸ به نام فروشگاه. لطفاً بعد از واریز عکس رسید رو بفرستید 🙏'),
        QuickReply(id: 'q4', shortcut: 'سایز', text: 'راهنمای سایز توی هایلایت «سایز» هست؛ اگه قد و وزنتون رو بفرمایید سایز مناسب رو پیشنهاد می‌دم.'),
      ];

  /// Starting ready-replies for a real shop: no fake card numbers or names.
  static List<QuickReply> starterReplies() => [
        QuickReply(id: 'q1', shortcut: 'قیمت', text: 'قیمت به‌روز همه‌ی محصولات توی هایلایت پیج هست؛ اگه مدل خاصی مدنظرتونه بفرمایید تا دقیق بگم 🌸'),
        QuickReply(id: 'q2', shortcut: 'ارسال', text: 'ارسال به تهران ۱ تا ۲ روز و شهرستان‌ها ۲ تا ۴ روز کاری با پست پیشتاز انجام می‌شه 📦'),
        QuickReply(id: 'q4', shortcut: 'سایز', text: 'راهنمای سایز توی هایلایت «سایز» هست؛ اگه قد و وزنتون رو بفرمایید سایز مناسب رو پیشنهاد می‌دم.'),
      ];

  static (List<Customer>, List<Conversation>, List<Order>) world() {
    final now = DateTime.now();
    DateTime ago(int minutes) => now.subtract(Duration(minutes: minutes));

    Customer cust(String id, String fa, String en, int tint, int ink, List<String> tags, int daysAgo) =>
        Customer(id: id, name: fa, nameEn: en, tint: tint, ink: ink, tags: tags, createdAt: now.subtract(Duration(days: daysAgo)));

    final customers = [
      cust('u1', 'کوثر احمدی', 'Kowsar Ahmadi', 0xFFFCE7EF, 0xFF8E1F4A, ['loyal', 'size42'], 120),
      cust('u2', 'سبحان محسنی', 'Sobhan Mohseni', 0xFFE2F4EA, 0xFF145C33, ['new'], 6),
      cust('u3', 'نیلوفر سلیمی', 'Niloofar Salimi', 0xFFE3EEFA, 0xFF1A5794, [], 40),
      cust('u4', 'پدرام قزلباش', 'Pedram Ghezelbash', 0xFFF1ECFD, 0xFF4A2FB0, ['wholesale', 'vip'], 200),
      cust('u5', 'سپهر نعمتی', 'Sepehr Nemati', 0xFFFFF1D6, 0xFF7A4800, [], 15),
      cust('u6', 'مهدی قنبری', 'Mahdi Ghanbari', 0xFFEAEAF0, 0xFF3A3A44, ['loyal'], 90),
      cust('u7', 'نیما بشیری', 'Nima Bashiri', 0xFFE6F3F7, 0xFF155E6E, [], 30),
    ];

    Message m(Sender s, String fa, String en, int minAgo, {MsgKind kind = MsgKind.text}) =>
        Message(id: id('m'), sender: s, kind: kind, text: fa, textEn: en, at: ago(minAgo));

    final conversations = [
      Conversation(id: 'c1', customerId: 'u1', channel: Channel.ig, unread: 2, status: ConvStatus.waiting, messages: [
        m(Sender.customer, 'سلام، این کتونی سایز ۴۲ مشکی موجوده؟', 'Hi, is this sneaker available in size 42, black?', 6),
        m(Sender.me, 'سلام! بله، سایز ۴۲ مشکی موجوده. قیمتش ۲,۹۵۰,۰۰۰ تومانه.', 'Hi! Yes, size 42 in black is in stock. It is 2,950,000 Toman.', 5),
        m(Sender.customer, 'ارسال به شیراز چند روز طول می‌کشه؟ هزینه‌ش با کیه؟', 'How long does shipping to Shiraz take, and who pays for it?', 3),
        m(Sender.system, 'ربات مطمئن نبود — گفتگو به تو سپرده شد', 'Assistant unsure — handed to you', 3, kind: MsgKind.handoff),
      ]),
      Conversation(id: 'c8', customerId: 'u1', channel: Channel.tg, status: ConvStatus.done, messages: [
        m(Sender.customer, 'مانتوی کرم رسید، خیلی قشنگه ممنون 🌸', 'The cream coat arrived, it is lovely, thanks 🌸', 60 * 26),
        m(Sender.me, 'خوشحالیم که پسندیدید کوثر جان 💜', 'So glad you like it, Kowsar 💜', 60 * 26 - 5),
      ]),
      Conversation(id: 'c2', customerId: 'u2', channel: Channel.wa, status: ConvStatus.done, messages: [
        m(Sender.customer, 'سلام، شال نخی موجوده؟', 'Hi, is the cotton scarf in stock?', 9),
        m(Sender.me, 'سلام! بله شال نخی موجوده، قیمتش ۳۹۰,۰۰۰ تومانه. اطلاعات پرداخت رو براتون بفرستم؟', 'Hi! Yes, the cotton scarf is in stock, 390,000 Toman. Shall I send the payment details?', 8),
        m(Sender.customer, 'آره لطفاً', 'Yes please', 6),
        m(Sender.me, 'مبلغ قابل پرداخت: ۳۹۰,۰۰۰ تومان\nشماره کارت: ۶۰۳۷-۹۹۷۵-۱۲۳۴-۵۶۷۸\nبه نام: فروشگاه نمونه\nلطفاً بعد از واریز، عکس رسید رو بفرستید 🙏',
            'Amount due: 390,000 Toman\nCard number: 6037-9975-1234-5678\nName: Sample Store\nPlease send a photo of the receipt after paying 🙏', 5),
      ]),
      Conversation(id: 'c3', customerId: 'u3', channel: Channel.tg, unread: 1, status: ConvStatus.waiting, messages: [
        m(Sender.customer, 'سلام، مانتو کتان رنگ کرم هم دارید؟', 'Hi, do you have the linen coat in cream?', 14),
        m(Sender.me, 'سلام! بله مانتو کتان کرم موجوده، قیمتش ۱,۴۵۰,۰۰۰ تومانه 🌸', 'Hi! Yes, the cream linen coat is in stock, 1,450,000 Toman 🌸', 13),
        m(Sender.customer, 'سایز L هم هست؟', 'Is size L available too?', 11),
      ]),
      Conversation(id: 'c4', customerId: 'u4', channel: Channel.ig, status: ConvStatus.waiting, messages: [
        m(Sender.customer, 'سلام وقت بخیر، برای خرید عمده کتونی قیمت می‌دید؟ حدود ۳۰ جفت', 'Hello, could you quote a wholesale price for sneakers? About 30 pairs', 22),
        m(Sender.system, 'ربات مطمئن نبود — گفتگو به تو سپرده شد', 'Assistant unsure — handed to you', 22, kind: MsgKind.handoff),
      ]),
      Conversation(id: 'c5', customerId: 'u5', channel: Channel.wa, status: ConvStatus.done, messages: [
        m(Sender.customer, 'کیف چرم مشکی رو دارید هنوز؟', 'Do you still have the black leather bag?', 40, kind: MsgKind.voice),
        m(Sender.me, 'سلام! متأسفانه کیف چرم مشکی فعلاً تموم شده. به محض شارژ خبرتون می‌کنیم 🙏', 'Hi! Sorry, the black leather bag is out of stock right now. We will let you know as soon as it is back 🙏', 39),
      ]),
      Conversation(id: 'c6', customerId: 'u6', channel: Channel.tg, unread: 1, status: ConvStatus.waiting, messages: [
        m(Sender.customer, 'سلام، فاکتور سفارشم رو می‌فرستید لطفاً؟', 'Hi, could you send the invoice for my order?', 65),
      ]),
      Conversation(id: 'c9', customerId: 'u2', channel: Channel.tg, status: ConvStatus.bot, messages: [
        m(Sender.customer, 'ارسال به اصفهان چند روز طول می‌کشه؟', 'How long does shipping to Isfahan take?', 95),
        m(Sender.bot, 'سلام سبحان جان! ارسال با پست پیشتاز انجام می‌شه و معمولاً ۲ تا ۴ روز کاری طول می‌کشه 📦', 'Hi Sobhan! We ship by express post; it usually takes 2–4 business days 📦', 94),
      ]),
      Conversation(id: 'c7', customerId: 'u7', channel: Channel.ig, status: ConvStatus.done, messages: [
        m(Sender.customer, 'سفارشم رسید، ممنون از ارسال سریع 🙌', 'My order arrived, thanks for the fast delivery 🙌', 190),
        m(Sender.me, 'خواهش می‌کنم نیما جان، مبارکتون باشه 🌟', 'You are welcome, Nima, enjoy it 🌟', 185),
      ]),
    ];

    OrderItem item(String pid, String fa, String en, int price, int qty) =>
        OrderItem(productId: pid, name: fa, nameEn: en, price: price, qty: qty);

    final orders = [
      Order(id: 'o1', number: 1041, customerId: 'u1', status: OrderStatus.delivered, createdAt: now.subtract(const Duration(days: 30)),
          items: [item('p2', 'مانتو کتان کرم', 'Cream linen coat', 1450000, 1), item('p4', 'شال نخی', 'Cotton scarf', 390000, 2)]),
      Order(id: 'o2', number: 1052, customerId: 'u1', status: OrderStatus.delivered, createdAt: now.subtract(const Duration(days: 2)),
          items: [item('p2', 'مانتو کتان کرم', 'Cream linen coat', 1450000, 1)]),
      Order(id: 'o3', number: 1055, customerId: 'u2', status: OrderStatus.pending, createdAt: now.subtract(const Duration(minutes: 5)),
          items: [item('p4', 'شال نخی', 'Cotton scarf', 390000, 1)]),
      Order(id: 'o4', number: 1048, customerId: 'u6', status: OrderStatus.paid, createdAt: now.subtract(const Duration(days: 1)),
          items: [item('p1', 'کتونی رانینگ مشکی', 'Black running sneaker', 2950000, 1)]),
      Order(id: 'o5', number: 1039, customerId: 'u7', status: OrderStatus.delivered, createdAt: now.subtract(const Duration(days: 9)),
          items: [item('p1', 'کتونی رانینگ مشکی', 'Black running sneaker', 2950000, 1), item('p4', 'شال نخی', 'Cotton scarf', 390000, 1)]),
      Order(id: 'o6', number: 1050, customerId: 'u4', status: OrderStatus.shipped, createdAt: now.subtract(const Duration(days: 4)), tracking: '1234567890',
          items: [item('p1', 'کتونی رانینگ مشکی', 'Black running sneaker', 2950000, 10)]),
    ];

    return (customers, conversations, orders);
  }

  /// Incoming messages the demo channel sends from time to time.
  static const incoming = <(String, String)>[
    ('سلام، کتونی مشکی سایز ۴۰ هم دارید؟', 'Hi, do you have the black sneaker in size 40?'),
    ('قیمت مانتو کتان چنده؟', 'How much is the linen coat?'),
    ('ارسال به مشهد چند روز طول می‌کشه؟', 'How long does shipping to Mashhad take?'),
    ('شال نخی چه رنگ‌هایی داره؟', 'What colors does the cotton scarf come in?'),
    ('سلام، برای سفارش عمده تخفیف دارید؟', 'Hi, do you give discounts for wholesale orders?'),
    ('کیف چرم کی شارژ می‌شه؟', 'When will the leather bag be back in stock?'),
    ('فاکتور سفارشم رو می‌فرستید؟', 'Could you send my order invoice?'),
  ];
}

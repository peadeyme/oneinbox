import 'dart:ui' show Color;

/// The seller's online store: built with Inzo, or an existing site connected to it.
class StoreSite {
  StoreSite({
    required this.mode,
    this.name = '',
    this.subdomain = '',
    this.templateId = 'atelier',
    this.category = '',
    this.accent,
    List<SiteProduct>? products,
    List<DiscountCode>? discounts,
    List<ShipMethod>? shipping,
  })  : products = products ?? [],
        discounts = discounts ?? [],
        shipping = shipping ?? ShipMethod.defaults();

  /// 'built' (made with Inzo) | 'connected' (the seller's own site, e.g. WooCommerce).
  String mode;
  String name;
  String subdomain;
  String templateId;
  String category;
  /// Accent color override (ARGB); null = the template's own.
  int? accent;
  String tagline = '';
  String logoPath = '';

  final List<SiteProduct> products;
  final List<DiscountCode> discounts;
  final List<ShipMethod> shipping;

  // ── Payment ──
  /// Card-to-card with receipt upload (works on the free Inzo address).
  bool cardToCard = true;
  /// Payment gateway (needs the seller's own domain and eNamad).
  String gateway = ''; // '' | zarinpal | idpay | payir
  String gatewayMerchant = '';
  bool cashOnDelivery = false;

  // ── Own domain ──
  String customDomain = '';
  /// eNamad badge code the seller pastes (shown in the footer).
  String enamadCode = '';

  // ── The site's own pages (eNamad asks for about / contact / rules) ──
  String aboutText = '';
  String rulesText = '';
  String contactPhone = '';
  String contactEmail = '';
  String contactAddress = '';
  /// The customer gets the order code by SMS.
  bool smsOrder = false;

  // ── Connected site (WooCommerce) ──
  String wooUrl = '';
  String wooKey = '';
  String wooSecret = '';
  int wooProducts = -1;

  /// Published on the internet, and where (<name>.inzoshop.ir).
  bool published = false;
  String liveUrl = '';
  DateTime? publishedAt;

  bool get isBuilt => mode == 'built';
  String get address => _live.isNotEmpty ? _live.replaceFirst(RegExp(r'^https?://'), '') : '$subdomain.inzoshop.ir';
  // addresses from before the move to <name>.inzoshop.ir aren't shown any more
  String get _live => liveUrl.contains('shop.inzochat.ir') ? '' : liveUrl;

  Map<String, dynamic> toJson() => {
        'mode': mode,
        'name': name,
        'subdomain': subdomain,
        'templateId': templateId,
        'category': category,
        'accent': accent,
        'tagline': tagline,
        'logoPath': logoPath,
        'products': products.map((e) => e.toJson()).toList(),
        'discounts': discounts.map((e) => e.toJson()).toList(),
        'shipping': shipping.map((e) => e.toJson()).toList(),
        'cardToCard': cardToCard,
        'gateway': gateway,
        'gatewayMerchant': gatewayMerchant,
        'cashOnDelivery': cashOnDelivery,
        'customDomain': customDomain,
        'enamadCode': enamadCode,
        'aboutText': aboutText,
        'rulesText': rulesText,
        'contactPhone': contactPhone,
        'contactEmail': contactEmail,
        'contactAddress': contactAddress,
        'smsOrder': smsOrder,
        'wooUrl': wooUrl,
        'wooKey': wooKey,
        'wooSecret': wooSecret,
        'wooProducts': wooProducts,
        'published': published,
        if (liveUrl.isNotEmpty) 'liveUrl': liveUrl,
        if (publishedAt != null) 'publishedAt': publishedAt!.toIso8601String(),
      };

  factory StoreSite.fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> list(String k) => ((j[k] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    T v<T>(String k, T d) => j[k] is T ? j[k] as T : d;
    final s = StoreSite(
      mode: v('mode', 'built'),
      name: v('name', ''),
      subdomain: v('subdomain', ''),
      templateId: v('templateId', 'atelier'),
      category: v('category', ''),
      accent: j['accent'] as int?,
      products: list('products').map(SiteProduct.fromJson).toList(),
      discounts: list('discounts').map(DiscountCode.fromJson).toList(),
      shipping: j['shipping'] == null ? null : list('shipping').map(ShipMethod.fromJson).toList(),
    );
    s.tagline = v('tagline', '');
    s.logoPath = v('logoPath', '');
    s.cardToCard = v('cardToCard', true);
    s.gateway = v('gateway', '');
    s.gatewayMerchant = v('gatewayMerchant', '');
    s.cashOnDelivery = v('cashOnDelivery', false);
    s.customDomain = v('customDomain', '');
    s.enamadCode = v('enamadCode', '');
    s.aboutText = v('aboutText', '');
    s.rulesText = v('rulesText', '');
    s.contactPhone = v('contactPhone', '');
    s.contactEmail = v('contactEmail', '');
    s.contactAddress = v('contactAddress', '');
    s.smsOrder = v('smsOrder', false);
    s.wooUrl = v('wooUrl', '');
    s.wooKey = v('wooKey', '');
    s.wooSecret = v('wooSecret', '');
    s.wooProducts = v('wooProducts', -1);
    s.published = v('published', false);
    s.liveUrl = v('liveUrl', '');
    s.publishedAt = DateTime.tryParse(v('publishedAt', ''));
    return s;
  }
}

/// One color of a product (name + swatch).
class SiteColor {
  SiteColor(this.name, this.argb);
  final String name;
  final int argb;

  Map<String, dynamic> toJson() => {'name': name, 'argb': argb};
  factory SiteColor.fromJson(Map<String, dynamic> j) => SiteColor(j['name'] as String? ?? '', (j['argb'] as num?)?.toInt() ?? 0xFF888888);
}

/// One change to a variant's stock.
class StockMove {
  StockMove({required this.productId, required this.color, required this.size, required this.delta, required this.why, this.orderNo, required this.at});
  final String productId;
  final String color;
  final String size;
  final int delta;
  /// 'in' (goods arrived) | 'count' (corrected by hand) | 'order' (sold) | 'cancel' (order canceled)
  final String why;
  final int? orderNo;
  final DateTime at;

  Map<String, dynamic> toJson() => {'p': productId, 'c': color, 's': size, 'd': delta, 'w': why, if (orderNo != null) 'o': orderNo, 'at': at.toIso8601String()};
  factory StockMove.fromJson(Map<String, dynamic> j) => StockMove(
        productId: (j['p'] ?? '').toString(),
        color: (j['c'] ?? '').toString(),
        size: (j['s'] ?? '').toString(),
        delta: (j['d'] as num?)?.toInt() ?? 0,
        why: (j['w'] ?? '').toString(),
        orderNo: (j['o'] as num?)?.toInt(),
        at: DateTime.tryParse((j['at'] ?? '').toString()) ?? DateTime.now(),
      );
}

class SiteProduct {
  SiteProduct({
    required this.id,
    required this.name,
    this.price = 0,
    this.comparePrice = 0,
    this.cost = 0,
    this.description = '',
    this.category = '',
    List<String>? images,
    List<SiteColor>? colors,
    List<String>? sizes,
    Map<String, int>? stock,
    this.visible = false,
    this.active = true,
    this.pickup = false,
    this.imgAt = 0,
    this.sourcePostId,
  })  : images = images ?? [],
        colors = colors ?? [],
        sizes = sizes ?? [],
        stock = stock ?? {};

  final String id;
  String name;
  int price;
  /// Price before discount (0 = no discount shown).
  int comparePrice;
  /// What one costs you (purchase price); only on this phone, for profit in reports.
  int cost;
  String description;
  String category;
  /// Local image paths (first one is the cover).
  final List<String> images;
  final List<SiteColor> colors;
  final List<String> sizes;
  /// Stock per variant: key = "color|size" ('' when there is no color or size).
  final Map<String, int> stock;
  /// Shown on the online store (off for a new product until the owner turns it on).
  bool visible;

  /// On sale at all: an inactive product isn't offered anywhere (assistant, orders, store).
  bool active;

  /// Handed over in person (no courier): the smart seller takes a deposit, or payment on delivery.
  bool pickup;

  /// When this device last changed the photos (ms): a device that never touched them
  /// doesn't overwrite another's photos when syncing.
  int imgAt;

  /// Telegram channel post this product came from ("chatId:messageId").
  String? sourcePostId;

  static String vKey(String color, String size) => '$color|$size';

  /// Every color × size combination (at least one).
  List<(String, String)> get variants {
    final cs = colors.isEmpty ? [''] : colors.map((c) => c.name).toList();
    final ss = sizes.isEmpty ? [''] : sizes;
    return [for (final c in cs) for (final s in ss) (c, s)];
  }

  int stockOf(String color, String size) => stock[vKey(color, size)] ?? 0;
  int get totalStock => variants.fold(0, (a, v) => a + stockOf(v.$1, v.$2));
  bool get inStock => totalStock > 0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'price': price,
        'comparePrice': comparePrice,
        if (cost > 0) 'cost': cost,
        'description': description,
        'category': category,
        'images': images,
        'colors': colors.map((e) => e.toJson()).toList(),
        'sizes': sizes,
        'stock': stock,
        'visible': visible,
        if (!active) 'active': false,
        if (pickup) 'pickup': true,
        if (imgAt > 0) 'imgAt': imgAt,
        'sourcePostId': sourcePostId,
      };

  factory SiteProduct.fromJson(Map<String, dynamic> j) => SiteProduct(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        price: (j['price'] as num?)?.toInt() ?? 0,
        comparePrice: (j['comparePrice'] as num?)?.toInt() ?? 0,
        cost: (j['cost'] as num?)?.toInt() ?? 0,
        description: j['description'] as String? ?? '',
        category: j['category'] as String? ?? '',
        images: ((j['images'] as List?) ?? const []).map((e) => e.toString()).toList(),
        colors: ((j['colors'] as List?) ?? const []).map((e) => SiteColor.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        sizes: ((j['sizes'] as List?) ?? const []).map((e) => e.toString()).toList(),
        stock: ((j['stock'] as Map?) ?? const {}).map((k, v) => MapEntry(k.toString(), (v as num).toInt())),
        visible: j['visible'] as bool? ?? true,
        active: j['active'] as bool? ?? true,
        pickup: j['pickup'] == true,
        imgAt: (j['imgAt'] as num?)?.toInt() ?? 0,
        sourcePostId: j['sourcePostId'] as String?,
      );
}

class DiscountCode {
  DiscountCode({required this.code, this.percent = 0, this.amount = 0, this.expires, this.maxUses = 0, this.used = 0, this.active = true});

  String code;
  /// Either a percentage (1–100) or a fixed amount in toman.
  int percent;
  int amount;
  DateTime? expires;
  /// 0 = unlimited.
  int maxUses;
  int used;
  bool active;

  bool get expired => expires != null && DateTime.now().isAfter(expires!);
  bool get usedUp => maxUses > 0 && used >= maxUses;
  bool get usable => active && !expired && !usedUp;

  Map<String, dynamic> toJson() => {
        'code': code,
        'percent': percent,
        'amount': amount,
        'expires': expires?.toIso8601String(),
        'maxUses': maxUses,
        'used': used,
        'active': active,
      };

  factory DiscountCode.fromJson(Map<String, dynamic> j) => DiscountCode(
        code: j['code'] as String? ?? '',
        percent: (j['percent'] as num?)?.toInt() ?? 0,
        amount: (j['amount'] as num?)?.toInt() ?? 0,
        expires: j['expires'] == null ? null : DateTime.tryParse(j['expires'] as String),
        maxUses: (j['maxUses'] as num?)?.toInt() ?? 0,
        used: (j['used'] as num?)?.toInt() ?? 0,
        active: j['active'] as bool? ?? true,
      );
}

class ShipMethod {
  ShipMethod({required this.id, required this.name, this.price = 0, this.cityPrice = -1, this.enabled = true, this.days = ''});

  final String id;
  String name;
  int price;
  /// Price inside the seller's own city (-1 = same as [price]).
  int cityPrice;
  bool enabled;
  String days;

  static List<ShipMethod> defaults() => [
        ShipMethod(id: 'post', name: 'پست پیشتاز', price: 85000, days: '۳ تا ۵ روز کاری'),
        ShipMethod(id: 'tipax', name: 'تیپاکس', price: 120000, days: '۱ تا ۳ روز کاری', enabled: false),
        ShipMethod(id: 'courier', name: 'پیک (فقط شهر خودم)', price: 0, cityPrice: 70000, days: 'همان روز', enabled: false),
      ];

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'price': price, 'cityPrice': cityPrice, 'enabled': enabled, 'days': days};

  factory ShipMethod.fromJson(Map<String, dynamic> j) => ShipMethod(
        id: j['id'] as String? ?? 'x',
        name: j['name'] as String? ?? '',
        price: (j['price'] as num?)?.toInt() ?? 0,
        cityPrice: (j['cityPrice'] as num?)?.toInt() ?? -1,
        enabled: j['enabled'] as bool? ?? true,
        days: j['days'] as String? ?? '',
      );
}

// ─────────────────────────── Templates ───────────────────────────

/// How a template lays out its home page.
enum SiteLayout { editorial, bold, soft, playful, luxe, grid, warm, clean }

class SiteTemplate {
  const SiteTemplate({
    required this.id,
    required this.nameFa,
    required this.nameEn,
    required this.forFa,
    required this.forEn,
    required this.keywords,
    required this.layout,
    required this.bg,
    required this.surface,
    required this.ink,
    required this.sub,
    required this.accent,
    required this.onAccent,
    required this.tones,
    required this.radius,
    required this.logo,
    this.dark = false,
  });

  final String id;
  final String nameFa;
  final String nameEn;
  final String forFa;
  final String forEn;
  /// Words the category search matches (Persian and English).
  final List<String> keywords;
  final SiteLayout layout;
  final Color bg;
  final Color surface;
  final Color ink;
  final Color sub;
  final Color accent;
  final Color onAccent;
  /// Placeholder tones for product photos.
  final List<Color> tones;
  final double radius;
  /// Sample store name shown in the preview.
  final String logo;
  final bool dark;

  String name(bool fa) => fa ? nameFa : nameEn;
  String forWho(bool fa) => fa ? forFa : forEn;
}

const siteTemplates = <SiteTemplate>[
  SiteTemplate(
    id: 'atelier', nameFa: 'آتلیه', nameEn: 'Atelier', forFa: 'پوشاک مینیمال', forEn: 'Minimal clothing',
    keywords: ['پوشاک', 'لباس', 'مانتو', 'پیراهن', 'شلوار', 'بافت', 'زنانه', 'مردانه', 'clothing', 'fashion', 'apparel', 'minimal'],
    layout: SiteLayout.editorial,
    bg: Color(0xFFF6F4F0), surface: Color(0xFFFFFFFF), ink: Color(0xFF111111), sub: Color(0xFF5A554E),
    accent: Color(0xFF111111), onAccent: Color(0xFFF6F4F0),
    tones: [Color(0xFFE2DBD0), Color(0xFFD6CEC2), Color(0xFFDED6CB), Color(0xFFCFC6B8)],
    radius: 4, logo: 'ATELIER',
  ),
  SiteTemplate(
    id: 'volt', nameFa: 'ولت', nameEn: 'Volt', forFa: 'ورزشی و استریت', forEn: 'Sport & streetwear',
    keywords: ['ورزشی', 'کفش', 'کتونی', 'اسنیکر', 'هودی', 'استریت', 'باشگاه', 'sport', 'sneakers', 'shoes', 'streetwear', 'gym'],
    layout: SiteLayout.bold, dark: true,
    bg: Color(0xFF0E0E10), surface: Color(0xFF1C1C21), ink: Color(0xFFF2F2F2), sub: Color(0xFFA8A8B0),
    accent: Color(0xFFC6F432), onAccent: Color(0xFF0E0E10),
    tones: [Color(0xFF2A2A31), Color(0xFF26262C), Color(0xFF2E2E35), Color(0xFF25252B)],
    radius: 22, logo: 'VOLT.',
  ),
  SiteTemplate(
    id: 'velvet', nameFa: 'مخمل', nameEn: 'Velvet', forFa: 'لباس زیر، خواب و زیبایی', forEn: 'Lingerie, sleepwear & beauty',
    keywords: ['لباس زیر', 'زیر', 'لباس خواب', 'زیبایی', 'آرایشی', 'بهداشتی', 'مراقبت پوست', 'lingerie', 'sleepwear', 'beauty', 'cosmetics', 'skincare'],
    layout: SiteLayout.soft,
    bg: Color(0xFFF7EFEB), surface: Color(0xFFFFFFFF), ink: Color(0xFF3B1F2B), sub: Color(0xFF6E5560),
    accent: Color(0xFF3B1F2B), onAccent: Color(0xFFF7EFEB),
    tones: [Color(0xFFEAD3CC), Color(0xFFE6D5D0), Color(0xFFE1C9C3), Color(0xFFE9D8D2)],
    radius: 22, logo: 'مخمل',
  ),
  SiteTemplate(
    id: 'kiddo', nameFa: 'نی‌نی', nameEn: 'Kiddo', forFa: 'کودک و نوزاد', forEn: 'Kids & baby',
    keywords: ['کودک', 'بچه', 'نوزاد', 'سیسمونی', 'اسباب بازی', 'اسباب‌بازی', 'kids', 'baby', 'toys', 'children'],
    layout: SiteLayout.playful,
    bg: Color(0xFFFFF9EE), surface: Color(0xFFFFFFFF), ink: Color(0xFF2B2A4A), sub: Color(0xFF66658A),
    accent: Color(0xFFFF7A59), onAccent: Color(0xFFFFFFFF),
    tones: [Color(0xFFFFE3D6), Color(0xFFD9F0FF), Color(0xFFE6F7DD), Color(0xFFFFF0B8)],
    radius: 26, logo: 'نی‌نی',
  ),
  SiteTemplate(
    id: 'gold', nameFa: 'زرین', nameEn: 'Gold', forFa: 'طلا، جواهر و ساعت', forEn: 'Jewelry & watches',
    keywords: ['طلا', 'جواهر', 'زیورآلات', 'نقره', 'ساعت', 'اکسسوری', 'دستبند', 'گردنبند', 'jewelry', 'gold', 'silver', 'watch', 'accessories'],
    layout: SiteLayout.luxe, dark: true,
    bg: Color(0xFF14110D), surface: Color(0xFF1F1A14), ink: Color(0xFFF3EAD8), sub: Color(0xFFB9AC93),
    accent: Color(0xFFD4B26A), onAccent: Color(0xFF14110D),
    tones: [Color(0xFF2B241B), Color(0xFF332A1F), Color(0xFF2A2219), Color(0xFF30281D)],
    radius: 2, logo: 'ZARRIN',
  ),
  SiteTemplate(
    id: 'bazaar', nameFa: 'بازار', nameEn: 'Bazaar', forFa: 'فروشگاه عمومی و چنددسته', forEn: 'General store',
    keywords: ['عمومی', 'همه چیز', 'لوازم', 'دیجیتال', 'موبایل', 'لوازم جانبی', 'هدیه', 'general', 'electronics', 'gadgets', 'gifts', 'store'],
    layout: SiteLayout.grid,
    bg: Color(0xFFF3F5F9), surface: Color(0xFFFFFFFF), ink: Color(0xFF151A26), sub: Color(0xFF5B6475),
    accent: Color(0xFF2F5BEA), onAccent: Color(0xFFFFFFFF),
    tones: [Color(0xFFE3E8F2), Color(0xFFDDE4F0), Color(0xFFE8ECF4), Color(0xFFDCE2EE)],
    radius: 14, logo: 'Bazaar',
  ),
  SiteTemplate(
    id: 'nest', nameFa: 'لانه', nameEn: 'Nest', forFa: 'خانه، دکور و آشپزخانه', forEn: 'Home & decor',
    keywords: ['خانه', 'دکور', 'دکوراسیون', 'آشپزخانه', 'ظروف', 'شمع', 'گیاه', 'روتختی', 'home', 'decor', 'kitchen', 'candles', 'plants'],
    layout: SiteLayout.warm,
    bg: Color(0xFFF4EFE6), surface: Color(0xFFFFFCF6), ink: Color(0xFF2E2A22), sub: Color(0xFF6B6354),
    accent: Color(0xFF5E7350), onAccent: Color(0xFFFFFFFF),
    tones: [Color(0xFFE5DCCB), Color(0xFFDCE3D2), Color(0xFFEADFD0), Color(0xFFD9D1C1)],
    radius: 16, logo: 'لانه',
  ),
  SiteTemplate(
    id: 'pure', nameFa: 'ناب', nameEn: 'Pure', forFa: 'خوراکی، ارگانیک و عطر', forEn: 'Food, organic & perfume',
    keywords: ['خوراکی', 'غذا', 'ارگانیک', 'عسل', 'قهوه', 'چای', 'ادویه', 'عطر', 'ادکلن', 'شیرینی', 'food', 'organic', 'coffee', 'tea', 'perfume'],
    layout: SiteLayout.clean,
    bg: Color(0xFFFFFFFF), surface: Color(0xFFF5F7F2), ink: Color(0xFF1D2A1F), sub: Color(0xFF5C6B5E),
    accent: Color(0xFF1F7A4D), onAccent: Color(0xFFFFFFFF),
    tones: [Color(0xFFE7EFE2), Color(0xFFF2EBDD), Color(0xFFE2ECE6), Color(0xFFEFE8DA)],
    radius: 18, logo: 'NAB',
  ),
];

SiteTemplate templateById(String id) => siteTemplates.firstWhere((t) => t.id == id, orElse: () => siteTemplates.first);

/// Templates ordered by how well they match a category search.
List<SiteTemplate> templatesFor(String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return siteTemplates;
  int score(SiteTemplate t) {
    var s = 0;
    for (final k in t.keywords) {
      if (k.contains(q) || q.contains(k)) s += 3;
    }
    if (t.forFa.contains(q) || t.forEn.toLowerCase().contains(q) || t.nameFa.contains(q) || t.nameEn.toLowerCase().contains(q)) s += 2;
    return s;
  }

  final list = [...siteTemplates]..sort((a, b) => score(b).compareTo(score(a)));
  return list;
}

// ─────────────────────────── Post → product ───────────────────────────

/// Persian color words with a swatch, used when reading a post caption.
const kColorWords = <String, int>{
  'مشکی': 0xFF1E1E1E, 'سیاه': 0xFF1E1E1E, 'سفید': 0xFFF7F7F5, 'شیری': 0xFFEDE8DF, 'کرم': 0xFFE9DCC4,
  'بژ': 0xFFD9C6A5, 'طوسی': 0xFF9A9A9A, 'خاکستری': 0xFF9A9A9A, 'نقره‌ای': 0xFFC0C0C0, 'قرمز': 0xFFD32F2F,
  'زرشکی': 0xFF7B1E2B, 'صورتی': 0xFFF2A7BC, 'گلبهی': 0xFFF4B6A6, 'نارنجی': 0xFFF57C00, 'زرد': 0xFFF4C430,
  'خردلی': 0xFFC9A227, 'سبز': 0xFF2E7D32, 'زیتونی': 0xFF8A9A5B, 'یشمی': 0xFF2F8F6F, 'آبی': 0xFF1E63C6,
  'سرمه‌ای': 0xFF1F2A4F, 'سرمه ای': 0xFF1F2A4F, 'فیروزه‌ای': 0xFF2BB3B1, 'بنفش': 0xFF6A3FB5, 'یاسی': 0xFFB9A3D9,
  'قهوه‌ای': 0xFF6E4B32, 'قهوه ای': 0xFF6E4B32, 'شکلاتی': 0xFF4E3221, 'نسکافه‌ای': 0xFFA67B5B, 'طلایی': 0xFFD4B26A,
};

const _sizeWords = ['XXS', 'XS', 'S', 'M', 'L', 'XL', 'XXL', 'XXXL', '2XL', '3XL', 'فری‌سایز', 'فری سایز', 'Free'];

String _latinDigits(String s) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  const ar = '٠١٢٣٤٥٦٧٨٩';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = fa.indexOf(ch);
    final j = ar.indexOf(ch);
    b.write(i >= 0 ? '$i' : (j >= 0 ? '$j' : ch));
  }
  return b.toString();
}

/// Reads a channel post caption and guesses name, price, colors and sizes.
/// The seller always checks the result before it goes on the site.
SiteProduct productFromCaption(String id, String caption) {
  final text = _latinDigits(caption).replaceAll('٬', ',').replaceAll('،', '، ');
  final lines = text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

  // Name: first line without emoji-only or price lines.
  var name = '';
  for (final l in lines) {
    final clean = l.replaceAll(RegExp(r'[^؀-ۿa-zA-Z0-9\s\-‌]'), '').trim();
    if (clean.length < 3) continue;
    if (RegExp(r'(قیمت|تومان|تومن|price)', caseSensitive: false).hasMatch(clean)) continue;
    name = clean.length > 60 ? clean.substring(0, 60) : clean;
    break;
  }

  // Price: the number next to تومان / تومن / ت / هزار / میلیون, or after "قیمت".
  var price = 0;
  final m = RegExp(r'(\d[\d,\.]*)\s*(میلیون|هزار)?\s*(تومان|تومن|ت(?![؀-ۿ])|T\b)?', caseSensitive: false).allMatches(text);
  for (final x in m) {
    var raw = x.group(1)!.replaceAll(',', '');
    // "1.250.000" and "850.000" use dots as thousands separators; "1.5 میلیون" is a decimal.
    if ('.'.allMatches(raw).length > 1 || RegExp(r'\.\d{3}$').hasMatch(raw)) raw = raw.replaceAll('.', '');
    final unit = x.group(2);
    final cur = x.group(3);
    final before = text.substring(0, x.start);
    final nearPrice = before.length >= 12 ? before.substring(before.length - 12).contains('قیمت') : before.contains('قیمت');
    if (cur == null && unit == null && !nearPrice) continue;
    var n = double.tryParse(raw) ?? 0;
    if (unit == 'میلیون') n *= 1000000;
    if (unit == 'هزار') n *= 1000;
    if (n >= 1000) {
      price = n.round();
      break;
    }
  }

  final colors = <SiteColor>[];
  kColorWords.forEach((word, argb) {
    if (text.contains(word) && !colors.any((c) => c.argb == argb)) colors.add(SiteColor(word.replaceAll(' ', '‌'), argb));
  });

  final sizes = <String>[];
  for (final s in _sizeWords) {
    if (RegExp('(^|[^A-Za-z])${RegExp.escape(s)}(\$|[^A-Za-z])').hasMatch(text) && !sizes.contains(s)) sizes.add(s);
  }
  // Numeric sizes like "سایز 38 تا 44" or "36 38 40".
  final sizeLine = lines.firstWhere((l) => l.contains('سایز') || l.toLowerCase().contains('size'), orElse: () => '');
  if (sizeLine.isNotEmpty && sizes.isEmpty) {
    final nums = RegExp(r'\b(\d{2})\b').allMatches(sizeLine).map((e) => int.parse(e.group(1)!)).where((n) => n >= 16 && n <= 50).toList();
    if (nums.length == 2 && sizeLine.contains('تا') && nums[1] > nums[0]) {
      for (var n = nums[0]; n <= nums[1]; n += (nums[1] - nums[0]) > 8 ? 2 : 1) {
        sizes.add('$n');
      }
    } else {
      sizes.addAll(nums.map((n) => '$n'));
    }
  }

  final p = SiteProduct(id: id, name: name.isEmpty ? 'محصول جدید' : name, price: price, description: caption.trim(), colors: colors, sizes: sizes);
  for (final v in p.variants) {
    p.stock[SiteProduct.vKey(v.$1, v.$2)] = 1;
  }
  return p;
}

/// Lowercase a–z, 0–9 and '-', 3–30 characters, not reserved.
String? subdomainError(String s, bool fa) {
  const reserved = {'www', 'admin', 'api', 'app', 'pay', 'mail', 'shop', 'store', 'inzo', 'support', 'help', 'blog', 'cdn', 'static', 'test', 'assets', 'login', 'webmail', 'cpanel', 'whm', 'ftp', 'smtp', 'imap', 'pop', 'ns1', 'ns2', 'autodiscover', 'autoconfig', 'cpcalendars', 'cpcontacts', 'webdisk'};
  if (s.length < 3) return fa ? 'حداقل ۳ حرف' : 'At least 3 characters';
  if (s.length > 30) return fa ? 'حداکثر ۳۰ حرف' : 'At most 30 characters';
  if (!RegExp(r'^[a-z][a-z0-9-]*[a-z0-9]$').hasMatch(s)) return fa ? 'فقط حروف کوچک انگلیسی، عدد و خط تیره (اولش حرف)' : 'Only a–z, 0–9 and dashes (starting with a letter)';
  if (reserved.contains(s)) return fa ? 'این اسم رزرو شده' : 'This name is reserved';
  return null;
}

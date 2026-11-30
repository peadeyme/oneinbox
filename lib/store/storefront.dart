import 'dart:io';

import 'package:flutter/material.dart';

import 'site.dart';

/// Persian price: "۱٬۲۵۰٬۰۰۰".
String toman(int v) {
  final s = v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '٬');
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  return s.replaceAllMapped(RegExp(r'\d'), (m) => fa[int.parse(m[0]!)]);
}

/// Sample products shown in a template preview before the seller adds their own.
List<SiteProduct> sampleProducts(SiteTemplate t) {
  final names = switch (t.layout) {
    SiteLayout.bold => ['کتونی رانینگ', 'هودی تکنیکال', 'شلوار جاگر', 'کوله‌ی ضدآب'],
    SiteLayout.soft => ['ست ساتن کلاسیک', 'لباس خواب نخی', 'ست توری', 'ربدوشامبر مخمل'],
    SiteLayout.playful => ['سرهمی نخی', 'کلاه بافت', 'عروسک پولیشی', 'کفش اول قدم'],
    SiteLayout.luxe => ['گردنبند طلا', 'دستبند ظریف', 'انگشتر نگین', 'ساعت کلاسیک'],
    SiteLayout.grid => ['هدفون بی‌سیم', 'پاوربانک', 'قاب گوشی', 'ساعت هوشمند'],
    SiteLayout.warm => ['شمع معطر', 'گلدان سرامیکی', 'روتختی کتان', 'ماگ دست‌ساز'],
    SiteLayout.clean => ['عسل طبیعی', 'قهوه‌ی تخصصی', 'چای ارگانیک', 'عطر گیاهی'],
    _ => ['پیراهن کتان', 'شلوار راسته', 'بافت یقه‌گرد', 'کت کوتاه'],
  };
  const prices = [1250000, 980000, 1490000, 2850000];
  return [
    for (var i = 0; i < 4; i++)
      SiteProduct(id: 's$i', name: names[i], price: prices[i], comparePrice: i == 1 ? 1180000 : 0, colors: [
        SiteColor('', t.tones[i].toARGB32()),
        SiteColor('', t.ink.toARGB32()),
      ]),
  ];
}

/// The seller's storefront, drawn the way customers will see it on their phone.
class Storefront extends StatelessWidget {
  const Storefront({super.key, required this.site, this.scroll = true, this.onProduct});

  final StoreSite site;
  /// false = a fixed, non-scrolling snapshot (for template thumbnails).
  final bool scroll;
  final ValueChanged<SiteProduct>? onProduct;

  @override
  Widget build(BuildContext context) {
    final t = templateById(site.templateId);
    final accent = site.accent == null ? t.accent : Color(site.accent!);
    final real = site.products.where((p) => p.visible && p.active).toList();
    final products = real.isEmpty ? sampleProducts(t) : real;
    final name = site.name.isEmpty ? t.logo : site.name;
    final sections = <Widget>[
      _TopBar(t: t, name: name),
      _Hero(t: t, accent: accent, tagline: site.tagline),
      if (t.layout == SiteLayout.grid || t.layout == SiteLayout.playful || t.layout == SiteLayout.editorial) _Categories(t: t, products: products),
      if (t.layout == SiteLayout.bold) _Marquee(accent: accent, onAccent: t.onAccent),
      _ProductGrid(t: t, accent: accent, products: products, onProduct: onProduct, title: _gridTitle(t)),
      if (t.layout == SiteLayout.soft || t.layout == SiteLayout.warm || t.layout == SiteLayout.clean) _Trust(t: t, accent: accent),
      _ChatCard(t: t, accent: accent),
      _Footer(t: t, site: site),
    ];
    final body = Container(
      color: t.bg,
      child: DefaultTextStyle(
        style: TextStyle(fontFamily: 'Vazirmatn', color: t.ink, fontSize: 14, height: 1.5),
        child: scroll
            ? ListView(padding: EdgeInsets.zero, children: sections)
            : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: sections),
      ),
    );
    return Directionality(textDirection: TextDirection.rtl, child: body);
  }

  String _gridTitle(SiteTemplate t) => switch (t.layout) {
        SiteLayout.bold => 'پرفروش‌ها',
        SiteLayout.soft => 'محبوب‌ترین‌ها',
        SiteLayout.luxe => 'کالکشن ویژه',
        SiteLayout.grid => 'پیشنهادهای امروز',
        SiteLayout.playful => 'تازه رسیده‌ها',
        _ => 'جدیدترین‌ها',
      };
}

/// A storefront shrunk into a card (template picker, store hub).
class StorefrontThumb extends StatelessWidget {
  const StorefrontThumb({super.key, required this.site, this.height = 360});

  final StoreSite site;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = templateById(site.templateId);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: height,
        color: t.bg,
        child: IgnorePointer(
          child: FittedBox(
            fit: BoxFit.fitWidth,
            alignment: Alignment.topCenter,
            child: SizedBox(width: 390, child: Storefront(site: site, scroll: false)),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.t, required this.name});
  final SiteTemplate t;
  final String name;

  @override
  Widget build(BuildContext context) {
    final latin = RegExp(r'^[A-Za-z0-9 .\-]+$').hasMatch(name);
    final logo = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: latin ? 'Poppins' : 'Vazirmatn',
        fontWeight: FontWeight.w700,
        fontSize: t.layout == SiteLayout.bold ? 22 : 19,
        letterSpacing: latin && t.layout != SiteLayout.bold ? 3 : 0,
        color: t.ink,
      ),
    );
    Widget icon(IconData i) => SizedBox(width: 40, height: 40, child: Icon(i, size: 21, color: t.ink));
    final centered = t.layout == SiteLayout.editorial || t.layout == SiteLayout.soft || t.layout == SiteLayout.luxe;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (t.layout == SiteLayout.editorial || t.layout == SiteLayout.grid)
        Container(
          color: t.layout == SiteLayout.grid ? t.accent : t.ink,
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 16),
          child: Text('ارسال رایگان برای خریدهای بالای ۲ میلیون تومان',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: t.layout == SiteLayout.grid ? t.onAccent : t.bg)),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
        child: centered
            ? Row(children: [
                icon(Icons.menu_rounded),
                Expanded(child: Center(child: logo)),
                icon(Icons.shopping_bag_outlined),
              ])
            : Row(children: [
                const SizedBox(width: 6),
                Expanded(child: logo),
                icon(Icons.search_rounded),
                icon(Icons.shopping_bag_outlined),
              ]),
      ),
      if (t.layout == SiteLayout.grid)
        Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Icon(Icons.search_rounded, size: 19, color: t.sub),
            const SizedBox(width: 8),
            Text('جستجو در فروشگاه', style: TextStyle(color: t.sub, fontSize: 13)),
          ]),
        ),
    ]);
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.t, required this.accent, required this.tagline});
  final SiteTemplate t;
  final Color accent;
  final String tagline;

  @override
  Widget build(BuildContext context) {
    final line = tagline.isNotEmpty
        ? tagline
        : switch (t.layout) {
            SiteLayout.bold => 'سریع‌تر\nاز دیروز.',
            SiteLayout.soft => 'برای خودت،\nنرم‌تر از همیشه.',
            SiteLayout.playful => 'برای کوچولوهای\nدوست‌داشتنی',
            SiteLayout.luxe => 'درخشش\nماندگار',
            SiteLayout.grid => 'هر چی لازم داری،\nیک‌جا.',
            SiteLayout.warm => 'خونه‌ای که\nدوستش داری.',
            SiteLayout.clean => 'طبیعی،\nتازه، ناب.',
            _ => 'سادگی،\nکه دیده می‌شه.',
          };
    final btn = Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
      decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(t.radius >= 14 ? 26 : t.radius)),
      child: Text('مشاهده‌ی محصولات', style: TextStyle(color: t.onAccent, fontWeight: FontWeight.w700, fontSize: 13.5)),
    );
    final shape = Container(
      width: 150,
      height: 200,
      decoration: BoxDecoration(color: Color.lerp(t.tones[0], t.ink, 0.08), borderRadius: const BorderRadius.vertical(top: Radius.circular(75), bottom: Radius.circular(10))),
    );
    switch (t.layout) {
      case SiteLayout.bold:
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          height: 380,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(t.radius + 6)),
          child: Stack(children: [
            Positioned(left: -30, bottom: 50, child: Transform.rotate(angle: -0.2, child: Container(width: 240, height: 130, decoration: BoxDecoration(color: t.tones[2], borderRadius: BorderRadius.circular(70))))),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(14)),
                child: Text('دراپ جدید', style: TextStyle(color: t.onAccent, fontSize: 12, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 14),
              Text(line, style: TextStyle(fontSize: 44, height: 1.15, fontWeight: FontWeight.w700, color: t.ink)),
            ]),
            Positioned(right: 0, bottom: 0, child: btn),
          ]),
        );
      case SiteLayout.soft:
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          height: 420,
          decoration: BoxDecoration(color: t.tones[0], borderRadius: const BorderRadius.vertical(top: Radius.circular(190), bottom: Radius.circular(26))),
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
            shape,
            const SizedBox(height: 18),
            Text(line, textAlign: TextAlign.center, style: TextStyle(fontSize: 28, height: 1.5, fontWeight: FontWeight.w700, color: t.ink)),
            const SizedBox(height: 12),
            btn,
          ]),
        );
      case SiteLayout.playful:
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          height: 300,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(color: t.tones[1], borderRadius: BorderRadius.circular(t.radius + 4)),
          child: Stack(children: [
            Positioned(left: -20, top: -20, child: CircleAvatar(radius: 60, backgroundColor: t.tones[3])),
            Positioned(left: 60, bottom: -30, child: CircleAvatar(radius: 46, backgroundColor: t.tones[0])),
            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [
              Text(line, style: TextStyle(fontSize: 30, height: 1.4, fontWeight: FontWeight.w700, color: t.ink)),
              const SizedBox(height: 14),
              btn,
            ]),
          ]),
        );
      case SiteLayout.luxe:
        return Container(
          height: 420,
          margin: const EdgeInsets.only(top: 4),
          color: t.surface,
          child: Stack(alignment: Alignment.center, children: [
            Positioned(top: 40, child: Container(width: 170, height: 220, decoration: BoxDecoration(border: Border.all(color: accent.withValues(alpha: 0.6)), color: t.tones[1]))),
            Positioned(
              bottom: 36,
              child: Column(children: [
                Text(line.replaceAll('\n', ' '), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: t.ink, letterSpacing: 1)),
                const SizedBox(height: 6),
                Container(width: 40, height: 1, color: accent),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 11),
                  decoration: BoxDecoration(border: Border.all(color: accent)),
                  child: Text('کشف کالکشن', style: TextStyle(color: accent, fontSize: 13)),
                ),
              ]),
            ),
          ]),
        );
      case SiteLayout.grid:
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          height: 190,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(t.radius + 4)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(line, style: TextStyle(fontSize: 22, height: 1.45, fontWeight: FontWeight.w700, color: t.onAccent)),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(color: t.onAccent, borderRadius: BorderRadius.circular(20)),
                  child: Text('خرید', style: TextStyle(color: accent, fontWeight: FontWeight.w700, fontSize: 12.5)),
                ),
              ]),
            ),
            Container(width: 110, height: 130, decoration: BoxDecoration(color: t.onAccent.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(18))),
          ]),
        );
      case SiteLayout.warm:
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(line, style: TextStyle(fontSize: 27, height: 1.45, fontWeight: FontWeight.w700, color: t.ink)),
                const SizedBox(height: 14),
                btn,
              ]),
            ),
            const SizedBox(width: 12),
            Container(width: 150, height: 250, decoration: BoxDecoration(color: t.tones[0], borderRadius: BorderRadius.circular(t.radius))),
          ]),
        );
      case SiteLayout.clean:
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(line, style: TextStyle(fontSize: 38, height: 1.3, fontWeight: FontWeight.w700, color: t.ink)),
            const SizedBox(height: 14),
            btn,
            const SizedBox(height: 18),
            Container(height: 200, decoration: BoxDecoration(color: t.tones[0], borderRadius: BorderRadius.circular(t.radius + 6))),
          ]),
        );
      case SiteLayout.editorial:
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          height: 430,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(color: t.tones[0], borderRadius: BorderRadius.circular(t.radius)),
          child: Stack(children: [
            Align(alignment: const Alignment(0, -0.35), child: shape),
            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [
              Text('کالکشن جدید', style: TextStyle(fontSize: 12, color: t.sub, letterSpacing: 1)),
              const SizedBox(height: 4),
              Text(line, style: TextStyle(fontSize: 30, height: 1.35, fontWeight: FontWeight.w700, color: t.ink)),
              const SizedBox(height: 14),
              btn,
            ]),
          ]),
        );
    }
  }
}

class _Categories extends StatelessWidget {
  const _Categories({required this.t, required this.products});
  final SiteTemplate t;
  final List<SiteProduct> products;

  @override
  Widget build(BuildContext context) {
    final cats = <String>[];
    for (final p in products) {
      if (p.category.isNotEmpty && !cats.contains(p.category)) cats.add(p.category);
    }
    if (cats.length < 3) {
      final extra = switch (t.layout) {
        SiteLayout.grid => ['موبایل', 'صوتی', 'لوازم جانبی', 'هدیه'],
        SiteLayout.playful => ['نوزاد', 'دخترانه', 'پسرانه', 'اسباب‌بازی'],
        _ => ['پیراهن', 'شلوار', 'بافت'],
      };
      cats.addAll(extra.where((c) => !cats.contains(c)).toList());
    }
    final shown = cats.take(t.layout == SiteLayout.editorial ? 3 : 4).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('دسته‌بندی‌ها', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: t.ink)),
        const SizedBox(height: 12),
        Row(children: [
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: Column(children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: Container(
                    decoration: BoxDecoration(
                      color: t.tones[i % t.tones.length],
                      borderRadius: BorderRadius.circular(t.layout == SiteLayout.playful ? 100 : t.radius),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(shown[i], maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: t.ink)),
              ]),
            ),
          ],
        ]),
      ]),
    );
  }
}

class _Marquee extends StatelessWidget {
  const _Marquee({required this.accent, required this.onAccent});
  final Color accent;
  final Color onAccent;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 20),
        color: accent,
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 16),
        child: Text('ارسال سریع · تعویض رایگان سایز · پرداخت امن · ارسال سریع',
            maxLines: 1, overflow: TextOverflow.clip, softWrap: false, style: TextStyle(color: onAccent, fontWeight: FontWeight.w700, fontSize: 14)),
      );
}

class ProductImage extends StatelessWidget {
  const ProductImage({super.key, required this.product, required this.tone, required this.radius, this.width = 400});
  final SiteProduct product;
  final Color tone;
  final double radius;
  final int width;

  @override
  Widget build(BuildContext context) {
    final path = product.images.isEmpty ? null : product.images.first;
    final has = path != null && File(path).existsSync();
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        color: tone,
        child: has ? Image.file(File(path), fit: BoxFit.cover, cacheWidth: width, gaplessPlayback: true) : null,
      ),
    );
  }
}

class _ProductGrid extends StatelessWidget {
  const _ProductGrid({required this.t, required this.accent, required this.products, required this.title, this.onProduct});
  final SiteTemplate t;
  final Color accent;
  final List<SiteProduct> products;
  final String title;
  final ValueChanged<SiteProduct>? onProduct;

  @override
  Widget build(BuildContext context) {
    final cards = <Widget>[
      for (var i = 0; i < products.length; i++) _card(products[i], t.tones[i % t.tones.length]),
    ];
    final rows = <Widget>[];
    for (var i = 0; i < cards.length; i += 2) {
      rows.add(Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: cards[i]),
          const SizedBox(width: 12),
          Expanded(child: i + 1 < cards.length ? cards[i + 1] : const SizedBox()),
        ]),
      ));
    }
    final centered = t.layout == SiteLayout.soft || t.layout == SiteLayout.luxe;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
      child: Column(crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(title, textAlign: centered ? TextAlign.center : TextAlign.start, style: TextStyle(fontSize: t.layout == SiteLayout.bold ? 21 : 18, fontWeight: FontWeight.w700, color: t.ink)),
          ),
          if (!centered) Text('همه', style: TextStyle(fontSize: 12.5, color: t.sub)),
        ]),
        const SizedBox(height: 14),
        ...rows,
      ]),
    );
  }

  Widget _card(SiteProduct p, Color tone) {
    final boxed = t.layout == SiteLayout.bold || t.layout == SiteLayout.grid;
    final ratio = switch (t.layout) {
      SiteLayout.bold || SiteLayout.grid || SiteLayout.clean => 1.0,
      SiteLayout.soft => 4 / 5,
      _ => 3 / 4,
    };
    final soldOut = p.id.startsWith('s') ? false : !p.inStock;
    final content = Column(crossAxisAlignment: t.layout == SiteLayout.soft ? CrossAxisAlignment.center : CrossAxisAlignment.start, children: [
      AspectRatio(
        aspectRatio: ratio,
        child: Stack(fit: StackFit.expand, children: [
          ProductImage(product: p, tone: tone, radius: boxed ? t.radius - 6 : t.radius),
          if (p.comparePrice > p.price && p.price > 0)
            Positioned(
              top: 8,
              right: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: boxed ? accent : t.bg, borderRadius: BorderRadius.circular(t.radius >= 14 ? 10 : 2)),
                child: Text('٪${toman(((p.comparePrice - p.price) * 100 / p.comparePrice).round())} تخفیف',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: boxed ? t.onAccent : t.ink)),
              ),
            ),
          if (soldOut)
            Positioned.fill(
              child: Container(
                alignment: Alignment.center,
                color: t.bg.withValues(alpha: 0.55),
                child: Text('ناموجود', style: TextStyle(fontWeight: FontWeight.w700, color: t.ink)),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: t.ink)),
      if (p.colors.isNotEmpty && t.layout != SiteLayout.bold && t.layout != SiteLayout.grid)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final c in p.colors.take(4))
              Container(
                width: 11,
                height: 11,
                margin: const EdgeInsetsDirectional.only(end: 5),
                decoration: BoxDecoration(color: Color(c.argb), shape: BoxShape.circle, border: Border.all(color: t.ink.withValues(alpha: 0.15))),
              ),
          ]),
        ),
      const SizedBox(height: 3),
      Row(mainAxisSize: MainAxisSize.min, children: [
        Text(p.price > 0 ? toman(p.price) : 'تماس بگیرید', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: t.layout == SiteLayout.luxe ? accent : t.ink)),
        if (p.price > 0) Text(' تومان', style: TextStyle(fontSize: 11, color: t.sub)),
      ]),
      if (p.comparePrice > p.price && p.price > 0)
        Text(toman(p.comparePrice), style: TextStyle(fontSize: 11.5, color: t.sub, decoration: TextDecoration.lineThrough)),
    ]);
    final card = boxed
        ? Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(t.radius)),
            child: content,
          )
        : content;
    if (onProduct == null) return card;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => onProduct!(p), child: card);
  }
}

class _Trust extends StatelessWidget {
  const _Trust({required this.t, required this.accent});
  final SiteTemplate t;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final items = t.layout == SiteLayout.soft
        ? [(Icons.inventory_2_outlined, 'بسته‌بندی\nبدون نام'), (Icons.sync_rounded, 'تعویض\nسایز'), (Icons.chat_bubble_outline_rounded, 'مشاوره‌ی\nخصوصی')]
        : [(Icons.local_shipping_outlined, 'ارسال\nسریع'), (Icons.verified_outlined, 'ضمانت\nکیفیت'), (Icons.lock_outline_rounded, 'پرداخت\nامن')];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Row(children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(t.radius.clamp(6.0, 18.0))),
              child: Column(children: [
                Icon(items[i].$1, size: 21, color: accent),
                const SizedBox(height: 4),
                Text(items[i].$2, textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, height: 1.5, color: t.ink)),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}

class _ChatCard extends StatelessWidget {
  const _ChatCard({required this.t, required this.accent});
  final SiteTemplate t;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final dark = t.layout == SiteLayout.editorial || t.layout == SiteLayout.soft;
    final bg = dark ? t.ink : t.surface;
    final fg = dark ? t.bg : t.ink;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 22, 16, 0),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(t.radius.clamp(4.0, 26.0))),
      child: Row(children: [
        Icon(Icons.chat_bubble_outline_rounded, color: dark ? fg : accent, size: 24),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('سؤالی دارید؟', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: fg)),
            Text('همین‌جا با ما گفتگو کنید.', style: TextStyle(fontSize: 12.5, color: fg.withValues(alpha: 0.75))),
          ]),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(color: dark ? t.bg : accent, borderRadius: BorderRadius.circular(t.radius >= 14 ? 20 : 3)),
          child: Text('گفتگو', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: dark ? t.ink : t.onAccent)),
        ),
      ]),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.t, required this.site});
  final SiteTemplate t;
  final StoreSite site;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 26, 16, 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Divider(color: t.ink.withValues(alpha: 0.1), height: 1),
          const SizedBox(height: 16),
          Text('درباره‌ی ما   ·   پیگیری سفارش   ·   قوانین', style: TextStyle(fontSize: 12.5, color: t.sub)),
          const SizedBox(height: 14),
          Row(children: [
            Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: t.sub.withValues(alpha: 0.5)),
              ),
              child: Text(site.enamadCode.isEmpty ? 'جای\nاینماد' : 'اینماد', textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, color: t.sub, height: 1.4)),
            ),
            const Spacer(),
            Text('ساخته‌شده با اینزو', style: TextStyle(fontSize: 11, color: t.sub)),
          ]),
        ]),
      );
}

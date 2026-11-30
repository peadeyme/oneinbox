import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../app_state.dart';
import '../data.dart';
import '../widgets.dart' show toJalali;

/// Paper presets: (id, fa, en, width mm, height mm).
const kPapers = <(String, String, String, double, double)>[
  ('a4', 'A4', 'A4', 210, 297),
  ('a5', 'A5', 'A5', 148, 210),
  ('label', 'برچسب ۱۰×۱۵', 'Label 10×15', 100, 150),
  ('roll80', 'رول ۸۰ میلی‌متری', '80 mm roll', 80, 140),
  ('roll58', 'رول ۵۸ میلی‌متری', '58 mm roll', 58, 110),
];

(String, String, String, double, double) paperOf(String id) => kPapers.firstWhere((p) => p.$1 == id, orElse: () => kPapers[1]);

/// {نام} / {name}, {سفارش} / {order}, {پیج} / {page} (the connected Instagram page).
String fillTemplate(String t, Customer c, Order o, {String page = ''}) => t
    .replaceAll('{نام}', c.first(true))
    .replaceAll('{name}', c.first(false))
    .replaceAll('{سفارش}', '#${o.number}')
    .replaceAll('{order}', '#${o.number}')
    .replaceAll('{پیج}', page.isEmpty ? '' : '@$page')
    .replaceAll('{page}', page.isEmpty ? '' : '@$page')
    .trim();

const _jMonths = ['فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور', 'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند'];

/// «۹ آذر ۱۴۰۵»
String jalaliLong(DateTime d) {
  final j = toJalali(d.year, d.month, d.day);
  return faDigits('${j.$3} ${_jMonths[j.$2 - 1]} ${j.$1}');
}

/// The shop's logo on invoices: its picture from setup, or the first letter of its name.
class ShopMark extends StatelessWidget {
  const ShopMark({super.key, required this.s, required this.size});
  final BusinessSettings s;
  final double size;

  @override
  Widget build(BuildContext context) {
    final f = s.shopLogo.isEmpty ? null : File(s.shopLogo);
    if (f != null && f.existsSync()) {
      return ClipRRect(borderRadius: BorderRadius.circular(size * 0.28), child: Image.file(f, width: size, height: size, fit: BoxFit.cover));
    }
    final name = s.shopTitle.trim();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: const Color(0xFFEFEDFF), borderRadius: BorderRadius.circular(size * 0.28)),
      child: Text(name.isEmpty ? '؟' : name.characters.first,
          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: size * 0.5, fontWeight: FontWeight.w700, color: const Color(0xFF503CD8), height: 1.1)),
    );
  }
}

/// The printed invoice (also used as live preview in Settings).
/// Printed documents are always Persian (the shop's customers read them).
class InvoiceDoc extends StatelessWidget {
  const InvoiceDoc({super.key, required this.order, required this.customer, required this.s, required this.width, required this.height});

  final Order order;
  final Customer customer;
  final BusinessSettings s;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final small = width < 300;
    final base = small ? 9.5 : 11.5;
    const ink = Color(0xFF17171C);
    const sub = Color(0xFF6B6B76);
    TextStyle t(double size, {FontWeight w = FontWeight.w400, Color c = ink}) => TextStyle(fontFamily: 'Vazirmatn', fontSize: size, fontWeight: w, color: c, height: 1.5);
    final date = jalaliLong(order.createdAt);
    final name = order.shipName.isNotEmpty ? order.shipName : customer.name;
    final phone = order.shipPhone.isNotEmpty ? order.shipPhone : customer.phone;
    final address = order.shipAddress.isNotEmpty ? order.shipAddress : customer.address;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        width: width,
        height: height,
        color: Colors.white,
        padding: EdgeInsets.all(small ? 10 : 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            ShopMark(s: s, size: small ? 22 : 30),
            const SizedBox(width: 8),
            Expanded(child: Text(s.shopTitle, style: t(base * 1.5, w: FontWeight.w700))),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('فاکتور #${faDigits('${order.number}')}', style: t(base, w: FontWeight.w700)),
              Text(date, style: t(base * 0.9, c: sub)),
            ]),
          ]),
          SizedBox(height: small ? 6 : 14),
          Container(height: 1, color: const Color(0xFFE3E3E9)),
          SizedBox(height: small ? 6 : 12),
          Text('خریدار: $name', style: t(base, w: FontWeight.w700)),
          if (s.printPhone && phone.isNotEmpty) Text('تلفن: ${faDigits(phone)}', style: t(base, c: sub)),
          if (s.printAddress && address.isNotEmpty) Text('آدرس: $address', style: t(base, c: sub)),
          SizedBox(height: small ? 8 : 14),
          for (final it in order.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(child: Text(it.show(true), style: t(base))),
                Text('×${faDigits('${it.qty}')}', style: t(base, c: sub)),
                SizedBox(width: small ? 6 : 14),
                Text(money(it.price * it.qty, true, unit: false), style: t(base, w: FontWeight.w700)),
              ]),
            ),
          if (order.shipFee > 0 || order.shipMethod.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(child: Text(order.shipMethod.isEmpty ? 'ارسال' : 'ارسال (${AppState.carriers[order.shipMethod]?.$1 ?? order.shipMethod})', style: t(base, c: sub))),
                Text(order.shipFee == 0 ? 'رایگان' : money(order.shipFee, true, unit: false), style: t(base)),
              ]),
            ),
          if (order.discount > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [Expanded(child: Text('تخفیف', style: t(base, c: sub))), Text('− ${money(order.discount, true, unit: false)}', style: t(base))]),
            ),
          SizedBox(height: small ? 4 : 8),
          Container(height: 1, color: const Color(0xFFE3E3E9)),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Expanded(child: Text('جمع کل', style: t(base * 1.1, w: FontWeight.w700))),
              Text('${money(order.total, true, unit: false)} تومان', style: t(base * 1.25, w: FontWeight.w700)),
            ]),
          ),
          const Spacer(),
          if (s.printThanks.trim().isNotEmpty)
            Text(fillTemplate(s.printThanks, customer, order, page: s.igUser), textAlign: TextAlign.center, style: t(base * 1.15, w: FontWeight.w700)),
          if (s.printFooter.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(fillTemplate(s.printFooter, customer, order, page: s.igUser), textAlign: TextAlign.center, style: t(base * 0.9, c: sub)),
            ),
          if (s.printQr && order.tracking.isNotEmpty) ...[
            SizedBox(height: small ? 6 : 10),
            Center(child: QrImageView(data: order.tracking, size: small ? 60 : 80, padding: EdgeInsets.zero)),
          ],
        ]),
      ),
    );
  }
}

/// Shipping label to stick on the parcel.
class LabelDoc extends StatelessWidget {
  const LabelDoc({super.key, required this.order, required this.customer, required this.s, required this.width, required this.height});

  final Order order;
  final Customer customer;
  final BusinessSettings s;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF17171C);
    const sub = Color(0xFF6B6B76);
    final base = width < 300 ? 10.0 : 13.0;
    TextStyle t(double size, {FontWeight w = FontWeight.w400, Color c = ink}) => TextStyle(fontFamily: 'Vazirmatn', fontSize: size, fontWeight: w, color: c, height: 1.5);
    final name = order.shipName.isNotEmpty ? order.shipName : customer.name;
    final phone = order.shipPhone.isNotEmpty ? order.shipPhone : customer.phone;
    final address = order.shipAddress.isNotEmpty ? order.shipAddress : customer.address;
    final postal = order.shipPostal.isNotEmpty ? order.shipPostal : customer.postal;

    Widget box(String title, List<Widget> children) => Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(border: Border.all(color: ink, width: 1.4), borderRadius: BorderRadius.circular(8)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: t(base * 0.85, c: sub)),
            ...children,
          ]),
        );

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        width: width,
        height: height,
        color: Colors.white,
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          box('گیرنده', [
            Text(name, style: t(base * 1.4, w: FontWeight.w700)),
            if (phone.isNotEmpty) Text(faDigits(phone), style: t(base * 1.2, w: FontWeight.w700)),
            if (address.isNotEmpty) Text(address, style: t(base)),
            if (postal.isNotEmpty) Text('کد پستی: ${faDigits(postal)}', style: t(base, w: FontWeight.w700)),
          ]),
          const SizedBox(height: 8),
          box('فرستنده', [Text(s.shopTitle, style: t(base * 1.1, w: FontWeight.w700))]),
          const Spacer(),
          if (s.printThanks.trim().isNotEmpty)
            Text(fillTemplate(s.printThanks, customer, order, page: s.igUser), textAlign: TextAlign.center, style: t(base * 1.05, w: FontWeight.w700)),
          const SizedBox(height: 6),
          Row(children: [
            Text('سفارش #${faDigits('${order.number}')}', style: t(base, w: FontWeight.w700)),
            const Spacer(),
            if (s.printQr && order.tracking.isNotEmpty) QrImageView(data: order.tracking, size: 64, padding: EdgeInsets.zero),
          ]),
        ]),
      ),
    );
  }
}

const double _mmToPt = 72 / 25.4;

/// Renders a widget off-screen into a PNG (keeps Persian shaping and emoji exactly as on screen).
Future<Uint8List> renderWidget(Widget widget, Size size, {double pixelRatio = 3}) async {
  final boundary = RenderRepaintBoundary();
  final view = ui.PlatformDispatcher.instance.implicitView ?? ui.PlatformDispatcher.instance.views.first;
  final renderView = RenderView(
    view: view,
    child: RenderPositionedBox(alignment: Alignment.center, child: boundary),
    configuration: ViewConfiguration(
      logicalConstraints: BoxConstraints.tight(size),
      physicalConstraints: BoxConstraints.tight(size),
      devicePixelRatio: 1,
    ),
  );
  final pipeline = PipelineOwner()..rootNode = renderView;
  renderView.prepareInitialFrame();
  final build = BuildOwner(focusManager: FocusManager());
  final root = RenderObjectToWidgetAdapter<RenderBox>(
    container: boundary,
    child: MediaQuery(data: const MediaQueryData(), child: Material(color: Colors.white, child: widget)),
  ).attachToRenderTree(build);
  build.buildScope(root);
  build.finalizeTree();
  pipeline.flushLayout();
  pipeline.flushCompositingBits();
  pipeline.flushPaint();
  final image = await boundary.toImage(pixelRatio: pixelRatio);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

/// Builds the PDF for an invoice or a shipping label.
Future<Uint8List> buildPdf({required AppState store, required Order order, required bool label}) async {
  final s = store.settings;
  final paper = label ? paperOf(s.paper == 'a4' || s.paper == 'a5' ? 'label' : s.paper) : paperOf(s.paper);
  final w = paper.$4 * _mmToPt;
  final h = paper.$5 * _mmToPt;
  final cust = store.customer(order.customerId);
  final widget = label
      ? LabelDoc(order: order, customer: cust, s: s, width: w, height: h)
      : InvoiceDoc(order: order, customer: cust, s: s, width: w, height: h);
  final png = await renderWidget(widget, Size(w, h));
  final doc = pw.Document();
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat(w, h),
    margin: pw.EdgeInsets.zero,
    build: (_) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.fill),
  ));
  return doc.save();
}

/// Prints straight to the saved printer when there is one, otherwise shows the print dialog
/// (which scans for AirPrint printers on the network).
Future<void> printDoc(BuildContext context, {required Order order, required bool label}) async {
  final store = AppScope.read(context);
  final bytes = await buildPdf(store: store, order: order, label: label);
  final name = label ? 'inzo-label-${order.number}.pdf' : 'inzo-invoice-${order.number}.pdf';
  final url = store.settings.printerUrl;
  if (url.isNotEmpty) {
    final ok = await Printing.directPrintPdf(printer: Printer(url: url, name: store.settings.printerName), onLayout: (_) async => bytes, name: name);
    if (ok) return;
  }
  await Printing.layoutPdf(onLayout: (_) async => bytes, name: name);
}

Future<void> sharePdf(BuildContext context, {required Order order, required bool label}) async {
  final store = AppScope.read(context);
  final bytes = await buildPdf(store: store, order: order, label: label);
  await Printing.sharePdf(bytes: bytes, filename: label ? 'inzo-label-${order.number}.pdf' : 'inzo-invoice-${order.number}.pdf');
}

/// Shows the system printer picker (scans the network) and remembers the choice.
Future<void> choosePrinter(BuildContext context) async {
  final store = AppScope.read(context);
  final p = await Printing.pickPrinter(context: context);
  if (p == null) return;
  store.updateSettings((x) {
    x.printerUrl = p.url;
    x.printerName = p.name;
  });
}

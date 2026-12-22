import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../app_state.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'print_docs.dart';

/// Lets you pick how to send an invoice: as text, as an image or as a PDF file.
Future<void> sendInvoice(BuildContext context, Conversation c, Order o) async {
  final store = AppScope.read(context);
  final fa = store.isFa;
  final choice = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(fa ? 'فاکتور سفارش ${num2(o.number, true)} چطور بره؟' : 'How should invoice ${o.number} go?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
          const SizedBox(height: 12),
          for (final opt in [
            ('image', Icons.image_rounded, fa ? 'عکس فاکتور' : 'Invoice image', fa ? 'مثل فاکتور چاپی، با لوگو و متن تشکر' : 'Looks like the printed one'),
            ('pdf', Icons.picture_as_pdf_rounded, fa ? 'فایل PDF' : 'PDF file', fa ? 'برای چاپ یا بایگانی مشتری' : 'For printing or records'),
            ('text', Icons.notes_rounded, fa ? 'متن' : 'Text', fa ? 'سبک و سریع' : 'Light and quick'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Tap(
                scale: 0.98,
                onTap: () => Navigator.of(ctx).pop(opt.$1),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: squircle(color: C.field, radius: 16),
                  child: Row(children: [
                    Icon(opt.$2, color: C.accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(opt.$3, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink)),
                        Text(opt.$4, style: TextStyle(fontSize: 13, color: C.sub)),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  // U6: it waits 5 seconds with «لغو» before it leaves
  if (choice == 'text') {
    store.sendHeld(c, [(store.invoiceText(o, true), store.invoiceText(o, false))], what: 'فاکتور', whatEn: 'The invoice');
    return;
  }
  toast(context, fa ? 'دارم فاکتور رو می‌سازم…' : 'Preparing the invoice…');
  try {
    final dir = await getTemporaryDirectory();
    if (choice == 'pdf') {
      final bytes = await buildPdf(store: store, order: o, label: false);
      final f = File('${dir.path}/invoice-${o.number}.pdf');
      await f.writeAsBytes(bytes);
      store.holdMedia(c, () => store.sendMedia(c, MsgKind.file, f.path, fileName: 'invoice-${o.number}.pdf'), what: 'فاکتور', whatEn: 'The invoice');
    } else {
      final paper = paperOf('a5');
      const mm = 72 / 25.4;
      final cust = store.customer(o.customerId);
      final png = await renderWidget(
        InvoiceDoc(order: o, customer: cust, s: store.settings, width: paper.$4 * mm, height: paper.$5 * mm),
        Size(paper.$4 * mm, paper.$5 * mm),
      );
      final f = File('${dir.path}/invoice-${o.number}-${DateTime.now().millisecondsSinceEpoch}.png');
      await f.writeAsBytes(png);
      store.holdMedia(c, () => store.sendPhoto(c, f.path), what: 'فاکتور', whatEn: 'The invoice');
    }
  } catch (_) {
    if (context.mounted) toast(context, fa ? 'ساخت فاکتور نشد؛ متنش می‌ره' : 'Could not build it — sending it as text');
    store.sendHeld(c, [(store.invoiceText(o, true), store.invoiceText(o, false))], what: 'فاکتور', whatEn: 'The invoice');
  }
}

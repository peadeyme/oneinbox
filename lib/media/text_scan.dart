import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:inzo_native/inzo_native.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';

/// Persian / Arabic digits → 0-9.
String latinDigits(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x06F0 && r <= 0x06F9) {
      b.writeCharCode(0x30 + r - 0x06F0);
    } else if (r >= 0x0660 && r <= 0x0669) {
      b.writeCharCode(0x30 + r - 0x0660);
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

/// A Persian date («1405/10/3») as a day.
DateTime? jalaliDate(int y, int m, int d) {
  if (y < 1390 || y > 1450 || m < 1 || m > 12 || d < 1 || d > 31) return null;
  var g = DateTime(y + 621, 3, 21).add(Duration(days: m <= 7 ? (m - 1) * 31 + d - 1 : 186 + (m - 7) * 30 + d - 1));
  g = DateTime(g.year, g.month, g.day, 12).subtract(const Duration(days: 3));
  for (var i = 0; i < 7; i++) {
    if (toJalali(g.year, g.month, g.day) == (y, m, d)) return DateTime(g.year, g.month, g.day);
    g = g.add(const Duration(days: 1));
  }
  return null;
}

/// What a card-to-card / bank receipt says: amount (in Toman), tracking number, and (L12, 24-12)
/// when it was paid and the last four digits of the card it went to.
class ReceiptInfo {
  const ReceiptInfo({this.amount, this.tracking, this.date, this.card = ''});

  final int? amount;
  final String? tracking;
  final DateTime? date;
  final String card;

  bool get isEmpty => amount == null && tracking == null;
}

/// Reads the amount and the tracking / reference number from the text of a receipt.
ReceiptInfo parseReceipt(List<String> rawLines) {
  final lines = rawLines.map((l) => latinDigits(l).trim()).where((l) => l.isNotEmpty).toList();
  final numRe = RegExp(r'\d[\d,٬.\s]*\d|\d');
  int? toInt(String s) => int.tryParse(s.replaceAll(RegExp(r'[^\d]'), ''));

  int? amount;
  String? tracking;
  final amountWords = RegExp(r'مبلغ|amount|ریال|تومان|rial|toman|IRR', caseSensitive: false);
  final trackWords = RegExp(r'پیگیری|مرجع|ارجاع|رهگیری|tracking|trace|reference|ref\b|rrn|stan', caseSensitive: false);

  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    final next = i + 1 < lines.length ? lines[i + 1] : '';
    if (amount == null && amountWords.hasMatch(l)) {
      final here = numRe.allMatches(l).map((m) => toInt(m.group(0)!)).whereType<int>().where((n) => n >= 1000).toList();
      final there = numRe.allMatches(next).map((m) => toInt(m.group(0)!)).whereType<int>().where((n) => n >= 1000).toList();
      final v = here.isNotEmpty ? here.first : (there.isNotEmpty ? there.first : null);
      if (v != null && v.toString().length <= 12) {
        final rial = RegExp(r'ریال|rial|IRR', caseSensitive: false).hasMatch('$l $next');
        amount = rial ? v ~/ 10 : v;
      }
    }
    if (tracking == null && trackWords.hasMatch(l)) {
      String? pick(String s) {
        for (final m in RegExp(r'\d{6,20}').allMatches(s.replaceAll(RegExp(r'[\s-]'), ''))) {
          return m.group(0);
        }
        return null;
      }
      tracking = pick(l) ?? pick(next);
    }
  }
  // when: a Persian date (1405/10/03), or a Gregorian one
  DateTime? date;
  for (final l in lines) {
    final m = RegExp(r'(?<!\d)(1[34]\d\d)\s*[/\-.]\s*(\d{1,2})\s*[/\-.]\s*(\d{1,2})(?!\d)').firstMatch(l);
    if (m != null) {
      date = jalaliDate(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    } else {
      final g = RegExp(r'(?<!\d)(20\d\d)\s*[/\-.]\s*(\d{1,2})\s*[/\-.]\s*(\d{1,2})(?!\d)').firstMatch(l);
      if (g != null && int.parse(g[2]!) <= 12 && int.parse(g[3]!) <= 31) date = DateTime(int.parse(g[1]!), int.parse(g[2]!), int.parse(g[3]!));
    }
    if (date != null) break;
  }
  // which card it went to: the line that says «مقصد» (or the one after it), its last four
  var card = '';
  final toWords = RegExp(r'مقصد|به کارت|گیرنده|destination|to card|receiver', caseSensitive: false);
  final cardRe = RegExp(r'(?:\d{4}|\d{6}|\d{2}[*xX•]{2})[\s\-*xX•\d]{4,16}?(\d{4})(?!\d)');
  for (var i = 0; i < lines.length && card.isEmpty; i++) {
    if (!toWords.hasMatch(lines[i])) continue;
    for (final l in [lines[i], if (i + 1 < lines.length) lines[i + 1]]) {
      final m = cardRe.firstMatch(l);
      if (m != null && l.replaceAll(RegExp(r'[^\d*xX•]'), '').length >= 12) {
        card = m[1]!;
        break;
      }
    }
  }
  return ReceiptInfo(amount: amount, tracking: tracking, date: date, card: card);
}

/// Scans a photo for text (on the phone) and shows it to copy — line by line or all at once.
Future<void> showTextScan(BuildContext context, String path) async {
  HapticFeedback.selectionClick();
  final lines = await InzoNative.recognizeText(path);
  if (!context.mounted) return;
  if (lines == null || lines.isEmpty) {
    toast(context, context.tr('متنی تو این عکس پیدا نشد', 'No text found in this photo'));
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.card,
    shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (ctx) => SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.75),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: 10),
          Center(child: Container(width: 38, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3)))),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 6),
            child: Row(children: [
              Icon(Icons.document_scanner_rounded, size: 21, color: C.accent),
              const SizedBox(width: 8),
              Expanded(child: AutoText(context.tr('متن داخل عکس', 'Text in the photo'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink))),
              Tap(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: lines.join('\n')));
                  Navigator.of(ctx).pop();
                  toast(context, context.tr('همه‌ی متن کپی شد', 'All text copied'));
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: squircle(color: C.accentSoft, radius: 12),
                  child: AutoText(context.tr('کپی همه', 'Copy all'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.accent)),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: AutoText(context.tr('روی هر خط بزن تا کپی بشه.', 'Tap a line to copy it.'), style: TextStyle(fontSize: 13, color: C.sub)),
          ),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
              itemCount: lines.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (_, i) => Tap(
                scale: 0.98,
                onTap: () {
                  Clipboard.setData(ClipboardData(text: lines[i]));
                  toast(context, context.tr('کپی شد', 'Copied'));
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: squircle(color: C.group, radius: 14),
                  child: AutoText(lines[i], style: TextStyle(fontSize: 15, color: C.ink, height: 1.4)),
                ),
              ),
            ),
          ),
        ]),
      ),
    ),
  );
}

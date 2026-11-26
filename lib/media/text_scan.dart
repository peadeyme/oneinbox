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

/// What a card-to-card / bank receipt says: amount (in Toman) and tracking number.
class ReceiptInfo {
  const ReceiptInfo({this.amount, this.tracking});

  final int? amount;
  final String? tracking;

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
  return ReceiptInfo(amount: amount, tracking: tracking);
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
                  child: AutoText(context.tr('کپی همه', 'Copy all'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: C.accent)),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: AutoText(context.tr('روی هر خط بزن تا کپی بشه.', 'Tap a line to copy it.'), style: TextStyle(fontSize: 12.5, color: C.sub)),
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

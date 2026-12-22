import 'package:flutter/services.dart';

import 'media/text_scan.dart' show latinDigits;

/// Number boxes (price, card number, stock…): digits only, whatever keyboard typed them.
/// 22-12: `digitsOnly` lets only 0-9 through, so «۱۲۰۰۰۰» from a Persian keyboard was dropped
/// without a word; here ۰-۹ and ٠-٩ become 0-9 first.
class NumberInput extends TextInputFormatter {
  const NumberInput({this.max});

  /// The most digits that fit (a card number: 16).
  final int? max;

  static String clean(String s) => latinDigits(s).replaceAll(RegExp(r'[^0-9]'), '');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var t = clean(newValue.text);
    if (max != null && t.length > max!) t = t.substring(0, max);
    // the caret stays after the same digit
    final at = newValue.selection.isValid ? newValue.selection.end.clamp(0, newValue.text.length) : newValue.text.length;
    final n = clean(newValue.text.substring(0, at)).length.clamp(0, t.length);
    return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: n));
  }
}

/// Phone numbers, codes, tracking numbers: anything may be typed, but ۰-۹ becomes 0-9 (a login
/// code typed with a Persian keyboard was refused as wrong).
class LatinDigits extends TextInputFormatter {
  const LatinDigits();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final t = latinDigits(newValue.text);
    return t == newValue.text ? newValue : newValue.copyWith(text: t);
  }
}

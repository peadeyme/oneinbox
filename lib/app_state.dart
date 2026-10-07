import 'package:flutter/widgets.dart';

/// Global app state: currently just the UI language.
class AppState extends ChangeNotifier {
  String lang = 'fa';

  bool get isFa => lang == 'fa';

  void toggleLang() {
    lang = isFa ? 'en' : 'fa';
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required super.notifier, required super.child});

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

extension Tr on BuildContext {
  bool get isFa => AppScope.of(this).isFa;

  /// Pick the Persian or English string for the current language.
  String tr(String fa, String en) => isFa ? fa : en;
}

/// Convert Latin digits to Persian digits.
String faDigits(String s) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  return s.replaceAllMapped(RegExp(r'\d'), (m) => fa[int.parse(m[0]!)]);
}

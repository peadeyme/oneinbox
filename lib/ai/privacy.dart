import 'package:flutter/cupertino.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../assistant/companion.dart';
import '../data.dart' show aiConsentNow;

/// What goes to the AI services: as little as the job needs, and only after the person
/// said yes once. Customers' phone numbers, card / account numbers, postal codes and
/// e-mails are masked before anything leaves the device.
class AiPrivacy {
  static const _k = 'ai.consent.v1';
  static bool? _ok;

  /// C39 (19-12): set by the app — records the yes in the account's settings (every device).
  static void Function()? onAgree;

  static Future<bool> agreed() async {
    // a yes on another of your devices counts here too
    if (aiConsentNow) return true;
    if (_ok != null) return _ok!;
    final p = await SharedPreferences.getInstance();
    _ok = p.getBool(_k) ?? false;
    if (_ok!) onAgree?.call();
    return _ok!;
  }

  /// Asks once on this device; true when the person agrees (now or before).
  static Future<bool> ensure({bool fa = true}) async {
    if (await agreed()) return true;
    final ctx = Companion.nav?.currentContext;
    if (ctx == null) return false;
    final yes = await showCupertinoDialog<bool>(
      context: ctx,
      builder: (c) => CupertinoAlertDialog(
        title: Text(fa ? 'استفاده از هوش مصنوعی' : 'Using AI', textDirection: fa ? TextDirection.rtl : TextDirection.ltr),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            fa
                ? 'برای این کار، متنی که خواستی و چند پیام آخر همین گفتگو (بدون شماره، آدرس و شماره کارت مشتری) از سرور اینزو به سرویس‌دهنده‌ی هوش مصنوعی (داخلی یا خارجی) می‌ره و جواب برمی‌گرده. اگه فروشنده‌ی هوشمند روشن باشه، چند پیام آخر هر مشتری برای جواب دادن خودکار هم می‌ره و حداکثر ۳ روز روی سرور اینزو می‌مونه. اگه بخوای از روی عکس کپشن بنویسه، پیجت رو آنالیز کنه یا کامنت‌ها رو جواب بده، همون عکس، آمار یا کامنت‌ها هم می‌ره. اینزو از این‌ها برای آموزش هوش مصنوعی استفاده نمی‌کنه. هر وقت خواستی از «حریم خصوصی» خاموشش کن.'
                : 'For this, what you asked and the last few messages of this chat (without the customer’s phone, address or card number) go from Inzo’s server to an AI provider (in Iran or abroad) and the answer comes back. With the smart seller on, each customer’s last few messages also go, to answer them, and stay on Inzo’s server for up to 3 days. If you ask it to write a caption from a photo, analyse your page or answer comments, that photo, those numbers or comments go too. Inzo doesn’t use any of this to train AI. Turn it off any time in Privacy.',
            textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
            style: const TextStyle(height: 1.6),
          ),
        ),
        actions: [
          CupertinoDialogAction(child: Text(fa ? 'نه' : 'No'), onPressed: () => Navigator.of(c).pop(false)),
          CupertinoDialogAction(isDefaultAction: true, child: Text(fa ? 'قبول دارم' : 'I agree'), onPressed: () => Navigator.of(c).pop(true)),
        ],
      ),
    );
    if (yes == true) {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_k, true);
      _ok = true;
      onAgree?.call();
    }
    return yes == true;
  }

  static void Function()? onReset;

  static Future<void> reset() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_k);
    _ok = false;
    aiConsentNow = false;
    onReset?.call();
  }

  static final _digits = RegExp(r'[0-9۰-۹٠-٩][0-9۰-۹٠-٩\s\-]{6,}[0-9۰-۹٠-٩]');
  static final _sheba = RegExp(r'IR\s?[0-9۰-۹]{2}[0-9۰-۹\s]{20,}', caseSensitive: false);
  static final _mail = RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+');
  static final _addr = RegExp(r'(آدرس|نشانی|address)\s*[:：]?[^\n]{0,220}', caseSensitive: false);
  static final _street = RegExp(r'(خیابان|خیابون|کوچه|پلاک|بلوار|میدان|میدون|واحد|طبقه|شهرک|بن\s?بست|کد\s?پستی)');

  /// A customer's words with the private parts masked (long numbers, IBANs, e-mails).
  static String redact(String s) => _hide(s
      .replaceAllMapped(_sheba, (_) => '[شبا]')
      .replaceAllMapped(_mail, (_) => '[ایمیل]')
      .replaceAllMapped(_addr, (m) => '${m[1]}: [آدرس]')
      .replaceAllMapped(_digits, (m) {
        final n = m[0]!.replaceAll(RegExp(r'[\s\-]'), '');
        // prices and short counts stay; phone / card / postal-code sized numbers go
        return n.length >= 10 ? '[شماره]' : m[0]!;
      }));

  /// An address written without the word «آدرس»: two street words in one line are enough.
  static String _hide(String s) => s.split('\n').map((l) => _street.allMatches(l).map((m) => m[1]).toSet().length >= 2 ? '[آدرس]' : l).join('\n');
}

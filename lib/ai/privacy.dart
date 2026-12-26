import 'package:flutter/cupertino.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../assistant/companion.dart';
import '../data.dart' show aiConsentNow;
import 'private_words.dart';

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
                ? 'برای این کار، متنی که خواستی و چند پیام آخر همین گفتگو (بدون شماره، آدرس، شماره کارت، رمز و کد ورود) از سرور اینزو به سرویس‌دهنده‌ی هوش مصنوعی (داخلی یا خارجی) می‌ره و جواب برمی‌گرده. اگه فروشنده‌ی هوشمند روشن باشه، چند پیام آخر هر مشتری برای جواب دادن خودکار هم می‌ره و حداکثر ۳ روز روی سرور اینزو می‌مونه. اگه بخوای از روی عکس کپشن بنویسه، پیجت رو آنالیز کنه یا کامنت‌ها رو جواب بده، همون عکس، آمار یا کامنت‌ها هم می‌ره. اینزو از این‌ها برای آموزش هوش مصنوعی استفاده نمی‌کنه. هر وقت خواستی از «حریم خصوصی» خاموشش کن.'
                : 'For this, what you asked and the last few messages of this chat (without phones, addresses, card numbers, passwords or login codes) go from Inzo’s server to an AI provider (in Iran or abroad) and the answer comes back. With the smart seller on, each customer’s last few messages also go, to answer them, and stay on Inzo’s server for up to 3 days. If you ask it to write a caption from a photo, analyse your page or answer comments, that photo, those numbers or comments go too. Inzo doesn’t use any of this to train AI. Turn it off any time in Privacy.',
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

  static const _kPhoto = 'ai.consent.photo.v1';

  /// C3 (24-12): a photo of yours goes to the AI (a caption from a photo): asked once on its own,
  /// because the first yes was about words.
  static Future<bool> ensurePhoto({bool fa = true}) async {
    if (!await ensure(fa: fa)) return false;
    final p = await SharedPreferences.getInstance();
    if (p.getBool(_kPhoto) ?? false) return true;
    final ctx = Companion.nav?.currentContext;
    if (ctx == null || !ctx.mounted) return false;
    final dir = fa ? TextDirection.rtl : TextDirection.ltr;
    final yes = await showCupertinoDialog<bool>(
      context: ctx,
      builder: (c) => CupertinoAlertDialog(
        title: Text(fa ? 'عکست رو ببینه؟' : 'Let it see your photo?', textDirection: dir),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            fa
                ? 'برای نوشتن کپشن از روی عکس، همون عکس (کوچیک‌شده) یا چند فریم از ویدیو از سرور اینزو به سرویس هوش مصنوعی می‌ره. اینزو نگهش نمی‌داره و درباره‌ی آدم توی عکس چیزی نمی‌پرسه.'
                : 'To write a caption from it, the photo (made small) or a few frames of the video go from Inzo’s server to the AI service. Inzo doesn’t keep it and asks nothing about the people in it.',
            textDirection: dir,
            style: const TextStyle(height: 1.6),
          ),
        ),
        actions: [
          CupertinoDialogAction(child: Text(fa ? 'نه' : 'No'), onPressed: () => Navigator.of(c).pop(false)),
          CupertinoDialogAction(isDefaultAction: true, child: Text(fa ? 'قبول دارم' : 'I agree'), onPressed: () => Navigator.of(c).pop(true)),
        ],
      ),
    );
    if (yes == true) await p.setBool(_kPhoto, true);
    return yes == true;
  }

  static const _kGuard = 'ai.consent.guard.v1';
  static bool _guardNo = false;

  /// 26-12: a team member's photos and voices are checked for a card number before they go. Asked
  /// once on its own. A «no» is kept until the app is opened again: they still go, and the shop's
  /// owner is told they weren't checked.
  static Future<bool> ensureGuard({bool fa = true}) async {
    final p = await SharedPreferences.getInstance();
    if (p.getBool(_kGuard) ?? false) return true;
    final ctx = Companion.nav?.currentContext;
    if (_guardNo || ctx == null || !ctx.mounted) return false;
    final dir = fa ? TextDirection.rtl : TextDirection.ltr;
    final yes = await showCupertinoDialog<bool>(
      context: ctx,
      builder: (c) => CupertinoAlertDialog(
        title: Text(fa ? 'چک کردن عکس و ویس' : 'Checking photos and voices', textDirection: dir),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            fa
                ? 'برای امنیت فروشگاه، عکس، ویدیو و ویسی که برای مشتری می‌فرستی قبل از رفتن نگاه می‌شه که شماره کارت غریبه توش نباشه. اگه روی گوشی نشه، همون عکس (کوچیک‌شده) یا ویس از سرور اینزو به سرویس هوش مصنوعی می‌ره و نگه داشته نمی‌شه. اگه چیزی شبیه شماره کارت توش باشه، صاحب فروشگاه می‌بیندش. اگه قبول نکنی هم فرستاده می‌شن، ولی به صاحب فروشگاه گفته می‌شه که چک نشدن.'
                : 'To keep the shop safe, the photos, videos and voices you send to customers are looked into first, for a card number that isn’t the shop’s. When the phone can’t do it, the photo (made small) or the voice goes from Inzo’s server to an AI service and isn’t kept. If there’s something like a card number in it, the shop’s owner sees it. If you don’t agree they still go, but the owner is told they weren’t checked.',
            textDirection: dir,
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
      await p.setBool(_kGuard, true);
    } else {
      _guardNo = true;
    }
    return yes == true;
  }

  static void Function()? onReset;

  static Future<void> reset() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_k);
    await p.remove(_kPhoto);
    await p.remove(_kGuard);
    _ok = false;
    aiConsentNow = false;
    onReset?.call();
  }

  static final _addr = RegExp(r'(آدرس|نشانی|address)\s*[:：]?[^\n]{0,220}', caseSensitive: false);
  static final _street = RegExp(r'(خیابان|خیابون|کوچه|پلاک|بلوار|میدان|میدون|واحد|طبقه|شهرک|بن\s?بست|کد\s?پستی)');

  /// Someone's words with the private parts masked: passwords and login codes, e-mails, IBANs and
  /// long numbers (phone, card, postal code), addresses. Prices and short counts stay.
  /// [after]: the message before it spoke of a password.
  static String redact(String s, {bool after = false}) => _hide(PrivateWords.hide(s, after: after).replaceAllMapped(_addr, (m) => '${m[1]}: [آدرس]'));

  /// The messages of one chat, oldest first: «رمزش چیه؟» makes the short answer after it a password.
  static List<String> redactAll(Iterable<String> talk) {
    final out = <String>[];
    var left = 0;
    for (final s in talk) {
      out.add(redact(s, after: left > 0));
      left = PrivateWords.about(s) ? 3 : left - 1;
    }
    return out;
  }

  /// An address written without the word «آدرس»: two street words in one line are enough.
  static String _hide(String s) => s.split('\n').map((l) => _street.allMatches(l).map((m) => m[1]).toSet().length >= 2 ? '[آدرس]' : l).join('\n');
}

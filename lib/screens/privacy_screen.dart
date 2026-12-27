import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../distribution.dart';
import '../media.dart' show fileSize;
import '../server.dart';
import '../settings_kit.dart';
import '../sync/sync_engine.dart';
import '../theme.dart';
import '../widgets.dart';
import 'account_screen.dart' show openLink;
import 'sync_screen.dart';

/// Settings → Privacy and security → Privacy centre: what leaves this device and
/// where it goes, the AI switch, and deleting the synced copy on Inzo's server.
class PrivacyCenter extends StatefulWidget {
  const PrivacyCenter({super.key});

  @override
  State<PrivacyCenter> createState() => _PrivacyCenterState();
}

class _PrivacyCenterState extends State<PrivacyCenter> {
  Map<String, dynamic>? _srv;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!Server.hasSession) return;
    try {
      final j = await SyncEngine.I.serverStatus();
      if (mounted) setState(() => _srv = j);
    } catch (_) {}
  }

  Future<bool> _confirm(String title, String body, String yes) async =>
      await showCupertinoDialog<bool>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: AutoText(title),
          content: Padding(padding: const EdgeInsets.only(top: 8), child: AutoText(body)),
          actions: [
            CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
            CupertinoDialogAction(isDestructiveAction: true, child: AutoText(yes), onPressed: () => Navigator.of(ctx).pop(true)),
          ],
        ),
      ) ==
      true;

  Future<void> _wipe() async {
    final ok = await _confirm(
      context.tr('نسخه‌ی روی سرور پاک بشه؟', 'Delete the server copy?'),
      context.tr(
          'همه‌ی چیزهایی که بین دستگاه‌هات همگام شده (محصول‌ها و عکس‌ها، سفارش‌ها، مشتری‌ها، تنظیمات و کلید همگام‌سازی) از سرور اینزو پاک می‌شه و همگام‌سازی خاموش می‌شه. اطلاعات روی همین دستگاه و دستگاه‌های دیگه‌ات می‌مونه، ولی دیگه به هم نمی‌رسن. اشتراک و حسابت سر جاش می‌مونه.',
          'Everything synced between your devices (products and photos, orders, customers, settings and the sync key) is deleted from Inzo’s server and sync is turned off. What’s on this device and your other devices stays, but they stop reaching each other. Your account and subscription stay.'),
      context.tr('پاک کن', 'Delete'),
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await SyncEngine.I.wipeServer();
      if (mounted) toast(context, context.tr('از سرور پاک شد', 'Deleted from the server'));
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, context.tr('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
    }
    if (mounted) setState(() => _busy = false);
    _load();
  }

  Future<void> _turnOn() async {
    setState(() => _busy = true);
    try {
      await SyncEngine.I.turnOn();
      if (mounted) toast(context, context.tr('همگام‌سازی روشن شد', 'Sync is on'));
    } catch (_) {
      if (mounted) toast(context, context.tr('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
    }
    if (mounted) setState(() => _busy = false);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    final fa = store.isFa;
    // personal: nothing here about customers, receipts or a shop's site
    final me = store.settings.personal;
    return ListenableBuilder(
      listenable: SyncEngine.I,
      builder: (context, _) {
        final e = SyncEngine.I;
        final off = e.state == SyncState.paused || _srv?['off'] == true;
        return SettingsPage(title: context.tr('مرکز حریم خصوصی', 'Privacy centre'), children: [
          SGroup(
            header: context.tr('چی از این دستگاه بیرون می‌ره', 'What leaves this device'),
            children: [
              _Row(Icons.send_rounded, const Color(0xFF2AABEE), fa ? 'تلگرام' : 'Telegram',
                  fa ? 'مستقیم بین همین دستگاه و تلگرام. سرور اینزو چت‌های تلگرامت رو نمی‌گیره.' : 'Straight between this device and Telegram. Inzo’s server doesn’t get your Telegram chats.'),
              _Row(Icons.camera_alt_rounded, const Color(0xFFE1306C), fa ? 'اینستاگرام و واتس‌اپ' : 'Instagram and WhatsApp',
                  fa ? 'از راه سرور اینزو و API رسمی متا رد می‌شن، فقط برای نشون دادن و فرستادن پیام‌ها.' : 'They pass through Inzo’s server and Meta’s official API, only to show and send messages.'),
              _Row(Icons.smart_toy_rounded, const Color(0xFF30C15A), fa ? 'بله و روبیکا' : 'Bale and Rubika',
                  fa ? 'ربات‌هات مستقیم از همین دستگاه به سرور بله و روبیکا وصل می‌شن.' : 'Your bots connect straight from this device to Bale and Rubika.'),
              _Row(Icons.cloud_sync_rounded, const Color(0xFF0A84FF), fa ? 'همگام‌سازی بین دستگاه‌ها' : 'Sync between devices',
                  SyncEngine.I.e2e
                      ? (fa
                          ? 'قبل از رفتن روی همین دستگاه قفل (رمزنگاری سرتاسری) می‌شه و کلیدش فقط پیش دستگاه‌های خودت و تیمته؛ اینزو هیچ راهی برای باز کردنش نداره. دستگاه جدید با تأیید از یه دستگاه قبلی یا با کلید بازیابی وصل می‌شه.'
                          : 'Locked (end-to-end) on this device before it leaves; the key is only on your and your team’s devices, and Inzo has no way to open it. A new device joins when an old one approves it, or with the recovery key.')
                      : (fa
                          ? 'قبل از رفتن روی همین دستگاه قفل (رمزنگاری) می‌شه و قفل‌شده روی سرور اینزو پشتیبان گرفته می‌شه تا با گوشی جدید فقط با شماره و کد برگرده. کلیدش جدا از اطلاعات و قفل‌شده با کلید سرور نگه داشته می‌شه؛ کارکنان اینزو به محتوا دسترسی عادی ندارن و هر باز شدن کلید ثبت می‌شه. فقط با دستور قانونی مرجع قضایی قابل ارائه‌ست.'
                          : 'Locked (encrypted) on this device before it leaves and backed up, still locked, on Inzo’s server, so a new phone gets it back with just your number and code. Its key is kept apart from the data, locked with the server’s own key; Inzo staff have no routine access to the content and every unlock of the key is logged. It is only handed over on a lawful court order.')),
              if (store.hasTeam && !SyncEngine.I.e2e)
                _Row(Icons.groups_rounded, const Color(0xFFFF9500), fa ? 'تیم فروشگاه' : 'The shop’s team',
                    fa
                        ? 'برای این‌که هر عضو فقط چیزی رو بگیره که اجازه‌اش رو داری، سرور اینزو موقع فرستادن اطلاعات به گوشی اون عضو، قفلش رو برای همون لحظه و فقط توی حافظه باز می‌کنه، شماره و آدرس مشتری یا قیمت خرید رو برمی‌داره و دوباره قفل می‌کنه. چیزی از محتوا نوشته یا نگه داشته نمی‌شه.'
                        : 'So each member gets only what you allow, Inzo’s server opens the data for that moment, in memory only, when it goes to that member’s phone: it takes off customers’ numbers and addresses or purchase prices, and locks it again. Nothing of the content is written down or kept.'),
              _Row(Icons.auto_awesome_rounded, const Color(0xFF5E5CE6), fa ? 'هوش مصنوعی' : 'AI',
                  fa
                      ? 'فقط وقتی ازش استفاده کنی و یه بار موافقت کرده باشی: سؤالت و چند پیام آخر همون گفتگو، بدون شماره و آدرس و شماره کارت، از سرور اینزو به سرویس‌دهنده‌ی هوش مصنوعی (داخلی یا خارجی) می‌ره. اینزو ازشون برای آموزش استفاده نمی‌کنه.'
                      : 'Only when you use it and agreed once: your question and the chat’s last few messages, without phones, addresses or card numbers, go from Inzo’s server to an AI provider (in Iran or abroad). Inzo doesn’t use them for training.'),
              _Row(Icons.image_search_rounded, const Color(0xFF5E5CE6), fa ? 'عکس و ویس' : 'Photos and voices',
                  me
                      ? (fa ? 'فقط عکسی که خودت برای کپشن انتخاب کنی به سرویس هوش مصنوعی می‌ره. عکس و ویس چت‌هات نمی‌ره.' : 'Only a photo you pick for a caption goes to the AI service. Your chats’ photos and voices don’t.')
                      : fa
                      ? (s.salesSee
                          ? 'عکسی که برای کپشن انتخاب می‌کنی، و چون «عکس و ویس مشتری» رو روشن کردی، عکس (کوچیک‌شده) و ویس مشتری‌ها هم به سرویس هوش مصنوعی می‌ره. اینزو نگهشون نمی‌داره.'
                          : 'فقط عکسی که خودت برای کپشن انتخاب کنی به سرویس هوش مصنوعی می‌ره. عکس و ویس مشتری‌ها نمی‌ره، مگه «عکس و ویس مشتری» رو روشن کنی.')
                      : (s.salesSee
                          ? 'The photo you pick for a caption, and because you turned on customers’ photos and voices, those (photos made small) go to the AI service too. Inzo doesn’t keep them.'
                          : 'Only a photo you pick for a caption goes to the AI service. Customers’ photos and voices don’t, unless you turn that on.')),
              _Row(Icons.graphic_eq_rounded, const Color(0xFF7C69F0), fa ? 'صدات' : 'Your voice',
                  fa
                      ? 'تا بشه روی خود گوشی به متن تبدیل می‌شه. سه ضبط «صدای من» فقط با اجازه‌ی خودت روی سرور می‌مونه و هر وقت بخوای پاک می‌شه.'
                      : 'Turned into text on the phone itself whenever possible. The three “My voice” recordings stay on the server only if you allow it, and go whenever you ask.'),
              if (!me) _Row(Icons.receipt_long_rounded, const Color(0xFFFF9500), fa ? 'رسیدها' : 'Receipts',
                  s.salesSee
                      ? (fa ? 'مبلغ و شماره‌ی رسید روی همین دستگاه خونده می‌شه. چون «عکس و ویس مشتری» روشنه، ممکنه عکس رسید هم مثل بقیه‌ی عکس‌ها برای فهمیدن اینکه چیه به هوش مصنوعی بره.' : 'The amount and number are read on this device. Because customers’ photos is on, a receipt photo may also go to the AI, like other photos, to tell what it is.')
                      : (fa ? 'عکس رسیدها روی همین دستگاه می‌مونه و به هیچ سرویس دیگه‌ای فرستاده نمی‌شه.' : 'Receipt photos stay on this device and go to no other service.')),
              _Row(Icons.bar_chart_rounded, const Color(0xFF8E8E93), fa ? 'آمار استفاده و خطاها' : 'Usage and errors',
                  fa ? 'فقط شمارش‌ها (مثلاً چندتا پیام امروز) و متن خطاهای برنامه با مدل دستگاه؛ بدون متن پیام‌ها.' : 'Only counts (e.g. how many messages today) and app error text with the device model; no message text.'),
            ],
          ),
          SGroup(
            header: context.tr('هوش مصنوعی', 'AI'),
            footer: context.tr('خاموش که باشه، دستیار، «/ai» توی چت و جواب خودکار هوشمند روی همه‌ی دستگاه‌هات کار نمی‌کنن و هیچ متنی برای هوش مصنوعی فرستاده نمی‌شه.',
                'When off, the assistant, /ai in chats and smart auto-replies stop on all your devices, and no text is sent to an AI.'),
            children: [
              SSwitch(
                icon: Icons.auto_awesome_rounded,
                color: const Color(0xFF5E5CE6),
                title: context.tr('استفاده از هوش مصنوعی', 'Use AI'),
                value: !s.aiOff,
                onChanged: (v) {
                  HapticFeedback.selectionClick();
                  store.updateSettings((x) => x.aiOff = !v);
                },
              ),
            ],
          ),
          if (store.account != null)
            SGroup(
              header: context.tr('اطلاعات روی سرور اینزو', 'Your data on Inzo’s server'),
              footer: off
                  ? context.tr('همگام‌سازی خاموشه. با روشن کردنش، اطلاعات همین دستگاه نسخه‌ی تازه‌ی روی سرور می‌شه.',
                      'Sync is off. Turning it on makes this device’s data the new copy on the server.')
                  : context.tr('پاک کردن، نسخه‌ی رمزشده رو همون لحظه از دسترس خارج می‌کنه و همگام‌سازی رو خاموش می‌کنه؛ خود نسخه طبق قانون ۱۵ روز بعد کامل پاک می‌شه. حساب و اشتراکت دست نمی‌خوره.',
                      'Deleting takes the encrypted copy out of reach right away and turns sync off; the copy itself is erased 15 days later, as the law requires. Your account and subscription aren’t touched.'),
              children: [
                STile(
                  icon: Icons.cloud_rounded,
                  color: const Color(0xFF0A84FF),
                  title: context.tr('همگام‌سازی', 'Sync'),
                  value: off ? context.tr('خاموش', 'Off') : context.tr('روشن', 'On'),
                  subtitle: _srv == null
                      ? null
                      : context.tr('${num2((_srv!['items'] as num?)?.toInt() ?? 0, true)} مورد · عکس‌ها ${fileSize((_srv!['photos'] as num?)?.toInt() ?? 0)}',
                          '${(_srv!['items'] as num?)?.toInt() ?? 0} items · photos ${fileSize((_srv!['photos'] as num?)?.toInt() ?? 0)}'),
                  onTap: () => pushPage(context, const SyncScreen()),
                ),
                if (_busy)
                  const Padding(padding: EdgeInsets.all(14), child: CupertinoActivityIndicator())
                else if (off)
                  STile(icon: Icons.cloud_upload_rounded, color: const Color(0xFF30C15A), title: context.tr('روشن کردن دوباره‌ی همگام‌سازی', 'Turn sync on again'), onTap: _turnOn)
                else
                  STile(icon: Icons.cloud_off_rounded, color: const Color(0xFFFF3B30), title: context.tr('پاک کردن از سرور و خاموش کردن همگام‌سازی', 'Delete from server and turn sync off'), destructive: true, onTap: _wipe),
              ],
            ),
          SGroup(
            header: context.tr('چی و چقدر روی سرور می‌مونه', 'What the server keeps, and how long'),
            footer: context.tr('محتوای همگام‌شده قفل‌شده‌ست. بعد از این زمان‌ها خودکار پاک می‌شن، مگه اینکه دستور قضایی بیاد.',
                'Synced content is encrypted. After these times it’s erased automatically, unless a court orders otherwise.'),
            children: [
              _Row(Icons.delete_outline_rounded, const Color(0xFF8E8E93), fa ? 'چیزهایی که پاک می‌کنی' : 'Things you delete', fa ? 'نسخه‌ی رمزشده ۱۵ روز' : 'The encrypted copy, 15 days'),
              _Row(Icons.history_rounded, const Color(0xFF8E8E93), fa ? (me ? 'سوابق تغییرات' : 'سوابق تغییرات و کارهای تیم') : (me ? 'Change logs' : 'Change and team logs'), fa ? '۶ ماه، بدون متن و محتوا' : '6 months, no text or content'),
              _Row(Icons.login_rounded, const Color(0xFF8E8E93), fa ? 'ورودها و IP' : 'Sign-ins and IP', fa ? '۶ ماه' : '6 months'),
              _Row(Icons.forum_rounded, const Color(0xFF8E8E93), fa ? 'پیام‌های اینستاگرام و واتس‌اپ روی سرور اینزو' : 'Instagram and WhatsApp messages on Inzo’s server', fa ? '۷ روز (فقط برای رسوندن به دستگاه‌ها)' : '7 days (only to reach your devices)'),
              if (!me) _Row(Icons.support_agent_rounded, const Color(0xFF8E8E93), fa ? 'گفتگوهای فروشنده‌ی هوشمند' : 'The smart seller’s chats', fa ? '۳ روز؛ سایز و سلیقه‌ی مشتری حداکثر ۳۰ روز' : '3 days; a customer’s size and taste, at most 30 days'),
              if (!me) _Row(Icons.storefront_rounded, const Color(0xFF8E8E93), fa ? 'سفارش‌های سایت فروشگاه' : 'Orders from your shop’s site', fa ? 'تا برسه به اپ، بعد ۷ روز' : 'Until your app gets them, then 7 days'),
              _Row(Icons.person_off_rounded, const Color(0xFF8E8E93), fa ? 'حساب حذف‌شده' : 'A deleted account', fa ? 'شماره ۶ ماه؛ نسخه‌ی رمزشده ۱۵ روز' : 'Number 6 months; encrypted copy 15 days'),
            ],
          ),
          SGroup(children: [
            STile(icon: Icons.policy_rounded, color: const Color(0xFF8E8E93), title: context.tr('سیاست حریم خصوصی', 'Privacy policy'), onTap: () => openLink(context, Links.legal('privacy', fa))),
          ]),
        ]);
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.icon, this.color, this.title, this.body);

  final IconData icon;
  final Color color;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 30, height: 30, decoration: squircle(color: color, radius: 9), child: Icon(icon, size: 18, color: Colors.white)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink)),
              const SizedBox(height: 2),
              AutoText(body, style: TextStyle(fontSize: 13, color: C.sub, height: 1.55)),
            ]),
          ),
        ]),
      );
}

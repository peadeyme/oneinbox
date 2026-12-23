import '../digits.dart';
import '../assistant/help_screen.dart';
import '../handoff.dart';
import 'handoff_screen.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../ui/chat_wall.dart';
import 'package:flutter/services.dart';

import '../ai/sales_agent.dart';
import 'receipt_review_screen.dart';
import '../app_state.dart';
import '../data.dart';
import '../media.dart';
import '../printing/print_docs.dart';
import '../channels/telegram.dart';
import '../settings_kit.dart';
import 'voice_typing.dart' show SttModelTile;
import '../ai/privacy.dart';
import 'voice_enroll_screen.dart' show VoicePrintTile;
import '../theme.dart';
import '../widgets.dart';
import 'connect_screen.dart';
import 'social_connect_screen.dart';
import 'home_shell.dart';
import 'splash_screen.dart';
import 'subscription_screen.dart';
import 'account_screen.dart';
import '../distribution.dart';
import '../store/store_screens.dart';
import 'inzo_screen.dart' show openInzoChat;
import 'support_screen.dart';
import 'tg_bot_tile.dart';
import 'bot_connect_screen.dart';
import 'templates_screen.dart';
import '../background.dart';
import 'sales_screen.dart';
import 'devices_screen.dart';
import 'logo_editor.dart';
import 'privacy_screen.dart';
import 'team_screen.dart';
import '../team.dart';
import 'health_screen.dart';
import 'today_screen.dart';
import 'inbox_screen.dart' show searchKey;
import 'setup_screen.dart';
import 'stock_screen.dart';
import 'proxy_screen.dart';
import '../lock.dart';
import 'net_screen.dart' show openNet;
import '../net/net.dart';
import 'mode_screens.dart';

// iOS-like icon colors
const _blue = Color(0xFF0A84FF);
const _green = Color(0xFF30C15A);
const _orange = Color(0xFFFF9500);
const _red = Color(0xFFFF3B30);
const _purple = Color(0xFF7D5CFF);
const _gray = Color(0xFF8E8E93);
const _teal = Color(0xFF1FB6C1);
const _pink = Color(0xFFFF2D73);
const _indigo = Color(0xFF5856D6);

class SettingsScreen extends StatefulWidget {
  SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _find = TextEditingController();

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  /// U8 (22-12): every settings page by the words people use for it → one tap.
  List<_Found> _index(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    final biz = !s.personal;
    String t(String fa, String en) => context.tr(fa, en);
    void page(Widget p) => pushPage(context, p);
    final set = store.can(Perm.settings);
    return [
      _Found(Icons.hub_rounded, _blue, t('برنامه‌های وصل‌شده', 'Connected apps'), 'وصل اتصال اینستاگرام اینستا تلگرام واتساپ واتس‌اپ بله روبیکا ایتا ربات پیج connect instagram telegram whatsapp bale rubika', () => page(const ConnectedAppsPage())),
      _Found(Icons.storefront_rounded, _purple, t('نام و لوگوی فروشگاه', 'Shop name and logo'), 'اسم پروفایل حساب شماره موبایل خروج حذف حساب name logo account sign out delete', () => page(_ProfilePage())),
      _Found(Icons.workspace_premium_rounded, _purple, t('اشتراک', 'Subscription'), 'خرید تمدید پلن قیمت plan renew buy', () => page(SubscriptionScreen())),
      _Found(Icons.swap_horiz_rounded, _blue, t('حالت شخصی یا کسب‌وکار', 'Personal or business mode'), 'حالت استفاده mode', () => pickAccountMode(context)),
      if (biz && set) ...[
        _Found(Icons.credit_card_rounded, _blue, t('شماره کارت و شبا', 'Card number and IBAN'), 'پرداخت کارت به کارت بانک واریز payment bank', () => page(_PaymentPage())),
        _Found(Icons.inventory_2_rounded, _teal, t('روش ارسال', 'Shipping'), 'پست تیپاکس پیک هزینه ارسال post courier', () => page(const ShippingScreen())),
        _Found(Icons.print_rounded, _gray, t('چاپ فاکتور و برچسب', 'Invoice and label printing'), 'پرینتر print', () => page(_PrintPage())),
        _Found(Icons.local_shipping_rounded, _orange, t('اطلاع‌رسانی سفارش', 'Order updates'), 'پیام خودکار سفارش کد رهگیری tracking', () => page(_OrderUpdatesPage())),
        _Found(Icons.edit_note_rounded, _orange, t('قالب پیام‌ها', 'Message templates'), 'متن فاکتور متن پرداخت template', () => page(const TemplatesScreen())),
        _Found(Icons.support_agent_rounded, _purple, t('سپردن چت به اپراتور', 'Handing chats to people'), 'اپراتور انتقال handoff', () => page(const HandoffPage())),
      ],
      if (biz) ...[
        if (store.can(Perm.orders) || store.can(Perm.reports)) _Found(Icons.receipt_long_rounded, _green, t('سفارش‌ها و گزارش‌ها', 'Orders and reports'), 'فروش فاکتور sales', () => page(SalesScreen())),
        if (store.can(Perm.stock)) _Found(Icons.warehouse_rounded, _orange, t('انبار و موجودی', 'Stock'), 'محصول کالا product', () => page(const StockScreen())),
        _Found(Icons.today_rounded, _purple, t('کارهای امروز', 'Today’s jobs'), 'رادار فروش امروز radar', () => page(const TodayScreen())),
        if (!store.isDemo) _Found(Icons.groups_rounded, _indigo, t('تیم فروش', 'Sales team'), 'همکار دعوت دسترسی ادمین team invite', () => page(const TeamScreen())),
      ],
      _Found(Icons.auto_awesome_rounded, _indigo, t('دستیار هوشمند', 'Assistant'), 'هوش مصنوعی پاسخ خودکار ai', () => page(_AssistantPage())),
      if (set) _Found(Icons.schedule_rounded, _green, t('ساعت کاری', 'Business hours'), 'تعطیل باز بسته hours', () => page(_HoursPage())),
      _Found(Icons.bolt_rounded, _orange, t('پاسخ‌های آماده', 'Quick replies'), 'جواب آماده میانبر', () => page(QuickRepliesScreen())),
      _Found(Icons.folder_rounded, _teal, t('فولدرهای گفتگو', 'Chat folders'), 'پوشه دسته', () => page(FoldersPage())),
      _Found(Icons.collections_rounded, _pink, t('کتابخانه‌ی رسانه', 'Media library'), 'عکس ویدیو photo', () => page(MediaLibraryPage())),
      _Found(Icons.graphic_eq_rounded, _indigo, t('تایپ با صدا و صدای من', 'Voice typing and my voice'), 'ویس میکروفون ساعات سکوت کشیدن swipe quiet mic', () => page(_ChatsHubPage())),
      _Found(Icons.monitor_heart_rounded, _green, t('سلامت اتصال', 'Connection health'), 'قطع وصل نمیشه پیام نمیاد', () => page(const HealthScreen())),
      _Found(Icons.notifications_rounded, _red, t('اعلان‌ها و صدا', 'Notifications and sounds'), 'نوتیف زنگ notif', () => page(_NotificationsPage())),
      _Found(Icons.lock_rounded, _gray, t('قفل و حریم خصوصی', 'Lock and privacy'), 'رمز اثر انگشت فیس آیدی امنیت passcode face id', () => page(_SecurityPage())),
      _Found(Icons.contrast_rounded, _blue, t('ظاهر و اندازه‌ی متن', 'Appearance and text size'), 'تیره روشن شب دارک فونت بزرگ رنگ dark font theme', () => page(_AppearancePage())),
      _Found(Icons.language_rounded, _purple, t('زبان', 'Language'), 'فارسی انگلیسی english', () => page(_LookPage())),
      _Found(Icons.storage_rounded, _green, t('حافظه و کش', 'Storage and cache'), 'حجم پاک کردن پشتیبان clear', () => page(_DataPage())),
      _Found(Icons.shield_rounded, _green, t('پروکسی تلگرام', 'Telegram proxy'), 'فیلتر proxy', () => page(const ProxyScreen())),
      if (Backend.live && !store.isDemo) _Found(Icons.devices_rounded, _indigo, t('دستگاه‌های واردشده', 'Signed-in devices'), 'گوشی دیگه کامپیوتر devices', () => page(const DevicesPage())),
      _Found(Icons.support_agent_rounded, _green, t('گفتگو با پشتیبانی', 'Chat with support'), 'کمک مشکل support', () => openSupport(context)),
      _Found(Icons.help_rounded, _orange, t('راهنما و قوانین', 'Help and legal'), 'آموزش درباره نسخه about', () => page(_AboutPage())),
    ];
  }

  Widget _finder(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Container(
          height: 46,
          padding: const EdgeInsets.only(left: 14, right: 4),
          decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(23)),
          child: Row(children: [
            Icon(Icons.search_rounded, size: 21, color: C.sub),
            const SizedBox(width: 8),
            Expanded(
              child: Directionality(textDirection: fieldDir(), child: TextField(
                controller: _find,
                textDirection: fieldDir(),
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() {}),
                style: TextStyle(fontSize: 16, color: C.ink),
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  hintText: hintOf(context.tr('دنبال چی می‌گردی؟ مثلاً شماره کارت', 'What are you looking for? e.g. card number')),
                  hintStyle: TextStyle(fontSize: 15, color: C.sub),
                ),
              )),
            ),
            if (_find.text.isNotEmpty)
              Tap(
                label: context.tr('پاک کردن', 'Clear'),
                onTap: () => setState(_find.clear),
                child: SizedBox(width: 44, height: 44, child: Icon(Icons.cancel_rounded, size: 20, color: C.sub)),
              ),
          ]),
        ),
      );

  Widget _results(BuildContext context) {
    final words = searchKey(_find.text).split(' ').where((w) => w.isNotEmpty).toList();
    final hits = _index(context).where((f) {
      final k = searchKey('${f.title} ${f.words}');
      return words.every(k.contains);
    }).toList();
    if (hits.isEmpty) {
      return EmptyState(
        icon: Icons.search_off_rounded,
        title: context.tr('پیدا نشد', 'Not found'),
        body: context.tr('یه کلمه‌ی دیگه امتحان کن یا از پشتیبانی بپرس.', 'Try another word, or ask support.'),
        action: context.tr('گفتگو با پشتیبانی', 'Chat with support'),
        onAction: () => openSupport(context),
      );
    }
    return SGroup(children: [
      for (final f in hits)
        STile(icon: f.icon, color: f.color, title: f.title, onTap: () {
          FocusManager.instance.primaryFocus?.unfocus();
          f.open();
        }),
    ]);
  }

  /// Personal ⇄ Business. Nothing is deleted: switching back brings every tool back.
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final s = store.settings;
    final sub = store.subscription;
    final site = store.site;
    final themeLabel = switch (s.themeMode) {
      'light' => context.tr('روشن', 'Light'),
      'dark' => context.tr('تیره', 'Dark'),
      _ => context.tr('خودکار', 'Automatic'),
    };
    final subLabel = sub.free
        ? context.tr('شخصی رایگان', 'Free personal')
        : sub.planId == 'trial'
        ? context.tr('آزمایشی · ${num2(sub.daysLeft, true)} روز مانده', 'Trial · ${sub.daysLeft} days left')
        : context.tr('اشتراک فعال · ${num2(sub.daysLeft, true)} روز مانده', 'Active · ${sub.daysLeft} days left');

    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        bottom: false,
        child: ListView(padding: EdgeInsets.fromLTRB(16, 0, 16, GlassTabBar.reserved), children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4, 16, 4, 4),
            child: AutoText(context.tr('تنظیمات', 'Settings'), style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: C.ink, letterSpacing: -0.3)),
          ),
          _finder(context),
          if (searchKey(_find.text).isNotEmpty) _results(context) else ...[

          // Store card: profile + subscription in one place.
          Padding(
            padding: EdgeInsets.only(top: 12),
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: squircle(color: C.card, radius: 18),
              child: Column(children: [
                Tap(
                  scale: 0.99,
                  onTap: () => pushPage(context, _ProfilePage()),
                  child: Padding(
                    padding: EdgeInsets.all(14),
                    child: Row(children: [
                      // the shop's logo (same as on invoices); the first letter until there is one
                      s.shopLogo.isNotEmpty && File(s.shopLogo).existsSync()
                          ? ShopMark(s: s, size: 56)
                          : Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(color: C.accentSoft, shape: BoxShape.circle),
                              alignment: Alignment.center,
                              child: AutoText(s.storeName.isEmpty ? 'I' : s.storeName.substring(0, 1),
                                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: C.accent)),
                            ),
                      SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          AutoText(s.storeName, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: C.ink)),
                          SizedBox(height: 2),
                          // the number lives here now: shop and account in one place
                          AutoText(
                            store.account == null
                                ? context.tr('ورود به حساب', 'Sign in')
                                : '${store.account!.shown(fa ? faDigits : (x) => x)} · ${s.personal ? context.tr('پروفایل و حساب', 'Profile and account') : context.tr('فروشگاه و حساب', 'Shop and account')}',
                            style: TextStyle(fontSize: 13, color: C.sub),
                          ),
                        ]),
                      ),
                      Icon(Icons.chevron_right_rounded, color: C.sub3),
                    ]),
                  ),
                ),
                Divider(height: 0.5, thickness: 0.5, color: C.line2, indent: 14, endIndent: 14),
                Tap(
                  scale: 0.99,
                  onTap: () => pushPage(context, SubscriptionScreen()),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(children: [
                      Icon(Icons.workspace_premium_rounded, color: _purple, size: 20),
                      SizedBox(width: 8),
                      Expanded(child: AutoText(subLabel, style: TextStyle(fontSize: 14, color: C.ink))),
                      AutoText(context.tr('مدیریت اشتراک', 'Manage'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.accent)),
                      Icon(Icons.chevron_right_rounded, size: 18, color: C.accent),
                    ]),
                  ),
                ),
              ]),
            ),
          ),

          if (!s.personal)
          SGroup(header: context.tr('کسب‌وکار', 'Business'), children: [
            if ((site != null || Server.on('site_builder')) && store.can(Perm.settings))
            STile(
              icon: Icons.storefront_rounded,
              color: _pink,
              title: context.tr('سایت فروشگاه', 'Online store'),
              value: site == null ? context.tr('ساخته نشده', 'Not set up') : (site.isBuilt ? context.tr('پیش‌نویس', 'Draft') : context.tr('وصل', 'Connected')),
              onTap: () => pushPage(context, const StoreHub()),
            ),
            STile(
              icon: Icons.groups_rounded,
              color: _indigo,
              title: context.tr('تیم فروش', 'Sales team'),
              value: store.team == null
                  ? null
                  : store.team!.isMember
                      ? TeamRole.fa(store.team!.role)
                      : context.tr('${num2(store.team!.members.length + 1, true)} نفر', '${store.team!.members.length + 1} people'),
              onTap: () => demoBlocked(context) ? null : pushPage(context, const TeamScreen()),
            ),
            if (SetupStep.progress(store).$1 < SetupStep.progress(store).$2 && store.can(Perm.settings))
              STile(
                icon: Icons.rocket_launch_rounded,
                color: _purple,
                title: context.tr('راه‌اندازی فروشگاه', 'Set up your shop'),
                value: context.tr('${num2(SetupStep.progress(store).$1, true)} از ${num2(SetupStep.progress(store).$2, true)}', '${SetupStep.progress(store).$1} of ${SetupStep.progress(store).$2}'),
                onTap: () => pushPage(context, const SetupScreen()),
              ),
            STile(icon: Icons.shopping_bag_rounded, color: _green, title: context.tr('فروش و سفارش‌ها', 'Sales and orders'), onTap: () => pushPage(context, _SalesHubPage())),
            if (store.can(Perm.settings))
            STile(icon: Icons.smart_toy_rounded, color: _indigo, title: context.tr('پاسخ خودکار و دستیار', 'Auto-reply and assistant'), value: s.autoMode == 'off' ? context.tr('خاموش', 'Off') : context.tr('روشن', 'On'), onTap: () => pushPage(context, _AutoReplyHubPage())),
            STile(
              icon: s.personal ? Icons.person_rounded : Icons.storefront_rounded,
              color: s.personal ? _blue : _purple,
              title: context.tr('حالت استفاده', 'Mode'),
              value: s.personal ? context.tr('شخصی', 'Personal') : context.tr('کسب‌وکار', 'Business'),
              subtitle: s.personal && store.bizEraseAt != null
                  ? context.tr('اطلاعات کسب‌وکارت تا ${listTime(store.bizEraseAt!, true)} نگه داشته می‌شه', 'Your business data is kept until ${listTime(store.bizEraseAt!, false)}')
                  : null,
              onTap: () => pickAccountMode(context),
            ),
          ]),

          if (s.personal)
            SGroup(children: [
            STile(
              icon: s.personal ? Icons.person_rounded : Icons.storefront_rounded,
              color: s.personal ? _blue : _purple,
              title: context.tr('حالت استفاده', 'Mode'),
              value: s.personal ? context.tr('شخصی', 'Personal') : context.tr('کسب‌وکار', 'Business'),
              subtitle: s.personal && store.bizEraseAt != null
                  ? context.tr('اطلاعات کسب‌وکارت تا ${listTime(store.bizEraseAt!, true)} نگه داشته می‌شه', 'Your business data is kept until ${listTime(store.bizEraseAt!, false)}')
                  : null,
              onTap: () => pickAccountMode(context),
            ),
              STile(icon: Icons.smart_toy_rounded, color: _indigo, title: context.tr('پاسخ خودکار و دستیار', 'Auto-reply and assistant'), value: s.autoMode == 'off' ? context.tr('خاموش', 'Off') : context.tr('روشن', 'On'), onTap: () => pushPage(context, _AutoReplyHubPage())),
            ]),

          SGroup(header: context.tr('برنامه', 'App'), children: [
            // the connected apps first: connecting / managing them is what people look for most
            STile(
              icon: Icons.hub_rounded,
              color: _blue,
              title: context.tr('برنامه‌های وصل‌شده', 'Connected apps'),
              value: () {
                final n = Channel.values.where((c) => store.isConnected(c)).length;
                return n == 0 ? null : context.tr('${num2(n, true)} برنامه', '$n apps');
              }(),
              onTap: () => pushPage(context, const ConnectedAppsPage()),
            ),
            // shops talking to shops (business accounts)
            if (!s.personal)
              STile(
                icon: Icons.storefront_rounded,
                color: _indigo,
                title: context.tr('اینزو به اینزو', 'Inzo to Inzo'),
                subtitle: InzoNet.I.me == null ? context.tr('ارتباط مستقیم با فروشگاه‌ها و عمده‌فروش‌ها', 'Talk directly with shops and wholesalers') : '@${InzoNet.I.me!.handle}',
                value: InzoNet.I.unread > 0 ? num2(InzoNet.I.unread, fa) : null,
                onTap: () => demoBlocked(context) ? null : openNet(context),
              ),
            STile(icon: Icons.chat_bubble_rounded, color: _teal, title: context.tr('چت‌ها', 'Chats'), subtitle: context.tr('پوشه‌ها، پاسخ آماده، رسانه، سلامت اتصال', 'Folders, quick replies, media, connection health'), onTap: () => pushPage(context, _ChatsHubPage())),
            STile(icon: Icons.notifications_rounded, color: _red, title: context.tr('اعلان‌ها و صدا', 'Notifications and sounds'), onTap: () => pushPage(context, _NotificationsPage())),
            STile(icon: Icons.lock_rounded, color: _gray, title: context.tr('حریم خصوصی و امنیت', 'Privacy and security'), onTap: () => pushPage(context, _SecurityPage())),
            STile(icon: Icons.palette_rounded, color: _purple, title: context.tr('ظاهر و زبان', 'Appearance and language'), value: '$themeLabel · ${fa ? 'فارسی' : 'English'}', onTap: () => pushPage(context, _LookPage())),
            STile(icon: Icons.storage_rounded, color: _green, title: context.tr('داده و حافظه', 'Data and storage'), value: s.proxyOn && s.proxies.isNotEmpty ? context.tr('پروکسی روشن', 'Proxy on') : null, onTap: () => pushPage(context, _DataHubPage())),
          ]),

          ValueListenableBuilder<List<InboxNote>>(
            valueListenable: store.notes,
            builder: (context, notes, _) {
              final unread = notes.where((n) => !n.seen).length;
              return SGroup(children: [
                if (notes.isNotEmpty)
                  STile(
                    icon: Icons.campaign_rounded,
                    color: _purple,
                    title: context.tr('پیام‌های اینزو', 'Messages from Inzo'),
                    value: unread > 0 ? context.tr('${num2(unread, true)} پیام تازه', '$unread new') : null,
                    onTap: () => openInzoChat(context),
                  ),
                STile(icon: Icons.support_agent_rounded, color: _green, title: context.tr('گفتگو با پشتیبانی', 'Chat with support'), onTap: () => openSupport(context)),
                if (store.account != null) const TgBotTile(),
                STile(icon: Icons.help_rounded, color: _orange, title: context.tr('راهنما و قوانین', 'Help and legal'), onTap: () => pushPage(context, _AboutPage())),
              ]);
            },
          ),
          SizedBox(height: 28),
          Padding(
            padding: EdgeInsets.zero,
            child: Column(children: [
              // the mark with its name, like the header (alone, the ring reads as «loading»)
              Directionality(
                textDirection: TextDirection.ltr,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  InzoMark(size: 22),
                  SizedBox(width: 6),
                  Text('inzo', style: TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w600, fontSize: 18, color: C.sub, height: 1.1)),
                ]),
              ),
              SizedBox(height: 4),
              Center(child: AutoText(context.isFa ? 'نسخه‌ی ${faDigits(AppInfo.version)}' : 'Version ${AppInfo.version}', style: TextStyle(fontSize: 13, color: C.sub))),
            ]),
          ),
          ],
        ]),
      ),
    );
  }
}

class _Found {
  const _Found(this.icon, this.color, this.title, this.words, this.open);
  final IconData icon;
  final Color color;
  final String title;
  final String words;
  final VoidCallback open;
}

/// The card number page, from anywhere it's missing (the payment request).
void openCardSettings(BuildContext context) {
  // where the shop's money goes: only its owner says
  if (!(context.store.team?.isOwner ?? true)) {
    toast(context, context.tr('شماره کارت رو فقط صاحب فروشگاه ثبت می‌کنه', 'Only the shop’s owner sets the card'));
    return;
  }
  pushPage(context, _PaymentPage());
}

// ───────────────────────── Grouped pages ─────────────────────────

class _SalesHubPage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final s = store.settings;
    return SettingsPage(title: context.tr('فروش و سفارش‌ها', 'Sales and orders'), children: [
      SGroup(children: [
        if (store.can(Perm.orders) || store.can(Perm.reports))
        STile(icon: Icons.receipt_long_rounded, color: _green, title: context.tr('سفارش‌ها و گزارش‌ها', 'Orders and reports'), value: num2(store.orders.length, fa), onTap: () => pushPage(context, SalesScreen())),
        if (store.can(Perm.stock))
        STile(icon: Icons.warehouse_rounded, color: _orange, title: context.tr('انبار و موجودی', 'Stock'), value: num2(store.products.length, fa), onTap: () => pushPage(context, const StockScreen())),
        STile(icon: Icons.today_rounded, color: _purple, title: context.tr('کارهای امروز', 'Today’s jobs'), onTap: () => pushPage(context, const TodayScreen())),
      ]),
      if (store.can(Perm.settings)) ...[
      SGroup(
        footer: context.tr('یه خط بالای گفتگوها که می‌گه امروز چندتا کار داری: جواب، رسید، یادآوری پرداخت.', 'One line above your chats with today’s jobs: replies, receipts, payment reminders.'),
        children: [
          SSwitch(icon: Icons.dashboard_rounded, color: _indigo, title: context.tr('کارهای امروز بالای گفتگوها', 'Today’s jobs above the chats'), value: s.radarOn, onChanged: (v) => store.updateSettings((x) => x.radarOn = v)),
        ],
      ),
      SGroup(children: [
        if (store.team?.isOwner ?? true)
        STile(icon: Icons.credit_card_rounded, color: _blue, title: context.tr('پرداخت کارت‌به‌کارت', 'Card payment'), onTap: () => pushPage(context, _PaymentPage())),
        STile(
          icon: Icons.inventory_2_rounded,
          color: _teal,
          title: context.tr('روش ارسال', 'Shipping'),
          value: s.shipMethods.isEmpty ? context.tr('تعیین نشده', 'Not set') : s.shipMethods.map((e) => store.carrierName(e.id, fa)).join('، '),
          onTap: () => pushPage(context, const ShippingScreen()),
        ),
        STile(icon: Icons.print_rounded, color: _gray, title: context.tr('چاپ فاکتور و برچسب', 'Invoice and label printing'), value: s.printerName.isEmpty ? null : s.printerName, onTap: () => pushPage(context, _PrintPage())),
        STile(icon: Icons.local_shipping_rounded, color: _orange, title: context.tr('اطلاع‌رسانی سفارش', 'Order updates'), value: s.orderNotify ? context.tr('روشن', 'On') : context.tr('خاموش', 'Off'), onTap: () => pushPage(context, _OrderUpdatesPage())),
      ]),
      ],
    ]);
  }
}

class _AutoReplyHubPage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final s = store.settings;
    return SettingsPage(title: context.tr('پاسخ خودکار و دستیار', 'Auto-reply and assistant'), children: [
      SGroup(children: [
        STile(icon: Icons.auto_awesome_rounded, color: _indigo, title: context.tr('دستیار هوشمند', 'Assistant'), onTap: () => pushPage(context, _AssistantPage())),
        STile(icon: Icons.schedule_rounded, color: _green, title: context.tr('ساعت کاری', 'Business hours'), value: s.hoursOn ? '${hhmm(s.fromMin, fa)}–${hhmm(s.toMin, fa)}' : context.tr('خاموش', 'Off'), onTap: () => pushPage(context, _HoursPage())),
        STile(icon: Icons.edit_note_rounded, color: _orange, title: context.tr('قالب پیام‌ها', 'Message templates'), onTap: () => pushPage(context, TemplatesScreen())),
        STile(icon: Icons.support_agent_rounded, color: _purple, title: context.tr('سپردن چت به اپراتور', 'Handing chats to people'), value: Handoff.waitLabel(s.handoffWait, fa), onTap: () => pushPage(context, const HandoffPage())),
      ]),
    ]);
  }
}

class _ChatsHubPage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    return SettingsPage(title: context.tr('چت‌ها', 'Chats'), children: [
      SGroup(children: [
        STile(icon: Icons.monitor_heart_rounded, color: _green, title: context.tr('سلامت اتصال', 'Connection health'), onTap: () => pushPage(context, const HealthScreen())),
        STile(icon: Icons.folder_rounded, color: _teal, title: context.tr('فولدرهای گفتگو', 'Chat folders'), value: num2(store.folders.length, fa), onTap: () => pushPage(context, FoldersPage())),
        STile(icon: Icons.bolt_rounded, color: _orange, title: context.tr('پاسخ‌های آماده', 'Quick replies'), value: num2(store.quickReplies.length, fa), onTap: () => pushPage(context, QuickRepliesScreen())),
        STile(icon: Icons.collections_rounded, color: _pink, title: context.tr('کتابخانه‌ی رسانه', 'Media library'), value: num2(store.mediaLibrary.length, fa), onTap: () => pushPage(context, MediaLibraryPage())),
      ]),
      SGroup(
        footer: context.tr(
          'گفتگو رو به سمت مخالفِ رفتن به تب بعدی بکش تا دکمه‌های خوانده‌شده، پین، فردا یا بی‌صدا و آرشیو بیان؛ اگه تا ته بکشی آرشیو می‌شه. با خاموش کردنش، کشیدن روی لیست فقط تب‌ها رو عوض می‌کنه.',
          'Drag a chat the opposite way from the next tab to show Read, Pin, Tomorrow or Mute, and Archive; drag all the way to archive. Turned off, dragging the list only switches tabs.',
        ),
        children: [
          SSwitch(icon: Icons.swipe_rounded, color: _purple, title: context.tr('کشیدن روی گفتگوها', 'Swipe on chats'), value: store.settings.chatSwipe, onChanged: (v) => store.updateSettings((x) => x.chatSwipe = v)),
        ],
      ),
      SGroup(
        footer: context.tr('میکروفون رو نگه دار و حرف بزن؛ همون لحظه توی کادر نوشته می‌شه و با «مرتبش کن» تمیزش می‌کنی. برای ویس، توی همون کادر «ویس بفرست» رو بزن.',
            'Hold the mic and talk: it’s written into the box as you speak, and «Tidy it up» cleans it. For a voice message, tap «Send a voice» in the same panel.'),
        children: [
          SSwitch(icon: Icons.graphic_eq_rounded, color: _indigo, title: context.tr('تایپ با صدا', 'Voice typing'), value: store.settings.voiceTyping, onChanged: (v) => store.updateSettings((x) => x.voiceTyping = v)),
          if (store.settings.voiceTyping) const SttModelTile(),
          // V1 (17-12): the assistant acts only on your voice
          const VoicePrintTile(),
        ],
      ),
      SGroup(
        footer: context.tr('توی این ساعت‌ها اعلان پیام‌ها بی‌صدا میان. سفارش جدید سایت و رسید پرداخت همچنان صدا دارن.',
            'In these hours chat notifications come silently. New site orders and payment receipts still ring.'),
        children: [
          SSwitch(icon: Icons.bedtime_rounded, color: _indigo, title: context.tr('ساعات سکوت', 'Quiet hours'), value: store.settings.quietOn, onChanged: (v) => store.updateSettings((x) => x.quietOn = v)),
          if (store.settings.quietOn) ...[
            STile(icon: Icons.nightlight_round, color: _gray, title: context.tr('از', 'From'), value: hhmm(store.settings.quietFrom, fa), onTap: () => _pickQuiet(context, true)),
            STile(icon: Icons.wb_twilight_rounded, color: _gray, title: context.tr('تا', 'Until'), value: hhmm(store.settings.quietTo, fa), onTap: () => _pickQuiet(context, false)),
          ],
        ],
      ),
    ]);
  }
}

class _LookPage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final s = store.settings;
    final themeLabel = switch (s.themeMode) {
      'light' => context.tr('روشن', 'Light'),
      'dark' => context.tr('تیره', 'Dark'),
      _ => context.tr('خودکار', 'Automatic'),
    };
    final work = switch (s.workLang) {
      'en' => 'English',
      'auto' => context.tr('زبان هر مشتری', 'Each customer’s'),
      _ => 'فارسی',
    };
    return SettingsPage(title: context.tr('ظاهر و زبان', 'Appearance and language'), children: [
      SGroup(children: [
        STile(icon: Icons.contrast_rounded, color: _blue, title: context.tr('ظاهر', 'Appearance'), value: themeLabel, onTap: () => pushPage(context, _AppearancePage())),
      ]),
      SGroup(
        header: context.tr('زبان', 'Language'),
        footer: context.tr(
            '«زبان برنامه» برای منوها و دکمه‌هاست. «زبان کار» زبانیه که دستیار و /ai باهاش می‌نویسن، ویس‌هات با اون فهمیده می‌شه، و پیام‌های پیش‌فرض (خوش‌آمد، پاسخ‌های سریع، قالب‌ها) به اون زبانن. «زبان هر مشتری» یعنی به هر مشتری به زبان خودش.',
            '“App language” is for menus and buttons. “Work language” is what the assistant and /ai write in, what your voice is heard as, and the language of default messages (welcome, quick replies, templates). “Each customer’s” writes to every customer in their own language.'),
        children: [
          STile(
            icon: Icons.language_rounded,
            color: _purple,
            title: context.tr('زبان برنامه', 'App language'),
            value: fa ? 'فارسی' : 'English',
            onTap: () => _pick(context, context.tr('زبان برنامه', 'App language'), [('fa', 'فارسی'), ('en', 'English')], store.lang, store.setLang),
          ),
          STile(
            icon: Icons.translate_rounded,
            color: _green,
            title: context.tr('زبان کار', 'Work language'),
            value: work,
            onTap: () => _pick(context, context.tr('زبان کار', 'Work language'),
                [('fa', 'فارسی'), ('en', 'English'), ('auto', context.tr('زبان هر مشتری', 'Each customer’s language'))], s.workLang, store.setWorkLang),
          ),
        ],
      ),
    ]);
  }

  void _pick(BuildContext context, String title, List<(String, String)> options, String current, void Function(String) on) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 10),
          Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3))),
          Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 8), child: AutoText(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink))),
          for (final o in options)
            ListTile(
              title: AutoText(o.$2, style: TextStyle(fontSize: 16, color: C.ink)),
              trailing: o.$1 == current ? Icon(Icons.check_rounded, color: C.accent) : null,
              onTap: () {
                Navigator.of(ctx).pop();
                on(o.$1);
              },
            ),
          const SizedBox(height: 10),
        ]),
      ),
    );
  }
}

class _DataHubPage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    return SettingsPage(title: context.tr('داده و حافظه', 'Data and storage'), children: [
      SGroup(children: [
        STile(icon: Icons.storage_rounded, color: _green, title: context.tr('حافظه و کش', 'Storage and cache'), onTap: () => pushPage(context, _DataPage())),
        STile(icon: Icons.shield_rounded, color: _green, title: context.tr('پروکسی تلگرام', 'Telegram proxy'), value: s.proxyOn && s.proxies.isNotEmpty ? context.tr('فعال', 'On') : context.tr('غیرفعال', 'Off'), onTap: () => pushPage(context, ProxyScreen())),
      ]),
    ]);
  }
}

// ───────────────────────── Profile ─────────────────────────

/// «فروشگاه و حساب»: the shop's name and logo, and the account under it (number, member
/// since, devices, sync, sign out, delete) — one place instead of two rows in Settings.
class _ProfilePage extends StatelessWidget {
  _ProfilePage();

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final personal = store.settings.personal;
    return SettingsPage(title: personal ? context.tr('پروفایل و حساب', 'Profile and account') : context.tr('فروشگاه و حساب', 'Shop and account'), children: [
      SGroup(
        footer: context.tr('این نام تو برنامه و پیام‌های خودکار استفاده می‌شه.', 'Used across the app and in automatic messages.'),
        children: [
          SField(label: personal ? context.tr('نام', 'Name') : context.tr('نام فروشگاه', 'Store name'), initial: store.settings.storeName, onChanged: (v) => store.updateSettings((x) => x.storeName = v)),
          const ShopLogoTile(),
        ],
      ),
      ...const AccountPage().sections(context),
    ]);
  }
}

// ───────────────────────── Channels ─────────────────────────

/// Opens the screen that connects / signs out of one app (Telegram, Instagram…).
void openChannelConnect(BuildContext context, Channel ch) {
  if (demoBlocked(context)) return;
  // Bale / Rubika bots, Instagram and WhatsApp are the shop's: only its owner connects them
  if (ch != Channel.tg && !(context.store.team?.isOwner ?? true)) {
    toast(context, context.tr('وصل کردن برنامه‌ها کار صاحب فروشگاهه', 'Only the shop’s owner connects apps'));
    return;
  }
  if (context.store.appsOff.contains(ch.id)) {
    toast(context, context.tr('اتصال این برنامه برای حسابت بسته شده؛ با پشتیبانی در تماس باش', 'This app is turned off for your account — contact support'));
    return;
  }
  if (ch == Channel.tg) {
    pushPage(context, ConnectScreen());
  } else if (ch == Channel.bl || ch == Channel.rb) {
    pushPage(context, BotConnectScreen(channel: ch));
  } else if (ch == Channel.et) {
    toast(context, context.tr('ایتا از طریق «پیام‌های گوشی» روی اندروید میاد', 'Eitaa comes in through “Phone notifications” on Android'));
  } else {
    pushPage(context, SocialConnectScreen(channel: ch));
  }
}

/// Every app Inzo can connect, with its state (also reachable from the chat list).
class ConnectedAppsPage extends StatelessWidget {
  const ConnectedAppsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final st = store.settings;
    return SettingsPage(title: context.tr('برنامه‌های وصل‌شده', 'Connected apps'), children: [
      SGroup(
        footer: Platform.isAndroid
            ? context.tr('«اتصال دائمی» یه اعلان کوچیک ثابت نشون می‌ده تا اندروید اینزو رو نبنده. «پیام‌های گوشی» پیوی بله، روبیکا، ایتا، اینستاگرام و واتس‌اپ رو از اعلان‌های گوشی میاره (فقط متن؛ جواب دادن اگه اعلان اون اپ دکمه‌ی پاسخ داشته باشه).',
                '“Stay connected” shows a small permanent notification so Android keeps Inzo running. “Phone notifications” brings Bale, Rubika, Eitaa, Instagram and WhatsApp PVs from your notifications (text only; replying works when that app’s notification has a Reply button).')
            : Platform.isIOS
                ? context.tr('روی آیفون، اعلان فقط وقتی کار می‌کنه که اینزو باز یا تازه بسته شده باشه.', 'On iPhone, notifications work while Inzo is open or was just closed.')
                : null,
        children: [
          SSwitch(
            icon: Icons.notifications_active_rounded,
            color: Color(0xFFFF3B30),
            title: context.tr('اعلان پیام‌های جدید', 'New message notifications'),
            value: st.localNotifs,
            onChanged: (v) => store.updateSettings((x) => x.localNotifs = v),
          ),
          if (Platform.isAndroid)
            SSwitch(
              icon: Icons.bolt_rounded,
              color: Color(0xFF30C15A),
              title: context.tr('اتصال دائمی', 'Stay connected'),
              value: st.keepAlive,
              onChanged: (v) {
                store.updateSettings((x) => x.keepAlive = v);
                v ? StayConnected.start() : StayConnected.stop();
              },
            ),
          if (Platform.isAndroid)
            SSwitch(
              icon: Icons.mark_chat_unread_rounded,
              color: Color(0xFF0A84FF),
              title: context.tr('پیام‌های گوشی (پیوی‌ها)', 'Phone notifications (PVs)'),
              value: st.notifBridge,
              onChanged: (v) async {
                if (v && !await NotifBridge.granted()) {
                  await NotifBridge.ask();
                  if (!await NotifBridge.granted()) {
                    if (context.mounted) toast(context, context.tr('اول به اینزو اجازه‌ی خوندن اعلان‌ها رو بده', 'Allow Inzo to read notifications first'));
                    return;
                  }
                }
                store.updateSettings((x) => x.notifBridge = v);
                v ? NotifBridge.start(store) : NotifBridge.stop();
              },
            ),
        ],
      ),
      SGroup(
        footer: Platform.isAndroid
            ? context.tr('بله و روبیکا با ربات وصل می‌شن. اینستاگرام (پیج بیزنس) و واتس‌اپ بیزنس تو حالت کسب‌وکار. پیوی‌ها از «پیام‌های گوشی» میان.',
                'Bale and Rubika connect through a bot. Instagram (business page) and WhatsApp Business in business mode. PVs come in through “Phone notifications”.')
            : context.tr('بله و روبیکا با ربات وصل می‌شن. اینستاگرام (پیج بیزنس) و واتس‌اپ بیزنس تو حالت کسب‌وکار.',
                'Bale and Rubika connect through a bot. Instagram (business page) and WhatsApp Business in business mode.'),
        children: [
          // Eitaa only comes in through Android's notifications
          for (final ch in Channel.values.where((c) => !store.appsOff.contains(c.id) && (c != Channel.et || Platform.isAndroid)))
            Tap(
              scale: 0.985,
              onTap: () => openChannelConnect(context, ch),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: ch.color, borderRadius: BorderRadius.circular(8)),
                    child: Center(child: BrandIcon(channel: ch, size: 17, color: Colors.white)),
                  ),
                  SizedBox(width: 14),
                  Expanded(child: AutoText(fa ? ch.nameFa : ch.nameEn, style: TextStyle(fontSize: 16, color: C.ink))),
                  // connected: a clear green mark; not connected: a «connect» button
                  if (store.hub.adapterFor(ch).isLive || (store.account != null && store.isConnected(ch)))
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.check_circle_rounded, size: 17, color: C.greenInk),
                      SizedBox(width: 4),
                      AutoText(context.tr('متصل', 'Connected'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.greenInk)),
                    ])
                  else
                    Container(
                      height: 30,
                      padding: EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(16)),
                      child: AutoText(context.tr('وصل کن', 'Connect'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.accent)),
                    ),
                ]),
              ),
            ),
        ],
      ),
    ]);
  }
}

// ───────────────────────── Folders ─────────────────────────

class FoldersPage extends StatelessWidget {
  FoldersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    return SettingsPage(title: context.tr('فولدرهای گفتگو', 'Chat folders'), children: [
      SGroup(
        footer: context.tr('فولدرها کنار تب‌های صندوق نمایش داده می‌شن.', 'Folders appear next to the inbox tabs.'),
        children: [
          for (final f in store.folders)
            STile(
              icon: Icons.folder_rounded,
              color: _teal,
              title: f.name,
              subtitle: _describe(context, f, fa),
              onTap: () => showFolderEditor(context, f),
            ),
          STile(icon: Icons.add_rounded, color: _blue, title: context.tr('ساخت فولدر جدید', 'Create a folder'), onTap: () => showFolderEditor(context, null)),
        ],
      ),
    ]);
  }

  String _describe(BuildContext context, ChatFolder f, bool fa) {
    final parts = <String>[];
    if (f.channels.isNotEmpty) parts.add(f.channels.map((c) => fa ? Channel.byId(c).nameFa : Channel.byId(c).nameEn).join('، '));
    if (f.tags.isNotEmpty) parts.add(f.tags.map((t) => tagLabel(t, fa)).join('، '));
    if (f.onlyWaiting) parts.add(context.tr('فقط منتظر تو', 'Needs you only'));
    return parts.isEmpty ? context.tr('همه‌ی گفتگوها', 'All chats') : parts.join(' · ');
  }
}

Future<void> showFolderEditor(BuildContext context, ChatFolder? existing) {
  final store = AppScope.read(context);
  final f = existing ?? ChatFolder(id: 'f${DateTime.now().microsecondsSinceEpoch}', name: '');
  final name = TextEditingController(text: f.name);
  final allTags = {...kTagLabels.keys, ...store.customers.expand((c) => c.tags)}.toList();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.card,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final fa = store.isFa;
      String tr(String a, String b) => fa ? a : b;
      Widget chip(String label, bool on, VoidCallback onTap, {Widget? lead}) => Tap(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: AnimatedContainer(
              duration: Duration(milliseconds: 160),
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: on ? C.accent : C.field, borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (lead != null) ...[lead, SizedBox(width: 6)],
                AutoText(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: on ? Colors.white : C.text2)),
              ]),
            ),
          );
      return Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoText(existing == null ? tr('فولدر جدید', 'New folder') : tr('ویرایش فولدر', 'Edit folder'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
          SizedBox(height: 14),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: squircle(color: C.field, radius: 14),
            child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
              controller: name,
              autofocus: existing == null,
              style: TextStyle(color: C.ink, fontSize: 16),
              decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf(tr('نام فولدر، مثلاً «عمده‌ها»', 'Folder name, e.g. "Wholesale"')), hintStyle: TextStyle(color: C.sub)),
            )),
          ),
          SizedBox(height: 16),
          AutoText(tr('برنامه‌ها', 'Apps'), style: TextStyle(fontSize: 13, color: C.sub)),
          SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final ch in Channel.values)
              chip(fa ? ch.nameFa : ch.nameEn, f.channels.contains(ch.id), () => set(() => f.channels.contains(ch.id) ? f.channels.remove(ch.id) : f.channels.add(ch.id)),
                  lead: BrandIcon(channel: ch, size: 15, color: f.channels.contains(ch.id) ? Colors.white : ch.color)),
          ]),
          SizedBox(height: 16),
          AutoText(tr('برچسب مشتری', 'Customer tags'), style: TextStyle(fontSize: 13, color: C.sub)),
          SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final t in allTags) chip(tagLabel(t, fa), f.tags.contains(t), () => set(() => f.tags.contains(t) ? f.tags.remove(t) : f.tags.add(t))),
          ]),
          SizedBox(height: 16),
          chip(tr('فقط گفتگوهای منتظر تو', 'Only chats that need you'), f.onlyWaiting, () => set(() => f.onlyWaiting = !f.onlyWaiting)),
          SizedBox(height: 18),
          PrimaryButton(
            label: tr('ذخیره', 'Save'),
            onTap: () {
              if (name.text.trim().isEmpty) return;
              f.name = name.text.trim();
              store.saveFolder(f);
              Navigator.of(ctx).pop();
            },
          ),
          if (existing != null) ...[
            SizedBox(height: 8),
            Tap(
              onTap: () {
                store.deleteFolder(existing);
                Navigator.of(ctx).pop();
              },
              child: Padding(
                padding: EdgeInsets.all(10),
                child: Center(child: AutoText(tr('حذف فولدر', 'Delete folder'), style: TextStyle(color: C.red, fontWeight: FontWeight.w600))),
              ),
            ),
          ],
        ]),
      );
    }),
  );
}

// ───────────────────────── Media library ─────────────────────────

class MediaLibraryPage extends StatelessWidget {
  MediaLibraryPage();

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final items = store.mediaLibrary;
    // products from the inventory with a photo are in the library by themselves
    final prods = [for (final p in store.products) if (p.active && p.images.any((i) => File(i).existsSync())) p];
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        child: Column(children: [
          BackHeader(
            title: context.tr('کتابخانه‌ی رسانه', 'Media library'),
            trailing: Tap(
              onTap: () async {
                final p = await Media.pick();
                if (p != null) store.addMedia(p);
              },
              label: context.tr('افزودن', 'Add'),
              child: SizedBox(width: 44, height: 44, child: Icon(Icons.add_rounded, size: 26, color: C.accent)),
            ),
          ),
          if (prods.isNotEmpty)
            SizedBox(
              height: 128,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                scrollDirection: Axis.horizontal,
                itemCount: prods.length,
                separatorBuilder: (c, i) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final p = prods[i];
                  return SizedBox(
                    width: 92,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.file(File(p.images.firstWhere((x) => File(x).existsSync())), fit: BoxFit.cover, cacheWidth: 240),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: C.ink, fontWeight: FontWeight.w600)),
                    ]),
                  );
                },
              ),
            ),
          if (prods.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: AutoText(context.tr('محصول‌های انبار خودشون اینجان (از انبار ویرایش کن). پایین: عکس‌های دیگه‌ات.', 'Inventory products are here by themselves (edit them in the inventory). Below: your other photos.'),
                  style: TextStyle(fontSize: 12, color: C.sub, height: 1.5)),
            ),
          Expanded(
            child: items.isEmpty
                ? EmptyState(
                    icon: Icons.collections_outlined,
                    title: context.tr('هنوز عکسی نیست', 'No photos yet'),
                    body: context.tr('عکس محصول‌هات رو اینجا اضافه کن تا تو چت با یه لمس بفرستی.', 'Add product photos here to send them in one tap from any chat.'),
                  )
                : GridView.count(
                    padding: EdgeInsets.all(12),
                    crossAxisCount: 3,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                    children: [
                      for (final p in items)
                        GestureDetector(
                          onLongPress: () async {
                            HapticFeedback.mediumImpact();
                            final ok = await showCupertinoDialog<bool>(
                              context: context,
                              builder: (ctx) => CupertinoAlertDialog(
                                title: AutoText(context.tr('حذف از کتابخانه؟', 'Remove from library?')),
                                actions: [
                                  CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
                                  CupertinoDialogAction(isDestructiveAction: true, child: AutoText(context.tr('حذف', 'Remove')), onPressed: () => Navigator.of(ctx).pop(true)),
                                ],
                              ),
                            );
                            if (ok == true) store.removeMedia(p);
                          },
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.file(File(Media.resolve(p)), fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: C.field)),
                          ),
                        ),
                    ],
                  ),
          ),
        ]),
      ),
    );
  }
}

// ───────────────────────── Assistant ─────────────────────────

class _AssistantPage extends StatelessWidget {
  _AssistantPage();

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    final sub = store.subscription;
    final fa = store.isFa;
    final used = sub.aiUsed.clamp(0, sub.aiPerMonth);
    return SettingsPage(title: context.tr('دستیار هوشمند', 'Assistant'), children: [
      SGroup(children: [
        STile(icon: Icons.record_voice_over_rounded, color: _indigo, title: context.tr('چی می‌تونم بگم؟ · گوش دادن · حالت تست', 'What can I say? · listening · test mode'), onTap: () => pushPage(context, const AssistantHelpScreen())),
      ]),
      SGroup(children: [
        Tap(
          scale: 0.985,
          onTap: () => pushPage(context, SubscriptionScreen()),
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                AutoText(context.tr('مصرف این ماه', 'This month'), style: TextStyle(fontSize: 14, color: C.sub)),
                Spacer(),
                AutoText('${aiTokens(used, fa)} / ${aiTokens(sub.aiPerMonth, fa)}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink)),
              ]),
              SizedBox(height: 10),
              UsageBar(value: sub.aiPerMonth == 0 ? 0 : used / sub.aiPerMonth),
              if (sub.aiExtra > 0) ...[
                SizedBox(height: 8),
                AutoText(context.tr('بسته‌ی اضافه: ${num2(sub.aiExtra, true)} پیام', 'Add-on: ${sub.aiExtra} messages'), style: TextStyle(fontSize: 13, color: C.accent)),
              ],
            ]),
          ),
        ),
      ]),
      SGroup(
        header: context.tr('دایرکت هوشمند', 'Smart DM'),
        footer: context.tr(
            'هوش مصنوعی فقط با اطلاعات فروشگاه، محصول‌ها و «درباره‌ی کسب‌وکار من» جواب می‌ده و چیزی از خودش نمی‌سازه. وقتی تو خودت توی یه چت باشی (۳۰ دقیقه‌ی اخیر)، دخالت نمی‌کنه. پست و ریلز و عکسی که مشتری می‌فرسته سؤال حساب نمی‌شه.\nتلگرام حساب شخصیه: برای اینکه تلگرام محدودش نکنه، جواب خودکار حداکثر ${num2(AppState.tgAutoPerHour, true)} پیام در ساعت، هر چت یک بار در ${num2(AppState.tgAutoGapMinutes, true)} دقیقه، و هیچ‌وقت در گروه‌ها.',
            'The assistant only answers when it is sure; everything else is handed to you.\nTelegram is a personal account: so Telegram doesn’t limit it, auto-replies there are at most ${AppState.tgAutoPerHour} an hour, one per chat every ${AppState.tgAutoGapMinutes} minutes, and never in groups.'),
        children: [
          for (final o in [
            ('off', context.tr('خاموش', 'Off'), context.tr('فقط پیشنهاد جواب کنار کادر تایپ', 'Only suggestions next to the text box')),
            ('sure', context.tr('اگه مطمئنه جواب بده', 'Answer when sure'), context.tr('وگرنه چیزی نمی‌فرسته و گفتگو رو به تو می‌سپاره', 'Otherwise sends nothing and hands the chat to you')),
            ('always', context.tr('همیشه جواب بده', 'Always answer'), context.tr('اگه نمی‌دونه، می‌گه بررسی می‌کنم و به تو می‌سپاره', 'If it doesn’t know, says it will check and hands over')),
          ])
            STile(
              icon: o.$1 == 'off' ? Icons.do_not_disturb_on_outlined : Icons.smart_toy_rounded,
              color: o.$1 == 'off' ? C.sub : _indigo,
              title: o.$2,
              subtitle: o.$3,
              trailing: s.autoMode == o.$1 ? Icon(Icons.check_rounded, color: C.accent) : const SizedBox(width: 24),
              onTap: () => store.updateSettings((x) => x.autoMode = o.$1),
            ),
          STile(
            icon: Icons.storefront_outlined,
            color: _orange,
            title: context.tr('درباره‌ی کسب‌وکار من', 'About my business'),
            subtitle: s.bizAbout.trim().isEmpty ? context.tr('هنوز ننوشتی؛ جواب‌ها دقیق‌تر می‌شن', 'Not written yet — makes answers sharper') : s.bizAbout.trim().replaceAll('\n', ' '),
            onTap: () => pushPage(context, const BizAboutScreen()),
          ),
        ],
      ),
      SGroup(
        header: context.tr('فروشنده‌ی هوشمند', 'Smart seller'),
        footer: context.tr(
            'با مشتری حرف می‌زنه، از روی محصول‌ها و موجودی واقعی سفارش می‌گیره، خلاصه با قیمت واقعی می‌فرسته و با «تأیید» مشتری ثبتش می‌کنه (موجودی کنار گذاشته می‌شه)، شماره کارت می‌ده و رسید رو می‌خونه. تأیید پول همیشه با خودته: هر صبح رسیدها رو می‌بینی و تأیید یا رد می‌کنی. سفارشی که تا ${num2(s.salesHoldHours, true)} ساعت رسید نفرسته لغو می‌شه و موجودی برمی‌گرده. شکایت، مرجوعی یا هر جا مطمئن نباشه، گفتگو رو به تو می‌سپاره. شماره و آدرس مشتری برای هوش مصنوعی فرستاده نمی‌شه؛ روی گوشی خونده می‌شه.\nوقتی اینزو روی گوشی بازه یا در پس‌زمینه‌ست، همه‌ی کارها روی گوشی انجام می‌شه. با «وقتی اینزو بسته‌ست هم» در اینستاگرام روی سرور اینزو جواب می‌ده و سفارش رو یادداشت می‌کنه؛ ثبت و شماره کارت می‌مونه برای وقتی اینزو باز شد.',
            'Talks to customers, takes orders from your real products and stock, sends a summary with real prices, places it on the customer’s “confirm” (stock is held), gives your card number and reads the receipt. Money is always confirmed by you: each morning you see the receipts and confirm or reject. An order with no receipt in ${s.salesHoldHours} hours is canceled and its stock comes back. Complaints, returns or anything it isn’t sure about go to you. Customer phone numbers and addresses aren’t sent to the AI.\nWhile Inzo is open or in the background, everything happens on this phone. With “Also when Inzo is closed”, on Instagram it answers from Inzo’s server and notes the order; placing it and the card number wait until Inzo is open again.'),
        children: [
          SSwitch(icon: Icons.storefront_rounded, color: _indigo, title: context.tr('فروشنده‌ی هوشمند', 'Smart seller'), value: s.salesAgent, onChanged: (v) async {
            // on = customers' words go to AI: asked first (App Store 5.1.2(i))
            if (v && !await AiPrivacy.ensure(fa: store.isFa)) return;
            store.updateSettings((x) => x.salesAgent = v);
            unawaited(SalesAgent.syncPack(store, force: true).then((_) => SalesAgent.live(store)));
          }),
          if (s.salesAgent) ...[
            if (s.cardNumber.trim().isEmpty)
              STile(icon: Icons.credit_card_off_rounded, color: C.red, title: context.tr('شماره کارت ثبت نشده', 'No card number'), subtitle: context.tr('بدون شماره کارت، بعد از ثبت سفارش گفتگو به تو سپرده می‌شه', 'Without it, chats are handed to you after the order')),
            STile(
              icon: Icons.percent_rounded,
              color: _orange,
              title: context.tr('حداکثر تخفیف', 'Max discount'),
              value: s.salesMaxOff == 0 ? context.tr('تخفیف نده', 'None') : '${num2(s.salesMaxOff, fa)}٪',
              onTap: () => _pickInt(context, [0, 5, 10, 15], s.salesMaxOff, (v) => v == 0 ? context.tr('تخفیف نده', 'None') : '${num2(v, fa)}٪', (v) => store.updateSettings((x) => x.salesMaxOff = v)),
            ),
            STile(
              icon: Icons.timer_outlined,
              color: _indigo,
              title: context.tr('نگه داشتن سفارش بدون رسید', 'Hold an unpaid order'),
              value: context.tr('${num2(s.salesHoldHours, true)} ساعت', '${s.salesHoldHours} h'),
              onTap: () => _pickInt(context, [24, 48, 72], s.salesHoldHours, (v) => context.tr('${num2(v, true)} ساعت', '$v h'), (v) => store.updateSettings((x) => x.salesHoldHours = v)),
            ),
            SSwitch(
                icon: Icons.cloud_done_rounded,
                color: _green,
                title: context.tr('وقتی اینزو بسته‌ست هم (اینستاگرام)', 'Also when Inzo is closed (Instagram)'),
                subtitle: context.tr('محصول‌ها، قیمت‌ها و موجودی برای این کار روی سرور اینزو می‌مونه', 'Products, prices and stock are kept on Inzo’s server for this'),
                value: s.salesAlways,
                onChanged: (v) {
                  store.updateSettings((x) => x.salesAlways = v);
                  unawaited(SalesAgent.syncPack(store, force: true).then((_) => SalesAgent.live(store)));
                }),
            // S10 (21-12): when it answers
            STile(
              icon: Icons.filter_alt_rounded,
              color: _indigo,
              title: context.tr('کی جواب بده', 'When to answer'),
              value: switch (s.salesMode) {
                'dm' => context.tr('فقط بعد از دایرکت هوشمند', 'Only after smart DM'),
                'all' => context.tr('همه‌ی دایرکت‌ها', 'Every DM'),
                _ => context.tr('فقط سؤال‌های خرید', 'Buying questions only'),
              },
              onTap: () {
                const modes = ['buy', 'dm', 'all'];
                final labels = [
                  context.tr('فقط سؤال‌های خرید (پیشنهادی) — سلام و ایموجی و پیام دوستانه هزینه‌ی هوش مصنوعی نداره', 'Buying questions only (recommended) — hellos, emoji and friendly chat cost no AI'),
                  context.tr('فقط بعد از دایرکت هوشمند', 'Only after smart DM'),
                  context.tr('همه‌ی دایرکت‌ها', 'Every DM'),
                ];
                _pickInt(context, [0, 1, 2], modes.indexOf(s.salesMode) < 0 ? 0 : modes.indexOf(s.salesMode), (v) => labels[v], (v) {
                  store.updateSettings((x) => x.salesMode = modes[v]);
                  unawaited(SalesAgent.syncPack(store, force: true));
                });
              },
            ),
            SSwitch(
                icon: Icons.smart_toy_outlined,
                color: _indigo,
                title: context.tr('بگو که جواب خودکاره', 'Say replies are automatic'),
                subtitle: context.tr('خاموش: مشتری فرقی حس نمی‌کنه. با «اپراتور» یا شکایت، گفتگو به خودت سپرده می‌شه', 'Off: customers see no note. «operator» or a complaint hands the chat to you'),
                value: s.salesTell,
                onChanged: (v) {
                  store.updateSettings((x) => x.salesTell = v);
                  unawaited(SalesAgent.syncPack(store, force: true));
                }),
            STile(icon: Icons.receipt_long_rounded, color: _green, title: context.tr('رسیدهای منتظر تأیید', 'Receipts to confirm'), value: num2(SalesAgent.toConfirm(store).length, fa), onTap: () => pushPage(context, const ReceiptReviewScreen())),
          ],
        ],
      ),
      SGroup(
        header: context.tr('پیام خوش‌آمد', 'Welcome message'),
        footer: context.tr('برای مشتری‌ای که اولین بار پیام می‌ده فرستاده می‌شه.', 'Sent to customers who message you for the first time.'),
        children: [
          SSwitch(icon: Icons.waving_hand_rounded, color: _orange, title: context.tr('ارسال پیام خوش‌آمد', 'Send a welcome message'), value: s.welcomeOn, onChanged: (v) => store.updateSettings((x) => x.welcomeOn = v)),
          if (s.welcomeOn) SField(label: context.tr('متن پیام', 'Message'), initial: s.welcomeMsg, lines: 2, onChanged: (v) => store.updateSettings((x) => x.welcomeMsg = v)),
        ],
      ),
    ]);
  }
}

class UsageBar extends StatelessWidget {
  UsageBar({super.key, required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    final v = value.clamp(0.0, 1.0);
    final color = v >= 1 ? C.red : (v >= 0.8 ? C.amberBar : C.accent);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Container(
        height: 8,
        color: C.pulseTrack,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: v),
          duration: Motion.d(600),
          curve: kEase,
          builder: (_, x, __) => Align(alignment: AlignmentDirectional.centerStart, child: FractionallySizedBox(widthFactor: x, child: Container(color: color))),
        ),
      ),
    );
  }
}

Future<void> _pickQuiet(BuildContext context, bool from) async {
  final store = context.store;
  final m = from ? store.settings.quietFrom : store.settings.quietTo;
  final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60));
  if (t == null) return;
  store.updateSettings((x) {
    if (from) {
      x.quietFrom = t.hour * 60 + t.minute;
    } else {
      x.quietTo = t.hour * 60 + t.minute;
    }
  });
}

// ───────────────────────── Business ─────────────────────────

class _HoursPage extends StatelessWidget {
  _HoursPage();

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    final fa = store.isFa;
    Future<void> pick(bool from) async {
      final m = from ? s.fromMin : s.toMin;
      final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60));
      if (t == null) return;
      store.updateSettings((x) {
        if (from) {
          x.fromMin = t.hour * 60 + t.minute;
        } else {
          x.toMin = t.hour * 60 + t.minute;
        }
      });
    }

    return SettingsPage(title: context.tr('ساعت کاری', 'Business hours'), children: [
      SGroup(
        footer: context.tr('خارج از این ساعت‌ها، پیام زیر خودکار فرستاده می‌شه.', 'Outside these hours the message below is sent automatically.'),
        children: [
          SSwitch(icon: Icons.schedule_rounded, color: _green, title: context.tr('پیام خارج از ساعت کاری', 'After-hours message'), value: s.hoursOn, onChanged: (v) => store.updateSettings((x) => x.hoursOn = v)),
          if (s.hoursOn) ...[
            STile(icon: Icons.wb_sunny_rounded, color: _orange, title: context.tr('شروع', 'Opens'), value: hhmm(s.fromMin, fa), onTap: () => pick(true)),
            STile(icon: Icons.nights_stay_rounded, color: _indigo, title: context.tr('پایان', 'Closes'), value: hhmm(s.toMin, fa), onTap: () => pick(false)),
            SField(label: context.tr('متن پیام', 'Message'), initial: s.awayMsg, lines: 2, onChanged: (v) => store.updateSettings((x) => x.awayMsg = v)),
          ],
        ],
      ),
    ]);
  }
}

class _PaymentPage extends StatelessWidget {
  _PaymentPage();

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    return SettingsPage(title: context.tr('پرداخت کارت‌به‌کارت', 'Card payment'), children: [
      SGroup(
        footer: context.tr('این اطلاعات همراه «درخواست پرداخت» برای مشتری فرستاده می‌شه.', 'Sent to customers with every payment request.'),
        children: [
          SField(
            label: context.tr('شماره کارت', 'Card number'),
            initial: s.cardNumber,
            ltr: true,
            keyboard: TextInputType.number,
            formatters: [const NumberInput(max: 16)],
            onChanged: (v) => store.updateSettings((x) => x.cardNumber = v),
          ),
          SField(label: context.tr('به نام', 'Card holder'), initial: s.cardHolder, onChanged: (v) => store.updateSettings((x) => x.cardHolder = v)),
          SField(
            label: context.tr('شماره شبا (بدون IR، اختیاری)', 'IBAN without IR (optional)'),
            initial: s.sheba,
            ltr: true,
            keyboard: TextInputType.number,
            formatters: [const NumberInput(max: 24)],
            onChanged: (v) => store.updateSettings((x) => x.sheba = v),
          ),
        ],
      ),
    ]);
  }
}

class _OrderUpdatesPage extends StatelessWidget {
  _OrderUpdatesPage();

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    return SettingsPage(title: context.tr('اطلاع‌رسانی سفارش', 'Order updates'), children: [
      SGroup(
        footer: context.tr('وقتی وضعیت سفارش رو عوض می‌کنی (پرداخت، ارسال، تحویل)، خودکار به مشتری خبر داده می‌شه.', 'When you change an order (paid, shipped, delivered), the customer is told automatically.'),
        children: [
          SSwitch(icon: Icons.local_shipping_rounded, color: _orange, title: context.tr('خبر دادن وضعیت سفارش', 'Send order status'), value: s.orderNotify, onChanged: (v) => store.updateSettings((x) => x.orderNotify = v)),
        ],
      ),
      SGroup(
        footer: context.tr('بعد از تحویل، یه پیام کوتاه برای امتیاز دادن فرستاده می‌شه.', 'After delivery, a short rating request is sent.'),
        children: [
          SSwitch(icon: Icons.star_rounded, color: _pink, title: context.tr('نظرسنجی بعد از تحویل', 'Post-delivery survey'), value: s.surveyOn, onChanged: (v) => store.updateSettings((x) => x.surveyOn = v)),
        ],
      ),
    ]);
  }
}

// ───────────────────────── Notifications ─────────────────────────

class _NotificationsPage extends StatelessWidget {
  _NotificationsPage();

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    return SettingsPage(title: context.tr('اعلان‌ها و صدا', 'Notifications'), children: [
      SGroup(
        footer: context.tr('«پنهان کردن متن پیام» توی اعلان‌ها فقط اسم فرستنده رو نشون می‌ده، نه متن پیام رو.', '“Hide message preview” shows only who wrote, not what they wrote, in notifications.'),
        children: [
          SSwitch(icon: Icons.volume_up_rounded, color: _red, title: context.tr('صدا', 'Sound'), value: s.notifSound, onChanged: (v) => store.updateSettings((x) => x.notifSound = v)),
          SSwitch(icon: Icons.visibility_off_rounded, color: _gray, title: context.tr('پنهان کردن متن پیام', 'Hide message preview'), value: s.hidePreviews, onChanged: (v) => store.updateSettings((x) => x.hidePreviews = v)),
        ],
      ),
    ]);
  }
}

// ───────────────────────── Privacy & security ─────────────────────────

class _SecurityPage extends StatefulWidget {
  _SecurityPage();

  @override
  State<_SecurityPage> createState() => _SecurityPageState();
}

class _SecurityPageState extends State<_SecurityPage> {
  bool _bioAvailable = false;

  @override
  void initState() {
    super.initState();
    hasBiometrics().then((v) {
      if (mounted) setState(() => _bioAvailable = v);
    });
  }

  Future<bool> _confirmCurrent() async {
    final store = AppScope.read(context);
    if (store.settings.passHash.isEmpty) return true;
    final ok = await Navigator.of(context).push<bool>(CupertinoPageRoute(builder: (_) => const PasscodeCheck()));
    return ok == true;
  }

  Future<void> _setUp() async {
    final ok = await Navigator.of(context).push<bool>(CupertinoPageRoute(builder: (_) => const PasscodeSetup()));
    if (ok == true && mounted) {
      HapticFeedback.mediumImpact();
      toast(context, context.tr('کد قفل فعال شد', 'Passcode turned on'));
    }
  }

  Future<void> _turnOff() async {
    if (!await _confirmCurrent() || !mounted) return;
    AppScope.read(context).updateSettings((x) => x
      ..appLock = false
      ..passHash = ''
      ..passSalt = '');
    toast(context, context.tr('کد قفل خاموش شد', 'Passcode turned off'));
  }

  Future<void> _change() async {
    if (!await _confirmCurrent() || !mounted) return;
    await _setUp();
  }

  String _delayLabel(int m) => switch (m) {
        0 => context.tr('فوراً', 'Immediately'),
        1 => context.tr('بعد از ۱ دقیقه', 'After 1 minute'),
        5 => context.tr('بعد از ۵ دقیقه', 'After 5 minutes'),
        60 => context.tr('بعد از ۱ ساعت', 'After 1 hour'),
        _ => context.tr('بعد از ۵ ساعت', 'After 5 hours'),
      };

  void _pickDelay() {
    final store = AppScope.read(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(height: 10),
          Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3))),
          Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 6),
            child: AutoText(context.tr('قفل خودکار', 'Auto-lock'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
          ),
          for (final m in const [0, 1, 5, 60, 300])
            Tap(
              scale: 0.99,
              onTap: () {
                store.updateSettings((x) => x.autoLockMin = m);
                Navigator.pop(ctx);
              },
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                child: Row(children: [
                  Expanded(child: AutoText(_delayLabel(m), style: TextStyle(fontSize: 16, color: C.ink))),
                  if (store.settings.autoLockMin == m) Icon(Icons.check_rounded, color: C.accent, size: 22),
                ]),
              ),
            ),
          SizedBox(height: 8),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    final on = s.appLock && s.passHash.isNotEmpty;
    return SettingsPage(title: context.tr('حریم خصوصی و امنیت', 'Privacy and security'), children: [
      SizedBox(height: 10),
      Center(
        child: Container(
          width: 78,
          height: 78,
          decoration: BoxDecoration(color: C.accent.withAlpha(26), shape: BoxShape.circle),
          child: Icon(on ? Icons.lock_rounded : Icons.lock_open_rounded, color: C.accent, size: 36),
        ),
      ),
      SGroup(
        footer: on
            ? context.tr('وقتی کد قفل روشنه، با «قفل کن» تو منوی ⋯ بالای گفتگوها، اینزو همون لحظه قفل می‌شه.',
                'With a passcode on, choose “Lock now” in the ⋯ menu above your chats to lock Inzo right away.')
            : context.tr('یه کد ۴ رقمی بذار تا کسی بدون اجازه‌ی تو گفتگوها و سفارش‌ها رو نبینه؛ حتی اگه گوشی دستش باشه.',
                'Set a 4-digit passcode so nobody can open your chats and orders, even with your phone in their hands.'),
        children: on
            ? [
                STile(icon: Icons.lock_rounded, color: _green, title: context.tr('خاموش کردن کد قفل', 'Turn passcode off'), onTap: _turnOff),
                STile(icon: Icons.password_rounded, color: _blue, title: context.tr('تغییر کد', 'Change passcode'), onTap: _change),
                STile(icon: Icons.timer_outlined, color: _orange, title: context.tr('قفل خودکار', 'Auto-lock'), value: _delayLabel(s.autoLockMin), onTap: _pickDelay),
                if (_bioAvailable)
                  SSwitch(
                    icon: Icons.fingerprint_rounded,
                    color: _purple,
                    title: Platform.isIOS ? context.tr('باز کردن با Face ID', 'Unlock with Face ID') : Platform.isWindows ? context.tr('باز کردن با Windows Hello', 'Unlock with Windows Hello') : context.tr('باز کردن با اثر انگشت', 'Unlock with fingerprint'),
                    value: s.lockBiometric,
                    onChanged: (v) => store.updateSettings((x) => x.lockBiometric = v),
                  ),
              ]
            : [
                STile(icon: Icons.lock_rounded, color: _green, title: context.tr('روشن کردن کد قفل', 'Turn passcode on'), onTap: _setUp),
                if (s.appLock)
                  SSwitch(
                    icon: Icons.face_rounded,
                    color: _gray,
                    title: context.tr('قفل با قفل گوشی', 'Lock with phone lock'),
                    value: true,
                    onChanged: (v) => store.updateSettings((x) => x.appLock = v),
                  ),
              ],
      ),
      SGroup(children: [
        STile(
          icon: Icons.shield_rounded,
          color: _blue,
          title: context.tr('مرکز حریم خصوصی', 'Privacy centre'),
          subtitle: context.tr('چی از گوشی بیرون می‌ره، خاموش کردن هوش مصنوعی، پاک کردن از سرور', 'What leaves your phone, turning AI off, deleting from the server'),
          onTap: () => pushPage(context, const PrivacyCenter()),
        ),
        STile(
          icon: Icons.devices_rounded,
          color: _orange,
          title: context.tr('دستگاه‌های واردشده', 'Signed-in devices'),
          onTap: () => store.account == null ? ensureSignedIn(context) : pushPage(context, const DevicesPage()),
        ),
      ]),
    ]);
  }
}

// ───────────────────────── Data & storage ─────────────────────────

class _DataPage extends StatefulWidget {
  _DataPage();

  @override
  State<_DataPage> createState() => _DataPageState();
}

class _DataPageState extends State<_DataPage> {
  Map<String, int>? _tg; // bytes per type from Telegram
  List<(int, int)> _chats = const []; // (chat id, bytes), biggest first
  bool _allChats = false;
  bool _loading = true;
  final _pick = <String>{};

  static const _kinds = [
    ('photo', Icons.photo_rounded, Color(0xFF0A84FF), 'عکس‌ها', 'Photos'),
    ('video', Icons.videocam_rounded, Color(0xFFFF3B30), 'ویدیوها', 'Videos'),
    ('voice', Icons.mic_rounded, Color(0xFFFF9500), 'پیام‌های صوتی', 'Voice messages'),
    ('videoNote', Icons.radio_button_checked_rounded, Color(0xFF7D5CFF), 'ویدیو مسیج‌ها', 'Video messages'),
    ('document', Icons.insert_drive_file_rounded, Color(0xFF1FB6C1), 'فایل‌ها', 'Files'),
    ('sticker', Icons.emoji_emotions_rounded, Color(0xFFFF2D73), 'استیکرها', 'Stickers'),
    ('other', Icons.more_horiz_rounded, Color(0xFF8E8E93), 'سایر', 'Other'),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final svc = TelegramService.I;
    Map<String, int>? r;
    var chats = <(int, int)>[];
    if (svc.ready) {
      try {
        r = await svc.storageByType();
        chats = await svc.storageByChat();
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _tg = r;
        _chats = chats;
        _loading = false;
        _pick
          ..clear()
          ..addAll((r ?? {}).entries.where((e) => e.value > 0).map((e) => e.key));
      });
    }
  }

  void _forgetCleared() {
    for (final c in context.store.conversations) {
      for (final m in c.messages) {
        if (m.fileId != null && m.localPath != null && !File(m.localPath!).existsSync()) m.localPath = null;
      }
    }
  }

  /// One chat's files (Telegram-style storage page).
  Future<void> _clearChat(int chatId, String name, int bytes) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(context.tr('پاک کردن فایل‌های «$name»؟', 'Clear files of “$name”?')),
        content: AutoText(context.tr('${fileSize(bytes)} از این گوشی پاک می‌شه؛ فایل‌ها تو تلگرام می‌مونن.', '${fileSize(bytes)} will be freed on this phone. The files stay in Telegram.')),
        actions: [
          CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
          CupertinoDialogAction(isDestructiveAction: true, child: AutoText(context.tr('پاک کن', 'Clear')), onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _loading = true);
    try {
      await TelegramService.I.clearChatCache(chatId);
    } catch (_) {}
    if (!mounted) return;
    _forgetCleared();
    HapticFeedback.lightImpact();
    toast(context, context.tr('پاک شد', 'Cleared'));
    _load();
  }

  Future<void> _clearAll() async {
    setState(() {
      _pick
        ..clear()
        ..addAll(_kinds.map((k) => k.$1));
    });
    await _clear();
  }

  Future<void> _clear() async {
    if (_pick.isEmpty) return;
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(context.tr('پاک کردن کش؟', 'Clear cache?')),
        content: AutoText(context.tr('فایل‌ها فقط از این گوشی پاک می‌شن و تو تلگرام می‌مونن؛ هر وقت بازشون کنی دوباره دانلود می‌شن.',
            'Files are removed from this phone only. They stay in Telegram and download again when opened.')),
        actions: [
          CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
          CupertinoDialogAction(isDestructiveAction: true, child: AutoText(context.tr('پاک کن', 'Clear')), onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _loading = true);
    await TelegramService.I.clearCache(_pick);
    if (!mounted) return;
    // Forget local paths of cleared media so they download again when opened.
    _forgetCleared();
    toast(context, context.tr('کش پاک شد', 'Cache cleared'));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    final fa = store.isFa;
    final data = store.dataSize;
    final library = Media.sizeOf(store.mediaLibrary);
    final tgTotal = (_tg ?? {}).values.fold(0, (a, b) => a + b);
    final total = data + library + tgTotal;
    final parts = [
      for (final k in _kinds) (k, (_tg ?? {})[k.$1] ?? 0),
    ].where((e) => e.$2 > 0).toList();

    return SettingsPage(title: context.tr('داده و فضا', 'Data and storage'), children: [
      SGroup(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AutoText(context.tr('فضای استفاده‌شده', 'Storage used'), style: TextStyle(fontSize: 14, color: C.sub)),
            const SizedBox(height: 4),
            _loading
                ? const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: CupertinoActivityIndicator())
                : AutoText(fileSize(total), textDirection: TextDirection.ltr, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: C.ink)),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 10,
                child: Row(children: [
                  for (final p in parts) Expanded(flex: (p.$2 * 1000 ~/ (total == 0 ? 1 : total)).clamp(1, 1000).toInt(), child: Container(color: p.$1.$3)),
                  Expanded(flex: ((data + library) * 1000 ~/ (total == 0 ? 1 : total)).clamp(1, 1000).toInt(), child: Container(color: C.accent)),
                ]),
              ),
            ),
          ]),
        ),
      ]),
      if (TelegramService.I.ready)
        SGroup(
          header: context.tr('کش تلگرام', 'Telegram cache'),
          footer: context.tr('انتخاب کن کدوم‌ها پاک بشن.', 'Choose what to clear.'),
          children: [
            for (final p in parts)
              STile(
                icon: p.$1.$2,
                color: p.$1.$3,
                title: fa ? p.$1.$4 : p.$1.$5,
                value: fileSize(p.$2),
                onTap: () => setState(() => _pick.contains(p.$1.$1) ? _pick.remove(p.$1.$1) : _pick.add(p.$1.$1)),
                trailing: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 10),
                  child: Icon(_pick.contains(p.$1.$1) ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: _pick.contains(p.$1.$1) ? C.accent : C.sub3),
                ),
              ),
            if (parts.isEmpty && !_loading) STile(icon: Icons.check_rounded, color: const Color(0xFF30C15A), title: context.tr('کش خالیه', 'Cache is empty')),
            if (parts.isNotEmpty)
              STile(
                icon: Icons.delete_sweep_rounded,
                color: const Color(0xFFFF3B30),
                title: context.tr('پاک کردن انتخاب‌شده‌ها', 'Clear selected'),
                value: fileSize(parts.where((p) => _pick.contains(p.$1.$1)).fold(0, (a, b) => a + b.$2)),
                destructive: true,
                onTap: _clear,
              ),
          ],
        ),
      if (TelegramService.I.ready && tgTotal > 0)
        SGroup(children: [
          STile(
            icon: Icons.cleaning_services_rounded,
            color: const Color(0xFFFF3B30),
            title: context.tr('پاک کردن کل کش', 'Clear entire cache'),
            value: fileSize(tgTotal),
            destructive: true,
            onTap: _clearAll,
          ),
        ]),
      if (TelegramService.I.ready && _chats.isNotEmpty)
        SGroup(
          header: context.tr('بر اساس گفتگو', 'By chat'),
          footer: context.tr('روی هر گفتگو بزن تا فایل‌هاش از این گوشی پاک بشه.', 'Tap a chat to clear its files from this phone.'),
          children: [
            for (final e in (_allChats ? _chats : _chats.take(6)))
              Builder(builder: (context) {
                final conv = store.conversation('tg:${e.$1}');
                final name = conv != null ? store.customer(conv.customerId).show(fa) : TelegramService.I.chatTitle(e.$1);
                return STile(
                  icon: Icons.chat_bubble_rounded,
                  color: avatarGradient(conv?.customerId ?? 'tg:${e.$1}').last,
                  leading: conv == null ? null : Avatar(customer: store.customer(conv.customerId), size: 30),
                  title: name,
                  value: fileSize(e.$2),
                  onTap: () => _clearChat(e.$1, name, e.$2),
                );
              }),
            if (!_allChats && _chats.length > 6)
              STile(
                icon: Icons.expand_more_rounded,
                color: const Color(0xFF8E8E93),
                title: context.tr('نمایش همه (${num2(_chats.length, true)})', 'Show all (${_chats.length})'),
                onTap: () => setState(() => _allChats = true),
              ),
          ],
        ),
      SGroup(header: context.tr('Inzo', 'Inzo'), children: [
        STile(icon: Icons.chat_rounded, color: C.accent, title: context.tr('گفتگوها و اطلاعات', 'Chats and data'), value: fileSize(data)),
        STile(icon: Icons.collections_rounded, color: const Color(0xFFFF2D73), title: context.tr('کتابخانه‌ی رسانه', 'Media library'), value: fileSize(library)),
      ]),
      SGroup(
        header: context.tr('پاک‌سازی خودکار', 'Automatic clean-up'),
        footer: context.tr('هر بار که اپ باز می‌شه اعمال می‌شه.', 'Applied every time the app starts.'),
        children: [
          for (final d in [(3, '۳ روز', '3 days'), (7, 'یک هفته', '1 week'), (30, 'یک ماه', '1 month'), (0, 'همیشه', 'Forever')])
            STile(
              icon: Icons.timer_outlined,
              color: const Color(0xFF8E8E93),
              title: context.tr('نگه داشتن رسانه: ${d.$2}', 'Keep media: ${d.$3}'),
              onTap: () {
                store.updateSettings((x) => x.keepMediaDays = d.$1);
                if (TelegramService.I.ready) TelegramService.I.autoClean(keepDays: d.$1, maxGb: s.maxCacheGb).then((_) => mounted ? _load() : null);
              },
              trailing: s.keepMediaDays == d.$1 ? Icon(Icons.check_rounded, color: C.accent) : const SizedBox(width: 24),
            ),
        ],
      ),
      SGroup(header: context.tr('حداکثر حجم کش', 'Maximum cache size'), children: [
        for (final g in [(2, '۲ گیگ', '2 GB'), (5, '۵ گیگ', '5 GB'), (10, '۱۰ گیگ', '10 GB'), (0, 'بدون محدودیت', 'No limit')])
          STile(
            icon: Icons.sd_storage_rounded,
            color: const Color(0xFF30C15A),
            title: fa ? g.$2 : g.$3,
            onTap: () {
              store.updateSettings((x) => x.maxCacheGb = g.$1);
              if (TelegramService.I.ready) TelegramService.I.autoClean(keepDays: s.keepMediaDays, maxGb: g.$1).then((_) => mounted ? _load() : null);
            },
            trailing: s.maxCacheGb == g.$1 ? Icon(Icons.check_rounded, color: C.accent) : const SizedBox(width: 24),
          ),
      ]),
      SGroup(
        header: context.tr('دانلود خودکار', 'Auto-download'),
        children: [
          SSwitch(icon: Icons.photo_rounded, color: const Color(0xFF0A84FF), title: context.tr('عکس‌ها و استیکرها', 'Photos and stickers'), value: s.autoPhotos, onChanged: (v) => store.updateSettings((x) => x.autoPhotos = v)),
          SSwitch(icon: Icons.mic_rounded, color: const Color(0xFFFF9500), title: context.tr('پیام‌های صوتی', 'Voice messages'), value: s.autoVoice, onChanged: (v) => store.updateSettings((x) => x.autoVoice = v)),
          SSwitch(icon: Icons.videocam_rounded, color: const Color(0xFFFF3B30), title: context.tr('ویدیوها', 'Videos'), value: s.autoVideo, onChanged: (v) => store.updateSettings((x) => x.autoVideo = v)),
          SSwitch(icon: Icons.insert_drive_file_rounded, color: const Color(0xFF1FB6C1), title: context.tr('فایل‌ها', 'Files'), value: s.autoFiles, onChanged: (v) => store.updateSettings((x) => x.autoFiles = v)),
          SSwitch(icon: Icons.music_note_rounded, color: const Color(0xFFFF2D73), title: context.tr('موزیک', 'Music'), value: s.autoMusic, onChanged: (v) => store.updateSettings((x) => x.autoMusic = v)),
          SSwitch(icon: Icons.wifi_rounded, color: const Color(0xFF0A84FF), title: context.tr('فقط با وای‌فای', 'Wi-Fi only'), value: !s.autoOnMobile, onChanged: (v) => store.updateSettings((x) => x.autoOnMobile = !v)),
        ],
      ),
      if (s.autoVideo || s.autoFiles || s.autoMusic)
        SGroup(
          header: context.tr('حداکثر حجم دانلود خودکار', 'Auto-download up to'),
          footer: context.tr('ویدیو، فایل و موزیکِ بزرگ‌تر فقط با زدن دانلود می‌شه.', 'Bigger videos, files and music download only when you tap them.'),
          children: [
            for (final m in [(5, '۵ مگ', '5 MB'), (15, '۱۵ مگ', '15 MB'), (50, '۵۰ مگ', '50 MB'), (100, '۱۰۰ مگ', '100 MB')])
              STile(
                icon: Icons.download_rounded,
                color: const Color(0xFF30C15A),
                title: fa ? m.$2 : m.$3,
                onTap: () => store.updateSettings((x) => x.autoMaxMb = m.$1),
                trailing: s.autoMaxMb == m.$1 ? Icon(Icons.check_rounded, color: C.accent) : const SizedBox(width: 24),
              ),
          ],
        ),
    ]);
  }
}

// ───────────────────────── Appearance ─────────────────────────

class _AppearancePage extends StatelessWidget {
  _AppearancePage();

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    Widget option(String id, String label, Color bg, Color fg) {
      final on = s.themeMode == id;
      return Expanded(
        child: Tap(
          onTap: () {
            HapticFeedback.selectionClick();
            store.updateSettings((x) => x.themeMode = id);
          },
          child: Column(children: [
            AnimatedContainer(
              duration: Duration(milliseconds: 200),
              height: 92,
              margin: EdgeInsets.symmetric(horizontal: 5),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: on ? C.accent : C.line2, width: on ? 2.5 : 1),
              ),
              padding: EdgeInsets.all(10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.end, children: [
                Container(height: 10, width: 46, decoration: BoxDecoration(color: fg.withAlpha(60), borderRadius: BorderRadius.circular(6))),
                SizedBox(height: 5),
                Container(height: 10, width: 30, decoration: BoxDecoration(color: Color(0xFF8A7BFF), borderRadius: BorderRadius.circular(6))),
              ]),
            ),
            SizedBox(height: 8),
            AutoText(label, style: TextStyle(fontSize: 14, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: on ? C.accent : C.text2)),
          ]),
        ),
      );
    }

    return SettingsPage(title: context.tr('ظاهر', 'Appearance'), children: [
      SGroup(children: [
        Padding(
          padding: EdgeInsets.fromLTRB(10, 16, 10, 14),
          child: Row(children: [
            option('light', context.tr('روشن', 'Light'), Colors.white, Color(0xFF17171C)),
            option('dark', context.tr('تیره', 'Dark'), Color(0xFF0E0E11), Colors.white),
            option('system', context.tr('خودکار', 'Automatic'), Color(0xFF8E8E93), Colors.white),
          ]),
        ),
      ]),
      // D4 (20-12): chat wallpaper — your bubbles take its tint
      SGroup(header: context.tr('پس‌زمینه‌ی چت', 'Chat wallpaper'), children: [
        SizedBox(
          height: 168,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
            children: [
              for (final w in ChatWall.all)
                Tap(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    store.updateSettings((x) => x.chatWall = w.id);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Column(children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: 78,
                        height: 112,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: s.chatWall == w.id ? C.accent : C.line2, width: s.chatWall == w.id ? 2.5 : 1),
                        ),
                        child: Stack(children: [
                          Positioned.fill(child: ChatWallpaper(wall: w)),
                          Positioned(left: 7, top: 26, child: Container(width: 40, height: 14, decoration: bubbleDeco(mine: false, tail: true, color: C.card))),
                          Positioned(right: 7, top: 50, child: Container(width: 44, height: 14, decoration: bubbleDeco(mine: true, tail: true, color: C.dark ? w.mineDark : w.mineLight))),
                        ]),
                      ),
                      const SizedBox(height: 6),
                      AutoText(store.isFa ? w.fa : w.en, style: TextStyle(fontSize: 13, fontWeight: s.chatWall == w.id ? FontWeight.w700 : FontWeight.w500, color: s.chatWall == w.id ? C.accent : C.text2)),
                    ]),
                  ),
                ),
            ],
          ),
        ),
      ]),
      SGroup(header: context.tr('اندازه‌ی متن', 'Text size'), children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Container(
            padding: EdgeInsets.all(12),
            decoration: squircle(color: C.field, radius: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: EdgeInsets.fromLTRB(12, 8, 12, 8),
                  decoration: squircle(color: C.card, radius: 16),
                  child: AutoText(context.tr('سلام، این کتونی موجوده؟', 'Hi, is this sneaker in stock?'), style: TextStyle(fontSize: 16, color: C.ink)),
                ),
              ),
              SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: Container(
                  padding: EdgeInsets.fromLTRB(12, 8, 12, 8),
                  decoration: squircle(color: C.accent, radius: 16),
                  child: AutoText(context.tr('بله موجوده 🌸', 'Yes, it is 🌸'), style: TextStyle(fontSize: 16, color: Colors.white)),
                ),
              ),
            ]),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: Row(children: [
            AutoText('A', style: TextStyle(fontSize: 13, color: C.sub)),
            Expanded(
              child: Slider(
                value: s.textScale.clamp(0.8, 1.4),
                min: 0.8,
                max: 1.4,
                divisions: 6,
                activeColor: C.accent,
                onChanged: (v) {
                  HapticFeedback.selectionClick();
                  store.updateSettings((x) => x.textScale = v);
                },
              ),
            ),
            AutoText('A', style: TextStyle(fontSize: 21, color: C.sub)),
          ]),
        ),
      ]),
      SGroup(
        footer: context.tr('انیمیشن‌های تزئینی کوتاه‌تر می‌شن تا باتری کمتری مصرف بشه.', 'Decorative animations are shortened to save battery.'),
        children: [
          SSwitch(icon: Icons.battery_saver_rounded, color: _orange, title: context.tr('صرفه‌جویی باتری', 'Power saving'), value: s.powerSaving, onChanged: (v) => store.updateSettings((x) => x.powerSaving = v)),
        ],
      ),
    ]);
  }
}

// ───────────────────────── Proxy ─────────────────────────

// ───────────────────────── About ─────────────────────────

class _AboutPage extends StatelessWidget {
  _AboutPage();

  @override
  Widget build(BuildContext context) {
    return SettingsPage(title: context.tr('راهنما و پشتیبانی', 'Help and support'), children: [
      SizedBox(height: 24),
      Center(child: InzoMark(size: 64)),
      SizedBox(height: 8),
      Center(child: AutoText('inzo', style: TextStyle(fontFamily: 'Poppins', fontSize: 26, fontWeight: FontWeight.w500, color: C.accent))),
      SizedBox(height: 4),
      Center(child: AutoText(context.tr('همه‌ی گفتگوها، یکجا.', 'All your conversations. One zone.'), style: TextStyle(fontSize: 14, color: C.sub))),
      SGroup(header: context.tr('پشتیبانی', 'Support'), children: [
        STile(icon: Icons.forum_rounded, color: _green, title: context.tr('گفتگو با پشتیبانی', 'Chat with support'), onTap: () => openSupport(context)),
        STile(icon: Icons.support_agent_rounded, color: _teal, title: context.tr('مرکز راهنما', 'Help centre'), onTap: () => openLink(context, Links.legal('support', context.isFa))),
        STile(icon: Icons.mail_rounded, color: _blue, title: context.tr('ایمیل پشتیبانی', 'Email support'), value: Links.supportEmail, onTap: () => openLink(context, 'mailto:${Links.supportEmail}')),
      ]),
      SGroup(header: context.tr('قوانین', 'Legal'), children: [
        STile(icon: Icons.privacy_tip_rounded, color: _gray, title: context.tr('حریم خصوصی', 'Privacy Policy'), onTap: () => openLink(context, Links.legal('privacy', context.isFa))),
        STile(icon: Icons.description_rounded, color: _gray, title: context.tr('قوانین استفاده', 'Terms of Use'), onTap: () => openLink(context, Links.legal('terms', context.isFa))),
        STile(icon: Icons.public_rounded, color: _purple, title: context.tr('سایت Inzo', 'Inzo website'), value: 'inzo.chat', onTap: () => openLink(context, Links.site)),
      ]),
      SGroup(children: [
        STile(icon: Icons.info_rounded, color: _blue, title: context.tr('نسخه', 'Version'), value: context.isFa ? faDigits(AppInfo.version) : AppInfo.version),
      ]),
    ]);
  }
}

// ───────────────────────── Quick replies ─────────────────────────

class QuickRepliesScreen extends StatelessWidget {
  QuickRepliesScreen({super.key});

  Future<void> _add(BuildContext context) async {
    final store = context.store;
    final sc = TextEditingController();
    final tx = TextEditingController();
    final media = <String>[];
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText(context.tr('پاسخ آماده‌ی جدید', 'New quick reply'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
            SizedBox(height: 12),
            _field(sc, context.tr('کلید میانبر، مثلاً «تخفیف»', 'Shortcut, e.g. "discount"'), autofocus: true),
            SizedBox(height: 10),
            _field(tx, context.tr('متن پاسخ', 'Reply text'), lines: 3),
            SizedBox(height: 10),
            AutoText(context.tr('عکس‌ها (اختیاری، مثلاً کاتالوگ)', 'Photos (optional, e.g. a catalogue)'), style: TextStyle(fontSize: 13, color: C.sub)),
            SizedBox(height: 6),
            SizedBox(
              height: 64,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final p in media)
                  Padding(
                    padding: EdgeInsetsDirectional.only(end: 6),
                    child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.file(File(p), width: 64, height: 64, fit: BoxFit.cover)),
                  ),
                Tap(
                  onTap: () async {
                    final p = await Media.pick();
                    if (p != null) setSheet(() => media.add(p));
                  },
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: squircle(color: C.field, radius: 10),
                    child: Icon(Icons.add_photo_alternate_rounded, color: C.accent),
                  ),
                ),
              ]),
            ),
            SizedBox(height: 12),
            PrimaryButton(label: context.tr('ذخیره', 'Save'), onTap: () => Navigator.of(ctx).pop(true)),
          ]),
        ),
      ),
    );
    if (ok == true && sc.text.trim().isNotEmpty && (tx.text.trim().isNotEmpty || media.isNotEmpty)) {
      store.addQuickReply(sc.text, tx.text, media: media);
    }
  }

  static Widget _field(TextEditingController c, String hint, {int lines = 1, bool autofocus = false}) => Container(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: squircle(color: C.field, radius: 14),
        child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
          controller: c,
          autofocus: autofocus,
          minLines: lines,
          maxLines: lines + 2,
          style: TextStyle(color: C.ink),
          decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf(hint), hintStyle: TextStyle(color: C.sub)),
        )),
      );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        child: Column(children: [
          BackHeader(
            title: context.tr('پاسخ‌های آماده', 'Quick replies'),
            trailing: Tap(
              onTap: () => _add(context),
              label: context.tr('افزودن', 'Add'),
              child: SizedBox(width: 44, height: 44, child: Icon(Icons.add_rounded, size: 26, color: C.accent)),
            ),
          ),
          Expanded(
            child: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              AutoText(context.tr('تو هر چتی / بزن و از این لیست انتخاب کن. برای حذف، ردیف رو به کنار بکش.', 'Type / in any chat and pick from this list. Swipe a row to delete it.'),
                  style: TextStyle(fontSize: 13, color: C.sub)),
              SizedBox(height: 12),
              if (store.quickReplies.isEmpty)
                EmptyState(icon: Icons.bolt_rounded, title: context.tr('خالیه', 'Empty'), body: context.tr('با + اولین پاسخ آماده رو بساز.', 'Tap + to create your first quick reply.')),
              if (store.quickReplies.isNotEmpty)
                Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: squircle(color: C.card, radius: 16),
                  child: Column(children: [
                    for (final q in store.quickReplies)
                      Dismissible(
                        key: ValueKey(q.id),
                        background: Container(color: C.redBg, alignment: AlignmentDirectional.centerEnd, padding: EdgeInsets.symmetric(horizontal: 20), child: Icon(Icons.delete_outline_rounded, color: C.red)),
                        onDismissed: (_) => store.removeQuickReply(q),
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            AutoText('/${q.shortcut}', style: TextStyle(fontWeight: FontWeight.w700, color: C.accent)),
                            SizedBox(width: 10),
                            Expanded(child: AutoText(q.text, style: TextStyle(fontSize: 14, color: C.text2, height: 1.55))),
                          ]),
                        ),
                      ),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}


// ───────────────────────── Print template ─────────────────────────

class _PrintPage extends StatelessWidget {
  _PrintPage();

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    final fa = store.isFa;
    final sampleCustomer = Customer(id: 'sample', name: 'کوثر احمدی', nameEn: 'Kowsar Ahmadi', tint: 0xFFFCE7EF, ink: 0xFF8E1F4A, createdAt: DateTime.now(),
        phone: '09121234567', address: 'تهران، خیابان ولیعصر، کوچه‌ی بهار، پلاک ۱۲', postal: '1234567890');
    final sampleOrder = Order(id: 'sample', number: 1060, customerId: 'sample', createdAt: DateTime.now(), tracking: '1234567890', items: [
      OrderItem(productId: '', name: 'کتونی رانینگ مشکی', nameEn: 'Black running sneaker', price: 2950000, qty: 1),
      OrderItem(productId: '', name: 'شال نخی', nameEn: 'Cotton scarf', price: 390000, qty: 2),
    ]);
    // your latest real order when there is one; the sample only for a brand-new shop
    final real = store.orders.where((o) => o.items.isNotEmpty).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final previewOrder = real.isEmpty ? sampleOrder : real.first;
    final previewCustomer = real.isEmpty ? sampleCustomer : store.customer(real.first.customerId);
    final paper = paperOf(s.paper);
    const mm = 72 / 25.4;

    return SettingsPage(title: context.tr('چاپ فاکتور و برچسب', 'Printing'), children: [
      SGroup(header: real.isEmpty ? context.tr('پیش‌نمایش (سفارش نمونه)', 'Preview (sample order)') : context.tr('پیش‌نمایش (آخرین سفارشت)', 'Preview (your latest order)'), children: [
        Padding(
          padding: EdgeInsets.all(16),
          child: Center(
            child: Container(
              height: 300,
              decoration: BoxDecoration(boxShadow: [BoxShadow(color: Color(0x22000000), blurRadius: 18, offset: Offset(0, 6))]),
              child: FittedBox(
                child: InvoiceDoc(order: previewOrder, customer: previewCustomer, s: s, width: paper.$4 * mm, height: paper.$5 * mm),
              ),
            ),
          ),
        ),
      ]),
      SGroup(
        header: context.tr('متن‌ها', 'Texts'),
        footer: context.tr('{نام} با اسم مشتری، {سفارش} با شماره‌ی سفارش و {پیج} با آیدی پیج اینستاگرامت عوض می‌شه. ایموجی هم درست چاپ می‌شه.', '{name} becomes the customer name, {order} the order number and {page} your Instagram page. Emoji print correctly.'),
        children: [
          STile(
            icon: Icons.storefront_rounded,
            color: _purple,
            title: context.tr('اسم و لوگوی فروشگاه', 'Shop name and logo'),
            value: s.storeName,
            onTap: () => pushPage(context, const SetupShopScreen()),
          ),
          SField(label: context.tr('عنوان دیگه روی فاکتور (خالی = اسم فروشگاه)', 'Another title on invoices (empty = shop name)'), initial: s.printHeader == 'فروشگاه من' ? '' : s.printHeader, onChanged: (v) => store.updateSettings((x) => x.printHeader = v.trim())),
          SField(label: context.tr('پیام تشکر', 'Thank-you line'), initial: s.printThanks, onChanged: (v) => store.updateSettings((x) => x.printThanks = v)),
          SField(label: context.tr('متن پایین', 'Footer'), initial: s.printFooter, lines: 2, onChanged: (v) => store.updateSettings((x) => x.printFooter = v)),
        ],
      ),
      SGroup(header: context.tr('اندازه‌ی کاغذ', 'Paper size'), children: [
        for (final pp in kPapers)
          STile(
            icon: pp.$1.startsWith('roll') ? Icons.receipt_rounded : (pp.$1 == 'label' ? Icons.local_post_office_rounded : Icons.description_rounded),
            color: _blue,
            title: fa ? pp.$2 : pp.$3,
            onTap: () => store.updateSettings((x) => x.paper = pp.$1),
            trailing: s.paper == pp.$1 ? Icon(Icons.check_rounded, color: C.accent) : SizedBox(width: 24),
          ),
      ]),
      SGroup(header: context.tr('نمایش', 'Show'), children: [
        SSwitch(icon: Icons.phone_rounded, color: _green, title: context.tr('شماره‌ی موبایل', 'Phone number'), value: s.printPhone, onChanged: (v) => store.updateSettings((x) => x.printPhone = v)),
        SSwitch(icon: Icons.home_rounded, color: _orange, title: context.tr('آدرس', 'Address'), value: s.printAddress, onChanged: (v) => store.updateSettings((x) => x.printAddress = v)),
        SSwitch(icon: Icons.qr_code_rounded, color: _gray, title: context.tr('QR کد رهگیری', 'Tracking QR code'), value: s.printQr, onChanged: (v) => store.updateSettings((x) => x.printQr = v)),
      ]),
      SGroup(
        header: context.tr('پرینتر پیش‌فرض', 'Default printer'),
        footer: context.tr('پرینترهای AirPrint و وای‌فای خودکار پیدا می‌شن. بعد از انتخاب، هر بار بدون سوال روی همین پرینتر چاپ می‌شه. پرینترهای حرارتی بلوتوثی در نسخه‌ی بعد اضافه می‌شن.',
            'AirPrint and Wi-Fi printers are found automatically. Once chosen, Inzo prints straight to it. Bluetooth thermal printers come in a later version.'),
        children: [
          STile(icon: Icons.print_rounded, color: _gray, title: s.printerName.isEmpty ? context.tr('جستجو و انتخاب پرینتر', 'Find a printer') : s.printerName, onTap: () => choosePrinter(context)),
          if (s.printerName.isNotEmpty)
            STile(icon: Icons.link_off_rounded, color: _red, title: context.tr('حذف پرینتر پیش‌فرض', 'Forget printer'), destructive: true, onTap: () => store.updateSettings((x) {
                  x.printerUrl = '';
                  x.printerName = '';
                })),
        ],
      ),
    ]);
  }
}


// ───────────────────────── Shipping ─────────────────────────

/// Personal or business: the first setup step, and in Settings.
void pickAccountMode(BuildContext context) {
  final store = context.store;
  Widget option(bool personal, IconData icon, String title, String sub) {
    final on = store.settings.personal == personal;
    return Tap(
      scale: 0.98,
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.of(context).pop();
        if (store.isDemo) {
          toast(context, context.tr('توی نمونه فقط نمایشه؛ برای استفاده‌ی واقعی وارد شو', 'This is only a preview — sign in to use it for real'));
          return;
        }
        // the very first choice: just set it
        if (!store.settings.modeChosen) {
          store.updateSettings((x) => x
            ..personal = personal
            ..modeChosen = true);
          store.sendMode();
          return;
        }
        if (store.settings.personal == personal) return;
        // a real switch: what goes / what it needs first (0.50)
        pushPage(context, personal ? const ModeToPersonalScreen() : const BusinessSwitchScreen());
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: on ? C.accentSoft : C.field,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: on ? C.accent : Colors.transparent, width: 1.5),
        ),
        child: Row(children: [
          Icon(icon, color: on ? C.accent : C.sub, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
              const SizedBox(height: 2),
              AutoText(sub, style: TextStyle(fontSize: 13, color: C.sub, height: 1.5)),
            ]),
          ),
          if (on) Icon(Icons.check_circle_rounded, color: C.accent),
        ]),
      ),
    );
  }

  showModalBottomSheet<void>(
    context: context,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoText(context.tr('اینزو رو برای چی استفاده می‌کنی؟', 'What do you use Inzo for?'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: C.ink)),
          const SizedBox(height: 14),
          option(false, Icons.storefront_rounded, context.tr('کسب‌وکار', 'Business'),
              context.tr('همه‌ی ابزارها: سایت فروشگاه، سفارش‌ها، فروش، پاسخ خودکار و دستیار.', 'Every tool: online store, orders, sales, auto-reply and assistant.')),
          option(true, Icons.person_rounded, context.tr('شخصی', 'Personal'),
              context.tr('صندوق یکپارچه‌ی پیام‌ها و دستیار، سبک و ساده. ابزارهای فروش پنهان می‌شن.', 'A light unified inbox with the assistant. Selling tools are hidden.')),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            child: AutoText(
                context.tr('حالت شخصی بعد از دوره‌ی آزمایشی رایگان می‌مونه: ماهی ۵۰۰ پاسخ آماده و ۲۰۰ هزار توکن هوش مصنوعی (حدود ۸۰ پیام) برای دستیار؛ وصل کردن برنامه‌ها هم رایگانه.',
                    'Personal stays free after the trial: 500 ready replies and 200K AI tokens (about 80 messages) for the assistant every month; connecting apps is free too.'),
                style: TextStyle(fontSize: 13, color: C.sub, height: 1.6)),
          ),
        ]),
      ),
    ),
  );
}

Future<void> _pickInt(BuildContext context, List<int> opts, int now, String Function(int) label, void Function(int) pick) async {
  final v = await showCupertinoModalPopup<int>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      actions: [
        for (final o in opts)
          CupertinoActionSheetAction(isDefaultAction: o == now, onPressed: () => Navigator.of(ctx).pop(o), child: AutoText(label(o))),
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(ctx).pop(), child: AutoText(context.tr('انصراف', 'Cancel'))),
    ),
  );
  if (v != null) pick(v);
}

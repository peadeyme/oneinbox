import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../channels/telegram.dart';
import '../data.dart';
import '../screens/account_screen.dart' show ensureSignedIn;
import '../server.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';
import 'publish.dart';
import 'site.dart';
import 'site_plan.dart';
import 'storefront.dart';

const _blue = Color(0xFF0A84FF);
const _green = Color(0xFF30C15A);
const _orange = Color(0xFFFF9500);
const _red = Color(0xFFFF3B30);
const _purple = Color(0xFF7D5CFF);
const _teal = Color(0xFF1FB6C1);
const _pink = Color(0xFFFF2D73);
const _gray = Color(0xFF8E8E93);

/// "۱٬۲۵۰٬۰۰۰" or "1,250,000" → 1250000.
int parseMoney(String s) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = fa.indexOf(ch);
    if (i >= 0) {
      b.write(i);
    } else if (RegExp(r'\d').hasMatch(ch)) {
      b.write(ch);
    }
  }
  return int.tryParse(b.toString()) ?? 0;
}

String _id() => 'p${DateTime.now().microsecondsSinceEpoch}';

/// Copies a picked or downloaded picture into Inzo's own folder so it survives.
Future<String> keepImage(String from) async {
  final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/store');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  final ext = from.contains('.') ? from.substring(from.lastIndexOf('.')) : '.jpg';
  final to = '${dir.path}/${DateTime.now().microsecondsSinceEpoch}$ext';
  await File(from).copy(to);
  return to;
}

TelegramAdapter? _liveTg(BuildContext context) {
  final a = AppScope.read(context).hub.adapterFor(Channel.tg);
  return a is TelegramAdapter && a.isLive ? a : null;
}

// ═══════════════════════════ Hub ═══════════════════════════

/// Store home: create or connect a site, then manage it. Lives in Settings and in Studio.
class StoreHub extends StatelessWidget {
  const StoreHub({super.key, this.embedded = false});

  /// true inside Studio (no back header, room for the tab bar).
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final site = store.site;
    final children = site == null
        ? _empty(context)
        : site.isBuilt
            ? _built(context, site)
            : _connected(context, site);
    if (embedded) {
      return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 140), children: children);
    }
    return SettingsPage(title: context.tr('سایت فروشگاه', 'Online store'), children: children);
  }

  List<Widget> _empty(BuildContext context) => [
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: squircle(color: C.card, radius: 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 48,
              height: 48,
              decoration: squircle(color: C.accentSoft, radius: 14),
              child: Icon(Icons.storefront_rounded, color: C.accent, size: 26),
            ),
            const SizedBox(height: 14),
            AutoText(context.tr('فروشگاه آنلاین خودت', 'Your own online store'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: C.ink)),
            const SizedBox(height: 6),
            AutoText(
              context.tr(
                'سایت فروشگاهی با چند لمس: پست‌هات خودکار محصول می‌شن، سفارش‌ها و رسیدها همین‌جا توی اینزو میان.',
                'A store in a few taps: your posts become products, and orders and receipts arrive right here in Inzo.',
              ),
              style: TextStyle(fontSize: 14, color: C.sub, height: 1.6),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        _BigChoice(
          icon: Icons.auto_awesome_rounded,
          color: C.accent,
          title: context.tr('ساخت سایت با اینزو', 'Build a site with Inzo'),
          body: context.tr('قالب رو انتخاب کن، محصولات رو از پست‌ها بیار، تمام.', 'Pick a template, bring products from your posts, done.'),
          onTap: () => pushPage(context, const CreateStoreWizard()),
        ),
        const SizedBox(height: 10),
        _BigChoice(
          icon: Icons.link_rounded,
          color: _teal,
          title: context.tr('وصل کردن سایت فعلی', 'Connect my existing site'),
          body: context.tr('سایت ووکامرسی داری؟ محصولاتش رو از همین‌جا مدیریت کن.', 'Have a WooCommerce site? Manage its products from here.'),
          onTap: () => pushPage(context, const ConnectSiteScreen()),
        ),
      ];

  List<Widget> _built(BuildContext context, StoreSite site) {
    final fa = context.isFa;
    final t = templateById(site.templateId);
    return [
      const SizedBox(height: 6),
      Tap(
        scale: 0.98,
        onTap: () => pushPage(context, const StorePreviewScreen()),
        child: Stack(children: [
          StorefrontThumb(site: site, height: 300),
          Positioned(
            left: 10,
            bottom: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(18)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.visibility_rounded, color: Colors.white, size: 16),
                const SizedBox(width: 6),
                AutoText(context.tr('پیش‌نمایش', 'Preview'), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: squircle(color: C.card, radius: 16),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(site.name.isEmpty ? t.name(fa) : site.name, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.ink)),
              const SizedBox(height: 2),
              Text(site.address, textDirection: TextDirection.ltr, style: TextStyle(fontFamily: 'Poppins', fontSize: 13, color: C.accent)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: squircle(color: site.published ? C.greenBg : C.amberBg, radius: 10),
            child: AutoText(site.published ? context.tr('روی اینترنت', 'Live') : context.tr('پیش‌نویس', 'Draft'),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: site.published ? C.greenInk : C.amberText)),
          ),
        ]),
      ),
      const SitePlanTile(),
      SGroup(children: [
        STile(icon: Icons.inventory_2_rounded, color: _orange, title: context.tr('محصولات', 'Products'), value: num2(site.products.length, fa), onTap: () => pushPage(context, const ProductsScreen())),
        STile(icon: Icons.palette_rounded, color: _purple, title: context.tr('ظاهر و قالب', 'Look and template'), value: t.name(fa), onTap: () => pushPage(context, const DesignScreen())),
        STile(icon: Icons.local_offer_rounded, color: _pink, title: context.tr('کد تخفیف', 'Discount codes'), value: num2(site.discounts.where((d) => d.usable).length, fa), onTap: () => pushPage(context, const DiscountsScreen())),
      ]),
      SGroup(children: [
        STile(icon: Icons.payments_rounded, color: _green, title: context.tr('پرداخت', 'Payment'), value: _payLabel(context, site), onTap: () => pushPage(context, const StorePaymentScreen())),
        STile(icon: Icons.local_shipping_rounded, color: _teal, title: context.tr('ارسال', 'Shipping'), value: num2(site.shipping.where((s) => s.enabled).length, fa), onTap: () => pushPage(context, const StoreShippingScreen())),
        STile(icon: Icons.language_rounded, color: _blue, title: context.tr('دامنه', 'Domain'), onTap: () => pushPage(context, const DomainScreen())),
      ]),
      SGroup(
        footer: site.published
            ? context.tr('تغییر محصول‌ها، قیمت و موجودی بعد از «به‌روزرسانی» روی سایت میاد. سفارش‌های سایت با عکس رسید، خودکار توی «فروش و سفارش‌ها» میان.',
                'Changes to products, prices and stock reach the site after “Update”. Orders from the site, with their receipts, arrive in Sales and orders by themselves.')
            : context.tr('فقط محصول‌هایی که «نمایش روی سایت»شون روشنه منتشر می‌شن. اسم، قیمت، عکس، روش ارسال و شماره کارت (برای کارت‌به‌کارت) عمومی می‌شه؛ قیمت خرید و اطلاعات مشتری‌ها نه.',
                'Only products with “Show on site” on are published. Names, prices, photos, shipping and the card number (for card-to-card) become public; purchase prices and customers don’t.'),
        children: [
          if (site.published) ...[
            STile(
              icon: Icons.public_rounded,
              color: _green,
              title: site.address,
              subtitle: context.tr('بزن تا باز بشه · نگه دار تا کپی بشه', 'Tap to open · hold to copy'),
              onTap: () => launchUrl(Uri.parse(StorePublisher.urlOf(site)), mode: LaunchMode.externalApplication),
            ),
            STile(icon: Icons.sync_rounded, color: _blue, title: context.tr('به‌روزرسانی سایت', 'Update the site'), onTap: () => publishSite(context)),
            STile(icon: Icons.copy_rounded, color: _gray, title: context.tr('کپی لینک برای بیو', 'Copy the link for your bio'), onTap: () {
              Clipboard.setData(ClipboardData(text: StorePublisher.urlOf(site)));
              toast(context, context.tr('کپی شد', 'Copied'));
            }),
            STile(icon: Icons.visibility_off_rounded, color: _red, title: context.tr('از روی اینترنت برداشتن', 'Take it offline'), destructive: true, onTap: () => _unpublish(context)),
          ] else
            STile(icon: Icons.rocket_launch_rounded, color: C.accent, title: context.tr('انتشار سایت', 'Publish site'), value: site.address, onTap: () => publishSite(context)),
        ],
      ),
      SGroup(children: [
        STile(
          icon: Icons.delete_rounded,
          color: _red,
          title: context.tr('حذف سایت', 'Delete site'),
          destructive: true,
          onTap: () => _confirmDelete(context),
        ),
      ]),
    ];
  }

  List<Widget> _connected(BuildContext context, StoreSite site) {
    final fa = context.isFa;
    return [
      SGroup(
        header: context.tr('سایت وصل‌شده', 'Connected site'),
        children: [
          STile(
            icon: Icons.link_rounded,
            color: _teal,
            title: site.wooUrl.replaceFirst(RegExp(r'^https?://'), ''),
            subtitle: context.tr('ووکامرس', 'WooCommerce'),
          ),
          STile(
            icon: Icons.inventory_2_rounded,
            color: _orange,
            title: context.tr('مدیریت محصولات', 'Manage products'),
            value: site.wooProducts >= 0 ? num2(site.wooProducts, fa) : null,
            onTap: () => pushPage(context, const WooProductsScreen()),
          ),
        ],
      ),
      SGroup(children: [
        STile(icon: Icons.link_off_rounded, color: _red, title: context.tr('قطع اتصال', 'Disconnect'), destructive: true, onTap: () => _confirmDelete(context)),
      ]),
    ];
  }

  String _payLabel(BuildContext context, StoreSite s) {
    final parts = <String>[
      if (s.cardToCard) context.tr('کارت', 'Card'),
      if (s.gateway.isNotEmpty) context.tr('درگاه', 'Gateway'),
      if (s.cashOnDelivery) context.tr('در محل', 'COD'),
    ];
    return parts.isEmpty ? context.tr('خاموش', 'Off') : parts.join(' · ');
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(context.tr('حذف سایت؟', 'Delete the site?')),
        content: AutoText(context.tr('محصولات، کدهای تخفیف و تنظیمات سایت پاک می‌شن.', 'Products, discount codes and site settings will be removed.')),
        actions: [
          CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
          CupertinoDialogAction(isDestructiveAction: true, child: AutoText(context.tr('حذف', 'Delete')), onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final store = AppScope.read(context);
    store.removeSite();
  }
}

/// Publishes (or updates) the site, with a progress line while the photos go up.
Future<void> publishSite(BuildContext context) async {
  final store = context.store;
  final site = store.site;
  if (site == null) return;
  if (!await ensureSignedIn(context) || !context.mounted) return;
  final progress = ValueNotifier<String>(context.tr('آماده می‌شه…', 'Getting ready…'));
  final fa = store.isFa;
  showCupertinoDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Center(
      child: Container(
        padding: const EdgeInsets.all(22),
        decoration: squircle(color: C.card, radius: 20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CupertinoActivityIndicator(radius: 14),
          const SizedBox(height: 12),
          ValueListenableBuilder<String>(
            valueListenable: progress,
            builder: (_, v, __) => Material(type: MaterialType.transparency, child: AutoText(v, style: TextStyle(fontSize: 14, color: C.ink))),
          ),
        ]),
      ),
    ),
  );
  try {
    final url = await StorePublisher.publish(store, progress: (d, all) => progress.value = fa ? 'عکس‌ها: ${faDigits('$d')} از ${faDigits('$all')}' : 'Photos: $d of $all');
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    HapticFeedback.mediumImpact();
    toast(context, context.tr('سایت روی اینترنته: ${url.replaceFirst(RegExp(r'^https?://'), '')}', 'Live at ${url.replaceFirst(RegExp(r'^https?://'), '')}'));
  } on ApiError catch (e) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      toast(context, e.message);
    }
  } catch (_) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      toast(context, context.tr('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
    }
  }
  progress.dispose();
}

Future<void> _unpublish(BuildContext context) async {
  final ok = await showCupertinoDialog<bool>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: AutoText(context.tr('سایت از روی اینترنت برداشته بشه؟', 'Take the site offline?')),
      content: AutoText(context.tr('لینکش دیگه باز نمی‌شه و سفارش جدید نمیاد. محصول‌ها و تنظیمات همین‌جا می‌مونن و هر وقت خواستی دوباره منتشرش کن.',
          'The link stops working and no new orders come in. Products and settings stay here; publish again any time.')),
      actions: [
        CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
        CupertinoDialogAction(isDestructiveAction: true, child: AutoText(context.tr('بردار', 'Take offline')), onPressed: () => Navigator.of(ctx).pop(true)),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    await StorePublisher.unpublish(context.store);
  } catch (_) {
    if (context.mounted) toast(context, context.tr('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
  }
}

class _BigChoice extends StatelessWidget {
  const _BigChoice({required this.icon, required this.color, required this.title, required this.body, required this.onTap});
  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
        scale: 0.98,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: squircle(color: C.card, radius: 18),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: Colors.white, size: 23),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
                const SizedBox(height: 2),
                AutoText(body, style: TextStyle(fontSize: 13, color: C.sub, height: 1.5)),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: C.sub3),
          ]),
        ),
      );
}

// ═══════════════════════════ Create wizard ═══════════════════════════

class CreateStoreWizard extends StatefulWidget {
  const CreateStoreWizard({super.key});

  @override
  State<CreateStoreWizard> createState() => _CreateStoreWizardState();
}

class _CreateStoreWizardState extends State<CreateStoreWizard> {
  int _step = 0;
  final _name = TextEditingController();
  final _sub = TextEditingController();
  String _query = '';
  String _template = siteTemplates.first.id;
  final _tplPages = PageController(viewportFraction: 0.74);

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context).settings.storeName;
    if (s.isNotEmpty && s != 'فروشگاه من') _name.text = s;
  }

  @override
  void dispose() {
    _name.dispose();
    _sub.dispose();
    _tplPages.dispose();
    super.dispose();
  }

  void _finish() {
    final store = AppScope.read(context);
    final site = StoreSite(mode: 'built', name: _name.text.trim(), subdomain: _sub.text.trim(), templateId: _template, category: _query.trim());
    store.site = site;
    store.saveSite();
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop();
    toast(context, context.tr('سایتت ساخته شد. حالا محصولات رو اضافه کن.', 'Your site is ready. Now add products.'));
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final subErr = _sub.text.isEmpty ? null : subdomainError(_sub.text, fa);
    final canNext = _step == 0 ? (_name.text.trim().isNotEmpty && _sub.text.isNotEmpty && subErr == null) : true;
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: context.tr('ساخت سایت', 'Build your site')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(children: [
              for (var i = 0; i < 2; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    height: 4,
                    decoration: BoxDecoration(color: i <= _step ? C.accent : C.line2, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
              ],
            ]),
          ),
          Expanded(child: _step == 0 ? _basics(context, subErr) : _templates(context)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(children: [
              if (_step > 0) ...[
                Expanded(
                  child: Tap(
                    onTap: () => setState(() => _step--),
                    child: Container(
                      height: 50,
                      alignment: Alignment.center,
                      decoration: squircle(color: C.field, radius: 15),
                      child: AutoText(context.tr('قبلی', 'Back'), style: TextStyle(fontWeight: FontWeight.w700, color: C.ink)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                flex: 2,
                child: Opacity(
                  opacity: canNext ? 1 : 0.5,
                  child: PrimaryButton(
                    label: _step == 0 ? context.tr('بعدی: انتخاب قالب', 'Next: pick a template') : context.tr('ساخت سایت', 'Create site'),
                    onTap: () {
                      if (!canNext) return;
                      FocusManager.instance.primaryFocus?.unfocus();
                      if (_step == 0) {
                        setState(() => _step = 1);
                        // show the chosen template in the middle
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          final i = templatesFor(_query).indexWhere((t) => t.id == _template);
                          if (i > 0 && _tplPages.hasClients) _tplPages.jumpToPage(i);
                        });
                      } else {
                        _finish();
                      }
                    },
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _basics(BuildContext context, String? subErr) => ListView(padding: const EdgeInsets.fromLTRB(16, 18, 16, 20), children: [
        AutoText(context.tr('اسم فروشگاه و آدرس سایت', 'Store name and address'), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: C.ink)),
        const SizedBox(height: 6),
        AutoText(context.tr('آدرس رو بعداً هم می‌تونی عوض کنی یا دامنه‌ی خودت رو وصل کنی.', 'You can change the address later or connect your own domain.'),
            style: TextStyle(fontSize: 14, color: C.sub, height: 1.6)),
        const SizedBox(height: 18),
        _Field(controller: _name, label: context.tr('اسم فروشگاه', 'Store name'), onChanged: (_) => setState(() {})),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: subErr == null ? Colors.transparent : C.red)),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(children: [
              Expanded(
                child: TextField(textDirection: TextDirection.ltr, 
                  controller: _sub,
                  autocorrect: false,
                  textAlign: TextAlign.right,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9-]')), _LowerCase()],
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontFamily: 'Poppins', fontSize: 16, color: C.ink),
                  decoration: InputDecoration(border: InputBorder.none, hintText: 'mystore', hintStyle: TextStyle(color: C.sub3, fontFamily: 'Poppins')),
                ),
              ),
              Text('.inzoshop.ir', style: TextStyle(fontFamily: 'Poppins', fontSize: 15, color: C.sub)),
            ]),
          ),
        ),
        if (subErr != null)
          Padding(padding: const EdgeInsets.only(top: 6, right: 6, left: 6), child: AutoText(subErr, style: TextStyle(fontSize: 13, color: C.red))),
      ]);

  Widget _templates(BuildContext context) {
    final fa = context.isFa;
    final list = templatesFor(_query);
    var sel = list.indexWhere((t) => t.id == _template);
    if (sel < 0) sel = 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoText(context.tr('چی می‌فروشی؟', 'What do you sell?'), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: C.ink)),
          const SizedBox(height: 12),
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: squircle(color: C.card, radius: 13),
            child: Row(children: [
              Icon(Icons.search_rounded, color: C.sub, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
                  onChanged: (v) {
                    setState(() {
                      _query = v;
                      final best = templatesFor(v);
                      if (v.trim().isNotEmpty) _template = best.first.id;
                    });
                    // best match comes first: show it
                    if (_tplPages.hasClients) _tplPages.jumpToPage(0);
                  },
                  style: TextStyle(color: C.ink, fontSize: 15),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: hintOf(context.tr('مثلاً پوشاک، کفش، لباس زیر، ورزشی…', 'e.g. clothing, shoes, lingerie, sport…')),
                    hintStyle: TextStyle(color: C.sub, fontSize: 14),
                  ),
                )),
              ),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      // One big card at a time, swipe for the next (like App Store screenshots).
      // The card in the middle is the chosen one — no separate tick to get confused by.
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          final cardH = (box.maxHeight - 84).clamp(240.0, 560.0);
          return PageView.builder(
            controller: _tplPages,
            itemCount: list.length,
            onPageChanged: (i) {
              HapticFeedback.selectionClick();
              setState(() => _template = list[i].id);
            },
            itemBuilder: (context, i) => _tplCard(list[i], fa, cardH, i == sel),
          );
        }),
      ),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < list.length; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == sel ? 18 : 6,
            height: 6,
            decoration: BoxDecoration(color: i == sel ? C.accent : C.line2, borderRadius: BorderRadius.circular(3)),
          ),
      ]),
      const SizedBox(height: 4),
    ]);
  }

  Widget _tplCard(SiteTemplate t, bool fa, double h, bool selected) {
    final preview = StoreSite(mode: 'built', name: _name.text.trim(), templateId: t.id);
    final thumbH = h - 52;
    return AnimatedScale(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      scale: selected ? 1 : 0.92,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 260),
        opacity: selected ? 1 : 0.55,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Tap(
            scale: 0.98,
            onTap: () => _fullPreview(preview, t, fa),
            child: Container(
              height: thumbH,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: selected ? C.accent : C.line2, width: selected ? 2.5 : 1),
                boxShadow: selected ? [BoxShadow(color: C.accent.withAlpha(50), blurRadius: 24, offset: const Offset(0, 10))] : null,
              ),
              padding: const EdgeInsets.all(3),
              child: Stack(children: [
                Positioned.fill(child: StorefrontThumb(site: preview, height: thumbH - 6)),
                PositionedDirectional(
                  bottom: 10,
                  end: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(color: const Color(0xB317171C), borderRadius: BorderRadius.circular(20)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.open_in_full_rounded, size: 13, color: Colors.white),
                      const SizedBox(width: 5),
                      AutoText(context.tr('پیش‌نمایش', 'Preview'), style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          AutoText(t.name(fa), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: C.ink)),
          const SizedBox(height: 2),
          AutoText(t.forWho(fa), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.sub)),
        ]),
      ),
    );
  }

  /// The whole template, scrollable, before choosing it.
  void _fullPreview(StoreSite preview, SiteTemplate t, bool fa) {
    pushPage(
      context,
      Scaffold(
        backgroundColor: t.bg,
        body: SafeArea(
          child: Column(children: [
            Container(color: C.bg, child: BackHeader(title: t.name(fa))),
            Expanded(child: Storefront(site: preview)),
            Container(
              color: C.bg,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: Builder(
                builder: (ctx) => PrimaryButton(
                  label: context.tr('همین قالب رو می‌خوام', 'Use this template'),
                  onTap: () {
                    final list = templatesFor(_query);
                    final i = list.indexWhere((x) => x.id == t.id);
                    setState(() => _template = t.id);
                    if (i >= 0 && _tplPages.hasClients) _tplPages.jumpToPage(i);
                    Navigator.of(ctx).pop();
                  },
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _LowerCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) => newValue.copyWith(text: newValue.text.toLowerCase());
}

class _Field extends StatelessWidget {
  const _Field({required this.controller, required this.label, this.onChanged, this.money = false, this.lines = 1, this.ltr = false});
  final TextEditingController controller;
  final String label;
  final ValueChanged<String>? onChanged;
  final bool money;
  final int lines;
  final bool ltr;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        decoration: squircle(color: C.card, radius: 14),
        child: Directionality(textDirection: ltr ? TextDirection.ltr : fieldDir(), child: TextField(
          controller: controller,
          onChanged: onChanged,
          minLines: lines,
          maxLines: lines == 1 ? 1 : lines + 4,
          keyboardType: money ? TextInputType.number : (lines > 1 ? TextInputType.multiline : TextInputType.text),
          textDirection: ltr ? TextDirection.ltr : fieldDir(),
          style: TextStyle(fontSize: 16, color: C.ink, height: 1.5),
          decoration: InputDecoration(labelText: label, labelStyle: TextStyle(color: C.sub), border: InputBorder.none, suffixText: money ? context.tr('تومان', 'T') : null),
        )),
      );
}

// ═══════════════════════════ Preview ═══════════════════════════

class StorePreviewScreen extends StatelessWidget {
  const StorePreviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final site = context.store.site;
    if (site == null) return const Scaffold();
    final t = templateById(site.templateId);
    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: Column(children: [
          Container(
            color: C.bg,
            child: BackHeader(
              title: context.tr('پیش‌نمایش سایت', 'Site preview'),
              trailing: Text(site.address, textDirection: TextDirection.ltr, style: TextStyle(fontFamily: 'Poppins', fontSize: 12, color: C.sub)),
            ),
          ),
          Expanded(
            child: Storefront(
              site: site,
              onProduct: (p) => pushPage(context, ProductPreviewScreen(product: p)),
            ),
          ),
        ]),
      ),
    );
  }
}

/// A product page the way a customer sees it (colors and sizes are selectable).
class ProductPreviewScreen extends StatefulWidget {
  const ProductPreviewScreen({super.key, required this.product});
  final SiteProduct product;

  @override
  State<ProductPreviewScreen> createState() => _ProductPreviewScreenState();
}

class _ProductPreviewScreenState extends State<ProductPreviewScreen> {
  int _color = 0;
  int _size = -1;
  int _img = 0;

  @override
  Widget build(BuildContext context) {
    final site = context.store.site;
    final t = templateById(site?.templateId ?? 'atelier');
    final accent = site?.accent == null ? t.accent : Color(site!.accent!);
    final p = widget.product;
    final colorName = p.colors.isEmpty ? '' : p.colors[_color.clamp(0, p.colors.length - 1)].name;
    final sizeName = _size < 0 || _size >= p.sizes.length ? '' : p.sizes[_size];
    final sample = p.id.startsWith('s');
    final left = sample ? 5 : p.stockOf(colorName, sizeName);
    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: DefaultTextStyle(
            style: TextStyle(fontFamily: 'Vazirmatn', color: t.ink, fontSize: 14, height: 1.5),
            child: Column(children: [
              Row(children: [
                IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.arrow_forward_rounded, color: t.ink)),
                const Spacer(),
                IconButton(onPressed: () {}, icon: Icon(Icons.ios_share_rounded, color: t.ink)),
              ]),
              Expanded(
                child: ListView(padding: EdgeInsets.zero, children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: AspectRatio(
                      aspectRatio: 4 / 5,
                      child: p.images.length > 1
                          ? PageView.builder(
                              itemCount: p.images.length,
                              onPageChanged: (i) => setState(() => _img = i),
                              itemBuilder: (_, i) => ClipRRect(
                                borderRadius: BorderRadius.circular(t.radius),
                                child: Image.file(File(p.images[i]), fit: BoxFit.cover, cacheWidth: 900, errorBuilder: (_, __, ___) => Container(color: t.tones[0])),
                              ),
                            )
                          : ProductImage(product: p, tone: t.tones[0], radius: t.radius, width: 900),
                    ),
                  ),
                  if (p.images.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        for (var i = 0; i < p.images.length; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: i == _img ? 18 : 6,
                            height: 4,
                            decoration: BoxDecoration(color: i == _img ? t.ink : t.ink.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(2)),
                          ),
                      ]),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: t.ink)),
                      const SizedBox(height: 6),
                      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(p.price > 0 ? toman(p.price) : '—', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: t.layout == SiteLayout.luxe ? accent : t.ink)),
                        Text('  تومان', style: TextStyle(fontSize: 13, color: t.sub)),
                        const SizedBox(width: 10),
                        if (p.comparePrice > p.price && p.price > 0)
                          Text(toman(p.comparePrice), style: TextStyle(fontSize: 13, color: t.sub, decoration: TextDecoration.lineThrough)),
                      ]),
                      if (p.colors.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Text('رنگ: $colorName', style: TextStyle(fontWeight: FontWeight.w700, color: t.ink)),
                        const SizedBox(height: 10),
                        Wrap(spacing: 10, children: [
                          for (var i = 0; i < p.colors.length; i++)
                            GestureDetector(
                              onTap: () => setState(() => _color = i),
                              child: Container(
                                width: 42,
                                height: 42,
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: i == _color ? t.ink : Colors.transparent, width: 1.5)),
                                child: Container(decoration: BoxDecoration(shape: BoxShape.circle, color: Color(p.colors[i].argb), border: Border.all(color: t.ink.withValues(alpha: 0.15)))),
                              ),
                            ),
                        ]),
                      ],
                      if (p.sizes.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Row(children: [
                          Text('سایز', style: TextStyle(fontWeight: FontWeight.w700, color: t.ink)),
                          const Spacer(),
                          Text('راهنمای سایز', style: TextStyle(fontSize: 13, color: t.sub, decoration: TextDecoration.underline)),
                        ]),
                        const SizedBox(height: 10),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          for (var i = 0; i < p.sizes.length; i++)
                            Builder(builder: (_) {
                              final out = !sample && p.stockOf(colorName, p.sizes[i]) <= 0;
                              final sel = i == _size;
                              return GestureDetector(
                                onTap: out ? null : () => setState(() => _size = i),
                                child: Container(
                                  constraints: const BoxConstraints(minWidth: 54),
                                  height: 44,
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  decoration: BoxDecoration(
                                    color: sel ? t.ink : Colors.transparent,
                                    borderRadius: BorderRadius.circular(t.radius.clamp(2.0, 12.0)),
                                    border: Border.all(color: sel ? t.ink : t.ink.withValues(alpha: 0.2)),
                                  ),
                                  child: Text(p.sizes[i],
                                      style: TextStyle(
                                        color: out ? t.sub : (sel ? t.bg : t.ink),
                                        decoration: out ? TextDecoration.lineThrough : null,
                                      )),
                                ),
                              );
                            }),
                        ]),
                      ],
                      if (!sample && left > 0 && left <= 2 && (p.sizes.isEmpty || _size >= 0))
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text('فقط ${toman(left)} عدد باقی مانده', style: TextStyle(fontSize: 13, color: accent)),
                        ),
                      if (p.description.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Divider(color: t.ink.withValues(alpha: 0.1)),
                        const SizedBox(height: 8),
                        Text('توضیحات', style: TextStyle(fontWeight: FontWeight.w700, color: t.ink)),
                        const SizedBox(height: 6),
                        Text(p.description, style: TextStyle(fontSize: 14, height: 1.9, color: t.ink.withValues(alpha: 0.85))),
                      ],
                      const SizedBox(height: 30),
                    ]),
                  ),
                ]),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                decoration: BoxDecoration(color: t.bg, border: Border(top: BorderSide(color: t.ink.withValues(alpha: 0.08)))),
                child: Container(
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(t.radius >= 14 ? 26 : t.radius)),
                  child: Text(
                    p.sizes.isNotEmpty && _size < 0 ? 'سایز رو انتخاب کن' : (sizeName.isEmpty ? 'افزودن به سبد' : 'افزودن به سبد · سایز $sizeName'),
                    style: TextStyle(color: t.onAccent, fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════ Products ═══════════════════════════

class ProductsScreen extends StatelessWidget {
  const ProductsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final site = store.site;
    final products = store.products;
    final fa = store.isFa;
    final t = templateById(site?.templateId ?? 'atelier');
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        child: Column(children: [
          BackHeader(
            title: context.tr('محصولات', 'Products'),
            trailing: Tap(
              onTap: () => pushPage(context, ProductEditor(product: null)),
              label: context.tr('محصول جدید', 'New product'),
              child: SizedBox(width: 44, height: 44, child: Icon(Icons.add_circle_rounded, color: C.accent, size: 28)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: _BigChoice(
              icon: Icons.auto_fix_high_rounded,
              color: const Color(0xFF2AABEE),
              title: context.tr('محصول از پست‌های کانال', 'Products from channel posts'),
              body: context.tr('اسم، قیمت، رنگ و سایز از کپشن خونده می‌شه؛ تو فقط تأیید کن.', 'Name, price, colors and sizes are read from captions; you just confirm.'),
              onTap: () => pushPage(context, const ImportPostsScreen()),
            ),
          ),
          Expanded(
            child: products.isEmpty
                ? EmptyState(
                    icon: Icons.inventory_2_outlined,
                    title: context.tr('هنوز محصولی نیست', 'No products yet'),
                    body: context.tr('از پست‌های کانالت بیار یا با + یکی بساز.', 'Bring them from your channel posts or tap + to add one.'),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
                    itemCount: products.length,
                    itemBuilder: (_, i) {
                      final p = products[i];
                      final stock = p.totalStock;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Tap(
                          scale: 0.98,
                          onTap: () => pushPage(context, ProductEditor(product: p)),
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: squircle(color: C.card, radius: 16),
                            child: Row(children: [
                              SizedBox(width: 62, height: 62, child: ProductImage(product: p, tone: t.tones[i % t.tones.length], radius: 12, width: 180)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  AutoText(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
                                  const SizedBox(height: 2),
                                  AutoText(p.price > 0 ? money(p.price, fa) : context.tr('بدون قیمت', 'No price'), style: TextStyle(fontSize: 14, color: C.sub)),
                                ]),
                              ),
                              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(color: stock > 0 ? C.greenBg : C.redBg, borderRadius: BorderRadius.circular(8)),
                                  child: AutoText(stock > 0 ? context.tr('${num2(stock, true)} عدد', '$stock in stock') : context.tr('ناموجود', 'Sold out'),
                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: stock > 0 ? C.greenInk : C.red)),
                                ),
                                if (!p.active)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: AutoText(context.tr('غیرفعال', 'Inactive'), style: TextStyle(fontSize: 12, color: C.red)),
                                  )
                                else if (p.visible)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: AutoText(context.tr('روی سایت', 'On the site'), style: TextStyle(fontSize: 12, color: C.sub)),
                                  ),
                              ]),
                            ]),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}

class ProductEditor extends StatefulWidget {
  const ProductEditor({super.key, required this.product, this.initialImage, this.initialName});
  final SiteProduct? product;

  /// "Add to products" from a chat photo: start with this picture (and its caption as the name).
  final String? initialImage;
  final String? initialName;

  @override
  State<ProductEditor> createState() => _ProductEditorState();
}

class _ProductEditorState extends State<ProductEditor> {
  late final SiteProduct _p;
  late final TextEditingController _name, _price, _compare, _cost, _desc, _cat;
  Map<String, int> _stockBefore = {};
  bool _isNew = false;

  @override
  void initState() {
    super.initState();
    final src = widget.product;
    _isNew = src == null;
    _p = src == null ? SiteProduct(id: _id(), name: '') : SiteProduct.fromJson(src.toJson());
    if (_isNew) _p.stock[SiteProduct.vKey('', '')] = 1;
    if (_isNew && (widget.initialName ?? '').trim().isNotEmpty) {
      final lines = widget.initialName!.trim().split('\n');
      _p.name = lines.first.trim();
      if (lines.length > 1) _p.description = lines.skip(1).join('\n').trim();
    }
    final img = widget.initialImage;
    if (_isNew && img != null) {
      keepImage(img).then((kept) {
        if (mounted) {
          setState(() {
            _p.images.insert(0, kept);
            _p.imgAt = DateTime.now().millisecondsSinceEpoch;
          });
        }
      });
    }
    _name = TextEditingController(text: _p.name);
    _price = TextEditingController(text: _p.price > 0 ? '${_p.price}' : '');
    _compare = TextEditingController(text: _p.comparePrice > 0 ? '${_p.comparePrice}' : '');
    _cost = TextEditingController(text: _p.cost > 0 ? '${_p.cost}' : '');
    _stockBefore = Map.of(_p.stock);
    _desc = TextEditingController(text: _p.description);
    _cat = TextEditingController(text: _p.category);
  }

  @override
  void dispose() {
    for (final c in [_name, _price, _compare, _cost, _desc, _cat]) {
      c.dispose();
    }
    super.dispose();
  }

  bool _saved = false;

  /// Leaving an existing product with the back button keeps what you changed (like Settings),
  /// so what you see in the list is always what you left here.
  void _save({bool pop = true}) {
    if (_saved) return;
    _saved = true;
    final store = AppScope.read(context);
    _p.name = _name.text.trim().isEmpty ? context.tr('محصول بی‌نام', 'Untitled product') : _name.text.trim();
    _p.price = parseMoney(_price.text);
    _p.comparePrice = parseMoney(_compare.text);
    _p.cost = parseMoney(_cost.text);
    _p.description = _desc.text.trim();
    _p.category = _cat.text.trim();
    // Drop stock entries of variants that no longer exist.
    final keys = _p.variants.map((v) => SiteProduct.vKey(v.$1, v.$2)).toSet();
    _p.stock.removeWhere((k, _) => !keys.contains(k));
    store.logStockEdit(_p, _stockBefore);
    store.saveProduct(_p);
    if (pop) Navigator.of(context).pop();
  }

  Future<void> _addImages() async {
    try {
      final files = await ImagePicker().pickMultiImage(imageQuality: 85, maxWidth: 1600);
      for (final f in files) {
        _p.images.add(await keepImage(f.path));
        _p.imgAt = DateTime.now().millisecondsSinceEpoch;
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _addColor() async {
    final picked = await showModalBottomSheet<SiteColor>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) {
        final seen = <int>{};
        final entries = kColorWords.entries.where((e) => seen.add(e.value)).toList();
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(context.tr('رنگ', 'Color'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.ink)),
              const SizedBox(height: 14),
              Wrap(spacing: 10, runSpacing: 12, children: [
                for (final e in entries)
                  GestureDetector(
                    onTap: () => Navigator.of(ctx).pop(SiteColor(e.key, e.value)),
                    child: SizedBox(
                      width: 62,
                      child: Column(children: [
                        Container(width: 38, height: 38, decoration: BoxDecoration(color: Color(e.value), shape: BoxShape.circle, border: Border.all(color: C.line2))),
                        const SizedBox(height: 4),
                        AutoText(e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: C.sub)),
                      ]),
                    ),
                  ),
              ]),
            ]),
          ),
        );
      },
    );
    if (picked == null || _p.colors.any((c) => c.name == picked.name)) return;
    setState(() {
      _p.colors.add(picked);
      _seedStock();
    });
  }

  Future<void> _addSize() async {
    const presets = ['XS', 'S', 'M', 'L', 'XL', 'XXL', '36', '38', '40', '42', '44', '46', 'فری‌سایز'];
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            AutoText(context.tr('سایز', 'Size'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.ink)),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in presets.where((s) => !_p.sizes.contains(s)))
                ActionChip(label: Text(s), onPressed: () => Navigator.of(ctx).pop(s)),
            ]),
          ]),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _p.sizes.add(picked);
      _seedStock();
    });
  }

  /// New variants start with 1 in stock.
  void _seedStock() {
    for (final v in _p.variants) {
      _p.stock.putIfAbsent(SiteProduct.vKey(v.$1, v.$2), () => 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_isNew && !_saved) _save(pop: false);
      },
      child: Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        child: Column(children: [
          BackHeader(
            title: _isNew ? context.tr('محصول جدید', 'New product') : context.tr('ویرایش محصول', 'Edit product'),
            trailing: Tap(
              onTap: _save,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                child: AutoText(context.tr('ذخیره', 'Save'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: C.accent)),
              ),
            ),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
              SizedBox(
                height: 104,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (var i = 0; i < _p.images.length; i++)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: Stack(children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.file(File(_p.images[i]), width: 100, height: 100, fit: BoxFit.cover, cacheWidth: 240, errorBuilder: (_, __, ___) => Container(width: 100, height: 100, color: C.field)),
                        ),
                        if (i == 0)
                          Positioned(
                            bottom: 6,
                            left: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                              child: AutoText(context.tr('کاور', 'Cover'), style: const TextStyle(color: Colors.white, fontSize: 12)),
                            ),
                          ),
                        Positioned(
                          top: 4,
                          right: 4,
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _p.images.removeAt(i);
                              _p.imgAt = DateTime.now().millisecondsSinceEpoch;
                            }),
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                              child: const Icon(Icons.close_rounded, color: Colors.white, size: 16),
                            ),
                          ),
                        ),
                      ]),
                    ),
                  Tap(
                    onTap: _addImages,
                    child: Container(
                      width: 100,
                      height: 100,
                      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.line2)),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(Icons.add_photo_alternate_rounded, color: C.accent, size: 28),
                        const SizedBox(height: 4),
                        AutoText(context.tr('عکس', 'Photos'), style: TextStyle(fontSize: 12, color: C.sub)),
                      ]),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              _Field(controller: _name, label: context.tr('اسم محصول', 'Product name')),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: _Field(controller: _price, label: context.tr('قیمت', 'Price'), money: true)),
                const SizedBox(width: 10),
                Expanded(child: _Field(controller: _compare, label: context.tr('قیمت قبل از تخفیف', 'Price before discount'), money: true)),
              ]),
              const SizedBox(height: 10),
              _Field(controller: _cost, label: context.tr('قیمت خرید (فقط برای حساب سودت، جایی نشون داده نمی‌شه)', 'Your cost (only for your profit, never shown)'), money: true),
              const SizedBox(height: 10),
              _Field(controller: _cat, label: context.tr('دسته‌بندی (مثلاً پیراهن)', 'Category (e.g. shirts)')),
              const SizedBox(height: 10),
              _Field(controller: _desc, label: context.tr('توضیحات', 'Description'), lines: 3),
              const SizedBox(height: 18),
              _chips(
                context.tr('رنگ‌ها', 'Colors'),
                [
                  for (final c in _p.colors)
                    InputChip(
                      avatar: CircleAvatar(backgroundColor: Color(c.argb), radius: 8),
                      label: Text(c.name),
                      onDeleted: () => setState(() => _p.colors.remove(c)),
                    ),
                ],
                _addColor,
              ),
              const SizedBox(height: 12),
              _chips(
                context.tr('سایزها', 'Sizes'),
                [for (final s in _p.sizes) InputChip(label: Text(s), onDeleted: () => setState(() => _p.sizes.remove(s)))],
                _addSize,
              ),
              SGroup(
                header: context.tr('موجودی', 'Stock'),
                footer: context.tr('با ثبت سفارش کم می‌شه و با لغو سفارش برمی‌گرده. صفر = «ناموجود».', 'Goes down when an order is made and back up when it is canceled. Zero = sold out.'),
                children: [
                  for (final v in _p.variants)
                    _StockRow(
                      label: [v.$1, v.$2].where((x) => x.isNotEmpty).join(' · ').isEmpty ? context.tr('موجودی', 'In stock') : [v.$1, v.$2].where((x) => x.isNotEmpty).join(' · '),
                      value: _p.stockOf(v.$1, v.$2),
                      fa: fa,
                      onChanged: (n) => setState(() => _p.stock[SiteProduct.vKey(v.$1, v.$2)] = n),
                    ),
                ],
              ),
              SGroup(
                footer: _p.active
                    ? null
                    : context.tr('غیرفعال: دستیار پیشنهادش نمی‌ده، توی ثبت سفارش نمیاد و روی سایت نشون داده نمی‌شه.',
                        'Inactive: the assistant won’t offer it, it’s left out of new orders and the site.'),
                children: [
                  SSwitch(
                    icon: Icons.power_settings_new_rounded,
                    color: _green,
                    title: context.tr('محصول فعال', 'Product active'),
                    value: _p.active,
                    onChanged: (v) => setState(() => _p.active = v),
                  ),
                  SSwitch(
                    icon: Icons.visibility_rounded,
                    color: _blue,
                    title: context.tr('نمایش روی سایت', 'Show on the site'),
                    value: _p.visible && _p.active,
                    onChanged: (v) => setState(() {
                      _p.visible = v;
                      if (v) _p.active = true;
                    }),
                  ),
                  SSwitch(
                    icon: Icons.handshake_rounded,
                    color: _orange,
                    title: context.tr('تحویل حضوری', 'Handed over in person'),
                    subtitle: context.tr('فروشنده به‌جای ارسال، بیعانه یا پرداخت موقع تحویل رو می‌گه', 'The seller asks for a deposit or payment on delivery instead of shipping'),
                    value: _p.pickup,
                    onChanged: (v) => setState(() => _p.pickup = v),
                  ),
                ],
              ),
              if (!_isNew)
                SGroup(children: [
                  STile(
                    icon: Icons.delete_rounded,
                    color: _red,
                    title: context.tr('حذف محصول', 'Delete product'),
                    destructive: true,
                    onTap: () {
                      final store = AppScope.read(context);
                      _saved = true;
                      store.deleteProduct(_p);
                      store.saveSite();
                      Navigator.of(context).pop();
                    },
                  ),
                ]),
            ]),
          ),
        ]),
      ),
    ),
    );
  }

  Widget _chips(String title, List<Widget> chips, VoidCallback onAdd) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 6, bottom: 6),
          child: AutoText(title, style: TextStyle(fontSize: 13, color: C.sub, fontWeight: FontWeight.w500)),
        ),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          ...chips,
          ActionChip(avatar: Icon(Icons.add_rounded, size: 18, color: C.accent), label: Text(context.tr('افزودن', 'Add')), onPressed: onAdd),
        ]),
      ]);
}

class _StockRow extends StatelessWidget {
  const _StockRow({required this.label, required this.value, required this.onChanged, required this.fa});
  final String label;
  final int value;
  final bool fa;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData i, VoidCallback? f) => Tap(
          onTap: f,
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: C.field, shape: BoxShape.circle),
            child: Icon(i, size: 18, color: f == null ? C.sub3 : C.ink),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(children: [
        Expanded(child: AutoText(label, style: TextStyle(fontSize: 15, color: C.ink))),
        btn(Icons.remove_rounded, value > 0 ? () => onChanged(value - 1) : null),
        SizedBox(width: 44, child: Center(child: AutoText(num2(value, fa), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)))),
        btn(Icons.add_rounded, () => onChanged(value + 1)),
      ]),
    );
  }
}

// ═══════════════════════════ Import from channel posts ═══════════════════════════

class ImportPostsScreen extends StatefulWidget {
  const ImportPostsScreen({super.key});

  @override
  State<ImportPostsScreen> createState() => _ImportPostsScreenState();
}

class _ImportPostsScreenState extends State<ImportPostsScreen> {
  List<(int, String)>? _channels;
  int? _channel;
  List<(int, String, int?)>? _posts;
  final _picked = <int>{};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadChannels());
  }

  Future<void> _loadChannels() async {
    final tg = _liveTg(context);
    if (tg == null) {
      setState(() => _channels = []);
      return;
    }
    final list = await tg.adminChannels();
    if (!mounted) return;
    setState(() => _channels = list);
    if (list.length == 1) _loadPosts(list.first.$1);
  }

  Future<void> _loadPosts(int chatId) async {
    final tg = _liveTg(context);
    if (tg == null) return;
    setState(() {
      _channel = chatId;
      _posts = null;
      _picked.clear();
    });
    final posts = await tg.channelPosts(chatId);
    if (!mounted) return;
    final already = AppScope.read(context).products.map((p) => p.sourcePostId).whereType<String>().toSet();
    setState(() {
      _posts = posts.where((p) => !already.contains('$chatId:${p.$1}')).toList();
      _picked.addAll(_posts!.map((p) => p.$1));
    });
  }

  Future<void> _import() async {
    final store = AppScope.read(context);
    final posts = _posts;
    final chatId = _channel;
    if (posts == null || chatId == null || _picked.isEmpty) return;
    setState(() => _busy = true);
    var n = 0;
    for (final post in posts.where((p) => _picked.contains(p.$1))) {
      final p = productFromCaption(_id(), post.$2);
      p.sourcePostId = '$chatId:${post.$1}';
      if (post.$3 != null) {
        try {
          final path = await TelegramService.I.download(post.$3!, priority: 8);
          if (path != null) {
            p.images.add(await keepImage(path));
            p.imgAt = DateTime.now().millisecondsSinceEpoch;
          }
        } catch (_) {}
      }
      store.products.add(p);
      n++;
    }
    store.saveSite();
    if (!mounted) return;
    setState(() => _busy = false);
    Navigator.of(context).pop();
    toast(context, context.tr('${num2(n, true)} محصول اضافه شد. قیمت و موجودی‌ها رو یه نگاه بنداز.', '$n products added. Check prices and stock.'));
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final channels = _channels;
    final posts = _posts;
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: context.tr('محصول از پست‌ها', 'Products from posts')),
          Expanded(
            child: channels == null
                ? ListView(children: [for (var i = 0; i < 6; i++) const SkeletonRow()])
                : channels.isEmpty
                    ? EmptyState(
                        icon: Icons.campaign_outlined,
                        title: context.tr('کانالی پیدا نشد', 'No channel found'),
                        body: context.tr('تلگرام رو وصل کن؛ کانال‌هایی که توشون ادمینی اینجا میان.', 'Connect Telegram; channels where you are an admin show up here.'),
                      )
                    : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), children: [
                        SizedBox(
                          height: 40,
                          child: ListView(scrollDirection: Axis.horizontal, children: [
                            for (final c in channels)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(end: 8),
                                child: ChoiceChip(label: Text(c.$2), selected: _channel == c.$1, onSelected: (_) => _loadPosts(c.$1)),
                              ),
                          ]),
                        ),
                        const SizedBox(height: 10),
                        if (_channel == null)
                          Padding(
                            padding: const EdgeInsets.all(20),
                            child: AutoText(context.tr('یه کانال انتخاب کن.', 'Pick a channel.'), textAlign: TextAlign.center, style: TextStyle(color: C.sub)),
                          )
                        else if (posts == null)
                          for (var i = 0; i < 5; i++) const SkeletonRow()
                        else if (posts.isEmpty)
                          EmptyState(
                            icon: Icons.photo_library_outlined,
                            title: context.tr('پست جدیدی نیست', 'No new posts'),
                            body: context.tr('پست‌های عکس‌دار با کپشن اینجا میان (اونایی که قبلاً اضافه شدن تکرار نمی‌شن).', 'Photo posts with captions show up here (ones already added are skipped).'),
                          )
                        else
                          for (final post in posts) _postRow(post, fa),
                      ]),
          ),
          if (posts != null && posts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: _busy
                  ? const SizedBox(height: 50, child: Center(child: CupertinoActivityIndicator()))
                  : PrimaryButton(
                      label: context.tr('افزودن ${num2(_picked.length, true)} محصول', 'Add ${_picked.length} products'),
                      onTap: _import,
                    ),
            ),
        ]),
      ),
    );
  }

  Widget _postRow((int, String, int?) post, bool fa) {
    final guess = productFromCaption('x', post.$2);
    final on = _picked.contains(post.$1);
    final bits = <String>[
      guess.price > 0 ? money(guess.price, fa) : context.tr('قیمت پیدا نشد', 'No price found'),
      if (guess.colors.isNotEmpty) guess.colors.map((c) => c.name).join('، '),
      if (guess.sizes.isNotEmpty) guess.sizes.join(' '),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Tap(
        scale: 0.98,
        onTap: () => setState(() => on ? _picked.remove(post.$1) : _picked.add(post.$1)),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: on ? C.accent : Colors.transparent, width: 1.5)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(on ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: on ? C.accent : C.sub3),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(guess.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
                const SizedBox(height: 3),
                AutoText(bits.join(' · '), maxLines: 2, style: TextStyle(fontSize: 13, color: guess.price > 0 ? C.sub : C.amberText, height: 1.5)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

// ═══════════════════════════ Design ═══════════════════════════

class DesignScreen extends StatelessWidget {
  const DesignScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final site = store.site;
    if (site == null) return const Scaffold();
    final fa = store.isFa;
    final accents = [null, 0xFF111111, 0xFF4F3BD8, 0xFFFF7A59, 0xFF1F7A4D, 0xFF2F5BEA, 0xFFC92A62, 0xFFD4B26A];
    return SettingsPage(title: context.tr('ظاهر و قالب', 'Look and template'), children: [
      SGroup(header: context.tr('متن‌ها', 'Texts'), children: [
        SField(label: context.tr('اسم فروشگاه', 'Store name'), initial: site.name, onChanged: (v) {
          site.name = v.trim();
          store.saveSite();
        }),
        SField(label: context.tr('شعار صفحه‌ی اول (خالی = پیش‌فرض قالب)', 'Home headline (empty = template default)'), initial: site.tagline, lines: 2, onChanged: (v) {
          site.tagline = v.trim();
          store.saveSite();
        }),
      ]),
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 18, 14, 8),
        child: AutoText(context.tr('رنگ اصلی', 'Main color'), style: TextStyle(fontSize: 13, color: C.sub, fontWeight: FontWeight.w500)),
      ),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: squircle(color: C.card, radius: 16),
        child: Wrap(spacing: 10, runSpacing: 10, children: [
          for (final a in accents)
            GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                site.accent = a;
                store.saveSite();
              },
              child: Container(
                width: 40,
                height: 40,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: site.accent == a ? C.accent : Colors.transparent, width: 2)),
                child: Container(
                  decoration: BoxDecoration(shape: BoxShape.circle, color: a == null ? templateById(site.templateId).accent : Color(a), border: Border.all(color: C.line2)),
                  child: a == null ? Icon(Icons.auto_awesome_rounded, size: 15, color: templateById(site.templateId).onAccent) : null,
                ),
              ),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 18, 14, 8),
        child: AutoText(context.tr('قالب', 'Template'), style: TextStyle(fontSize: 13, color: C.sub, fontWeight: FontWeight.w500)),
      ),
      for (var i = 0; i < siteTemplates.length; i += 2)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final t in [siteTemplates[i], if (i + 1 < siteTemplates.length) siteTemplates[i + 1]]) ...[
              if (t != siteTemplates[i]) const SizedBox(width: 12),
              Expanded(
                child: Tap(
                  scale: 0.97,
                  onTap: () {
                    site.templateId = t.id;
                    site.accent = null;
                    store.saveSite();
                  },
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: site.templateId == t.id ? C.accent : Colors.transparent, width: 2.5)),
                      child: StorefrontThumb(site: StoreSite(mode: 'built', name: site.name, templateId: t.id, products: site.products), height: 250),
                    ),
                    const SizedBox(height: 5),
                    AutoText(t.name(fa), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: C.ink)),
                    AutoText(t.forWho(fa), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: C.sub)),
                  ]),
                ),
              ),
            ],
          ]),
        ),
    ]);
  }
}

// ═══════════════════════════ Discounts ═══════════════════════════

class DiscountsScreen extends StatelessWidget {
  const DiscountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final site = store.site;
    if (site == null) return const Scaffold();
    final fa = store.isFa;
    return SettingsPage(title: context.tr('کد تخفیف', 'Discount codes'), children: [
      SGroup(
        footer: context.tr('مشتری کد رو موقع خرید وارد می‌کنه.', 'Customers enter the code at checkout.'),
        children: [
          for (final d in site.discounts)
            STile(
              icon: Icons.local_offer_rounded,
              color: d.usable ? _pink : _gray,
              title: d.code,
              subtitle: [
                d.percent > 0 ? (fa ? '٪${faDigits('${d.percent}')}' : '${d.percent}%') : money(d.amount, fa),
                if (d.maxUses > 0) context.tr('${num2(d.used, true)} از ${num2(d.maxUses, true)}', '${d.used} of ${d.maxUses}'),
                if (d.expires != null) (d.expired ? context.tr('منقضی شده', 'Expired') : context.tr('تا ${jalaliLabel(d.expires!)}', 'until ${englishDayLabel(d.expires!)}')),
              ].join(' · '),
              trailing: GestureDetector(
                onTap: () {
                  d.active = !d.active;
                  store.saveSite();
                },
                child: OiSwitch(value: d.active),
              ),
              onTap: () => _edit(context, d),
            ),
          STile(icon: Icons.add_rounded, color: _blue, title: context.tr('کد جدید', 'New code'), onTap: () => _edit(context, null)),
        ],
      ),
    ]);
  }

  Future<void> _edit(BuildContext context, DiscountCode? d) async {
    final store = AppScope.read(context);
    final site = store.site;
    if (site == null) return;
    final code = TextEditingController(text: d?.code ?? '');
    final value = TextEditingController(text: d == null ? '' : '${d.percent > 0 ? d.percent : d.amount}');
    final uses = TextEditingController(text: d == null || d.maxUses == 0 ? '' : '${d.maxUses}');
    var percent = d == null || d.percent > 0;
    var days = 0;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.settingsBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
          child: SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AutoText(d == null ? context.tr('کد تخفیف جدید', 'New discount code') : context.tr('ویرایش کد', 'Edit code'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: C.ink)),
              const SizedBox(height: 14),
              _Field(controller: code, label: context.tr('کد (مثلاً YALDA20)', 'Code (e.g. YALDA20)'), ltr: true),
              const SizedBox(height: 10),
              CupertinoSlidingSegmentedControl<bool>(
                groupValue: percent,
                onValueChanged: (v) => setS(() => percent = v ?? true),
                children: {
                  true: Padding(padding: const EdgeInsets.all(6), child: AutoText(context.tr('درصدی', 'Percent'))),
                  false: Padding(padding: const EdgeInsets.all(6), child: AutoText(context.tr('مبلغ ثابت', 'Fixed amount'))),
                },
              ),
              const SizedBox(height: 10),
              _Field(controller: value, label: percent ? context.tr('درصد', 'Percent') : context.tr('مبلغ (تومان)', 'Amount (toman)'), ltr: true),
              const SizedBox(height: 10),
              _Field(controller: uses, label: context.tr('حداکثر تعداد استفاده (خالی = نامحدود)', 'Max uses (empty = unlimited)'), ltr: true),
              const SizedBox(height: 10),
              Wrap(spacing: 8, children: [
                for (final x in [0, 3, 7, 30])
                  ChoiceChip(
                    label: Text(x == 0 ? context.tr('بدون انقضا', 'No expiry') : context.tr('${num2(x, true)} روز', '$x days')),
                    selected: days == x,
                    onSelected: (_) => setS(() => days = x),
                  ),
              ]),
              const SizedBox(height: 16),
              PrimaryButton(label: context.tr('ذخیره', 'Save'), onTap: () => Navigator.of(ctx).pop(true)),
              if (d != null)
                TextButton(
                  onPressed: () {
                    site.discounts.remove(d);
                    store.saveSite();
                    Navigator.of(ctx).pop(false);
                  },
                  child: AutoText(context.tr('حذف کد', 'Delete code'), style: TextStyle(color: C.red)),
                ),
            ]),
          ),
        ),
      ),
    );
    if (ok != true) return;
    final c = code.text.trim().toUpperCase();
    final v = parseMoney(value.text);
    if (c.isEmpty || v <= 0) return;
    final target = d ?? DiscountCode(code: c);
    target.code = c;
    target.percent = percent ? v.clamp(1, 100) : 0;
    target.amount = percent ? 0 : v;
    target.maxUses = parseMoney(uses.text);
    if (days > 0) target.expires = DateTime.now().add(Duration(days: days));
    if (d == null) site.discounts.insert(0, target);
    store.saveSite();
  }
}

// ═══════════════════════════ Payment / shipping / domain ═══════════════════════════

class StorePaymentScreen extends StatelessWidget {
  const StorePaymentScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final site = store.site;
    if (site == null) return const Scaffold();
    final s = store.settings;
    const gateways = [('', 'بدون درگاه', 'No gateway'), ('zarinpal', 'زرین‌پال', 'ZarinPal'), ('idpay', 'آیدی‌پی', 'IDPay'), ('payir', 'پی', 'Pay.ir')];
    return SettingsPage(title: context.tr('پرداخت', 'Payment'), children: [
      SGroup(
        header: context.tr('کارت‌به‌کارت', 'Card to card'),
        footer: context.tr(
          'مشتری مبلغ رو کارت‌به‌کارت می‌کنه و عکس رسید رو آپلود می‌کنه؛ سفارش با رسید توی اینزو برات میاد و تو تأیید یا رد می‌کنی.',
          'The customer transfers the amount and uploads the receipt; the order arrives in Inzo with it and you approve or reject.',
        ),
        children: [
          SSwitch(icon: Icons.credit_card_rounded, color: _blue, title: context.tr('کارت‌به‌کارت با رسید', 'Card transfer with receipt'), value: site.cardToCard, onChanged: (v) {
            site.cardToCard = v;
            store.saveSite();
          }),
          if (site.cardToCard)
            STile(
              icon: Icons.account_balance_wallet_rounded,
              color: _gray,
              title: s.cardHolder,
              subtitle: s.cardNumber.replaceAllMapped(RegExp(r'.{4}'), (m) => '${m[0]} ').trim(),
            ),
        ],
      ),
      SGroup(
        header: context.tr('درگاه پرداخت', 'Payment gateway'),
        footer: context.tr(
          'درگاه رو خودت از شرکت درگاه می‌گیری (معمولاً با دامنه‌ی خودت و اینماد). فقط شناسه‌ی پذیرنده رو اینجا بزن.',
          'You get the gateway from the provider yourself (usually needs your own domain and eNamad). Just enter the merchant ID here.',
        ),
        children: [
          for (final g in gateways)
            STile(
              icon: g.$1.isEmpty ? Icons.block_rounded : Icons.account_balance_rounded,
              color: g.$1.isEmpty ? _gray : _green,
              title: context.tr(g.$2, g.$3),
              trailing: site.gateway == g.$1 ? Icon(Icons.check_rounded, color: C.accent) : const SizedBox(width: 24),
              onTap: () {
                site.gateway = g.$1;
                store.saveSite();
              },
            ),
          if (site.gateway.isNotEmpty)
            SField(label: context.tr('شناسه‌ی پذیرنده (Merchant ID)', 'Merchant ID'), initial: site.gatewayMerchant, ltr: true, onChanged: (v) {
              site.gatewayMerchant = v.trim();
              store.saveSite();
            }),
        ],
      ),
      SGroup(
        footer: context.tr('ریسک داره: ممکنه مشتری سفارش رو تحویل نگیره.', 'Risky: a customer may refuse the delivery.'),
        children: [
          SSwitch(icon: Icons.handshake_rounded, color: _orange, title: context.tr('پرداخت در محل', 'Cash on delivery'), value: site.cashOnDelivery, onChanged: (v) {
            site.cashOnDelivery = v;
            store.saveSite();
          }),
        ],
      ),
    ]);
  }
}

class StoreShippingScreen extends StatelessWidget {
  const StoreShippingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final site = store.site;
    if (site == null) return const Scaffold();
    final fa = store.isFa;
    return SettingsPage(title: context.tr('ارسال', 'Shipping'), children: [
      for (final m in site.shipping)
        SGroup(children: [
          SSwitch(
            icon: Icons.local_shipping_rounded,
            color: m.enabled ? _teal : _gray,
            title: m.name,
            subtitle: m.days,
            value: m.enabled,
            onChanged: (v) {
              m.enabled = v;
              store.saveSite();
            },
          ),
          if (m.enabled) ...[
            SField(
              label: context.tr('هزینه برای شهرهای دیگه (تومان)', 'Price for other cities (toman)'),
              initial: m.price > 0 ? '${m.price}' : '',
              keyboard: TextInputType.number,
              ltr: true,
              onChanged: (v) {
                m.price = parseMoney(v);
                store.saveSite();
              },
            ),
            SField(
              label: context.tr('هزینه داخل شهر خودم (خالی = همون)', 'Price in my own city (empty = same)'),
              initial: m.cityPrice >= 0 ? '${m.cityPrice}' : '',
              keyboard: TextInputType.number,
              ltr: true,
              onChanged: (v) {
                m.cityPrice = v.trim().isEmpty ? -1 : parseMoney(v);
                store.saveSite();
              },
            ),
          ],
        ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
        child: AutoText(
          context.tr('مشتری موقع خرید شهرش رو انتخاب می‌کنه و هزینه‌ی ارسال خودکار حساب می‌شه.', 'Customers pick their city at checkout and shipping is added automatically.'),
          style: TextStyle(fontSize: 13, color: C.sub, height: 1.5),
        ),
      ),
      if (fa) const SizedBox(height: 4),
    ]);
  }
}

class DomainScreen extends StatefulWidget {
  const DomainScreen({super.key});

  @override
  State<DomainScreen> createState() => _DomainScreenState();
}

class _DomainScreenState extends State<DomainScreen> {
  late final TextEditingController _sub;
  late final TextEditingController _domain;

  @override
  void initState() {
    super.initState();
    final site = AppScope.read(context).site;
    _sub = TextEditingController(text: site?.subdomain ?? '');
    _domain = TextEditingController(text: site?.customDomain ?? '');
  }

  @override
  void dispose() {
    _sub.dispose();
    _domain.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final site = store.site;
    if (site == null) return const Scaffold();
    final fa = store.isFa;
    final err = subdomainError(_sub.text, fa);
    return SettingsPage(title: context.tr('دامنه', 'Domain'), children: [
      SGroup(
        header: context.tr('آدرس رایگان اینزو', 'Free Inzo address'),
        footer: err,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Row(children: [
                Expanded(
                  child: TextField(textDirection: fieldDir(),
                    controller: _sub,
                    autocorrect: false,
                    textAlign: TextAlign.right,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9-]')), _LowerCase()],
                    onChanged: (v) {
                      setState(() {});
                      if (subdomainError(v, fa) == null) {
                        site.subdomain = v;
                        store.saveSite();
                      }
                    },
                    style: TextStyle(fontFamily: 'Poppins', fontSize: 16, color: C.ink),
                    decoration: const InputDecoration(border: InputBorder.none),
                  ),
                ),
                Text('.inzoshop.ir', style: TextStyle(fontFamily: 'Poppins', fontSize: 15, color: C.sub)),
              ]),
            ),
          ),
        ],
      ),
      SGroup(
        header: context.tr('دامنه‌ی خودت', 'Your own domain'),
        footer: context.tr(
          'توی پنل دامنه‌ت یه رکورد CNAME بساز که به inzoshop.ir اشاره کنه، دامنه رو اینجا بنویس و «به‌روزرسانی سایت» رو بزن، بعد از «پشتیبانی» به ما خبر بده تا روی سرور وصلش کنیم (گواهی SSL رایگانه). برای اینماد و درگاه پرداخت، دامنه‌ی خودت لازمه.',
          'In your domain panel add a CNAME record pointing to inzoshop.ir, type the domain here and tap “Update the site”, then tell us in Support so we connect it on the server (SSL is free). eNamad and a payment gateway need your own domain.',
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: TextField(
              controller: _domain,
              autocorrect: false,
              textDirection: TextDirection.ltr,
              onChanged: (v) {
                site.customDomain = v.trim().toLowerCase().replaceFirst(RegExp(r'^https?://'), '').replaceAll('/', '');
                store.saveSite();
              },
              style: TextStyle(fontFamily: 'Poppins', fontSize: 16, color: C.ink),
              decoration: InputDecoration(border: InputBorder.none, hintText: 'myshop.ir', hintStyle: TextStyle(color: C.sub3, fontFamily: 'Poppins')),
            ),
          ),
        ],
      ),
      SGroup(
        header: context.tr('اینماد', 'eNamad'),
        footer: context.tr('کدی که سایت اینماد بهت می‌ده رو اینجا بذار؛ نشانش توی پایین سایت میاد.', 'Paste the code eNamad gives you; the badge shows in the site footer.'),
        children: [
          SField(label: context.tr('کد نشان اینماد', 'eNamad badge code'), initial: site.enamadCode, ltr: true, lines: 2, onChanged: (v) {
            site.enamadCode = v.trim();
            store.saveSite();
          }),
        ],
      ),
      // 15 (17-12): the pages eNamad asks for; they show as links at the bottom of the site
      SGroup(
        header: context.tr('صفحه‌های سایت', 'Site pages'),
        footer: context.tr('«درباره‌ی ما»، «تماس با ما» و «قوانین فروشگاه» پایین سایت لینک می‌شن (اینماد این‌ها رو می‌خواد). خالی بمونه، صفحه‌اش نمیاد. بعدش «به‌روزرسانی سایت» رو بزن.',
            'About, Contact and Store rules are linked at the bottom of the site (eNamad asks for them). Empty = no page. Then tap “Update the site”.'),
        children: [
          SField(label: context.tr('درباره‌ی ما', 'About us'), initial: site.aboutText, lines: 4, onChanged: (v) {
            site.aboutText = v.trim();
            store.saveSite();
          }),
          SField(label: context.tr('تلفن', 'Phone'), initial: site.contactPhone, ltr: true, keyboard: TextInputType.phone, onChanged: (v) {
            site.contactPhone = v.trim();
            store.saveSite();
          }),
          SField(label: context.tr('ایمیل', 'Email'), initial: site.contactEmail, ltr: true, keyboard: TextInputType.emailAddress, onChanged: (v) {
            site.contactEmail = v.trim();
            store.saveSite();
          }),
          SField(label: context.tr('آدرس', 'Address'), initial: site.contactAddress, lines: 2, onChanged: (v) {
            site.contactAddress = v.trim();
            store.saveSite();
          }),
          SField(label: context.tr('قوانین فروشگاه (ارسال، مرجوعی، ضمانت)', 'Store rules (shipping, returns, warranty)'), initial: site.rulesText, lines: 6, onChanged: (v) {
            site.rulesText = v.trim();
            store.saveSite();
          }),
        ],
      ),
      SGroup(
        header: context.tr('خبر دادن به مشتری', 'Telling the customer'),
        footer: context.tr('مشتری می‌تونه از لینک «پیگیری سفارش» پایین سایت، با کد سفارش و شماره‌اش ببینه سفارشش کجاست (وضعیتی که تو اینجا عوض می‌کنی و کد رهگیری پست). با روشن کردن پیامک، کد سفارش براش پیامک هم می‌شه.',
            'Customers can see where their order is from “Track order” at the bottom of the site (with the order code and their phone): the state you set here and the post tracking code. With SMS on, the order code is also sent by SMS.'),
        children: [
          SSwitch(icon: CupertinoIcons.chat_bubble_text_fill, color: const Color(0xFF34C759), title: context.tr('پیامک کد سفارش به مشتری', 'SMS the order code'), value: site.smsOrder, onChanged: (v) {
            setState(() => site.smsOrder = v);
            store.saveSite();
          }),
        ],
      ),
    ]);
  }
}

// ═══════════════════════════ Connect an existing site (WooCommerce) ═══════════════════════════

class Woo {
  Woo(this.site);
  final StoreSite site;

  Future<dynamic> call(String method, String path, {Map<String, dynamic>? body}) async {
    final base = site.wooUrl.endsWith('/') ? site.wooUrl.substring(0, site.wooUrl.length - 1) : site.wooUrl;
    final uri = Uri.parse('$base/wp-json/wc/v3/$path');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.openUrl(method, uri);
      req.headers.set(HttpHeaders.authorizationHeader, 'Basic ${base64Encode(utf8.encode('${site.wooKey}:${site.wooSecret}'))}');
      req.headers.contentType = ContentType.json;
      if (body != null) req.write(jsonEncode(body));
      final res = await req.close().timeout(const Duration(seconds: 25));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode >= 300) throw 'HTTP ${res.statusCode}';
      return jsonDecode(text);
    } finally {
      client.close();
    }
  }
}

class ConnectSiteScreen extends StatefulWidget {
  const ConnectSiteScreen({super.key});

  @override
  State<ConnectSiteScreen> createState() => _ConnectSiteScreenState();
}

class _ConnectSiteScreenState extends State<ConnectSiteScreen> {
  final _url = TextEditingController();
  final _key = TextEditingController();
  final _secret = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    var url = _url.text.trim();
    if (url.isEmpty || _key.text.trim().isEmpty || _secret.text.trim().isEmpty) return;
    if (!url.startsWith('http')) url = 'https://$url';
    setState(() {
      _busy = true;
      _error = null;
    });
    final site = StoreSite(mode: 'connected')
      ..wooUrl = url
      ..wooKey = _key.text.trim()
      ..wooSecret = _secret.text.trim();
    try {
      final list = await Woo(site).call('GET', 'products?per_page=100');
      site.wooProducts = (list as List).length;
      if (!mounted) return;
      final store = AppScope.read(context);
      store.site = site;
      store.saveSite();
      Navigator.of(context).pop();
      toast(context, context.tr('سایتت وصل شد.', 'Your site is connected.'));
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = context.tr('وصل نشد. آدرس و کلیدها رو چک کن (کلید باید دسترسی خواندن/نوشتن داشته باشه).', 'Could not connect. Check the address and keys (the key needs read/write access).');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.settingsBg,
        body: SafeArea(
          child: Column(children: [
            BackHeader(title: context.tr('وصل کردن سایت', 'Connect a site')),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 20), children: [
                AutoText(context.tr('سایت ووکامرسی (وردپرس)', 'WooCommerce (WordPress) site'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: C.ink)),
                const SizedBox(height: 6),
                AutoText(
                  context.tr(
                    'توی پیشخوان وردپرس: ووکامرس ← تنظیمات ← پیشرفته ← REST API ← افزودن کلید، با دسترسی «خواندن/نوشتن». کلید و رمز رو اینجا بزن.',
                    'In WordPress: WooCommerce → Settings → Advanced → REST API → Add key, with Read/Write access. Paste the key and secret here.',
                  ),
                  style: TextStyle(fontSize: 14, color: C.sub, height: 1.7),
                ),
                const SizedBox(height: 16),
                _Field(controller: _url, label: context.tr('آدرس سایت', 'Site address'), ltr: true),
                const SizedBox(height: 10),
                _Field(controller: _key, label: 'Consumer key', ltr: true),
                const SizedBox(height: 10),
                _Field(controller: _secret, label: 'Consumer secret', ltr: true),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: AutoText(_error!, style: TextStyle(color: C.red, fontSize: 13))),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: _busy
                  ? const SizedBox(height: 50, child: Center(child: CupertinoActivityIndicator()))
                  : PrimaryButton(label: context.tr('وصل کن', 'Connect'), onTap: _connect),
            ),
          ]),
        ),
      );
}

class WooProductsScreen extends StatefulWidget {
  const WooProductsScreen({super.key});

  @override
  State<WooProductsScreen> createState() => _WooProductsScreenState();
}

class _WooProductsScreenState extends State<WooProductsScreen> {
  List<Map<String, dynamic>>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final store = AppScope.read(context);
    final site = store.site;
    if (site == null) return;
    try {
      final list = await Woo(site).call('GET', 'products?per_page=100');
      final items = (list as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      site.wooProducts = items.length;
      store.saveSite();
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = context.tr('بارگذاری نشد. اینترنت یا کلیدها رو چک کن.', 'Could not load. Check the connection or keys.'));
    }
  }

  Future<void> _edit(Map<String, dynamic> p) async {
    final store = AppScope.read(context);
    final site = store.site;
    if (site == null) return;
    final price = TextEditingController(text: '${p['regular_price'] ?? ''}');
    final stock = TextEditingController(text: '${p['stock_quantity'] ?? ''}');
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.settingsBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
        child: SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText('${p['name']}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.ink)),
            const SizedBox(height: 14),
            _Field(controller: price, label: context.tr('قیمت', 'Price'), money: true),
            const SizedBox(height: 10),
            _Field(controller: stock, label: context.tr('موجودی', 'Stock'), ltr: true),
            const SizedBox(height: 16),
            PrimaryButton(label: context.tr('ذخیره روی سایت', 'Save to site'), onTap: () => Navigator.of(ctx).pop(true)),
          ]),
        ),
      ),
    );
    if (ok != true) return;
    final body = <String, dynamic>{'regular_price': '${parseMoney(price.text)}'};
    if (stock.text.trim().isNotEmpty) {
      body['manage_stock'] = true;
      body['stock_quantity'] = parseMoney(stock.text);
    }
    try {
      final updated = await Woo(site).call('PUT', 'products/${p['id']}', body: body);
      final i = _items?.indexWhere((x) => x['id'] == p['id']) ?? -1;
      if (i >= 0 && mounted) setState(() => _items![i] = Map<String, dynamic>.from(updated as Map));
      if (mounted) toast(context, context.tr('ذخیره شد', 'Saved'));
    } catch (_) {
      if (mounted) toast(context, context.tr('ذخیره نشد', 'Could not save'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: context.tr('محصولات سایت', 'Site products')),
          Expanded(
            child: _error != null
                ? EmptyState(icon: Icons.cloud_off_rounded, title: context.tr('مشکل در اتصال', 'Connection problem'), body: _error!)
                : items == null
                    ? ListView(children: [for (var i = 0; i < 8; i++) const SkeletonRow()])
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
                        itemCount: items.length,
                        itemBuilder: (_, i) {
                          final p = items[i];
                          final img = ((p['images'] as List?)?.isNotEmpty ?? false) ? ((p['images'] as List).first as Map)['src']?.toString() : null;
                          final st = p['stock_quantity'];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Tap(
                              scale: 0.98,
                              onTap: () => _edit(p),
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: squircle(color: C.card, radius: 16),
                                child: Row(children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: SizedBox(
                                      width: 56,
                                      height: 56,
                                      child: img == null
                                          ? Container(color: C.field)
                                          : Image.network(img, fit: BoxFit.cover, cacheWidth: 160, errorBuilder: (_, __, ___) => Container(color: C.field)),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      AutoText('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
                                      AutoText(
                                        '${money(parseMoney('${p['price'] ?? 0}'), context.isFa)}${st == null ? '' : ' · ${context.tr('موجودی', 'stock')} ${num2((st as num).toInt(), context.isFa)}'}',
                                        style: TextStyle(fontSize: 13, color: C.sub),
                                      ),
                                    ]),
                                  ),
                                ]),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ]),
      ),
    );
  }
}

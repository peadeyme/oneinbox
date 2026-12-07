import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:ogg_opus_player/ogg_opus_player.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../distribution.dart' show Links;
import '../media/voice_engine.dart';
import '../media_widgets.dart' show micPermission, audioForRecording, audioForPlayback, mediaEdge;
import '../net/net.dart';
import '../server.dart' show ApiError;
import '../store/site.dart' show SiteProduct;
import '../theme.dart';
import '../widgets.dart';

/// Wires Inzo to Inzo to the shop's products and starts it (business accounts).
void startNet(AppState store) {
  if (store.account == null || store.settings.personal || store.isDemo) return;
  InzoNet.I.myProducts = () => {for (final p in store.products) p.id: (p.name, p.price)};
  InzoNet.I.onPrice = (id, price, wholesale) {
    final p = store.productById(id);
    if (p == null) return;
    p.price = price;
    p.cost = wholesale;
    store.saveProduct(p);
  };
  unawaited(InzoNet.I.start());
}

Future<void> openNet(BuildContext context) => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const NetHomeScreen()));

Future<void> openNetChat(BuildContext context, int linkId) => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => NetChatScreen(linkId: linkId)));

/// The little «اینزو» tag on a shop-to-shop chat.
class NetTag extends StatelessWidget {
  const NetTag({super.key, this.small = false});
  final bool small;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: small ? 5 : 7, vertical: small ? 1 : 2),
        decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(6)),
        child: Text(context.tr('اینزو', 'Inzo'), style: TextStyle(fontSize: small ? 9.5 : 11, fontWeight: FontWeight.w800, color: C.accent)),
      );
}

class NetAvatar extends StatelessWidget {
  const NetAvatar({super.key, required this.shop, this.size = 46});
  final NetShop shop;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = shop.title.trim().isNotEmpty ? shop.title.trim() : shop.handle;
    final letter = t.isEmpty ? '؟' : String.fromCharCodes(t.runes.take(1));
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: [C.accent, C.accent.withValues(alpha: 0.6)], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: Text(letter, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.4)),
    );
  }
}

/// A shop-to-shop chat in the chat list (All tab), by the time of its last message.
class NetRow extends StatelessWidget {
  const NetRow({super.key, required this.link});
  final NetLink link;

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final l = link;
    final last = InzoNet.I.last(l.id);
    final preview = l.incoming
        ? context.tr('درخواست ارتباط — بزن تا جواب بدی', 'Wants to connect — tap to answer')
        : l.blocked
            ? context.tr('ارتباط بسته شده', 'Blocked')
            : last == null
                ? context.tr('وصل شدید؛ اولین پیام رو بفرست', 'Connected — say hello')
                : '${last.mine ? context.tr('شما: ', 'You: ') : ''}${InzoNet.preview(last)}'.replaceAll('\n', ' ');
    final unread = l.incoming ? 1 : l.unread;
    final at = last?.at ?? l.at;
    return Tap(
      scale: 0.99,
      onTap: () => openNetChat(context, l.id),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 12),
        child: Row(children: [
          NetAvatar(shop: l.peer),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              height: 58,
              padding: const EdgeInsetsDirectional.only(end: 14),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.rowLine, width: 0.5))),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Flexible(child: AutoText(l.peer.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: C.ink))),
                  const SizedBox(width: 6),
                  const NetTag(small: true),
                  const Spacer(),
                  AutoText(listTime(at, fa), style: TextStyle(fontSize: 12, color: unread > 0 ? C.accent : C.sub)),
                ]),
                const SizedBox(height: 3),
                SizedBox(
                  height: 20,
                  child: Row(children: [
                    Expanded(
                      child: AutoText(preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: Directionality.of(context) == TextDirection.rtl ? TextAlign.right : TextAlign.left,
                          style: TextStyle(fontSize: 14, height: 1.3, color: l.incoming ? C.accent : C.preview)),
                    ),
                    if (unread > 0) ...[const SizedBox(width: 8), UnreadBadge(count: unread)],
                  ]),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

String _seenText(NetShop s, bool fa) {
  final t = s.seen;
  if (t == null) return '';
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 3) return fa ? 'آنلاین' : 'online';
  if (d.inMinutes < 60) return fa ? 'آخرین بازدید ${faDigits('${d.inMinutes}')} دقیقه پیش' : 'last seen ${d.inMinutes} min ago';
  return fa ? 'آخرین بازدید ${listTime(t, fa)}' : 'last seen ${listTime(t, fa)}';
}

Future<void> _shareInvite(BuildContext context) async {
  final me = InzoNet.I.me;
  if (me == null) return;
  final text = context.tr(
    'سلام! فروشگاه «${me.title}» رو تو اینزو اضافه کن تا راحت با هم کار کنیم — شناسه‌م: @${me.handle}\nاینزو رو از اینجا بگیر: ${Links.site}',
    'Hi! Add «${me.title}» on Inzo so we can work together — my ID: @${me.handle}\nGet Inzo: ${Links.site}',
  );
  await SharePlus.instance.share(ShareParams(text: text));
}

// ───────────────────────── the hub ─────────────────────────

class NetHomeScreen extends StatefulWidget {
  const NetHomeScreen({super.key});

  @override
  State<NetHomeScreen> createState() => _NetHomeScreenState();
}

class _NetHomeScreenState extends State<NetHomeScreen> {
  final _q = TextEditingController();
  List<NetShop>? _found;
  bool _searching = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    InzoNet.I.addListener(_changed);
    unawaited(InzoNet.I.loadMe().then((_) => InzoNet.I.sync()));
    unawaited(_search(''));
  }

  @override
  void dispose() {
    InzoNet.I.removeListener(_changed);
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _search(String q) async {
    setState(() => _searching = true);
    try {
      final l = await InzoNet.I.find(q.trim());
      if (mounted && _q.text.trim() == q.trim()) setState(() => _found = l);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _ask(NetShop s) async {
    if (InzoNet.I.me == null) {
      await _editProfile();
      if (InzoNet.I.me == null) return;
    }
    if (!mounted) return;
    final note = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            NetAvatar(shop: s, size: 44),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(s.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: C.ink)),
                Text('@${s.handle}', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 13, color: C.sub)),
              ]),
            ),
          ]),
          if (s.bio.isNotEmpty) ...[const SizedBox(height: 10), AutoText(s.bio, style: TextStyle(fontSize: 13.5, color: C.sub2, height: 1.6))],
          const SizedBox(height: 14),
          TextField(
            controller: note,
            maxLength: 200,
            textDirection: TextDirection.rtl,
            decoration: InputDecoration(hintText: ctx.tr('یه پیام کوتاه (اختیاری)', 'A short note (optional)'), filled: true, fillColor: C.field, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)),
          ),
          const SizedBox(height: 8),
          PrimaryButton(label: ctx.tr('درخواست ارتباط', 'Ask to connect'), icon: Icons.handshake_outlined, onTap: () => Navigator.of(ctx).pop(true)),
        ]),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final l = await InzoNet.I.request(s.handle, note: note.text.trim());
      if (!mounted) return;
      toast(context, l.accepted ? context.tr('وصل شدید', 'Connected') : context.tr('درخواست رفت؛ وقتی قبول کنه خبرت می‌کنیم', 'Request sent — we’ll tell you when they accept'));
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  Future<void> _editProfile() => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const NetProfileScreen()));

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final me = InzoNet.I.me;
    final incoming = InzoNet.I.links.where((l) => l.incoming).toList();
    final outgoing = InzoNet.I.links.where((l) => l.outgoing).toList();
    final chats = InzoNet.I.links.where((l) => l.accepted).toList()..sort((a, b) => (InzoNet.I.last(b.id)?.at ?? b.at).compareTo(InzoNet.I.last(a.id)?.at ?? a.at));
    final linked = {for (final l in InzoNet.I.links) l.peer.id};
    final found = (_found ?? const <NetShop>[]).where((s) => !linked.contains(s.id)).toList();
    return Scaffold(
      appBar: AppBar(
        title: Row(mainAxisSize: MainAxisSize.min, children: [AutoText(context.tr('اینزو به اینزو', 'Inzo to Inzo')), const SizedBox(width: 6), const NetTag()]),
        actions: [if (me != null) IconButton(onPressed: () => _shareInvite(context), icon: const Icon(Icons.ios_share_rounded), tooltip: context.tr('دعوت', 'Invite'))],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
        // my ID
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(20)),
          child: me == null
              ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  AutoText(context.tr('با فروشگاه‌های دیگه مستقیم کار کن', 'Work directly with other shops'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: C.ink)),
                  const SizedBox(height: 6),
                  AutoText(
                      context.tr('یه شناسه‌ی اینزو برای فروشگاهت بساز (مثل @modashop). بقیه با شناسه پیدات می‌کنن، نه شماره‌ت. چت، عکس، ویس، کارت محصول و کاتالوگ؛ عمده‌فروش و خرده‌فروش.',
                          'Make an Inzo ID for your shop (like @modashop). Others find you by it, never by your number. Chat, photos, voice, product cards and catalogs — for wholesalers and retailers.'),
                      style: TextStyle(fontSize: 13.5, color: C.sub2, height: 1.65)),
                  const SizedBox(height: 12),
                  PrimaryButton(label: context.tr('ساخت شناسه‌ی اینزو', 'Make my Inzo ID'), icon: Icons.alternate_email_rounded, onTap: _editProfile),
                ])
              : Row(children: [
                  NetAvatar(shop: me, size: 48),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      AutoText(me.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: C.ink)),
                      const SizedBox(height: 2),
                      Text('@${me.handle}', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 14, color: C.accent, fontWeight: FontWeight.w700)),
                      AutoText(me.listed ? context.tr('توی فهرست فروشگاه‌ها پیدا می‌شی', 'Shown in the shop directory') : context.tr('فقط با شناسه پیدا می‌شی', 'Found only by your ID'),
                          style: TextStyle(fontSize: 12, color: C.sub)),
                    ]),
                  ),
                  IconButton(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: '@${me.handle}'));
                      toast(context, context.tr('شناسه کپی شد', 'ID copied'));
                    },
                    icon: Icon(Icons.copy_rounded, color: C.accent, size: 20),
                  ),
                  IconButton(onPressed: _editProfile, icon: Icon(Icons.edit_outlined, color: C.accent, size: 20)),
                ]),
        ),
        if (InzoNet.I.limit.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: C.redBg, borderRadius: BorderRadius.circular(14)),
            child: AutoText(InzoNet.I.limit, style: TextStyle(color: C.red, fontSize: 13, height: 1.6)),
          ),
        ],
        if (incoming.isNotEmpty) ...[
          _head(context.tr('درخواست‌ها', 'Requests')),
          for (final l in incoming) _request(l),
        ],
        if (chats.isNotEmpty) ...[
          _head(context.tr('فروشگاه‌های وصل', 'Connected shops')),
          for (final l in chats)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: NetAvatar(shop: l.peer, size: 42),
              title: AutoText(l.peer.title, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('@${l.peer.handle}', textDirection: TextDirection.ltr, textAlign: fa ? TextAlign.right : TextAlign.left, style: TextStyle(color: C.sub, fontSize: 12.5)),
              trailing: l.unread > 0 ? UnreadBadge(count: l.unread) : Icon(Icons.chevron_left_rounded, color: C.sub3),
              onTap: () => openNetChat(context, l.id),
            ),
        ],
        if (outgoing.isNotEmpty) ...[
          _head(context.tr('منتظر جواب', 'Waiting for an answer')),
          for (final l in outgoing)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: NetAvatar(shop: l.peer, size: 42),
              title: AutoText(l.peer.title, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: AutoText(context.tr('درخواستت رفته', 'Request sent'), style: TextStyle(color: C.sub, fontSize: 12.5)),
            ),
        ],
        _head(context.tr('پیدا کردن فروشگاه', 'Find a shop')),
        TextField(
          controller: _q,
          textDirection: TextDirection.rtl,
          onChanged: (v) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 400), () => _search(v));
            setState(() {});
          },
          decoration: InputDecoration(
            hintText: context.tr('@شناسه، اسم یا شهر', '@id, name or city'),
            prefixIcon: Icon(Icons.search_rounded, color: C.sub),
            suffixIcon: _searching ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))) : null,
            filled: true,
            fillColor: C.field,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          ),
        ),
        const SizedBox(height: 6),
        if (_found != null && found.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: AutoText(
              _q.text.trim().isEmpty ? context.tr('هنوز فروشگاهی توی فهرست نیست. با «دعوت» بالا، فروشگاه‌هایی که می‌شناسی رو بیار.', 'No shops in the directory yet — invite the ones you know.') : context.tr('پیدا نشد. شناسه رو کامل بنویس (مثل @modashop).', 'Not found — type the full ID (like @modashop).'),
              textAlign: TextAlign.center,
              style: TextStyle(color: C.sub, fontSize: 13, height: 1.6),
            ),
          ),
        for (final s in found)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: NetAvatar(shop: s, size: 42),
            title: Row(children: [
              Flexible(child: AutoText(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
              if (s.wholesale) ...[const SizedBox(width: 6), _chip(context.tr('عمده', 'Wholesale'))],
            ]),
            subtitle: AutoText(['@${s.handle}', if (s.city.isNotEmpty) s.city, if (s.bio.isNotEmpty) s.bio].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: C.sub, fontSize: 12.5)),
            trailing: TextButton(onPressed: () => _ask(s), child: AutoText(context.tr('ارتباط', 'Connect'))),
          ),
        const SizedBox(height: 20),
        // the how and why lives in the site's rules; here, one line
        Center(
          child: TextButton.icon(
            onPressed: () => launchUrl(Uri.parse('${Links.legal('rules', fa)}#inzo-to-inzo'), mode: LaunchMode.externalApplication),
            icon: Icon(Icons.lock_outline_rounded, size: 15, color: C.sub),
            label: AutoText(context.tr('پیام‌ها رمزنگاری می‌شن · قوانین', 'Messages are encrypted · Rules'), style: TextStyle(fontSize: 12.5, color: C.sub)),
          ),
        ),
      ]),
    );
  }

  Widget _chip(String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: C.amberBg, borderRadius: BorderRadius.circular(6)),
        child: Text(t, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: C.amberText)),
      );

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 22, 2, 6),
        child: AutoText(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: C.sub)),
      );

  Widget _request(NetLink l) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: C.group, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            NetAvatar(shop: l.peer, size: 40),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(l.peer.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                Text('@${l.peer.handle}', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12.5, color: C.sub)),
              ]),
            ),
          ]),
          if (l.note.isNotEmpty) ...[const SizedBox(height: 8), AutoText('«${l.note}»', style: TextStyle(fontSize: 13.5, color: C.sub2, height: 1.6))],
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: PrimaryButton(label: context.tr('قبول', 'Accept'), onTap: () => _answer(l, true))),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(onPressed: () => _answer(l, false), style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)), child: AutoText(context.tr('رد', 'Decline'))),
            ),
          ]),
        ]),
      );

  Future<void> _answer(NetLink l, bool yes) async {
    try {
      await InzoNet.I.answer(l, yes);
      if (mounted && yes) unawaited(openNetChat(context, l.id));
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    }
  }
}

// ───────────────────────── my Inzo ID ─────────────────────────

class NetProfileScreen extends StatefulWidget {
  const NetProfileScreen({super.key});

  @override
  State<NetProfileScreen> createState() => _NetProfileScreenState();
}

class _NetProfileScreenState extends State<NetProfileScreen> {
  late final TextEditingController _handle, _title, _bio, _city;
  bool _listed = true;
  String _kind = 'shop';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final me = InzoNet.I.me;
    final store = AppState.current;
    _handle = TextEditingController(text: me?.handle ?? InzoNet.I.suggest);
    _title = TextEditingController(text: me?.title ?? store?.settings.shopTitle ?? '');
    _bio = TextEditingController(text: me?.bio ?? '');
    _city = TextEditingController(text: me?.city ?? '');
    _listed = me?.listed ?? true;
    _kind = me?.kind ?? 'shop';
  }

  @override
  void dispose() {
    _handle.dispose();
    _title.dispose();
    _bio.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await InzoNet.I.saveProfile(handle: _handle.text, title: _title.text.trim(), bio: _bio.text.trim(), listed: _listed, kind: _kind, city: _city.text.trim());
      unawaited(InzoNet.I.sync());
      if (mounted) Navigator.of(context).pop();
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  InputDecoration _dec(String label, {String? hint, Widget? prefix}) => InputDecoration(
        labelText: label,
        hintText: hint,
        prefix: prefix,
        filled: true,
        fillColor: C.field,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: AutoText(context.tr('شناسه‌ی اینزو', 'Inzo ID'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          controller: _handle,
          textDirection: TextDirection.ltr,
          autocorrect: false,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_.]')), LengthLimitingTextInputFormatter(30)],
          decoration: _dec(context.tr('شناسه', 'ID'), hint: 'modashop', prefix: const Text('@')),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 14),
          child: AutoText(context.tr('حروف کوچک انگلیسی، عدد، نقطه یا _ (۴ تا ۳۰). شماره‌ت هیچ‌وقت به کسی نشون داده نمی‌شه.', 'Lowercase letters, digits, dot or _ (4–30). Your number is never shown.'),
              style: TextStyle(fontSize: 12, color: C.sub, height: 1.6)),
        ),
        TextField(controller: _title, textDirection: TextDirection.rtl, maxLength: 80, decoration: _dec(context.tr('اسم فروشگاه', 'Shop name'))),
        const SizedBox(height: 4),
        TextField(controller: _bio, textDirection: TextDirection.rtl, maxLength: 300, maxLines: 3, decoration: _dec(context.tr('چی می‌فروشی؟ (اختیاری)', 'What do you sell? (optional)'))),
        const SizedBox(height: 4),
        TextField(controller: _city, textDirection: TextDirection.rtl, maxLength: 40, decoration: _dec(context.tr('شهر (اختیاری)', 'City (optional)'))),
        const SizedBox(height: 8),
        AutoText(context.tr('نوع کار', 'Business'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.sub)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          for (final k in const ['shop', 'wholesale', 'both'])
            ChoiceChip(
              selected: _kind == k,
              onSelected: (_) => setState(() => _kind = k),
              label: AutoText(switch (k) {
                'wholesale' => context.tr('عمده‌فروش', 'Wholesaler'),
                'both' => context.tr('هر دو', 'Both'),
                _ => context.tr('خرده‌فروش', 'Retailer'),
              }),
            ),
        ]),
        const SizedBox(height: 8),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: _listed,
          onChanged: (v) => setState(() => _listed = v),
          title: AutoText(context.tr('توی فهرست فروشگاه‌ها باشم', 'Show me in the shop directory')),
          subtitle: AutoText(context.tr('خاموش: فقط کسی که شناسه‌ت رو داره پیدات می‌کنه', 'Off: only people with your ID can find you'), style: TextStyle(fontSize: 12, color: C.sub)),
        ),
        const SizedBox(height: 12),
        _busy ? const Center(child: CircularProgressIndicator()) : PrimaryButton(label: context.tr('ذخیره', 'Save'), onTap: _save),
      ]),
    );
  }
}

// ───────────────────────── one chat ─────────────────────────

class NetChatScreen extends StatefulWidget {
  const NetChatScreen({super.key, required this.linkId});
  final int linkId;

  @override
  State<NetChatScreen> createState() => _NetChatScreenState();
}

class _NetChatScreenState extends State<NetChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  OggOpusRecorder? _rec;
  String? _recPath;
  DateTime? _recAt;
  Timer? _recTimer;

  NetLink? get _l => InzoNet.I.link(widget.linkId);

  @override
  void initState() {
    super.initState();
    InzoNet.I.openLink = widget.linkId;
    InzoNet.I.addListener(_changed);
    final l = _l;
    if (l != null) unawaited(InzoNet.I.markRead(l));
    unawaited(InzoNet.I.sync());
  }

  @override
  void dispose() {
    if (InzoNet.I.openLink == widget.linkId) InzoNet.I.openLink = null;
    InzoNet.I.removeListener(_changed);
    _recTimer?.cancel();
    final r = _rec;
    if (r != null) {
      unawaited(() async {
        try {
          await r.stop();
          r.dispose();
        } catch (_) {}
      }());
    }
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    final l = _l;
    if (l != null && l.unread > 0) unawaited(InzoNet.I.markRead(l));
  }

  void _err(String? e) {
    if (e != null && mounted) toast(context, e);
  }

  Future<void> _sendText() async {
    final t = _input.text.trim();
    if (t.isEmpty) return;
    HapticFeedback.lightImpact();
    _input.clear();
    setState(() {});
    _err(await InzoNet.I.send(widget.linkId, 'text', {'t': t}));
  }

  Future<void> _photo(ImageSource src) async {
    final x = await ImagePicker().pickImage(source: src, maxWidth: 1800, maxHeight: 1800, imageQuality: 82);
    if (x == null) return;
    _err(await InzoNet.I.send(widget.linkId, 'photo', {}, file: x.path));
  }

  Future<void> _attach() async {
    final store = context.store;
    final pick = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          ListTile(leading: Icon(Icons.photo_library_outlined, color: C.accent), title: AutoText(ctx.tr('عکس از گالری', 'Photo from gallery')), onTap: () => Navigator.of(ctx).pop('gallery')),
          ListTile(leading: Icon(Icons.camera_alt_outlined, color: C.accent), title: AutoText(ctx.tr('دوربین', 'Camera')), onTap: () => Navigator.of(ctx).pop('camera')),
          if (store.products.isNotEmpty) ...[
            ListTile(leading: Icon(Icons.sell_outlined, color: C.accent), title: AutoText(ctx.tr('کارت محصول', 'Product card')), onTap: () => Navigator.of(ctx).pop('product')),
            ListTile(leading: Icon(Icons.collections_bookmark_outlined, color: C.accent), title: AutoText(ctx.tr('کاتالوگ (چند محصول)', 'Catalog (several products)')), onTap: () => Navigator.of(ctx).pop('catalog')),
          ],
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted || pick == null) return;
    switch (pick) {
      case 'gallery':
        await _photo(ImageSource.gallery);
      case 'camera':
        await _photo(ImageSource.camera);
      case 'product':
        final p = await _pickProducts(single: true);
        if (p == null || p.isEmpty || !mounted) return;
        final prod = p.first;
        _err(await InzoNet.I.sendProduct(widget.linkId, _productJson(prod), photo: prod.images.isNotEmpty && File(prod.images.first).existsSync() ? prod.images.first : null));
      case 'catalog':
        final ps = await _pickProducts(single: false);
        if (ps == null || ps.isEmpty || !mounted) return;
        final items = <Map<String, dynamic>>[];
        for (final p in ps.take(40)) {
          items.add({..._productJson(p), if (p.images.isNotEmpty) 'th': await _thumb(p.images.first)});
        }
        _err(await InzoNet.I.sendCatalog(widget.linkId, items));
    }
  }

  Map<String, dynamic> _productJson(SiteProduct p) => {
        'id': p.id,
        'name': p.name,
        'price': p.price,
        if (p.description.isNotEmpty) 'desc': p.description.length > 600 ? p.description.substring(0, 600) : p.description,
        if (p.category.isNotEmpty) 'cat': p.category,
        if (p.colors.isNotEmpty) 'colors': p.colors.map((c) => c.name).toList(),
        if (p.sizes.isNotEmpty) 'sizes': p.sizes,
        'stock': p.totalStock,
      };

  /// A tiny photo for catalog rows (≈ 4 KB).
  Future<String?> _thumb(String path) async {
    try {
      final f = File(path);
      if (!f.existsSync()) return null;
      return await compute(_makeThumb, await f.readAsBytes());
    } catch (_) {
      return null;
    }
  }

  Future<List<SiteProduct>?> _pickProducts({required bool single}) => showModalBottomSheet<List<SiteProduct>>(
        context: context,
        isScrollControlled: true,
        backgroundColor: C.card,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
        builder: (ctx) => _ProductPicker(single: single),
      );

  // ── voice: tap the mic to record, tap ↑ to send, ✕ to drop ──

  Future<void> _recStart() async {
    if (_rec != null) return;
    if (!await micPermission()) {
      if (mounted) toast(context, context.tr('میکروفون در دسترس نیست', 'Microphone not available'));
      return;
    }
    if (VoiceEngine.I.playing) await VoiceEngine.I.pause();
    await audioForRecording();
    final dir = (await getTemporaryDirectory()).path;
    _recPath = '$dir/netv_${DateTime.now().millisecondsSinceEpoch}.ogg';
    try {
      _rec = OggOpusRecorder(_recPath!)..start();
    } catch (_) {
      _rec = null;
      if (mounted) toast(context, context.tr('ضبط شروع نشد', 'Couldn’t start recording'));
      return;
    }
    HapticFeedback.mediumImpact();
    _recAt = DateTime.now();
    _recTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() {});
    });
    setState(() {});
  }

  Future<void> _recStop({required bool send}) async {
    final r = _rec, path = _recPath, at = _recAt;
    _rec = null;
    _recTimer?.cancel();
    _recTimer = null;
    setState(() {});
    if (r == null || path == null) return;
    try {
      await r.stop();
      r.dispose();
    } catch (_) {}
    await audioForPlayback();
    final secs = at == null ? 0 : DateTime.now().difference(at).inMilliseconds / 1000;
    if (!send || secs < 1) {
      try {
        File(path).deleteSync();
      } catch (_) {}
      return;
    }
    _err(await InzoNet.I.send(widget.linkId, 'voice', {'dur': secs.round()}, file: path));
  }

  // ── a message's menu ──

  Future<void> _msgMenu(NetMsg m) async {
    HapticFeedback.selectionClick();
    final pick = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          if (m.text.isNotEmpty) ListTile(leading: Icon(Icons.copy_rounded, color: C.accent), title: AutoText(ctx.tr('کپی متن', 'Copy text')), onTap: () => Navigator.of(ctx).pop('copy')),
          if (m.mine && m.state == -1) ListTile(leading: Icon(Icons.refresh_rounded, color: C.accent), title: AutoText(ctx.tr('دوباره بفرست', 'Send again')), onTap: () => Navigator.of(ctx).pop('retry')),
          if (m.mine && !m.deleted) ListTile(leading: Icon(Icons.delete_outline_rounded, color: C.red), title: AutoText(ctx.tr('حذف برای هر دو', 'Delete for both'), style: TextStyle(color: C.red)), onTap: () => Navigator.of(ctx).pop('delete')),
          if (!m.mine && m.id > 0 && !m.deleted) ListTile(leading: Icon(Icons.flag_outlined, color: C.red), title: AutoText(ctx.tr('گزارش این پیام', 'Report this message'), style: TextStyle(color: C.red)), onTap: () => Navigator.of(ctx).pop('report')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted || pick == null) return;
    switch (pick) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: m.text));
        if (mounted) toast(context, context.tr('کپی شد', 'Copied'));
      case 'retry':
        _err(await InzoNet.I.retry(m));
      case 'delete':
        _err(await InzoNet.I.delete(m));
      case 'report':
        await _report(m);
    }
  }

  Future<void> _report(NetMsg m) async {
    var reason = 'spam';
    var withBefore = true;
    var block = false;
    final note = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText(ctx.tr('گزارش پیام', 'Report message'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.ink)),
            const SizedBox(height: 6),
            AutoText(ctx.tr('فقط همین پیام برای تیم اینزو باز می‌شه. به طرف مقابل گفته نمی‌شه کی گزارش داده.', 'Only this message is opened for the Inzo team. They won’t be told who reported it.'),
                style: TextStyle(fontSize: 12.5, color: C.sub, height: 1.6)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final r in const ['spam', 'scam', 'abuse', 'illegal', 'fake', 'other'])
                ChoiceChip(
                  selected: reason == r,
                  onSelected: (_) => set(() => reason = r),
                  label: AutoText(switch (r) {
                    'spam' => ctx.tr('هرزنامه', 'Spam'),
                    'scam' => ctx.tr('کلاهبرداری', 'Scam'),
                    'abuse' => ctx.tr('توهین یا مزاحمت', 'Abuse'),
                    'illegal' => ctx.tr('کالای غیرمجاز', 'Illegal goods'),
                    'fake' => ctx.tr('جعل هویت', 'Impersonation'),
                    _ => ctx.tr('چیز دیگه', 'Other'),
                  }),
                ),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: note,
              maxLength: 500,
              maxLines: 2,
              textDirection: TextDirection.rtl,
              decoration: InputDecoration(hintText: ctx.tr('توضیح (اختیاری)', 'Details (optional)'), filled: true, fillColor: C.field, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)),
            ),
            SwitchListTile.adaptive(contentPadding: EdgeInsets.zero, value: withBefore, onChanged: (v) => set(() => withBefore = v), title: AutoText(ctx.tr('۵ پیام قبلش هم بره', 'Include the 5 messages before it'))),
            SwitchListTile.adaptive(contentPadding: EdgeInsets.zero, value: block, onChanged: (v) => set(() => block = v), title: AutoText(ctx.tr('این فروشگاه رو هم ببند', 'Block this shop too'))),
            const SizedBox(height: 6),
            PrimaryButton(label: ctx.tr('بفرست', 'Send report'), color: C.red, onTap: () => Navigator.of(ctx).pop(true)),
          ]),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final list = InzoNet.I.msgs[widget.linkId] ?? const <NetMsg>[];
    final i = list.indexOf(m);
    final before = withBefore && i > 0 ? list.sublist((i - 5).clamp(0, i), i).where((x) => x.id > 0).map((x) => x.id).toList() : <int>[];
    final e = await InzoNet.I.report(m, reason: reason, note: note.text.trim(), context: before, block: block);
    if (mounted) toast(context, e ?? context.tr('گزارش رسید؛ تیم اینزو بررسی می‌کنه', 'Reported — the Inzo team will review it'));
  }

  Future<void> _menu() async {
    final l = _l;
    if (l == null) return;
    final pick = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          ListTile(
            leading: Icon(Icons.copy_rounded, color: C.accent),
            title: Text('@${l.peer.handle}', textDirection: TextDirection.ltr),
            subtitle: AutoText(ctx.tr('کپی شناسه', 'Copy ID')),
            onTap: () => Navigator.of(ctx).pop('copy'),
          ),
          if (!l.blocked)
            ListTile(leading: Icon(Icons.block_rounded, color: C.red), title: AutoText(ctx.tr('بستن ارتباط (بلاک)', 'Block'), style: TextStyle(color: C.red)), onTap: () => Navigator.of(ctx).pop('block'))
          else if (l.blockedByMe)
            ListTile(leading: Icon(Icons.lock_open_rounded, color: C.accent), title: AutoText(ctx.tr('باز کردن ارتباط', 'Unblock')), onTap: () => Navigator.of(ctx).pop('unblock')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted || pick == null) return;
    try {
      switch (pick) {
        case 'copy':
          await Clipboard.setData(ClipboardData(text: '@${l.peer.handle}'));
          if (mounted) toast(context, context.tr('کپی شد', 'Copied'));
        case 'block':
          await InzoNet.I.block(l, true);
        case 'unblock':
          await InzoNet.I.block(l, false);
      }
    } on ApiError catch (e) {
      _err(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final l = _l;
    if (l == null) {
      return Scaffold(appBar: AppBar(), body: Center(child: AutoText(context.tr('این گفتگو پیدا نشد', 'Chat not found'))));
    }
    final list = (InzoNet.I.msgs[l.id] ?? const <NetMsg>[]).reversed.toList();
    final seen = _seenText(l.peer, fa);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(children: [
          NetAvatar(shop: l.peer, size: 38),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Flexible(child: AutoText(l.peer.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                const SizedBox(width: 6),
                const NetTag(small: true),
              ]),
              AutoText(seen.isNotEmpty ? seen : '@${l.peer.handle}', style: TextStyle(fontSize: 12, color: C.sub)),
            ]),
          ),
        ]),
        actions: [IconButton(onPressed: _menu, icon: const Icon(Icons.more_horiz_rounded))],
      ),
      body: SafeArea(
        top: false,
        child: Column(children: [
          Expanded(
            child: l.incoming
                ? _incoming(l)
                : list.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: AutoText(
                              l.outgoing
                                  ? context.tr('درخواستت رفته؛ وقتی «${l.peer.title}» قبول کنه می‌تونید پیام بدید.', 'Request sent — you can chat once they accept.')
                                  : context.tr('🔒 پیام‌های این گفتگو روی گوشی قفل می‌شن. اولین پیام رو بفرست؛ کارت محصول و کاتالوگ هم از دکمه‌ی + .', '🔒 Messages here are locked on the phone. Say hello — product cards and catalogs are under +.'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: C.sub, height: 1.7)),
                        ),
                      )
                    : ListView.builder(
                        controller: _scroll,
                        reverse: true,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        itemCount: list.length,
                        itemBuilder: (_, i) => _Bubble(m: list[i], link: l, onLong: () => _msgMenu(list[i])),
                      ),
          ),
          if (l.accepted) _composer(fa) else if (l.blocked) _blockedBar(l),
        ]),
      ),
    );
  }

  Widget _incoming(NetLink l) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            NetAvatar(shop: l.peer, size: 72),
            const SizedBox(height: 12),
            AutoText(l.peer.title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: C.ink)),
            Text('@${l.peer.handle}', textDirection: TextDirection.ltr, style: TextStyle(color: C.sub)),
            if (l.peer.bio.isNotEmpty) ...[const SizedBox(height: 8), AutoText(l.peer.bio, textAlign: TextAlign.center, style: TextStyle(color: C.sub2, height: 1.6))],
            if (l.note.isNotEmpty) ...[const SizedBox(height: 12), AutoText('«${l.note}»', textAlign: TextAlign.center, style: TextStyle(color: C.ink, height: 1.6))],
            const SizedBox(height: 18),
            AutoText(context.tr('می‌خواد با فروشگاهت در ارتباط باشه', 'Wants to connect with your shop'), style: TextStyle(color: C.sub)),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: PrimaryButton(
                  label: context.tr('قبول', 'Accept'),
                  onTap: () async {
                    try {
                      await InzoNet.I.answer(l, true);
                    } on ApiError catch (e) {
                      _err(e.message);
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: () async {
                    try {
                      await InzoNet.I.answer(l, false);
                      if (mounted) Navigator.of(context).pop();
                    } on ApiError catch (e) {
                      _err(e.message);
                    }
                  },
                  child: AutoText(context.tr('رد', 'Decline')),
                ),
              ),
            ]),
            TextButton(
              onPressed: () async {
                try {
                  await InzoNet.I.block(l, true);
                  if (mounted) Navigator.of(context).pop();
                } on ApiError catch (e) {
                  _err(e.message);
                }
              },
              child: AutoText(context.tr('بلاک', 'Block'), style: TextStyle(color: C.red)),
            ),
          ]),
        ),
      );

  Widget _blockedBar(NetLink l) => Container(
        padding: const EdgeInsets.all(14),
        color: C.group,
        child: AutoText(l.blockedByMe ? context.tr('این ارتباط رو بستی؛ از منوی بالا بازش کن', 'You blocked this shop — unblock from the menu') : context.tr('این ارتباط بسته شده', 'This chat is closed'),
            textAlign: TextAlign.center, style: TextStyle(color: C.sub)),
      );

  Widget _composer(bool fa) {
    final recording = _rec != null;
    final hasText = _input.text.trim().isNotEmpty;
    final secs = _recAt == null ? 0 : DateTime.now().difference(_recAt!).inSeconds;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: C.line, width: 0.6))),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (recording)
            IconButton(onPressed: () => _recStop(send: false), icon: Icon(Icons.close_rounded, color: C.red), tooltip: context.tr('لغو', 'Cancel'))
          else
            IconButton(onPressed: _attach, icon: Icon(Icons.add_circle_outline_rounded, color: C.accent), tooltip: context.tr('پیوست', 'Attach')),
          Expanded(
            child: recording
                ? Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(22)),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Container(width: 8, height: 8, decoration: BoxDecoration(color: C.red, shape: BoxShape.circle)),
                      const SizedBox(width: 8),
                      Text(fa ? faDigits('${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}') : '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}', style: TextStyle(color: C.ink, fontWeight: FontWeight.w600)),
                    ]),
                  )
                : TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 6,
                    textDirection: TextDirection.rtl,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: context.tr('پیام', 'Message'),
                      isDense: true,
                      filled: true,
                      fillColor: C.field,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                    ),
                  ),
          ),
          const SizedBox(width: 6),
          // the mic is on the right (send when there's text)
          Tap(
            onTap: hasText ? _sendText : (recording ? () => _recStop(send: true) : _recStart),
            label: hasText || recording ? context.tr('ارسال', 'Send') : context.tr('ویس', 'Voice'),
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: hasText || recording ? C.accentFill : C.field, shape: BoxShape.circle),
              child: Icon(hasText || recording ? Icons.arrow_upward_rounded : Icons.mic_none_rounded, color: hasText || recording ? Colors.white : C.ink, size: 22),
            ),
          ),
        ]),
      ),
    );
  }
}

String? _makeThumb(List<int> bytes) {
  final i = img.decodeImage(Uint8List.fromList(bytes));
  if (i == null) return null;
  final t = img.copyResize(i, width: 120);
  return base64Encode(img.encodeJpg(t, quality: 70));
}

// ───────────────────────── a bubble ─────────────────────────

class _Bubble extends StatelessWidget {
  const _Bubble({required this.m, required this.link, required this.onLong});
  final NetMsg m;
  final NetLink link;
  final VoidCallback onLong;

  String _hm(DateTime t, bool fa) {
    final s = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return fa ? faDigits(s) : s;
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final mine = m.mine;
    final ink = mine ? Colors.white : C.ink;
    final read = mine && m.id > 0 && m.id <= link.peerRead;
    final time = Row(mainAxisSize: MainAxisSize.min, children: [
      AutoText(_hm(m.at, fa), style: TextStyle(fontSize: 11, color: mine ? Colors.white70 : C.sub)),
      if (mine) ...[
        const SizedBox(width: 3),
        Icon(m.state == 0 ? Icons.schedule_rounded : (m.state == -1 ? Icons.error_outline_rounded : (read ? Icons.done_all_rounded : Icons.done_rounded)), size: 13, color: m.state == -1 ? Colors.amberAccent : Colors.white70),
      ],
    ]);
    Widget body;
    if (m.deleted) {
      body = AutoText(context.tr('پیام پاک شد', 'Message deleted'), style: TextStyle(fontStyle: FontStyle.italic, color: mine ? Colors.white70 : C.sub));
    } else if (m.raw != null) {
      body = AutoText(context.tr('🔒 پیام قفله؛ کلیدش داره می‌رسه…', '🔒 Locked — its key is on the way…'), style: TextStyle(color: mine ? Colors.white70 : C.sub));
    } else {
      body = switch (m.kind) {
        'photo' => _NetPhoto(m: m),
        'voice' => _NetVoice(m: m, ink: ink),
        'product' => _ProductCard(m: m, link: link),
        'catalog' => _CatalogCard(m: m, link: link),
        'price' => _PriceNote(m: m, ink: ink),
        _ => SelectableText(m.text, textDirection: dirOf(m.text), style: TextStyle(fontSize: 15, color: ink, height: 1.55, fontFamily: 'Vazirmatn')),
      };
      if (m.kind == 'photo' && m.text.isNotEmpty) {
        body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [body, const SizedBox(height: 6), AutoText(m.text, style: TextStyle(color: ink))]);
      }
    }
    final card = m.kind == 'product' || m.kind == 'catalog';
    return GestureDetector(
      onLongPress: onLong,
      child: Align(
        alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * (card ? 0.84 : 0.78)),
          margin: const EdgeInsets.fromLTRB(10, 3, 10, 3),
          padding: EdgeInsets.fromLTRB(card ? 8 : 12, card ? 8 : 9, card ? 8 : 12, 6),
          decoration: BoxDecoration(color: mine && !card ? C.accentFill : C.group, borderRadius: BorderRadius.circular(18), border: card ? Border.all(color: C.line) : null),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            body,
            const SizedBox(height: 3),
            Align(alignment: AlignmentDirectional.centerEnd, child: card && mine ? DefaultTextStyle.merge(style: TextStyle(color: C.sub), child: IconTheme.merge(data: IconThemeData(color: C.sub), child: time)) : time),
          ]),
        ),
      ),
    );
  }
}

class _NetPhoto extends StatelessWidget {
  const _NetPhoto({required this.m});
  final NetMsg m;

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
        future: InzoNet.I.mediaFile(m),
        builder: (_, s) {
          final p = s.data;
          if (p == null) {
            return Container(
              height: 180,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: C.photo1, borderRadius: BorderRadius.circular(12)),
              child: s.connectionState == ConnectionState.done ? const Icon(Icons.broken_image_outlined) : const CircularProgressIndicator(strokeWidth: 2),
            );
          }
          return GestureDetector(
            onTap: () => Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
              opaque: false,
              pageBuilder: (ctx, __, ___) => GestureDetector(
                onTap: () => Navigator.of(ctx).pop(),
                child: Container(color: Colors.black, alignment: Alignment.center, child: InteractiveViewer(child: Image.file(File(p)))),
              ),
            )),
            child: Container(
              foregroundDecoration: mediaEdge(BorderRadius.circular(12)),
              child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(File(p), fit: BoxFit.cover, height: 220)),
            ),
          );
        },
      );
}

class _NetVoice extends StatelessWidget {
  const _NetVoice({required this.m, required this.ink});
  final NetMsg m;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final dur = (m.data['dur'] as num?)?.toInt() ?? 0;
    final id = 'net${m.cid.isNotEmpty ? m.cid : m.id}';
    return AnimatedBuilder(
      animation: VoiceEngine.I,
      builder: (_, __) {
        final on = VoiceEngine.I.currentId == id && VoiceEngine.I.playing;
        return Row(mainAxisSize: MainAxisSize.min, children: [
          Tap(
            onTap: () async {
              if (on) {
                await VoiceEngine.I.pause();
                return;
              }
              final p = await InzoNet.I.mediaFile(m);
              if (p == null) return;
              await audioForPlayback();
              await VoiceEngine.I.play(id, p);
            },
            child: Icon(on ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded, size: 40, color: ink),
          ),
          const SizedBox(width: 8),
          Icon(Icons.graphic_eq_rounded, color: ink.withValues(alpha: 0.7)),
          const SizedBox(width: 8),
          Text(fa ? faDigits('${dur ~/ 60}:${(dur % 60).toString().padLeft(2, '0')}') : '${dur ~/ 60}:${(dur % 60).toString().padLeft(2, '0')}', style: TextStyle(color: ink, fontSize: 13)),
        ]);
      },
    );
  }
}

class _PriceNote extends StatelessWidget {
  const _PriceNote({required this.m, required this.ink});
  final NetMsg m;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final p = m.product ?? const {};
    final old = (p['old'] as num?)?.toInt() ?? 0;
    final now = (p['price'] as num?)?.toInt() ?? 0;
    final applied = m.data['applied'] == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AutoText(context.tr('💲 قیمت «${p['name'] ?? ''}» عوض شد', '💲 «${p['name'] ?? ''}» has a new price'), style: TextStyle(color: ink, fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      AutoText('${money(old, fa)} ← ${money(now, fa)}', style: TextStyle(color: ink)),
      if (!m.mine && applied) ...[const SizedBox(height: 4), AutoText(context.tr('قیمت محصولت با همون سودت به‌روز شد', 'Your price was updated with your markup'), style: TextStyle(color: C.accent, fontSize: 12.5))],
    ]);
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.m, required this.link});
  final NetMsg m;
  final NetLink link;

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final p = m.product ?? const {};
    final price = (p['price'] as num?)?.toInt() ?? 0;
    final mineIds = InzoNet.I.adopted.entries.where((e) => e.value.link == link.id && e.value.src == '${p['id']}').map((e) => e.key).toList();
    final inStore = mineIds.isNotEmpty && AppState.current?.productById(mineIds.first) != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (m.media != null || m.localPath != null) _NetPhoto(m: m),
      const SizedBox(height: 8),
      AutoText('${p['name'] ?? ''}', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: C.ink)),
      const SizedBox(height: 2),
      AutoText(m.mine ? money(price, fa) : context.tr('قیمت عمده: ${money(price, fa)}', 'Wholesale: ${money(price, fa)}'), style: TextStyle(fontSize: 14, color: C.accent, fontWeight: FontWeight.w700)),
      if ('${p['desc'] ?? ''}'.isNotEmpty) ...[const SizedBox(height: 4), AutoText('${p['desc']}', maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.sub2, height: 1.55))],
      if ((p['colors'] as List?)?.isNotEmpty ?? false) AutoText('${context.tr('رنگ', 'Colors')}: ${(p['colors'] as List).join('، ')}', style: TextStyle(fontSize: 12.5, color: C.sub)),
      if ((p['sizes'] as List?)?.isNotEmpty ?? false) AutoText('${context.tr('سایز', 'Sizes')}: ${(p['sizes'] as List).join('، ')}', style: TextStyle(fontSize: 12.5, color: C.sub)),
      if (m.text.isNotEmpty) ...[const SizedBox(height: 4), AutoText(m.text, style: TextStyle(color: C.ink))],
      if (!m.mine) ...[
        const SizedBox(height: 8),
        inStore
            ? Row(children: [Icon(Icons.check_circle_rounded, color: C.greenInk, size: 18), const SizedBox(width: 6), AutoText(context.tr('توی فروشگاهته', 'In your store'), style: TextStyle(color: C.greenInk, fontWeight: FontWeight.w700))])
            : SizedBox(
                height: 40,
                child: FilledButton.icon(
                  onPressed: () => adoptProduct(context, link: link, p: p, photo: m),
                  icon: const Icon(Icons.add_business_outlined, size: 18),
                  label: AutoText(context.tr('افزودن به فروشگاه من', 'Add to my store')),
                ),
              ),
      ],
    ]);
  }
}

class _CatalogCard extends StatelessWidget {
  const _CatalogCard({required this.m, required this.link});
  final NetMsg m;
  final NetLink link;

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final items = m.items;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Icon(Icons.collections_bookmark_outlined, color: C.accent),
        const SizedBox(width: 8),
        AutoText(context.tr('کاتالوگ — ${num2(items.length, fa)} محصول', 'Catalog — ${items.length} products'), style: TextStyle(fontWeight: FontWeight.w800, color: C.ink)),
      ]),
      if (m.text.isNotEmpty) ...[const SizedBox(height: 4), AutoText(m.text, style: TextStyle(color: C.sub2))],
      const SizedBox(height: 6),
      for (final p in items.take(6)) _catRow(context, p, fa),
      if (items.length > 6)
        TextButton(
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            backgroundColor: C.card,
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
            builder: (ctx) => DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.8,
              builder: (ctx, sc) => ListView(controller: sc, padding: const EdgeInsets.all(16), children: [for (final p in items) _catRow(ctx, p, fa)]),
            ),
          ),
          child: AutoText(context.tr('همه‌ی ${num2(items.length, fa)} محصول', 'All ${items.length} products')),
        ),
    ]);
  }

  Widget _catRow(BuildContext context, Map<String, dynamic> p, bool fa) {
    final th = p['th'] as String?;
    final adopted = InzoNet.I.adopted.values.any((a) => a.link == link.id && a.src == '${p['id']}');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: th == null
              ? Container(width: 44, height: 44, color: C.photo1, child: Icon(Icons.image_outlined, color: C.sub3, size: 18))
              : Image.memory(base64Decode(th), width: 44, height: 44, fit: BoxFit.cover),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AutoText('${p['name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: C.ink)),
            AutoText(money((p['price'] as num?)?.toInt() ?? 0, fa), style: TextStyle(color: C.accent, fontSize: 12.5)),
          ]),
        ),
        if (!m.mine)
          adopted
              ? Icon(Icons.check_circle_rounded, color: C.greenInk, size: 20)
              : IconButton(onPressed: () => adoptProduct(context, link: link, p: p), icon: Icon(Icons.add_circle_outline_rounded, color: C.accent), tooltip: context.tr('افزودن به فروشگاه من', 'Add to my store')),
      ]),
    );
  }
}

// ───────────────────────── add to my store ─────────────────────────

/// Adds another shop's product to mine, with my own price: a percent on top, a fixed
/// amount on top, or a price of my own. The wholesale price stays only on this phone
/// (it's the product's purchase price; customers never see it).
Future<void> adoptProduct(BuildContext context, {required NetLink link, required Map<String, dynamic> p, NetMsg? photo}) async {
  final store = context.store;
  final fa = context.isFa;
  final w = (p['price'] as num?)?.toInt() ?? 0;
  var mode = 'percent';
  final value = TextEditingController(text: fa ? faDigits('30') : '30');
  var auto = true;
  int parse(String s) => int.tryParse(s.replaceAllMapped(RegExp('[۰-۹]'), (m) => '${'۰۱۲۳۴۵۶۷۸۹'.indexOf(m[0]!)}').replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final a = NetAdopt(link: link.id, src: '${p['id']}', wholesale: w, mode: mode, value: parse(value.text));
      final mine = a.priceFor(w);
      final profit = mine - w;
      return Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoText(ctx.tr('افزودن «${p['name']}» به فروشگاهت', 'Add «${p['name']}» to your store'), style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: C.ink)),
          const SizedBox(height: 4),
          AutoText(ctx.tr('قیمت عمده: ${money(w, fa)} — فقط خودت می‌بینیش', 'Wholesale: ${money(w, fa)} — only you see it'), style: TextStyle(color: C.sub, fontSize: 13)),
          const SizedBox(height: 14),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'percent', label: AutoText(ctx.tr('درصد سود', 'Markup %'))),
              ButtonSegment(value: 'fixed', label: AutoText(ctx.tr('مبلغ ثابت', 'Fixed +'))),
              ButtonSegment(value: 'custom', label: AutoText(ctx.tr('قیمت دلخواه', 'My price'))),
            ],
            selected: {mode},
            onSelectionChanged: (s) => set(() {
              mode = s.first;
              value.text = mode == 'percent' ? (fa ? faDigits('30') : '30') : (mode == 'fixed' ? '' : (fa ? faDigits('$w') : '$w'));
            }),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: value,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            onChanged: (_) => set(() {}),
            decoration: InputDecoration(
              labelText: switch (mode) {
                'percent' => ctx.tr('چند درصد روی قیمت عمده؟', 'Percent on top'),
                'fixed' => ctx.tr('چند تومان روی قیمت عمده؟', 'Toman on top'),
                _ => ctx.tr('قیمت فروش تو (تومان)', 'Your price (Toman)'),
              },
              filled: true,
              fillColor: C.field,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: profit >= 0 ? C.greenBg : C.redBg, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              Expanded(child: AutoText(ctx.tr('قیمت فروش تو: ${money(mine, fa)}', 'Your price: ${money(mine, fa)}'), style: TextStyle(fontWeight: FontWeight.w700, color: C.ink))),
              AutoText(ctx.tr('سود تو: ${money(profit, fa)}', 'Your profit: ${money(profit, fa)}'), style: TextStyle(fontWeight: FontWeight.w800, color: profit >= 0 ? C.greenInk : C.red)),
            ]),
          ),
          if (mode != 'custom')
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: auto,
              onChanged: (v) => set(() => auto = v),
              title: AutoText(ctx.tr('قیمت عمده عوض شد، قیمت منم با همین سود عوض بشه', 'Follow wholesale price changes with this markup')),
            ),
          const SizedBox(height: 8),
          PrimaryButton(label: ctx.tr('افزودن', 'Add'), icon: Icons.add_business_outlined, onTap: () => Navigator.of(ctx).pop(true)),
        ]),
      );
    }),
  );
  if (ok != true) return;
  final a = NetAdopt(link: link.id, src: '${p['id']}', wholesale: w, mode: mode, value: parse(value.text), auto: mode != 'custom' && auto);
  final images = <String>[];
  if (photo != null) {
    final src = await InzoNet.I.mediaFile(photo);
    if (src != null) {
      try {
        final d = Directory('${(await getApplicationSupportDirectory()).path}/net_products');
        if (!d.existsSync()) d.createSync(recursive: true);
        final dst = '${d.path}/${DateTime.now().microsecondsSinceEpoch}.jpg';
        await File(src).copy(dst);
        images.add(dst);
      } catch (_) {}
    }
  }
  final prod = SiteProduct(
    id: 'p${DateTime.now().microsecondsSinceEpoch}',
    name: '${p['name'] ?? ''}',
    price: a.priceFor(w),
    cost: w,
    description: '${p['desc'] ?? ''}',
    category: '${p['cat'] ?? ''}',
    images: images,
    sizes: ((p['sizes'] as List?) ?? const []).map((e) => '$e').toList(),
    visible: false,
  );
  store.saveProduct(prod);
  await InzoNet.I.adopt(prod.id, a);
  if (context.mounted) toast(context, context.tr('به محصولاتت اضافه شد (هنوز توی سایتت نمایش داده نمی‌شه)', 'Added to your products (not shown on your site yet)'));
}

class _ProductPicker extends StatefulWidget {
  const _ProductPicker({required this.single});
  final bool single;

  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  final _sel = <String>{};
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final all = context.store.products.where((p) => p.active && (_q.isEmpty || p.name.contains(_q))).toList();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (ctx, sc) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Row(children: [
            Expanded(child: AutoText(widget.single ? context.tr('کدوم محصول؟', 'Which product?') : context.tr('محصول‌های کاتالوگ (تا ۴۰)', 'Catalog products (up to 40)'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: C.ink))),
            if (!widget.single)
              TextButton(
                onPressed: _sel.isEmpty ? null : () => Navigator.of(context).pop(context.store.products.where((p) => _sel.contains(p.id)).toList()),
                child: AutoText(context.tr('بفرست (${num2(_sel.length, fa)})', 'Send (${_sel.length})')),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            textDirection: TextDirection.rtl,
            onChanged: (v) => setState(() => _q = v.trim()),
            decoration: InputDecoration(hintText: context.tr('جستجو', 'Search'), prefixIcon: const Icon(Icons.search_rounded), isDense: true, filled: true, fillColor: C.field, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)),
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: sc,
            itemCount: all.length,
            itemBuilder: (_, i) {
              final p = all[i];
              final on = _sel.contains(p.id);
              return ListTile(
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: p.images.isNotEmpty && File(p.images.first).existsSync()
                      ? Image.file(File(p.images.first), width: 44, height: 44, fit: BoxFit.cover)
                      : Container(width: 44, height: 44, color: C.photo1, child: Icon(Icons.image_outlined, color: C.sub3, size: 18)),
                ),
                title: AutoText(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: AutoText(money(p.price, fa), style: TextStyle(color: C.sub, fontSize: 12.5)),
                trailing: widget.single ? null : Icon(on ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: on ? C.accent : C.sub3),
                onTap: () {
                  if (widget.single) {
                    Navigator.of(context).pop([p]);
                    return;
                  }
                  setState(() => on ? _sel.remove(p.id) : (_sel.length < 40 ? _sel.add(p.id) : null));
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}

import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_state.dart';
import 'channels/telegram.dart';
import 'data.dart';
import 'screens/chat_screen.dart';
import 'screens/proxy_screen.dart';
import 'theme.dart';
import 'widgets.dart';

// ───────────────────────── Finding links ourselves ─────────────────────────

final _reEmail = RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}');
final _reUrl = RegExp(
  r'(?:(?:https?|tg)://[^\s<>"«»]+|www\.[^\s<>"«»]+|(?<![A-Za-z0-9@._-])(?:[a-z0-9-]+\.)+(?:com|ir|org|net|me|io|app|chat|shop|co|info|dev|xyz|ai|store|site|online|link|dog)(?![A-Za-z0-9-])(?:/[^\s<>"«»]*)?)',
  caseSensitive: false,
);
final _reMention = RegExp(r'(?<![A-Za-z0-9_@./])@[A-Za-z][A-Za-z0-9_]{3,31}');
// F27: «#۱۰۰۵» is an order number, not a hashtag
final _reTag = RegExp(r'(?<![\w#])#(?![0-9۰-۹٠-٩]+(?:\s|$|[.,!?؟،:;]))[^\s#.,!?؟،:;()\[\]{}"«»]{2,}');
const _trailing = '.,!?:;)]}»«،؛؟\'"';

/// Links in text that came without Telegram's markup (bots, our own sent messages, …).
List<MsgEnt> detectLinks(String text) {
  if (text.length < 4) return const [];
  final out = <MsgEnt>[];
  bool free(int a, int b) => !out.any((e) => a < e.offset + e.length && b > e.offset);
  for (final m in _reEmail.allMatches(text)) {
    out.add(MsgEnt(m.start, m.end - m.start, 'email'));
  }
  for (final m in _reUrl.allMatches(text)) {
    var end = m.end;
    while (end > m.start && _trailing.contains(text[end - 1])) {
      // keep a ")" that closes a "(" inside the link (wikipedia-style)
      if (text[end - 1] == ')' && text.substring(m.start, end).contains('(')) break;
      end--;
    }
    if (end - m.start > 3 && free(m.start, end)) out.add(MsgEnt(m.start, end - m.start, 'url'));
  }
  for (final m in _reMention.allMatches(text)) {
    if (free(m.start, m.end)) out.add(MsgEnt(m.start, m.end - m.start, 'mention'));
  }
  for (final m in _reTag.allMatches(text)) {
    if (free(m.start, m.end)) out.add(MsgEnt(m.start, m.end - m.start, 'hashtag'));
  }
  out.sort((a, b) => a.offset.compareTo(b.offset));
  return out;
}

/// The first link in a message (for "Copy link" in the message menu).
String? firstLink(Message m) {
  final t = m.text;
  final ents = m.ents ?? detectLinks(t);
  for (final e in ents) {
    if (e.offset < 0 || e.offset + e.length > t.length) continue;
    if (e.type == 'textUrl' && e.url != null) return e.url;
    if (e.type == 'url') return t.substring(e.offset, e.offset + e.length);
  }
  return null;
}

// ───────────────────────── Message text with links and formatting ─────────────────────────

/// Message text like Telegram draws it: tappable links, @mentions, e-mails and
/// phone numbers, plus bold / italic / code / spoiler from the sender.
class MsgText extends StatefulWidget {
  const MsgText({
    super.key,
    required this.text,
    this.ents,
    required this.style,
    required this.linkColor,
    this.trailing,
    this.textDirection,
    this.textAlign,
  });

  final String text;

  /// Telegram's markup; null = find links ourselves.
  final List<MsgEnt>? ents;
  final TextStyle style;
  final Color linkColor;

  /// Room left at the end (for the time inside the bubble).
  final InlineSpan? trailing;
  final TextDirection? textDirection;
  final TextAlign? textAlign;

  @override
  State<MsgText> createState() => _MsgTextState();
}

class _MsgTextState extends State<MsgText> {
  final _taps = <GestureRecognizer>[];
  bool _spoilersOpen = false;

  void _clear() {
    for (final r in _taps) {
      r.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  List<InlineSpan> _spans(BuildContext context) {
    final t = widget.text;
    final all = widget.ents ?? detectLinks(t);
    final ents = all.where((e) => e.offset >= 0 && e.length > 0 && e.offset + e.length <= t.length).toList();
    if (ents.isEmpty) return [TextSpan(text: _bidi(t, true, true))];
    final cuts = <int>{0, t.length};
    for (final e in ents) {
      cuts
        ..add(e.offset)
        ..add(e.offset + e.length);
    }
    final pts = cuts.toList()..sort();
    final base = widget.style;
    final ink = base.color ?? C.ink;
    final out = <InlineSpan>[];
    for (var i = 0; i < pts.length - 1; i++) {
      final a = pts[i], b = pts[i + 1];
      if (a >= b) continue;
      final on = ents.where((e) => e.offset <= a && e.offset + e.length >= b).toList();
      final piece = _bidi(t.substring(a, b), a == 0, b == t.length);
      if (on.isEmpty) {
        out.add(TextSpan(text: piece));
        continue;
      }
      var style = const TextStyle();
      final decos = <TextDecoration>[];
      MsgEnt? link;
      var spoiler = false;
      for (final e in on) {
        switch (e.type) {
          case 'bold':
            style = style.copyWith(fontWeight: FontWeight.w700);
          case 'italic':
            style = style.copyWith(fontStyle: FontStyle.italic);
          case 'underline':
            decos.add(TextDecoration.underline);
          case 'strike':
            decos.add(TextDecoration.lineThrough);
          case 'code':
          case 'pre':
            style = style.copyWith(
              fontFamily: 'monospace',
              fontFamilyFallback: const ['Menlo', 'Consolas', 'Courier New', 'Vazirmatn'],
              fontSize: (base.fontSize ?? 16) - 1.5,
              backgroundColor: ink.withAlpha(22),
            );
          case 'quote':
            style = style.copyWith(fontStyle: FontStyle.italic, color: ink.withAlpha(200));
          case 'spoiler':
            spoiler = true;
          case 'hashtag':
          case 'cashtag':
          case 'botCommand':
            style = style.copyWith(color: widget.linkColor);
          default:
            if (e.isLink) link ??= e;
        }
      }
      if (link != null) {
        style = style.copyWith(color: widget.linkColor);
        if (link.type == 'textUrl') decos.add(TextDecoration.underline);
      }
      if (decos.isNotEmpty) {
        style = style.copyWith(decoration: TextDecoration.combine(decos), decorationColor: style.color ?? ink);
      }
      if (spoiler && !_spoilersOpen) {
        // hidden until tapped, like Telegram (shown as a soft block)
        style = style.copyWith(color: Colors.transparent, backgroundColor: ink.withAlpha(70));
        final r = TapGestureRecognizer()
          ..onTap = () {
            HapticFeedback.selectionClick();
            setState(() => _spoilersOpen = true);
          };
        _taps.add(r);
        out.add(TextSpan(text: piece, style: style, recognizer: r));
        continue;
      }
      if (link != null) {
        final l = link;
        final shown = t.substring(l.offset, l.offset + l.length);
        final r = TapGestureRecognizer()..onTap = () => openMessageLink(context, l, shown);
        _taps.add(r);
        out.add(TextSpan(text: piece, style: style, recognizer: r, mouseCursor: SystemMouseCursors.click));
      } else {
        out.add(TextSpan(text: piece, style: style));
      }
    }
    return out;
  }

  /// Mixed Persian / English: grouped numbers stay in order, and when lines differ in
  /// direction each line is laid out by its own first letter (first-strong isolates).
  late bool _perLine;
  String _bidi(String piece, bool first, bool last) {
    var p = keepNumbers(piece);
    if (_perLine) {
      p = p.replaceAll('\n', '$pdi\n$fsi');
      if (first) p = '$fsi$p';
      if (last) p = '$p$pdi';
    }
    return p;
  }

  /// D5 (20-12): emoji inside text a little bigger than the letters (like Telegram, ~1.2×).
  static List<InlineSpan> _bigEmoji(List<InlineSpan> spans, double size) {
    final out = <InlineSpan>[];
    for (final sp in spans) {
      if (sp is! TextSpan || sp.text == null || sp.children != null) {
        out.add(sp);
        continue;
      }
      final t = sp.text!;
      if (!t.runes.any(isEmojiRune)) {
        out.add(sp);
        continue;
      }
      final buf = StringBuffer();
      bool? emo;
      void flush() {
        if (buf.isEmpty) return;
        final style = emo == true ? (sp.style ?? const TextStyle()).copyWith(fontSize: size, height: 1.0) : sp.style;
        out.add(TextSpan(text: buf.toString(), style: style, recognizer: sp.recognizer, mouseCursor: sp.mouseCursor));
        buf.clear();
      }
      for (final r in t.runes) {
        // joiners / variation selectors stay with the emoji they belong to
        final e = isEmojiRune(r) && !(r == 0x200D || r == 0xFE0F) ? true : ((r == 0x200D || r == 0xFE0F) ? (emo ?? false) : false);
        if (emo != null && e != emo) flush();
        emo = e;
        buf.writeCharCode(r);
      }
      flush();
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    _perLine = linesOwnDir(widget.text) != widget.text;
    return Text.rich(
      TextSpan(children: [
        ..._bigEmoji(_spans(context), (widget.style.fontSize ?? 16) * 1.22),
        if (widget.trailing != null) widget.trailing!,
      ]),
      textDirection: widget.textDirection,
      textAlign: widget.textAlign,
      style: widget.style,
    );
  }
}

// ───────────────────────── What a tap does ─────────────────────────

Future<void> openMessageLink(BuildContext context, MsgEnt e, String shown) async {
  HapticFeedback.selectionClick();
  switch (e.type) {
    case 'url':
      await openAnyLink(context, shown);
    case 'textUrl':
      final url = e.url ?? shown;
      // The text says one thing and the link goes elsewhere: ask first (like Telegram).
      final plain = shown.replaceAll(RegExp(r'^https?://(www\.)?'), '').toLowerCase();
      final real = url.replaceAll(RegExp(r'^https?://(www\.)?'), '').toLowerCase();
      await openAnyLink(context, url, confirm: !real.startsWith(plain.replaceAll(RegExp(r'/+$'), '')));
    case 'email':
      await _launch(context, Uri(scheme: 'mailto', path: shown));
    case 'phone':
      await _launch(context, Uri(scheme: 'tel', path: shown.replaceAll(RegExp(r'[^\d+]'), '')));
    case 'mention':
      await openTelegramLink(context, Uri.parse('https://t.me/${shown.replaceFirst('@', '')}'));
    case 'mentionName':
      final uid = e.userId;
      final tg = _tg(context);
      if (uid == null || tg == null) return;
      final id = await _withSpinner(context, tg.openChatWith(uid));
      if (id != null && context.mounted) _openChat(context, id);
  }
}

/// Telegram links open inside Inzo; everything else in the browser.
Future<void> openAnyLink(BuildContext context, String raw, {bool confirm = false}) async {
  var url = raw.trim();
  if (!RegExp(r'^[a-z][a-z0-9+.-]*:', caseSensitive: false).hasMatch(url)) url = 'https://$url';
  final u = Uri.tryParse(url);
  if (u == null) return;
  final host = u.host.toLowerCase();
  if (u.scheme == 'tg' || host == 't.me' || host == 'telegram.me' || host == 'telegram.dog' || host == 'www.t.me') {
    await openTelegramLink(context, u);
    return;
  }
  if (confirm) {
    final ok = await _confirmOpen(context, url);
    if (ok != true || !context.mounted) return;
  }
  await _launch(context, u);
}

Future<void> _launch(BuildContext context, Uri u) async {
  var ok = false;
  try {
    ok = await launchUrl(u, mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok && context.mounted) toast(context, context.tr('باز نشد', 'Couldn’t open it'));
}

TelegramAdapter? _tg(BuildContext context) {
  final a = AppScope.read(context).hub.adapterFor(Channel.tg);
  return a is TelegramAdapter && a.isLive ? a : null;
}

void _openChat(BuildContext context, String convId) {
  final store = AppScope.read(context);
  if (MediaQuery.sizeOf(context).width >= 900) {
    store.openOnDesktop(convId);
    return;
  }
  Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => ChatScreen(conversationId: convId)));
}

/// Shows a small spinner while [f] runs (resolving a username can take a moment).
Future<T> _withSpinner<T>(BuildContext context, Future<T> f) async {
  var shown = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black26,
    builder: (_) => Center(
      child: Container(
        width: 76,
        height: 76,
        decoration: squircle(color: C.card, radius: 20),
        child: const Center(child: CupertinoActivityIndicator(radius: 13)),
      ),
    ),
  ).then((_) => shown = false);
  try {
    return await f;
  } finally {
    if (shown && context.mounted) Navigator.of(context, rootNavigator: true).pop();
  }
}

const _reserved = {
  'addstickers', 'addemoji', 'addtheme', 'share', 'iv', 'setlanguage', 'login', 'bg', 'confirmphone',
  'invoice', 'boost', 'addlist', 'giftcode', 'm', 'contact', 'nft', 'stars',
};

/// t.me / tg:// links: chats, channels, invites and proxies, all inside Inzo.
Future<void> openTelegramLink(BuildContext context, Uri u) async {
  final store = AppScope.read(context);
  final full = u.toString();

  // proxy links work even before Telegram is connected
  final proxy = ProxyEntry.parse(full);
  if (proxy != null) {
    await showProxySheet(context, proxy);
    return;
  }

  final tg = _tg(context);
  if (tg == null) {
    toast(context, store.isFa ? 'برای باز کردن لینک‌های تلگرام، اول تلگرام رو وصل کن' : 'Connect Telegram to open Telegram links');
    return;
  }

  String? username;
  String? invite;
  int? chatId;
  if (u.scheme == 'tg') {
    final q = u.queryParameters;
    if (u.host == 'resolve') username = q['domain'];
    if (u.host == 'join' && q['invite'] != null) invite = 'https://t.me/+${q['invite']}';
  } else {
    final seg = u.pathSegments.where((s) => s.isNotEmpty).toList();
    if (seg.isNotEmpty) {
      final first = seg.first;
      if (first.startsWith('+') && first.length > 2) {
        invite = 'https://t.me/$first';
      } else if (first == 'joinchat' && seg.length > 1) {
        invite = 'https://t.me/joinchat/${seg[1]}';
      } else if (first == 'c' && seg.length > 1 && int.tryParse(seg[1]) != null) {
        chatId = int.parse('-100${seg[1]}');
      } else if (first == 's' && seg.length > 1) {
        username = seg[1]; // t.me/s/channel (web preview of a channel)
      } else if (!_reserved.contains(first.toLowerCase()) && RegExp(r'^[A-Za-z][A-Za-z0-9_]{3,31}$').hasMatch(first)) {
        username = first;
      }
    }
  }

  if (username == null && invite == null && chatId == null) {
    // something Inzo can't show (sticker sets, themes…): Telegram's web page
    await _launch(context, u.scheme == 'tg' ? Uri.parse('https://t.me') : u);
    return;
  }

  if (invite != null) {
    final info = await _withSpinner(context, tg.checkInvite(invite));
    if (!context.mounted) return;
    if (info == null) {
      toast(context, store.isFa ? 'این لینک دعوت معتبر نیست یا منقضی شده' : 'This invite link is invalid or expired');
      return;
    }
    if (info.$1 != 0) {
      chatId = info.$1;
    } else {
      final join = await _joinSheet(context, info.$2, info.$3, info.$4);
      if (join != true || !context.mounted) return;
      chatId = await _withSpinner(context, tg.joinInvite(invite));
      if (!context.mounted) return;
      if (chatId == null) {
        toast(context, store.isFa ? 'عضویت انجام نشد' : 'Couldn’t join');
        return;
      }
    }
  } else if (username != null) {
    chatId = await _withSpinner(context, tg.resolveUsername(username));
    if (!context.mounted) return;
    if (chatId == null) {
      toast(context, store.isFa ? 'کاربر یا کانال @$username پیدا نشد' : '@$username not found');
      return;
    }
  }

  final id = await _withSpinner(context, tg.openAnyChat(chatId!));
  if (!context.mounted) return;
  if (id == null) {
    toast(context, store.isFa ? 'این گفتگو در دسترس نیست' : 'This chat isn’t available');
    return;
  }
  _openChat(context, id);
}

Future<bool?> _joinSheet(BuildContext context, String title, int members, bool channel) {
  final fa = AppScope.read(context).isFa;
  final count = members <= 0
      ? ''
      : (channel
          ? (fa ? '${num2(members, true)} مشترک' : '$members subscribers')
          : (fa ? '${num2(members, true)} عضو' : '$members members'));
  return showModalBottomSheet<bool>(
    context: context,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 10, 22, 14),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3)))),
          const SizedBox(height: 22),
          Center(
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(color: C.tgBlue.withAlpha(30), shape: BoxShape.circle),
              child: Icon(channel ? Icons.campaign_rounded : Icons.groups_rounded, color: C.tgBlue, size: 32),
            ),
          ),
          const SizedBox(height: 12),
          AutoText(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
          if (count.isNotEmpty) ...[
            const SizedBox(height: 3),
            AutoText(count, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: C.sub)),
          ],
          const SizedBox(height: 20),
          PrimaryButton(
            label: channel ? (fa ? 'عضویت در کانال' : 'Join channel') : (fa ? 'عضویت در گروه' : 'Join group'),
            onTap: () => Navigator.pop(ctx, true),
          ),
          const SizedBox(height: 4),
          Tap(
            onTap: () => Navigator.pop(ctx, false),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Center(child: AutoText(fa ? 'لغو' : 'Cancel', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.accent))),
            ),
          ),
        ]),
      ),
    ),
  );
}

Future<bool?> _confirmOpen(BuildContext context, String url) {
  final fa = AppScope.read(context).isFa;
  return showCupertinoDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => CupertinoAlertDialog(
      title: Text(fa ? 'باز کردن این لینک؟' : 'Open this link?'),
      content: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(url, textDirection: TextDirection.ltr, maxLines: 4, overflow: TextOverflow.ellipsis),
      ),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: Text(fa ? 'لغو' : 'Cancel')),
        CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, true), child: Text(fa ? 'باز کن' : 'Open')),
      ],
    ),
  );
}


/// An emoji code point (pictographs, flags, skin tones, dingbats, joiners).
bool isEmojiRune(int r) =>
    (r >= 0x1F000 && r <= 0x1FAFF) ||
    (r >= 0x2600 && r <= 0x27BF) ||
    (r >= 0x2B00 && r <= 0x2BFF) ||
    r == 0x200D || r == 0xFE0F ||
    (r >= 0xE0020 && r <= 0xE007F) ||
    r == 0x3030 || r == 0x303D || r == 0x3297 || r == 0x3299 || r == 0x203C || r == 0x2049;

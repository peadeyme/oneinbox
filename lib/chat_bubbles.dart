import 'dart:io';
import 'dart:ui' show ImageFilter;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import 'app_state.dart';
import 'channels/social.dart';
import 'channels/telegram.dart';
import 'data.dart';
import 'media.dart';
import 'tools.dart';
import 'media_widgets.dart';
import 'msg_text.dart';
import 'media/sticker_view.dart';
import 'theme.dart';
import 'ui/chat_wall.dart';
import 'widgets.dart';

/// Your messages always sit on the RIGHT, the customer's on the LEFT —
/// in Persian and English alike.
const BorderRadius kInRadius = BorderRadius.only(
  topLeft: Radius.circular(18),
  topRight: Radius.circular(18),
  bottomRight: Radius.circular(18),
  bottomLeft: Radius.circular(6),
);

const BorderRadius kOutRadius = BorderRadius.only(
  topLeft: Radius.circular(18),
  topRight: Radius.circular(18),
  bottomLeft: Radius.circular(18),
  bottomRight: Radius.circular(6),
);

String clock(DateTime t, bool fa) => hhmm(t.hour * 60 + t.minute, fa);

/// One chat message. Used in the chat, in long-press previews and in chat peeks.
class MessageBubble extends StatelessWidget {
  MessageBubble({
    super.key,
    required this.conv,
    required this.message,
    this.preview = false,
    this.highlight = false,
    this.onQuoteTap,
    this.tail = true,
    this.showName = false,
  });

  /// In a group: the writer's name over the first bubble of their run.
  final bool showName;

  /// Last bubble of a run from the same sender gets the little tail corner (like Telegram).
  final bool tail;

  final Conversation conv;
  final Message message;
  final bool preview;
  final bool highlight;
  final void Function(String messageId)? onQuoteTap;

  BorderRadius _radius(bool mine) => tail ? (mine ? kOutRadius : kInRadius) : BorderRadius.circular(18);

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final m = message;
    final mine = m.mine;
    final bot = m.sender == Sender.bot;
    // C31 (19-12): on a wide window (desktop, tablet) a bubble stays readable, not 900 px wide
    final maxW = math.min(MediaQuery.sizeOf(context).width * 0.76, 560.0);

    if (m.service) {
      // a quiet note in the middle (Instagram-only messages: tap to open them in Instagram)
      final note = m.wholeNote ? m.show(fa) : (m.sender == Sender.system ? m.text : '${store.customer(conv.customerId).show(fa)} ${m.text}');
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 4),
        child: Center(
          child: Tap(
            scale: 0.97,
            onTap: m.link == null ? null : () => launchUrl(Uri.parse(m.link!), mode: LaunchMode.externalApplication),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: squircle(color: C.chip, radius: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: AutoText(note, style: TextStyle(fontSize: 13, color: C.sub2))),
                if (m.link != null) ...[const SizedBox(width: 4), Icon(Icons.open_in_new_rounded, size: 12, color: C.sub2)],
              ]),
            ),
          ),
        ),
      );
    }

    // the writer's name, «فوروارد از …» and the quoted message, over whatever this message is
    final head = BubbleHead.of(conv, m, name: showName, onQuoteTap: onQuoteTap);

    // Only 1–3 emoji: big, without a bubble (like Telegram).
    if (m.kind == MsgKind.text && m.replyToId == null && m.quoteBody == null && m.forwarded == null && !m.storyReply && _emojiOnly(m.show(fa))) {
      return Align(
        alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Column(crossAxisAlignment: m.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          AutoText(m.show(fa), style: TextStyle(fontSize: switch (_emojiCount(m.show(fa))) { 1 => 56, 2 || 3 => 40, _ => 30 }, height: 1.15)),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            decoration: squircle(color: C.chip, radius: 10),
            child: AutoText(clock(m.at, fa), style: TextStyle(fontSize: 12, color: C.sub)),
          ),
        ]),
      );
    }

    if (m.kind == MsgKind.handoff) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: Center(
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: squircle(color: C.amberBg, radius: 12),
            child: AutoText(m.show(fa), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: C.amberText)),
          ),
        ),
      );
    }

    // 0.75: your bubbles are light purple with dark text, so nothing on them is white any more
    const onAccent = false;
    final metaColor = onAccent ? Color(0xB3FFFFFF) : C.sub;
    final meta = Row(mainAxisSize: MainAxisSize.min, children: [
      if (m.edited) AutoText('${context.tr('ویرایش‌شده', 'edited')} ', style: TextStyle(fontSize: 12, color: metaColor)),
      // a channel post signed by its author
      if (m.sign != null && conv.kind == 'channel') AutoText('${m.sign!.characters.take(18)} · ', style: TextStyle(fontSize: 12, color: metaColor)),
      AutoText(clock(m.at, fa), style: TextStyle(fontSize: 12, color: metaColor)),
      if (mine) ...[
        SizedBox(width: 3),
        if (m.status == -1)
          GestureDetector(
            onTap: () => showSendError(context, conv, m),
            child: Icon(Icons.error_rounded, size: 16, color: C.red),
          )
        else
        // E8 (21-12): clock → ✓ → ✓✓ pops in with a small spring
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 320),
          switchInCurve: Curves.elasticOut,
          transitionBuilder: (c, a) => ScaleTransition(scale: Tween(begin: 0.4, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: c)),
          child: Icon(
            switch (m.status) {
              0 => Icons.schedule_rounded,
              1 => Icons.done_rounded,
              -1 => Icons.error_outline_rounded,
              _ => Icons.done_all_rounded,
            },
            key: ValueKey(m.status),
            size: 14,
            color: m.status == -1 ? C.red : (onAccent ? Colors.white : C.accent),
          ),
        ),
      ],
    ]);

    Widget body;
    switch (m.kind) {
      case MsgKind.photo:
        // the photo itself once it's on the phone; the blurred preview + download button only until then
        // E9 (21-12): the photo keeps its own shape (wide / tall / square), Telegram's sizes
        final fit = mediaFit(m.width, m.height, maxW);
        final pW = fit.width, pH = fit.height;
        body = GestureDetector(onTap: preview ? null : () => openMedia(context, m, gallery: conv.messages, senderOf: (x) => x.mine ? context.tr('شما', 'You') : (x.fromName ?? store.customer(conv.customerId).show(fa))), child: Container(
          width: pW,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: _radius(mine), color: mine ? C.mineBubble : C.card, border: mine ? null : Border.all(color: C.edge)),
          foregroundDecoration: mediaEdge(_radius(mine)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // E5 (21-12): rebuilt when the download finishes (it kept the blurred placeholder until
            // you left the chat); the photo then comes in from blur to sharp
            ListenableBuilder(
              listenable: Listenable.merge([TelegramService.I.fileTick, SocialAdapter.progressTick, SocialAdapter.downloading]),
              builder: (context, _) {
            final hasLocal = m.localPath != null && File(Media.resolve(m.localPath!)).existsSync();
            return Stack(children: [
              if (hasLocal)
                BlurReveal(
                  key: ValueKey('rev-${m.id}'),
                  child: HeroMode(
                  enabled: !preview,
                  child: Hero(
                    tag: 'media-${m.id}',
                    child: Image.file(File(Media.resolve(m.localPath!)), height: pH, width: pW, fit: BoxFit.cover, gaplessPlayback: true,
                        errorBuilder: (_, __, ___) => SizedBox(height: pH, width: pW, child: miniThumb(m.thumb))),
                  ),
                )),
              if (hasLocal && m.mine && m.status == 0) Positioned.fill(child: UploadOverlay(message: m))
              else if (!hasLocal)
                AutoFetch(
                  message: m,
                  child: SizedBox(
                  height: pH,
                  width: pW,
                  child: Stack(fit: StackFit.expand, children: [
                    miniThumb(m.thumb),
                    // nothing to fetch it from: say what it was
                    if (m.fileId == null && m.remote == null)
                      Center(child: Icon(Icons.image_outlined, size: 34, color: C.sub.withValues(alpha: 0.6))),
                    if (m.fileId != null || m.remote != null)
                      Center(child: MediaButton(message: m, size: 48, readyIcon: Icons.image_rounded, onReady: () => openMedia(context, m, gallery: conv.messages, senderOf: (x) => x.mine ? context.tr('شما', 'You') : (x.fromName ?? store.customer(conv.customerId).show(fa))))),
                    if (m.fileId != null || m.remote != null)
                      Positioned(left: 8, top: 8, child: _sizePill(m)),
                  ]),
                ),
                ),

              Positioned(
                right: 8,
                bottom: 8,
                child: mediaMeta(m, fa),
              ),
            ]);
              },
            ),
            if (m.paid)
              Container(
                color: C.greenBg,
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(children: [
                  Icon(Icons.check_circle_rounded, size: 16, color: C.greenInk),
                  SizedBox(width: 6),
                  Expanded(
                    child: AutoText('${context.tr('رسید ثبت شد', 'Receipt registered')} · ${money(m.amount ?? 0, fa)}',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.greenInk)),
                  ),
                ]),
              ),
            if (m.text.isNotEmpty && m.text != 'عکس' && m.text != 'Photo')
              Padding(
                padding: EdgeInsets.fromLTRB(10, 6, 10, 8),
                child: MsgText(text: m.text, ents: m.ents, linkColor: onAccent ? const Color(0xFFCFE0FF) : C.accent, textDirection: dirOf(m.text), style: TextStyle(fontSize: 15, color: onAccent ? Colors.white : C.ink)),
              ),
          ]),
        ));
      case MsgKind.videoNote:
        body = preview
            ? ClipOval(child: SizedBox(width: 160, height: 160, child: miniThumb(m.thumb)))
            : VideoNoteMessage(message: m, timeLabel: '${clock(m.at, fa)}${m.mine ? (m.status == 0 ? ' ⏱' : (m.status >= 2 ? ' ✓✓' : ' ✓')) : ''}');
      case MsgKind.video:
        body = GestureDetector(
          onTap: preview ? null : () => openMedia(context, m, gallery: conv.messages, senderOf: (x) => x.mine ? context.tr('شما', 'You') : (x.fromName ?? store.customer(conv.customerId).show(fa))),
          child: Container(
            width: mediaFit(m.width, m.height, maxW).width,
            height: mediaFit(m.width, m.height, maxW).height,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(borderRadius: _radius(mine), color: Colors.black),
            foregroundDecoration: mediaEdge(_radius(mine)),
            child: Stack(alignment: Alignment.center, children: [
              Positioned.fill(
                child: m.thumbPath != null
                    ? Image.file(File(m.thumbPath!), fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => miniThumb(m.thumb))
                    : m.thumb == null && m.localPath != null && File(Media.resolve(m.localPath!)).existsSync()
                        // E5 (21-12): no cover but the video is here: its own first frame (like Telegram)
                        ? VideoFrame(path: Media.resolve(m.localPath!), fallback: miniThumb(m.thumb))
                    : m.thumb == null
                        // no cover yet (e.g. a reel from Instagram): a calm placeholder, not a black box
                        // like Telegram: the bubble's own colour as a soft gradient, not a dark box (13-12, P6)
                        // F19 (22-12): …and it says what it is, on a neutral card (an empty purple
                        // block with an arrow looked broken)
                        ? ColoredBox(
                            color: C.dark ? const Color(0xFF26242E) : const Color(0xFFE6E4EC),
                            child: Align(
                              alignment: const Alignment(0, 0.62),
                              child: AutoText(m.link != null ? context.tr('ریلز اینستاگرام', 'Instagram reel') : context.tr('ویدیو', 'Video'),
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.sub2)),
                            ),
                          )
                        : miniThumb(m.thumb),
              ),
              MediaButton(message: m, size: 52, readyIcon: Icons.play_arrow_rounded, playAfterDownload: true, onReady: () => openMedia(context, m, gallery: conv.messages, senderOf: (x) => x.mine ? context.tr('شما', 'You') : (x.fromName ?? store.customer(conv.customerId).show(fa)))),
              if (m.duration > 0)
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: Color(0x8C000000), borderRadius: BorderRadius.circular(10)),
                    child: AutoText(mmssOf(context, m.duration), style: TextStyle(fontSize: 12, color: Colors.white)),
                  ),
                ),
              Positioned(right: 8, bottom: 8, child: mediaMeta(m, fa)),
              if (m.localPath == null) Positioned(left: 8, top: 8, child: _sizePill(m)),
              if (m.mine && m.status == 0 && m.localPath != null) Positioned.fill(child: UploadOverlay(message: m)),
            ]),
          ),
        );
        // its text goes in the same bubble, under the video (like Telegram)
        final vCap = m.text.trim();
        if (!preview && vCap.isNotEmpty && vCap != 'ویدیو' && vCap != 'Video') {
          body = Container(
            width: math.min(maxW, 270.0),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: mine ? C.mineBubble : C.card, borderRadius: _radius(mine)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              body,
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                child: MsgText(text: m.text, ents: m.ents, linkColor: onAccent ? const Color(0xFFCFE0FF) : C.accent, textDirection: dirOf(m.text), style: TextStyle(fontSize: 15, color: onAccent ? Colors.white : C.ink)),
              ),
            ]),
          );
        }
      case MsgKind.file:
        body = GestureDetector(
          onTap: preview ? null : () => openMedia(context, m, gallery: conv.messages, senderOf: (x) => x.mine ? context.tr('شما', 'You') : (x.fromName ?? store.customer(conv.customerId).show(fa))),
          child: Container(
            width: 250,
            padding: EdgeInsets.fromLTRB(10, 10, 12, 6),
            decoration: bubbleDeco(mine: mine, tail: tail, color: mine ? C.mineBubble : C.card, line: !mine && C.wallPlain),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (head != null) head,
              Row(children: [
                MediaButton(
                  message: m,
                  size: 44,
                  bg: C.accent,
                  fg: Colors.white,
                  readyIcon: Icons.insert_drive_file_rounded,
                  onReady: () => openMedia(context, m, gallery: conv.messages, senderOf: (x) => x.mine ? context.tr('شما', 'You') : (x.fromName ?? store.customer(conv.customerId).show(fa))),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    AutoText(m.fileName ?? m.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
                    SizedBox(height: 2),
                    BytesLabel(message: m, style: TextStyle(fontSize: 12, color: C.sub)),
                  ]),
                ),
              ]),
              Align(alignment: AlignmentDirectional.centerEnd, child: meta),
            ]),
          ),
        );
      case MsgKind.sticker:
        body = GestureDetector(
          // animated emoji / stickers burst full-screen when tapped (like Telegram)
          onTap: preview ? null : () => _stickerBurst(context, m),
          child: SizedBox(
            width: 140,
            height: 140,
            child: Stack(children: [
              Positioned.fill(child: StickerView(message: m)),
              Positioned(right: 0, bottom: 0, child: mediaMeta(m, fa)),
            ]),
          ),
        );
      case MsgKind.audio:
        body = Container(
          width: math.min(maxW, 280.0),
          padding: EdgeInsets.fromLTRB(8, 8, 12, 6),
          decoration: bubbleDeco(mine: mine, tail: tail, color: mine ? C.mineBubble : C.card, line: !mine && C.wallPlain),
          child: _under(head, Directionality(textDirection: TextDirection.ltr, child: AudioMessage(message: m, mine: mine, meta: meta))),
        );
      case MsgKind.voice:
        body = Container(
          width: 260,
          padding: EdgeInsets.fromLTRB(8, 8, 12, 6),
          decoration: bubbleDeco(mine: mine, tail: tail, color: mine ? C.mineBubble : C.card, line: !mine && C.wallPlain),
          child: _under(
            head,
            Directionality(
              textDirection: TextDirection.ltr,
              child: AutoFetch(message: m, child: VoiceMessage(message: m, mine: mine, meta: meta, title: mine ? context.tr('شما', 'You') : (m.fromName ?? store.customer(conv.customerId).show(fa)))),
            ),
          ),
        );
      default:
        final bg = mine ? C.mineBubble : C.card;
        final ink = onAccent ? Colors.white : C.ink;
        body = ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxW),
          child: Container(
            padding: EdgeInsets.fromLTRB(11, 6, 11, 6),
            decoration: bubbleDeco(mine: mine, tail: tail, color: bg, line: !mine && C.wallPlain),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              if (head != null) head,
              if (m.storyReply)
                Container(
                  margin: EdgeInsets.only(bottom: 5, top: 2),
                  padding: EdgeInsets.fromLTRB(8, 5, 10, 5),
                  decoration: BoxDecoration(color: onAccent ? Color(0x26FFFFFF) : Color(0x144F3BD8), borderRadius: BorderRadius.circular(8)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (m.thumbPath != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.file(File(m.thumbPath!), width: 30, height: 46, fit: BoxFit.cover, cacheWidth: 90, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                      ),
                      SizedBox(width: 7),
                    ] else
                    Icon(Icons.amp_stories_rounded, size: 16, color: onAccent ? Colors.white : C.accent),
                    SizedBox(width: 6),
                    AutoText(m.mine ? context.tr('پاسخ به استوری', 'Reply to a story') : context.tr('پاسخ به استوری شما', 'Replied to your story'),
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: onAccent ? Colors.white : C.accent)),
                  ]),
                ),
              Builder(builder: (context) {
                final shown = m.show(fa);
                final rtl = dirOf(shown) == TextDirection.rtl;
                final metaL = Directionality(textDirection: TextDirection.ltr, child: meta);
                // Telegram's markup only fits the original text (not a translation).
                final ents = shown == m.text ? m.ents : null;
                final linkColor = onAccent ? const Color(0xFFCFE0FF) : C.accent;
                if (rtl) {
                  return Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                    MsgText(
                      text: shown,
                      ents: ents,
                      linkColor: linkColor,
                      textDirection: TextDirection.rtl,
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 17, height: 1.3, color: ink),
                    ),
                    SizedBox(height: 1),
                    metaL,
                  ]);
                }
                return Stack(children: [
                  MsgText(
                    text: shown,
                    ents: ents,
                    linkColor: linkColor,
                    // room for the time at the end of the last line
                    trailing: WidgetSpan(child: SizedBox(width: (mine ? 68 : 48) + (m.edited ? 50 : 0) + (m.sign != null && conv.kind == 'channel' ? 14 + 7.0 * math.min(18, m.sign!.length) : 0), height: 10)),
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontSize: 17, height: 1.3, color: ink),
                  ),
                  Positioned(right: 0, bottom: 0, child: metaL),
                ]);
              }),
              // D3 (20-12): the link's preview card (site · title · description), like Telegram
              if (m.preview != null) _LinkPreview(p: m.preview!),
              // a translation (only for you), under the original
              ValueListenableBuilder<int>(
                valueListenable: Tools.tick,
                builder: (context, _, __) {
                  final tl = Tools.translationOf(m.id);
                  if (tl == null) return const SizedBox.shrink();
                  return GestureDetector(
                    onTap: () => Tools.hideTranslation(m.id),
                    child: Container(
                      margin: const EdgeInsets.only(top: 6, bottom: 2),
                      padding: const EdgeInsets.fromLTRB(9, 5, 9, 6),
                      decoration: BoxDecoration(
                        color: onAccent ? const Color(0x1FFFFFFF) : C.accentSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.translate_rounded, size: 13, color: onAccent ? const Color(0xCCFFFFFF) : C.accent),
                          const SizedBox(width: 4),
                          AutoText(context.tr('ترجمه · بزن تا بسته بشه', 'Translation · tap to hide'), style: TextStyle(fontSize: 12, color: onAccent ? const Color(0xCCFFFFFF) : C.accent)),
                        ]),
                        const SizedBox(height: 2),
                        AutoText(tl, textDirection: dirOf(tl), style: TextStyle(fontSize: 15, height: 1.4, color: ink)),
                      ]),
                    ),
                  );
                },
              ),
            ]),
          ),
        );
    }

    // a photo, a video, a sticker or a round video: the name and the quote sit over it
    if (head != null && (m.kind == MsgKind.photo || m.kind == MsgKind.video)) {
      final cap = m.text.trim();
      final w = m.kind == MsgKind.video && !preview && cap.isNotEmpty && cap != 'ویدیو' && cap != 'Video' ? math.min(maxW, 270.0) : mediaFit(m.width, m.height, maxW).width;
      body = Container(
        width: w,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: mine ? C.mineBubble : C.card, borderRadius: _radius(mine), border: mine ? null : Border.all(color: C.edge)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.fromLTRB(10, 6, 10, 3), child: head),
          body,
        ]),
      );
    } else if (head != null && (m.kind == MsgKind.sticker || m.kind == MsgKind.videoNote)) {
      body = Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Container(
          constraints: const BoxConstraints(maxWidth: 230),
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.fromLTRB(10, 5, 10, 3),
          decoration: BoxDecoration(color: mine ? C.mineBubble : C.card, borderRadius: BorderRadius.circular(12)),
          child: head,
        ),
        body,
      ]);
    }

    if (highlight) {
      body = TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 0),
        duration: Duration(milliseconds: 1400),
        curve: Curves.easeIn,
        builder: (context, v, child) => Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            boxShadow: [BoxShadow(color: C.accent.withAlpha((110 * v).round()), blurRadius: 18 * v, spreadRadius: 2 * v)],
          ),
          child: child,
        ),
        child: body,
      );
    }

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        if (bot && !preview) ...[
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.smart_toy_outlined, size: 13, color: C.sub),
              SizedBox(width: 4),
              AutoText(context.tr('پاسخ خودکار', 'Auto-reply'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: C.sub)),
            ]),
          ),
          SizedBox(height: 3),
        ],
        body,
        if (m.buttons != null && m.buttons!.isNotEmpty && !preview) MsgButtons(conv: conv, message: m, width: maxW),
        // only under a shared post / reel / story (not on every message)
        if (m.link != null && !preview && (m.kind == MsgKind.photo || m.kind == MsgKind.video) && _LinkChip.isPost(m.link!)) _LinkChip(url: m.link!, mine: mine),
        if (m.reaction != null)
          Transform.translate(
            offset: Offset(0, -6),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: TweenAnimationBuilder<double>(
                key: ValueKey(m.reaction),
                tween: Tween(begin: 0.3, end: 1),
                duration: Duration(milliseconds: 420),
                curve: Curves.elasticOut,
                builder: (context, v, child) => Transform.scale(scale: v, child: child),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: C.card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: C.line),
                    boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 6, offset: Offset(0, 2))],
                  ),
                  child: AutoText(m.reaction!, style: TextStyle(fontSize: 14)),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  static Widget _under(Widget? head, Widget child) =>
      head == null ? child : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [head, child]);

  static List<double> _wave = [7, 13, 19, 11, 17, 20, 9, 15, 19, 8, 13, 20, 17, 10, 6, 14, 18, 11, 7, 5];
}

/// "Open in Instagram" under a shared post / reel or a message only Instagram shows.
class _LinkChip extends StatelessWidget {
  const _LinkChip({required this.url, required this.mine});

  final String url;
  final bool mine;

  static final _post = RegExp(r'instagram\.com/(p|reel|reels|tv|stories)/', caseSensitive: false);
  static bool isPost(String url) => _post.hasMatch(url);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Tap(
        scale: 0.92,
        label: context.tr('باز کردن تو اینستاگرام', 'Open in Instagram'),
        onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: squircle(color: C.chip, radius: 9),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            BrandIcon(channel: Channel.ig, size: 11),
            const SizedBox(width: 4),
            AutoText('Instagram', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: C.sub2)),
            const SizedBox(width: 2),
            Icon(Icons.north_east_rounded, size: 10, color: C.sub2),
          ]),
        ),
      ),
    );
  }
}

/// What sits over a message inside its bubble: who wrote it (in a group), «فوروارد از …», and the
/// message it answers. [of] is null when there's nothing to say, so other bubbles stay as they were.
class BubbleHead extends StatelessWidget {
  const BubbleHead._({required this.conv, required this.message, required this.name, this.onQuoteTap});

  static Widget? of(Conversation conv, Message m, {bool name = false, void Function(String id)? onQuoteTap}) {
    final who = name && m.fromName != null;
    // not loaded and not from Telegram: nothing to fetch it with
    final quote = m.quoteBody != null || (m.replyToId != null && (conv.id.startsWith('tg:') || conv.byId(m.replyToId) != null));
    if (!who && m.forwarded == null && !quote) return null;
    return BubbleHead._(conv: conv, message: m, name: who, onQuoteTap: onQuoteTap);
  }

  final Conversation conv;
  final Message message;
  final bool name;
  final void Function(String id)? onQuoteTap;

  @override
  Widget build(BuildContext context) {
    final m = message;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (name)
        Padding(
          padding: const EdgeInsets.only(bottom: 1),
          // an anonymous admin has a title of their own
          child: AutoText(m.sign == null ? m.fromName! : '${m.fromName} · ${m.sign}',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.3, fontWeight: FontWeight.w700, color: nameTone(m.fromId ?? m.fromName!))),
        ),
      if (m.forwarded != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: AutoText(context.tr('فوروارد از ${fsi}${m.forwarded}$pdi', 'Forwarded from ${fsi}${m.forwarded}$pdi'),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w600, color: C.accent)),
        ),
      if (m.replyToId != null || m.quoteBody != null) _Quote(conv: conv, message: m, onAccent: false, onTap: onQuoteTap),
    ]);
  }
}

/// The small round photo beside someone's messages in a group.
class SenderFace extends StatelessWidget {
  const SenderFace({super.key, required this.conv, required this.message, this.size = 32});
  final Conversation conv;
  final Message message;
  final double size;

  @override
  Widget build(BuildContext context) {
    final id = message.fromId ?? '';
    final name = message.fromName ?? '';
    final path = id.isEmpty ? null : context.store.hub.adapterFor(conv.channel).faceOf(id);
    final letters = Center(child: AutoText(initialsOf(name), style: TextStyle(color: Colors.white, fontSize: size * 0.38, fontWeight: FontWeight.w600, height: 1.1)));
    final tone = nameTone(id);
    return Semantics(
      label: name,
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(tone, Colors.white, 0.22)!, tone])),
        child: path == null
            ? letters
            : Image.file(File(path), width: size, height: size, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(), errorBuilder: (_, __, ___) => letters),
      ),
    );
  }
}

class _Quote extends StatelessWidget {
  _Quote({required this.conv, required this.message, required this.onAccent, this.onTap});

  final Conversation conv;
  final Message message;
  final bool onAccent;
  final void Function(String id)? onTap;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final id = message.replyToId;
    final part = message.quotePart?.replaceAll('\n', ' ').trim();
    // from another chat: only what came with it
    if (id == null) {
      final who = message.quoteName ?? '';
      return _box(context, who: who, text: part ?? message.quoteBody ?? '', ink: who.isEmpty ? C.accent : nameTone(who), lines: part == null ? 1 : 2);
    }
    final q = conv.byId(id) ?? conv.quoted[id];
    if (q == null) {
      if (conv.quoted.containsKey(id)) return _box(context, who: '', text: context.tr('پیام پاک شده', 'Deleted message'), ink: C.sub);
      if (!conv.id.startsWith('tg:')) return SizedBox.shrink();
      // an older one: asked from Telegram once
      WidgetsBinding.instance.addPostFrameCallback((_) => store.hub.adapterFor(conv.channel).loadQuote(conv, message));
      return _box(context, who: '', text: part ?? '…', ink: C.sub);
    }
    // D8 (20-12): the sender's own name in their own colour (Telegram), not «You»
    final tgMe = conv.id.startsWith('tg:') ? (TelegramService.I.me?['first_name']?.toString() ?? '') : '';
    final who = q.sender == Sender.customer ? (q.fromName ?? store.customer(conv.customerId).first(fa)) : (tgMe.isNotEmpty ? tgMe : (store.settings.shopTitle.isNotEmpty ? store.settings.shopTitle : context.tr('شما', 'You')));
    final text = switch (q.kind) {
      MsgKind.photo => q.caption.isNotEmpty ? q.caption : context.tr('📷 عکس', '📷 Photo'),
      MsgKind.video => q.caption.isNotEmpty ? q.caption : context.tr('🎬 ویدیو', '🎬 Video'),
      MsgKind.videoNote => context.tr('⏺ ویدیو مسیج', '⏺ Video message'),
      MsgKind.voice => '${context.tr('🎤 پیام صوتی', '🎤 Voice message')} ${mmssOf(context, q.duration)}',
      MsgKind.audio => '🎵 ${q.title ?? q.fileName ?? ''}${(q.performer ?? '').isEmpty ? '' : ' — ${q.performer}'}',
      MsgKind.file => '📎 ${q.fileName ?? q.text}',
      MsgKind.sticker => '${q.text} ${context.tr('استیکر', 'Sticker')}',
      _ => q.show(fa).replaceAll('\n', ' '),
    };
    final thumbPath = q.kind == MsgKind.photo ? q.localPath : q.thumbPath;
    final hasThumb = thumbPath != null && File(Media.resolve(thumbPath)).existsSync();
    final ink = q.sender == Sender.customer ? nameTone(q.fromId ?? conv.customerId) : C.accent;
    return _box(context, who: q.wholeNote ? '' : who, text: part ?? text, ink: ink, thumb: hasThumb ? Media.resolve(thumbPath!) : null, onTap: onTap == null ? null : () => onTap!(id), lines: part == null ? 1 : 2);
  }

  Widget _box(BuildContext context, {required String who, required String text, required Color ink, String? thumb, VoidCallback? onTap, int lines = 1}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: EdgeInsets.only(bottom: 5, top: 2),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: ink.withAlpha(C.dark ? 40 : 26), borderRadius: BorderRadius.circular(8)),
        child: IntrinsicHeight(
          child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(width: 3, color: ink),
            if (thumb != null)
              Padding(
                padding: EdgeInsets.fromLTRB(6, 5, 0, 5),
                child: ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.file(File(thumb), width: 34, height: 34, cacheWidth: 120, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(width: 34, height: 34, color: C.chip, child: Icon(Icons.image_outlined, size: 17, color: C.sub)))),
              ),
            Flexible(
              child: Padding(
                padding: EdgeInsets.fromLTRB(8, 4, 8, 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  if (who.isNotEmpty) AutoText(who, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: ink)),
                  AutoText(text, maxLines: lines, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: onAccent ? Color(0xE6FFFFFF) : C.sub2)),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}


/// Why a message failed, and "send again".
void showSendError(BuildContext context, Conversation c, Message m) {
  final fa = AppScope.read(context).isFa;
  final reason = (m.error ?? '').isEmpty ? (fa ? 'دلیل نامشخص' : 'Unknown reason') : m.error!;
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.error_rounded, color: C.red),
            const SizedBox(width: 8),
            AutoText(fa ? 'ارسال نشد' : 'Not sent', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
          ]),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: squircle(color: C.field, radius: 12),
            child: SelectableText(reason, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 13, color: C.text2)),
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: fa ? 'ارسال دوباره' : 'Send again',
            icon: Icons.refresh_rounded,
            onTap: () {
              Navigator.of(ctx).pop();
              AppScope.read(context).resend(c, m);
            },
          ),
        ]),
      ),
    ),
  );
}


bool _isEmojiRune(int r) =>
    (r >= 0x1F000 && r <= 0x1FAFF) || // emoji, flags, skin tones
    (r >= 0x2600 && r <= 0x27BF) || // symbols & dingbats (☀ ❤ ✨)
    (r >= 0x2B00 && r <= 0x2BFF) || // ⭐ ⬆
    r == 0x200D || r == 0xFE0F || // joiner, emoji style
    (r >= 0xE0020 && r <= 0xE007F) || // tag sequences
    r == 0x3030 || r == 0x303D || r == 0x3297 || r == 0x3299 || r == 0x00A9 || r == 0x00AE || r == 0x203C || r == 0x2049;

bool _emojiOnly(String s) {
  final t = s.trim();
  if (t.isEmpty || t.length > 48) return false;
  for (final r in t.runes) {
    if (r == 0x20) continue;
    if (!_isEmojiRune(r)) return false;
  }
  final n = _emojiCount(t);
  // up to 6 emoji go without a bubble (more than 3 a bit smaller)
  return n >= 1 && n <= 6;
}

int _emojiCount(String s) => s.trim().characters.where((c) => c.trim().isNotEmpty).length;


void _stickerBurst(BuildContext context, Message m) {
  if (m.stickerFormat != 'tgs') return;
  HapticFeedback.mediumImpact();
  showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'sticker',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (ctx, _, __) {
      Future<void>.delayed(const Duration(milliseconds: 2600), () {
        if (ctx.mounted && Navigator.of(ctx).canPop()) Navigator.of(ctx).pop();
      });
      return GestureDetector(
        onTap: () => Navigator.of(ctx).pop(),
        child: Center(child: SizedBox(width: 320, height: 320, child: StickerView(message: m))),
      );
    },
    transitionBuilder: (_, a, __, child) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: FadeTransition(opacity: a, child: child)),
  );
}


/// Time + delivery ticks on photos, videos, albums and stickers (like Telegram).
Widget mediaMeta(Message m, bool fa) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: const Color(0x8C17171C), borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(clock(m.at, fa), style: const TextStyle(fontSize: 12, color: Colors.white)),
        if (m.mine) ...[
          const SizedBox(width: 3),
          Icon(
            switch (m.status) {
              0 => Icons.schedule_rounded,
              1 => Icons.done_rounded,
              -1 => Icons.error_outline_rounded,
              _ => Icons.done_all_rounded,
            },
            size: 14,
            color: m.status == -1 ? const Color(0xFFFF6B6B) : Colors.white,
          ),
        ],
      ]),
    ),
  );
}


Widget _sizePill(Message m) => BytesLabel(message: m, pill: true, style: const TextStyle(fontSize: 12, color: Colors.white));


/// A bot's / page's buttons under its message, like Telegram: rows of rounded keys.
/// Link → opens it; bot button → asks the bot (its answer shows as a toast);
/// keyboard / quick reply → sends that text in this chat.
class MsgButtons extends StatefulWidget {
  const MsgButtons({super.key, required this.conv, required this.message, this.width = 300});
  final Conversation conv;
  final Message message;

  /// As wide as the message above (every row the same width).
  final double width;

  @override
  State<MsgButtons> createState() => _MsgButtonsState();
}

class _MsgButtonsState extends State<MsgButtons> {
  String? _busy;

  Future<void> _press(MsgButton b) async {
    final store = AppScope.read(context);
    HapticFeedback.selectionClick();
    switch (b.type) {
      case 'url':
        final u = Uri.tryParse(b.data ?? '');
        if (u != null) await launchUrl(u, mode: LaunchMode.externalApplication);
      case 'text':
        // your own page's quick replies / buttons are for the customer to tap
        if (widget.message.mine) {
          toast(context, context.tr('این دکمه‌ها برای طرف مقابله', 'These buttons are for the other person'));
          return;
        }
        store.send(widget.conv, b.text);
      case 'callback':
        setState(() => _busy = b.text);
        final a = await store.hub.adapterFor(widget.conv.channel).pressButton(widget.conv, widget.message, b);
        if (!mounted) return;
        setState(() => _busy = null);
        if (a == null) {
          toast(context, context.tr('دکمه جواب نداد؛ دوباره بزن', 'The button didn’t answer — try again'));
        } else if (a.startsWith('http')) {
          final u = Uri.tryParse(a);
          if (u != null) await launchUrl(u, mode: LaunchMode.externalApplication);
        } else if (a.isNotEmpty) {
          toast(context, a);
        }
      default:
        toast(context, context.tr('این دکمه فقط تو اپ خود پیام‌رسان کار می‌کنه', 'This button only works in the messenger’s own app'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    // 13-12 (Q2): an even grid like Telegram — every row as wide as the message, same-size keys
    return SizedBox(
      width: math.min(widget.width, 320.0),
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final row in m.buttons!)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                for (var i = 0; i < row.length; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(
                    child: Tap(
                      scale: 0.96,
                      onTap: _busy != null ? null : () => _press(row[i]),
                      label: row[i].text,
                      child: Container(
                        height: 40,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: m.keyboard ? C.card : C.accentSoft,
                          border: m.keyboard ? Border.all(color: C.edge) : null,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                          if (_busy == row[i].text)
                            SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2, color: C.accent))
                          else
                            Flexible(
                              child: AutoText(row[i].text,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.accent)),
                            ),
                          if (row[i].type == 'url') ...[
                            const SizedBox(width: 4),
                            Icon(Icons.north_east_rounded, size: 13, color: C.accent),
                          ],
                        ]),
                      ),
                    ),
                  ),
                ],
              ]),
            ),
        ]),
      ),
    );
  }
}


/// D8 (20-12): a steady colour per person (Telegram's name colours), for names in quotes.
Color nameTone(String key) {
  const tones = [Color(0xFFD9534F), Color(0xFFE08A1E), Color(0xFF8E5BD8), Color(0xFF2FA35B), Color(0xFF2E8FBF), Color(0xFF3A6FD8), Color(0xFFD1488E)];
  var h = 0;
  for (final c in key.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return tones[h % tones.length];
}

/// D3 (20-12): a link's preview inside the bubble — a coloured bar, the site in colour,
/// the title bold, the description (3 lines). Tap opens the link.
class _LinkPreview extends StatelessWidget {
  const _LinkPreview({required this.p});
  final ({String url, String site, String title, String desc}) p;

  @override
  Widget build(BuildContext context) {
    final tone = C.accent;
    final body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (p.site.isNotEmpty) Text(p.site, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: dirOf(p.site), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tone)),
      if (p.title.isNotEmpty) Text(p.title, maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: dirOf(p.title), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink, height: 1.3)),
      if (p.desc.isNotEmpty) Text(p.desc, maxLines: 3, overflow: TextOverflow.ellipsis, textDirection: dirOf(p.desc), style: TextStyle(fontSize: 14, color: C.ink.withAlpha(210), height: 1.3)),
    ]);
    return GestureDetector(
      onTap: p.url.isEmpty ? null : () => launchUrl(Uri.parse(p.url), mode: LaunchMode.externalApplication),
      child: Container(
        margin: const EdgeInsets.only(top: 6, bottom: 2),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: tone.withAlpha(C.dark ? 40 : 24), borderRadius: BorderRadius.circular(8)),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(width: 3, color: tone),
            Flexible(child: Padding(padding: const EdgeInsets.fromLTRB(9, 6, 9, 7), child: body)),
          ]),
        ),
      ),
    );
  }
}


/// E9 (21-12): a photo / video's size in the chat, Telegram-like: it keeps its own shape —
/// wide stays wide, tall stays tall, square stays square — up to ~280 wide and ~340 high;
/// only extremes are trimmed (never thinner than 150 or lower than 120).
Size mediaFit(int w, int h, double maxW) {
  final mw = math.min(maxW, 280.0);
  const maxH = 340.0, minW = 150.0, minH = 120.0;
  if (w <= 0 || h <= 0) return Size(mw, 220);
  final r = w / h;
  var fw = mw, fh = fw / r;
  if (fh > maxH) {
    fh = maxH;
    fw = fh * r;
  }
  if (fw < minW) fw = minW;
  if (fh < minH) fh = minH;
  return Size(fw, fh);
}

/// E5 / E8 (21-12): a picture that has just arrived melts in from blur to sharp.
class BlurReveal extends StatelessWidget {
  const BlurReveal({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 0),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        builder: (_, t, c) => t < 0.01
            ? c!
            : ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 14 * t, sigmaY: 14 * t),
                child: Transform.scale(scale: 1 + 0.06 * t, child: c),
              ),
        child: child,
      );
}


/// E5 (21-12): a video's first frame as its cover (when no thumbnail came with it).
class VideoFrame extends StatefulWidget {
  const VideoFrame({super.key, required this.path, required this.fallback});
  final String path;
  final Widget fallback;

  @override
  State<VideoFrame> createState() => _VideoFrameState();
}

class _VideoFrameState extends State<VideoFrame> {
  VideoPlayerController? _c;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    final c = VideoPlayerController.file(File(widget.path));
    _c = c;
    c.initialize().then((_) async {
      await c.setVolume(0);
      await c.seekTo(const Duration(milliseconds: 200));
      if (mounted) setState(() => _ready = true);
    }).catchError((Object _) {});
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (!_ready || c == null || !c.value.isInitialized) return widget.fallback;
    return BlurReveal(
      child: FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c)),
      ),
    );
  }
}

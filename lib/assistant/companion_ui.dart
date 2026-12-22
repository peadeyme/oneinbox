import '../ui/glass.dart';
import 'pointer.dart';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../connection_status.dart';
import '../screens/splash_screen.dart' show InzoLogoPainter;
import '../theme.dart';
import '../widgets.dart' show Tap;
import '../ui/motion.dart';
import 'brain.dart';
import 'did.dart';
import 'memory.dart';
import 'companion.dart';

/// The assistant's face: a purple dot with two eyes (and the little red dot).
/// It breathes, blinks, grows a little while you speak and looks around while it thinks.
class NokteFace extends StatefulWidget {
  const NokteFace({super.key, this.size = 34});

  final double size;

  @override
  State<NokteFace> createState() => _NokteFaceState();
}

class _NokteFaceState extends State<NokteFace> with SingleTickerProviderStateMixin {
  late final _life = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();
  final _clock = Stopwatch()..start();

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_life, Companion.I]),
      builder: (_, __) => CustomPaint(
        size: Size.square(widget.size),
        painter: _FacePainter(phase: Companion.I.phase, level: Companion.I.level, time: _clock.elapsedMilliseconds / 1000),
      ),
    );
  }
}

class _FacePainter extends CustomPainter {
  _FacePainter({required this.phase, required this.level, required this.time});

  final CompanionPhase phase;
  final double level;
  final double time;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final c = Offset(w / 2, w / 2);
    final r = w * 0.40;
    var scale = 1 + 0.03 * math.sin(time * 2 * math.pi / 2.8);
    if (phase == CompanionPhase.hearing || phase == CompanionPhase.listening) scale = 1 + 0.12 * level;
    if (phase == CompanionPhase.speaking) scale = 1 + 0.05 * (0.5 + 0.5 * math.sin(time * 8));
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(scale);
    // a soft halo: brighter while you speak
    final halo = phase == CompanionPhase.hearing ? 0.16 + 0.2 * level : 0.10 + 0.06 * (0.5 + 0.5 * math.sin(time * 2.2));
    canvas.drawCircle(Offset.zero, r * (1.22 + 0.2 * level), Paint()..color = const Color(0xFF6A55F0).withValues(alpha: halo));
    canvas.drawCircle(
      Offset.zero,
      r,
      Paint()
        ..shader = const LinearGradient(begin: Alignment(-0.4, -1), end: Alignment(0.4, 1), colors: [Color(0xFF9C8BFF), Color(0xFF5A4BDB)])
            .createShader(Rect.fromCircle(center: Offset.zero, radius: r)),
    );
    final blink = (time % 3.6) < 0.14 ? 0.15 : 1.0;
    final look = phase == CompanionPhase.thinking ? math.sin(time * 2.2) * r * 0.16 : 0.0;
    final eyeW = r * 0.16, eyeH = r * 0.30 * blink;
    final eye = Paint()..color = Colors.white;
    for (final sx in [-1.0, 1.0]) {
      final e = Offset(sx * r * 0.24 + look, -r * 0.04);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: e, width: eyeW, height: eyeH), Radius.circular(eyeW / 2)), eye);
    }
    canvas.restore();
    final dot = Offset(w * 0.80, w * 0.18);
    canvas.drawCircle(dot, w * 0.11, Paint()..color = Colors.white);
    canvas.drawCircle(dot, w * 0.08, Paint()..color = const Color(0xFFE5484D));
  }

  @override
  bool shouldRepaint(_FacePainter old) => true;
}

/// Four little bars that follow your voice.
class _Waves extends StatelessWidget {
  const _Waves();

  @override
  Widget build(BuildContext context) {
    final c = Companion.I;
    final t = DateTime.now().millisecondsSinceEpoch / 1000;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < 4; i++)
        Container(
          width: 2.6,
          height: 4 + 10 * (c.phase == CompanionPhase.speaking ? (0.5 + 0.5 * math.sin(t * 9 + i)) : (c.level * (0.6 + 0.4 * math.sin(t * 11 + i * 1.7)).abs())),
          margin: const EdgeInsets.symmetric(horizontal: 1),
          decoration: BoxDecoration(color: const Color(0xFF7A6BF0), borderRadius: BorderRadius.circular(2)),
        ),
    ]);
  }
}

String _label(bool fa) => switch (Companion.I.phase) {
      CompanionPhase.hearing => _tail(Companion.I.heardSoFar) ?? (fa ? 'دارم می‌شنوم…' : 'Listening…'),
      CompanionPhase.thinking => fa ? 'یه لحظه…' : 'One moment…',
      CompanionPhase.speaking => fa ? 'دارم می‌گم' : 'Speaking',
      _ => fa ? 'گوش می‌دم' : 'Listening',
    };

/// The last few words being heard (on-phone model), short enough for the pill.
String? _tail(String t) {
  final w = t.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (w.isEmpty) return null;
  final last = w.length > 5 ? '… ${w.sublist(w.length - 5).join(' ')}' : w.join(' ');
  return last;
}

/// Over the whole app: the little pill at the top (when the header's logo isn't
/// on screen) and the card under it.
class CompanionHud extends StatefulWidget {
  const CompanionHud({super.key});

  @override
  State<CompanionHud> createState() => _CompanionHudState();
}

class _CompanionHudState extends State<CompanionHud> with SingleTickerProviderStateMixin {
  late final _tick = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();

  @override
  void dispose() {
    _tick.dispose();
    super.dispose();
  }

  /// A row the card names sits in the lower half of the screen (where the card would cover it).
  static bool _rowsLow(BuildContext context, CompanionCard card) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) return false;
    final h = MediaQuery.sizeOf(context).height;
    for (final it in card.items) {
      final id = it.convId;
      if (id == null) continue;
      final r = AsstTarget.rectOf('chat:$id');
      if (r != null && r.bottom > h * 0.42) return true;
    }
    return false;
  }

  /// Where the pointer is now (or its resting corner when it isn't shown).
  static Offset _anchor(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final p = AsstPointer.I;
    if (p.visible && p.pos != Offset.zero) return p.pos;
    return Offset(size.width - 34, size.height - MediaQuery.paddingOf(context).bottom - 150);
  }

  /// C4: where the pointer was when a card opened (the card doesn't chase it afterwards).
  static final _openedAt = Expando<Offset>();

  Widget _placed(BuildContext context, CompanionCard card, double top) {
    final size = MediaQuery.sizeOf(context);
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    final p = _openedAt[card] ??= _anchor(context);
    final w = math.min(size.width * 0.9, 380.0);
    // C2: you tapped the box → only a small «بفرستم؟» pill above the keyboard and the box
    if (card.tones && Companion.I.folded) {
      final fa = card.fa;
      return Stack(key: ValueKey('pill-${identityHashCode(card)}'), children: [
        Positioned(
          bottom: (kb > 0 ? kb : MediaQuery.paddingOf(context).bottom) + 76,
          right: 14,
          child: Tap(
            onTap: Companion.I.unfold,
            label: fa ? 'کارت بفرستم' : 'Send card',
            child: Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 14, offset: const Offset(0, 4))]),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 7, height: 7, decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Text(fa ? 'بفرستم؟' : 'Send it?', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.accent, fontFamily: 'Vazirmatn')),
              ]),
            ),
          ),
        ),
      ]);
    }
    // C3 (19-12): the «بفرستم؟» card of a chat opens at the top, under the chat's name — never
    // over the last messages, the box or the keyboard — and stays put
    if (card.tones) {
      final l = ((size.width - w) / 2).clamp(12.0, size.width).toDouble();
      return Stack(key: ObjectKey(card), children: [
        Positioned(top: top + 66, left: l, width: w, child: _CardView(key: ObjectKey(card), card: card, tailX: w / 2)),
      ]);
    }
    final left = (p.dx - w + 40).clamp(12.0, math.max(12.0, size.width - w - 12)).toDouble();
    // the message box, the keyboard and the bottom bar stay clear
    final floor = kb > 0 ? kb + 64 : MediaQuery.paddingOf(context).bottom + 150;
    final low = _rowsLow(context, card);
    final above = !low && p.dy > size.height * 0.45;
    final tailX = (p.dx - left).clamp(26.0, w - 26.0).toDouble();
    final view = _CardView(key: ObjectKey(card), card: card, tailX: tailX, tailDown: above ? true : (low ? null : false));
    if (low) return Stack(key: ObjectKey(card), children: [Positioned(top: top + 104, left: left, width: w, child: view)]);
    if (above) {
      final bottom = math.max(size.height - p.dy + 28, floor);
      return Stack(key: ObjectKey(card), children: [Positioned(bottom: bottom, left: left, width: w, child: view)]);
    }
    return Stack(key: ObjectKey(card), children: [Positioned(top: math.max(p.dy + 28, top + 8), left: left, width: w, child: view)]);
  }

  /// The free strip at the bottom: above the keyboard, a chat's box and its last message, or the tab bar.
  static double _low(BuildContext context) {
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    if (kb > 0) return kb + 72;
    return MediaQuery.paddingOf(context).bottom + (Companion.chatId != null ? 132 : 92);
  }

  Widget? _saidBar(Companion c) {
    if (!c.on) return null;
    final live = c.phase == CompanionPhase.hearing && c.heardSoFar.trim().isNotEmpty;
    final text = live ? c.heardSoFar.trim() : c.said;
    if (text.isEmpty) return null;
    final fa = c.fa;
    const cmd = Color(0xFFC9C1FF), msg = Color(0xFFFFD166);
    final base = TextStyle(fontFamily: 'Vazirmatn', fontSize: 16, height: 1.55, fontWeight: FontWeight.w600, color: Colors.white, decoration: TextDecoration.none);
    final parts = live || c.saidParts.isEmpty ? [(text, null)] : [for (final p in c.saidParts) (p.$1, p.$2)];
    return Center(
      key: const ValueKey('said'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Tap(
          onTap: live || c.saidParts.isEmpty ? null : () => Companion.I.fixHeard(c.said),
          label: fa ? 'بزن تا درستش کنی' : 'Tap to fix',
          child: Container(
            constraints: const BoxConstraints(minHeight: 54),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(color: const Color(0xFF211C38), borderRadius: BorderRadius.circular(28), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.22), blurRadius: 22, offset: const Offset(0, 8))]),
            child: Row(textDirection: fa ? TextDirection.rtl : TextDirection.ltr, children: [
              SizedBox(width: 24, height: 22, child: AnimatedBuilder(animation: _tick, builder: (_, __) => CustomPaint(painter: _BarsPainter(level: live ? c.level : 0, t: _tick.value, thinking: c.phase == CompanionPhase.thinking)))),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [for (final (x, m) in parts) TextSpan(text: x, style: TextStyle(color: m == null ? Colors.white : (m ? msg : cmd)))]),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
                  style: base,
                ),
              ),
              if (c.saidNote.isNotEmpty && !live) Text(c.saidNote.replaceAll('·', '').trim(), style: base.copyWith(fontSize: 11, color: Colors.white70)),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AnimatedBuilder(
      animation: Companion.I,
      builder: (context, _) {
        final c = Companion.I;
        final fa = c.card?.fa ?? c.fa;
        return DefaultTextStyle(
          style: TextStyle(fontFamily: 'Vazirmatn', decoration: TextDecoration.none, color: C.ink, fontSize: 14),
          child: Stack(children: [
          if (c.hint && !c.on)
            Positioned(
              top: top + 48,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(12)),
                    child: Directionality(
                      // a hint about the app: in the app's language (not the assistant's)
                      textDirection: Localizations.localeOf(context).languageCode == 'fa' ? TextDirection.rtl : TextDirection.ltr,
                      child: Text(Localizations.localeOf(context).languageCode == 'fa' ? 'لوگو رو نگه دار تا دستیار بیاد' : 'Hold the logo for the assistant',
                          style: TextStyle(fontSize: 12, color: C.accent, fontWeight: FontWeight.w600, fontFamily: 'Vazirmatn')),
                    ),
                  ),
                ),
              ),
            ),
          // 0.75 (19-12): the card grows out of the pointer, stays joined to it by a small tail, folds back
          // into it when it closes; it opens toward the free side and never over the message box / keyboard
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              reverseDuration: const Duration(milliseconds: 160),
              switchInCurve: Curves.easeOutBack,
              switchOutCurve: Curves.easeIn,
              layoutBuilder: (cur, prev) => Stack(children: [...prev, if (cur != null) cur]),
              transitionBuilder: (child, anim) {
                final size = MediaQuery.sizeOf(context);
                final p = _anchor(context);
                final a = Alignment(size.width == 0 ? 0 : (p.dx / size.width) * 2 - 1, size.height == 0 ? 0 : (p.dy / size.height) * 2 - 1);
                return FadeTransition(
                  opacity: anim,
                  child: ScaleTransition(scale: Tween(begin: 0.75, end: 1.0).animate(anim), alignment: a, child: child),
                );
              },
              child: c.card == null ? const SizedBox.shrink(key: ValueKey('no-card')) : _placed(context, c.card!, top),
            ),
          ),
          // NX2: a sentence with more than one job → its steps, ticked as they're done
          Positioned(
            left: 14,
            right: 14,
            bottom: _low(context) + (c.said.isEmpty && c.phase != CompanionPhase.hearing ? 0 : 68),
            child: IgnorePointer(
              child: _FadeUp(
                child: c.job == null ? null : Center(key: ObjectKey(c.job), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: _Steps(job: c.job!, fa: c.fa))),
              ),
            ),
          ),
          // NX3: what you say — live, then the command and the message in two colours (tap to fix)
          Positioned(
            left: 14,
            right: 14,
            bottom: _low(context),
            child: _FadeUp(child: _saidBar(c)),
          ),
        ]),
        );
      },
    );
  }

}

/// Comes up softly, goes down softly.
class _FadeUp extends StatelessWidget {
  const _FadeUp({this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: Motion.d(320),
        reverseDuration: Motion.d(200),
        switchInCurve: Springs.quick,
        switchOutCurve: Curves.easeOutCubic,
        layoutBuilder: (cur, prev) => Stack(alignment: Alignment.bottomCenter, children: [...prev, if (cur != null) cur]),
        transitionBuilder: (c, a) => FadeTransition(
          opacity: a.drive(Tween(begin: 0.0, end: 1.0)),
          child: AnimatedBuilder(animation: a, builder: (_, x) => Transform.translate(offset: Offset(0, 22 * (1 - a.value)), child: x), child: c),
        ),
        child: child ?? const SizedBox.shrink(key: ValueKey('none')),
      );
}

/// Four bars that follow the voice (still dots when it's quiet).
class _BarsPainter extends CustomPainter {
  const _BarsPainter({required this.level, required this.t, required this.thinking});

  final double level, t;
  final bool thinking;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFB9AEFF)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 4; i++) {
      final w = math.sin(t * 2 * math.pi * (thinking ? 1 : 2) + i * 1.6).abs();
      final h = thinking ? 2 + 5 * w : 1.5 + (size.height - 5) * (level * (0.45 + 0.55 * w)).clamp(0.0, 1.0);
      final x = 3 + i * 6.0;
      canvas.drawLine(Offset(x, (size.height - h) / 2), Offset(x, (size.height + h) / 2), p);
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => true;
}

/// NX2: the jobs of one sentence.
class _Steps extends StatelessWidget {
  const _Steps({required this.job, required this.fa});

  final AsstJob job;
  final bool fa;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(22), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.16), blurRadius: 26, offset: const Offset(0, 8))]),
        child: Directionality(
          textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < job.steps.length; i++)
              SizedBox(
                height: 36,
                child: Row(children: [
                  AnimatedSwitcher(
                    duration: Motion.d(260),
                    switchInCurve: Springs.pop,
                    transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                    child: i < job.done
                        ? Icon(Icons.check_circle_rounded, key: const ValueKey(1), size: 23, color: C.greenInk)
                        : job.failed && i == job.done
                            ? Icon(Icons.cancel_rounded, key: const ValueKey(2), size: 23, color: C.red)
                            : Icon(Icons.radio_button_unchecked_rounded, key: const ValueKey(0), size: 23, color: C.sub3),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(job.steps[i], maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, height: 1.5, color: C.ink, fontWeight: i == job.done ? FontWeight.w700 : FontWeight.w400))),
                ]),
              ),
          ]),
        ),
      );
}

class _CardView extends StatelessWidget {
  const _CardView({super.key, required this.card, this.tailX = 40, this.tailDown});

  final CompanionCard card;
  /// The small tail toward the pointer: where along the card (from the left), and on which edge
  /// (true: bottom, false: top, null: none).
  final double tailX;
  final bool? tailDown;

  @override
  Widget build(BuildContext context) {
    final fa = card.fa;
    final dir = fa ? TextDirection.rtl : TextDirection.ltr;
    return Directionality(
      textDirection: dir,
      child: Stack(clipBehavior: Clip.none, children: [
        Dismissible(
          key: ObjectKey(card),
          direction: DismissDirection.down,
          onDismissed: (_) => Companion.I.closeCard(),
          child: Material(
            color: Colors.transparent,
            // liquid glass (0.65)
            child: GlassBox(
              radius: 22,
              bend: GlassBend.text,
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (card.done)
                    Container(
                      width: 28,
                      height: 28,
                      decoration: const BoxDecoration(color: Color(0xFF2EAA5C), shape: BoxShape.circle),
                      child: const Icon(Icons.check_rounded, color: Colors.white, size: 18),
                    )
                  else if (card.tones)
                    Padding(padding: const EdgeInsets.only(top: 9), child: Container(width: 7, height: 7, decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle)))
                  else
                    const NokteFace(size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      // C10: one rewrite at a time, and the card says it's on it
                      Text(card.busy && card.tones ? (fa ? 'دارم می‌نویسم…' : 'Writing…') : card.title,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink, fontFamily: 'Vazirmatn', height: 1.5)),
                      if (card.sub.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(card.sub, maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.sub, fontFamily: 'Vazirmatn', height: 1.6)),
                        ),
                    ]),
                  ),
                  if (card.tones)
                    Tap(
                      onTap: Companion.I.no,
                      label: fa ? 'بستن (متن توی کادر می‌مونه)' : 'Close (the draft stays)',
                      // C15: a 44 px tap area around the small ×
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: Center(
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(color: C.line2.withValues(alpha: 0.6), shape: BoxShape.circle),
                            child: Icon(Icons.close_rounded, size: 17, color: C.sub),
                          ),
                        ),
                      ),
                    ),
                  if (card.photo != null && File(card.photo!).existsSync())
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 10),
                      child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.file(File(card.photo!), width: 46, height: 58, fit: BoxFit.cover, cacheWidth: 140)),
                    ),
                ]),
                // NX5: what was done, each with its way back
                for (final d in card.log)
                  Container(
                    constraints: const BoxConstraints(minHeight: 46),
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: C.line))),
                    child: Row(children: [
                      Expanded(
                        child: Text(d.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, height: 1.5, color: d.undone ? C.sub : C.ink, decoration: d.undone ? TextDecoration.lineThrough : TextDecoration.none)),
                      ),
                      if (d.undo != null)
                        Tap(
                          onTap: d.undone ? null : () => Companion.I.undoDid(d),
                          label: fa ? 'برگردون' : 'Undo',
                          child: Container(
                            height: 44,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Text(d.undone ? (fa ? 'برگشت ✓' : 'Undone ✓') : (fa ? 'برگردون' : 'Undo'),
                                style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700, color: d.undone ? C.greenInk : C.accent)),
                          ),
                        ),
                    ]),
                  ),
                if (card.items.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(spacing: 6, runSpacing: 6, children: [for (final it in card.items.take(4)) _chip(context, it)]),
                ],
                if (card.asks && card.tones) ...[
                  // X8: tones change the box, one button sends, × closes (the draft stays)
                  const SizedBox(height: 10),
                  Row(children: [
                    for (final (k, faL, enL) in const [('better', 'بهترش کن', 'Better'), ('friendly', 'صمیمی‌تر', 'Warmer'), ('formal', 'رسمی‌تر', 'Formal'), ('shorter', 'کوتاه‌تر', 'Shorter')]) ...[
                      Expanded(child: _tone(fa ? faL : enL, card.tone == k, card.busy, () => Companion.I.retone(k))),
                      if (k != 'shorter') const SizedBox(width: 6),
                    ],
                  ]),
                  const SizedBox(height: 10),
                  AsstTarget(id: 'card:yes', child: _button(card.yes ?? (fa ? 'بفرست' : 'Send'), true, card.busy, Companion.I.yes, height: 44)),
                ] else if (card.asks) ...[
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: AsstTarget(id: 'card:yes', child: _button(card.yes ?? (fa ? 'آره' : 'Yes'), true, card.busy, Companion.I.yes))),
                    const SizedBox(width: 8),
                    Expanded(child: AsstTarget(id: 'card:no', child: _button(card.no ?? (fa ? 'نه' : 'No'), false, false, Companion.I.no))),
                  ]),
                  const SizedBox(height: 6),
                  Text(fa ? 'بگو «آره» یا «نه»' : 'Say “yes” or “no”', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: C.sub, fontFamily: 'Vazirmatn')),
                ],
              ]),
            ),
          ),
        ),
        if (tailDown != null)
          Positioned(
            left: tailX - 9,
            top: tailDown! ? null : -9,
            bottom: tailDown! ? -9 : null,
            child: IgnorePointer(child: CustomPaint(size: const Size(18, 10), painter: _TailPainter(down: tailDown!, color: C.card))),
          ),
      ]),
    );
  }

  Widget _tone(String label, bool on, bool busy, VoidCallback onTap) {
    return Tap(
      onTap: busy ? null : onTap,
      label: label,
      child: Container(
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? C.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: on ? C.accent.withValues(alpha: 0.45) : C.line2),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: on ? C.accent : C.ink, fontFamily: 'Vazirmatn')),
          ),
        ),
      ),
    );
  }

  Widget _chip(BuildContext context, AsstItem it) {
    return GestureDetector(
      onTap: it.convId == null && it.customer == null ? null : () => _openItem(it),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(16)),
        child: Text(
          // a person: just the name; a number (today's summary): name · value
          [it.title, if (it.convId == null && it.trailing != null && it.trailing!.isNotEmpty) it.trailing!].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.ink, fontFamily: 'Vazirmatn'),
        ),
      ),
    );
  }

  void _openItem(AsstItem it) {
    final id = it.convId;
    if (id == null) return;
    HapticFeedback.selectionClick();
    // picked from «کدوم؟»: the words you said mean this chat from now on (13-12)
    if (AssistantBrain.lastChoices.contains(id) && AssistantBrain.lastChoiceWords.isNotEmpty) {
      AsstMemory.I.learnName(AssistantBrain.lastChoiceWords, id);
      AssistantBrain.lastChoices = [];
    }
    Companion.I.openChat(id);
  }

  Widget _button(String text, bool primary, bool busy, VoidCallback onTap, {double height = 44}) {
    return GestureDetector(
      onTap: busy ? null : onTap,
      child: Container(
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: primary ? const Color(0xFF5A4BDB) : C.accentSoft, borderRadius: BorderRadius.circular(20)),
        child: busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : Text(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: primary ? Colors.white : C.accent, fontFamily: 'Vazirmatn')),
      ),
    );
  }
}

/// The card's small curved tail toward the pointer.
class _TailPainter extends CustomPainter {
  const _TailPainter({required this.down, required this.color});

  final bool down;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final path = Path();
    if (down) {
      path.moveTo(0, 0);
      path.quadraticBezierTo(w * 0.42, 0, w * 0.5, h);
      path.quadraticBezierTo(w * 0.58, 0, w, 0);
    } else {
      path.moveTo(0, h);
      path.quadraticBezierTo(w * 0.42, h, w * 0.5, 0);
      path.quadraticBezierTo(w * 0.58, h, w, h);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.96));
  }

  @override
  bool shouldRepaint(_TailPainter old) => old.down != down || old.color != color;
}

/// The logo in the middle of the chats header. Hold it ~0.8 s: its ring closes,
/// and it turns into the assistant's dot (listening). Tap the dot to turn it off.
class CompanionLogo extends StatefulWidget {
  const CompanionLogo({super.key, required this.store});

  final AppState store;

  @override
  State<CompanionLogo> createState() => _CompanionLogoState();
}

class _CompanionLogoState extends State<CompanionLogo> with SingleTickerProviderStateMixin {
  late final AnimationController _hold = AnimationController(vsync: this, duration: const Duration(milliseconds: 800))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        _startedAt = DateTime.now();
        HapticFeedback.mediumImpact();
        // the floating assistant: the pointer comes out of the logo
        final box = context.findRenderObject() as RenderBox?;
        final from = box == null || !box.hasSize ? null : box.localToGlobal(box.size.center(Offset.zero));
        Companion.I.start(context, from: from);
        Future<void>.delayed(const Duration(milliseconds: 300), () {
          if (mounted) _hold.value = 0;
        });
      }
    });
  bool _visible = false;
  DateTime? _startedAt; // letting go after the hold is not a tap on the dot

  @override
  void initState() {
    super.initState();
    Companion.I.addListener(_changed);
    _maybeHint();
  }

  Future<void> _maybeHint() async {
    try {
      final p = await SharedPreferences.getInstance();
      final n = p.getInt('asst_hint_n') ?? 0;
      if (n >= 3) return;
      await p.setInt('asst_hint_n', n + 1);
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      if (mounted && _visible && !Companion.I.on) Companion.I.showHint();
    } catch (_) {}
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    Companion.I.removeListener(_changed);
    Companion.I.host(this, false);
    _hold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // on screen = the chats tab is showing and nothing is pushed over it
    final visible = Companion.I.homeTab == 0 && (ModalRoute.of(context)?.isCurrent ?? true);
    if (visible != _visible) {
      _visible = visible;
      WidgetsBinding.instance.addPostFrameCallback((_) => Companion.I.host(this, _visible));
    }
    final on = Companion.I.on;
    return Semantics(
      button: true,
      label: on ? context.tr('دستیار صوتی روشنه؛ بزن تا خاموش بشه', 'Voice assistant on — tap to turn off') : context.tr('نگه دار تا دستیار بیاد', 'Hold for the assistant'),
      child: Listener(
        onPointerDown: (_) {
          if (Companion.I.on) return;
          HapticFeedback.selectionClick();
          _hold.forward();
        },
        onPointerUp: (_) {
          if (_hold.status != AnimationStatus.completed) _hold.reverse();
        },
        onPointerCancel: (_) {
          if (_hold.status != AnimationStatus.completed) _hold.reverse();
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (_startedAt != null && DateTime.now().difference(_startedAt!).inMilliseconds < 1500) return;
            // on: the pointer is the way to turn it off (tap it)
            if (!Companion.I.on) Companion.I.showHint();
          },
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            transitionBuilder: (child, a) => ScaleTransition(scale: Tween(begin: 0.6, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: child)),
            child: AnimatedBuilder(
                    key: const ValueKey('logo'),
                    animation: _hold,
                    builder: (_, __) => Directionality(
                      textDirection: TextDirection.ltr,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        // L1 (16-12): the assistant's home. While it's on, the pointer itself is the
                        // logo here (it flies off as an arrow and comes back), so this one steps aside
                        AsstTarget(
                          id: 'home:logo',
                          child: Opacity(
                            opacity: Companion.I.on ? 0 : 1,
                            child: Container(
                              decoration: _hold.value > 0
                                  ? BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: const Color(0xFF7C69F0).withValues(alpha: 0.35 * _hold.value), blurRadius: 16)])
                                  : null,
                              child: CustomPaint(size: const Size.square(30), painter: InzoLogoPainter(dark: C.dark, fill: Curves.easeOutCubic.transform(_hold.value))),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        StatusWordmark(store: widget.store),
                      ]),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

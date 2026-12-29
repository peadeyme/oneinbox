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
import 'jobs.dart' show PlanRun;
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

/// Over the whole app: the little pill at the top (when the header's logo isn't
/// on screen) and the card under it.
class CompanionHud extends StatefulWidget {
  const CompanionHud({super.key});

  @override
  State<CompanionHud> createState() => _CompanionHudState();
}

class _CompanionHudState extends State<CompanionHud> with SingleTickerProviderStateMixin {
  late final _tick = AnimationController(vsync: this, duration: const Duration(seconds: 1));

  @override
  void initState() {
    super.initState();
    Companion.I.addListener(_changed);
  }

  @override
  void dispose() {
    Companion.I.removeListener(_changed);
    _tick.dispose();
    super.dispose();
  }

  /// The bars move only while it hears or thinks (24-12: it used to redraw all the time, even with
  /// nothing on screen).
  void _changed() {
    final c = Companion.I;
    final live = c.on && (c.phase == CompanionPhase.hearing || c.phase == CompanionPhase.thinking);
    if (live != _tick.isAnimating) live ? _tick.repeat() : _tick.stop();
    _find();
  }

  // ── E4 (24-12): it looks for a free place; its words never lie on a button ──
  Object? _for;
  double _up = 0;

  void _find() {
    final c = Companion.I;
    final Object? what = c.card != null && !c.card!.tones ? c.card : (c.said.isEmpty ? null : c.said);
    if (what == null) {
      _for = null;
      _up = 0;
      return;
    }
    if (identical(what, _for) || what == _for || !mounted) return;
    _for = what;
    _up = 0;
    if (MediaQuery.viewInsetsOf(context).bottom > 0) return;
    final size = MediaQuery.sizeOf(context);
    final h = what is CompanionCard ? (what.asks ? 210.0 : 150.0) : 56.0;
    final low = _low(context);
    var best = double.infinity;
    for (final up in const [0.0, 64.0, 128.0, 200.0, 280.0]) {
      final r = Rect.fromLTWH(14, size.height - low - up - h, size.width - 28, h);
      if (r.top < 120) break;
      // the lowest free one; a button under it weighs far more than being a bit higher
      final v = AsstScreen.covered(r) + up * 6;
      if (v < best - 1) {
        best = v;
        _up = up;
      }
    }
  }

  Widget _placed(BuildContext context, CompanionCard card, double top) {
    final size = MediaQuery.sizeOf(context);
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    final w = math.min(size.width - 24, 400.0);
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
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(22), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 14, offset: const Offset(0, 4))]),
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
    final left = (size.width - w) / 2;
    final view = _CardView(key: ObjectKey(card), card: card);
    // C3 (19-12): the «بفرستم؟» card of a chat opens at the top, under the chat's name — never
    // over the last messages, the box or the keyboard. U7 (22-12): everything else has one
    // place, just above the box or the tab bar (at the top while a sheet is open).
    if (card.tones || Companion.I.sheets > 0) return Stack(key: ObjectKey(card), children: [Positioned(top: top + (card.tones ? 66 : 8), left: left, width: w, child: view)]);
    return Stack(key: ObjectKey(card), children: [Positioned(bottom: _low(context) + (kb > 0 ? 0 : _up), left: left, width: w, child: view)]);
  }

  /// The free strip at the bottom: above the keyboard, a chat's box and its last message, or the tab bar.
  static double _low(BuildContext context) {
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    if (kb > 0) return kb + 72;
    return MediaQuery.paddingOf(context).bottom + (Companion.chatId != null ? 132 : 92);
  }

  /// F10 / U7: one dark capsule, as wide as its words: what you're saying, a short answer
  /// (with ✓), or «دستیار خاموش شد» with the way back.
  Widget? _saidBar(Companion c) {
    final fa = c.fa;
    final off = !c.on && c.offUntil != null;
    if (!c.on && !off) return null;
    // a card is up: one thing at a time
    if (c.card != null) return null;
    final live = c.on && c.phase == CompanionPhase.hearing;
    final words = live ? c.liveText : '';
    final text = off ? (fa ? 'دستیار خاموش شد' : 'Assistant is off') : (words.isNotEmpty ? words : c.said);
    if (text.isEmpty) return null;
    const cmd = Color(0xFFC9C1FF), msg = Color(0xFFFFD166);
    final base = TextStyle(fontFamily: 'Vazirmatn', fontSize: 16, height: 1.5, fontWeight: FontWeight.w600, color: Colors.white, decoration: TextDecoration.none);
    final mine = words.isEmpty && !off && c.saidParts.isNotEmpty;
    final parts = mine ? [for (final p in c.saidParts) (p.$1, p.$2 as bool?)] : [(text, null as bool?)];
    final info = off || (words.isEmpty && c.saidInfo);
    return Center(
      key: ValueKey(off ? 'off' : 'said'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        // G8 (23-12): a tap or a swipe sends its own messages away
        child: GestureDetector(
          onVerticalDragEnd: off ? null : (_) => Companion.I.clearSaid(),
          child: Tap(
          onTap: mine ? () => Companion.I.fixHeard(c.said) : (info && !off ? Companion.I.clearSaid : null),
          label: mine ? (fa ? 'بزن تا درستش کنی' : 'Tap to fix') : (info && !off ? (fa ? 'ببند' : 'Close') : null),
          child: AnimatedSize(
            duration: Motion.d(200),
            curve: Curves.easeOutCubic,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: EdgeInsets.fromLTRB(16, 7, off ? 6 : 16, 7),
              decoration: BoxDecoration(color: const Color(0xFF211C38), borderRadius: BorderRadius.circular(26), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.22), blurRadius: 22, offset: const Offset(0, 8))]),
              child: Row(mainAxisSize: MainAxisSize.min, textDirection: off ? TextDirection.ltr : (fa ? TextDirection.rtl : TextDirection.ltr), children: [
                if (!info) ...[
                  SizedBox(width: 24, height: 22, child: AnimatedBuilder(animation: _tick, builder: (_, __) => CustomPaint(painter: _BarsPainter(level: live ? c.level : 0, t: _tick.value, thinking: c.phase == CompanionPhase.thinking)))),
                  const SizedBox(width: 10),
                ] else if (c.saidDone && !off) ...[
                  const Icon(Icons.check_circle_rounded, size: 20, color: Color(0xFF7BE0A8)),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text.rich(
                    TextSpan(children: [for (final (x, m) in parts) TextSpan(text: x, style: TextStyle(color: m == null ? Colors.white : (m ? msg : cmd)))]),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
                    style: base,
                  ),
                ),
                if (off) ...[
                  const SizedBox(width: 8),
                  Tap(
                    onTap: Companion.I.backOn,
                    label: fa ? 'برگردون' : 'Undo',
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Text(fa ? 'برگردون' : 'Undo', style: base.copyWith(fontSize: 15, color: cmd)),
                    ),
                  ),
                ],
              ]),
            ),
          ),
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
        final up = c.sheets > 0;
        return AsstOwn(child: DefaultTextStyle(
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
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              reverseDuration: const Duration(milliseconds: 160),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeIn,
              layoutBuilder: (cur, prev) => Stack(children: [...prev, if (cur != null) cur]),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: ScaleTransition(scale: Tween(begin: 0.92, end: 1.0).animate(anim), alignment: up ? Alignment.topCenter : Alignment.bottomCenter, child: child),
              ),
              child: c.card == null ? const SizedBox.shrink(key: ValueKey('no-card')) : _placed(context, c.card!, top),
            ),
          ),
          // NX2: a sentence with more than one job → its steps, ticked as they're done
          Positioned(
            left: 14,
            right: 14,
            bottom: _low(context) + (c.card != null && c.sheets == 0 ? _up + 240 : (c.said.isEmpty && c.phase != CompanionPhase.hearing ? 0 : _up + 68)),
            // E3 (24-12): one thin bar, «۲ از ۴», with stop and «برگردون»; a tap shows the steps
            child: ValueListenableBuilder(
              valueListenable: PlanRun.I,
              builder: (context, plan, _) => _FadeUp(
                child: plan == null && c.job == null
                    ? null
                    : Center(
                        key: ValueKey(plan == null ? 'job' : 'plan'),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: _Steps(steps: plan?.steps ?? c.job!.steps, done: plan?.done ?? c.job!.done, failed: plan?.failed ?? c.job!.failed, plan: plan != null, fa: c.fa),
                        ),
                      ),
              ),
            ),
          ),
          // NX3: what you say — live, then the command and the message in two colours (tap to fix)
          Positioned(
            left: 14,
            right: 14,
            top: up ? top + 8 : null,
            bottom: up ? null : _low(context) + (MediaQuery.viewInsetsOf(context).bottom > 0 ? 0 : _up),
            child: _FadeUp(child: _saidBar(c)),
          ),
        ]),
        ));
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
        // what's fading out takes no touch (it lay over the card's buttons for a moment)
        layoutBuilder: (cur, prev) => Stack(alignment: Alignment.bottomCenter, children: [for (final p in prev) IgnorePointer(key: p.key, child: p), if (cur != null) cur]),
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
class _Steps extends StatefulWidget {
  const _Steps({required this.steps, required this.done, required this.failed, required this.plan, required this.fa});

  final List<String> steps;
  final int done;
  final bool failed, plan, fa;

  @override
  State<_Steps> createState() => _StepsState();
}

class _StepsState extends State<_Steps> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final fa = w.fa;
    final n = w.steps.length;
    final over = w.done >= n || w.failed;
    final now = w.steps.isEmpty ? '' : w.steps[w.done.clamp(0, n - 1)];
    final back = w.plan && over && PlanRun.undoable.isNotEmpty;
    final count = fa ? '${faDigits('${(w.done + (over ? 0 : 1)).clamp(0, n)}')} از ${faDigits('$n')}' : '${(w.done + (over ? 0 : 1)).clamp(0, n)} of $n';
    Widget act(String text, VoidCallback onTap, Color ink) => Tap(
          onTap: onTap,
          label: text,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(text, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700, color: ink)),
          ),
        );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.edge), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.14), blurRadius: 22, offset: const Offset(0, 6))]),
      child: Directionality(
        textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_open)
            for (var i = 0; i < n; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SizedBox(
                  height: 34,
                  child: Row(children: [
                    Icon(i < w.done ? Icons.check_circle_rounded : (w.failed && i == w.done ? Icons.cancel_rounded : Icons.radio_button_unchecked_rounded),
                        size: 20, color: i < w.done ? C.greenInk : (w.failed && i == w.done ? C.red : C.sub3)),
                    const SizedBox(width: 10),
                    Expanded(child: Text(w.steps[i], maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, height: 1.5, color: C.ink))),
                  ]),
                ),
              ),
          Row(children: [
            const SizedBox(width: 14),
            Expanded(
              child: Tap(
                onTap: () => setState(() => _open = !_open),
                label: fa ? 'مرحله‌ها' : 'Steps',
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    w.failed ? (fa ? 'همین‌جا نگه داشتم · $count' : 'Stopped here · $count') : (w.done >= n ? (fa ? 'همه انجام شد ✓' : 'All done ✓') : '$count · $now'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, height: 1.5, fontWeight: FontWeight.w600, color: C.ink),
                  ),
                ),
              ),
            ),
            if (!over) act(fa ? 'بسه' : 'Stop', Companion.I.stopAll, C.red) else if (back) act(fa ? 'برگردون' : 'Undo', PlanRun.undoAll, C.accent) else const SizedBox(width: 14),
          ]),
          TweenAnimationBuilder<double>(
            tween: Tween(end: n == 0 ? 0.0 : w.done / n),
            duration: Motion.d(300),
            builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 3, backgroundColor: C.line2, color: w.failed ? C.red : const Color(0xFF2F6FED)),
          ),
        ]),
      ),
    );
  }
}

class _CardView extends StatelessWidget {
  const _CardView({super.key, required this.card});

  final CompanionCard card;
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
            // F6: solid — a see-through card over the tabs and rows was hard to read
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: C.edge), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 28, offset: const Offset(0, 10))]),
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
                          // a report or a caption is read here too: it scrolls, up to a third of the screen
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.32),
                            child: SingleChildScrollView(child: Text(card.sub, style: TextStyle(fontSize: 14, color: C.text2, fontFamily: 'Vazirmatn', height: 1.65))),
                          ),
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
                  if (card.pick)
                    for (final (i, it) in card.items.take(4).indexed) _choice(context, it, i + 1)
                  else
                    Wrap(spacing: 6, runSpacing: 6, children: [for (final it in card.items.take(4)) _chip(context, it)]),
                ],
                if (card.chips.isNotEmpty || card.copy.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final (label, cmd) in card.chips) _next(label, () => Companion.I.chip(cmd), card.busy),
                    if (card.copy.isNotEmpty)
                      _next(fa ? 'کپی' : 'Copy', () {
                        Clipboard.setData(ClipboardData(text: card.copy));
                        HapticFeedback.mediumImpact();
                        Companion.I.tell(fa ? 'کپی شد' : 'Copied', ms: 1500);
                      }, false),
                    if (!card.asks) _next(fa ? 'ببند' : 'Close', Companion.I.closeCard, false),
                  ]),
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
      ]),
    );
  }

  /// A next step («بذارش رو پست»).
  Widget _next(String label, VoidCallback onTap, bool busy) => Tap(
        onTap: busy ? null : onTap,
        label: label,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(20)),
          child: Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, height: 1.5, fontWeight: FontWeight.w600, color: C.accent)),
        ),
      );

  Widget _tone(String label, bool on, bool busy, VoidCallback onTap) {
    return Tap(
      onTap: busy ? null : onTap,
      label: label,
      child: Container(
        height: 40,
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
            child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? C.accent : C.ink, fontFamily: 'Vazirmatn')),
          ),
        ),
      ),
    );
  }

  /// F6: one of «کدوم؟», with the number you say for it.
  Widget _choice(BuildContext context, AsstItem it, int n) => Tap(
        onTap: () => _openItem(it),
        label: it.title,
        child: SizedBox(
          height: 48,
          child: Row(children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: Color(0xFF5A4BDB), shape: BoxShape.circle),
              child: Text(card.fa ? faDigits('$n') : '$n', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, height: 1.2, fontWeight: FontWeight.w700, color: Colors.white)),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 16, fontWeight: FontWeight.w600, color: C.ink))),
            if (it.subtitle.isNotEmpty) Text(it.subtitle, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, color: C.sub)),
          ]),
        ),
      );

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
          // opens again softly (it used to jump open in one frame)
          if (mounted) _hold.animateBack(0, duration: const Duration(milliseconds: 280), curve: Curves.easeInOut);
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
            Companion.I.on ? Companion.I.askOff() : Companion.I.showHint();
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
                        // F13 (22-12): the logo stays where it is; the pointer rests right on it
                        // and only a copy flies off to work
                        AsstTarget(
                          id: 'home:logo',
                          child: Container(
                            decoration: _hold.value > 0
                                ? BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: const Color(0xFF7C69F0).withValues(alpha: 0.35 * _hold.value), blurRadius: 16)])
                                : null,
                            child: ValueListenableBuilder<bool>(
                              valueListenable: AsstPointer.onLogo,
                              builder: (_, covered, __) => Opacity(
                                opacity: covered ? 0 : 1,
                                child: CustomPaint(size: const Size.square(30), painter: InzoLogoPainter(dark: C.dark, fill: Curves.easeOutCubic.transform(_hold.value))),
                              ),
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

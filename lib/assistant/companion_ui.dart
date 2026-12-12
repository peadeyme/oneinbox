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
import 'brain.dart' show AsstItem;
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
          // the dot's pill, only where the header logo can't be it
          Positioned(
            top: top + 6,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: !(c.on && !c.hasHost),
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 220),
                opacity: c.on && !c.hasHost ? 1 : 0,
                child: Center(child: _pill(fa)),
              ),
            ),
          ),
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
          if (c.card != null)
            Positioned(
              top: top + 50,
              left: 12,
              right: 12,
              child: _CardView(key: ObjectKey(c.card), card: c.card!),
            ),
        ]),
        );
      },
    );
  }

  Widget _pill(bool fa) {
    return GestureDetector(
      onTap: Companion.I.tapDot,
      child: AnimatedBuilder(
        animation: _tick,
        builder: (_, __) => Container(
          height: 34,
          padding: const EdgeInsets.only(left: 6, right: 12),
          decoration: BoxDecoration(
            color: C.card.withValues(alpha: 0.97),
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: const Color(0xFF5A4BDB).withValues(alpha: 0.16)),
            boxShadow: [BoxShadow(color: const Color(0xFF5A4BDB).withValues(alpha: 0.18 + 0.15 * Companion.I.level), blurRadius: 18, offset: const Offset(0, 6))],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const NokteFace(size: 24),
            const SizedBox(width: 6),
            Directionality(
              textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
              child: Text(_label(fa), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF4B3FC0), fontFamily: 'Vazirmatn')),
            ),
            const SizedBox(width: 8),
            const _Waves(),
          ]),
        ),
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
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, -8 * (1 - v)), child: child)),
        child: Dismissible(
          key: ObjectKey(card),
          direction: DismissDirection.up,
          onDismissed: (_) => Companion.I.closeCard(),
          child: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: C.card,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: const Color(0xFF5A4BDB).withValues(alpha: 0.16)),
                boxShadow: [BoxShadow(color: const Color(0xFF3C2DAA).withValues(alpha: 0.22), blurRadius: 30, offset: const Offset(0, 12))],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (card.done)
                    Container(
                      width: 28,
                      height: 28,
                      decoration: const BoxDecoration(color: Color(0xFF2EAA5C), shape: BoxShape.circle),
                      child: const Icon(Icons.check_rounded, color: Colors.white, size: 18),
                    )
                  else
                    const NokteFace(size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(card.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink, fontFamily: 'Vazirmatn', height: 1.5)),
                      if (card.sub.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(card.sub, maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.sub, fontFamily: 'Vazirmatn', height: 1.6)),
                        ),
                    ]),
                  ),
                  if (card.photo != null && File(card.photo!).existsSync())
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 10),
                      child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.file(File(card.photo!), width: 46, height: 58, fit: BoxFit.cover, cacheWidth: 140)),
                    ),
                ]),
                if (card.items.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(spacing: 6, runSpacing: 6, children: [for (final it in card.items) _chip(context, it)]),
                ],
                if (card.asks) ...[
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: AsstTarget(id: 'card:yes', child: _button(card.yes ?? (fa ? 'آره' : 'Yes'), true, card.busy, Companion.I.yes))),
                    const SizedBox(width: 8),
                    Expanded(child: AsstTarget(id: 'card:no', child: _button(card.no ?? (fa ? 'نه' : 'No'), false, false, Companion.I.no))),
                  ]),
                  const SizedBox(height: 6),
                  Text(fa ? 'بگو «آره» یا «نه»' : 'Say “yes” or “no”', textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: C.sub, fontFamily: 'Vazirmatn')),
                ],
              ]),
            ),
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
    Companion.I.openChat(id);
  }

  Widget _button(String text, bool primary, bool busy, VoidCallback onTap) {
    return GestureDetector(
      onTap: busy ? null : onTap,
      child: Container(
        height: 40,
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
        Companion.openAssistant?.call(); // the assistant's chat, keyboard up (voice is a button there)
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
            Companion.I.on ? Companion.I.tapDot() : Companion.I.showHint();
          },
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            transitionBuilder: (child, a) => ScaleTransition(scale: Tween(begin: 0.6, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: child)),
            child: on
                ? Row(key: const ValueKey('dot'), mainAxisSize: MainAxisSize.min, children: [
                    const NokteFace(size: 36),
                    const SizedBox(width: 6),
                    AnimatedBuilder(
                      animation: Companion.I,
                      builder: (_, __) => Text(_label(Companion.I.fa), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: C.accent, fontFamily: 'Vazirmatn')),
                    ),
                  ])
                : AnimatedBuilder(
                    key: const ValueKey('logo'),
                    animation: _hold,
                    builder: (_, __) => Directionality(
                      textDirection: TextDirection.ltr,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                          decoration: _hold.value > 0
                              ? BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: const Color(0xFF7C69F0).withValues(alpha: 0.35 * _hold.value), blurRadius: 16)])
                              : null,
                          child: CustomPaint(size: const Size.square(30), painter: InzoLogoPainter(dark: C.dark, fill: Curves.easeOut.transform(_hold.value))),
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

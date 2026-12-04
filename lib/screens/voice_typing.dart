import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui show ImageFilter, ColorFilter, Gradient;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../media/shenava_stt.dart';
import '../net_type.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';

const _violet = Color(0xFF8B5CF6);
const _deep = Color(0xFF6D28D9);
const _pink = Color(0xFFDB2777);
const _sky = Color(0xFF60A5FA);

/// Where voice typing is.
enum DictPhase {
  /// Hearing you; words come in.
  listening,
  /// You let go; the last words are being written.
  writing,
  /// Done: drag down (or wait) and it goes into the box, or send it as a voice.
  ready,
}

/// Voice typing, over the chat: the messages dim and blur, a soft aurora rises from
/// the bottom and moves with your voice, and a sheet of liquid glass holds a live
/// wave, the words as they're understood (still-moving ones glow violet, settled ones
/// turn ink) and a liquid mic.
///
/// Gestures on the glass: drag down → into the box; swipe left → drop it.
/// «ویس بفرست» sends what you said as a voice message instead.
class VoiceTypingOverlay extends StatefulWidget {
  const VoiceTypingOverlay({
    super.key,
    required this.text,
    required this.stable,
    required this.level,
    required this.phase,
    required this.locked,
    required this.onCancel,
    required this.onDrop,
    this.onVoice,
    this.onTidy,
    this.onStop,
  });

  final String text;
  /// How many words have settled (the rest may still change).
  final int stable;
  /// 0…1, the voice right now.
  final double level;
  final DictPhase phase;
  /// Hands-free (slid up on the mic).
  final bool locked;
  final VoidCallback onCancel;
  /// Put the words into the message box.
  final VoidCallback onDrop;
  /// Send what was said as a voice message (null: this engine kept no audio).
  final VoidCallback? onVoice;
  /// Put it in the box tidied by the assistant.
  final VoidCallback? onTidy;
  /// Hands-free: stop listening.
  final VoidCallback? onStop;

  @override
  State<VoiceTypingOverlay> createState() => _VoiceTypingOverlayState();
}

class _VoiceTypingOverlayState extends State<VoiceTypingOverlay> with TickerProviderStateMixin {
  late final Ticker _ticker;
  final _clock = Stopwatch()..start();
  Duration _t = Duration.zero;
  double _lv = 0;
  late final _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 650))..forward();
  double _drag = 0, _swipe = 0;
  Timer? _auto;
  late final _autoBar = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((d) {
      setState(() {
        _t = d;
        final want = widget.phase == DictPhase.listening ? widget.level : 0.04;
        _lv += (want - _lv) * 0.16;
      });
    })
      ..start();
  }

  @override
  void didUpdateWidget(VoiceTypingOverlay old) {
    super.didUpdateWidget(old);
    if (old.phase != widget.phase) {
      if (widget.phase != DictPhase.listening) _clock.stop();
      if (widget.phase == DictPhase.ready) {
        HapticFeedback.selectionClick();
        _autoBar.forward(from: 0);
        _auto?.cancel();
        _auto = Timer(_autoBar.duration!, () {
          if (mounted && widget.phase == DictPhase.ready) widget.onDrop();
        });
      }
    }
  }

  @override
  void dispose() {
    _auto?.cancel();
    _ticker.dispose();
    _in.dispose();
    _autoBar.dispose();
    super.dispose();
  }

  void _holdAuto() {
    _auto?.cancel();
    _autoBar.stop();
  }

  String get _clockText {
    final e = _clock.elapsed;
    final s = '${e.inMinutes}:${(e.inSeconds % 60).toString().padLeft(2, '0')}.${((e.inMilliseconds % 1000) ~/ 10).toString().padLeft(2, '0')}';
    return context.isFa ? faDigits(s) : s;
  }

  @override
  Widget build(BuildContext context) {
    final dark = C.dark;
    final ready = widget.phase == DictPhase.ready;
    final secs = _t.inMicroseconds / 1e6;
    return AnimatedBuilder(
      animation: _in,
      builder: (context, _) {
        final a = Curves.easeOut.transform(_in.value);
        final rise = Curves.elasticOut.transform(_in.value.clamp(0.0, 1.0));
        return Stack(children: [
          // the chat behind goes soft
          Positioned.fill(
            child: IgnorePointer(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 2.2 * a, sigmaY: 2.2 * a),
                child: ColoredBox(color: (dark ? Colors.black : Colors.white).withValues(alpha: 0.38 * a)),
              ),
            ),
          ),
          // aurora rising from the bottom
          Positioned(
            left: -60,
            right: -60,
            bottom: -80,
            height: 360,
            child: IgnorePointer(child: Opacity(opacity: a, child: CustomPaint(painter: _Aurora(secs, _lv, dark)))),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 8,
            child: Transform.translate(
              offset: Offset(_swipe, 34 * (1 - rise) + _drag),
              child: Opacity(
                opacity: (a * (1 - (_swipe.abs() / 220)) * (1 - _drag / 260)).clamp(0.0, 1.0),
                child: GestureDetector(
                  onVerticalDragStart: (_) => _holdAuto(),
                  onVerticalDragUpdate: (d) => setState(() => _drag = (_drag + d.delta.dy).clamp(-20.0, 200.0)),
                  onVerticalDragEnd: (d) {
                    if (_drag > 70 || (d.primaryVelocity ?? 0) > 700) {
                      HapticFeedback.lightImpact();
                      widget.onDrop();
                    } else {
                      setState(() => _drag = 0);
                    }
                  },
                  onHorizontalDragStart: (_) => _holdAuto(),
                  onHorizontalDragUpdate: (d) => setState(() => _swipe = (_swipe + d.delta.dx).clamp(-240.0, 40.0)),
                  onHorizontalDragEnd: (d) {
                    if (_swipe < -110 || (d.primaryVelocity ?? 0) < -900) {
                      HapticFeedback.heavyImpact();
                      widget.onCancel();
                    } else {
                      setState(() => _swipe = 0);
                    }
                  },
                  child: _glass(context, secs, ready),
                ),
              ),
            ),
          ),
        ]);
      },
    );
  }

  Widget _glass(BuildContext context, double secs, bool ready) {
    final dark = C.dark;
    final ink = dark ? const Color(0xFFF4F2FF) : const Color(0xFF1D1830);
    return ClipRRect(
      borderRadius: BorderRadius.circular(30),
      child: BackdropFilter(
        filter: ui.ImageFilter.compose(
          outer: ui.ImageFilter.blur(sigmaX: 26, sigmaY: 26),
          inner: const ui.ColorFilter.matrix(_saturate),
        ),
        child: CustomPaint(
          painter: _GlassFace(secs, dark),
          foregroundPainter: _GlassEdge(secs, dark, _lv),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                if (widget.onVoice != null)
                  _Pill(
                    icon: Icons.graphic_eq_rounded,
                    label: context.tr('ویس بفرست', 'Send as voice'),
                    onTap: widget.onVoice!,
                  ),
                const Spacer(),
                if (!ready)
                  _Pill(
                    icon: Icons.arrow_downward_rounded,
                    label: context.tr('بکش پایین', 'Drag down'),
                    quiet: true,
                    onTap: null,
                  ),
              ]),
              SizedBox(height: 34, child: CustomPaint(painter: _Wave(secs, _lv))),
              _Words(text: widget.text, stable: widget.stable, ink: ink, listening: widget.phase == DictPhase.listening, writing: widget.phase == DictPhase.writing),
              const SizedBox(height: 6),
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                _Round(icon: Icons.close_rounded, label: context.tr('لغو', 'Cancel'), onTap: widget.onCancel),
                Expanded(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (widget.phase == DictPhase.listening)
                          Container(
                            width: 7,
                            height: 7,
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFFEF4444).withValues(alpha: (secs * 1.6) % 1 < 0.6 ? 1 : 0.25)),
                          ),
                        Text(_clockText, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: dark ? const Color(0xFFD8CCFF) : const Color(0xFF4C1D95), fontFeatures: const [FontFeature.tabularFigures()])),
                      ]),
                    ),
                    const SizedBox(height: 2),
                    _Shimmer(
                      t: secs,
                      text: switch (widget.phase) {
                        DictPhase.listening => widget.locked ? context.tr('دارم گوش می‌دم… (بدون نگه داشتن)', 'Listening… (hands-free)') : context.tr('دارم گوش می‌دم…', 'Listening…'),
                        DictPhase.writing => context.tr('دارم می‌نویسم…', 'Writing…'),
                        DictPhase.ready => context.tr('آماده‌ست — بکش پایین', 'Ready — drag down'),
                      },
                    ),
                  ]),
                ),
                _LiquidMic(
                  t: secs,
                  level: _lv,
                  icon: switch (widget.phase) {
                    DictPhase.listening => widget.locked ? Icons.stop_rounded : Icons.mic_rounded,
                    DictPhase.writing => Icons.auto_awesome_rounded,
                    DictPhase.ready => Icons.check_rounded,
                  },
                  onTap: widget.phase == DictPhase.listening && widget.locked ? widget.onStop : (ready ? widget.onDrop : null),
                ),
              ]),
              AnimatedSize(
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutBack,
                child: !ready
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Column(children: [
                          Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 6, children: [
                            _Pill(icon: Icons.keyboard_arrow_down_rounded, label: context.tr('بذار تو کادر', 'Put in the box'), strong: true, onTap: widget.onDrop),
                            if (widget.onTidy != null) _Pill(icon: Icons.auto_awesome_rounded, label: context.tr('مرتبش کن', 'Tidy it up'), onTap: widget.onTidy!),
                          ]),
                          const SizedBox(height: 8),
                          AnimatedBuilder(
                            animation: _autoBar,
                            builder: (_, __) => ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: _autoBar.value,
                                minHeight: 2.5,
                                backgroundColor: _violet.withValues(alpha: 0.12),
                                valueColor: const AlwaysStoppedAnimation(_violet),
                              ),
                            ),
                          ),
                        ]),
                      ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

const _saturate = <double>[
  1.6, -0.48, -0.12, 0, 0, //
  -0.24, 1.36, -0.12, 0, 0, //
  -0.24, -0.48, 1.72, 0, 0, //
  0, 0, 0, 1, 0,
];

/// The glass itself: a milky fill, light from the top, a sheen passing now and then.
class _GlassFace extends CustomPainter {
  _GlassFace(this.t, this.dark);
  final double t;
  final bool dark;

  @override
  void paint(Canvas canvas, Size s) {
    final r = RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(30));
    canvas.drawRRect(
      r,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(s.width * 0.4, s.height), dark
            ? [const Color(0xFF2A2440).withValues(alpha: 0.78), const Color(0xFF16131F).withValues(alpha: 0.55)]
            : [Colors.white.withValues(alpha: 0.80), Colors.white.withValues(alpha: 0.46)]),
    );
    // top light
    canvas.drawRRect(
      r,
      Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, s.height * 0.5), [Colors.white.withValues(alpha: dark ? 0.10 : 0.45), Colors.white.withValues(alpha: 0)]),
    );
    // a sheen crossing every ~4 s
    final p = (t % 4.2) / 4.2;
    if (p > 0.55) {
      final x = -s.width * 0.5 + (p - 0.55) / 0.45 * s.width * 2;
      canvas.save();
      canvas.clipRRect(r);
      canvas.drawRect(
        Offset.zero & s,
        Paint()
          ..shader = ui.Gradient.linear(Offset(x, 0), Offset(x + s.width * 0.35, s.height * 0.4), [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: dark ? 0.10 : 0.42),
            Colors.white.withValues(alpha: 0),
          ], const [0, 0.5, 1]),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_GlassFace o) => o.t != t || o.dark != dark;
}

/// The rim: a thin ring of light that turns around the glass and glows with the voice.
class _GlassEdge extends CustomPainter {
  _GlassEdge(this.t, this.dark, this.level);
  final double t;
  final bool dark;
  final double level;

  @override
  void paint(Canvas canvas, Size s) {
    final r = RRect.fromRectAndRadius((Offset.zero & s).deflate(0.7), const Radius.circular(29.3));
    final sweep = SweepGradient(
      colors: [Colors.white, const Color(0xFFC4B5FD), const Color(0xFFF9A8D4), const Color(0xFF93C5FD), Colors.white],
      transform: GradientRotation(t * 1.6),
    ).createShader(Offset.zero & s);
    canvas.drawRRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = sweep
        ..color = Colors.white.withValues(alpha: dark ? 0.55 : 0.95),
    );
    if (level > 0.05) {
      canvas.drawRRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..shader = sweep
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3 + 6 * level),
      );
    }
  }

  @override
  bool shouldRepaint(_GlassEdge o) => o.t != t || o.level != level || o.dark != dark;
}

/// Three soft lights behind the glass that drift and swell with the voice.
class _Aurora extends CustomPainter {
  _Aurora(this.t, this.level, this.dark);
  final double t, level;
  final bool dark;

  @override
  void paint(Canvas canvas, Size s) {
    final blobs = [
      (_violet, 0.24, 0.62, 120.0, 0.0),
      (const Color(0xFFF472B6), 0.66, 0.66, 110.0, 2.1),
      (_sky, 0.45, 0.40, 100.0, 4.0),
    ];
    for (final (color, fx, fy, r, ph) in blobs) {
      final c = Offset(
        s.width * fx + math.sin(t * 0.7 + ph) * 34,
        s.height * fy + math.cos(t * 0.55 + ph) * 22 - level * 40,
      );
      final rr = r * (0.9 + level * 0.45);
      canvas.drawCircle(
        c,
        rr,
        Paint()
          ..color = color.withValues(alpha: dark ? 0.50 : 0.42)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, rr * 0.55),
      );
    }
  }

  @override
  bool shouldRepaint(_Aurora o) => o.t != t || o.level != level;
}

/// Three glowing lines that swing with your voice.
class _Wave extends CustomPainter {
  _Wave(this.t, this.level);
  final double t, level;

  @override
  void paint(Canvas canvas, Size s) {
    final mid = s.height / 2;
    final ph = t * (3.2 + level * 4);
    for (final (color, amp, off) in [(_violet, 1.0, 0.0), (const Color(0xFFF472B6), 0.7, 1.7), (_sky, 0.5, 3.1)]) {
      final path = Path();
      for (var x = 0.0; x <= s.width; x += 4) {
        final e = math.sin(math.pi * x / s.width);
        final y = mid + math.sin(x / 26 + ph + off) * e * (s.height * 0.42) * (0.08 + level) * amp + math.sin(x / 11 - ph * 1.3) * e * 3 * level;
        x == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = color.withValues(alpha: 0.30)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..color = color.withValues(alpha: 0.9),
      );
    }
  }

  @override
  bool shouldRepaint(_Wave o) => o.t != t || o.level != level;
}

/// The words. New ones arrive blurred and settle; words that may still change shine
/// violet→pink, settled ones are ink. Older lines fade out at the top.
class _Words extends StatelessWidget {
  const _Words({required this.text, required this.stable, required this.ink, required this.listening, required this.writing});
  final String text;
  final int stable;
  final Color ink;
  final bool listening, writing;

  @override
  Widget build(BuildContext context) {
    final words = text.trim().isEmpty ? const <String>[] : text.trim().split(RegExp(r'\s+'));
    final rtl = words.isEmpty || RegExp(r'[؀-ۿ]').hasMatch(text);
    return SizedBox(
      height: 92,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black], stops: [0, 0.38]).createShader(r),
        child: SingleChildScrollView(
          reverse: true,
          physics: const NeverScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 92),
            child: Align(
              alignment: rtl ? Alignment.bottomRight : Alignment.bottomLeft,
              child: Directionality(
                textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                child: words.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: AutoText(
                          writing ? context.tr('یه لحظه…', 'One moment…') : context.tr('بگو، می‌نویسم…', 'Speak, I’ll write…'),
                          style: TextStyle(fontSize: 16, color: ink.withValues(alpha: 0.35)),
                        ),
                      )
                    : Wrap(spacing: 5, runSpacing: 0, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        for (var i = 0; i < words.length; i++) _Word(key: ValueKey('w$i'), text: words[i], settled: i < stable || !listening, ink: ink),
                        if (listening) const _Caret(),
                      ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Word extends StatefulWidget {
  const _Word({super.key, required this.text, required this.settled, required this.ink});
  final String text;
  final bool settled;
  final Color ink;

  @override
  State<_Word> createState() => _WordState();
}

class _WordState extends State<_Word> with TickerProviderStateMixin {
  late final _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 460))..forward();
  late final _glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..repeat();

  @override
  void didUpdateWidget(_Word old) {
    super.didUpdateWidget(old);
    // a word that changed comes in again, softly
    if (old.text != widget.text) _in.forward(from: 0.35);
  }

  @override
  void dispose() {
    _in.dispose();
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: 16.5, height: 1.7, color: widget.ink, fontWeight: FontWeight.w500);
    return AnimatedBuilder(
      animation: Listenable.merge([_in, _glow]),
      builder: (_, __) {
        final v = Curves.easeOutBack.transform(_in.value).clamp(0.0, 1.1);
        final o = Curves.easeOut.transform(_in.value);
        Widget w = Text(widget.text, style: style);
        if (!widget.settled) {
          w = ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (r) => LinearGradient(
              colors: const [_deep, _pink, _deep],
              transform: _Slide(_glow.value),
            ).createShader(r),
            child: w,
          );
        }
        if (o < 0.98) w = ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 7 * (1 - o), sigmaY: 7 * (1 - o)), child: w);
        return Opacity(
          opacity: o,
          child: Transform.translate(offset: Offset(0, 8 * (1 - o)), child: Transform.scale(scale: 0.9 + 0.1 * v, child: w)),
        );
      },
    );
  }
}

class _Caret extends StatefulWidget {
  const _Caret();
  @override
  State<_Caret> createState() => _CaretState();
}

class _CaretState extends State<_Caret> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _a,
        builder: (_, __) => Opacity(
          opacity: _a.value < 0.5 ? 1 : 0.15,
          child: Container(
            width: 2.2,
            height: 19,
            decoration: BoxDecoration(color: _deep, borderRadius: BorderRadius.circular(2), boxShadow: const [BoxShadow(color: Color(0xFFA78BFA), blurRadius: 8)]),
          ),
        ),
      );
}

/// A liquid mic: a drop with smaller drops orbiting it that melt into it, swelling with the voice.
class _LiquidMic extends StatelessWidget {
  const _LiquidMic({required this.t, required this.level, required this.icon, this.onTap});
  final double t, level;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final body = SizedBox(
      width: 70,
      height: 70,
      child: Stack(alignment: Alignment.center, children: [
        ImageFiltered(
          imageFilter: ui.ImageFilter.compose(
            outer: const ui.ColorFilter.matrix(<double>[
              1, 0, 0, 0, 0, //
              0, 1, 0, 0, 0, //
              0, 0, 1, 0, 0, //
              0, 0, 0, 22, -2295,
            ]),
            inner: ui.ImageFilter.blur(sigmaX: 5, sigmaY: 5),
          ),
          child: CustomPaint(size: const Size(70, 70), painter: _Drops(t, level)),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
          child: Icon(icon, key: ValueKey(icon), color: Colors.white, size: 24),
        ),
      ]),
    );
    return onTap == null ? body : Tap(onTap: onTap!, scale: 0.9, child: body);
  }
}

class _Drops extends CustomPainter {
  _Drops(this.t, this.level);
  final double t, level;

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final shader = ui.Gradient.linear(Offset(0, 0), Offset(s.width, s.height), const [Color(0xFFA78BFA), _deep, _pink], const [0, 0.6, 1]);
    final p = Paint()..shader = shader;
    final r = 21 + level * 5;
    canvas.drawCircle(c, r, p);
    for (var i = 1; i < 5; i++) {
      final a = t / (0.7 + i * 0.13) + i * 1.6;
      final d = r * 0.6 + level * 14 + math.sin(t * 3.3 + i) * 4;
      canvas.drawCircle(c + Offset(math.cos(a) * d, math.sin(a) * d), 7 + level * 6, p);
    }
  }

  @override
  bool shouldRepaint(_Drops o) => o.t != t || o.level != level;
}

class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        label: label,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: (C.dark ? Colors.white : Colors.white).withValues(alpha: C.dark ? 0.10 : 0.62),
            border: Border.all(color: Colors.white.withValues(alpha: C.dark ? 0.15 : 0.9)),
            boxShadow: [BoxShadow(color: _deep.withValues(alpha: 0.14), blurRadius: 8, offset: const Offset(0, 2))],
          ),
          child: Icon(icon, size: 19, color: C.dark ? const Color(0xFFD8CCFF) : _deep),
        ),
      );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label, required this.onTap, this.strong = false, this.quiet = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool strong, quiet;

  @override
  Widget build(BuildContext context) {
    final fg = strong ? Colors.white : (C.dark ? const Color(0xFFD8CCFF) : const Color(0xFF4C1D95));
    final pill = Opacity(
      opacity: quiet ? 0.6 : 1,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          gradient: strong ? const LinearGradient(colors: [_violet, _pink]) : null,
          color: strong ? null : Colors.white.withValues(alpha: C.dark ? 0.08 : (quiet ? 0.0 : 0.65)),
          border: quiet ? null : Border.all(color: Colors.white.withValues(alpha: C.dark ? 0.12 : 0.9)),
          boxShadow: quiet ? null : [BoxShadow(color: (strong ? _pink : _deep).withValues(alpha: 0.18), blurRadius: 10, offset: const Offset(0, 2))],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          AutoText(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
        ]),
      ),
    );
    return onTap == null ? pill : Tap(onTap: onTap!, scale: 0.94, child: pill);
  }
}

/// Light passing over a line of text.
class _Shimmer extends StatelessWidget {
  const _Shimmer({required this.text, required this.t});
  final String text;
  final double t;

  @override
  Widget build(BuildContext context) => ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (r) => LinearGradient(
          colors: [const Color(0xFFA1A1C4), C.dark ? const Color(0xFFD8CCFF) : _deep, const Color(0xFFA1A1C4)],
          stops: const [0.3, 0.5, 0.7],
          transform: _Slide((t / 1.6) % 1),
        ).createShader(r),
        child: AutoText(text, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500)),
      );
}

class _Slide extends GradientTransform {
  const _Slide(this.t);
  final double t;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) => Matrix4.translationValues(bounds.width * (t * 2 - 1), 0, 0);
}

/// «مرتبش کن»: the glowing chip over the box after voice typing.
class TidyChip extends StatefulWidget {
  const TidyChip({super.key, required this.onTap, required this.busy});
  final VoidCallback onTap;
  final bool busy;

  @override
  State<TidyChip> createState() => _TidyChipState();
}

class _TidyChipState extends State<TidyChip> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Tap(
        onTap: widget.busy ? () {} : widget.onTap,
        scale: 0.95,
        child: AnimatedBuilder(
          animation: _a,
          builder: (_, child) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              gradient: LinearGradient(colors: const [_deep, _pink, _deep], transform: _Slide(_a.value)),
              boxShadow: [BoxShadow(color: _pink.withValues(alpha: 0.3), blurRadius: 12)],
            ),
            child: child,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            widget.busy
                ? const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 1.6, color: Colors.white))
                : const Icon(Icons.auto_awesome_rounded, size: 14, color: Colors.white),
            const SizedBox(width: 6),
            AutoText(context.tr('مرتبش کن', 'Tidy it up'), style: const TextStyle(fontSize: 12.5, color: Colors.white, fontWeight: FontWeight.w600)),
          ]),
        ),
      );
}

/// Settings › Chats: the on-phone Persian voice model. It downloads by itself on
/// Wi-Fi; here you see it, fetch it now, update or remove it.
class SttModelTile extends StatelessWidget {
  const SttModelTile({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final m = ShenavaStt.I;
    if (store.sttLang != 'fa') return const SizedBox.shrink();
    return ValueListenableBuilder<SttModelState>(
      valueListenable: m.state,
      builder: (context, st, _) => ValueListenableBuilder<double>(
        valueListenable: m.progress,
        builder: (context, p, _) {
          final fa = context.isFa;
          final value = switch (st) {
            SttModelState.ready => context.tr('روی گوشی، آماده', 'On the phone, ready'),
            SttModelState.downloading => fa ? 'دانلود ${faDigits('${(p * 100).round()}')}٪' : 'Downloading ${(p * 100).round()}%',
            SttModelState.failed => context.tr('دانلود نشد', 'Download failed'),
            SttModelState.missing => !m.canDownload
                ? context.tr('فعلاً از سرور', 'From the server for now')
                : (fa ? '${faDigits('${ShenavaStt.approxMb}')} مگ — با وای‌فای' : '${ShenavaStt.approxMb} MB — on Wi-Fi'),
          };
          return STile(
            icon: Icons.memory_rounded,
            color: const Color(0xFF5856D6),
            title: context.tr('تایپ صوتی روی گوشی', 'On-phone voice typing'),
            value: value,
            onTap: st == SttModelState.downloading || (!m.canDownload && st != SttModelState.ready) ? null : () => _actions(context, st),
          );
        },
      ),
    );
  }

  Future<void> _actions(BuildContext context, SttModelState st) async {
    final m = ShenavaStt.I;
    final store = context.store;
    final pick = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText(ctx.tr('تایپ صوتی روی گوشی', 'On-phone voice typing'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
            const SizedBox(height: 6),
            AutoText(
                ctx.tr('حرفت همین‌جا روی گوشی نوشته می‌شه: سریع‌تر، بدون اینترنت و بدون فرستادن صدات جایی. حدود ${faDigits('${ShenavaStt.approxMb}')} مگ؛ خودش با وای‌فای دانلود می‌شه.',
                    'What you say is written right on the phone: faster, offline, and your voice isn’t sent anywhere. About ${ShenavaStt.approxMb} MB; it downloads by itself on Wi-Fi.'),
                style: TextStyle(fontSize: 13.5, color: C.sub, height: 1.6)),
            const SizedBox(height: 14),
            if (st != SttModelState.ready)
              PrimaryButton(label: ctx.tr('الان دانلود کن', 'Download now'), onTap: () => Navigator.of(ctx).pop('get'))
            else ...[
              PrimaryButton(label: ctx.tr('به‌روزرسانی', 'Update'), onTap: () => Navigator.of(ctx).pop('update')),
              const SizedBox(height: 8),
              Tap(
                onTap: () => Navigator.of(ctx).pop('remove'),
                child: Padding(padding: const EdgeInsets.all(10), child: AutoText(ctx.tr('حذف از گوشی', 'Remove from phone'), textAlign: TextAlign.center, style: TextStyle(color: C.red, fontWeight: FontWeight.w600))),
              ),
            ],
          ]),
        ),
      ),
    );
    switch (pick) {
      case 'get':
        if (!NetType.wifi && context.mounted) toast(context, context.tr('با اینترنت گوشی دانلود می‌شه (~${faDigits('${ShenavaStt.approxMb}')} مگ)', 'Downloading on mobile data (~${ShenavaStt.approxMb} MB)'));
        store.updateSettings((x) => x.sttModelOff = false);
        unawaited(m.download(wifiOnly: false));
      case 'update':
        unawaited(m.update());
      case 'remove':
        store.updateSettings((x) => x.sttModelOff = true);
        await m.remove();
    }
  }
}

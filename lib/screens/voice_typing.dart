import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui show ImageFilter, ColorFilter;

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
const _lilac = Color(0xFFC4B5FD);

/// Where voice typing is.
enum DictPhase {
  /// Hearing you; words come in.
  listening,
  /// You let go; the last words are being written.
  writing,
  /// Done: drag down (or wait) and it goes into the box, or send it as a voice.
  ready,
}

/// Voice typing, over the chat: a sheet of clear glass grows softly out of the mic
/// button (the chat stays visible through it), with a thin live wave and the words as
/// they're understood. The mic button itself glows and pulses with your voice.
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

  @override
  State<VoiceTypingOverlay> createState() => _VoiceTypingOverlayState();
}

class _VoiceTypingOverlayState extends State<VoiceTypingOverlay> with TickerProviderStateMixin {
  late final Ticker _ticker;
  final _clock = Stopwatch()..start();
  Duration _t = Duration.zero;
  double _lv = 0;
  /// Growing out of the mic (0 → 1) and back.
  late final _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 750), reverseDuration: const Duration(milliseconds: 420))..forward();
  double _drag = 0, _swipe = 0;
  Timer? _auto;
  late final _autoBar = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((d) {
      setState(() {
        _t = d;
        final want = widget.phase == DictPhase.listening ? widget.level : 0.02;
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
          if (mounted && widget.phase == DictPhase.ready) _leave(widget.onDrop);
        });
      }
    }
  }

  @override
  void dispose() {
    _auto?.cancel();
    _ticker.dispose();
    _open.dispose();
    _autoBar.dispose();
    super.dispose();
  }

  void _holdAuto() {
    _auto?.cancel();
    _autoBar.stop();
  }

  /// Shrinks back into the mic, then [then].
  Future<void> _leave(VoidCallback then) async {
    if (_leaving) return;
    _leaving = true;
    _auto?.cancel();
    await _open.reverse();
    then();
  }

  String get _clockText {
    final e = _clock.elapsed;
    final s = '${e.inMinutes}:${(e.inSeconds % 60).toString().padLeft(2, '0')}.${((e.inMilliseconds % 1000) ~/ 10).toString().padLeft(2, '0')}';
    return context.isFa ? faDigits(s) : s;
  }

  @override
  Widget build(BuildContext context) {
    final dark = C.dark;
    final secs = _t.inMicroseconds / 1e6;
    return AnimatedBuilder(
      animation: _open,
      builder: (context, _) {
        final v = _open.value;
        final grow = Curves.easeOutQuint.transform(v);
        final fade = Curves.easeOut.transform(v);
        return Stack(children: [
          // the chat stays visible, just a touch quieter
          Positioned.fill(child: IgnorePointer(child: ColoredBox(color: (dark ? Colors.black : Colors.white).withValues(alpha: 0.14 * fade)))),
          // a violet glow around the mic
          Positioned(
            right: -70,
            bottom: -90,
            width: 280,
            height: 240,
            child: IgnorePointer(
              child: Opacity(
                opacity: fade,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(colors: [_violet.withValues(alpha: 0.28 + 0.2 * _lv), _violet.withValues(alpha: 0)]),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 6,
            child: Transform.translate(
              offset: Offset(_swipe, 6 * (1 - grow) + _drag),
              child: Opacity(
                opacity: ((0.4 + 0.6 * fade) * (1 - _swipe.abs() / 240) * (1 - _drag / 280)).clamp(0.0, 1.0),
                child: ClipPath(
                  clipper: _FromMic(grow),
                  child: GestureDetector(
                    onVerticalDragStart: (_) => _holdAuto(),
                    onVerticalDragUpdate: (d) => setState(() => _drag = (_drag + d.delta.dy).clamp(-16.0, 200.0)),
                    onVerticalDragEnd: (d) {
                      if (_drag > 60 || (d.primaryVelocity ?? 0) > 650) {
                        HapticFeedback.lightImpact();
                        _leave(widget.onDrop);
                      } else {
                        setState(() => _drag = 0);
                      }
                    },
                    onHorizontalDragStart: (_) => _holdAuto(),
                    onHorizontalDragUpdate: (d) => setState(() => _swipe = (_swipe + d.delta.dx).clamp(-240.0, 30.0)),
                    onHorizontalDragEnd: (d) {
                      if (_swipe < -100 || (d.primaryVelocity ?? 0) < -850) {
                        HapticFeedback.heavyImpact();
                        widget.onCancel();
                      } else {
                        setState(() => _swipe = 0);
                      }
                    },
                    child: _glass(context, secs, v),
                  ),
                ),
              ),
            ),
          ),
        ]);
      },
    );
  }

  /// Content comes in a moment after the glass, one row after another.
  Widget _stagger(double v, double at, Widget child) {
    final p = ((v - at) / 0.35).clamp(0.0, 1.0);
    final e = Curves.easeOut.transform(p);
    return Opacity(opacity: e, child: Transform.translate(offset: Offset(0, 4 * (1 - e)), child: child));
  }

  Widget _glass(BuildContext context, double secs, double v) {
    final dark = C.dark;
    final ready = widget.phase == DictPhase.ready;
    final soft = dark ? const Color(0xFFE9E3FF) : const Color(0xFF4C1D95);
    return BackdropFilter(
      filter: ui.ImageFilter.compose(
        outer: ui.ImageFilter.blur(sigmaX: 7, sigmaY: 7),
        inner: const ui.ColorFilter.matrix(_saturate),
      ),
      child: CustomPaint(
        painter: _ClearGlass(secs, dark),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _stagger(v, 0.25, Row(children: [
                if (widget.onVoice != null) _Pill(icon: Icons.graphic_eq_rounded, label: context.tr('ویس بفرست', 'Send as voice'), onTap: () => _leave(widget.onVoice!)) else const SizedBox(width: 24),
                Expanded(
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (widget.phase == DictPhase.listening)
                      Container(
                        width: 5,
                        height: 5,
                        margin: const EdgeInsets.only(right: 5),
                        decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFFEF4444).withValues(alpha: (secs * 1.4) % 1 < 0.6 ? 1 : 0.3)),
                      ),
                    Text(_clockText, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: soft, fontFeatures: const [FontFeature.tabularFigures()], shadows: dark ? const [Shadow(color: Color(0x88000000), blurRadius: 6)] : null)),
                  ]),
                ),
                _Close(onTap: () => _leave(widget.onCancel)),
              ])),
              _stagger(v, 0.32, SizedBox(height: 18, child: CustomPaint(painter: _Wave(secs, _lv)))),
              const SizedBox(height: 2),
              _stagger(v, 0.38, _Words(text: widget.text, stable: widget.stable, dark: dark, listening: widget.phase == DictPhase.listening, writing: widget.phase == DictPhase.writing)),
              const SizedBox(height: 4),
              _stagger(v, 0.44, Row(children: [
                Opacity(
                  opacity: ready ? 0 : 0.6,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.arrow_downward_rounded, size: 11, color: soft),
                    const SizedBox(width: 3),
                    AutoText(context.tr('بکش پایین', 'Drag down'), style: TextStyle(fontSize: 10, color: soft)),
                  ]),
                ),
                const Spacer(),
                _Shimmer(
                  t: secs,
                  text: switch (widget.phase) {
                    DictPhase.listening => widget.locked ? context.tr('دارم گوش می‌دم… (بدون نگه داشتن)', 'Listening… (hands-free)') : context.tr('دارم گوش می‌دم…', 'Listening…'),
                    DictPhase.writing => context.tr('دارم می‌نویسم…', 'Writing…'),
                    DictPhase.ready => context.tr('آماده‌ست', 'Ready'),
                  },
                ),
              ])),
              AnimatedSize(
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                child: !ready
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 7),
                        child: Column(children: [
                          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            if (widget.onTidy != null) ...[
                              _Pill(icon: Icons.auto_awesome_rounded, label: context.tr('مرتبش کن', 'Tidy it up'), onTap: () => _leave(widget.onTidy!)),
                              const SizedBox(width: 6),
                            ],
                            _Pill(icon: Icons.keyboard_arrow_down_rounded, label: context.tr('بذار تو کادر', 'Put in the box'), strong: true, onTap: () => _leave(widget.onDrop)),
                          ]),
                          const SizedBox(height: 7),
                          AnimatedBuilder(
                            animation: _autoBar,
                            builder: (_, __) => ClipRRect(
                              borderRadius: BorderRadius.circular(1),
                              child: LinearProgressIndicator(
                                value: _autoBar.value,
                                minHeight: 2,
                                backgroundColor: Colors.white.withValues(alpha: dark ? 0.10 : 0.5),
                                valueColor: AlwaysStoppedAnimation(dark ? _lilac : _violet),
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
  1.8, -0.64, -0.16, 0, 8, //
  -0.32, 1.48, -0.16, 0, 8, //
  -0.32, -0.64, 1.96, 0, 8, //
  0, 0, 0, 1, 0,
];

/// The glass grows from the mic button (just under its bottom-right corner).
class _FromMic extends CustomClipper<Path> {
  _FromMic(this.v);
  final double v;

  @override
  Path getClip(Size s) {
    final c = Offset(s.width - 9, s.height + 34);
    final full = math.sqrt(c.dx * c.dx + c.dy * c.dy) + 8;
    final r = 21 + (full - 21) * v;
    final glass = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(24)));
    if (v >= 0.999) return glass;
    return Path.combine(PathOperation.intersect, glass, Path()..addOval(Rect.fromCircle(center: c, radius: r)));
  }

  @override
  bool shouldReclip(_FromMic o) => o.v != v;
}

/// Clear glass: barely tinted, a bright rim, light on the top edge and a soft sheen now and then.
class _ClearGlass extends CustomPainter {
  _ClearGlass(this.t, this.dark);
  final double t;
  final bool dark;

  @override
  void paint(Canvas canvas, Size s) {
    final r = RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(24));
    canvas.drawRRect(
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark ? [Colors.white.withValues(alpha: 0.10), Colors.white.withValues(alpha: 0.03)] : [Colors.white.withValues(alpha: 0.45), Colors.white.withValues(alpha: 0.18)],
        ).createShader(Offset.zero & s),
    );
    // a faint violet in the glass
    canvas.drawRRect(r, Paint()..color = _violet.withValues(alpha: 0.05));
    // light along the top edge
    canvas.drawLine(
      const Offset(18, 0.8),
      Offset(s.width - 18, 0.8),
      Paint()
        ..strokeWidth = 1
        ..shader = LinearGradient(colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: dark ? 0.45 : 0.95), Colors.white.withValues(alpha: 0)]).createShader(Rect.fromLTWH(0, 0, s.width, 1)),
    );
    // rim
    canvas.drawRRect(
      r.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: dark ? 0.16 : 0.75),
    );
    // sheen every ~5 s
    final p = (t % 5) / 5;
    if (p > 0.55) {
      final x = -s.width * 0.6 + (p - 0.55) / 0.45 * s.width * 2.2;
      canvas.save();
      canvas.clipRRect(r);
      canvas.drawRect(
        Offset.zero & s,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: dark ? 0.09 : 0.35), Colors.white.withValues(alpha: 0)],
          ).createShader(Rect.fromLTWH(x, 0, s.width * 0.4, s.height)),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ClearGlass o) => o.t != t || o.dark != dark;
}

/// Two thin lines that swing with your voice.
class _Wave extends CustomPainter {
  _Wave(this.t, this.level);
  final double t, level;

  @override
  void paint(Canvas canvas, Size s) {
    final mid = s.height / 2;
    final ph = t * (3 + level * 4);
    for (final (color, amp, off) in [(_lilac, 1.0, 0.0), (const Color(0xFFF9A8D4), 0.6, 1.9)]) {
      final path = Path();
      for (var x = 0.0; x <= s.width; x += 4) {
        final e = math.sin(math.pi * x / s.width);
        final y = mid + math.sin(x / 28 + ph + off) * e * (s.height * 0.42) * (0.06 + level) * amp;
        x == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..color = color.withValues(alpha: 0.9),
      );
    }
  }

  @override
  bool shouldRepaint(_Wave o) => o.t != t || o.level != level;
}

/// The words: from one line up to three; older lines fade out at the top only when it's full.
class _Words extends StatefulWidget {
  const _Words({required this.text, required this.stable, required this.dark, required this.listening, required this.writing});
  final String text;
  final int stable;
  final bool dark, listening, writing;

  @override
  State<_Words> createState() => _WordsState();
}

class _WordsState extends State<_Words> {
  final _scroll = ScrollController();
  bool _full = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _measure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final full = _scroll.position.maxScrollExtent > 0;
      if (full != _full) setState(() => _full = full);
    });
  }

  @override
  Widget build(BuildContext context) {
    _measure();
    final dark = widget.dark;
    final text = widget.text;
    final words = text.trim().isEmpty ? const <String>[] : text.trim().split(RegExp(r'\s+'));
    final rtl = words.isEmpty || RegExp(r'[؀-ۿ]').hasMatch(text);
    final ink = dark ? Colors.white : const Color(0xFF1D1830);
    final shadows = dark
        ? const [Shadow(color: Color(0xA6000000), blurRadius: 8, offset: Offset(0, 1)), Shadow(color: Color(0x80000000), blurRadius: 2)]
        : const [Shadow(color: Color(0xE6FFFFFF), blurRadius: 8)];
    final body = SingleChildScrollView(
      controller: _scroll,
      reverse: true,
      physics: const NeverScrollableScrollPhysics(),
      child: Align(
        alignment: rtl ? Alignment.bottomRight : Alignment.bottomLeft,
        child: Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: words.isEmpty
              ? AutoText(
                  widget.writing ? context.tr('یه لحظه…', 'One moment…') : context.tr('بگو، می‌نویسم…', 'Speak, I’ll write…'),
                  style: TextStyle(fontSize: 13.5, height: 1.65, color: ink.withValues(alpha: dark ? 0.5 : 0.4)),
                )
              : Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  for (var i = 0; i < words.length; i++)
                    _Word(
                      key: ValueKey('w$i'),
                      text: words[i],
                      color: i < widget.stable || !widget.listening ? ink : (dark ? const Color(0xFFD6C9FF) : const Color(0xFF7C3AED)),
                      shadows: shadows,
                    ),
                  if (widget.listening) const _Caret(),
                ]),
        ),
      ),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 72),
      child: _full
          ? ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black], stops: [0, 0.4]).createShader(r),
              child: body,
            )
          : body,
    );
  }
}

class _Word extends StatefulWidget {
  const _Word({super.key, required this.text, required this.color, required this.shadows});
  final String text;
  final Color color;
  final List<Shadow> shadows;

  @override
  State<_Word> createState() => _WordState();
}

class _WordState extends State<_Word> with SingleTickerProviderStateMixin {
  late final _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 380))..forward();

  @override
  void didUpdateWidget(_Word old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _in.forward(from: 0.4);
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _in,
        builder: (_, __) {
          final o = Curves.easeOut.transform(_in.value);
          Widget w = AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 300),
            style: TextStyle(fontSize: 14.5, height: 1.65, fontWeight: FontWeight.w500, color: widget.color, shadows: widget.shadows, fontFamily: DefaultTextStyle.of(context).style.fontFamily),
            child: Text(widget.text),
          );
          if (o < 0.98) w = ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 5 * (1 - o), sigmaY: 5 * (1 - o)), child: w);
          return Opacity(opacity: o, child: Transform.translate(offset: Offset(0, 5 * (1 - o)), child: w));
        },
      );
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
          opacity: _a.value < 0.5 ? 1 : 0.1,
          child: Container(
            width: 2,
            height: 15,
            decoration: BoxDecoration(color: C.dark ? _lilac : _violet, borderRadius: BorderRadius.circular(1), boxShadow: const [BoxShadow(color: Color(0xFFA78BFA), blurRadius: 6)]),
          ),
        ),
      );
}

/// Soft rings around the mic button while voice typing listens.
class DictRings extends StatefulWidget {
  const DictRings({super.key, required this.level, required this.size});
  final double level;
  final double size;

  @override
  State<DictRings> createState() => _DictRingsState();
}

class _DictRingsState extends State<DictRings> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _a,
          builder: (_, __) => Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
            for (final k in [_a.value, (_a.value + 0.5) % 1])
              Transform.scale(
                scale: 1 + k * 0.8 * (0.4 + widget.level),
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: _violet.withValues(alpha: (1 - k) * 0.4)),
                ),
              ),
          ]),
        ),
      );
}

class _Close extends StatelessWidget {
  const _Close({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        label: context.tr('لغو', 'Cancel'),
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: C.dark ? 0.10 : 0.6),
            border: Border.all(color: Colors.white.withValues(alpha: C.dark ? 0.10 : 0.8)),
          ),
          child: Icon(Icons.close_rounded, size: 13, color: C.dark ? const Color(0xFFE9E3FF) : _deep),
        ),
      );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label, required this.onTap, this.strong = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final fg = strong ? Colors.white : (C.dark ? const Color(0xFFEFE9FF) : const Color(0xFF4C1D95));
    return Tap(
      onTap: onTap,
      scale: 0.94,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          gradient: strong ? const LinearGradient(colors: [_violet, _pink]) : null,
          color: strong ? null : Colors.white.withValues(alpha: C.dark ? 0.11 : 0.62),
          border: strong ? null : Border.all(color: Colors.white.withValues(alpha: C.dark ? 0.12 : 0.85)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 12, color: fg),
          const SizedBox(width: 4),
          AutoText(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: fg)),
        ]),
      ),
    );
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
          colors: C.dark ? const [Color(0xFFA59CC9), Colors.white, Color(0xFFA59CC9)] : const [Color(0xFF9A93AD), Color(0xFF5B21B6), Color(0xFF9A93AD)],
          stops: const [0.3, 0.5, 0.7],
          transform: _Slide((t / 1.6) % 1),
        ).createShader(r),
        child: AutoText(text, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w500)),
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

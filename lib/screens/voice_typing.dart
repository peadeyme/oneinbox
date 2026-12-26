import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui show ImageFilter, ColorFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../ops.dart';
import '../media/dictation.dart';
import '../media/shenava_stt.dart';
import '../media/voice_model.dart';
import '../net_type.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';

const _violet = Color(0xFF8B5CF6);
const _deep = Color(0xFF6D28D9);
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
    required this.words,
    required this.level,
    required this.phase,
    required this.locked,
    required this.onCancel,
    required this.onDrop,
    this.onVoice,
    this.onTidy,
    this.engine,
  });

  /// The words so far and how many have settled (the rest may still change).
  /// Only the words redraw when they change — not the chat, not the glass.
  final ValueListenable<(String, int)> words;
  /// 0…1, the voice right now (only the wave and the rings follow it).
  final ValueListenable<double> level;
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
  /// Where the words are being written: on the phone (true), the server (false), unknown (null).
  final bool? engine;

  @override
  State<VoiceTypingOverlay> createState() => _VoiceTypingOverlayState();
}

class _VoiceTypingOverlayState extends State<VoiceTypingOverlay> with TickerProviderStateMixin {
  late final Ticker _ticker;
  final _clock = Stopwatch()..start();
  /// Seconds since it opened and the smoothed voice — updated ~30 times a second and
  /// read straight by the painters (nothing is rebuilt for them).
  final _t = ValueNotifier<double>(0);
  final _lv = ValueNotifier<double>(0);
  Duration _last = Duration.zero;
  /// Growing out of the mic (0 → 1) and back.
  late final _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 750), reverseDuration: const Duration(milliseconds: 420))..forward();
  final _drag = ValueNotifier<Offset>(Offset.zero);
  Timer? _auto;
  late final _autoBar = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((d) {
      if (d - _last < const Duration(milliseconds: 33)) return;
      _last = d;
      _t.value = d.inMicroseconds / 1e6;
      final want = widget.phase == DictPhase.listening ? widget.level.value : 0.02;
      _lv.value += (want - _lv.value) * 0.3;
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
    _t.dispose();
    _lv.dispose();
    _drag.dispose();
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

  String _clockText(bool fa) {
    final e = _clock.elapsed;
    final s = '${e.inMinutes}:${(e.inSeconds % 60).toString().padLeft(2, '0')}.${((e.inMilliseconds % 1000) ~/ 10).toString().padLeft(2, '0')}';
    return fa ? faDigits(s) : s;
  }

  @override
  Widget build(BuildContext context) {
    final dark = C.dark;
    final glass = RepaintBoundary(child: _glass(context));
    return AnimatedBuilder(
      animation: Listenable.merge([_open, _drag]),
      builder: (context, _) {
        final v = _open.value;
        final grow = Curves.easeOutQuint.transform(v);
        final fade = Curves.easeOutCubic.transform(v);
        final d = _drag.value;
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
                  decoration: BoxDecoration(gradient: RadialGradient(colors: [_violet.withValues(alpha: 0.34), _violet.withValues(alpha: 0)])),
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 6,
            child: Transform.translate(
              offset: Offset(d.dx, 6 * (1 - grow) + d.dy),
              child: Opacity(
                opacity: ((0.4 + 0.6 * fade) * (1 - d.dx.abs() / 240) * (1 - d.dy / 280)).clamp(0.0, 1.0),
                child: ClipPath(
                  clipper: _FromMic(grow),
                  child: GestureDetector(
                    onVerticalDragStart: (_) => _holdAuto(),
                    onVerticalDragUpdate: (e) => _drag.value = Offset(0, (_drag.value.dy + e.delta.dy).clamp(-16.0, 200.0)),
                    onVerticalDragEnd: (e) {
                      if (_drag.value.dy > 60 || (e.primaryVelocity ?? 0) > 650) {
                        HapticFeedback.lightImpact();
                        _leave(widget.onDrop);
                      } else {
                        _drag.value = Offset.zero;
                      }
                    },
                    onHorizontalDragStart: (_) => _holdAuto(),
                    onHorizontalDragUpdate: (e) => _drag.value = Offset((_drag.value.dx + e.delta.dx).clamp(-240.0, 30.0), 0),
                    onHorizontalDragEnd: (e) {
                      if (_drag.value.dx < -100 || (e.primaryVelocity ?? 0) < -850) {
                        HapticFeedback.heavyImpact();
                        widget.onCancel();
                      } else {
                        _drag.value = Offset.zero;
                      }
                    },
                    child: _Stagger(open: v, child: glass),
                  ),
                ),
              ),
            ),
          ),
        ]);
      },
    );
  }

  Widget _glass(BuildContext context) {
    final dark = C.dark;
    final fa = context.isFa;
    final ready = widget.phase == DictPhase.ready;
    final soft = dark ? const Color(0xFFE9E3FF) : const Color(0xFF4C1D95);
    return BackdropFilter(
      filter: ui.ImageFilter.compose(
        outer: ui.ImageFilter.blur(sigmaX: 7, sigmaY: 7),
        inner: const ui.ColorFilter.matrix(_saturate),
      ),
      child: CustomPaint(
        painter: _ClearGlass(_t, dark),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _Row(at: 0.25, child: Row(children: [
                if (widget.onVoice != null) _Pill(icon: Icons.graphic_eq_rounded, label: context.tr('ویس بفرست', 'Send as voice'), onTap: () => _leave(widget.onVoice!)) else const SizedBox(width: 24),
                Expanded(
                  child: ValueListenableBuilder<double>(
                    valueListenable: _t,
                    builder: (_, secs, __) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      if (widget.phase == DictPhase.listening)
                        Container(
                          width: 5,
                          height: 5,
                          margin: const EdgeInsets.only(right: 5),
                          decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFFEF4444).withValues(alpha: (secs * 1.4) % 1 < 0.6 ? 1 : 0.3)),
                        ),
                      Text(_clockText(fa), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: soft, fontFeatures: const [FontFeature.tabularFigures()], shadows: dark ? const [Shadow(color: Color(0x88000000), blurRadius: 6)] : null)),
                      if (widget.engine != null) ...[
                        const SizedBox(width: 6),
                        _EngineBadge(onPhone: widget.engine!, soft: soft),
                      ],
                    ]),
                  ),
                ),
                _Close(onTap: () => _leave(widget.onCancel)),
              ])),
              _Row(at: 0.32, child: SizedBox(height: 18, child: CustomPaint(painter: _Wave(_t, _lv)))),
              const SizedBox(height: 2),
              _Row(
                at: 0.38,
                // tap the words (or the ✓ in their corner): they go into the box
                child: Tap(
                  onTap: widget.phase == DictPhase.writing ? () {} : () => _leave(widget.onDrop),
                  label: context.tr('تأیید متن', 'Use the text'),
                  child: Stack(clipBehavior: Clip.none, children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 22),
                      child: ValueListenableBuilder<(String, int)>(
                        valueListenable: widget.words,
                        builder: (_, w, __) => _Words(text: w.$1, stable: w.$2, dark: dark, listening: widget.phase == DictPhase.listening, writing: widget.phase == DictPhase.writing),
                      ),
                    ),
                    if (widget.phase != DictPhase.writing)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: dark ? _lilac : _violet),
                          child: const Icon(Icons.check_rounded, size: 13, color: Colors.white),
                        ),
                      ),
                  ]),
                ),
              ),
              const SizedBox(height: 4),
              _Row(at: 0.44, child: Row(children: [
                Opacity(
                  opacity: ready ? 0 : 0.6,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.arrow_downward_rounded, size: 11, color: soft),
                    const SizedBox(width: 3),
                    AutoText(context.tr('بزن روی متن یا بکش پایین', 'Tap the text or drag down'), style: TextStyle(fontSize: 12, color: soft)),
                  ]),
                ),
                const Spacer(),
                _Shimmer(
                  t: _t,
                  text: switch (widget.phase) {
                    DictPhase.listening => widget.locked ? context.tr('دارم گوش می‌دم… (بدون نگه داشتن)', 'Listening… (hands-free)') : context.tr('دارم گوش می‌دم…', 'Listening…'),
                    DictPhase.writing => context.tr('دارم می‌نویسم…', 'Writing…'),
                    DictPhase.ready => context.tr('آماده‌ست', 'Ready'),
                  },
                ),
              ])),
              AnimatedSize(
                duration: const Duration(milliseconds: 320),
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
                              borderRadius: BorderRadius.circular(2),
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

/// Gives the rows inside the glass the opening progress, so they come in one after another.
class _Stagger extends InheritedWidget {
  const _Stagger({required this.open, required super.child});
  final double open;

  static double of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_Stagger>()?.open ?? 1;

  @override
  bool updateShouldNotify(_Stagger o) => o.open != open;
}

class _Row extends StatelessWidget {
  const _Row({required this.at, required this.child});
  final double at;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = ((_Stagger.of(context) - at) / 0.35).clamp(0.0, 1.0);
    final e = Curves.easeOutCubic.transform(p);
    if (e >= 1) return child;
    return Opacity(opacity: e, child: Transform.translate(offset: Offset(0, 4 * (1 - e)), child: child));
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
  _ClearGlass(this.time, this.dark) : super(repaint: time);
  final ValueListenable<double> time;
  final bool dark;

  @override
  void paint(Canvas canvas, Size s) {
    final t = time.value;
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
  bool shouldRepaint(_ClearGlass o) => o.dark != dark || o.time != time;
}

/// Two thin lines that swing with your voice.
class _Wave extends CustomPainter {
  _Wave(this.time, this.voice) : super(repaint: Listenable.merge([time, voice]));
  final ValueListenable<double> time, voice;

  @override
  void paint(Canvas canvas, Size s) {
    final t = time.value, level = voice.value;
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
  bool shouldRepaint(_Wave o) => o.time != time || o.voice != voice;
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
                  style: TextStyle(fontSize: 14, height: 1.65, color: ink.withValues(alpha: dark ? 0.5 : 0.4)),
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
  late final _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 420))..forward();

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
          final o = Curves.easeOutCubic.transform(_in.value);
          Widget w = AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 320),
            style: TextStyle(fontSize: 15, height: 1.65, fontWeight: FontWeight.w500, color: widget.color, shadows: widget.shadows, fontFamily: DefaultTextStyle.of(context).style.fontFamily),
            child: Text(widget.text),
          );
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
            decoration: BoxDecoration(color: C.dark ? _lilac : _violet, borderRadius: BorderRadius.circular(2), boxShadow: const [BoxShadow(color: Color(0xFFA78BFA), blurRadius: 6)]),
          ),
        ),
      );
}

/// Soft rings around the mic button while voice typing listens.
class DictRings extends StatefulWidget {
  const DictRings({super.key, required this.level, required this.size});
  final ValueListenable<double> level;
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
            // the voice is read here, at the rings' own pace — nothing else rebuilds for it
            for (final k in [_a.value, (_a.value + 0.5) % 1])
              Transform.scale(
                scale: 1 + k * 0.8 * (0.4 + widget.level.value),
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
          color: strong ? C.accentFill : Colors.white.withValues(alpha: C.dark ? 0.11 : 0.62),
          border: strong ? null : Border.all(color: Colors.white.withValues(alpha: C.dark ? 0.12 : 0.85)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 12, color: fg),
          const SizedBox(width: 4),
          AutoText(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
        ]),
      ),
    );
  }
}

/// Light passing over a line of text.
class _Shimmer extends StatelessWidget {
  const _Shimmer({required this.text, required this.t});
  final String text;
  final ValueListenable<double> t;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
        valueListenable: t,
        builder: (_, secs, child) => ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (r) => LinearGradient(
            colors: C.dark ? const [Color(0xFFA59CC9), Colors.white, Color(0xFFA59CC9)] : const [Color(0xFF9A93AD), Color(0xFF5B21B6), Color(0xFF9A93AD)],
            stops: const [0.3, 0.5, 0.7],
            transform: _Slide((secs / 1.6) % 1),
          ).createShader(r),
          child: child,
        ),
        child: AutoText(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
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
              color: C.dark ? Colors.white.withValues(alpha: 0.07) : Colors.black.withValues(alpha: 0.035),
              border: Border.all(color: C.dark ? Colors.white.withValues(alpha: 0.10) : Colors.black.withValues(alpha: 0.07), width: 0.6),
            ),
            child: child,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            widget.busy
                ? SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 1.6, color: C.sub))
                : Icon(Icons.auto_awesome_rounded, size: 14, color: C.sub2),
            const SizedBox(width: 6),
            AutoText(context.tr('مرتبش کن', 'Tidy it up'), style: TextStyle(fontSize: 13, color: C.sub2, fontWeight: FontWeight.w600)),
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
      // one bar for both: voice typing and the assistant's voice (26-12)
      builder: (context, st, _) => ValueListenableBuilder<double?>(
        valueListenable: m.all,
        builder: (context, p, _) {
          final fa = context.isFa;
          final value = p != null && st != SttModelState.failed ? (fa ? 'دانلود ${faDigits('${(p * 100).round()}')}٪' : 'Downloading ${(p * 100).round()}%') : switch (st) {
            // which voice model is on the phone, and whether a newer one is waiting (Wi-Fi)
            SttModelState.ready => m.have > 0 && m.have < ShenavaStt.serverVersion
                ? (fa ? 'نسخه‌ی ${faDigits('${m.have}')} · نسخه‌ی ${faDigits('${ShenavaStt.serverVersion}')} با وای‌فای میاد' : 'Version ${m.have} · v${ShenavaStt.serverVersion} comes on Wi-Fi')
                : (fa ? 'نسخه‌ی ${faDigits('${m.have > 0 ? m.have : ShenavaStt.serverVersion}')} · آماده' : 'Version ${m.have > 0 ? m.have : ShenavaStt.serverVersion} · ready'),
            SttModelState.downloading => context.tr('دانلود…', 'Downloading…'),
            SttModelState.failed => context.tr('دانلود نشد', 'Download failed'),
            SttModelState.missing => !m.canDownload
                ? context.tr('فعلاً از سرور', 'From the server for now')
                : (fa ? '${faDigits('${ShenavaStt.leftMb}')} مگ — با وای‌فای' : '${ShenavaStt.leftMb} MB — on Wi-Fi'),
          };
          return STile(
            icon: Icons.memory_rounded,
            color: const Color(0xFF5856D6),
            title: context.tr('صدا روی گوشی', 'Voice on the phone'),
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
            AutoText(ctx.tr('صدا روی گوشی', 'Voice on the phone'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
            const SizedBox(height: 6),
            AutoText(
                ctx.tr('حرفت همین‌جا روی گوشی نوشته می‌شه و صدای دستیار هم همین‌جا ساخته می‌شه: سریع‌تر، بدون اینترنت و بدون فرستادن چیزی. هر دو با هم حدود ${faDigits('${ShenavaStt.approxMb + PhoneVoice.approxMb}')} مگ؛ خودشون دانلود می‌شن (با وای‌فای یا اینترنت گوشی).',
                    'What you say is written right on the phone, and the assistant’s voice is made here too: faster, offline, nothing sent anywhere. About ${ShenavaStt.approxMb + PhoneVoice.approxMb} MB for both; they download by themselves (Wi-Fi or mobile data).'),
                style: TextStyle(fontSize: 14, color: C.sub, height: 1.6)),
            if (Dictation.micReport.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('mic: ${Dictation.micReport}', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12, color: C.sub2)),
            ],
            const SizedBox(height: 14),
            if (st != SttModelState.ready || PhoneVoice.I.wanted)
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
        if (!NetType.wifi && context.mounted) toast(context, context.tr('با اینترنت گوشی دانلود می‌شه (~${faDigits('${ShenavaStt.leftMb}')} مگ)', 'Downloading on mobile data (~${ShenavaStt.leftMb} MB)'));
        store.updateSettings((x) => x.sttModelOff = false);
        unawaited(m.ready ? m.voiceOnly(wifiOnly: false) : m.download(wifiOnly: false));
      case 'update':
        unawaited(m.update());
      case 'remove':
        store.updateSettings((x) => x.sttModelOff = true);
        await m.remove();
        await PhoneVoice.I.remove();
        Ops.event('stt_dl', k: 'removed');
    }
  }
}

/// How «بهترش کن» rewrites the draft.
enum EnhanceStyle { polite, fix, short, formal, friendly }

extension EnhanceAsk on EnhanceStyle {
  String label(BuildContext context) => switch (this) {
        EnhanceStyle.polite => context.tr('مؤدبانه‌تر', 'More polite'),
        EnhanceStyle.fix => context.tr('فقط غلط‌ها رو درست کن', 'Just fix mistakes'),
        EnhanceStyle.short => context.tr('کوتاه‌تر', 'Shorter'),
        EnhanceStyle.formal => context.tr('رسمی', 'Formal'),
        EnhanceStyle.friendly => context.tr('خودمونی', 'Friendly'),
      };

  IconData get icon => switch (this) {
        EnhanceStyle.polite => Icons.favorite_border_rounded,
        EnhanceStyle.fix => Icons.spellcheck_rounded,
        EnhanceStyle.short => Icons.content_cut_rounded,
        EnhanceStyle.formal => Icons.business_center_outlined,
        EnhanceStyle.friendly => Icons.sentiment_satisfied_alt_rounded,
      };

  /// What the assistant is asked (it keeps what the draft says).
  String ask(BuildContext context) => switch (this) {
        EnhanceStyle.polite => context.tr('همین پیش‌نویس رو مرتب، مؤدبانه و بدون غلط بازنویسی کن؛ حرفش عوض نشه', 'Rewrite this draft clean, polite and without mistakes; keep what it says'),
        EnhanceStyle.fix => context.tr('فقط غلط‌های املایی، نگارشی و نقطه‌گذاری همین پیش‌نویس رو درست کن؛ هیچ کلمه‌ی دیگه‌ای عوض نشه', 'Only fix spelling, grammar and punctuation in this draft; change nothing else'),
        EnhanceStyle.short => context.tr('همین پیش‌نویس رو کوتاه‌تر و جمع‌وجورتر بنویس؛ حرفش عوض نشه', 'Rewrite this draft shorter; keep what it says'),
        EnhanceStyle.formal => context.tr('همین پیش‌نویس رو رسمی بنویس؛ حرفش عوض نشه', 'Rewrite this draft formally; keep what it says'),
        EnhanceStyle.friendly => context.tr('همین پیش‌نویس رو خودمونی و گرم بنویس؛ حرفش عوض نشه', 'Rewrite this draft warm and casual; keep what it says'),
      };
}

/// «بهترش کن» over the message box — small and quiet, like Telegram's Enhance:
/// tap = tidier and more polite; ⌃ = pick a style; ↶ = back to what you wrote.
class EnhanceBar extends StatefulWidget {
  const EnhanceBar({super.key, required this.busy, required this.canUndo, required this.onEnhance, required this.onUndo});
  final bool busy;
  final bool canUndo;
  final void Function(EnhanceStyle style) onEnhance;
  final VoidCallback onUndo;

  @override
  State<EnhanceBar> createState() => _EnhanceBarState();
}

class _EnhanceBarState extends State<EnhanceBar> with SingleTickerProviderStateMixin {
  bool _menu = false;
  late final _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didUpdateWidget(EnhanceBar old) {
    super.didUpdateWidget(old);
    if (widget.busy && !_spin.isAnimating) _spin.repeat();
    if (!widget.busy && _spin.isAnimating) _spin.stop();
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  // neutral frosted glass (0.50): no colour of its own, a hairline to see its edge
  BoxDecoration get _glass => BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        color: C.dark ? Colors.white.withValues(alpha: 0.07) : Colors.black.withValues(alpha: 0.035),
        border: Border.all(color: C.dark ? Colors.white.withValues(alpha: 0.10) : Colors.black.withValues(alpha: 0.07), width: 0.6),
      );

  void _pick(EnhanceStyle s) {
    setState(() => _menu = false);
    widget.onEnhance(s);
  }

  @override
  Widget build(BuildContext context) {
    final fg = C.sub2;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomLeft,
          child: !_menu
              ? const SizedBox(height: 0)
              : Container(
                  width: 190,
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    color: C.dark ? const Color(0xFF1E1B2C) : C.card,
                    border: Border.all(color: C.dark ? Colors.white.withValues(alpha: 0.10) : C.line),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 18, offset: const Offset(0, 6))],
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    for (final s in EnhanceStyle.values)
                      Tap(
                        onTap: () => _pick(s),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child: Directionality(
                            textDirection: context.isFa ? TextDirection.rtl : TextDirection.ltr,
                            child: Row(children: [
                              Icon(s.icon, size: 15, color: C.sub),
                              const SizedBox(width: 8),
                              Expanded(child: AutoText(s.label(context), style: TextStyle(fontSize: 13, color: C.ink))),
                            ]),
                          ),
                        ),
                      ),
                  ]),
                ),
        ),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            height: 30,
            decoration: _glass,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Tap(
                onTap: widget.busy ? () {} : () => _pick(EnhanceStyle.polite),
                scale: 0.95,
                child: Padding(
                  padding: const EdgeInsets.only(left: 11, right: 8),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    RotationTransition(
                      turns: _spin,
                      child: Icon(Icons.auto_awesome_rounded, size: 15, color: fg),
                    ),
                    const SizedBox(width: 6),
                    AutoText(
                      widget.busy ? context.tr('دارم مرتبش می‌کنم…', 'Tidying…') : context.tr('بهترش کن', 'Enhance'),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg),
                    ),
                  ]),
                ),
              ),
              Container(width: 1, height: 14, color: fg.withValues(alpha: 0.2)),
              Tap(
                onTap: widget.busy ? () {} : () => setState(() => _menu = !_menu),
                label: context.tr('سبک‌ها', 'Styles'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: AnimatedRotation(
                    turns: _menu ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(Icons.keyboard_arrow_up_rounded, size: 18, color: fg),
                  ),
                ),
              ),
            ]),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
            child: !widget.canUndo || widget.busy
                ? const SizedBox.shrink()
                : Padding(
                    key: const ValueKey('undo'),
                    padding: const EdgeInsets.only(left: 6),
                    child: Tap(
                      onTap: widget.onUndo,
                      label: context.tr('برگردون', 'Undo'),
                      child: Container(width: 30, height: 30, decoration: _glass, child: Icon(Icons.undo_rounded, size: 16, color: fg)),
                    ),
                  ),
          ),
        ]),
      ]),
    );
  }
}

/// Light sweeping over the message box while it's being rewritten.
class EnhanceShimmer extends StatefulWidget {
  const EnhanceShimmer({super.key});
  @override
  State<EnhanceShimmer> createState() => _EnhanceShimmerState();
}

class _EnhanceShimmerState extends State<EnhanceShimmer> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _a,
          builder: (_, __) => DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.transparent, _lilac.withValues(alpha: C.dark ? 0.28 : 0.35), Colors.transparent],
                stops: const [0.3, 0.5, 0.7],
                transform: _Slide(1 - _a.value),
              ),
            ),
          ),
        ),
      );
}

/// «روی گوشی» / «سرور»: where the words are being written right now.
class _EngineBadge extends StatelessWidget {
  const _EngineBadge({required this.onPhone, required this.soft});

  final bool onPhone;
  final Color soft;

  @override
  Widget build(BuildContext context) {
    final c = onPhone ? const Color(0xFF16A34A) : const Color(0xFFF59E0B);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20), border: Border.all(color: c.withValues(alpha: 0.35), width: 0.6)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(onPhone ? Icons.smartphone_rounded : Icons.cloud_outlined, size: 9.5, color: c),
        const SizedBox(width: 3),
        Text(onPhone ? context.tr('روی گوشی', 'On phone') : context.tr('سرور', 'Server'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c, fontFamily: 'Vazirmatn')),
      ]),
    );
  }
}

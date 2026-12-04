import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../media/dictation.dart';
import '../media/whisper_stt.dart';
import '../net_type.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';

const _ring = [Color(0xFF7F77DD), Color(0xFF5DCAA5), Color(0xFFED93B1), Color(0xFF85B7EB), Color(0xFF7F77DD)];

/// The glowing card over the message box while you talk (voice typing): a coloured
/// ring turns around it, the wave follows your voice and the words come in as
/// they're heard.
class VoiceTypingPanel extends StatefulWidget {
  const VoiceTypingPanel({
    super.key,
    required this.text,
    required this.level,
    required this.seconds,
    required this.writing,
    required this.onCancel,
    this.onVoice,
  });

  /// Words heard so far.
  final String text;
  /// 0…1, the voice right now.
  final double level;
  final int seconds;
  /// The phone can't write this language live: the words come from the server after you let go.
  final bool writing;
  final VoidCallback onCancel;
  /// Send a voice message instead.
  final VoidCallback? onVoice;

  @override
  State<VoiceTypingPanel> createState() => _VoiceTypingPanelState();
}

class _VoiceTypingPanelState extends State<VoiceTypingPanel> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  final _bars = List<double>.filled(22, 0.08, growable: true);

  @override
  void didUpdateWidget(VoiceTypingPanel old) {
    super.didUpdateWidget(old);
    if (old.level != widget.level) {
      _bars
        ..removeAt(0)
        ..add(math.max(0.08, widget.level));
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final words = widget.text.trim().isEmpty ? const <String>[] : widget.text.trim().split(RegExp(r'\s+'));
    final clock = '${widget.seconds ~/ 60}:${(widget.seconds % 60).toString().padLeft(2, '0')}';
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutBack,
      builder: (_, v, child) => Opacity(opacity: v.clamp(0.0, 1.0), child: Transform.translate(offset: Offset(0, 14 * (1 - v)), child: Transform.scale(scale: 0.96 + 0.04 * v, child: child))),
      child: AnimatedBuilder(
        animation: _spin,
        builder: (_, child) => Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: SweepGradient(colors: _ring, transform: GradientRotation(_spin.value * 2 * math.pi)),
            boxShadow: [
              BoxShadow(color: const Color(0xFF7F77DD).withValues(alpha: 0.28 + 0.25 * widget.level), blurRadius: 22, spreadRadius: 1),
              BoxShadow(color: const Color(0xFFED93B1).withValues(alpha: 0.16), blurRadius: 30, offset: const Offset(0, 6)),
            ],
          ),
          child: child,
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
          decoration: BoxDecoration(color: C.card.withValues(alpha: 0.97), borderRadius: BorderRadius.circular(20)),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              SizedBox(
                height: 22,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final b in _bars)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 110),
                      width: 3,
                      height: 4 + 18 * b,
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(2)),
                    ),
                ]),
              ),
              const SizedBox(width: 8),
              Text(fa ? faDigits(clock) : clock, style: TextStyle(fontSize: 12, color: C.accent, fontFeatures: const [FontFeature.tabularFigures()])),
              const Spacer(),
              if (widget.onVoice != null)
                Tap(
                  onTap: widget.onVoice!,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.mic_rounded, size: 14, color: C.sub),
                      const SizedBox(width: 3),
                      AutoText(context.tr('ویس بفرست', 'Send a voice'), style: TextStyle(fontSize: 11.5, color: C.sub, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
              Tap(
                onTap: widget.onCancel,
                label: context.tr('لغو', 'Cancel'),
                child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.close_rounded, size: 17, color: C.sub)),
              ),
            ]),
            const SizedBox(height: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 26, maxHeight: 130),
              child: SingleChildScrollView(
                reverse: true,
                child: words.isEmpty
                    ? _Shimmer(text: widget.writing ? context.tr('دارم می‌نویسم…', 'Writing…') : context.tr('دارم گوش می‌دم…', 'Listening…'))
                    : Directionality(
                        textDirection: dirOf(widget.text),
                        child: Wrap(spacing: 4, runSpacing: 2, children: [
                          for (var i = 0; i < words.length; i++) _Word(key: ValueKey('$i'), text: words[i]),
                        ]),
                      ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// A word that comes in soft and blurred, then settles (as if it was just understood).
class _Word extends StatelessWidget {
  const _Word({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOut,
        builder: (_, v, child) => Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, 5 * (1 - v)),
            child: v > 0.98 ? child : ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 5 * (1 - v), sigmaY: 5 * (1 - v)), child: child),
          ),
        ),
        child: Text(text, style: TextStyle(fontSize: 15.5, height: 1.6, color: C.ink)),
      );
}

/// Light passing over a line of text.
class _Shimmer extends StatefulWidget {
  const _Shimmer({required this.text});
  final String text;

  @override
  State<_Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<_Shimmer> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _a,
        builder: (_, child) => ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (r) => LinearGradient(
            colors: [C.sub, const Color(0xFFED93B1), C.sub],
            stops: const [0.3, 0.5, 0.7],
            transform: _Slide(_a.value),
          ).createShader(r),
          child: child,
        ),
        child: AutoText(widget.text, style: const TextStyle(fontSize: 15)),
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
              gradient: LinearGradient(colors: const [Color(0xFF534AB7), Color(0xFFD4537E), Color(0xFF534AB7)], transform: _Slide(_a.value)),
              boxShadow: [BoxShadow(color: const Color(0xFFD4537E).withValues(alpha: 0.3), blurRadius: 12)],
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

/// Settings › Chats: the on-phone voice model (only where the phone's own recogniser
/// has no Persian, e.g. iPhone). Downloads by itself on Wi-Fi; here you see it,
/// fetch it now, update or remove it.
class SttModelTile extends StatelessWidget {
  const SttModelTile({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return FutureBuilder<bool>(
      future: Dictation.I.phoneKnows(store.sttLang),
      builder: (context, snap) {
        // only to see or remove a model already on the phone (the server writes now)
        if (snap.data != false || WhisperStt.I.state.value == SttModelState.missing) return const SizedBox.shrink();
        final m = WhisperStt.I;
        return ValueListenableBuilder<SttModelState>(
          valueListenable: m.state,
          builder: (context, st, _) => ValueListenableBuilder<double>(
            valueListenable: m.progress,
            builder: (context, p, _) {
              final fa = context.isFa;
              final value = switch (st) {
                SttModelState.ready => context.tr('آماده', 'Ready'),
                SttModelState.downloading => fa ? 'دانلود ${faDigits('${(p * 100).round()}')}٪' : 'Downloading ${(p * 100).round()}%',
                SttModelState.failed => context.tr('دانلود نشد', 'Download failed'),
                SttModelState.missing => fa ? '${faDigits('${WhisperStt.approxMb}')} مگ — با وای‌فای' : '${WhisperStt.approxMb} MB — on Wi-Fi',
              };
              return STile(
                icon: Icons.memory_rounded,
                color: const Color(0xFF5856D6),
                title: context.tr('مدل صدا روی گوشی', 'On-phone voice model'),
                value: value,
                onTap: st == SttModelState.downloading ? null : () => _actions(context, st),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _actions(BuildContext context, SttModelState st) async {
    final m = WhisperStt.I;
    final pick = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText(ctx.tr('مدل صدا روی گوشی', 'On-phone voice model'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
            const SizedBox(height: 6),
            AutoText(
                ctx.tr('تایپ با صدا روی همین گوشی، بدون فرستادن صدات جایی و بدون منتظر سرور موندن. حدود ${faDigits('${WhisperStt.approxMb}')} مگ؛ خودش با وای‌فای دانلود می‌شه.',
                    'Voice typing on this phone, nothing sent anywhere and no waiting for a server. About ${WhisperStt.approxMb} MB; it downloads by itself on Wi-Fi.'),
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
        if (!NetType.wifi && context.mounted) toast(context, context.tr('با اینترنت گوشی دانلود می‌شه (~${faDigits('${WhisperStt.approxMb}')} مگ)', 'Downloading on mobile data (~${WhisperStt.approxMb} MB)'));
        unawaited(m.download(wifiOnly: false));
      case 'update':
        unawaited(m.update());
      case 'remove':
        await m.remove();
    }
  }
}

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme.dart';

/// Liquid glass, made on the phone's graphics chip (shaders/liquid_glass.frag):
/// like Telegram's: bent at the rim, softened a little behind, a white wash on top. The rim bends the light; inside, what's behind ripples a
/// little, so it never lines up with what's written on the glass.
///
/// Needs the Impeller engine (iOS; Android 10+). Where it isn't there, the glass
/// falls back to a light blur with more tint, so text stays readable.
class Glass {
  Glass._();

  static ui.FragmentProgram? _program;
  static ui.FragmentProgram? _fade;

  /// Real refraction available on this phone.
  static bool get live => _program != null;

  /// Off from Settings (weak phones, or taste): the fallback is used everywhere.
  static bool off = false;

  static Future<void> init() async {
    try {
      if (!ui.ImageFilter.isShaderFilterSupported) return;
      _program = await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
    } catch (_) {
      _program = null;
    }
    if (_program == null) return;
    try {
      _fade = await ui.FragmentProgram.fromAsset('shaders/fade_blur.frag');
    } catch (_) {
      _fade = null;
    }
  }

  /// G4: the blur that grows toward the top can be drawn here.
  static bool get fades => _fade != null && !off;
}

/// G4 (24-12): what's behind goes soft little by little toward the top (sharp at the lower edge).
/// Put it only where [Glass.fades]; elsewhere a plain colour fade does the job.
class FadeBlur extends LeafRenderObjectWidget {
  const FadeBlur({super.key, this.reach = 12});

  /// How far the blur reaches at the very top, in logical pixels.
  final double reach;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFadeBlur(reach, MediaQuery.devicePixelRatioOf(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject r) {
    (r as _RenderFadeBlur)
      ..reach = reach
      ..dpr = MediaQuery.devicePixelRatioOf(context)
      ..markNeedsPaint();
  }
}

class _RenderFadeBlur extends RenderBox {
  _RenderFadeBlur(this.reach, this.dpr);
  double reach;
  double dpr;
  ui.FragmentShader? _shader;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final program = Glass._fade;
    if (program == null || size.isEmpty) return;
    final sh = _shader ??= program.fragmentShader();
    final g = localToGlobal(Offset.zero);
    // index 0–1 is the engine's own (texture size)
    sh
      ..setFloat(2, g.dx * dpr)
      ..setFloat(3, g.dy * dpr)
      ..setFloat(4, size.width * dpr)
      ..setFloat(5, size.height * dpr)
      ..setFloat(6, reach * dpr);
    context.pushClipRect(needsCompositing, offset, Offset.zero & size, (c, o) {
      final l = layer is BackdropFilterLayer ? layer! as BackdropFilterLayer : BackdropFilterLayer();
      l.filter = ui.ImageFilter.shader(sh);
      layer = l;
      c.pushLayer(l, (_, __) {}, o);
    });
  }

  @override
  void dispose() {
    _shader?.dispose();
    _shader = null;
    super.dispose();
  }
}

/// How the glass treats what's behind it.
enum GlassBend {
  /// Bars and buttons: clear, only the rim bends (a light ripple inside).
  clear,

  /// Cards with text on them: what's behind bends more, so it never mixes with the text.
  text,

  /// The recording rings: a thick lens — strong bend, no blur.
  lens,
}

class GlassBox extends StatelessWidget {
  const GlassBox({
    super.key,
    required this.child,
    this.radius = 22,
    this.bend = GlassBend.text,
    this.tint,
    this.shadow = true,
    this.padding,
    this.clipper,
    this.rim = true,
  });

  /// A shape other than a rounded box (the recording rings' soft blobs).
  final CustomClipper<Path>? clipper;
  final bool rim;

  final Widget child;
  final double radius;
  final GlassBend bend;

  /// 0..1 — how much white (light) or dusk (dark) sits on the glass.
  final double? tint;
  final bool shadow;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final dark = C.dark;
    final live = Glass.live && !Glass.off;
    final r = BorderRadius.circular(radius);
    final a = tint ??
        (bend == GlassBend.lens ? 0.05 : null) ??
        (live
            ? (bend == GlassBend.text ? (dark ? 0.50 : 0.60) : (dark ? 0.38 : 0.50))
            : (bend == GlassBend.text ? (dark ? 0.78 : 0.80) : (dark ? 0.62 : 0.66)));
    final fill = dark ? Color.fromRGBO(38, 36, 50, a) : Color.fromRGBO(255, 255, 255, a);
    Widget body = CustomPaint(
      foregroundPainter: rim ? _Rim(radius: radius, dark: dark) : null,
      child: DecoratedBox(
        decoration: BoxDecoration(color: fill, borderRadius: r),
        child: padding == null ? child : Padding(padding: padding!, child: child),
      ),
    );
    final backdrop = _Backdrop(radius: radius, bend: bend, dark: dark, live: live, dpr: MediaQuery.devicePixelRatioOf(context), child: body);
    body = clipper != null ? ClipPath(clipper: clipper, child: backdrop) : ClipRRect(borderRadius: r, child: backdrop);
    if (shadow) {
      body = DecoratedBox(
        decoration: BoxDecoration(borderRadius: r, boxShadow: [
          BoxShadow(color: Color(dark ? 0x66000000 : 0x2423165F), blurRadius: 26, offset: const Offset(0, 10)),
          BoxShadow(color: Color(dark ? 0x33000000 : 0x1223165F), blurRadius: 5, offset: const Offset(0, 2)),
        ]),
        child: body,
      );
    }
    return body;
  }
}

class _Backdrop extends SingleChildRenderObjectWidget {
  const _Backdrop({required this.radius, required this.bend, required this.dark, required this.live, required this.dpr, super.child});

  final double radius;
  final GlassBend bend;
  final bool dark;
  final bool live;
  final double dpr;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBackdrop(radius: radius, bend: bend, dark: dark, live: live, dpr: dpr);

  @override
  void updateRenderObject(BuildContext context, _RenderBackdrop r) {
    r
      ..radius = radius
      ..bend = bend
      ..dark = dark
      ..live = live
      ..dpr = dpr
      ..markNeedsPaint();
  }
}

class _RenderBackdrop extends RenderProxyBox {
  _RenderBackdrop({required this.radius, required this.bend, required this.dark, required this.live, required this.dpr});

  double radius;
  GlassBend bend;
  bool dark;
  bool live;
  double dpr;
  ui.FragmentShader? _shader;

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    ui.ImageFilter filter;
    final program = Glass._program;
    if (live && program != null) {
      final sh = _shader ??= program.fragmentShader();
      final g = localToGlobal(Offset.zero);
      final w = size.width, h = size.height;
      final short = math.min(w, h);
      final text = bend == GlassBend.text;
      final lens = bend == GlassBend.lens;
      // index 0–1 is the engine's own (texture size)
      sh
        ..setFloat(2, g.dx * dpr)
        ..setFloat(3, g.dy * dpr)
        ..setFloat(4, w * dpr)
        ..setFloat(5, h * dpr)
        ..setFloat(6, radius * dpr)
        ..setFloat(7, short * (lens ? 0.5 : 0.34) * dpr)
        ..setFloat(8, (lens ? math.min(short * 0.26, 26.0) : math.min(short * 0.15, 14.0)) * dpr)
        ..setFloat(9, (text ? math.min(short * 0.08, 8.0) : math.min(short * 0.04, 3.0)) * dpr)
        ..setFloat(10, dark ? 1.10 : 1.04);
      // like Telegram (13-12): what's behind is bent, then softened a little, so it never
      // fights with what's written on the glass (blur after the bend keeps the shader's coordinates)
      filter = lens ? ui.ImageFilter.shader(sh) : ui.ImageFilter.compose(
        outer: ui.ImageFilter.blur(sigmaX: text ? 7 : 4.5, sigmaY: text ? 7 : 4.5, tileMode: TileMode.clamp),
        inner: ui.ImageFilter.shader(sh),
      );
    } else {
      filter = ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14);
    }
    final l = layer is BackdropFilterLayer ? layer! as BackdropFilterLayer : BackdropFilterLayer();
    l.filter = filter;
    layer = l;
    context.pushLayer(l, super.paint, offset);
  }

  @override
  void dispose() {
    _shader?.dispose();
    _shader = null;
    super.dispose();
  }
}

/// The glass edge: bright where the light hits (top-left), faint below.
class _Rim extends CustomPainter {
  _Rim({required this.radius, required this.dark});

  final double radius;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect.deflate(0.5), Radius.circular(radius));
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0x66FFFFFF), Color(0x14FFFFFF), Color(0x33FFFFFF)]
              : const [Color(0xF2FFFFFF), Color(0x52FFFFFF), Color(0x99FFFFFF)],
          stops: const [0, 0.55, 1],
        ).createShader(rect),
    );
    // the inner glint along the top-left
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(1.5), Radius.circular(math.max(0, radius - 1.5))),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.center,
          colors: [Colors.white.withAlpha(dark ? 60 : 200), Colors.white.withAlpha(0)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_Rim old) => old.dark != dark || old.radius != radius;
}

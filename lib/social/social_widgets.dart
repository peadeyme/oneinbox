import 'dart:io';

import 'package:flutter/material.dart';

import '../server.dart';
import '../theme.dart';
import '../widgets.dart';
import '../app_state.dart' show tl;
import 'social_api.dart';

/// A picture from Instagram (post cover, profile photo), downloaded once and kept.
class NetThumb extends StatefulWidget {
  const NetThumb({super.key, required this.url, this.size = 44, this.height, this.radius = 12, this.circle = false, this.fallback});

  final String? url;
  final double size;
  /// Taller than wide (post covers); defaults to [size].
  final double? height;
  final double radius;
  final bool circle;
  final Widget? fallback;

  @override
  State<NetThumb> createState() => _NetThumbState();
}

class _NetThumbState extends State<NetThumb> {
  String? _path;

  @override
  void initState() {
    super.initState();
    _get();
  }

  @override
  void didUpdateWidget(NetThumb old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _path = null;
      _get();
    }
  }

  void _get() {
    final u = widget.url;
    if (u == null) return;
    Server.cacheUrl(u, ext: '.jpg').then((p) {
      if (mounted && p != null && u == widget.url) setState(() => _path = p);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final h = widget.height ?? s;
    final fb = widget.fallback ?? Icon(Icons.image_outlined, size: s * 0.42, color: C.sub3);
    return Container(
      width: s,
      height: h,
      clipBehavior: Clip.antiAlias,
      decoration: widget.circle ? BoxDecoration(color: C.chip, shape: BoxShape.circle) : squircle(color: C.chip, radius: widget.radius),
      child: _path == null
          ? Center(child: fb)
          : Image.file(
              File(_path!),
              fit: BoxFit.cover,
              width: s,
              height: h,
              cacheWidth: (s * MediaQuery.devicePixelRatioOf(context)).round(),
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => Center(child: fb),
            ),
    );
  }
}

/// «پست» · «ریلز» · «استوری» · «لایو» · «تبلیغ» label.
class SourceBadge extends StatelessWidget {
  const SourceBadge({super.key, required this.kind, this.mention = false});

  final PostKind kind;
  final bool mention;

  static (String, IconData, Color) look(PostKind k, {bool mention = false}) => switch (k) {
        PostKind.reel => (tl('ریلز', 'Reel'), Icons.movie_outlined, const Color(0xFF8E44EC)),
        PostKind.story => (mention ? tl('منشن استوری', 'Story mention') : tl('استوری', 'Story'), Icons.amp_stories_outlined, const Color(0xFFE1306C)),
        PostKind.live => (tl('لایو', 'Live'), Icons.sensors_rounded, const Color(0xFFE5484D)),
        PostKind.ad => (tl('تبلیغ', 'Ad'), Icons.campaign_outlined, const Color(0xFFF5A524)),
        PostKind.post => (tl('پست', 'Post'), Icons.grid_on_rounded, const Color(0xFF2271C3)),
      };

  @override
  Widget build(BuildContext context) {
    final (t, i, c) = look(kind, mention: mention);
    return Container(
      padding: const EdgeInsets.fromLTRB(7, 2, 8, 2),
      decoration: BoxDecoration(color: c.withAlpha(C.dark ? 60 : 28), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(i, size: 12.5, color: c),
        const SizedBox(width: 4),
        AutoText(t, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c)),
      ]),
    );
  }
}

/// The 3-part (or n-part) capsule switch used inside the Instagram tab.
class CapsuleSwitch extends StatelessWidget {
  const CapsuleSwitch({super.key, required this.items, required this.index, required this.onChanged});

  final List<String> items;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      padding: const EdgeInsets.all(3),
      decoration: squircle(color: C.capsule, radius: 19),
      child: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth / items.length;
        final rtl = Directionality.of(context) == TextDirection.rtl;
        return Stack(children: [
          AnimatedPositioned(
            duration: Motion.d(300),
            curve: kEase,
            top: 0,
            bottom: 0,
            left: rtl ? null : w * index,
            right: rtl ? w * index : null,
            width: w,
            child: Container(
              decoration: BoxDecoration(
                color: C.pill,
                borderRadius: BorderRadius.circular(16),
                boxShadow: C.dark ? null : const [BoxShadow(color: Color(0x1A141428), blurRadius: 8, offset: Offset(0, 2))],
              ),
            ),
          ),
          Row(children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: Tap(
                  onTap: () => onChanged(i),
                  child: Center(
                    child: AutoText(
                      items[i],
                      maxLines: 1,
                      style: TextStyle(fontSize: 13.5, fontWeight: i == index ? FontWeight.w700 : FontWeight.w500, color: i == index ? C.ink : C.sub),
                    ),
                  ),
                ),
              ),
          ]),
        ]);
      }),
    );
  }
}

/// Small filter chips (همه · پست · ریلز · استوری).
class FilterChips extends StatelessWidget {
  const FilterChips({super.key, required this.items, required this.index, required this.onChanged, this.color});

  final List<String> items;
  final int index;
  final ValueChanged<int> onChanged;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: SizedBox(
        height: 30,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          children: [
            for (var i = 0; i < items.length; i++)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 7),
                child: Tap(
                  scale: 0.95,
                  onTap: () => onChanged(i),
                  child: AnimatedContainer(
                    duration: Motion.d(200),
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i == index ? C.ink.withAlpha(C.dark ? 36 : 230) : C.chip,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: AutoText(items[i],
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: i == index ? (C.dark ? C.ink : C.bg) : C.text2)),
                  ),
                ),
              ),
          ],
        ),
      ),
      );
}

/// Instagram-style error / empty block with a retry.
class SocialMessage extends StatelessWidget {
  const SocialMessage({super.key, required this.icon, required this.title, this.body, this.action, this.onAction});

  final IconData icon;
  final String title;
  final String? body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 48),
        child: Column(children: [
          Icon(icon, size: 40, color: C.sub3),
          const SizedBox(height: 12),
          AutoText(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
          if (body != null) ...[
            const SizedBox(height: 5),
            AutoText(body!, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: C.sub, height: 1.6)),
          ],
          if (action != null && onAction != null) ...[
            const SizedBox(height: 14),
            Tap(
              onTap: onAction,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                decoration: squircle(color: C.accentSoft, radius: 20),
                child: AutoText(action!, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.accent)),
              ),
            ),
          ],
        ]),
      );
}

/// Quiet text tabs with a thin sliding underline (Instagram-style), for
/// sections inside a tab — lighter than the capsule above it.
class UnderlineTabs extends StatelessWidget {
  const UnderlineTabs({super.key, required this.items, required this.index, required this.onChanged});

  final List<String> items;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth / items.length;
        final rtl = Directionality.of(context) == TextDirection.rtl;
        return Stack(children: [
          Positioned(left: 0, right: 0, bottom: 0, child: Container(height: 0.5, color: C.rowLine)),
          AnimatedPositioned(
            duration: Motion.d(280),
            curve: kEase,
            bottom: 0,
            left: rtl ? null : w * index + w * 0.3,
            right: rtl ? w * index + w * 0.3 : null,
            width: w * 0.4,
            child: Container(height: 2, decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(1))),
          ),
          Row(children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: Tap(
                  scale: 0.97,
                  onTap: () => onChanged(i),
                  child: Center(
                    child: AutoText(
                      items[i],
                      maxLines: 1,
                      style: TextStyle(fontSize: 13, fontWeight: i == index ? FontWeight.w700 : FontWeight.w500, color: i == index ? C.ink : C.sub, letterSpacing: -0.1),
                    ),
                  ),
                ),
              ),
          ]),
        ]);
      }),
    );
  }
}

/// A small frosted-glass pill (floating actions over a list).
class GlassPill extends StatelessWidget {
  const GlassPill({super.key, required this.child, this.height = 38});

  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) => LiquidGlass(
        height: height,
        radius: height / 2,
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Center(widthFactor: 1, child: child)),
      );
}

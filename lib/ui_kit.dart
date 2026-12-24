import 'dart:math' show min;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'theme.dart';
import 'widgets.dart';

/// The newer screens' small parts: round buttons, the title pill in the middle
/// of a header, white cards with a hairline, and plain chips.

/// A 44-point round button (white with a hairline; [filled] = the screen's main action).
class CircleBtn extends StatelessWidget {
  const CircleBtn({super.key, required this.icon, required this.label, this.onTap, this.filled = false, this.size = 44, this.iconColor, this.child});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool filled;
  final double size;
  final Color? iconColor;

  /// Shown instead of the icon (a letter, a spinner).
  final Widget? child;

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        label: label,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: filled ? C.accentFill : C.card,
            shape: BoxShape.circle,
            border: filled ? null : Border.all(color: C.edge),
          ),
          alignment: Alignment.center,
          child: child ?? Icon(icon, size: 21, color: iconColor ?? (filled ? Colors.white : C.ink)),
        ),
      );
}

/// A page's wide button ([quiet] = the second choice; null = not possible now).
class BigBtn extends StatelessWidget {
  const BigBtn({super.key, required this.label, required this.onTap, this.quiet = false});

  final String label;
  final VoidCallback? onTap;
  final bool quiet;

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        label: label,
        scale: 0.98,
        child: Container(
          constraints: const BoxConstraints(minHeight: 50),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: quiet ? C.card : (onTap == null ? C.chip : C.accentFill),
            border: quiet ? Border.all(color: C.edge) : null,
            borderRadius: BorderRadius.circular(16),
          ),
          child: AutoText(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: quiet ? C.ink : (onTap == null ? C.sub : Colors.white))),
        ),
      );
}

/// The title in the middle of a header: one or two lines in a white pill.
class HeaderPill extends StatelessWidget {
  const HeaderPill({super.key, required this.title, this.sub, this.onTap, this.expand = false});

  final String title;
  final String? sub;
  final VoidCallback? onTap;

  /// Fills the room between the round buttons (a chat's name) instead of hugging the text
  /// in the middle. Either way it takes the room between them (put it straight in a Row).
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final pill = Tap(
      onTap: onTap,
      scale: onTap == null ? 1 : 0.98,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: C.edge)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          AutoText(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: sub == null ? 16 : 14.5, fontWeight: FontWeight.w600, color: C.ink, height: 1.25)),
          if (sub != null && sub!.isNotEmpty) AutoText(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: C.sub, height: 1.25)),
        ]),
      ),
    );
    return Expanded(child: expand ? pill : Center(child: pill));
  }
}

/// A white card with a hairline, on [C.canvas].
class CardBox extends StatelessWidget {
  const CardBox({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.radius = 16, this.onTap, this.dashed = false});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;

  /// «+ new»: no fill, a lighter line.
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: dashed ? Colors.transparent : C.card,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: dashed ? C.sub3 : C.edge),
      ),
      child: child,
    );
    return onTap == null ? box : Tap(onTap: onTap, scale: 0.98, child: box);
  }
}

/// A plain chip: white with a hairline, or ink-filled when [on].
class SoftChip extends StatelessWidget {
  const SoftChip({super.key, required this.label, this.on = false, this.onTap, this.icon, this.height = 32});

  final String label;
  final bool on;
  final VoidCallback? onTap;
  final IconData? icon;
  final double height;

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: on ? C.ink : C.card,
            borderRadius: BorderRadius.circular(height / 2),
            border: on ? null : Border.all(color: C.edge),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 15, color: on ? C.canvas : C.sub), const SizedBox(width: 4)],
            AutoText(label, style: TextStyle(fontSize: 13, fontWeight: on ? FontWeight.w600 : FontWeight.w500, color: on ? C.canvas : C.ink)),
          ]),
        ),
      );
}

/// A small grey section title.
class KitLabel extends StatelessWidget {
  const KitLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
        child: Row(children: [
          Expanded(child: AutoText(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.sub))),
          if (trailing != null) trailing!,
        ]),
      );
}

/// A panel that slides in from the left over the current screen (about half the
/// width); what's behind stays visible but blurred and dimmed. Tap outside or
/// swipe it left to close. Returns what the panel pops with.
Future<T?> pushSideDrawer<T>(BuildContext context, Widget child) {
  return Navigator.of(context).push<T>(PageRouteBuilder<T>(
    opaque: false,
    barrierDismissible: true,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 280),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (ctx, a, _) => _SideDrawer(anim: a, child: child),
  ));
}

class _SideDrawer extends StatelessWidget {
  const _SideDrawer({required this.anim, required this.child});
  final Animation<double> anim;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final panel = (w * 0.62).clamp(min(280.0, w * 0.9), 420.0).toDouble();
    final t = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: AnimatedBuilder(
        animation: t,
        builder: (ctx, _) => Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.of(context).maybePop(),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 8 * t.value, sigmaY: 8 * t.value),
                child: ColoredBox(color: Colors.black.withValues(alpha: 0.28 * t.value)),
              ),
            ),
          ),
          Positioned(
            left: -panel * (1 - t.value),
            top: 0,
            bottom: 0,
            width: panel,
            child: GestureDetector(
              onHorizontalDragEnd: (d) {
                if ((d.primaryVelocity ?? 0) < -250) Navigator.of(context).maybePop();
              },
              child: Material(
                color: C.bg,
                elevation: 12,
                shadowColor: Colors.black38,
                borderRadius: const BorderRadius.horizontal(right: Radius.circular(24)),
                clipBehavior: Clip.antiAlias,
                child: Directionality(textDirection: Directionality.of(context), child: child),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// E8 (24-12): the keyboard's real height, from the window itself. Inside the home tabs
/// `MediaQuery.viewInsets` is always 0: the page around them has already moved up and taken it out.
double keyboardOf(BuildContext context) {
  // (watched, so the page is built again when the keyboard moves)
  MediaQuery.viewInsetsOf(context);
  final v = View.of(context);
  return v.viewInsets.bottom / v.devicePixelRatio;
}

/// Builds again whenever the keyboard opens or closes, also where [MediaQuery] doesn't say so.
class KeyboardBuilder extends StatefulWidget {
  const KeyboardBuilder({super.key, required this.builder});
  final Widget Function(BuildContext context, double keyboard) builder;

  @override
  State<KeyboardBuilder> createState() => _KeyboardBuilderState();
}

class _KeyboardBuilderState extends State<KeyboardBuilder> with WidgetsBindingObserver {
  double _kb = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final kb = keyboardOf(context);
    if (kb != _kb) setState(() => _kb = kb);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _kb = keyboardOf(context));
}

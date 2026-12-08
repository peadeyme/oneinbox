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
          if (sub != null && sub!.isNotEmpty) AutoText(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: C.sub, height: 1.25)),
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
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
        child: Row(children: [
          Expanded(child: AutoText(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: C.sub))),
          if (trailing != null) trailing!,
        ]),
      );
}

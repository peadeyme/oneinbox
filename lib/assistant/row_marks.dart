import 'package:flutter/material.dart';

import '../app_state.dart' show faDigits;
import '../theme.dart';
import '../ui/motion.dart';

/// NX1 / NX4 (22-12): numbers on the chat rows. While you talk, every row on screen shows its
/// number, so «سومی» is what you see; when a name fits two people, only those rows are numbered
/// and the rest step back.
class RowMarks {
  RowMarks._();

  static final ValueNotifier<({Map<String, int> n, bool choosing})> I = ValueNotifier((n: const {}, choosing: false));

  static void set(Map<String, int> n, {bool choosing = false}) {
    final v = I.value;
    if (v.choosing == choosing && v.n.length == n.length && n.entries.every((e) => v.n[e.key] == e.value)) return;
    I.value = (n: n, choosing: choosing);
  }

  static void clear() => set(const {});
}

/// On the corner of a row's photo: its number, popped in.
class RowNumber extends StatelessWidget {
  const RowNumber({super.key, required this.id, required this.size, required this.child});

  final String id;
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: RowMarks.I,
        child: child,
        builder: (context, v, child) {
          final n = v.n[id];
          final fa = Directionality.of(context) == TextDirection.rtl || Localizations.localeOf(context).languageCode == 'fa';
          return Stack(clipBehavior: Clip.none, children: [
            child!,
            // F9 (22-12): small, on the photo's corner — the face stays visible
            Positioned(
              left: -3,
              top: -3,
              child: IgnorePointer(
                child: AnimatedSwitcher(
                  duration: Motion.d(260),
                  reverseDuration: Motion.d(160),
                  switchInCurve: Springs.pop,
                  switchOutCurve: Curves.easeOutCubic,
                  transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                  child: n == null
                      ? const SizedBox.shrink(key: ValueKey(0))
                      : Container(
                          key: ValueKey(n),
                          height: 23,
                          constraints: const BoxConstraints(minWidth: 23),
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: const Color(0xFF5A4BDB), borderRadius: BorderRadius.circular(12), border: Border.all(color: C.canvas, width: 2)),
                          child: Text(fa ? faDigits('$n') : '$n',
                              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, height: 1.15, fontWeight: FontWeight.w800, color: Colors.white, decoration: TextDecoration.none)),
                        ),
                ),
              ),
            ),
          ]);
        },
      );
}

/// Around a whole row: faded while the assistant asks «کدوم؟» about others.
class RowDim extends StatelessWidget {
  const RowDim({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: RowMarks.I,
        child: child,
        builder: (context, v, child) => AnimatedOpacity(opacity: v.choosing && !v.n.containsKey(id) ? 0.25 : 1, duration: Motion.d(260), child: child),
      );
}

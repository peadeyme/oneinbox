import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../assistant/studio_jobs.dart';
import '../server.dart' show ApiError;
import '../theme.dart';
import '../widgets.dart';
import 'social_widgets.dart' show NetThumb;

/// C5 (24-12): the smart DM for «the next post» went on a post by itself: which one, with its
/// picture, and «این نبود» (it comes off and waits for the next one). Shown until you answer.
class NextBoundCard extends StatefulWidget {
  const NextBoundCard({super.key, this.margin = EdgeInsets.zero});
  final EdgeInsets margin;

  @override
  State<NextBoundCard> createState() => _NextBoundCardState();
}

class _NextBoundCardState extends State<NextBoundCard> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    NextBound.load();
  }

  Future<void> _wrong() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await NextBound.wrong();
      HapticFeedback.mediumImpact();
      if (mounted) toast(context, tl('برداشتمش؛ منتظر پست بعدیه', 'Off; it waits for the next post'));
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, tl('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: NextBound.last,
        builder: (context, n, _) {
          if (n == null) return const SizedBox.shrink();
          Widget btn(String t, VoidCallback onTap, Color ink) => Tap(
                onTap: _busy ? null : onTap,
                label: t,
                child: Container(constraints: const BoxConstraints(minHeight: 44), alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 14), child: AutoText(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: ink))),
              );
          return Container(
            margin: widget.margin,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            decoration: squircle(color: C.card, radius: 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                NetThumb(url: n.thumb, size: 56, radius: 14),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    AutoText(tl('دایرکت هوشمند روی این پست روشن شد', 'The smart DM is on for this post'), style: TextStyle(fontSize: 15, height: 1.5, fontWeight: FontWeight.w700, color: C.ink)),
                    AutoText([if (n.title.isNotEmpty) '«${n.title}»', if (n.late > 0) tl('${num2(n.late, true)} کامنت دقیقه‌های اول هم جواب گرفت', '${n.late} early comments answered too')].join(' · '),
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.6, color: C.sub)),
                  ]),
                ),
              ]),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                btn(tl('این نبود', 'Not this one'), _wrong, C.red),
                btn(tl('درسته', 'Right'), NextBound.ok, C.accent),
              ]),
            ]),
          );
        },
      );
}

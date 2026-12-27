import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../assistant/studio_jobs.dart';
import '../server.dart' show ApiError;
import '../store/site.dart' show SiteProduct;
import '../theme.dart';
import '../ui_kit.dart';
import '../widgets.dart';

/// C2 / C3 (24-12): «با دستیار بنویس» inside the composer: from a product, an idea, or the picked
/// photo itself; three versions, changed with a tap, then it's in the box.
class CaptionSheet extends StatefulWidget {
  const CaptionSheet({super.key, this.photos = const []});

  /// The picked photos (for a video, a few of its frames).
  final List<String> photos;

  static Future<String?> open(BuildContext context, {List<String> photos = const []}) => showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        backgroundColor: C.card,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
        builder: (_) => CaptionSheet(photos: photos),
      );

  @override
  State<CaptionSheet> createState() => _CaptionSheetState();
}

class _CaptionSheetState extends State<CaptionSheet> {
  final _about = TextEditingController();
  CaptionDraft? _c;
  String? _busy, _error;

  @override
  void dispose() {
    _about.dispose();
    super.dispose();
  }

  Future<void> _do(String what, Future<CaptionDraft> Function() f) async {
    if (_busy != null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = what;
      _error = null;
    });
    try {
      final c = await f();
      if (mounted) setState(() => _c = c);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = tl('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
    }
    if (mounted) setState(() => _busy = null);
  }

  void _write(String about) {
    final store = context.store;
    _do(tl('دارم می‌نویسم…', 'Writing…'), () => Captions.write(store, about, fa: store.isFa));
  }

  void _fromPhoto() {
    final store = context.store;
    _do(tl('دارم عکس رو نگاه می‌کنم…', 'Looking at the photo…'), () async {
      final shows = await Captions.look(store, widget.photos, fa: store.isFa);
      return Captions.write(store, _about.text.trim(), fa: store.isFa, shows: shows);
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = _c;
    final me = store.settings.personal;
    final ps = me ? <SiteProduct>[] : store.products.where((p) => p.active && p.inStock).take(6).toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 18, 16, 14 + keyboardOf(context)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.72),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoText(tl('کپشن با دستیار', 'Caption with the assistant'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
          const SizedBox(height: 12),
          if (_busy != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 26),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: C.accent)),
                const SizedBox(width: 12),
                AutoText(_busy!, style: TextStyle(fontSize: 15, color: C.sub)),
              ]),
            )
          else if (c == null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(16)),
              child: Directionality(
                textDirection: fieldDir(),
                child: TextField(
                  controller: _about,
                  textDirection: fieldDir(),
                  minLines: 1,
                  maxLines: 3,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 16, height: 1.5, color: C.ink),
                  decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf(me ? tl('موضوع پست', 'What it’s about') : tl('اسم محصول یا موضوع پست', 'A product or an idea')), hintStyle: TextStyle(color: C.sub, fontSize: 16)),
                ),
              ),
            ),
            if (ps.isNotEmpty && _about.text.isEmpty) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final p in ps) SoftChip(label: p.name, onTap: () => _write(p.name))]),
            ],
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: AutoText(_error!, style: TextStyle(fontSize: 14, height: 1.6, color: C.red))),
            const SizedBox(height: 14),
            Row(children: [
              if (widget.photos.isNotEmpty) ...[
                Expanded(child: BigBtn(label: tl('از روی همین عکس', 'From this photo'), quiet: _about.text.trim().isNotEmpty, onTap: _fromPhoto)),
                const SizedBox(width: 8),
              ],
              Expanded(child: BigBtn(label: tl('بنویس', 'Write'), quiet: widget.photos.isNotEmpty && _about.text.trim().isEmpty, onTap: _about.text.trim().isEmpty ? null : () => _write(_about.text.trim()))),
            ]),
            if (widget.photos.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: AutoText(tl('برای «از روی همین عکس»، عکس کوچیک‌شده یه بار برای هوش مصنوعی می‌ره و نگه داشته نمی‌شه.', 'For “from this photo”, a small copy goes to the AI once and isn’t kept.'), style: TextStyle(fontSize: 13, height: 1.6, color: C.sub)),
              ),
          ] else ...[
            Row(children: [
              for (var i = 0; i < c.versions.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Tap(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => c.pick = i);
                    },
                    label: c.versions[i].$1,
                    child: Container(
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: i == c.pick ? C.accentSoft : C.field, borderRadius: BorderRadius.circular(14)),
                      child: AutoText(c.versions[i].$1, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: i == c.pick ? C.accent : C.ink)),
                    ),
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 12),
            Flexible(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(18)),
                child: SingleChildScrollView(child: AutoText(c.text, textDirection: dirOf(c.text), style: TextStyle(fontSize: 15, height: 1.75, color: C.ink))),
              ),
            ),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: AutoText(_error!, style: TextStyle(fontSize: 14, color: C.red))),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final (how, f, e) in const [('warm', 'صمیمی‌تر', 'Warmer'), ('short', 'کوتاه‌تر', 'Shorter'), ('noprice', 'بدون قیمت', 'No price'), ('notags', 'بدون هشتگ', 'No hashtags'), ('again', 'یکی دیگه', 'Another')])
                  Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: SoftChip(label: tl(f, e), onTap: () => _do(tl('دارم عوضش می‌کنم…', 'Changing it…'), () => Captions.change(store, c, how, fa: store.isFa)))),
              ]),
            ),
            const SizedBox(height: 12),
            BigBtn(label: tl('بذارش تو کپشن', 'Use it'), onTap: () => Navigator.of(context).pop(c.text)),
          ],
        ]),
      ),
    );
  }
}

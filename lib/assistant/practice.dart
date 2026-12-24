import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/seller_brain.dart' show ProductFinder;
import '../app_state.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../ui_kit.dart';
import '../widgets.dart';
import 'companion.dart';
import 'job_talk.dart';
import 'memory.dart';

/// E5 (24-12): one minute, five things to say, on a small made-up shop that lives only on this page.
/// Nothing here touches the real shop.
class PracticePage extends StatefulWidget {
  const PracticePage({super.key});

  @override
  State<PracticePage> createState() => _PracticePageState();
}

class _PracticePageState extends State<PracticePage> {
  final _input = TextEditingController();
  int _step = 0;
  bool _asks = false, _open = false, _sent = false, _listening = false;
  String _box = '', _hint = '';
  int _price = 850000;

  static const _say = [
    ('چت سارا رو باز کن', 'Open Sara’s chat'),
    ('بنویس سلام سارا جان، سفارشت آماده‌ست', 'Write hi Sara, your order is ready'),
    ('بفرست', 'Send'),
    ('قیمت مانتو کرم رو بکن ۹۰۰ تومن', 'Set the cream coat’s price to 900'),
    ('برگردون', 'Undo'),
  ];

  @override
  void dispose() {
    Companion.I.stopDictating();
    _input.dispose();
    super.dispose();
  }

  void _did() {
    HapticFeedback.mediumImpact();
    setState(() {
      _step++;
      _hint = '';
      _asks = false;
    });
  }

  void _heard(String raw) {
    final fa = context.isFa;
    final s = ProductFinder.norm(raw);
    if (s.isEmpty) return;
    _input.clear();
    bool has(String re) => RegExp(re).hasMatch(s);
    if (_asks) {
      if (has(r'^(?:اره|بله|باشه|اوکی|عوض کن|yes|ok)')) {
        _price = 900000;
        _did();
      } else if (has(r'^(?:نه|no|بیخیال)')) {
        setState(() => _asks = false);
      } else {
        setState(() => _hint = fa ? 'بگو «آره» یا «نه»' : 'Say “yes” or “no”');
      }
      return;
    }
    switch (_step) {
      case 0:
        if (has('سارا|sara')) {
          _open = true;
          return _did();
        }
      case 1:
        final m = RegExp(r'^(?:براش\s+)?(?:بنویس|بگو|write|say)\s*(?:که\s+)?(.{2,})$', caseSensitive: false).firstMatch(raw.trim());
        if (m != null) {
          _box = m[1]!.trim();
          return _did();
        }
      case 2:
        if (has(r'^(?:بفرست|ارسال|send)')) {
          _sent = true;
          return _did();
        }
      case 3:
        final h = JobTalk.one(raw, JobTalkCtx(product: (n) => n.contains('مانتو')));
        if (h?.$1 == 'product_price' || has(r'price.*9')) {
          HapticFeedback.selectionClick();
          return setState(() {
            _asks = true;
            _hint = '';
          });
        }
      case 4:
        if (has(r'^(?:برگردون|برش گردون|پسش بگیر|undo)')) {
          _price = 850000;
          return _did();
        }
    }
    setState(() => _hint = fa ? 'شنیدم «$raw». این بار همون جمله‌ی بالا رو بگو.' : 'I heard “$raw”. Try the line above.');
  }

  Future<void> _mic() async {
    if (_listening) {
      Companion.I.stopDictating();
      return;
    }
    setState(() => _listening = true);
    final t = await Companion.I.listenOnce();
    if (!mounted) return;
    setState(() {
      _listening = false;
      if (t == null) _hint = context.tr('چیزی نشنیدم؛ دوباره بگو یا بنویس', 'Nothing heard — say it again or type');
    });
    if (t != null) _heard(t);
  }

  Widget _row(String name, String last, {bool on = false}) => AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(color: on ? C.accentSoft : C.field, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Container(width: 34, height: 34, alignment: Alignment.center, decoration: BoxDecoration(color: C.accentFill, shape: BoxShape.circle), child: AutoText(name[0], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink)),
              AutoText(last, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.sub)),
            ]),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final over = _step >= _say.length;
    final kb = keyboardOf(context);
    return SettingsPage(title: context.tr('تمرین یک‌دقیقه‌ای', 'One-minute practice'), children: [
      Row(children: [
        for (var i = 0; i < _say.length; i++)
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              height: 5,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(color: i < _step ? C.greenInk : (i == _step ? C.accent : C.line2), borderRadius: BorderRadius.circular(3)),
            ),
          ),
      ]),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: squircle(color: C.card, radius: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoText(over ? context.tr('یاد گرفتی! همه‌ی این‌ها رو تو برنامه‌ی خودت هم می‌تونی بگی.', 'You’ve got it. All of these work in your own shop too.') : context.tr('حالا بگو یا بنویس:', 'Now say or type:'), style: TextStyle(fontSize: 14, height: 1.7, color: C.sub)),
          if (!over) AutoText('«${_asks ? (fa ? 'آره' : 'Yes') : (fa ? _say[_step].$1 : _say[_step].$2)}»', style: TextStyle(fontSize: 19, height: 1.7, fontWeight: FontWeight.w800, color: C.ink)),
          if (_hint.isNotEmpty) AutoText(_hint, style: TextStyle(fontSize: 14, height: 1.7, color: C.amberText)),
        ]),
      ),
      const SizedBox(height: 14),
      // the made-up shop
      Container(
        padding: const EdgeInsets.all(12),
        decoration: squircle(color: C.card, radius: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoText(context.tr('فروشگاه نمونه', 'Sample shop'), style: TextStyle(fontSize: 13, color: C.sub)),
          const SizedBox(height: 8),
          if (!_open || over) ...[
            _row(context.tr('سارا', 'Sara'), _sent ? context.tr('شما: $_box', 'You: $_box') : context.tr('سفارشم آماده شد؟', 'Is my order ready?'), on: _open),
            _row(context.tr('رضا', 'Reza'), context.tr('ممنون', 'Thanks')),
          ] else ...[
            _row(context.tr('سارا', 'Sara'), context.tr('سفارشم آماده شد؟', 'Is my order ready?'), on: true),
            if (_sent)
              Align(
                alignment: Alignment.centerRight,
                child: Container(margin: const EdgeInsets.only(top: 4, bottom: 6), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9), decoration: BoxDecoration(color: C.mineBubble, borderRadius: BorderRadius.circular(18)), child: AutoText('$_box ✓', style: TextStyle(fontSize: 15, height: 1.5, color: C.ink))),
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(border: Border.all(color: C.edge), borderRadius: BorderRadius.circular(20)),
                child: AutoText(_box.isEmpty ? context.tr('پیام…', 'Message…') : _box, style: TextStyle(fontSize: 15, color: _box.isEmpty ? C.sub : C.ink)),
              ),
          ],
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              Expanded(child: AutoText(context.tr('مانتو کرم', 'Cream coat'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink))),
              AutoText(_asks ? '${money(_price, fa, unit: false)} ← ${money(900000, fa)}' : money(_price, fa), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _asks ? C.accent : C.ink)),
            ]),
          ),
          if (_asks) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: BigBtn(label: context.tr('آره، عوض کن', 'Yes, change it'), onTap: () => _heard(fa ? 'آره' : 'yes'))),
              const SizedBox(width: 8),
              Expanded(child: BigBtn(label: context.tr('نه', 'No'), quiet: true, onTap: () => _heard(fa ? 'نه' : 'no'))),
            ]),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      if (over)
        BigBtn(label: context.tr('تموم', 'Done'), onTap: () => Navigator.of(context).pop())
      else
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: C.edge)),
              child: Directionality(
                textDirection: fieldDir(),
                child: TextField(
                  controller: _input,
                  textDirection: fieldDir(),
                  textInputAction: TextInputAction.send,
                  onSubmitted: _heard,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 16, color: C.ink),
                  decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf(_listening ? context.tr('دارم گوش می‌دم…', 'Listening…') : context.tr('بنویس یا میکروفون رو بزن', 'Type, or tap the mic')), hintStyle: TextStyle(fontSize: 16, color: C.sub)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          CircleBtn(
            icon: _input.text.trim().isNotEmpty ? Icons.arrow_upward_rounded : (_listening ? Icons.stop_rounded : Icons.mic_none_rounded),
            label: context.tr('بگو', 'Speak'),
            filled: true,
            size: 48,
            onTap: () => _input.text.trim().isNotEmpty ? _heard(_input.text) : _mic(),
          ),
        ]),
      SizedBox(height: kb > 0 ? kb : 0),
    ]);
  }
}

/// D7 (24-12): what the assistant has learnt from you — names and corrected words — to see and erase.
class LearntWordsPage extends StatefulWidget {
  const LearntWordsPage({super.key});

  @override
  State<LearntWordsPage> createState() => _LearntWordsPageState();
}

class _LearntWordsPageState extends State<LearntWordsPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await AsstMemory.I.load(context.store);
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final m = AsstMemory.I;
    Widget line(String a, String b, VoidCallback del) => Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 4),
          child: Row(children: [
            Expanded(child: AutoText('«$a» = $b', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.6, color: C.ink))),
            Tap(
              onTap: () {
                del();
                HapticFeedback.selectionClick();
                setState(() {});
              },
              label: context.tr('یادش بره', 'Forget'),
              child: SizedBox(width: 44, height: 44, child: Icon(Icons.close_rounded, size: 20, color: C.sub)),
            ),
          ]),
        );
    final names = m.names.entries.where((e) => store.conversation(e.value) != null).toList();
    final fixes = m.fixes.entries.toList();
    return SettingsPage(title: context.tr('چیزهایی که یاد گرفته', 'What it has learnt'), children: [
      if (names.isEmpty && fixes.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 40),
          child: Center(child: AutoText(context.tr('هنوز چیزی یاد نگرفته', 'Nothing learnt yet'), style: TextStyle(fontSize: 15, color: C.sub))),
        ),
      if (names.isNotEmpty)
        SGroup(header: context.tr('اسم‌ها', 'Names'), footer: context.tr('وقتی این رو می‌گی، چت این آدم رو باز می‌کنه.', 'When you say this, it opens that person’s chat.'), children: [
          for (final e in names) line(e.key, store.customer(store.conversation(e.value)!.customerId).show(fa), () => m.forgetName(e.key)),
        ]),
      if (fixes.isNotEmpty)
        SGroup(header: context.tr('درست‌شده‌ها', 'Corrections'), footer: context.tr('چیزی که می‌شنوه = چیزی که منظورته.', 'What it hears = what you mean.'), children: [
          for (final e in fixes) line(e.key, e.value, () => m.forgetFix(e.key)),
        ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
        child: AutoText(context.tr('این‌ها با بقیه‌ی اطلاعات فروشگاهت همگام می‌شه و رو دستگاه‌های دیگه‌ی خودت هم هست.', 'These sync with your shop’s data to your own other devices.'), style: TextStyle(fontSize: 13, height: 1.7, color: C.sub)),
      ),
    ]);
  }
}

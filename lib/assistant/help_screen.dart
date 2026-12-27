import 'package:flutter/material.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';
import 'companion.dart';
import 'jobs.dart';
import 'misses.dart';
import 'test_mode.dart';

/// «چی می‌تونم بگم؟» (13-12): what the assistant understands, with examples, and how
/// it listens (always / only while you hold the pointer) and learns.
class AssistantHelpScreen extends StatefulWidget {
  const AssistantHelpScreen({super.key});

  @override
  State<AssistantHelpScreen> createState() => _AssistantHelpScreenState();
}

class _AssistantHelpScreenState extends State<AssistantHelpScreen> {
  int _kept = 0;
  @override
  void initState() {
    super.initState();
    AsstMisses.I.load().then((_) {
      if (mounted) setState(() {});
    });
    AsstTest.I.load().then((_) async {
      _kept = await AsstTest.I.count();
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    String t(String f, String e) => fa ? f : e;
    // C12 (24-12): made from the job table itself, so what's here is what it really does; what only a
    // hand may do is said too
    String say(AsstJobDef j) => fa ? '${j.say.first}${j.needs == JobNeeds.hand ? ' (فقط بازش می‌کنه)' : ''}' : j.en;
    final me = context.store.settings.personal;
    List<String> of(String area) => [for (final j in AsstJobs.allOf(me)) if (j.area == area && (j.perm == null || context.store.can(j.perm!))) say(j)];
    final groups = <(String, IconData, List<String>)>[
      (t('چت‌ها', 'Chats'), Icons.chat_bubble_rounded, [
        t('چت علی رو باز کن · پیوی سبحان · اولی · بعدی', 'Open Ali’s chat · the first · next'),
        t('اگه مطمئن نباشه می‌پرسه «کدوم؟» — بگو «اولی» یا بزن روش', 'Not sure? It asks “which one?” — say “first” or tap it'),
        t('براش بنویس سلام خوبین · رسمی‌ترش کن · بفرست', 'Write to him: hi · make it formal · send'),
        me ? t('ویس بگیر · عکس بفرست', 'Record a voice · send a photo') : t('ویس بگیر · عکس بفرست · فاکتور بزن · آدرس بگیر', 'Record a voice · send a photo · invoice · ask for the address'),
        if (me) t('به سارا بگو یه کم دیر می‌رسم', 'Tell Sara I’ll be a bit late'),
        ...of('chat').where((x) => !x.contains('باز کن') && !(me && x.contains('سفارش'))),
      ]),
      (t('محصول‌ها', 'Products'), Icons.inventory_2_rounded, of('product')),
      (t('سفارش و پول', 'Orders and money'), Icons.receipt_long_rounded, of('order')),
      (t('فروشنده', 'The seller'), Icons.storefront_rounded, of('seller')),
      (t('استودیو', 'Studio'), Icons.auto_fix_high_rounded, [...of('studio'), if (!me) t('یه کپشن بنویس، ساعت ۹ شب بذارش، دایرکت هوشمندش رو هم روشن کن', 'Several things in one sentence')]),
      (t('پیج اینستاگرام', 'Instagram page'), Icons.photo_camera_rounded, of('page')),
      (t('پرسیدن', 'Asking'), Icons.question_answer_rounded, [
        t('کیا منتظر جوابن؟ · چند تا پیام نخونده دارم؟', 'Who’s waiting? · How many unread?'),
        if (!me) t('فروش این هفته چقدره؟ · از دیشب کی رسید فرستاده؟', 'Sales this week? · Who sent a receipt since last night?'),
        ...of('ask'),
      ]),
      (t('رفتن به جاهای برنامه', 'Going places'), Icons.explore_rounded, [
        t('برو تنظیمات · برو تب اینستا · برو تب منتظر تو', 'Open settings · the Instagram tab · Waiting'),
        t('برگرد · برو پایین · برو آخرش', 'Back · scroll down · to the end'),
        t('بزن روی «هر دکمه‌ای که می‌بینی»', 'Tap “any button you see”'),
        ...of('app').skip(1),
      ]),
      (t('درست کردن و یاد گرفتن', 'Fixing and learning'), Icons.school_rounded, [
        t('حباب «شنیدم» رو بزن و با کیبورد درستش کن — انجام می‌ده و یاد می‌گیره', 'Tap “heard” and fix it with the keyboard — it runs and learns'),
        t('نه، منظورم مریم بود · نه، اون یکی — برمی‌گرده و درستش می‌کنه', 'No, I meant Maryam · no, the other one — it undoes and fixes'),
        t('برگردون · دوباره · بسه', 'Undo · again · stop'),
      ]),
      (t('گوش دادن', 'Listening'), Icons.hearing_rounded, [
        t('بسه · خاموش شو — خاموش می‌شه (اول می‌پرسه)', 'Enough · turn off — it asks first'),
        t('فقط وقتی نگه داشتم گوش بده · همیشه گوش بده', 'Only while I hold · always listen'),
      ]),
    ];
    return Scaffold(
      backgroundColor: C.canvas,
      appBar: AppBar(
        backgroundColor: C.canvas,
        surfaceTintColor: Colors.transparent,
        title: Text(t('چی می‌تونم بگم؟', 'What can I say?'), style: TextStyle(color: C.ink, fontWeight: FontWeight.w700, fontSize: 17)),
        iconTheme: IconThemeData(color: C.ink),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
        for (final (title, icon, items) in groups) if (items.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
            child: Row(children: [
              Icon(icon, size: 19, color: C.accent),
              const SizedBox(width: 8),
              Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
            ]),
          ),
          Container(
            decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.edge)),
            child: Column(children: [
              for (var i = 0; i < items.length; i++) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  child: SizedBox(width: double.infinity, child: AutoText(t('«${items[i]}»', '“${items[i]}”'), style: TextStyle(fontSize: 14, color: C.ink, height: 1.55))),
                ),
                if (i < items.length - 1) Divider(height: 1, thickness: 0.5, color: C.line),
              ],
            ]),
          ),
        ],
        const SizedBox(height: 18),
        _toggle(
          t('فقط وقتی نشانگر رو نگه دارم گوش بده', 'Listen only while I hold the pointer'),
          t('برای جاهای شلوغ: نشانگر رو نگه دار، حرف بزن، ول کن', 'For noisy places: hold the pointer, talk, let go'),
          Companion.ptt,
          (v) async {
            await Companion.I.setPtt(v);
            if (mounted) setState(() {});
          },
        ),
        const SizedBox(height: 10),
        _toggle(
          t('کمک به بهتر شدن دستیار', 'Help improve the assistant'),
          t('جمله‌هایی که نفهمید و چیزی که درستش کردی، با اسم دکمه‌های صفحه (بدون صدا، بدون چت‌ها) برای اینزو فرستاده می‌شه', 'What it didn’t get and your fix, with the screen’s button names (no audio, no chats), are sent to Inzo'),
          AsstMisses.I.on,
          (v) async {
            await AsstMisses.I.set(v);
            if (mounted) setState(() {});
          },
        ),
        const SizedBox(height: 10),
        _toggle(
          t('حالت تست صدا', 'Voice test mode'),
          t('صدایی که مدل شنیده و متنی که نوشته روی همین گوشی نگه داشته می‌شه (۳۰ تای آخر) تا خودت بفرستیش', 'Keeps on this phone the audio the model got and what it wrote (last 30), for you to send'),
          AsstTest.I.on,
          (v) async {
            await AsstTest.I.set(v);
            if (mounted) setState(() {});
          },
        ),
        const SizedBox(height: 10),
        _toggle(
          t('حالت نمایشی (فقط نشون بده)', 'Show-only mode'),
          t('دستیار همه‌جا می‌ره و همه چیز رو باز می‌کنه، ولی چیزی نمی‌فرسته، زنگ نمی‌زنه و تغییری نمی‌ده', 'It goes and opens everything, but sends, calls and changes nothing'),
          AsstTest.I.dry,
          (v) async {
            await AsstTest.I.setDry(v);
            if (mounted) setState(() {});
          },
        ),
        if (_kept > 0) ...[
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: Builder(
                builder: (bc) => Tap(
                  onTap: () => AsstTest.I.share(bc),
                  label: t('فرستادن صداهای تست', 'Send the test audio'),
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(22)),
                    child: Text(t('فرستادن ${_kept} صدای تست', 'Send $_kept test recordings'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Tap(
              onTap: () async {
                await AsstTest.I.clear();
                _kept = 0;
                if (mounted) setState(() {});
              },
              label: t('پاک کردن', 'Clear'),
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: C.edge)),
                child: Text(t('پاک کن', 'Clear'), style: TextStyle(color: C.ink, fontSize: 14)),
              ),
            ),
          ]),
        ],
      ]),
    );
  }

  Widget _toggle(String title, String sub, bool value, ValueChanged<bool> onChanged) => Tap(
        onTap: () => onChanged(!value),
        label: title,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.edge)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
                const SizedBox(height: 3),
                Text(sub, style: TextStyle(fontSize: 12, color: C.sub, height: 1.5)),
              ]),
            ),
            const SizedBox(width: 10),
            OiSwitch(value: value),
          ]),
        ),
      );
}

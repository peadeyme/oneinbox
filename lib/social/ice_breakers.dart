import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../server.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';
import '../team.dart';
import '../screens/team_widgets.dart';
import 'social_api.dart';

/// Instagram ice breakers: up to 4 questions shown in an empty chat with the page
/// (Instagram app only). Tapping one sends the question; Inzo's server answers it.
class IceBreakersScreen extends StatefulWidget {
  const IceBreakersScreen({super.key});

  @override
  State<IceBreakersScreen> createState() => _IceBreakersScreenState();
}

class _IceBreakersScreenState extends State<IceBreakersScreen> {
  final _rows = <(TextEditingController, TextEditingController)>[];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  static const _samples = [
    ('قیمت‌ها چنده؟', 'سلام 🌸 قیمت هر محصول زیر عکسش نوشته شده؛ اسم محصول رو بفرست تا دقیق بگم.'),
    ('چطور سفارش بدم؟', 'اسم محصول، سایز/رنگ و آدرس رو همین‌جا بفرست؛ بعد شماره‌کارت برات می‌فرستم.'),
    ('ارسال چقدر طول می‌کشه؟', 'معمولاً ۲ تا ۴ روز کاری با پست.'),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.$1.dispose();
      r.$2.dispose();
    }
    super.dispose();
  }

  void _add([String q = '', String a = '']) => _rows.add((TextEditingController(text: q), TextEditingController(text: a)));

  Future<void> _load() async {
    try {
      final l = await SocialApi.iceBreakers();
      if (!mounted) return;
      setState(() {
        for (final x in l) {
          _add(x.$1, x.$2);
        }
        _loading = false;
      });
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _error = e.status == 404
              ? tl('این بخش روی سرور هنوز فعال نشده؛ نسخه‌ی جدید سرور باید نصب بشه.', 'Not on the server yet — the server needs updating.')
              : e.message;
          _loading = false;
        });
      }
    }
  }

  Future<void> _save() async {
    final list = [
      for (final r in _rows)
        if (r.$1.text.trim().isNotEmpty && r.$2.text.trim().isNotEmpty) (r.$1.text.trim(), r.$2.text.trim()),
    ];
    final half = _rows.where((r) => (r.$1.text.trim().isEmpty) != (r.$2.text.trim().isEmpty)).isNotEmpty;
    if (half) {
      toast(context, tl('هر سؤال یه جواب می‌خواد (یا هر دو رو خالی کن)', 'Each question needs an answer (or clear both)'));
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _saving = true);
    try {
      await SocialApi.saveIceBreakers(list);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      toast(context, list.isEmpty ? tl('سؤال‌ها برداشته شدن', 'Ice breakers removed') : tl('ذخیره شد؛ تو اینستاگرام چند دقیقه طول می‌کشه تا دیده بشه', 'Saved — it can take a few minutes to show on Instagram'));
      Navigator.of(context).maybePop();
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    }
    if (mounted) setState(() => _saving = false);
  }

  Widget _field(TextEditingController c, String hint, {int max = 80, int lines = 1}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Directionality(textDirection: fieldDir(), child: TextField(
          controller: c,
          textDirection: fieldDir(),
          maxLength: max,
          minLines: lines,
          maxLines: lines + 3,
          style: TextStyle(fontSize: 15, color: C.ink, height: 1.5),
          decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, counterText: '', hintText: hintOf(hint), hintStyle: TextStyle(color: C.sub)),
        )),
      );

  @override
  Widget build(BuildContext context) {
    if (!context.store.can(Perm.automation)) return NoAccess(Perm.automation);
    return SettingsPage(
      title: tl('سؤال‌های شروع گفتگو', 'Ice breakers'),
      children: [
        if (_loading)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator.adaptive()))
        else if (_error != null)
          Padding(padding: const EdgeInsets.all(24), child: AutoText(_error!, style: TextStyle(color: C.sub)))
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
            child: AutoText(
              tl('وقتی کسی برای اولین بار چت با پیجت رو باز کنه، این سؤال‌ها رو می‌بینه. هر کدوم رو بزنه، جوابش خودکار براش می‌ره. فقط تو اپ اینستاگرام دیده می‌شه (نه نسخه‌ی وب).',
                  'When someone opens a chat with your page for the first time, they see these questions. Tap one and the answer goes to them automatically. Shown in the Instagram app only (not the web).'),
              style: TextStyle(fontSize: 13, color: C.sub, height: 1.6),
            ),
          ),
          for (var i = 0; i < _rows.length; i++)
            SGroup(
              header: tl('سؤال ${faDigits('${i + 1}')}', 'Question ${i + 1}'),
              children: [
                _field(_rows[i].$1, tl('سؤال (تا ۸۰ حرف)', 'Question (up to 80 characters)')),
                _field(_rows[i].$2, tl('جواب خودکار', 'Automatic answer'), max: 900, lines: 2),
                STile(
                  icon: Icons.delete_outline_rounded,
                  color: C.red,
                  title: tl('حذف این سؤال', 'Remove this question'),
                  destructive: true,
                  onTap: () => setState(() {
                    final r = _rows.removeAt(i);
                    r.$1.dispose();
                    r.$2.dispose();
                  }),
                ),
              ],
            ),
          if (_rows.length < 4)
            SGroup(children: [
              STile(icon: Icons.add_rounded, color: C.accent, title: tl('یه سؤال اضافه کن', 'Add a question'), onTap: () => setState(() => _add())),
              if (_rows.isEmpty)
                STile(
                  icon: Icons.auto_awesome_outlined,
                  color: const Color(0xFF5856D6),
                  title: tl('با نمونه شروع کن', 'Start from examples'),
                  subtitle: tl('بعد متن‌ها رو با اطلاعات خودت عوض کن', 'Then change the text to your own details'),
                  onTap: () => setState(() {
                    for (final x in _samples) {
                      _add(x.$1, x.$2);
                    }
                  }),
                ),
            ]),
          const SizedBox(height: 20),
          PrimaryButton(label: _saving ? tl('در حال ذخیره…', 'Saving…') : tl('ذخیره', 'Save'), icon: Icons.check_rounded, onTap: _saving ? () {} : _save),
        ],
      ],
    );
  }
}

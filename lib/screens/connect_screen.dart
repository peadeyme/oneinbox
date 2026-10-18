import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';

class ConnectScreen extends StatefulWidget {
  ConnectScreen({super.key});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final Map<String, bool> _on = {
    'pv': true,
    'groups': false,
    'channels': false,
    'f1': true,
    'f2': false,
    'f3': true,
  };

  void _toggle(String id) {
    HapticFeedback.selectionClick();
    setState(() => _on[id] = !(_on[id] ?? false));
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final n = _on.values.where((v) => v).length;
    final types = [
      ('pv', context.tr('پیوی‌ها', 'Private chats'), context.tr('گفتگوهای خصوصی با مشتری‌ها', 'One-to-one chats with customers')),
      ('groups', context.tr('گروه‌ها', 'Groups'), context.tr('پیام‌های گروه‌هایی که عضوشی', 'Messages from groups you are in')),
      ('channels', context.tr('کانال‌ها', 'Channels'), context.tr('کامنت و پیام کانال‌هات', 'Comments on your channels')),
    ];
    final folders = [
      ('f1', context.tr('مشتری‌ها', 'Customers'), context.tr('۱۲۴ گفتگو', '124 chats')),
      ('f2', context.tr('همکارها', 'Team'), context.tr('۱۸ گفتگو', '18 chats')),
      ('f3', context.tr('سفارش‌های عمده', 'Wholesale'), context.tr('۳۱ گفتگو', '31 chats')),
    ];

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(6, 8, 16, 6),
              child: Row(children: [
                Tap(
                  onTap: () => Navigator.of(context).maybePop(),
                  label: context.tr('بازگشت', 'Back'),
                  child: SizedBox(width: 44, height: 44, child: Center(child: BackChevron())),
                ),
                Text(context.tr('اتصال تلگرام', 'Connect Telegram'),
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              ]),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(20, 6, 20, 18),
              child: Row(children: [
                Expanded(child: _bar(full: true)),
                SizedBox(width: 6),
                Expanded(child: _bar(full: true)),
                SizedBox(width: 6),
                Expanded(child: _bar(full: false)),
              ]),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.symmetric(horizontal: 20),
                children: [
                  Appear(
                    delay: Duration(milliseconds: 150),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(context.tr('مرحله‌ی ۳ از ۳', 'Step 3 of 3'),
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.tgBlue)),
                      SizedBox(height: 4),
                      Text(context.tr('کدوم چت‌ها وارد Inzo بشن؟', 'Which chats should Inzo bring in?'),
                          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.35)),
                      SizedBox(height: 4),
                      Text(context.tr('هر وقت خواستی از تنظیمات عوضش کن.', 'You can change this anytime in Settings.'),
                          style: TextStyle(fontSize: 14, color: C.sub2)),
                    ]),
                  ),
                  SizedBox(height: 20),
                  _sectionLabel(context.tr('نوع گفتگو', 'Chat types')),
                  Appear(
                    delay: Duration(milliseconds: 240),
                    child: _group([for (final t in types) _row(t.$1, t.$2, t.$3)]),
                  ),
                  SizedBox(height: 20),
                  _sectionLabel(context.tr('فولدرهای تلگرامت', 'Your Telegram folders')),
                  Appear(
                    delay: Duration(milliseconds: 330),
                    child: _group([for (final f in folders) _row(f.$1, f.$2, f.$3, folder: true)]),
                  ),
                  SizedBox(height: 16),
                  Appear(
                    delay: Duration(milliseconds: 420),
                    child: Container(
                      padding: EdgeInsets.all(14),
                      decoration: BoxDecoration(color: C.blueBg, borderRadius: BorderRadius.circular(14)),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Icon(Icons.lock_outline_rounded, size: 18, color: C.tgBlue),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            context.tr('فقط چت‌هایی که انتخاب کنی خونده می‌شن. بقیه‌ی تلگرامت دست‌نخورده می‌مونه.',
                                'Only the chats you pick are read. The rest of your Telegram stays untouched.'),
                            style: TextStyle(fontSize: 12.5, color: C.tgBlue, height: 1.6),
                          ),
                        ),
                      ]),
                    ),
                  ),
                  SizedBox(height: 16),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 12),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: C.line))),
              child: Tap(
                scale: 0.97,
                onTap: () {
                  HapticFeedback.mediumImpact();
                  Navigator.of(context).maybePop();
                },
                haptic: false,
                child: Container(
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(16)),
                  child: AnimatedSwitcher(
                    duration: Duration(milliseconds: 200),
                    child: Text(
                      fa ? 'اتصال · ${faDigits('$n')} مورد انتخاب شده' : 'Connect · $n selected',
                      key: ValueKey(n),
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bar({required bool full}) => ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: Container(
          height: 4,
          color: C.pulseTrack,
          child: full
              ? Container(color: C.accent)
              : GrowBar(color: C.accent, height: 4, delay: 250, ms: 700),
        ),
      );

  Widget _sectionLabel(String s) => Padding(
        padding: EdgeInsetsDirectional.only(start: 4, bottom: 8),
        child: Text(s, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.sub)),
      );

  Widget _group(List<Widget> rows) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: C.group, borderRadius: BorderRadius.circular(18)),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            rows[i],
            if (i < rows.length - 1) Divider(height: 1, thickness: 1, color: C.chip),
          ],
        ]),
      );

  Widget _row(String id, String label, String sub, {bool folder = false}) => Tap(
        onTap: () => _toggle(id),
        scale: 0.98,
        haptic: false,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(children: [
            if (folder) ...[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: C.blueBg, borderRadius: BorderRadius.circular(11)),
                child: Icon(Icons.folder_outlined, size: 19, color: C.tgBlue),
              ),
              SizedBox(width: 12),
            ],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                Text(sub, style: TextStyle(fontSize: 12, color: C.sub)),
              ]),
            ),
            OiSwitch(value: _on[id] ?? false),
          ]),
        ),
      );
}

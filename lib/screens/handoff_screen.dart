import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../handoff.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';

/// What happens when a customer waits for a person: how long, who's told, who takes it,
/// and what the customer hears meanwhile.
class HandoffPage extends StatelessWidget {
  const HandoffPage({super.key});

  static const waits = [0, 2, 5, 10, 15, 30];

  static String notifyLabel(String v, bool fa) => switch (v) {
        'team' => fa ? 'همه‌ی تیم' : 'The whole team',
        'off' => fa ? 'هیچ‌کس' : 'Nobody',
        _ => fa ? 'فقط صاحب فروشگاه' : 'Only the owner',
      };

  static String assignLabel(String v, bool fa) => switch (v) {
        'round' => fa ? 'به نوبت' : 'In turn',
        'least' => fa ? 'به کم‌کارترین' : 'Fewest open chats',
        _ => fa ? 'خاموش' : 'Off',
      };

  Future<String?> _pick(BuildContext context, String title, List<(String, String)> options) => showCupertinoModalPopup<String>(
        context: context,
        builder: (ctx) => CupertinoActionSheet(
          title: AutoText(title),
          actions: [
            for (final o in options) CupertinoActionSheetAction(onPressed: () => Navigator.of(ctx).pop(o.$1), child: AutoText(o.$2)),
          ],
          cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(ctx).pop(), child: AutoText(context.tr('انصراف', 'Cancel'))),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final s = store.settings;
    final team = store.hasTeam;
    return SettingsPage(title: context.tr('سپردن چت به اپراتور', 'Handing chats to people'), children: [
      SGroup(
        footer: context.tr(
            'وقتی دستیار جواب نمی‌ده یا خاموشه، مشتری منتظر یه آدم می‌مونه. بعد از این زمان، کارهای پایین انجام می‌شه. «همون لحظه» یعنی بی‌معطلی.',
            'When the assistant doesn’t answer (or is off), the customer waits for a person. After this long, the steps below happen. “Right away” means no wait.'),
        children: [
          STile(
            icon: Icons.timer_rounded,
            color: const Color(0xFFFF9F0A),
            title: context.tr('زمان انتظار', 'Wait time'),
            value: Handoff.waitLabel(s.handoffWait, fa),
            onTap: () async {
              final v = await _pick(context, context.tr('چقدر صبر کنه؟', 'How long to wait?'), [for (final w in waits) ('$w', Handoff.waitLabel(w, fa))]);
              if (v != null) store.updateSettings((x) => x.handoffWait = int.parse(v));
            },
          ),
          STile(
            icon: Icons.notifications_active_rounded,
            color: const Color(0xFFFF3B30),
            title: context.tr('اعلان «مشتری منتظره»', '“Customer waiting” alert'),
            value: s.handoffWait == 0 ? context.tr('با زمان انتظار', 'Needs a wait time') : notifyLabel(s.waitNotify, fa),
            onTap: () async {
              final v = await _pick(context, context.tr('به کی خبر بده؟', 'Who hears about it?'), [
                for (final o in ['owner', 'team', 'off']) (o, notifyLabel(o, fa)),
              ]);
              if (v != null) store.updateSettings((x) => x.waitNotify = v);
            },
          ),
        ],
      ),
      SGroup(
        footer: team
            ? context.tr('«به نوبت»: چت‌ها به‌ترتیب بین اپراتورها پخش می‌شن. «به کم‌کارترین»: به کسی که الان کمترین چت منتظر رو داره. فقط اعضایی که اجازه‌ی جواب دادن دارن.',
                '“In turn”: chats are spread evenly across operators. “Fewest open chats”: to whoever has the fewest waiting now. Only members allowed to reply.')
            : context.tr('برای سپردن خودکار، اول از «تیم فروش» اپراتور اضافه کن.', 'Add operators in Sales team first to hand chats out automatically.'),
        children: [
          STile(
            icon: Icons.assignment_ind_rounded,
            color: const Color(0xFF5E5CE6),
            title: context.tr('سپردن خودکار', 'Hand out automatically'),
            value: assignLabel(s.autoAssign, fa),
            onTap: !team
                ? null
                : () async {
                    final v = await _pick(context, context.tr('چت منتظر به کی برسه؟', 'Who gets a waiting chat?'), [
                      for (final o in ['off', 'round', 'least']) (o, assignLabel(o, fa)),
                    ]);
                    if (v != null) store.updateSettings((x) => x.autoAssign = v);
                  },
          ),
        ],
      ),
      SGroup(
        footer: context.tr('بعد از زمان انتظار، یه بار برای هر مشتری فرستاده می‌شه. روی تلگرام فقط تو پیوی، با همون محدودیت‌های پاسخ خودکار.',
            'Sent once per wait, after the wait time. On Telegram only in private chats, with the same limits as auto-replies.'),
        children: [
          SSwitch(
            icon: Icons.mark_chat_read_rounded,
            color: const Color(0xFF30C15A),
            title: context.tr('جواب موقت به مشتری', 'Holding reply to the customer'),
            value: s.interimOn,
            onChanged: (v) => store.updateSettings((x) => x.interimOn = v),
          ),
          if (s.interimOn)
            SField(
              label: context.tr('متن جواب موقت', 'Holding reply text'),
              initial: s.interimMsg,
              lines: 2,
              onChanged: (v) => store.updateSettings((x) => x.interimMsg = v),
            ),
        ],
      ),
    ]);
  }
}

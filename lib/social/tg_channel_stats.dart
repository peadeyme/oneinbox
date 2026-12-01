import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../channels/telegram.dart';
import '../data.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';

/// Telegram channel stats from the posts themselves (views, shares, reactions) — Telegram's
/// own statistics page needs a big channel; this works for any channel you run.
/// Nothing leaves the phone: the numbers come straight from Telegram.
class TgChannelsPage extends StatefulWidget {
  const TgChannelsPage({super.key});

  @override
  State<TgChannelsPage> createState() => _TgChannelsPageState();
}

class _TgChannelsPageState extends State<TgChannelsPage> {
  List<(int, String)>? _list;

  TelegramAdapter? get _tg {
    final a = context.store.hub.adapterFor(Channel.tg);
    return a is TelegramAdapter && a.isLive ? a : null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final tg = _tg;
      final l = tg == null ? <(int, String)>[] : await tg.adminChannels();
      if (mounted) setState(() => _list = l);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = _list;
    return SettingsPage(title: context.tr('آمار کانال تلگرام', 'Telegram channel stats'), children: [
      if (l == null)
        const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
      else if (l.isEmpty)
        EmptyState(
          icon: Icons.campaign_outlined,
          title: context.tr('کانالی پیدا نشد', 'No channels'),
          body: context.tr('فقط کانال‌هایی که خودت ساختی یا ادمین ارسال پستشون هستی اینجا میان. تلگرام باید وصل باشه.',
              'Only channels you created or can post in show here. Telegram needs to be connected.'),
        )
      else
        SGroup(
          footer: context.tr('عددها از خود پست‌ها خونده می‌شن و از گوشی بیرون نمی‌رن. آمار کانال‌های بله رو ربات‌ها نمی‌تونن ببینن.',
              'Numbers are read from the posts themselves and stay on this phone. Bots can’t see Bale channel stats.'),
          children: [
            for (final c in l)
              STile(
                icon: Icons.campaign_rounded,
                color: const Color(0xFF2AABEE),
                title: c.$2,
                onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => TgChannelStatsPage(chatId: c.$1, title: c.$2))),
              ),
          ],
        ),
    ]);
  }
}

class TgChannelStatsPage extends StatefulWidget {
  const TgChannelStatsPage({super.key, required this.chatId, required this.title});
  final int chatId;
  final String title;

  @override
  State<TgChannelStatsPage> createState() => _TgChannelStatsPageState();
}

class _TgChannelStatsPageState extends State<TgChannelStatsPage> {
  int _days = 30;
  List<PostStat>? _posts;
  int? _members;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _posts = null;
      _err = null;
    });
    final a = context.store.hub.adapterFor(Channel.tg);
    if (a is! TelegramAdapter || !a.isLive) {
      setState(() => _err = context.tr('تلگرام وصل نیست', 'Telegram isn’t connected'));
      return;
    }
    try {
      final r = await Future.wait([a.channelStats(widget.chatId, days: _days), a.channelMembers(widget.chatId)]);
      if (!mounted) return;
      setState(() {
        _posts = r[0] as List<PostStat>;
        _members = r[1] as int?;
      });
    } catch (_) {
      if (mounted) setState(() => _err = context.tr('آمار خونده نشد؛ دوباره امتحان کن', 'Couldn’t read the stats — try again'));
    }
  }

  static const _daysFa = ['دوشنبه', 'سه‌شنبه', 'چهارشنبه', 'پنج‌شنبه', 'جمعه', 'شنبه', 'یکشنبه'];
  static const _daysEn = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  /// The slot whose posts got the most views on average (needs a few posts in it).
  static int? _best(Map<int, List<int>> m) {
    int? best;
    var bestAvg = -1.0;
    for (final e in m.entries) {
      if (e.value.length < 2) continue;
      final avg = e.value.reduce((a, b) => a + b) / e.value.length;
      if (avg > bestAvg) {
        bestAvg = avg;
        best = e.key;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final p = _posts;
    return SettingsPage(title: widget.title, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
        child: SizedBox(
          width: double.infinity,
          child: CupertinoSlidingSegmentedControl<int>(
            groupValue: _days,
            backgroundColor: C.chip,
            thumbColor: C.card,
            onValueChanged: (v) {
              if (v == null || v == _days) return;
              _days = v;
              _load();
            },
            children: {
              7: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: AutoText(context.tr('۷ روز', '7 days'), style: TextStyle(fontSize: 13.5, color: C.ink))),
              30: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: AutoText(context.tr('۳۰ روز', '30 days'), style: TextStyle(fontSize: 13.5, color: C.ink))),
              90: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: AutoText(context.tr('۹۰ روز', '90 days'), style: TextStyle(fontSize: 13.5, color: C.ink))),
            },
          ),
        ),
      ),
      if (_err != null)
        EmptyState(icon: Icons.cloud_off_rounded, title: _err!, body: '')
      else if (p == null)
        const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
      else if (p.isEmpty)
        EmptyState(
          icon: Icons.campaign_outlined,
          title: context.tr('پستی توی این مدت نیست', 'No posts in this period'),
          body: context.tr('بازه رو بزرگ‌تر کن یا یه پست بذار.', 'Pick a longer period or post something.'),
        )
      else
        ..._body(context, p, fa),
    ]);
  }

  List<Widget> _body(BuildContext context, List<PostStat> p, bool fa) {
    final views = p.fold<int>(0, (a, x) => a + x.views);
    final avg = views ~/ p.length;
    final shares = p.fold<int>(0, (a, x) => a + x.forwards);
    final reacts = p.fold<int>(0, (a, x) => a + x.reactions);
    // reach: average views against members (how much of the channel sees a post)
    final reach = (_members != null && _members! > 0) ? (avg * 100 / _members!).round() : null;
    final byHour = <int, List<int>>{};
    final byDay = <int, List<int>>{};
    // posts still collecting views (last 24 h) would pull the averages down
    for (final x in p.where((x) => DateTime.now().difference(x.at).inHours >= 24)) {
      (byHour[x.at.hour] ??= []).add(x.views);
      (byDay[x.at.weekday - 1] ??= []).add(x.views);
    }
    final bh = _best(byHour), bd = _best(byDay);
    final top = [...p]..sort((a, b) => b.views.compareTo(a.views));
    final perDay = p.length / _days;
    String hh(int h) => fa ? faDigits('${h.toString().padLeft(2, '0')}:۰۰') : '${h.toString().padLeft(2, '0')}:00';

    Widget stat(String v, String label) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
            decoration: squircle(color: C.card, radius: 14),
            child: Column(children: [
              AutoText(v, maxLines: 1, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: C.ink)),
              const SizedBox(height: 2),
              AutoText(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: C.sub)),
            ]),
          ),
        );

    // views per hour of day (bars), from posts at least a day old
    final hourAvg = List<double>.generate(24, (h) {
      final l = byHour[h];
      return l == null || l.isEmpty ? 0 : l.reduce((a, b) => a + b) / l.length;
    });
    final maxH = hourAvg.fold<double>(0, (a, b) => b > a ? b : a);

    return [
      Row(children: [
        stat(_members == null ? '—' : compact(_members!, fa), context.tr('عضو', 'Members')),
        const SizedBox(width: 6),
        stat(num2(p.length, fa), context.tr('پست', 'Posts')),
        const SizedBox(width: 6),
        stat(compact(avg, fa), context.tr('بازدید هر پست', 'Views a post')),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        stat(reach == null ? '—' : (fa ? '${num2(reach, true)}٪' : '$reach%'), context.tr('دیده‌شدن', 'Reach')),
        const SizedBox(width: 6),
        stat(compact(shares, fa), context.tr('فوروارد', 'Shares')),
        const SizedBox(width: 6),
        stat(compact(reacts, fa), context.tr('ری‌اکشن', 'Reactions')),
      ]),
      const SizedBox(height: 14),
      SGroup(header: context.tr('بهترین زمان پست', 'Best time to post'), footer: context.tr('از پست‌هایی که حداقل یه روز ازشون گذشته؛ هر ساعت یا روز حداقل دو پست لازم داره.', 'From posts at least a day old; each hour or day needs two posts or more.'), children: [
        STile(
          icon: Icons.schedule_rounded,
          color: const Color(0xFFFF9500),
          title: context.tr('ساعت', 'Hour'),
          value: bh == null ? context.tr('هنوز معلوم نیست', 'Not clear yet') : hh(bh),
        ),
        STile(
          icon: Icons.calendar_today_rounded,
          color: const Color(0xFF34C759),
          title: context.tr('روز هفته', 'Day of the week'),
          value: bd == null ? context.tr('هنوز معلوم نیست', 'Not clear yet') : (fa ? _daysFa[bd] : _daysEn[bd]),
        ),
        STile(
          icon: Icons.speed_rounded,
          color: const Color(0xFF5E5CE6),
          title: context.tr('پست در روز', 'Posts a day'),
          value: fa ? faDigits(perDay.toStringAsFixed(1)).replaceAll('.', '٫') : perDay.toStringAsFixed(1),
        ),
      ]),
      if (maxH > 0)
        Container(
          margin: const EdgeInsets.only(bottom: 18),
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
          decoration: squircle(color: C.card, radius: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AutoText(context.tr('میانگین بازدید بر اساس ساعت انتشار', 'Average views by posting hour'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.ink)),
            const SizedBox(height: 12),
            Directionality(
              textDirection: TextDirection.ltr,
              child: SizedBox(
                height: 80,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (var h = 0; h < 24; h++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        child: FractionallySizedBox(
                          heightFactor: hourAvg[h] == 0 ? 0.02 : (hourAvg[h] / maxH).clamp(0.04, 1.0),
                          child: Container(decoration: BoxDecoration(color: h == bh ? C.accent : C.accent.withAlpha(70), borderRadius: BorderRadius.circular(3))),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: 4),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (final h in const [0, 6, 12, 18, 23]) Text(fa ? faDigits('$h') : '$h', style: TextStyle(fontSize: 10.5, color: C.sub)),
              ]),
            ),
          ]),
        ),
      SGroup(header: context.tr('پربازدیدترین پست‌ها', 'Top posts'), children: [
        for (final x in top.take(5))
          ListTile(
            leading: Icon(switch (x.kind) {
              'photo' => Icons.image_rounded,
              'video' => Icons.play_circle_rounded,
              'audio' => Icons.music_note_rounded,
              'file' => Icons.insert_drive_file_rounded,
              _ => Icons.notes_rounded,
            }, color: C.accent),
            title: AutoText(x.text.isEmpty ? context.tr('(بدون متن)', '(no text)') : x.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: C.ink)),
            subtitle: AutoText(
                '${jalaliOr(x.at, fa)} – ${context.tr('${compact(x.views, true)} بازدید', '${compact(x.views, false)} views')}${x.forwards > 0 ? ' – ${context.tr('${compact(x.forwards, true)} فوروارد', '${compact(x.forwards, false)} shares')}' : ''}',
                style: TextStyle(fontSize: 12.5, color: C.sub)),
          ),
      ]),
      const SizedBox(height: 20),
    ];
  }
}

/// 12,400 → «۱۲٫۴ه» / «12.4K».
String compact(int v, bool fa) {
  String n(double x) => x >= 10 ? x.round().toString() : x.toStringAsFixed(1).replaceAll('.0', '');
  final s = v >= 1000000 ? '${n(v / 1000000)}${fa ? 'م' : 'M'}' : (v >= 1000 ? '${n(v / 1000)}${fa ? 'ه' : 'K'}' : '$v');
  return fa ? faDigits(s).replaceAll('.', '٫') : s;
}

String jalaliOr(DateTime d, bool fa) => fa ? jalaliLabel(d) : englishDayLabel(d);

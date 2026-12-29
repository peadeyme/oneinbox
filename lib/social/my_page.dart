import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/privacy.dart';
import '../app_state.dart';
import '../data.dart';
import '../server.dart';
import '../theme.dart';
import '../widgets.dart';
import '../screens/setup_screen.dart' show BizAboutScreen;
import '../screens/settings_screen.dart' show openChannelConnect;
import '../screens/home_shell.dart' show GlassTabBar;
import '../team.dart';
import 'ig_tab.dart' show CommentsView, PostCommentsScreen;
import 'ice_breakers.dart';
import 'insights.dart';
import 'next_bound_card.dart';
import 'page_manager.dart';
import 'post_composer.dart';
import 'post_sales.dart';
import 'social_api.dart';
import 'social_widgets.dart';
import 'week_plan.dart';

/// «پیج من»: the Instagram page in one place — the week's numbers, this week's
/// AI plan from the page's real posts, comments waiting for an answer and the
/// automations that are on.
class MyPageScreen extends StatefulWidget {
  const MyPageScreen({super.key, this.embedded = false, this.bottom});

  /// The pictures of the screens (tests) have no page connected.
  @visibleForTesting
  static bool shown = false;

  /// Inside the Studio tab (no back header; room for the tab bar).
  final bool embedded;

  /// Room under it (in the Instagram tab).
  final double? bottom;

  @override
  State<MyPageScreen> createState() => _MyPageScreenState();
}

class _MyPageScreenState extends State<MyPageScreen> {
  static Map<String, dynamic>? _insCache;
  SocialMediaList? _media;
  PageReport? _report;
  List<Automation>? _autos;
  int? _waitingComments;
  WeekPlan? _plan;
  PostSales? _sales;
  bool _tips = false;
  String? _error;
  bool _planning = false;
  final _anotherBusy = <int>{};

  bool get _live => MyPageScreen.shown || context.store.socialFor(Channel.ig)?.isLive == true && Server.on('instagram');

  @override
  void initState() {
    super.initState();
    // C34: what we had last time shows at once; the fresh copy replaces it when it comes
    _media = SocialApi.lastMedia;
    _autos = SocialApi.lastAutos;
    _sales = PostSales.last;
    if (_media != null) _report = PageReport.build(_media!, _insCache);
    WeekPlan.load().then((p) {
      if (mounted) setState(() => _plan = p);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _live) _load();
    });
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final media = await SocialApi.media();
      final ins = await SocialApi.insights().then<Map<String, dynamic>?>((v) => v, onError: (_) => null);
      if (ins != null) _insCache = ins;
      if (!mounted) return;
      setState(() {
        _media = media;
        _report = PageReport.build(media, ins);
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    // the rest: nice to have, the page still works without them. One after the
    // other (not all at once) so Instagram doesn't ask us to slow down.
    try {
      final a = await SocialApi.automations();
      if (mounted) setState(() => _autos = a);
    } catch (_) {}
    List<SocialComment>? comments;
    try {
      final l = comments = await SocialApi.recentComments();
      if (mounted) setState(() => _waitingComments = l.where((c) => !c.isReply && c.replies.isEmpty && !c.hidden).length);
    } catch (_) {}
    if (mounted && context.store.can(Perm.reports)) {
      final x = await PostSales.load(context.store, _autos ?? const [], comments: comments);
      if (mounted) setState(() => _sales = x);
    }
    // a week old: a fresh plan on its own (only after the one-time AI OK)
    final p = _plan;
    if (mounted && (p == null || p.stale) && _report != null && await AiPrivacy.agreed() && mounted && context.store.settings.bizAbout.trim().isNotEmpty) {
      unawaited(_makePlan(auto: true));
    }
  }

  Future<bool> _aiReady() async {
    final store = context.store;
    if (store.settings.aiOff) {
      toast(context, tl('هوش مصنوعی رو از «حریم خصوصی» خاموش کردی', 'AI is off (Privacy)'));
      return false;
    }
    if (!await AiPrivacy.ensure(fa: store.isFa) || !mounted) return false;
    if (!store.spendAi(feature: 'plan')) {
      toast(context, tl('توکن هوش مصنوعی‌ات تموم شده', 'You’re out of AI tokens'));
      return false;
    }
    return true;
  }

  Future<void> _makePlan({bool auto = false}) async {
    final media = _media, r = _report;
    if (media == null || r == null || _planning) return;
    final store = context.store;
    // the plan is only as good as what it knows about the business
    if (!auto && store.settings.bizAbout.trim().isEmpty) {
      final go = await showCupertinoDialog<bool>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: AutoText(tl('اول کسب‌وکارت رو معرفی کن', 'Describe your business first')),
          content: AutoText(tl('چند خط بنویس چی می‌فروشی، مخاطبت کیه و چه لحنی داری؛ برنامه خیلی دقیق‌تر می‌شه.',
              'A few lines on what you sell, who buys and your tone make the plan much more accurate.')),
          actions: [
            CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: AutoText(tl('بعداً', 'Later'))),
            CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, true), child: AutoText(tl('بنویسم', 'Write it'))),
          ],
        ),
      );
      if (!mounted) return;
      if (go == true) {
        await Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const BizAboutScreen()));
        if (!mounted || store.settings.bizAbout.trim().isEmpty) return;
      }
    }
    if (!await _aiReady() || !mounted) return;
    setState(() => _planning = true);
    try {
      final p = await WeekPlanner.make(store, media, r);
      await p.save();
      if (mounted) {
        setState(() => _plan = p);
        if (auto) toast(context, tl('برنامه‌ی این هفته آماده‌ست', 'This week’s plan is ready'));
      }
    } on ApiError catch (e) {
      if (mounted && !auto) toast(context, e.message);
    } catch (_) {
      if (mounted && !auto) toast(context, tl('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
    }
    if (mounted) setState(() => _planning = false);
  }

  Future<void> _another(int i) async {
    final media = _media, r = _report, p = _plan;
    if (media == null || r == null || p == null || _anotherBusy.contains(i)) return;
    if (!await _aiReady() || !mounted) return;
    setState(() => _anotherBusy.add(i));
    try {
      final d = await WeekPlanner.another(context.store, media, r, p, p.days[i]);
      p.days[i] = d;
      await p.save();
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, tl('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
    }
    if (mounted) setState(() => _anotherBusy.remove(i));
  }

  void _make(WeekDay d, {bool schedule = false}) {
    Clipboard.setData(ClipboardData(text: d.fullCaption));
    Navigator.of(context).push(CupertinoPageRoute<void>(
      builder: (_) => PostComposerScreen(kind: d.composerKind, caption: d.fullCaption, when: schedule ? d.at : null),
    ));
  }

  // ───────────── parts ─────────────

  String _n(int? v) {
    if (v == null) return '—';
    if (v >= 1000000) return '${faDigits((v / 1000000).toStringAsFixed(1)).replaceAll('.', '٫')}M';
    if (v >= 10000) return '${faDigits((v / 1000).toStringAsFixed(1)).replaceAll('.', '٫')}K';
    return faDigits('$v');
  }

  /// «+۱۲٪» against the 30 days before (nothing when either isn't known).
  static int? change(int? now, int? before) => now == null || before == null || before == 0 ? null : ((now - before) * 100 / before).round();

  Widget _stat(String label, int? v, {int? delta, int? pct}) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: squircle(color: C.card, radius: 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AutoText(label, maxLines: 1, style: TextStyle(fontSize: 12, color: C.sub)),
            const SizedBox(height: 4),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Flexible(child: Text(_n(v), maxLines: 1, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: C.ink))),
              if (delta != null && delta != 0) ...[
                const SizedBox(width: 5),
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text('${delta > 0 ? '+' : '−'}${faDigits('${delta.abs()}')}',
                      textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: delta > 0 ? C.greenInk : C.red)),
                ),
              ],
              if (pct != null && pct != 0) ...[
                const SizedBox(width: 5),
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text('${pct > 0 ? '+' : '−'}${faDigits('${pct.abs()}')}٪',
                      textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pct > 0 ? C.greenInk : C.red)),
                ),
              ],
            ]),
          ]),
        ),
      );

  Widget _head(String t, {Widget? trailing}) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(6, 20, 6, 8),
        child: Row(children: [
          Expanded(child: AutoText(t, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: C.ink))),
          if (trailing != null) trailing,
        ]),
      );

  Widget _row(IconData icon, Color color, String title, String sub, VoidCallback onTap, {String? badge}) => Tap(
        scale: 0.99,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            Container(width: 32, height: 32, decoration: squircle(color: color, radius: 10), child: Icon(icon, size: 18, color: Colors.white)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
                AutoText(sub, style: TextStyle(fontSize: 13, color: C.sub)),
              ]),
            ),
            if (badge != null) Pill(text: badge, bg: C.accentSoft, ink: C.accent, size: 12),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, color: C.sub3),
          ]),
        ),
      );

  void _openComments() => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const _CommentsPage()));

  Future<void> _openRules() async {
    await Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const PageManagerScreen()));
    SocialApi.automations().then((a) {
      if (mounted) setState(() => _autos = a);
    }, onError: (_) {});
  }

  /// This week's three things, with where each stands.
  Widget _tasks(PageReport r) {
    final l = WeekTask.of(r, _media!.posts, waiting: _waitingComments, covered: _autos == null ? null : {for (final a in _autos!) if (a.active && a.postId.isNotEmpty) a.postId});
    return Container(
      decoration: squircle(color: C.card, radius: 20),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        for (final (i, t) in l.indexed) ...[
          if (i > 0) Divider(height: 0.5, thickness: 0.5, indent: 14, color: C.line2),
          Tap(
            scale: 0.99,
            onTap: switch (t.id) {
              'comments' => _openComments,
              'rules' => _openRules,
              'reels' => () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const PostComposerScreen(kind: 1))),
              _ => () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const PostComposerScreen())),
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Icon(t.over ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: t.over ? C.greenInk : C.sub3, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    AutoText(t.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink, height: 1.5)),
                    AutoText(t.why, style: TextStyle(fontSize: 13, color: C.sub, height: 1.5)),
                  ]),
                ),
                if (t.id != 'time' && t.id != 'comments') ...[
                  const SizedBox(width: 8),
                  AutoText(tl('${faDigits('${t.done}')} از ${faDigits('${t.target}')}', '${t.done} of ${t.target}'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: t.over ? C.greenInk : C.accent)),
                ],
              ]),
            ),
          ),
        ],
      ]),
    );
  }

  /// The best posts, and those that sold; what's counted is said under it.
  Widget _posts(AppState store, PageReport r) {
    final x = _sales;
    final sold = [for (final p in _media!.posts) if (x?.byPost[p.id] != null && !r.top.contains(p)) p]..sort((a, b) => x!.byPost[b.id]!.$2.compareTo(x.byPost[a.id]!.$2));
    final l = [...r.top, ...sold.take(3)];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        decoration: squircle(color: C.card, radius: 20),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final (i, p) in l.indexed) ...[
            if (i > 0) Divider(height: 0.5, thickness: 0.5, indent: 14, color: C.line2),
            Tap(
              scale: 0.99,
              onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => PostCommentsScreen(postId: p.id, thumb: p.thumb, kind: p.kind, permalink: p.permalink, caption: p.caption))),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  NetThumb(url: p.thumb, size: 48, radius: 12),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      AutoText(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink)),
                      const SizedBox(height: 3),
                      AutoText(
                        [
                          tl('${_n(p.likes)} لایک', '${p.likes} likes'),
                          tl('${_n(p.comments)} کامنت', '${p.comments} comments'),
                          if (p.saves > 0) tl('${_n(p.saves)} ذخیره', '${p.saves} saves'),
                          if (p.shares > 0) tl('${_n(p.shares)} فرستادن', '${p.shares} shares'),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: C.sub),
                      ),
                      if (x?.byPost[p.id] case final s?)
                        AutoText(tl('${faDigits('${s.$1}')} خرید · ${money(s.$2, true)}', '${s.$1} bought · ${money(s.$2, false)}'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.greenInk)),
                    ]),
                  ),
                  SourceBadge(kind: p.kind),
                ]),
              ),
            ),
          ],
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
        child: AutoText(
          [
            if (r.bestHour != null) tl('بهترین زمان: ${r.bestDay == null ? '' : '${PageReport.dayFa(r.bestDay!)} '}حدود ساعت ${faDigits('${r.bestHour}')}.', 'Best time: around ${r.bestHour}:00.'),
            if (store.can(Perm.reports))
              tl('خرید یعنی کسی که زیر پست کامنت گذاشته یا دایرکت هوشمندش رو گرفته و تا یه هفته بعد خریده${x?.partial == true ? ' (دست‌کم؛ لیست کامل نیومد)' : ''}. کسی که فقط دیده و خریده، معلوم نمی‌شه.', 'A buyer is someone who commented or got its DM and bought within a week${x?.partial == true ? ' (at least; the list was cut)' : ''}. Who only saw it and bought can’t be known.'),
          ].join(' '),
          style: TextStyle(fontSize: 12, color: C.sub, height: 1.6),
        ),
      ),
    ]);
  }

  Color _typeColor(String t) => switch (t) {
        'استوری' => const Color(0xFFE1306C),
        'ریلز' => const Color(0xFF8E44EC),
        'اسلایدی' => const Color(0xFF0A84FF),
        _ => const Color(0xFF2271C3),
      };

  Widget _day(int i, WeekDay d) {
    final fa = context.isFa;
    final busy = _anotherBusy.contains(i);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: squircle(color: C.card, radius: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          AutoText('${PageReport.dayFa(d.day.weekday)} ${fa ? jalaliLabel(d.day) : englishDayLabel(d.day)}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: _typeColor(d.type).withAlpha(C.dark ? 60 : 26), borderRadius: BorderRadius.circular(10)),
            child: AutoText(d.type, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: C.ink)),
          ),
          const Spacer(),
          AutoText(faDigits('ساعت ${d.hour}'), style: TextStyle(fontSize: 13, color: C.sub)),
        ]),
        const SizedBox(height: 6),
        AutoText(d.idea, textDirection: dirOf(d.idea), style: TextStyle(fontSize: 15, color: C.ink, height: 1.55, fontWeight: FontWeight.w600)),
        if (d.caption.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: squircle(color: C.field, radius: 12),
            child: AutoText(d.fullCaption, textDirection: dirOf(d.fullCaption), style: TextStyle(fontSize: 13, color: C.text2, height: 1.6)),
          ),
        ],
        if (d.why.isNotEmpty) ...[
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.insights_rounded, size: 15, color: C.accent),
            const SizedBox(width: 6),
            Expanded(child: AutoText(d.why, style: TextStyle(fontSize: 13, color: C.sub, height: 1.5))),
          ]),
        ],
        const SizedBox(height: 4),
        Wrap(spacing: 4, children: [
          TextButton(onPressed: () => _make(d), child: AutoText(tl('همین رو بساز', 'Make this'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w700))),
          if (d.type != 'استوری')
            TextButton(onPressed: () => _make(d, schedule: true), child: AutoText(tl('زمان‌بندی کن', 'Schedule'), style: TextStyle(color: C.text2))),
          TextButton(
            onPressed: busy ? null : () => _another(i),
            child: busy ? const CupertinoActivityIndicator() : AutoText(tl('ایده‌ی دیگه', 'Another idea'), style: TextStyle(color: C.text2)),
          ),
        ]),
      ]),
    );
  }

  Widget _notes(String title, List<PostNote> l, Color c) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(14),
        decoration: squircle(color: C.card, radius: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AutoText(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: c)),
          for (final n in l) ...[
            const SizedBox(height: 8),
            AutoText('«${n.post}»', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink)),
            AutoText(n.why, style: TextStyle(fontSize: 13, color: C.text2, height: 1.5)),
          ],
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final bottom = widget.bottom ?? (widget.embedded ? GlassTabBar.reserved + 20 : MediaQuery.paddingOf(context).bottom + 24);
    final Widget body;
    if (!_live) {
      body = ListView(padding: EdgeInsets.fromLTRB(16, 24, 16, bottom), children: [
        SocialMessage(
          icon: Icons.storefront_outlined,
          title: tl('اینستاگرامت رو وصل کن', 'Connect your Instagram'),
          body: tl('آمار پیج، برنامه‌ی هفتگی و دایرکت خودکار اینجا میاد.', 'Page stats, the weekly plan and automatic DMs show up here.'),
          action: tl('وصل کن', 'Connect'),
          onAction: () => openChannelConnect(context, Channel.ig),
        ),
      ]);
    } else if (_media == null) {
      body = ListView(padding: EdgeInsets.only(bottom: bottom), children: [
        if (_error != null)
          SocialMessage(icon: Icons.insights_rounded, title: tl('اطلاعات پیج نیومد', 'Page info didn’t load'), body: _error, action: tl('دوباره', 'Retry'), onAction: _load)
        else
          const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator.adaptive())),
      ]);
    } else {
      final r = _report!;
      final plan = _plan;
      final autos = _autos ?? const <Automation>[];
      final on = autos.where((a) => a.active).toList();
      final sent = on.fold<int>(0, (s, a) => s + (a.stats['sent'] ?? 0));
      body = RefreshIndicator.adaptive(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 4, 16, bottom),
          children: [
            const NextBoundCard(margin: EdgeInsets.only(bottom: 12)),
            if (_media!.username.isNotEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 6, bottom: 8),
                child: Text('@${_media!.username}', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 14, color: C.sub)),
              ),
            Row(children: [
              _stat(tl('فالوور', 'Followers'), r.followers, delta: r.followerDelta),
              const SizedBox(width: 8),
              _stat(tl('بازدید', 'Views'), r.views, pct: change(r.views, r.viewsBefore)),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              _stat(tl('آدم‌هایی که دیدن', 'People reached'), r.reach, pct: change(r.reach, r.reachBefore)),
              const SizedBox(width: 8),
              _stat(tl('بازدید پروفایل', 'Profile views'), r.profileViews, pct: change(r.profileViews, r.profileBefore)),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
              child: AutoText(
                (r.followers ?? 100) < 100
                    ? tl('اینستاگرام بعضی آمارها رو از ۱۰۰ فالوور به بالا می‌ده.', 'Instagram gives some numbers only from 100 followers.')
                    : tl('۳۰ روز گذشته${r.reachBefore != null || r.viewsBefore != null ? '؛ درصدها نسبت به ۳۰ روز قبلشه' : ''}. آمار اینستاگرام تا دو روز عقبه.', 'The last 30 days${r.reachBefore != null || r.viewsBefore != null ? '; percentages are against the 30 before' : ''}. Instagram’s numbers can be two days late.'),
                style: TextStyle(fontSize: 12, color: C.sub, height: 1.5),
              ),
            ),
            _head(tl('سه کار این هفته', 'Three things this week')),
            _tasks(r),
            const SizedBox(height: 12),
            Container(
              decoration: squircle(color: C.card, radius: 20),
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                _row(
                  Icons.mode_comment_outlined,
                  const Color(0xFFFF9500),
                  tl('کامنت‌ها', 'Comments'),
                  _waitingComments == null ? tl('کامنت‌های اخیر', 'Recent comments') : (_waitingComments == 0 ? tl('همه جواب داده شدن', 'All answered') : tl('منتظر جواب', 'Waiting for a reply')),
                  _openComments,
                  badge: (_waitingComments ?? 0) > 0 ? faDigits('$_waitingComments') : null,
                ),
                Divider(height: 0.5, thickness: 0.5, indent: 58, color: C.line2),
                _row(
                  Icons.bolt_rounded,
                  Channel.ig.color,
                  tl('دایرکت هوشمند', 'Auto-DM'),
                  _autos == null
                      ? tl('کامنت ← دایرکت، استوری، کلمه‌ی کلیدی', 'Comment → DM, stories, keywords')
                      : (on.isEmpty ? tl('هنوز قانونی روشن نیست', 'No rules on yet') : tl('${faDigits('${on.length}')} قانون روشن${sent > 0 ? ' · ${faDigits('$sent')} دایرکت فرستاده' : ''}', '${on.length} on${sent > 0 ? ' · $sent DMs sent' : ''}')),
                  _openRules,
                ),
                Divider(height: 0.5, thickness: 0.5, indent: 58, color: C.line2),
                _row(Icons.quiz_outlined, const Color(0xFF34C759), tl('سؤال‌های شروع گفتگو', 'Ice breakers'), tl('تا ۴ سؤال آماده با جواب خودکار', 'Up to 4 ready questions with automatic answers'),
                    () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const IceBreakersScreen()))),
                Divider(height: 0.5, thickness: 0.5, indent: 58, color: C.line2),
                _row(Icons.storefront_outlined, const Color(0xFF5856D6), tl('درباره‌ی کسب‌وکار من', 'About my business'),
                    store.settings.bizAbout.trim().isEmpty ? tl('هنوز ننوشتی؛ هوش مصنوعی ازش استفاده می‌کنه', 'Not written yet — the AI uses it') : tl('هوش مصنوعی از این استفاده می‌کنه', 'The AI uses this'),
                    () async {
                  await Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const BizAboutScreen()));
                  if (mounted) setState(() {});
                }),
              ]),
            ),
            if (r.top.isNotEmpty) ...[_head(store.can(Perm.reports) ? tl('پست‌ها و فروششون', 'Posts and what they sold') : tl('بهترین پست‌ها', 'Best posts')), _posts(store, r)],
            _head(
              tl('برنامه‌ی این هفته', 'This week’s plan'),
              trailing: plan == null
                  ? null
                  : (_planning ? const CupertinoActivityIndicator() : TextButton(onPressed: () => _makePlan(), child: AutoText(tl('برنامه‌ی تازه', 'New plan'), style: TextStyle(color: C.accent)))),
            ),
            if (plan == null)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: squircle(color: C.card, radius: 18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  AutoText(
                    tl('هوش مصنوعی پست‌های واقعی پیجت، بهترین ساعت‌ها، محصول‌ها و توضیح کسب‌وکارت رو می‌خونه و برای ۷ روز آینده ایده، کپشن آماده و دلیلش رو می‌ده.',
                        'The AI reads your page’s real posts, best times, products and business description, and gives 7 days of ideas, ready captions and the reason for each.'),
                    style: TextStyle(fontSize: 14, color: C.text2, height: 1.6),
                  ),
                  const SizedBox(height: 12),
                  PrimaryButton(
                    label: _planning ? tl('در حال ساختن…', 'Making it…') : tl('برنامه‌ی هفته رو بساز', 'Make the weekly plan'),
                    icon: Icons.auto_awesome_rounded,
                    onTap: _planning ? () {} : () => _makePlan(),
                  ),
                ]),
              )
            else ...[
              if (plan.summary.isNotEmpty)
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(6, 0, 6, 10),
                  child: AutoText(plan.summary, style: TextStyle(fontSize: 14, color: C.text2, height: 1.6)),
                ),
              for (var i = 0; i < plan.days.length; i++) _day(i, plan.days[i]),
              if (plan.stale)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
                  child: AutoText(tl('این برنامه مال هفته‌ی پیشه؛ «برنامه‌ی تازه» رو بزن.', 'This plan is from last week — tap “New plan”.'), style: TextStyle(fontSize: 13, color: C.amberText)),
                ),
              if (plan.worked.isNotEmpty || plan.didnt.isNotEmpty) ...[
                _head(tl('چی جواب داد، چی نه', 'What worked, what didn’t')),
                if (plan.worked.isNotEmpty) _notes(tl('خوب جواب داد', 'Worked well'), plan.worked, C.greenInk),
                if (plan.didnt.isNotEmpty) _notes(tl('ضعیف بود', 'Didn’t do well'), plan.didnt, C.red),
              ],
            ],
            if (r.tips.isNotEmpty) ...[
              Tap(
                scale: 0.99,
                onTap: () => setState(() => _tips = !_tips),
                child: _head(tl('پیشنهادهای دیگه از آمار خودت', 'More tips from your own numbers'), trailing: Icon(_tips ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: C.sub)),
              ),
              if (_tips)
                for (final t in r.tips)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(14),
                    decoration: squircle(color: C.card, radius: 18),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      AutoText(t.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: C.ink)),
                      const SizedBox(height: 3),
                      AutoText(t.body, style: TextStyle(fontSize: 14, color: C.text2, height: 1.6)),
                    ]),
                  ),
            ],
          ],
        ),
      );
    }
    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(bottom: false, child: Column(children: [BackHeader(title: tl('پیج من', 'My page')), Expanded(child: body)])),
    );
  }
}

class _CommentsPage extends StatelessWidget {
  const _CommentsPage();

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.bg,
        body: SafeArea(
          bottom: false,
          child: Column(children: [
            BackHeader(title: tl('کامنت‌ها', 'Comments')),
            Expanded(child: CommentsView(bottomPadding: MediaQuery.paddingOf(context).bottom + 20, active: true)),
          ]),
        ),
      );
}

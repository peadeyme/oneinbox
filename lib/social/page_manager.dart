import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../app_state.dart';
import '../data.dart';
import '../server.dart';
import '../settings_kit.dart';
import '../store/site.dart';
import '../sync/blobs.dart';
import '../theme.dart';
import '../widgets.dart';
import '../screens/social_connect_screen.dart';
import '../team.dart';
import '../screens/team_widgets.dart';
import 'card_sync.dart';
import 'ig_studio.dart' show pickJalaliDateTime;
import 'ig_tab.dart';
import 'post_composer.dart';
import 'post_sales.dart';
import 'social_api.dart';
import 'ice_breakers.dart';
import 'social_widgets.dart';

String _triggerName(String t) => switch (t) {
      'story_reply' => tl('جواب به استوری', 'Story reply'),
      'story_mention' => tl('منشن در استوری', 'Story mention'),
      _ => tl('کامنت', 'Comment'),
    };

/// «مدیریت پیج»: the page's stories, posts and reels, each with its own smart DMs,
/// plus rules that apply to the whole page.
class PageManagerScreen extends StatefulWidget {
  const PageManagerScreen({super.key});

  @override
  State<PageManagerScreen> createState() => _PageManagerScreenState();
}

class _PageManagerScreenState extends State<PageManagerScreen> {
  SocialMediaList? _media;
  List<Automation>? _autos;
  List<ScheduledPost> _scheduled = const [];
  String? _error;
  int _filter = 0;

  @override
  void initState() {
    super.initState();
    // C34: the last copy at once; the fresh one replaces it
    _media = SocialApi.lastMedia ?? StoriesStrip.cache;
    _autos = SocialApi.lastAutos;
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final r = await Future.wait<Object>([SocialApi.media(), SocialApi.automations()]);
      if (!mounted) return;
      setState(() {
        _media = r[0] as SocialMediaList;
        _autos = r[1] as List<Automation>;
      });
      StoriesStrip.cache = _media;
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    try {
      final sc = await SocialApi.scheduled();
      if (mounted) setState(() => _scheduled = sc);
    } catch (_) {}
  }

  Future<void> _cancelScheduled(ScheduledPost p) async {
    final yes = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(tl('لغو این زمان‌بندی؟', 'Cancel this schedule?')),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: AutoText(tl('نه', 'No'))),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, true), child: AutoText(tl('لغو کن', 'Cancel it'))),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await SocialApi.cancelScheduled(p.id);
      if (mounted) setState(() => _scheduled = _scheduled.where((x) => x.id != p.id).toList());
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  Future<void> _moveScheduled(ScheduledPost p) async {
    final at = await pickJalaliDateTime(context, initial: p.at);
    if (at == null || !mounted) return;
    try {
      await SocialApi.moveScheduled(p.id, at);
      final l = await SocialApi.scheduled();
      if (!mounted) return;
      setState(() => _scheduled = l);
      showHint(context, tl('زمانش عوض شد ✓', 'Time changed ✓'));
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  Widget _scheduledList() => SGroup(
        header: tl('زمان‌بندی‌شده', 'Scheduled'),
        children: [
          for (final p in _scheduled)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
              child: Row(children: [
                NetThumb(url: p.thumb, size: 42, radius: 10),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    AutoText(p.caption.isEmpty ? (p.kind == 'story' ? tl('استوری', 'Story') : (p.kind == 'reel' ? tl('ریلز', 'Reel') : tl('پست', 'Post'))) : p.caption,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: C.ink)),
                    if (p.at != null)
                      AutoText('${jalaliLabel(p.at!)} · ${faDigits('${p.at!.hour.toString().padLeft(2, '0')}:${p.at!.minute.toString().padLeft(2, '0')}')}',
                          style: TextStyle(fontSize: 12, color: C.sub)),
                  ]),
                ),
                TextButton(onPressed: () => _moveScheduled(p), child: AutoText(tl('زمان', 'Time'), style: TextStyle(color: C.accent, fontSize: 14))),
                TextButton(onPressed: () => _cancelScheduled(p), child: AutoText(tl('لغو', 'Cancel'), style: TextStyle(color: C.red, fontSize: 14))),
              ]),
            ),
        ],
      );

  String? _nextInfo() {
    final n = (_autos ?? const <Automation>[]).where((a) => a.postId == 'next').length;
    return n == 0 ? null : tl('${faDigits('$n')} قانون منتظر پست بعدی', '$n waiting for the next post');
  }

  /// "۲ فعال · ۱۴ دایرکت" for a page-wide trigger (null when it has no rules).
  String? _genInfo(String trigger) {
    final l = (_autos ?? const <Automation>[]).where((a) => a.general && a.trigger == trigger).toList();
    if (l.isEmpty) return null;
    final on = l.where((a) => a.active).length;
    final sent = l.fold<int>(0, (s, a) => s + (a.stats['sent'] ?? 0));
    return on == 0 ? tl('خاموش', 'Off') : '${faDigits('$on')} فعال${sent > 0 ? ' · ${faDigits('$sent')} دایرکت' : ''}';
  }

  int _count({String? postId, String? trigger}) =>
      (_autos ?? const <Automation>[]).where((a) => a.active && (postId != null ? a.postId == postId : (a.general && a.trigger == trigger))).length;

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => page));
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final m = _media;
    // personal: only what's waiting to be published; the smart DMs are a shop's
    final me = context.store.settings.personal;
    final posts = (m?.posts ?? const <SocialMedia>[]).where((p) => switch (_filter) {
          1 => p.kind == PostKind.post,
          2 => p.kind == PostKind.reel,
          _ => true,
        }).toList();
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          BackHeader(
            title: me ? tl('زمان‌بندی‌شده', 'Scheduled') : tl('دایرکت هوشمند', 'Auto-DM'),
            trailing: Tap(
              scale: 0.94,
              label: tl('پست جدید', 'New post'),
              onTap: () => _open(const PostComposerScreen()),
              child: Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: squircle(color: C.accentSoft, radius: 16),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.add_rounded, size: 18, color: C.accent),
                  const SizedBox(width: 3),
                  AutoText(tl('پست جدید', 'New post'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.accent)),
                ]),
              ),
            ),
          ),
          Expanded(
            child: RefreshIndicator.adaptive(
              onRefresh: _load,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (_error != null && m == null)
                    SliverToBoxAdapter(child: SocialMessage(icon: Icons.cloud_off_rounded, title: tl('پیج باز نشد', 'The page didn’t load'), body: _error, action: tl('دوباره', 'Retry'), onAction: _load))
                  else if (m == null)
                    const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator.adaptive())))
                  else if (me)
                    SliverToBoxAdapter(
                      child: _scheduled.isNotEmpty
                          ? _scheduledList()
                          : SocialMessage(icon: Icons.schedule_rounded, title: tl('چیزی زمان‌بندی نشده', 'Nothing is scheduled')),
                    )
                  else ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 2, 18, 0),
                        child: AutoText(
                          tl('برای هر پست، ریلز یا استوری جواب آماده بذار: هر کی کامنت یا جواب بده، خودکار جوابش و دایرکتش می‌ره؛ حتی وقتی گوشیت خاموشه.', 'Set ready replies for each post, reel or story: whoever comments or replies gets the answer and DM automatically — even when your phone is off.'),
                          style: TextStyle(fontSize: 13, color: C.sub, height: 1.6),
                        ),
                      ),
                    ),
                    if (m.stories.isNotEmpty) SliverToBoxAdapter(child: _stories(m.stories)),
                    SliverToBoxAdapter(child: _general()),
                    if (_scheduled.isNotEmpty) SliverToBoxAdapter(child: _scheduledList()),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 22, 18, 8),
                        child: AutoText(tl('پست‌ها و ریلزها', 'Posts & reels'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: C.ink)),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: FilterChips(items: [tl('همه', 'All'), tl('پست', 'Post'), tl('ریلز', 'Reel')], index: _filter, onChanged: (i) => setState(() => _filter = i), color: Channel.ig.color),
                      ),
                    ),
                    if (posts.isEmpty)
                      SliverToBoxAdapter(child: SocialMessage(icon: Icons.grid_off_rounded, title: tl('پستی پیدا نشد', 'No posts found')))
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 40),
                        sliver: SliverGrid(
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 4, crossAxisSpacing: 4, childAspectRatio: 0.8),
                          delegate: SliverChildBuilderDelegate(
                            (context, i) => _tile(posts[i]),
                            childCount: posts.length,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _stories(List<SocialMedia> stories) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
            child: AutoText(tl('استوری‌های فعال', 'Active stories'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: C.ink)),
          ),
          SizedBox(
            height: 92,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 14), children: [
              for (final s in stories)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 10),
                  child: Tap(
                    scale: 0.94,
                    onTap: () => _open(PostRulesScreen(post: s)),
                    child: Column(children: [
                      Container(
                        padding: const EdgeInsets.all(2.5),
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(colors: [Color(0xFFF58529), Color(0xFFDD2A7B), Color(0xFF8134AF)]),
                        ),
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(color: C.settingsBg, shape: BoxShape.circle),
                          // C38 (19-12): a video story often has no picture — a clear «story» mark instead of an empty ring
                          child: NetThumb(
                            url: s.thumb,
                            size: 58,
                            circle: true,
                            fallback: Container(
                              width: 58,
                              height: 58,
                              decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF8134AF), Color(0xFFDD2A7B)])),
                              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      _countBadge(_count(postId: s.id)),
                    ]),
                  ),
                ),
            ]),
          ),
        ]),
      );

  Widget _countBadge(int n) => n == 0
      ? AutoText(tl('بدون قانون', 'No rules'), style: TextStyle(fontSize: 12, color: C.sub))
      : Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.bolt_rounded, size: 13, color: Channel.ig.color),
          AutoText(tl('${faDigits('$n')} قانون', n == 1 ? '1 rule' : '$n rules'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Channel.ig.color)),
        ]);

  Widget _general() => SGroup(
        header: tl('قانون‌های کلی', 'Page-wide rules'),
        footer: tl('قانون مخصوص یه پست، روی همون پست به قانون‌های کلی اولویت داره.', 'A post’s own rule wins over the page-wide rules on that post.'),
        children: [
          STile(
            icon: Icons.upcoming_rounded,
            color: const Color(0xFF5A4BDB),
            title: tl('پست یا ریلز بعدی', 'Next post or reel'),
            subtitle: _nextInfo() ?? tl('قانون رو الان بذار؛ وقتی منتشر شد خودش فعال می‌شه', 'Set it now; it switches on when the post is out'),
            onTap: () => _open(const PostRulesScreen(trigger: 'next')),
          ),
          STile(
            icon: Icons.grid_on_rounded,
            color: const Color(0xFF2271C3),
            title: tl('کامنت روی همه‌ی پست‌ها', 'Comments on all posts'),
            subtitle: _genInfo('comment') ?? tl('هنوز قانونی نداره', 'No rules yet'),
            onTap: () => _open(const PostRulesScreen(trigger: 'comment')),
          ),
          STile(
            icon: Icons.reply_rounded,
            color: const Color(0xFFE1306C),
            title: tl('جواب به استوری', 'Story reply'),
            subtitle: _genInfo('story_reply') ?? tl('وقتی کسی به استوری‌هات جواب بده', 'When someone replies to your stories'),
            onTap: () => _open(const PostRulesScreen(trigger: 'story_reply')),
          ),
          STile(
            icon: Icons.alternate_email_rounded,
            color: const Color(0xFF8E44EC),
            title: tl('تشکر از منشن استوری', 'Thanks for a story mention'),
            subtitle: _genInfo('story_mention') ?? tl('وقتی کسی تو استوریش پیجت رو منشن کنه', 'When someone mentions your page in their story'),
            onTap: () => _open(const PostRulesScreen(trigger: 'story_mention')),
          ),
          STile(
            icon: Icons.quiz_outlined,
            color: const Color(0xFF34C759),
            title: tl('سؤال‌های آماده‌ی شروع گفتگو', 'Ice breakers'),
            subtitle: tl('تا ۴ سؤال که مشتری قبل از اولین پیام می‌زنه، با جواب خودکار', 'Up to 4 questions people tap before their first message, answered automatically'),
            onTap: () => _open(const IceBreakersScreen()),
          ),
          STile(
            icon: Icons.waving_hand_rounded,
            color: const Color(0xFFFF9F0A),
            title: tl('خوش‌آمد اولین دایرکت', 'Welcome on first DM'),
            subtitle: tl('برای کسی که اولین بار پیام می‌ده', 'For someone messaging for the first time'),
            onTap: () => _open(const SocialConnectScreen(channel: Channel.ig)),
          ),
        ],
      );

  Widget _tile(SocialMedia p) {
    final n = _count(postId: p.id);
    return Tap(
      scale: 0.96,
      onTap: () => _open(PostRulesScreen(post: p)),
      child: Stack(children: [
        Positioned.fill(
          child: LayoutBuilder(builder: (context, box) => NetThumb(url: p.thumb, size: box.maxWidth, height: box.maxHeight, radius: 10)),
        ),
        if (p.kind == PostKind.reel)
          const PositionedDirectional(top: 6, end: 6, child: Icon(Icons.movie_rounded, size: 17, color: Colors.white, shadows: [Shadow(blurRadius: 6, color: Color(0x88000000))])),
        if (n > 0)
          PositionedDirectional(
            bottom: 6,
            start: 6,
            child: Container(
              padding: const EdgeInsets.fromLTRB(5, 2, 7, 2),
              decoration: BoxDecoration(color: Channel.ig.color, borderRadius: BorderRadius.circular(10)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.bolt_rounded, size: 12, color: Colors.white),
                AutoText(faDigits('$n'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white)),
              ]),
            ),
          ),
        if (p.comments > 0)
          PositionedDirectional(
            bottom: 6,
            end: 6,
            child: Row(children: [
              const Icon(Icons.mode_comment_rounded, size: 12, color: Colors.white, shadows: [Shadow(blurRadius: 6, color: Color(0x88000000))]),
              const SizedBox(width: 2),
              AutoText(faDigits('${p.comments}'),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white, shadows: [Shadow(blurRadius: 6, color: Color(0x88000000))])),
            ]),
          ),
      ]),
    );
  }
}

/// The smart DMs of one post / story, or of a page-wide trigger.
class PostRulesScreen extends StatefulWidget {
  const PostRulesScreen({super.key, this.post, this.trigger = 'comment'});

  final SocialMedia? post;
  final String trigger;

  @override
  State<PostRulesScreen> createState() => _PostRulesScreenState();
}

class _PostRulesScreenState extends State<PostRulesScreen> {
  List<Automation>? _list;
  String? _error;

  SocialMedia? get post => widget.post;
  /// 19-12: rules for the post / reel that isn't out yet (they join it when it comes out)
  bool get next => widget.trigger == 'next';
  String get trigger => post?.kind == PostKind.story ? 'story_reply' : (post != null || next ? 'comment' : widget.trigger);
  String? _kind; // null = post or reel, 'reel', 'post'

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final all = await SocialApi.automations();
      if (!mounted) return;
      setState(() {
        _list = all.where((a) => next ? a.postId == 'next' : post != null ? a.postId == post!.id : (a.general && a.trigger == trigger)).toList();
        _error = null;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _edit(Automation a) async {
    await Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => AutomationEditor(initial: a)));
    if (mounted) unawaited(_load());
  }

  Automation _blank() => next
      ? Automation(trigger: 'comment', postId: 'next', postType: _kind)
      : Automation(
          trigger: trigger,
          postId: post?.id ?? '',
          postTitle: post?.title ?? '',
          thumb: post?.thumb,
          postType: post?.type,
        );

  Future<void> _toggle(Automation a, bool on) async {
    setState(() => a.active = on);
    try {
      await SocialApi.setAutomationActive(a.id, on);
    } on ApiError catch (e) {
      if (mounted) {
        setState(() => a.active = !on);
        toast(context, e.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = post;
    final title = next
        ? tl('پست یا ریلز بعدی', 'Next post or reel')
        : p != null ? (p.kind == PostKind.story ? tl('استوری', 'Story') : (p.kind == PostKind.reel ? tl('ریلز', 'Reel') : tl('پست', 'Post'))) : _triggerName(trigger);
    final list = _list;
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          BackHeader(title: p != null ? tl('دایرکت هوشمند $title', 'Auto-DM · $title') : title),
          Expanded(
            child: RefreshIndicator.adaptive(
              onRefresh: _load,
              child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(12, 4, 12, 40), children: [
                if (p != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: squircle(color: C.card, radius: 20),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      NetThumb(url: p.thumb, size: 64, radius: 14),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SourceBadge(kind: p.kind),
                          const SizedBox(height: 6),
                          AutoText(p.caption.isEmpty ? tl('بدون کپشن', 'No caption') : p.caption, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: C.text2, height: 1.5)),
                          if (p.kind != PostKind.story && p.comments > 0) ...[
                            const SizedBox(height: 6),
                            Tap(
                              onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(
                                  builder: (_) => PostCommentsScreen(postId: p.id, thumb: p.thumb, kind: p.kind, permalink: p.permalink, caption: p.caption))),
                              child: AutoText(tl('دیدن ${faDigits('${p.comments}')} کامنت ←', 'See ${p.comments} comments →'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.accent)),
                            ),
                          ],
                        ]),
                      ),
                    ]),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 0, 6, 0),
                    child: AutoText(
                      next
                          ? tl('قبل از اینکه پست یا ریلز بعدیت رو بذاری، قانونش رو اینجا آماده کن. وقتی منتشر شد (از اینزو یا خود اینستاگرام)، تا یکی‌دو دقیقه خودش روی همون پست فعال می‌شه.',
                              'Get the rule ready before your next post or reel. When it’s out (from Inzo or Instagram), it switches on for that post within a minute or two.')
                          : switch (trigger) {
                        'story_reply' => tl('هر کی به هر کدوم از استوری‌هات جواب بده (و قانون مخصوص اون استوری نباشه)، این دایرکت براش می‌ره.', 'Anyone who replies to any of your stories (without that story’s own rule) gets this DM.'),
                        'story_mention' => tl('هر کی تو استوریش پیجت رو منشن کنه، این دایرکت تشکر براش می‌ره.', 'Anyone who mentions your page in their story gets this thank-you DM.'),
                        _ => tl('روی همه‌ی پست‌ها و ریلزها کار می‌کنه (به‌جز اونایی که قانون مخصوص دارن).', 'Works on all posts and reels (except those with their own rule).'),
                      },
                      style: TextStyle(fontSize: 13, color: C.sub, height: 1.6),
                    ),
                  ),
                const SizedBox(height: 14),
                if (_error != null && list == null)
                  SocialMessage(icon: Icons.cloud_off_rounded, title: tl('قانون‌ها نیومدن', 'Rules didn’t load'), body: _error, action: tl('دوباره', 'Retry'), onAction: _load)
                else if (list == null)
                  const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator.adaptive()))
                else ...[
                  for (final a in list) _RuleCard(a: a, onTap: () => _edit(a), onToggle: (v) => _toggle(a, v)),
                  if (list.isEmpty)
                    SocialMessage(icon: Icons.bolt_rounded, title: tl('هنوز قانونی نداره', 'No rules yet'), body: tl('یه قانون بساز تا جواب‌ها خودکار برن.', 'Make a rule so replies go out by themselves.')),
                  const SizedBox(height: 6),
                  if (next) ...[
                    FilterChips(
                      items: [tl('پست یا ریلز', 'Post or reel'), tl('فقط ریلز', 'Reel only'), tl('فقط پست', 'Post only')],
                      index: _kind == 'reel' ? 1 : (_kind == 'post' ? 2 : 0),
                      onChanged: (i) => setState(() => _kind = i == 1 ? 'reel' : (i == 2 ? 'post' : null)),
                      color: Channel.ig.color,
                    ),
                    const SizedBox(height: 10),
                  ],
                  PrimaryButton(label: tl('قانون جدید', 'New rule'), icon: Icons.add_rounded, onTap: () => _edit(_blank())),
                ],
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _RuleCard extends StatelessWidget {
  const _RuleCard({required this.a, required this.onTap, required this.onToggle});

  final Automation a;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final words = a.trigger == 'story_mention'
        ? tl('هر منشن', 'Any mention')
        : a.keywords.isEmpty
            ? (a.trigger == 'story_reply' ? tl('هر جوابی', 'Any reply') : tl('هر کامنتی', 'Any comment'))
            : a.keywords.map((k) => '«$k»').join('، ');
    final st = a.stats;
    final ended = a.endsAt != null && a.endsAt!.isBefore(DateTime.now());
    return Tap(
      scale: 0.985,
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: squircle(color: C.card, radius: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: AutoText(a.name.isNotEmpty ? a.name : words, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: C.ink)),
            ),
            if (ended) ...[
              Pill(text: tl('تموم شده', 'Ended'), bg: C.chip, ink: C.sub2),
              const SizedBox(width: 8),
            ],
            GestureDetector(onTap: () => onToggle(!a.active), child: OiSwitch(value: a.active)),
          ]),
          if (a.name.isNotEmpty) ...[
            const SizedBox(height: 3),
            AutoText(words, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.sub)),
          ],
          const SizedBox(height: 8),
          AutoText(a.dms.isEmpty ? '' : a.dms.first, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: C.text2, height: 1.5)),
          const SizedBox(height: 10),
          Wrap(spacing: 14, runSpacing: 4, children: [
            _stat(Icons.send_rounded, tl('دایرکت', 'DM'), st['sent'] ?? 0),
            _stat(Icons.people_alt_outlined, tl('نفر', 'People'), st['people'] ?? 0),
            if ((st['failed'] ?? 0) > 0) _stat(Icons.error_outline_rounded, tl('نرفته', 'Didn’t go'), st['failed'] ?? 0),
            if (a.buttonUrl.isNotEmpty) _stat(Icons.ads_click_rounded, tl('کلیک', 'Clicks'), st['clicks'] ?? 0),
            if (a.followersOnly) _stat(Icons.person_add_alt_1_rounded, tl('فالو', 'Follows'), st['gatePassed'] ?? 0),
          ]),
        ]),
      ),
    );
  }

  Widget _stat(IconData i, String label, int n) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(i, size: 14, color: C.sub),
        const SizedBox(width: 4),
        AutoText('${faDigits('$n')} $label', style: TextStyle(fontSize: 13, color: C.sub)),
      ]);
}

/// Ready-made starting points.
class _Template {
  const _Template(this.title, this.icon, this.keywords, this.replies, this.dm, {this.button = ''});
  final String title;
  final IconData icon;
  final List<String> keywords, replies;
  final String dm, button;
}

const _templates = [
  _Template('قیمت', Icons.sell_rounded, ['قیمت', 'چنده', 'چند', 'price'], ['قیمت رو دایرکت فرستادم 🌸', 'دایرکتت رو چک کن 💌'],
      'سلام 👋\nقیمت این محصول: … تومن\nبرای سفارش همین‌جا پیام بده 🌷'),
  _Template('لینک خرید', Icons.shopping_bag_rounded, ['لینک', 'خرید', 'سفارش'], ['لینک رو برات فرستادم ✨'],
      'سلام 🌸\nاز این لینک می‌تونی سفارش بدی 👇', button: 'خرید'),
  _Template('کد تخفیف', Icons.local_offer_rounded, ['تخفیف', 'کد'], ['کد تخفیفت تو دایرکته 🎁'], 'سلام 🎁\nکد تخفیفت: …\nتا آخر هفته اعتبار داره.'),
  _Template('قرعه‌کشی', Icons.celebration_rounded, [], ['شرکتت ثبت شد 🍀', 'موفق باشی 🍀'], 'سلام 🍀\nتو قرعه‌کشی ثبت شدی؛ نتیجه رو تو استوری اعلام می‌کنیم.'),
];

/// One smart DM rule.
class AutomationEditor extends StatefulWidget {
  const AutomationEditor({super.key, required this.initial});

  final Automation initial;

  @override
  State<AutomationEditor> createState() => _AutomationEditorState();
}

class _AutomationEditorState extends State<AutomationEditor> {
  late final Automation a = widget.initial.copy();
  final _name = TextEditingController();
  final _keyword = TextEditingController();
  final _replies = <TextEditingController>[];
  final _dms = <TextEditingController>[];
  final _btnTitle = TextEditingController();
  final _btnUrl = TextEditingController();
  final _gate = TextEditingController();
  final _notWord = TextEditingController(), _quickWord = TextEditingController();

  /// Under the DM: 0 nothing · 1 a link button · 2 a product's card · 3 ready answers (one of them: Instagram's rule).
  int _under = 0;

  /// Instagram counts an emoji as two; with a button under it a DM holds 640.
  static const dmMax = 900, dmWithButton = 640;
  int get _limit => _under == 1 ? dmWithButton : dmMax;
  bool _anyComment = true;
  bool _saving = false;
  bool _uploading = false;

  bool get isNew => a.id.isEmpty;
  bool get comment => a.trigger == 'comment';

  /// Extra posts that get the same rule (Instagram allows one rule per post, so each gets its own copy).
  final _more = <SocialMedia>[];

  @override
  void initState() {
    super.initState();
    _name.text = a.name;
    _anyComment = a.keywords.isEmpty;
    for (final r in a.replies) {
      _replies.add(TextEditingController(text: r));
    }
    for (final d in a.dms) {
      _dms.add(TextEditingController(text: d));
    }
    if (_dms.isEmpty) _dms.add(TextEditingController());
    if (_replies.isEmpty && comment) _replies.add(TextEditingController());
    _btnTitle.text = a.buttonTitle;
    _btnUrl.text = a.buttonUrl;
    _gate.text = a.gateText;
    _under = a.hasCard ? 2 : (a.quick.isNotEmpty ? 3 : (a.buttonTitle.isNotEmpty ? 1 : 0));
  }

  @override
  void dispose() {
    for (final c in [_name, _keyword, _btnTitle, _btnUrl, _gate, _notWord, _quickWord, ..._replies, ..._dms]) {
      c.dispose();
    }
    super.dispose();
  }

  void _useTemplate(_Template t) {
    HapticFeedback.selectionClick();
    setState(() {
      a.keywords = [...t.keywords];
      _anyComment = t.keywords.isEmpty;
      for (final c in [..._replies, ..._dms]) {
        c.dispose();
      }
      _replies
        ..clear()
        ..addAll(t.replies.map((r) => TextEditingController(text: r)));
      _dms
        ..clear()
        ..add(TextEditingController(text: t.dm));
      _btnTitle.text = t.button;
      if (t.button.isNotEmpty) _under = 1;
      if (_name.text.trim().isEmpty) _name.text = t.title;
    });
  }

  void _addKeyword() {
    final k = _keyword.text.trim();
    if (k.isEmpty) return;
    setState(() {
      for (final w in k.split(RegExp(r'[،,\n]+'))) {
        final x = w.trim();
        if (x.isNotEmpty && !a.keywords.contains(x) && a.keywords.length < 20) a.keywords.add(x);
      }
      _keyword.clear();
    });
  }

  Future<void> _pickImage() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 1600);
    if (f == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final url = await SocialApi.upload(f.path);
      if (mounted) setState(() => a.imageUrl = url);
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    }
    if (mounted) setState(() => _uploading = false);
  }

  Future<void> _pickEnd() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: a.endsAt ?? now.add(const Duration(days: 7)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (d != null && mounted) setState(() => a.endsAt = DateTime(d.year, d.month, d.day, 23, 59));
  }

  bool _dotsOk = false;

  void _addNot() {
    final l = _notWord.text.split(RegExp(r'[،,\n]+')).map((x) => x.trim()).where((x) => x.isNotEmpty);
    setState(() {
      for (final x in l) {
        if (!a.exclude.contains(x) && a.exclude.length < 20) a.exclude.add(x);
      }
      _notWord.clear();
    });
  }

  void _addQuick() {
    final x = _quickWord.text.trim();
    if (x.isEmpty) return;
    setState(() {
      if (!a.quick.contains(x) && a.quick.length < 13) a.quick.add(x);
      _quickWord.clear();
    });
  }

  /// The product whose card goes out: its name, price, photo, and its page on the shop's site.
  Future<void> _pickCard() async {
    final store = context.store;
    final l = store.products.where((p) => p.active && p.price > 0).toList();
    if (l.isEmpty) {
      toast(context, tl('اول تو انبار یه محصول با قیمت بساز', 'Add a product with a price in Stock first'));
      return;
    }
    final p = await showModalBottomSheet<SiteProduct>(
      context: context,
      backgroundColor: C.card,
      isScrollControlled: true,
      shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.6,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 16), children: [
            AutoText(tl('کارت کدوم محصول؟', 'Which product?'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.ink)),
            const SizedBox(height: 8),
            for (final p in l)
              Tap(
                scale: 0.99,
                onTap: () => Navigator.pop(ctx, p),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Row(children: [
                    Expanded(child: AutoText(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: C.ink))),
                    AutoText(CardSync.line(p), style: TextStyle(fontSize: 13, color: C.sub)),
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
    if (p == null || !mounted) return;
    final photo = p.images.where((x) => x.startsWith('http') || (!SyncBlobs.isRef(x) && File(x).existsSync())).firstOrNull ?? '';
    setState(() {
      a
        ..pid = p.id
        ..cardTitle = p.name.length > 80 ? p.name.substring(0, 80) : p.name
        ..cardSub = CardSync.line(p)
        ..cardImage = photo.startsWith('http') ? photo : '';
      final site = store.site;
      if (_btnUrl.text.trim().isEmpty && site != null && site.published && p.visible) {
        _btnTitle.text = 'خرید';
        _btnUrl.text = 'https://${site.address}/p/${p.id}';
      }
    });
    if (photo.isEmpty || photo.startsWith('http')) return;
    setState(() => _uploading = true);
    try {
      final url = await SocialApi.upload(photo);
      if (mounted && a.pid == p.id) setState(() => a.cardImage = url);
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    }
    if (mounted) setState(() => _uploading = false);
  }

  Future<void> _save() async {
    a.name = _name.text.trim();
    if (a.trigger == 'story_mention' || _anyComment) {
      a.keywords = [];
    } else {
      _addKeyword();
      if (a.keywords.isEmpty) {
        toast(context, tl('دست‌کم یه کلمه بنویس یا «هر کامنتی» رو روشن کن', 'Add at least one word or turn on “Any comment”'));
        return;
      }
    }
    a.replies = comment ? _replies.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList() : [];
    a.dms = _dms.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList();
    if (a.dms.isEmpty) {
      toast(context, tl('متن دایرکت رو بنویس', 'Write the DM text'));
      return;
    }
    final long = _dms.indexWhere((c) => c.text.trim().length > _limit);
    if (long >= 0) {
      toast(context, tl('دایرکت ${faDigits('${long + 1}')} ${faDigits('${_dms[long].text.trim().length - _limit}')} حرف بیشتر از حده${_under == 1 ? ' (با دکمه، حداکثر ۶۴۰)' : ''}', 'DM ${long + 1} is ${_dms[long].text.trim().length - _limit} characters too long${_under == 1 ? ' (640 with a button)' : ''}'));
      return;
    }
    if (a.dms.any((t) => t.contains('…')) && !_dotsOk) {
      _dotsOk = true;
      toast(context, tl('تو متن دایرکت «…» مونده؛ جاش رو پر کن (یا دوباره ذخیره رو بزن)', 'There’s still a “…” to fill in the DM (or press Save again)'));
      return;
    }
    _addNot();
    _addQuick();
    final link = _under == 1 || _under == 2;
    a.buttonTitle = link ? _btnTitle.text.trim() : '';
    a.buttonUrl = link ? _btnUrl.text.trim() : '';
    if (_under == 1 && a.buttonTitle.isEmpty) {
      toast(context, tl('متن دکمه رو بنویس', 'Write the button’s text'));
      return;
    }
    if (a.buttonTitle.isNotEmpty && !a.buttonUrl.startsWith('http')) {
      toast(context, tl('لینک دکمه باید با https:// شروع بشه', 'The button link must start with https://'));
      return;
    }
    if (_under == 2 && !a.hasCard) {
      toast(context, tl('محصول رو انتخاب کن', 'Choose the product'));
      return;
    }
    if (_under != 2) a.cardTitle = a.cardSub = a.cardImage = a.pid = '';
    if (_under == 3 && a.quick.isEmpty) {
      toast(context, tl('دست‌کم یه جواب آماده بنویس', 'Write at least one ready answer'));
      return;
    }
    if (_under != 3) a.quick = [];
    a.gateText = _gate.text.trim();
    setState(() => _saving = true);
    var failed = 0;
    String? why;
    try {
      await SocialApi.saveAutomation(a);
      final kept = SocialApi.lastKept;
      for (final p in _more) {
        final copy = a.copy()
          ..id = ''
          ..postId = p.id
          ..postTitle = p.title
          ..thumb = p.thumb
          ..postType = p.type;
        try {
          await SocialApi.saveAutomation(copy);
        } on ApiError catch (e) {
          failed++;
          why = e.message;
        }
      }
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      if (failed > 0) {
        toast(context, 'برای ${faDigits('$failed')} پست ذخیره نشد${why == null ? '' : ': $why'}');
      } else if (kept.isNotEmpty) {
        // never «saved» over something that wasn't
        final what = kept.map((x) => x == 'replies' ? tl('جواب عمومی', 'the public reply') : tl('عکس', 'the photo')).join(tl(' و ', ' and '));
        toast(context, tl('ذخیره شد، ولی $what برداشته نشد. اگه نمی‌خوایش، این قانون رو حذف کن و از نو بساز.', 'Saved, but $what couldn’t be taken off. To remove it, delete this rule and make a new one.'));
      } else {
        showHint(context, _more.isEmpty ? tl('ذخیره شد ✓', 'Saved ✓') : 'برای ${faDigits('${_more.length + 1}')} پست ذخیره شد ✓');
      }
      Navigator.of(context).pop();
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    }
    if (mounted) setState(() => _saving = false);
  }

  /// Pick more posts / reels for the same rule.
  Future<void> _pickPosts() async {
    final media = StoriesStrip.cache ?? await SocialApi.media().then<SocialMediaList?>((m) => m, onError: (_) => null);
    if (!mounted || media == null) return;
    StoriesStrip.cache = media;
    final chosen = {for (final p in _more) p.id};
    final picked = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final posts = media.posts.where((p) => p.id != a.postId).toList();
        return SafeArea(
          top: false,
          child: SizedBox(
            height: MediaQuery.sizeOf(ctx).height * 0.75,
            child: Column(children: [
              const SizedBox(height: 8),
              Container(width: 36, height: 4, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(2))),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 10, 8),
                child: Row(children: [
                  Expanded(child: AutoText(tl('پست‌های دیگه با همین قانون', 'Other posts with this rule'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink))),
                  TextButton(onPressed: () => Navigator.pop(ctx, chosen), child: AutoText('تأیید (${faDigits('${chosen.length}')})', style: TextStyle(color: C.accent, fontWeight: FontWeight.w700))),
                ]),
              ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 20),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 3, crossAxisSpacing: 3, childAspectRatio: 0.8),
                  itemCount: posts.length,
                  itemBuilder: (_, i) {
                    final p = posts[i];
                    final on = chosen.contains(p.id);
                    return GestureDetector(
                      onTap: () => set(() => on ? chosen.remove(p.id) : chosen.add(p.id)),
                      child: Stack(fit: StackFit.expand, children: [
                        LayoutBuilder(builder: (_, b) => NetThumb(url: p.thumb, size: b.maxWidth, height: b.maxHeight, radius: 8)),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          decoration: BoxDecoration(color: on ? Colors.black.withAlpha(90) : Colors.transparent, borderRadius: BorderRadius.circular(8)),
                        ),
                        PositionedDirectional(
                          top: 6,
                          end: 6,
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: on ? C.accent : Colors.black26, border: Border.all(color: Colors.white, width: 1.5)),
                            child: on ? const Icon(Icons.check_rounded, size: 14, color: Colors.white) : null,
                          ),
                        ),
                      ]),
                    );
                  },
                ),
              ),
            ]),
          ),
        );
      }),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _more
        ..clear()
        ..addAll(media.posts.where((p) => picked.contains(p.id)));
    });
  }

  /// Inserts the person's first name (filled in by Instagram for each person).
  void _insertName(TextEditingController c) {
    const tag = '{{first_name}}';
    final sel = c.selection;
    final t = c.text;
    final at = sel.isValid ? sel.start : t.length;
    c.text = t.substring(0, at) + tag + t.substring(sel.isValid ? sel.end : t.length);
    c.selection = TextSelection.collapsed(offset: at + tag.length);
    setState(() {});
  }

  Future<void> _delete() async {
    final yes = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(tl('حذف این قانون؟', 'Delete this rule?')),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: AutoText(tl('انصراف', 'Cancel'))),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, true), child: AutoText(tl('حذف', 'Delete'))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await SocialApi.deleteAutomation(a.id);
      if (mounted) Navigator.of(context).pop();
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  /// How much of the DM's room is used; red when it's over.
  Widget _counter(TextEditingController c) => ValueListenableBuilder<TextEditingValue>(
        valueListenable: c,
        builder: (_, v, __) {
          final n = v.text.trim().length;
          return Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 16, bottom: 6),
              child: AutoText(tl('${faDigits('$n')} از ${faDigits('$_limit')}', '$n of $_limit'), style: TextStyle(fontSize: 12, fontWeight: n > _limit ? FontWeight.w800 : FontWeight.w400, color: n > _limit ? C.red : C.sub)),
            ),
          );
        },
      );

  Widget _words(List<String> l, Color bg, Color ink) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
        child: Wrap(spacing: 6, runSpacing: 6, children: [
          for (final k in l)
            Container(
              padding: const EdgeInsetsDirectional.fromSTEB(11, 5, 6, 5),
              decoration: squircle(color: bg, radius: 16),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                AutoText(k, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: ink)),
                const SizedBox(width: 4),
                GestureDetector(onTap: () => setState(() => l.remove(k)), child: Icon(Icons.close_rounded, size: 15, color: ink)),
              ]),
            ),
        ]),
      );

  /// What the customer will see, in order.
  Widget _preview() => ListenableBuilder(
        listenable: Listenable.merge([..._dms, ..._replies, _btnTitle, _gate]),
        builder: (_, __) {
          String fill(String t) => t.replaceAll('{{first_name}}', tl('سارا', 'Sara')).replaceAll('{{name}}', tl('سارا', 'Sara'));
          final reply = comment ? _replies.map((c) => c.text.trim()).firstWhere((t) => t.isNotEmpty, orElse: () => '') : '';
          final dm = _dms.map((c) => c.text.trim()).firstWhere((t) => t.isNotEmpty, orElse: () => '');
          Widget bubble(Widget child) => Align(
                alignment: AlignmentDirectional.centerStart,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 260),
                  margin: const EdgeInsets.only(top: 8),
                  decoration: squircle(color: C.field, radius: 18),
                  clipBehavior: Clip.antiAlias,
                  child: child,
                ),
              );
          Widget text(String t) => Padding(padding: const EdgeInsets.fromLTRB(12, 9, 12, 9), child: AutoText(fill(t), textDirection: dirOf(t), style: TextStyle(fontSize: 14, color: C.ink, height: 1.6)));
          Widget button(String t) => Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: C.line2, width: 0.6))),
                child: AutoText(t, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.accent)),
              );
          Widget label(String t) => Padding(padding: const EdgeInsets.only(top: 10), child: AutoText(t, style: TextStyle(fontSize: 12, color: C.sub)));
          return Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (reply.isNotEmpty) ...[label(tl('زیر کامنتش، جلوی همه', 'Under their comment, for all to see')), bubble(text(reply))],
              if (a.followersOnly) ...[
                label(tl('اگه فالوت نکرده باشه، اول این', 'If they don’t follow you, first this')),
                bubble(Column(children: [text(_gate.text.trim().isEmpty ? tl('اول پیج رو فالو کن، بعد دکمه‌ی زیر رو بزن تا برات بفرستم 🙌', 'Follow the page, then tap below 🙌') : _gate.text.trim()), button(tl('رفتن به پیج', 'Go to page')), button(tl('فالو کردم', 'I followed'))])),
              ],
              label(tl('تو دایرکتش', 'In their DMs')),
              if (_under == 2 && a.hasCard)
                bubble(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (a.cardImage.isNotEmpty) AspectRatio(aspectRatio: 1.91, child: Image.network(a.cardImage, fit: BoxFit.cover, errorBuilder: (_, __, ___) => ColoredBox(color: C.chip))),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      AutoText(a.cardTitle, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: C.ink)),
                      AutoText(a.cardSub, style: TextStyle(fontSize: 13, color: C.sub)),
                    ]),
                  ),
                  if (_btnTitle.text.trim().isNotEmpty) button(_btnTitle.text.trim()),
                ]))
              else
                bubble(Column(children: [text(dm.isEmpty ? tl('(متن دایرکت)', '(the DM)') : dm), if (_under == 1 && _btnTitle.text.trim().isNotEmpty) button(_btnTitle.text.trim())])),
              if (_under == 3 && a.quick.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final q in a.quick)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: C.accent)),
                        child: AutoText(q, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.accent)),
                      ),
                  ]),
                ),
              if (a.imageUrl.isNotEmpty) bubble(Image.network(a.imageUrl, height: 130, width: 160, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(height: 40, width: 160))),
              if (_dms.where((c) => c.text.trim().isNotEmpty).length > 1 && _under != 2)
                label(tl('${faDigits('${_dms.where((c) => c.text.trim().isNotEmpty).length}')} نسخه نوشتی؛ هر بار یکی‌شون می‌ره.', 'You wrote ${_dms.where((c) => c.text.trim().isNotEmpty).length} versions; one goes each time.')),
            ]),
          );
        },
      );

  Widget _field(TextEditingController c, String hint, {int lines = 1, bool ltr = false, int? max, VoidCallback? onRemove, ValueChanged<String>? onSubmit}) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(children: [
          Expanded(
            child: Directionality(textDirection: ltr ? TextDirection.ltr : fieldDir(), child: TextField(
              controller: c,
              minLines: lines,
              maxLines: lines == 1 ? 1 : lines + 4,
              maxLength: max,
              textDirection: ltr ? TextDirection.ltr : fieldDir(),
              keyboardType: ltr ? TextInputType.url : null,
              onSubmitted: onSubmit,
              onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
              style: TextStyle(fontSize: 15, color: C.ink, height: 1.5),
              decoration: InputDecoration(border: InputBorder.none, counterText: '', hintText: hintOf(hint), hintStyle: TextStyle(color: C.sub)),
            )),
          ),
          if (onRemove != null)
            IconButton(onPressed: onRemove, icon: Icon(Icons.remove_circle_outline_rounded, color: C.sub3, size: 20)),
        ]),
      );

  Widget _addRow(String label, VoidCallback onTap) => STile(icon: Icons.add_rounded, color: C.accent, title: label, onTap: onTap);

  @override
  Widget build(BuildContext context) {
    if (!context.store.can(Perm.automation)) return NoAccess(Perm.automation);
    final st = a.stats;
    return SettingsPage(
      title: isNew ? tl('قانون جدید', 'New rule') : tl('ویرایش قانون', 'Edit rule'),
      children: [
        // where it applies
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.all(12),
          decoration: squircle(color: C.card, radius: 20),
          child: Row(children: [
            if (a.postId.isNotEmpty && a.postId != 'next') ...[NetThumb(url: a.thumb, size: 44, radius: 11), const SizedBox(width: 10)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(tl('وقتی: ${_triggerName(a.trigger)}', 'When: ${_triggerName(a.trigger)}'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: C.ink)),
                const SizedBox(height: 2),
                AutoText(
                    a.postId == 'next'
                        ? _nextLabel(a.postType)
                        : a.postId.isNotEmpty
                        ? (_more.isEmpty ? (a.postTitle.isNotEmpty ? a.postTitle : tl('همین پست', 'This post')) : 'این پست + ${faDigits('${_more.length}')} پست دیگه')
                        : tl('روی همه‌ی پست‌ها و ریلزها', 'On all posts and reels'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: C.sub)),
              ]),
            ),
            if (a.postId.isNotEmpty && a.postId != 'next' && comment)
              TextButton(onPressed: _pickPosts, child: AutoText(_more.isEmpty ? tl('+ پست‌های دیگه', '+ other posts') : tl('تغییر', 'Change'), style: TextStyle(fontSize: 13, color: C.accent, fontWeight: FontWeight.w700))),
          ]),
        ),
        if (_more.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SizedBox(
              height: 44,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final p in _more)
                  Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: NetThumb(url: p.thumb, size: 44, radius: 10)),
              ]),
            ),
          ),
        if (!isNew && st.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: squircle(color: C.card, radius: 20),
            child: Row(children: [
              _bigStat(tl('اجرا شده', 'Runs'), st['triggered'] ?? 0),
              _bigStat(tl('دایرکت رفته', 'DMs sent'), st['sent'] ?? 0),
              _bigStat(tl('نفر', 'People'), st['people'] ?? 0),
              if ((st['failed'] ?? 0) > 0) _bigStat(tl('نرفته', 'Didn’t go'), st['failed'] ?? 0, bad: true),
              if (a.buttonUrl.isNotEmpty) _bigStat(tl('کلیک لینک', 'Link clicks'), st['clicks'] ?? 0),
            ]),
          ),
        if (!isNew && a.postId != 'next' && (st['triggered'] ?? 0) > 0)
          SGroup(children: [
            STile(
              icon: Icons.people_alt_rounded,
              color: Channel.ig.color,
              title: tl('کی گرفته، کی خریده، کی نگرفته', 'Who got it, who bought, who didn’t get it'),
              onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => RulePeopleScreen(rule: a))),
            ),
          ]),
        if (isNew && a.trigger == 'comment') ...[
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 18, 14, 8),
            child: AutoText(tl('شروع سریع', 'Quick start'), style: TextStyle(fontSize: 13, color: C.sub, fontWeight: FontWeight.w500)),
          ),
          SizedBox(
            height: 38,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final t in _templates)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 7),
                  child: Tap(
                    scale: 0.95,
                    onTap: () => _useTemplate(t),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      decoration: squircle(color: C.card, radius: 19),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(t.icon, size: 16, color: Channel.ig.color),
                        const SizedBox(width: 6),
                        AutoText(t.title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink)),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ],
        SGroup(header: tl('اسم (برای خودت)', 'Name (for you)'), children: [_field(_name, tl('مثلاً قیمت مانتو', 'e.g. Coat price'), max: 80)]),
        if (a.trigger != 'story_mention')
          SGroup(
            header: a.trigger == 'comment' ? tl('کامنت‌هایی که جواب می‌گیرن', 'Comments that get a reply') : tl('جواب‌هایی که دایرکت می‌گیرن', 'Replies that get a DM'),
            footer: _anyComment ? null : tl('اگه کامنت یکی از این کلمه‌ها رو داشته باشه (مثلاً «قیمت» تو «قیمتش چنده؟»).', 'If the comment contains one of these words (e.g. “price” in “what’s the price?”).'),
            children: [
              SSwitch(
                icon: Icons.all_inclusive_rounded,
                color: const Color(0xFF34C759),
                title: a.trigger == 'comment' ? tl('هر کامنتی', 'Any comment') : tl('هر جوابی', 'Any reply'),
                value: _anyComment,
                onChanged: (v) => setState(() => _anyComment = v),
              ),
              if (!_anyComment) ...[
                if (a.keywords.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
                    child: Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final k in a.keywords)
                        Container(
                          padding: const EdgeInsetsDirectional.fromSTEB(11, 5, 6, 5),
                          decoration: squircle(color: C.accentSoft, radius: 16),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            AutoText(k, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.accent)),
                            const SizedBox(width: 4),
                            GestureDetector(onTap: () => setState(() => a.keywords.remove(k)), child: Icon(Icons.close_rounded, size: 15, color: C.accent)),
                          ]),
                        ),
                    ]),
                  ),
                _field(_keyword, tl('یه کلمه بنویس و Enter بزن', 'Type a word and press Enter'), onSubmit: (_) => _addKeyword()),
                STile(
                  icon: Icons.rule_rounded,
                  color: const Color(0xFF5856D6),
                  title: tl('دقیقاً همین کلمه', 'Exact word only'),
                  subtitle: a.match == 'exact' ? tl('کل کامنت باید همین کلمه باشه', 'The whole comment must be this word') : tl('کافیه کامنت این کلمه رو داشته باشه', 'The comment just needs to contain it'),
                  trailing: OiSwitch(value: a.match == 'exact'),
                  onTap: () => setState(() => a.match = a.match == 'exact' ? 'contains' : 'exact'),
                ),
                if (comment)
                  STile(
                    icon: Icons.send_rounded,
                    color: Channel.ig.color,
                    title: tl('تو دایرکت هم جواب بده', 'Also answer in DMs'),
                    subtitle: tl('اگه کسی همین کلمه رو دایرکت بفرسته (نه کامنت)، همین دایرکت براش می‌ره', 'If someone DMs the word instead of commenting it, they get the same DM'),
                    trailing: OiSwitch(value: a.alsoDm),
                    onTap: () => setState(() => a.alsoDm = !a.alsoDm),
                  ),
              ],
            ],
          ),
        if (a.trigger != 'story_mention')
          SGroup(
            header: tl('ولی نه اگه این‌ها توش بود (اختیاری)', 'But not with these words (optional)'),
            footer: tl('مثلاً «مرسی» یا «همکار»: کامنتی که این کلمه رو داشته باشه، دایرکت نمی‌گیره.', 'e.g. “thanks”: a comment with this word gets no DM.'),
            children: [
              if (a.exclude.isNotEmpty) _words(a.exclude, C.chip, C.text2),
              _field(_notWord, tl('یه کلمه بنویس و Enter بزن', 'Type a word and press Enter'), onSubmit: (_) => _addNot()),
            ],
          ),
        if (comment)
          SGroup(
            header: tl('جواب عمومی زیر کامنت', 'Public reply under the comment'),
            footer: tl('اگه چند تا بنویسی، هر بار یکی‌شون تصادفی می‌ره تا طبیعی‌تر باشه. خالی بذاری، جواب عمومی نمی‌ره.', 'Write a few and one is picked at random each time, so it feels natural. Leave empty for no public reply.'),
            children: [
              for (var i = 0; i < _replies.length; i++)
                _field(_replies[i], tl('مثلاً «دایرکتت رو چک کن 💌»', 'e.g. “Check your DMs 💌”'), max: 300, onRemove: _replies.length > 1 ? () => setState(() => _replies.removeAt(i).dispose()) : null),
              if (_replies.length < 6) _addRow(tl('یه جواب دیگه', 'Another reply'), () => setState(() => _replies.add(TextEditingController()))),
            ],
          ),
        SGroup(
          header: tl('دایرکت', 'DM'),
          footer: tl('هر کس فقط تا ۷ روز بعد از کامنتش می‌تونه دایرکت بگیره (قانون اینستاگرام).', 'People can get a DM only up to 7 days after their comment (Instagram’s rule).'),
          children: [
            for (var i = 0; i < _dms.length; i++)
              Column(children: [
                _field(_dms[i], tl('متن دایرکت', 'DM text'), lines: 3, onRemove: _dms.length > 1 ? () => setState(() => _dms.removeAt(i).dispose()) : null),
                _counter(_dms[i]),
              ]),
            if (_dms.length < 6) _addRow(tl('یه نسخه‌ی دیگه از دایرکت', 'Another version of the DM'), () => setState(() => _dms.add(TextEditingController()))),
            STile(icon: Icons.badge_outlined, color: Color(0xFF30B0C7), title: tl('گذاشتن اسم مخاطب تو دایرکت', 'Put the person’s name in the DM'), subtitle: tl('مثلاً «سلام سارا»', 'e.g. “Hi Sara”'), onTap: () => _insertName(_dms.last)),
          ],
        ),
        SGroup(
          header: tl('زیر دایرکت (یکیش)', 'Under the DM (one of these)'),
          footer: switch (_under) {
            1 => tl('با دکمه، متن دایرکت حداکثر ۶۴۰ حرفه (قانون اینستاگرام).', 'With a button a DM holds 640 characters (Instagram’s rule).'),
            2 => tl('کارت جای متن می‌ره. قیمت و موجودیش با عوض شدن محصول، خودش درست می‌شه (وقتی اینزو باز باشه). متن بالا اگه کارت برداشته بشه استفاده می‌شه.', 'The card goes in place of the text. Its price and stock follow the product (while Inzo is open). The text above is used if the card is taken off.'),
            3 => tl('مشتری روی یکیش می‌زنه و مثل پیام خودش میاد؛ فروشنده‌ی هوشمند (اگه روشن باشه) ادامه می‌ده. برای کسی که اولین بارشه و پیام تو «درخواست‌ها»شه، نشون داده نمی‌شن.', 'A tap comes as their own message; the smart seller goes on from there if it’s on. They don’t show in Message Requests.'),
            _ => null,
          },
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final (i, t) in [tl('هیچی', 'Nothing'), tl('دکمه‌ی لینک', 'Link button'), tl('کارت محصول', 'Product card'), tl('جواب آماده', 'Ready answers')].indexed)
                  Tap(
                    onTap: () => setState(() => _under = i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(color: _under == i ? C.accentSoft : C.field, borderRadius: BorderRadius.circular(12), border: Border.all(color: _under == i ? C.accent : Colors.transparent)),
                      child: AutoText(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _under == i ? C.accent : C.text2)),
                    ),
                  ),
              ]),
            ),
            if (_under == 2)
              STile(
                icon: Icons.sell_rounded,
                color: const Color(0xFF34C759),
                title: _uploading ? tl('عکسش داره می‌ره…', 'Uploading its photo…') : (a.hasCard ? a.cardTitle : tl('انتخاب محصول', 'Choose the product')),
                subtitle: a.hasCard ? a.cardSub : null,
                onTap: _uploading ? null : _pickCard,
              ),
            if (_under == 1 || _under == 2) ...[
              _field(_btnTitle, tl('متن دکمه (مثلاً «خرید»)', 'Button text (e.g. “Buy”)'), max: 20),
              _field(_btnUrl, 'https://…', ltr: true),
            ],
            if (_under == 3) ...[
              if (a.quick.isNotEmpty) _words(a.quick, C.accentSoft, C.accent),
              if (a.quick.length < 13) _field(_quickWord, tl('مثلاً «قیمتش چنده؟» و Enter', 'e.g. “How much?”, then Enter'), max: 20, onSubmit: (_) => _addQuick()),
            ],
          ],
        ),
        SGroup(header: tl('عکس همراه دایرکت (اختیاری)', 'Photo with the DM (optional)'), children: [
          if (a.imageUrl.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
              child: Row(children: [
                NetThumb(url: a.imageUrl, size: 56, radius: 12),
                const Spacer(),
                TextButton(onPressed: () => setState(() => a.imageUrl = ''), child: AutoText(tl('برداشتن', 'Remove'), style: TextStyle(color: C.red))),
              ]),
            ),
          STile(
            icon: Icons.photo_rounded,
            color: const Color(0xFF34AADC),
            title: _uploading ? tl('در حال آپلود…', 'Uploading…') : (a.imageUrl.isEmpty ? tl('انتخاب عکس', 'Choose photo') : tl('عوض کردن عکس', 'Change photo')),
            onTap: _uploading ? null : _pickImage,
          ),
        ]),
        SGroup(header: tl('تنظیمات', 'Settings'), children: [
          SSwitch(
            icon: Icons.looks_one_rounded,
            color: const Color(0xFF007AFF),
            title: tl('به هر نفر فقط یه بار', 'Once per person'),
            subtitle: tl('کامنت دوباره، دایرکت دوباره نمی‌گیره', 'A second comment doesn’t get a second DM'),
            value: !a.everyComment,
            onChanged: (v) => setState(() => a.everyComment = !v),
          ),
          if (comment)
            SSwitch(
              icon: Icons.favorite_rounded,
              color: const Color(0xFFFF2D55),
              title: tl('لایک کامنت', 'Like the comment'),
              value: a.likeComment,
              onChanged: (v) => setState(() => a.likeComment = v),
            ),
          SSwitch(
            icon: Icons.person_add_alt_1_rounded,
            color: Channel.ig.color,
            title: tl('فالوی اجباری', 'Must follow'),
            subtitle: tl('تا پیجت رو فالو نکنه، دایرکت اصلی براش نمی‌ره؛ اول یه پیام «اول فالو کن» می‌گیره', 'Until they follow your page they get a “follow first” message instead of the main DM'),
            value: a.followersOnly,
            onChanged: (v) => setState(() => a.followersOnly = v),
          ),
          if (a.followersOnly) _field(_gate, tl('پیام «اول فالو کن» (مثلاً: «اول پیج رو فالو کن، بعد «فالو کردم» رو بزن 🌸»)', '“Follow first” message (e.g. “Follow the page, then tap “I followed” 🌸”)'), lines: 2, max: 640),
          STile(
            icon: Icons.event_rounded,
            color: const Color(0xFFFF9500),
            title: tl('تاریخ پایان', 'End date'),
            value: a.endsAt == null ? tl('همیشه', 'Always') : jalaliLabel(a.endsAt!),
            onTap: _pickEnd,
            trailing: a.endsAt == null ? null : GestureDetector(onTap: () => setState(() => a.endsAt = null), child: Icon(Icons.close_rounded, size: 18, color: C.sub3)),
          ),
        ]),
        SGroup(header: tl('مشتری این رو می‌بینه', 'What the customer sees'), children: [_preview()]),
        const SizedBox(height: 20),
        PrimaryButton(label: _saving ? tl('در حال ذخیره…', 'Saving…') : tl('ذخیره', 'Save'), color: Channel.ig.color, onTap: _saving ? () {} : _save),
        if (!isNew) ...[
          const SizedBox(height: 8),
          Center(child: TextButton(onPressed: _delete, child: AutoText(tl('حذف قانون', 'Delete rule'), style: TextStyle(color: C.red, fontSize: 15)))),
        ],
      ],
    );
  }

  Widget _bigStat(String label, int n, {bool bad = false}) => Expanded(
        child: Column(children: [
          Text(faDigits('$n'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: bad ? C.red : C.ink)),
          const SizedBox(height: 2),
          AutoText(label, style: TextStyle(fontSize: 12, color: C.sub)),
        ]),
      );
}

String _nextLabel(String? kind) => switch (kind) {
      'reel' => tl('ریلز بعدی که منتشر کنی', 'The next reel you post'),
      'post' => tl('پست بعدی که منتشر کنی', 'The next post you publish'),
      _ => tl('پست یا ریلز بعدی که منتشر کنی', 'The next post or reel you publish'),
    };

/// Who a rule answered: who got it and bought after, and why some didn't get it.
class RulePeopleScreen extends StatefulWidget {
  const RulePeopleScreen({super.key, required this.rule});
  final Automation rule;

  @override
  State<RulePeopleScreen> createState() => _RulePeopleScreenState();
}

class _RulePeopleScreenState extends State<RulePeopleScreen> {
  List<RulePerson>? _l;
  bool _all = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final (l, all) = await SocialApi.rulePeople(widget.rule.id);
      if (mounted) {
        setState(() {
          _l = l;
          _all = all;
        });
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  static String _why(RulePerson p) => switch (p.status) {
        'gated' => tl('هنوز فالو نکرده', 'Hasn’t followed yet'),
        'skipped' => tl('رد شد (تکراری یا بیرون از شرط‌ها)', 'Skipped (again, or outside the conditions)'),
        'pending' => tl('تو راهه', 'On its way'),
        'failed' => p.error.contains(RegExp('window|7 day|expired', caseSensitive: false))
            ? tl('از کامنتش بیشتر از ۷ روز گذشته بود', 'More than 7 days after the comment')
            : tl('اینستاگرام نفرستاد؛ شاید پیام از غریبه‌ها رو بسته', 'Instagram didn’t send it; they may not take messages from strangers'),
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final l = _l;
    if (!store.can(Perm.automation) && !store.can(Perm.reports)) return NoAccess(Perm.automation);
    final money_ = store.can(Perm.reports);
    final sales = l == null ? null : PostSales.of(store, [for (final p in l) if (p.status == 'sent' && p.at != null) Touch(p.user, p.at!, rule: widget.rule.id)]).byRule[widget.rule.id];
    final got = l?.where((p) => p.status == 'sent').toList() ?? const <RulePerson>[], not = l?.where((p) => p.status != 'sent').toList() ?? const <RulePerson>[];
    Widget row(RulePerson p) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(p.name.isNotEmpty ? p.name : (p.user.isEmpty ? tl('بی‌اسم', 'No name') : '@${p.user}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
                AutoText([if (p.at != null) agoText(p.at!, store.isFa), if (p.clicked) tl('لینک رو زده', 'tapped the link'), if (p.status != 'sent') _why(p)].join(' · '), style: TextStyle(fontSize: 12, color: C.sub, height: 1.5)),
              ]),
            ),
          ]),
        );
    return SettingsPage(title: tl('گیرنده‌های این دایرکت', 'Who got this DM'), children: [
      if (l == null)
        _error != null
            ? SocialMessage(icon: Icons.cloud_off_rounded, title: tl('لیست نیومد', 'The list didn’t load'), body: _error, action: tl('دوباره', 'Retry'), onAction: _load)
            : const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator.adaptive()))
      else ...[
        if (money_)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(14),
            decoration: squircle(color: C.card, radius: 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(sales == null ? tl('هنوز خریدی ازش ندیدم', 'No purchase after it yet') : tl('${faDigits('${sales.$1}')} خرید · ${money(sales.$2, true)}', '${sales.$1} bought · ${money(sales.$2, false)}'),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: sales == null ? C.ink : C.greenInk)),
              const SizedBox(height: 4),
              AutoText(
                tl('کسایی که این دایرکت رو گرفتن و تا ۷ روز بعد سفارش پرداخت‌شده داشتن. یعنی «بعدش خریدن»، نه حتماً «به‌خاطرش».${_all ? '' : ' لیست کامل نیومد؛ این عدد دست‌کمه.'}', 'People who got this DM and had a paid order within 7 days: “after it”, not surely “because of it”.${_all ? '' : ' The list was cut, so it’s at least this.'}'),
                style: TextStyle(fontSize: 13, color: C.sub, height: 1.6),
              ),
            ]),
          ),
        if (l.isEmpty) EmptyState(icon: Icons.people_outline_rounded, title: tl('هنوز کسی نگرفته', 'Nobody yet'), body: tl('وقتی کسی کامنت بذاره، این‌جا میاد.', 'People show up here when they comment.')),
        if (not.isNotEmpty) SGroup(header: tl('نرفته: ${faDigits('${not.length}')}', 'Didn’t go: ${not.length}'), children: [for (final p in not.take(60)) row(p)]),
        if (got.isNotEmpty) SGroup(header: tl('گرفتن: ${faDigits('${got.length}')}${_all ? '' : '+'}', 'Got it: ${got.length}${_all ? '' : '+'}'), children: [for (final p in got.take(150)) row(p)]),
      ],
    ]);
  }
}

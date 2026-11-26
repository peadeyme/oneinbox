import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../app_state.dart';
import '../data.dart';
import '../server.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';
import '../screens/social_connect_screen.dart';
import 'ig_tab.dart';
import 'post_composer.dart';
import 'social_api.dart';
import 'social_widgets.dart';

String _triggerName(String t) => switch (t) {
      'story_reply' => 'جواب به استوری',
      'story_mention' => 'منشن در استوری',
      _ => 'کامنت',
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
        title: const AutoText('لغو این زمان‌بندی؟'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const AutoText('نه')),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, true), child: const AutoText('لغو کن')),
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

  Widget _scheduledList() => SGroup(
        header: 'زمان‌بندی‌شده',
        children: [
          for (final p in _scheduled)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
              child: Row(children: [
                NetThumb(url: p.thumb, size: 42, radius: 10),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    AutoText(p.caption.isEmpty ? (p.kind == 'story' ? 'استوری' : (p.kind == 'reel' ? 'ریلز' : 'پست')) : p.caption,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: C.ink)),
                    if (p.at != null)
                      AutoText('${jalaliLabel(p.at!)} · ${faDigits('${p.at!.hour.toString().padLeft(2, '0')}:${p.at!.minute.toString().padLeft(2, '0')}')}',
                          style: TextStyle(fontSize: 12, color: C.sub)),
                  ]),
                ),
                TextButton(onPressed: () => _cancelScheduled(p), child: AutoText('لغو', style: TextStyle(color: C.red, fontSize: 13.5))),
              ]),
            ),
        ],
      );

  /// "۲ فعال · ۱۴ دایرکت" for a page-wide trigger (null when it has no rules).
  String? _genInfo(String trigger) {
    final l = (_autos ?? const <Automation>[]).where((a) => a.general && a.trigger == trigger).toList();
    if (l.isEmpty) return null;
    final on = l.where((a) => a.active).length;
    final sent = l.fold<int>(0, (s, a) => s + (a.stats['sent'] ?? 0));
    return on == 0 ? 'خاموش' : '${faDigits('$on')} فعال${sent > 0 ? ' · ${faDigits('$sent')} دایرکت' : ''}';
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
            title: 'مدیریت پیج',
            trailing: Tap(
              scale: 0.94,
              label: 'پست جدید',
              onTap: () => _open(const PostComposerScreen()),
              child: Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: squircle(color: C.accentSoft, radius: 16),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.add_rounded, size: 18, color: C.accent),
                  const SizedBox(width: 3),
                  AutoText('پست جدید', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.accent)),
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
                    SliverToBoxAdapter(child: SocialMessage(icon: Icons.cloud_off_rounded, title: 'پیج باز نشد', body: _error, action: 'دوباره', onAction: _load))
                  else if (m == null)
                    const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator.adaptive())))
                  else ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 2, 18, 0),
                        child: AutoText(
                          'برای هر پست، ریلز یا استوری جواب آماده بذار: هر کی کامنت یا جواب بده، خودکار جوابش و دایرکتش می‌ره؛ حتی وقتی گوشیت خاموشه.',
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
                        child: AutoText('پست‌ها و ریلزها', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: C.ink)),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: FilterChips(items: const ['همه', 'پست', 'ریلز'], index: _filter, onChanged: (i) => setState(() => _filter = i), color: Channel.ig.color),
                      ),
                    ),
                    if (posts.isEmpty)
                      const SliverToBoxAdapter(child: SocialMessage(icon: Icons.grid_off_rounded, title: 'پستی پیدا نشد'))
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
            child: AutoText('استوری‌های فعال', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: C.ink)),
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
                          child: NetThumb(url: s.thumb, size: 58, circle: true),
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
      ? AutoText('بدون قانون', style: TextStyle(fontSize: 10.5, color: C.sub))
      : Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.bolt_rounded, size: 13, color: Channel.ig.color),
          AutoText('${faDigits('$n')} قانون', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Channel.ig.color)),
        ]);

  Widget _general() => SGroup(
        header: 'قانون‌های کلی',
        footer: 'قانون مخصوص یه پست، روی همون پست به قانون‌های کلی اولویت داره.',
        children: [
          STile(
            icon: Icons.grid_on_rounded,
            color: const Color(0xFF2271C3),
            title: 'کامنت روی همه‌ی پست‌ها',
            subtitle: _genInfo('comment') ?? 'هنوز قانونی نداره',
            onTap: () => _open(const PostRulesScreen(trigger: 'comment')),
          ),
          STile(
            icon: Icons.reply_rounded,
            color: const Color(0xFFE1306C),
            title: 'جواب به استوری',
            subtitle: _genInfo('story_reply') ?? 'وقتی کسی به استوری‌هات جواب بده',
            onTap: () => _open(const PostRulesScreen(trigger: 'story_reply')),
          ),
          STile(
            icon: Icons.alternate_email_rounded,
            color: const Color(0xFF8E44EC),
            title: 'تشکر از منشن استوری',
            subtitle: _genInfo('story_mention') ?? 'وقتی کسی تو استوریش پیجت رو منشن کنه',
            onTap: () => _open(const PostRulesScreen(trigger: 'story_mention')),
          ),
          STile(
            icon: Icons.waving_hand_rounded,
            color: const Color(0xFFFF9F0A),
            title: 'خوش‌آمد اولین دایرکت',
            subtitle: 'برای کسی که اولین بار پیام می‌ده',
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
                AutoText(faDigits('$n'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)),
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
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white, shadows: [Shadow(blurRadius: 6, color: Color(0x88000000))])),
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
  String get trigger => post?.kind == PostKind.story ? 'story_reply' : (post != null ? 'comment' : widget.trigger);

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
        _list = all.where((a) => post != null ? a.postId == post!.id : (a.general && a.trigger == trigger)).toList();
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

  Automation _blank() => Automation(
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
    final title = p != null ? (p.kind == PostKind.story ? 'استوری' : (p.kind == PostKind.reel ? 'ریلز' : 'پست')) : _triggerName(trigger);
    final list = _list;
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          BackHeader(title: p != null ? 'دایرکت هوشمند $title' : title),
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
                          AutoText(p.caption.isEmpty ? 'بدون کپشن' : p.caption, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: C.text2, height: 1.5)),
                          if (p.kind != PostKind.story && p.comments > 0) ...[
                            const SizedBox(height: 6),
                            Tap(
                              onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(
                                  builder: (_) => PostCommentsScreen(postId: p.id, thumb: p.thumb, kind: p.kind, permalink: p.permalink, caption: p.caption))),
                              child: AutoText('دیدن ${faDigits('${p.comments}')} کامنت ←', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.accent)),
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
                      switch (trigger) {
                        'story_reply' => 'هر کی به هر کدوم از استوری‌هات جواب بده (و قانون مخصوص اون استوری نباشه)، این دایرکت براش می‌ره.',
                        'story_mention' => 'هر کی تو استوریش پیجت رو منشن کنه، این دایرکت تشکر براش می‌ره.',
                        _ => 'روی همه‌ی پست‌ها و ریلزها کار می‌کنه (به‌جز اونایی که قانون مخصوص دارن).',
                      },
                      style: TextStyle(fontSize: 13, color: C.sub, height: 1.6),
                    ),
                  ),
                const SizedBox(height: 14),
                if (_error != null && list == null)
                  SocialMessage(icon: Icons.cloud_off_rounded, title: 'قانون‌ها نیومدن', body: _error, action: 'دوباره', onAction: _load)
                else if (list == null)
                  const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator.adaptive()))
                else ...[
                  for (final a in list) _RuleCard(a: a, onTap: () => _edit(a), onToggle: (v) => _toggle(a, v)),
                  if (list.isEmpty)
                    const SocialMessage(icon: Icons.bolt_rounded, title: 'هنوز قانونی نداره', body: 'یه قانون بساز تا جواب‌ها خودکار برن.'),
                  const SizedBox(height: 6),
                  PrimaryButton(label: 'قانون جدید', icon: Icons.add_rounded, color: Channel.ig.color, onTap: () => _edit(_blank())),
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
        ? 'هر منشن'
        : a.keywords.isEmpty
            ? (a.trigger == 'story_reply' ? 'هر جوابی' : 'هر کامنتی')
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
              child: AutoText(a.name.isNotEmpty ? a.name : words, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: C.ink)),
            ),
            if (ended) ...[
              Pill(text: 'تموم شده', bg: C.chip, ink: C.sub2),
              const SizedBox(width: 8),
            ],
            GestureDetector(onTap: () => onToggle(!a.active), child: OiSwitch(value: a.active)),
          ]),
          if (a.name.isNotEmpty) ...[
            const SizedBox(height: 3),
            AutoText(words, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: C.sub)),
          ],
          const SizedBox(height: 8),
          AutoText(a.dms.isEmpty ? '' : a.dms.first, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: C.text2, height: 1.5)),
          const SizedBox(height: 10),
          Wrap(spacing: 14, runSpacing: 4, children: [
            _stat(Icons.send_rounded, 'دایرکت', st['sent'] ?? 0),
            _stat(Icons.people_alt_outlined, 'نفر', st['people'] ?? 0),
            if (a.buttonUrl.isNotEmpty) _stat(Icons.ads_click_rounded, 'کلیک', st['clicks'] ?? 0),
            if (a.followersOnly) _stat(Icons.person_add_alt_1_rounded, 'فالو', st['gatePassed'] ?? 0),
          ]),
        ]),
      ),
    );
  }

  Widget _stat(IconData i, String label, int n) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(i, size: 14, color: C.sub),
        const SizedBox(width: 4),
        AutoText('${faDigits('$n')} $label', style: TextStyle(fontSize: 12.5, color: C.sub)),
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
  }

  @override
  void dispose() {
    for (final c in [_name, _keyword, _btnTitle, _btnUrl, _gate, ..._replies, ..._dms]) {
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
    if (f == null) return;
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
    if (d != null) setState(() => a.endsAt = DateTime(d.year, d.month, d.day, 23, 59));
  }

  Future<void> _save() async {
    a.name = _name.text.trim();
    if (a.trigger == 'story_mention' || _anyComment) {
      a.keywords = [];
    } else {
      _addKeyword();
      if (a.keywords.isEmpty) {
        toast(context, 'دست‌کم یه کلمه بنویس یا «هر کامنتی» رو روشن کن');
        return;
      }
    }
    a.replies = comment ? _replies.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList() : [];
    a.dms = _dms.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList();
    if (a.dms.isEmpty) {
      toast(context, 'متن دایرکت رو بنویس');
      return;
    }
    a.buttonTitle = _btnTitle.text.trim();
    a.buttonUrl = _btnUrl.text.trim();
    if (a.buttonTitle.isNotEmpty && !a.buttonUrl.startsWith('http')) {
      toast(context, 'لینک دکمه باید با https:// شروع بشه');
      return;
    }
    a.gateText = _gate.text.trim();
    setState(() => _saving = true);
    var failed = 0;
    String? why;
    try {
      await SocialApi.saveAutomation(a);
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
      } else {
        showHint(context, _more.isEmpty ? 'ذخیره شد ✓' : 'برای ${faDigits('${_more.length + 1}')} پست ذخیره شد ✓');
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
                  Expanded(child: AutoText('پست‌های دیگه با همین قانون', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink))),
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
                          duration: const Duration(milliseconds: 150),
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
        title: const AutoText('حذف این قانون؟'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const AutoText('انصراف')),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, true), child: const AutoText('حذف')),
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

  Widget _field(TextEditingController c, String hint, {int lines = 1, bool ltr = false, int? max, VoidCallback? onRemove, ValueChanged<String>? onSubmit}) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: c,
              minLines: lines,
              maxLines: lines == 1 ? 1 : lines + 4,
              maxLength: max,
              textDirection: ltr ? TextDirection.ltr : null,
              keyboardType: ltr ? TextInputType.url : null,
              onSubmitted: onSubmit,
              onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
              style: TextStyle(fontSize: 15, color: C.ink, height: 1.5),
              decoration: InputDecoration(border: InputBorder.none, counterText: '', hintText: hint, hintStyle: TextStyle(color: C.sub)),
            ),
          ),
          if (onRemove != null)
            IconButton(onPressed: onRemove, icon: Icon(Icons.remove_circle_outline_rounded, color: C.sub3, size: 20)),
        ]),
      );

  Widget _addRow(String label, VoidCallback onTap) => STile(icon: Icons.add_rounded, color: C.accent, title: label, onTap: onTap);

  @override
  Widget build(BuildContext context) {
    final st = a.stats;
    return SettingsPage(
      title: isNew ? 'قانون جدید' : 'ویرایش قانون',
      children: [
        // where it applies
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.all(12),
          decoration: squircle(color: C.card, radius: 20),
          child: Row(children: [
            if (a.postId.isNotEmpty) ...[NetThumb(url: a.thumb, size: 44, radius: 11), const SizedBox(width: 10)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText('وقتی: ${_triggerName(a.trigger)}', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: C.ink)),
                const SizedBox(height: 2),
                AutoText(
                    a.postId.isNotEmpty
                        ? (_more.isEmpty ? (a.postTitle.isNotEmpty ? a.postTitle : 'همین پست') : 'این پست + ${faDigits('${_more.length}')} پست دیگه')
                        : 'روی همه‌ی پست‌ها و ریلزها',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: C.sub)),
              ]),
            ),
            if (a.postId.isNotEmpty && comment)
              TextButton(onPressed: _pickPosts, child: AutoText(_more.isEmpty ? '+ پست‌های دیگه' : 'تغییر', style: TextStyle(fontSize: 13, color: C.accent, fontWeight: FontWeight.w700))),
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
              _bigStat('اجرا شده', st['triggered'] ?? 0),
              _bigStat('دایرکت رفته', st['sent'] ?? 0),
              _bigStat('نفر', st['people'] ?? 0),
              if (a.buttonUrl.isNotEmpty) _bigStat('کلیک لینک', st['clicks'] ?? 0),
            ]),
          ),
        if (isNew && a.trigger == 'comment') ...[
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 18, 14, 8),
            child: AutoText('شروع سریع', style: TextStyle(fontSize: 13, color: C.sub, fontWeight: FontWeight.w500)),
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
                        AutoText(t.title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: C.ink)),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ],
        SGroup(header: 'اسم (برای خودت)', children: [_field(_name, 'مثلاً قیمت مانتو', max: 80)]),
        if (a.trigger != 'story_mention')
          SGroup(
            header: a.trigger == 'comment' ? 'کامنت‌هایی که جواب می‌گیرن' : 'جواب‌هایی که دایرکت می‌گیرن',
            footer: _anyComment ? null : 'اگه کامنت یکی از این کلمه‌ها رو داشته باشه (مثلاً «قیمت» تو «قیمتش چنده؟»).',
            children: [
              SSwitch(
                icon: Icons.all_inclusive_rounded,
                color: const Color(0xFF34C759),
                title: a.trigger == 'comment' ? 'هر کامنتی' : 'هر جوابی',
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
                            AutoText(k, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: C.accent)),
                            const SizedBox(width: 4),
                            GestureDetector(onTap: () => setState(() => a.keywords.remove(k)), child: Icon(Icons.close_rounded, size: 15, color: C.accent)),
                          ]),
                        ),
                    ]),
                  ),
                _field(_keyword, 'یه کلمه بنویس و Enter بزن', onSubmit: (_) => _addKeyword()),
                STile(
                  icon: Icons.rule_rounded,
                  color: const Color(0xFF5856D6),
                  title: 'دقیقاً همین کلمه',
                  subtitle: a.match == 'exact' ? 'کل کامنت باید همین کلمه باشه' : 'کافیه کامنت این کلمه رو داشته باشه',
                  trailing: OiSwitch(value: a.match == 'exact'),
                  onTap: () => setState(() => a.match = a.match == 'exact' ? 'contains' : 'exact'),
                ),
              ],
            ],
          ),
        if (comment)
          SGroup(
            header: 'جواب عمومی زیر کامنت',
            footer: 'اگه چند تا بنویسی، هر بار یکی‌شون تصادفی می‌ره تا طبیعی‌تر باشه. خالی بذاری، جواب عمومی نمی‌ره.',
            children: [
              for (var i = 0; i < _replies.length; i++)
                _field(_replies[i], 'مثلاً «دایرکتت رو چک کن 💌»', max: 300, onRemove: _replies.length > 1 ? () => setState(() => _replies.removeAt(i).dispose()) : null),
              if (_replies.length < 6) _addRow('یه جواب دیگه', () => setState(() => _replies.add(TextEditingController()))),
            ],
          ),
        SGroup(
          header: 'دایرکت',
          footer: 'هر کس فقط تا ۷ روز بعد از کامنتش می‌تونه دایرکت بگیره (قانون اینستاگرام).',
          children: [
            for (var i = 0; i < _dms.length; i++)
              _field(_dms[i], 'متن دایرکت', lines: 3, max: 900, onRemove: _dms.length > 1 ? () => setState(() => _dms.removeAt(i).dispose()) : null),
            if (_dms.length < 6) _addRow('یه نسخه‌ی دیگه از دایرکت', () => setState(() => _dms.add(TextEditingController()))),
            STile(icon: Icons.badge_outlined, color: const Color(0xFF30B0C7), title: 'گذاشتن اسم مخاطب تو دایرکت', subtitle: 'مثلاً «سلام سارا»', onTap: () => _insertName(_dms.last)),
          ],
        ),
        SGroup(header: 'دکمه‌ی لینک (اختیاری)', children: [
          _field(_btnTitle, 'متن دکمه (مثلاً «خرید»)', max: 20),
          _field(_btnUrl, 'https://…', ltr: true),
        ]),
        SGroup(header: 'عکس همراه دایرکت (اختیاری)', children: [
          if (a.imageUrl.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
              child: Row(children: [
                NetThumb(url: a.imageUrl, size: 56, radius: 12),
                const Spacer(),
                TextButton(onPressed: () => setState(() => a.imageUrl = ''), child: AutoText('برداشتن', style: TextStyle(color: C.red))),
              ]),
            ),
          STile(
            icon: Icons.photo_rounded,
            color: const Color(0xFF34AADC),
            title: _uploading ? 'در حال آپلود…' : (a.imageUrl.isEmpty ? 'انتخاب عکس' : 'عوض کردن عکس'),
            onTap: _uploading ? null : _pickImage,
          ),
        ]),
        SGroup(header: 'تنظیمات', children: [
          SSwitch(
            icon: Icons.looks_one_rounded,
            color: const Color(0xFF007AFF),
            title: 'به هر نفر فقط یه بار',
            subtitle: 'کامنت دوباره، دایرکت دوباره نمی‌گیره',
            value: !a.everyComment,
            onChanged: (v) => setState(() => a.everyComment = !v),
          ),
          if (comment)
            SSwitch(
              icon: Icons.favorite_rounded,
              color: const Color(0xFFFF2D55),
              title: 'لایک کامنت',
              value: a.likeComment,
              onChanged: (v) => setState(() => a.likeComment = v),
            ),
          SSwitch(
            icon: Icons.person_add_alt_1_rounded,
            color: Channel.ig.color,
            title: 'فالوی اجباری',
            subtitle: 'تا پیجت رو فالو نکنه، دایرکت اصلی براش نمی‌ره؛ اول یه پیام «اول فالو کن» می‌گیره',
            value: a.followersOnly,
            onChanged: (v) => setState(() => a.followersOnly = v),
          ),
          if (a.followersOnly) _field(_gate, 'پیام «اول فالو کن» (مثلاً: «اول پیج رو فالو کن، بعد دوباره کامنت بذار 🌸»)', lines: 2, max: 640),
          STile(
            icon: Icons.event_rounded,
            color: const Color(0xFFFF9500),
            title: 'تاریخ پایان',
            value: a.endsAt == null ? 'همیشه' : jalaliLabel(a.endsAt!),
            onTap: _pickEnd,
            trailing: a.endsAt == null ? null : GestureDetector(onTap: () => setState(() => a.endsAt = null), child: Icon(Icons.close_rounded, size: 18, color: C.sub3)),
          ),
        ]),
        const SizedBox(height: 20),
        PrimaryButton(label: _saving ? 'در حال ذخیره…' : 'ذخیره', color: Channel.ig.color, onTap: _saving ? () {} : _save),
        if (!isNew) ...[
          const SizedBox(height: 8),
          Center(child: TextButton(onPressed: _delete, child: AutoText('حذف قانون', style: TextStyle(color: C.red, fontSize: 15)))),
        ],
      ],
    );
  }

  Widget _bigStat(String label, int n) => Expanded(
        child: Column(children: [
          Text(faDigits('$n'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: C.ink)),
          const SizedBox(height: 2),
          AutoText(label, style: TextStyle(fontSize: 11.5, color: C.sub)),
        ]),
      );
}

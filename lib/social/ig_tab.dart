import '../ai/privacy.dart';
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../data.dart';
import '../server.dart';
import '../theme.dart';
import '../widgets.dart';
import '../screens/chat_screen.dart';
import '../screens/orders_screen.dart';
import 'ig_studio.dart';
import 'insights.dart';
import 'page_manager.dart';
import 'my_page.dart';
import 'post_composer.dart';
import 'social_api.dart';
import 'social_widgets.dart';

/// The Instagram tab of the inbox: Direct · Comments · Analytics under one
/// quiet underline switch, your stories on top of Direct, and a small
/// «مدیریت پیج» button floating just above the bottom bar.
class InstagramTab extends StatefulWidget {
  const InstagramTab({super.key, required this.dms});

  /// The normal chat list (Instagram DMs), given the room to keep free at the
  /// bottom and rows to show above the chats.
  final Widget Function(double bottomPadding, List<Widget> head) dms;

  @override
  State<InstagramTab> createState() => _InstagramTabState();
}

class _InstagramTabState extends State<InstagramTab> {
  int _section = 0;
  bool _pill = true;

  /// The floating button steps aside while you scroll down, and comes back on the way up.
  /// Scrolling down the list tucks «مدیریت پیج» away; scrolling back up (or reaching the top) brings it back.
  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    var show = false, hide = false;
    if (n is ScrollUpdateNotification) {
      final d = n.scrollDelta ?? 0;
      if (d > 3 && n.metrics.pixels > 40) hide = true;
      if (d < -3 || n.metrics.pixels <= 40) show = true;
    } else if (n is UserScrollNotification) {
      show = n.direction == ScrollDirection.forward || n.metrics.pixels <= 40;
      hide = n.direction == ScrollDirection.reverse && n.metrics.pixels > 40;
    }
    if (show && !_pill) setState(() => _pill = true);
    if (hide && _pill) setState(() => _pill = false);
    return false;
  }

  final _stackKey = GlobalKey();
  double? _pillBottom;

  /// Where the tab bar's top edge is, measured from this view's own bottom edge
  /// (the view may already stop above the home indicator), so the button sits
  /// right on top of the bar on every phone.
  void _measure() {
    final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !mounted) return;
    final view = View.of(context);
    final screenH = view.physicalSize.height / view.devicePixelRatio;
    final inset = view.viewPadding.bottom / view.devicePixelRatio;
    final barTop = screenH - ((inset > 8 ? inset : 8.0) + 2 + 60);
    final myBottom = box.localToGlobal(Offset(0, box.size.height)).dy;
    final b = (myBottom - barTop + 10).clamp(10.0, 400.0);
    if (_pillBottom == null || (_pillBottom! - b).abs() > 0.5) setState(() => _pillBottom = b);
  }

  @override
  Widget build(BuildContext context) {
    // the tab bar: its height + the space under it (see GlassTabBar)
    // personal: chats and comments; the page's sales tools (insights, «مدیریت پیج») are a shop's
    final me = context.store.settings.personal;
    if (me && _section == 2) _section = 0;
    final safe = MediaQuery.paddingOf(context).bottom;
    final double bottomBar = (safe > 8 ? safe : 8.0) + 2 + 60;
    final room = bottomBar + 56;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    return Stack(key: _stackKey, children: [
      NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Column(children: [
          UnderlineTabs(
            items: [context.tr('دایرکت‌ها', 'Messages'), context.tr('کامنت‌ها', 'Comments'), if (!me) context.tr('آنالیز پیج', 'Insights')],
            index: _section,
            onChanged: (i) {
              HapticFeedback.selectionClick();
              setState(() {
                _section = i;
                _pill = true;
              });
            },
          ),
          Expanded(
            child: IndexedStack(index: _section, children: [
              widget.dms(room, const [StoriesStrip()]),
              CommentsView(bottomPadding: room, active: _section == 1),
              if (!me) InsightsView(bottomPadding: room, active: _section == 2),
            ]),
          ),
        ]),
      ),
      // «مدیریت پیج», just above the bottom bar
      if (!me) PositionedDirectional(
        start: 0,
        end: 0,
        bottom: _pillBottom ?? bottomBar + 8,
        child: IgnorePointer(
          ignoring: !_pill,
          child: AnimatedSlide(
            offset: _pill ? Offset.zero : const Offset(0, 0.6),
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: _pill ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: Center(
                child: Tap(
                  scale: 0.95,
                  label: context.tr('مدیریت پیج', 'Manage page'),
                  onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const MyPageScreen())),
                  // solid, with a shadow: the chat under it doesn't show through the words
                  child: Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: C.accent,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 14, offset: Offset(0, 4))],
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 15),
                      const SizedBox(width: 6),
                      AutoText(context.tr('مدیریت پیج', 'Manage page'), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: -0.1)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// Shortcuts above the Instagram chats (Instagram doesn't let apps read notes or
/// other people's stories): new story, your live stories, new post, find a page,
/// mentions, scheduled posts, a quick smart-DM rule.
class StoriesStrip extends StatefulWidget {
  const StoriesStrip({super.key});

  /// Shared between rebuilds (the list rebuilds often).
  static SocialMediaList? cache;
  static int scheduled = 0;
  static DateTime _at = DateTime(2000);

  /// After posting: fetch again next time.
  static void reset() => _at = DateTime(2000);

  @override
  State<StoriesStrip> createState() => _StoriesStripState();
}

class _StoriesStripState extends State<StoriesStrip> {
  @override
  void initState() {
    super.initState();
    if (DateTime.now().difference(StoriesStrip._at).inMinutes >= 3) _load();
  }

  Future<void> _load() async {
    StoriesStrip._at = DateTime.now();
    try {
      final m = await SocialApi.media();
      StoriesStrip.cache = m;
      if (mounted) setState(() {});
    } catch (_) {}
    try {
      final s = await SocialApi.scheduled();
      StoriesStrip.scheduled = s.length;
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _go(Widget page) async {
    await Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => page));
    if (mounted && DateTime.now().difference(StoriesStrip._at).inSeconds > 20) unawaited(_load());
  }

  Widget _circle({required Widget child, required String label, required VoidCallback onTap, bool ring = false, int? badge}) => Tap(
        scale: 0.93,
        onTap: onTap,
        child: SizedBox(
          width: 70,
          child: Column(children: [
            Stack(clipBehavior: Clip.none, children: [
              Container(
                width: 62,
                height: 62,
                padding: EdgeInsets.all(ring ? 2.2 : 0),
                decoration: ring ? const BoxDecoration(shape: BoxShape.circle, gradient: igGradient) : null,
                child: Container(
                  padding: EdgeInsets.all(ring ? 2.2 : 0),
                  decoration: BoxDecoration(color: C.bg, shape: BoxShape.circle),
                  child: ClipOval(child: child),
                ),
              ),
              if (badge != null && badge > 0)
                PositionedDirectional(
                  top: -2,
                  end: -2,
                  child: Container(
                    height: 20,
                    constraints: const BoxConstraints(minWidth: 20),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(10), border: Border.all(color: C.bg, width: 2)),
                    child: Text(faDigits('$badge'), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ),
            ]),
            const SizedBox(height: 5),
            AutoText(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: C.text2, letterSpacing: -0.1)),
          ]),
        ),
      );

  Widget _icon(IconData i, {bool plus = false}) => Container(
        color: C.field,
        child: Stack(alignment: Alignment.center, children: [
          Icon(i, size: 25, color: C.ink),
          if (plus)
            PositionedDirectional(
              bottom: 9,
              end: 9,
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(color: igBlue, shape: BoxShape.circle, border: Border.all(color: C.field, width: 2)),
                child: const Icon(Icons.add_rounded, size: 12, color: Colors.white),
              ),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final stories = StoriesStrip.cache?.stories ?? const <SocialMedia>[];
    return SizedBox(
      height: 96,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        children: [
          _circle(label: context.tr('استوری جدید', 'New story'), onTap: () => _go(const StoryStudioScreen()), child: _icon(Icons.photo_camera_outlined, plus: true)),
          for (final st in stories)
            _circle(
              ring: true,
              label: st.at == null ? context.tr('استوری', 'Story') : listTime(st.at!, context.isFa),
              onTap: () => showStoryInsights(context, st),
              child: NetThumb(url: st.thumb, size: 54, circle: true),
            ),
          _circle(label: context.tr('پست جدید', 'New post'), onTap: () => _go(const PostComposerScreen()), child: _icon(Icons.add_box_outlined)),
          _circle(label: context.tr('جستجوی پیج', 'Find page'), onTap: () => _go(const PageSearchScreen()), child: _icon(Icons.person_search_outlined)),
          _circle(label: context.tr('منشن‌ها', 'Mentions'), onTap: () => _go(const IgTagsScreen()), child: _icon(Icons.alternate_email_rounded)),
          if (StoriesStrip.scheduled > 0)
            _circle(label: context.tr('زمان‌بندی‌ها', 'Scheduled'), badge: StoriesStrip.scheduled, onTap: () => _go(const PageManagerScreen()), child: _icon(Icons.schedule_rounded)),
          // 19-12: one place for every smart DM (all posts, one post / reel, the next one, stories)
          if (!context.store.settings.personal) _circle(label: context.tr('دایرکت هوشمند', 'Auto-DM'), onTap: () => _go(const PageManagerScreen()), child: _icon(Icons.bolt_rounded)),
        ],
      ),
    );
  }
}

// ───────────────────────── Comments ─────────────────────────

class CommentsView extends StatefulWidget {
  const CommentsView({super.key, required this.bottomPadding, required this.active});

  final double bottomPadding;
  final bool active;

  @override
  State<CommentsView> createState() => _CommentsViewState();
}

class _CommentsViewState extends State<CommentsView> {
  List<SocialComment>? _list;
  String? _error;
  int _filter = 0;
  Timer? _timer;
  final _hidden = <String>{};
  final _deleted = <String>{};

  @override
  void initState() {
    super.initState();
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(CommentsView old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _load();
    _timer?.cancel();
    if (widget.active) _timer = Timer.periodic(const Duration(seconds: 25), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet && _list == null) setState(() => _error = null);
    try {
      final l = await SocialApi.recentComments();
      if (mounted) {
        setState(() {
          _list = l;
          _error = null;
        });
      }
    } on ApiError catch (e) {
      if (mounted && !quiet) setState(() => _error = e.message);
    }
  }

  List<SocialComment> get _shown {
    final l = (_list ?? const <SocialComment>[]).where((c) => !_deleted.contains('${c.postId}/${c.id}')).toList();
    return switch (_filter) {
      1 => l.where((c) => c.kind == PostKind.post || c.kind == PostKind.ad).toList(),
      2 => l.where((c) => c.kind == PostKind.reel).toList(),
      3 => l.where((c) => c.kind == PostKind.story).toList(),
      _ => l,
    };
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final shown = _shown;
    return RefreshIndicator.adaptive(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(bottom: widget.bottomPadding),
        children: [
          FilterChips(items: [context.tr('همه', 'All'), context.tr('پست', 'Posts'), context.tr('ریلز', 'Reels'), context.tr('استوری', 'Stories')], index: _filter, onChanged: (i) => setState(() => _filter = i), color: Channel.ig.color),
          const SizedBox(height: 6),
          if (_error != null && list == null)
            SocialMessage(icon: Icons.cloud_off_rounded, title: tl('کامنت‌ها نیومدن', 'Comments didn’t load'), body: _error, action: tl('دوباره', 'Retry'), onAction: _load)
          else if (list == null)
            const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator.adaptive()))
          else if (shown.isEmpty)
            SocialMessage(
              icon: Icons.mode_comment_outlined,
              title: _filter == 3 ? context.tr('جواب یا منشن استوری نیومده', 'No story replies or mentions yet') : context.tr('کامنتی نیست', 'No comments'),
              body: context.tr('کامنت‌های تازه‌ی پست‌هات اینجا میان؛ همه‌ی کامنت‌های هر پست تو «مدیریت پیج» هست.', 'New comments on your posts show up here; every comment of each post is in Manage page.'),
            )
          else
            for (final c in shown)
              CommentCard(
                key: ValueKey('${c.postId}/${c.id}'),
                comment: c,
                hidden: _hidden.contains('${c.postId}/${c.id}') || c.hidden,
                onHidden: (h) => setState(() => h ? _hidden.add('${c.postId}/${c.id}') : _hidden.remove('${c.postId}/${c.id}')),
                onDeleted: () => setState(() => _deleted.add('${c.postId}/${c.id}')),
              ),
        ],
      ),
    );
  }
}

/// One comment with where it came from and what you can do with it.
class CommentCard extends StatelessWidget {
  const CommentCard({super.key, required this.comment, required this.hidden, required this.onHidden, required this.onDeleted, this.showPost = true});

  final SocialComment comment;
  final bool hidden;
  final ValueChanged<bool> onHidden;
  final VoidCallback onDeleted;
  final bool showPost;

  Future<void> _reply(BuildContext context, {required bool private}) async {
    final c = comment;
    final text = await showReplySheet(context, to: c.who, private: private);
    if (text == null || !context.mounted) return;
    try {
      await SocialApi.replyComment(c.postId, c.id, text, private: private);
      c.mine.add(text);
      onHidden(hidden); // redraw with the reply under the comment
      if (context.mounted) showHint(context, private ? tl('دایرکت رفت ✓', 'DM sent ✓') : tl('جواب ثبت شد ✓', 'Reply posted ✓'));
    } on ApiError catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  Future<void> _hide(BuildContext context) async {
    try {
      await SocialApi.hideComment(comment.postId, comment.id, !hidden);
      onHidden(!hidden);
    } on ApiError catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  Future<void> _delete(BuildContext context) async {
    final yes = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(tl('حذف کامنت؟', 'Delete comment?')),
        content: AutoText(tl('از روی پست تو اینستاگرام پاک می‌شه و برنمی‌گرده.', 'It’s removed from the post on Instagram and can’t be undone.')),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: AutoText(tl('انصراف', 'Cancel'))),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, true), child: AutoText(tl('حذف', 'Delete'))),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
    try {
      await SocialApi.deleteComment(comment.postId, comment.id);
      onDeleted();
    } on ApiError catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  void _order(BuildContext context) {
    final store = context.store;
    final c = comment;
    // a story reply is already a DM conversation; a commenter becomes a customer by username
    final id = c.conv != null ? 'ig:${c.conv}' : 'ig:u:${c.user.isEmpty ? c.id : c.user}';
    final name = c.name.isNotEmpty ? c.name : (c.user.isNotEmpty ? c.user : tl('کاربر اینستاگرام', 'Instagram user'));
    final cust = store.ensureCustomer(id, name, nameEn: name);
    showCreateOrderSheet(context, cust.id).then((o) {
      if (o != null && context.mounted) showHint(context, tl('سفارش ثبت شد ✓', 'Order saved ✓'));
    });
  }

  void _openDm(BuildContext context) {
    final conv = context.store.conversation('ig:${comment.conv}');
    if (conv == null) {
      toast(context, tl('گفتگو هنوز همگام نشده؛ چند ثانیه دیگه', 'The chat isn’t synced yet — try again in a few seconds'));
      return;
    }
    Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => ChatScreen(conversationId: conv.id)));
  }

  @override
  Widget build(BuildContext context) {
    final c = comment;
    final fa = context.isFa;
    Widget act(IconData icon, String label, VoidCallback onTap, {Color? color}) => Tap(
          scale: 0.94,
          onTap: onTap,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(color: (color ?? C.accent).withAlpha(C.dark ? 46 : 20), borderRadius: BorderRadius.circular(16)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 15, color: color ?? C.accent),
              const SizedBox(width: 5),
              AutoText(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color ?? C.accent)),
            ]),
          ),
        );
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: squircle(color: C.card, radius: 20, side: BorderSide(color: C.line, width: 0.7)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          NetThumb(url: c.picture, size: 36, circle: true, fallback: Icon(Icons.person_rounded, size: 20, color: C.sub3)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(c.who,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: c.user.isNotEmpty ? TextDirection.ltr : null,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink)),
                ),
                const SizedBox(width: 6),
                AutoText(listTime(c.at, fa), style: TextStyle(fontSize: 12, color: C.sub)),
              ]),
              const SizedBox(height: 3),
              Opacity(
                opacity: hidden ? 0.45 : 1,
                child: AutoText(c.text.isEmpty ? (c.mention ? tl('تو استوریش ازت اسم برد', 'Mentioned you in their story') : '—') : c.text, style: TextStyle(fontSize: 15, color: C.text2, height: 1.5)),
              ),
              if (hidden)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: AutoText(tl('مخفی‌شده (فقط خودش و تو می‌بینید)', 'Hidden (only you and they can see it)'), style: TextStyle(fontSize: 12, color: C.sub)),
                ),
              for (final r in c.mine)
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 6, start: 8),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.subdirectory_arrow_left_rounded, size: 15, color: C.sub3),
                    const SizedBox(width: 4),
                    Expanded(child: AutoText(r, style: TextStyle(fontSize: 14, color: C.sub2, height: 1.45))),
                  ]),
                ),
            ]),
          ),
          if (showPost) ...[
            const SizedBox(width: 10),
            Tap(
              onTap: c.isStoryDm || c.postId.isEmpty
                  ? null
                  : () => Navigator.of(context).push(CupertinoPageRoute<void>(
                      builder: (_) => PostCommentsScreen(postId: c.postId, thumb: c.thumb, kind: c.kind, permalink: c.permalink, caption: c.caption))),
              child: Column(children: [
                NetThumb(
                  url: c.thumb,
                  size: 46,
                  radius: 11,
                  fallback: Icon(SourceBadge.look(c.kind).$2, size: 20, color: C.sub3),
                ),
              ]),
            ),
          ],
        ]),
        const SizedBox(height: 10),
        Row(children: [
          SourceBadge(kind: c.kind, mention: c.mention),
          if (c.isReply) ...[
            const SizedBox(width: 6),
            Pill(text: context.tr('جواب به کامنت', 'Comment reply'), bg: C.chip, ink: C.sub2, size: 10.5),
          ],
        ]),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            if (c.isStoryDm) ...[
              act(Icons.send_rounded, context.tr('جواب در دایرکت', 'Reply in DM'), () => _openDm(context)),
            ] else ...[
              act(Icons.reply_rounded, context.tr('جواب عمومی', 'Public reply'), () => _reply(context, private: false)),
              const SizedBox(width: 6),
              act(Icons.send_rounded, context.tr('دایرکت', 'DM'), () => _reply(context, private: true)),
              const SizedBox(width: 6),
              act(hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded, hidden ? context.tr('نمایش', 'Show') : context.tr('مخفی', 'Hide'), () => _hide(context), color: C.sub2),
              const SizedBox(width: 6),
              act(Icons.delete_outline_rounded, context.tr('حذف', 'Delete'), () => _delete(context), color: C.red),
            ],
            const SizedBox(width: 6),
            act(Icons.receipt_long_rounded, context.tr('ثبت سفارش', 'New order'), () => _order(context), color: const Color(0xFF17A05D)),
          ]),
        ),
      ]),
    );
  }
}

/// Bottom sheet to write a public reply or a private DM to a comment.
Future<String?> showReplySheet(BuildContext context, {required String to, required bool private}) {
  final store = context.store;
  final ctrl = TextEditingController();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.card,
    shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText(private ? tl('دایرکت به $to', 'DM to $to') : tl('جواب به $to', 'Reply to $to'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.ink)),
            const SizedBox(height: 4),
            AutoText(
              private ? tl('اینستاگرام برای هر کامنت فقط یه دایرکت اجازه می‌ده (تا ۷ روز بعد از کامنت).', 'Instagram allows one DM per comment (up to 7 days after the comment).') : tl('زیر همون پست، جلوی همه نشون داده می‌شه.', 'Shown publicly under the same post.'),
              style: TextStyle(fontSize: 13, color: C.sub, height: 1.5),
            ),
            if (store.readyReplies.isNotEmpty) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 32,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final q in store.readyReplies)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: Tap(
                        onTap: () => ctrl.text = q.text,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          alignment: Alignment.center,
                          decoration: squircle(color: C.chip, radius: 16),
                          child: AutoText(q.shortcut.isNotEmpty ? q.shortcut : q.text, maxLines: 1, style: TextStyle(fontSize: 13, color: C.text2)),
                        ),
                      ),
                    ),
                ]),
              ),
            ],
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: squircle(color: C.field, radius: 16),
              child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
                controller: ctrl,
                autofocus: true,
                minLines: 2,
                maxLines: 6,
                style: TextStyle(fontSize: 16, color: C.ink, height: 1.5),
                decoration: InputDecoration(border: InputBorder.none, hintText: hintOf(tl('متن…', 'Text…')), hintStyle: TextStyle(color: C.sub)),
              )),
            ),
            const SizedBox(height: 12),
            PrimaryButton(
              label: private ? tl('فرستادن دایرکت', 'Send DM') : tl('ثبت جواب', 'Post reply'),
              color: Channel.ig.color,
              onTap: () {
                final t = ctrl.text.trim();
                if (t.isNotEmpty) Navigator.pop(ctx, t);
              },
            ),
          ]),
        ),
      ),
    ),
  );
}

/// Every comment of one post (with replies), opened from a comment or the page grid.
class PostCommentsScreen extends StatefulWidget {
  const PostCommentsScreen({super.key, required this.postId, this.thumb, this.kind = PostKind.post, this.permalink, this.caption = ''});

  final String postId;
  final String? thumb;
  final PostKind kind;
  final String? permalink;
  final String caption;

  @override
  State<PostCommentsScreen> createState() => _PostCommentsScreenState();
}

class _PostCommentsScreenState extends State<PostCommentsScreen> {
  List<SocialComment>? _list;
  String? _error;
  String? _thumb;
  String _caption = '';
  String? _link;
  final _hidden = <String>{};
  final _shown = <String>{};
  final _deleted = <String>{};

  @override
  void initState() {
    super.initState();
    _thumb = widget.thumb;
    _caption = widget.caption;
    _link = widget.permalink;
    _load();
  }

  Future<void> _load() async {
    try {
      final (l, post) = await SocialApi.postComments(widget.postId);
      if (!mounted) return;
      setState(() {
        _list = l;
        _error = null;
        if (post != null) {
          _thumb ??= post['thumb']?.toString();
          if (_caption.isEmpty) _caption = (post['caption'] ?? '').toString();
          _link ??= post['permalink']?.toString();
        }
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Widget _card(SocialComment c, {bool reply = false}) {
    final k = c.id;
    final hidden = (_hidden.contains(k) || c.hidden) && !_shown.contains(k);
    return Padding(
      padding: EdgeInsetsDirectional.only(start: reply ? 28 : 0),
      child: CommentCard(
        comment: c,
        hidden: hidden,
        showPost: false,
        onHidden: (h) => setState(() {
          if (h) {
            _hidden.add(k);
            _shown.remove(k);
          } else {
            _hidden.remove(k);
            _shown.add(k);
          }
        }),
        onDeleted: () => setState(() => _deleted.add(k)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final title = SourceBadge.look(widget.kind).$1;
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          BackHeader(
            title: tl('کامنت‌های $title', 'Comments · $title'),
            trailing: _link == null
                ? null
                : IconButton(
                    tooltip: tl('باز کردن تو اینستاگرام', 'Open in Instagram'),
                    icon: Icon(Icons.open_in_new_rounded, color: C.ink),
                    onPressed: () => launchUrl(Uri.parse(_link!), mode: LaunchMode.externalApplication),
                  ),
          ),
          Expanded(
            child: RefreshIndicator.adaptive(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(top: 4, bottom: 40),
                children: [
                  Container(
                    margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    padding: const EdgeInsets.all(12),
                    decoration: squircle(color: C.card, radius: 20),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      NetThumb(url: _thumb, size: 64, radius: 14),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SourceBadge(kind: widget.kind),
                          const SizedBox(height: 6),
                          AutoText(_caption.isEmpty ? tl('بدون کپشن', 'No caption') : _caption, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: C.text2, height: 1.5)),
                        ]),
                      ),
                    ]),
                  ),
                  if (!context.store.settings.personal) Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Tap(
                      onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(
                          builder: (_) => PostRulesScreen(post: SocialMedia(id: widget.postId, type: widget.kind == PostKind.reel ? 'reel' : 'post', thumb: _thumb, caption: _caption)))),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: squircle(color: C.accentSoft, radius: 16),
                        child: Row(children: [
                          Icon(Icons.auto_awesome_rounded, size: 19, color: C.accent),
                          const SizedBox(width: 10),
                          Expanded(child: AutoText(tl('دایرکت هوشمند برای این پست', 'Auto-DM for this post'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.accent))),
                          Icon(Icons.chevron_right_rounded, color: C.accent),
                        ]),
                      ),
                    ),
                  ),
                  if (_error != null && list == null)
                    SocialMessage(icon: Icons.cloud_off_rounded, title: context.tr('کامنت‌ها نیومدن', 'Comments didn’t load'), body: _error, action: context.tr('دوباره', 'Retry'), onAction: _load)
                  else if (list == null)
                    const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator.adaptive()))
                  else if (list.isEmpty)
                    SocialMessage(icon: Icons.mode_comment_outlined, title: tl('این پست کامنتی نداره', 'This post has no comments'))
                  else
                    for (final c in list.where((c) => !_deleted.contains(c.id))) ...[
                      _card(c),
                      for (final r in c.replies.where((r) => !_deleted.contains(r.id))) _card(r, reply: true),
                    ],
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

// ───────────────────────── Analytics ─────────────────────────

class InsightsView extends StatefulWidget {
  const InsightsView({super.key, required this.bottomPadding, required this.active});

  final double bottomPadding;
  final bool active;

  @override
  State<InsightsView> createState() => _InsightsViewState();
}

class _InsightsViewState extends State<InsightsView> {
  bool _ideasBusy = false;
  String? _ideasText;

  /// Five post ideas with ready captions, from this page's own numbers (AI, after the one-time OK).
  Future<void> _ideas(PageReport r) async {
    final store = context.store;
    if (store.settings.aiOff) {
      toast(context, tl('هوش مصنوعی رو از «حریم خصوصی» خاموش کردی', 'AI is off (Privacy)'));
      return;
    }
    if (!await AiPrivacy.ensure(fa: store.isFa) || !mounted) return;
    setState(() => _ideasBusy = true);
    try {
      final top = r.top.take(5).map((p) => '- ${p.kind}: «${p.title}» ❤️${p.likes} 💬${p.comments}${p.views > 0 ? ' ▶️${p.views}' : ''}').join('\n');
      final prompt = [
        'فروشگاه: ${store.settings.storeName} (${store.settings.shopType})',
        if (r.followers != null) 'فالوور: ${r.followers}',
        if (r.bestHour != null) 'بهترین ساعت انتشار: ${r.bestHour}',
        'ریلز: ${r.reelCount} · پست: ${r.postCount}',
        if (top.isNotEmpty) 'پست‌های پربازدید:\n$top',
        if (store.products.isNotEmpty) 'چند محصول: ${store.products.where((p) => p.active).take(8).map((p) => p.name).join('، ')}',
        '\n۵ ایده‌ی پست/ریلز/استوری برای هفته‌ی بعد بده که با همین آمار جور باشه. برای هر کدوم: نوع، ایده در یه خط، و یه کپشن آماده‌ی کوتاه با هشتگ مناسب. ساده و خودمونی.',
      ].join('\n');
      final j = await Server.call('POST', '/assistant/chat', body: {
        'task': 'write',
        'lang': store.isFa ? 'fa' : 'en',
        'mode': 'chat',
        'messages': [
          {'role': 'user', 'content': prompt},
        ],
      }, wait: const Duration(seconds: 60));
      final t = ((j['message'] as Map?)?['content'] ?? '').toString().trim();
      if (mounted) setState(() => _ideasText = t.isEmpty ? tl('جوابی نیومد؛ دوباره امتحان کن', 'No answer — try again') : t);
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, tl('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
    }
    if (mounted) setState(() => _ideasBusy = false);
  }

  PageReport? _r;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(InsightsView old) {
    super.didUpdateWidget(old);
    if (widget.active && _r == null && !_loading) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object?>([
        SocialApi.media(),
        SocialApi.insights().then<Map<String, dynamic>?>((v) => v, onError: (_) => null),
      ]);
      final r = PageReport.build(results[0] as SocialMediaList, results[1] as Map<String, dynamic>?);
      if (mounted) setState(() => _r = r);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _loading = false);
  }

  String _n(int? v) {
    if (v == null) return '—';
    if (v >= 1000000) return '${faDigits((v / 1000000).toStringAsFixed(1)).replaceAll('.', '٫')}M';
    if (v >= 10000) return '${faDigits((v / 1000).toStringAsFixed(1)).replaceAll('.', '٫')}K';
    return faDigits('$v');
  }

  Widget _stat(String label, int? v, {int? delta}) => Expanded(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          decoration: squircle(color: C.field, radius: 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AutoText(label, maxLines: 1, style: TextStyle(fontSize: 12, color: C.sub)),
            const SizedBox(height: 4),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Flexible(child: Text(_n(v), maxLines: 1, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink, letterSpacing: -0.3))),
              if (delta != null && delta != 0) ...[
                const SizedBox(width: 5),
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text('${delta > 0 ? '+' : '−'}${faDigits('${delta.abs()}')}',
                      textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: delta > 0 ? C.greenInk : C.red)),
                ),
              ],
            ]),
          ]),
        ),
      );

  Widget _section(String title, List<Widget> children, {String? footer}) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 6, bottom: 8),
            child: AutoText(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: C.ink)),
          ),
          ...children,
          if (footer != null)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 6, 0),
              child: AutoText(footer, style: TextStyle(fontSize: 12, color: C.sub, height: 1.5)),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final r = _r;
    if (r == null) {
      return ListView(padding: EdgeInsets.only(bottom: widget.bottomPadding), children: [
        if (_error != null)
          SocialMessage(icon: Icons.insights_rounded, title: tl('آمار نیومد', 'Insights didn’t load'), body: _error, action: tl('دوباره', 'Retry'), onAction: _load)
        else
          const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator.adaptive())),
      ]);
    }
    final fa = context.isFa;
    return RefreshIndicator.adaptive(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(bottom: widget.bottomPadding),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
            child: Column(children: [
              Row(children: [
                _stat(context.tr('فالوور', 'Followers'), r.followers, delta: r.followerDelta),
                const SizedBox(width: 8),
                _stat(context.tr('بازدید ۳۰ روز', 'Reach · 30 days'), r.reach ?? r.views),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                _stat(context.tr('بازدید پروفایل', 'Profile views'), r.profileViews),
                const SizedBox(width: 8),
                _stat(context.tr('پست ۳۰ روز', 'Posts · 30 days'), r.posts30),
              ]),
            ]),
          ),
          if ((r.followers ?? 100) < 100)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
              child: AutoText(tl('اینستاگرام بعضی آمارها (مثل بازدید و بهترین زمان) رو از ۱۰۰ فالوور به بالا می‌ده.', 'Instagram gives some insights (like reach and best time) only from 100 followers up.'), style: TextStyle(fontSize: 13, color: C.sub, height: 1.5)),
            ),
          if (r.top.isNotEmpty)
            _section(tl('بهترین پست‌ها', 'Top posts'), [
              Container(
                decoration: squircle(color: C.field, radius: 20),
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  for (var i = 0; i < r.top.length; i++) ...[
                    Tap(
                      onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(
                          builder: (_) => PostCommentsScreen(postId: r.top[i].id, thumb: r.top[i].thumb, kind: r.top[i].kind, permalink: r.top[i].permalink, caption: r.top[i].caption))),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(children: [
                          AutoText(faDigits('${i + 1}'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: C.sub3)),
                          const SizedBox(width: 10),
                          NetThumb(url: r.top[i].thumb, size: 48, radius: 12),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              AutoText(r.top[i].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink)),
                              const SizedBox(height: 3),
                              AutoText(
                                '❤️ ${faDigits('${r.top[i].likes}')}   💬 ${faDigits('${r.top[i].comments}')}${r.top[i].views > 0 ? '   ▶️ ${_n(r.top[i].views)}' : ''}',
                                style: TextStyle(fontSize: 13, color: C.sub),
                              ),
                            ]),
                          ),
                          SourceBadge(kind: r.top[i].kind),
                        ]),
                      ),
                    ),
                    if (i < r.top.length - 1) Divider(height: 0.5, thickness: 0.5, indent: 12, endIndent: 12, color: C.line2),
                  ],
                ]),
              ),
            ]),
          if (r.bestHour != null || r.reelCount + r.postCount > 0)
            _section(tl('بهترین زمان و نوع محتوا', 'Best time and content type'), [
              Row(children: [
                Expanded(
                  child: _infoTile(Icons.schedule_rounded, tl('بهترین زمان', 'Best time'),
                      r.bestHour == null ? tl('داده کمه', 'Not enough data') : '${r.bestDay == null ? '' : '${PageReport.dayFa(r.bestDay!)} '}ساعت ${faDigits('${r.bestHour}')}'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _infoTile(Icons.movie_outlined, tl('ریلز / پست', 'Reels / posts'), '${faDigits('${r.reelCount}')} / ${faDigits('${r.postCount}')}'),
                ),
              ]),
            ]),
          _section(
            tl('پیشنهاد برای رشد', 'Growth tips'),
            [
              for (final t in r.tips)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(14),
                  decoration: squircle(color: C.field, radius: 18),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: squircle(color: C.bg, radius: 10),
                      child: Icon(_tipIcon(t.emoji), size: 17, color: C.ink),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        AutoText(t.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: C.ink)),
                        const SizedBox(height: 3),
                        AutoText(t.body, style: TextStyle(fontSize: 14, color: C.text2, height: 1.6)),
                      ]),
                    ),
                  ]),
                ),
            ],
            footer: tl('این پیشنهادها از آمار و پست‌های خود پیجت حساب شدن.', 'These tips come from your own page’s numbers and posts.'),
          ),
          _section(tl('برنامه‌ی ۷ روز آینده', 'Plan for the next 7 days'), [
            Container(
              decoration: squircle(color: C.field, radius: 20),
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                for (var i = 0; i < r.plan.length; i++) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    child: Row(children: [
                      SizedBox(
                        width: 74,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          AutoText(PageReport.dayFa(r.plan[i].day.weekday), maxLines: 1, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.ink)),
                          AutoText(fa ? jalaliLabel(r.plan[i].day) : englishDayLabel(r.plan[i].day), maxLines: 1, style: TextStyle(fontSize: 12, color: C.sub)),
                        ]),
                      ),
                      Container(
                        width: 52,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        decoration: BoxDecoration(
                          color: (r.plan[i].type == 'استوری' ? const Color(0xFFE1306C) : r.plan[i].type == 'ریلز' ? const Color(0xFF8E44EC) : const Color(0xFF2271C3)).withAlpha(C.dark ? 60 : 26),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: AutoText(context.tr(r.plan[i].type, switch (r.plan[i].type) { 'استوری' => 'Story', 'ریلز' => 'Reel', _ => 'Post' }), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: C.ink)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: AutoText(r.plan[i].idea, style: TextStyle(fontSize: 13, color: C.text2, height: 1.45))),
                      AutoText(faDigits('${r.plan[i].hour}:۰۰'), style: TextStyle(fontSize: 13, color: C.sub)),
                    ]),
                  ),
                  if (i < r.plan.length - 1) Divider(height: 0.5, thickness: 0.5, indent: 14, endIndent: 14, color: C.line2),
                ],
              ]),
            ),
          ]),
          _section(tl('ایده‌ی پست با هوش مصنوعی', 'AI post ideas'), [
            Tap(
              scale: 0.99,
              onTap: _ideasBusy ? null : () => _ideas(r),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: squircle(color: C.field, radius: 18),
                child: Row(children: [
                  Icon(Icons.auto_awesome_rounded, color: C.accent),
                  const SizedBox(width: 10),
                  Expanded(child: AutoText(tl('متن کپشن و ایده‌ی پست بر اساس همین آمار', 'Captions and post ideas from these numbers'), style: TextStyle(fontSize: 14, color: C.text2))),
                  _ideasBusy ? const CupertinoActivityIndicator() : Pill(text: tl('بساز', 'Make'), bg: C.accentSoft, ink: C.accent),
                ]),
              ),
            ),
            if (_ideasText != null)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(14),
                decoration: squircle(color: C.field, radius: 18),
                child: SelectableText(_ideasText!, textDirection: dirOf(_ideasText!), style: TextStyle(fontSize: 14, color: C.ink, height: 1.7)),
              ),
          ]),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  static IconData _tipIcon(String e) => switch (e) {
        '🎬' => Icons.movie_outlined,
        '🖼' => Icons.photo_library_outlined,
        '⚖️' => Icons.balance_rounded,
        '⏰' => Icons.schedule_rounded,
        '📅' => Icons.calendar_month_outlined,
        '✍️' => Icons.edit_note_rounded,
        '💬' => Icons.chat_bubble_outline_rounded,
        '#️⃣' => Icons.tag_rounded,
        '🤖' => Icons.auto_awesome_outlined,
        _ => Icons.insights_rounded,
      };

  Widget _infoTile(IconData icon, String label, String value) => Container(
        padding: const EdgeInsets.all(12),
        decoration: squircle(color: C.field, radius: 18),
        child: Row(children: [
          Icon(icon, size: 20, color: Channel.ig.color),
          const SizedBox(width: 9),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(label, style: TextStyle(fontSize: 12, color: C.sub)),
              const SizedBox(height: 2),
              AutoText(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: C.ink)),
            ]),
          ),
        ]),
      );
}

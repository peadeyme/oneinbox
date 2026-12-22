import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../app_state.dart';
import '../assistant/companion.dart';
import '../inzo_chat.dart';
import '../theme.dart';
import '../widgets.dart';
import 'splash_screen.dart' show InzoMark;
import 'subscription_screen.dart';

/// Opens a link from the Inzo team: inzo://assistant | studio | settings |
/// subscription inside the app, anything else (Instagram…) outside it.
Future<void> openInzoLink(BuildContext context, String link, {NavigatorState? navigator}) async {
  final u = Uri.tryParse(link);
  if (u == null) return;
  if (u.scheme == 'inzo') {
    final where = u.host.isNotEmpty ? u.host : u.path.replaceAll('/', '');
    final nav = navigator ?? Navigator.of(context);
    switch (where) {
      case 'assistant':
        nav.popUntil((r) => r.isFirst);
        Companion.openAssistant?.call();
      case 'subscription':
        nav.push(CupertinoPageRoute<void>(builder: (_) => SubscriptionScreen()));
      case 'studio' || 'settings' || 'contacts' || 'chats':
        nav.popUntil((r) => r.isFirst);
        Companion.goTab?.call(where);
    }
    return;
  }
  // Instagram's own app opens an instagram.com link when it's installed
  final ok = await launchUrl(u, mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) toast(context, context.tr('صفحه باز نشد', 'Could not open the page'));
}

/// INZO's round logo, with a ring while there's a story you haven't seen.
class InzoAvatar extends StatelessWidget {
  const InzoAvatar({super.key, this.size = 46, this.onStories});

  final double size;

  /// Tapping a ringed avatar plays the stories.
  final VoidCallback? onStories;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Inzo.I,
      builder: (context, _) {
        final ring = Inzo.I.newStories;
        final any = Inzo.I.stories.isNotEmpty;
        // the brand's purple with a white mark: stands out in light and dark
        final logo = Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7C5CFF), Color(0xFF5A3FE0)]),
          ),
          alignment: Alignment.center,
          child: InzoMark(size: size * 0.6, mono: Colors.white),
        );
        final ringed = Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(any ? (ring ? 2.6 : 1.4) : 0),
          decoration: any
              ? BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: ring ? const SweepGradient(colors: [Color(0xFF7C5CFF), Color(0xFFE84393), Color(0xFFFFB347), Color(0xFF7C5CFF)]) : null,
                  color: ring ? null : C.sub3,
                )
              : null,
          child: Container(
            padding: EdgeInsets.all(any ? 2 : 0),
            decoration: BoxDecoration(color: C.bg, shape: BoxShape.circle),
            child: ClipOval(child: FittedBox(child: logo)),
          ),
        );
        if (!any || onStories == null) return ringed;
        return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onStories, child: ringed);
      },
    );
  }
}

/// «INZO ✓» — the name, in capitals, with the verified mark.
class InzoName extends StatelessWidget {
  const InzoName({super.key, this.size = 15, this.bold = true});
  final double size;
  final bool bold;

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('INZO', style: TextStyle(fontSize: size, fontWeight: bold ? FontWeight.w800 : FontWeight.w700, color: C.ink, letterSpacing: 1.2)),
          const SizedBox(width: 4),
          Icon(Icons.verified_rounded, size: size + 1, color: C.accent),
        ]),
      );
}

void openInzoStories(BuildContext context, {int start = -1}) {
  final list = Inzo.I.stories;
  if (list.isEmpty) return;
  // from the first one you haven't seen
  final i = start >= 0 ? start : list.indexWhere((s) => !s.seen).clamp(0, list.length - 1);
  Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
    opaque: false,
    transitionDuration: const Duration(milliseconds: 240),
    reverseTransitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (_, __, ___) => StoryViewer(start: i),
    transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(a), child: child)),
  ));
}

void openInzoChat(BuildContext context) {
  Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const InzoChatScreen()));
}

/// The row in the All tab (looks like any chat).
class InzoRow extends StatelessWidget {
  const InzoRow({super.key});

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    return AnimatedBuilder(
      animation: Inzo.I,
      builder: (context, _) {
        final last = Inzo.I.last;
        final unread = Inzo.I.unread;
        final preview = last == null
            ? (Inzo.I.newStories ? context.tr('استوری تازه 👀', 'New story 👀') : context.tr('خبرها و قابلیت‌های تازه‌ی اینزو', 'News and new features from Inzo'))
            : [if (last.mine) context.tr('شما: ', 'You: '), if (last.image != null && last.text.isEmpty) context.tr('عکس', 'Photo'), (last.title != null ? '${last.title} — ' : ''), last.text]
                .join()
                .replaceAll('\n', ' ');
        return Tap(
          scale: 0.99,
          onTap: () => openInzoChat(context),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 12),
            child: Row(children: [
              InzoAvatar(size: 46, onStories: () => openInzoStories(context)),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  height: 58,
                  padding: const EdgeInsetsDirectional.only(end: 14),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.rowLine, width: 0.5))),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      const InzoName(),
                      if (Inzo.I.muted) ...[const SizedBox(width: 4), Icon(Icons.volume_off_rounded, size: 13, color: C.sub3)],
                      const Spacer(),
                      AutoText(listTime(Inzo.I.lastAt, fa), style: TextStyle(fontSize: 12, color: unread > 0 && !Inzo.I.muted ? C.accent : C.sub)),
                    ]),
                    const SizedBox(height: 3),
                    SizedBox(
                      height: 20,
                      child: Row(children: [
                        Expanded(
                          child: AutoText(preview,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: Directionality.of(context) == TextDirection.rtl ? TextAlign.right : TextAlign.left,
                              style: TextStyle(fontSize: 14, height: 1.3, color: C.preview)),
                        ),
                        if (unread > 0) ...[const SizedBox(width: 8), UnreadBadge(count: unread, muted: Inzo.I.muted)],
                      ]),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}

/// The INZO conversation: the team's messages (text, picture, button) and your replies.
class InzoChatScreen extends StatefulWidget {
  const InzoChatScreen({super.key});

  @override
  State<InzoChatScreen> createState() => _InzoChatScreenState();
}

class _InzoChatScreenState extends State<InzoChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    Inzo.I.markRead();
    Inzo.I.addListener(_changed);
    unawaited(Inzo.I.refresh(force: true));
  }

  @override
  void dispose() {
    Inzo.I.removeListener(_changed);
    Inzo.I.markRead();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _down();
  }

  void _down() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOutCubic);
    });
  }

  Future<void> _send() async {
    final t = _input.text.trim();
    if (t.isEmpty || demoBlocked(context)) return;
    HapticFeedback.lightImpact();
    _input.clear();
    setState(() {});
    final err = await Inzo.I.reply(t);
    if (err != null && mounted) {
      _input.text = t;
      toast(context, err);
    }
  }

  void _menu() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          ListTile(
            leading: Icon(Inzo.I.muted ? Icons.notifications_active_rounded : Icons.notifications_off_rounded, color: C.accent),
            title: AutoText(Inzo.I.muted ? ctx.tr('صدادار کن', 'Unmute') : ctx.tr('بی‌صدا کن', 'Mute')),
            onTap: () {
              Navigator.of(ctx).pop();
              Inzo.I.setMuted(!Inzo.I.muted);
            },
          ),
          if (Inzo.I.stories.isNotEmpty)
            ListTile(
              leading: Icon(Icons.auto_stories_rounded, color: C.accent),
              title: AutoText(ctx.tr('استوری‌ها', 'Stories')),
              onTap: () {
                Navigator.of(ctx).pop();
                openInzoStories(context, start: 0);
              },
            ),
          ListTile(
            leading: Icon(Icons.camera_alt_outlined, color: C.accent),
            title: AutoText(ctx.tr('پیج اینستاگرام اینزو', 'Inzo on Instagram')),
            onTap: () {
              Navigator.of(ctx).pop();
              openInzoLink(context, 'https://instagram.com/inzo.chat');
            },
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  String _day(DateTime t, bool fa) {
    final now = DateTime.now();
    final d = DateTime(t.year, t.month, t.day);
    final today = DateTime(now.year, now.month, now.day);
    if (d == today) return fa ? 'امروز' : 'Today';
    if (d == today.subtract(const Duration(days: 1))) return fa ? 'دیروز' : 'Yesterday';
    return listTime(t, fa);
  }

  String _hm(DateTime t, bool fa) {
    final s = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return fa ? faDigits(s) : s;
  }

  Widget _bubble(InzoItem x, bool fa) {
    final mine = x.mine;
    final time = Row(mainAxisSize: MainAxisSize.min, children: [
      AutoText(_hm(x.at, fa), style: TextStyle(fontSize: 12, color: C.sub)),
      if (mine) ...[const SizedBox(width: 3), Icon(x.sending ? Icons.schedule_rounded : Icons.done_rounded, size: 13, color: C.accent)],
    ]);
    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (x.image != null)
        GestureDetector(
          onTap: () => _photo(x.image!),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            child: Image.network(Inzo.media(x.image!), fit: BoxFit.cover, height: 190, errorBuilder: (_, __, ___) => Container(height: 120, color: C.photo1)),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(13, 9, 13, 7),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (x.title != null) ...[
            AutoText(x.title!, textDirection: dirOf(x.title!), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink, height: 1.45)),
            const SizedBox(height: 2),
          ],
          if (x.text.isNotEmpty)
            SelectableText(x.text,
                textDirection: dirOf(x.text), style: TextStyle(fontSize: 15, color: C.ink, height: 1.55, fontFamily: 'Vazirmatn')),
          const SizedBox(height: 3),
          Align(alignment: AlignmentDirectional.centerEnd, child: time),
        ]),
      ),
      if (!mine && x.link != null)
        Tap(
          onTap: () => openInzoLink(context, x.link!),
          child: Container(
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(border: Border(top: BorderSide(color: C.line, width: 0.7))),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              AutoText(x.button ?? context.tr('باز کن', 'Open'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.accent)),
              const SizedBox(width: 4),
              Icon(x.link!.contains('instagram.com') ? Icons.north_east_rounded : Icons.chevron_right_rounded, size: 17, color: C.accent),
            ]),
          ),
        ),
    ]);
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        margin: EdgeInsets.fromLTRB(10, 3, 10, 3),
        decoration: BoxDecoration(
          color: mine ? C.mineBubble : C.group,
          borderRadius: BorderRadius.circular(18),
        ),
        clipBehavior: Clip.antiAlias,
        child: body,
      ),
    );
  }

  void _photo(String name) {
    Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
      opaque: false,
      pageBuilder: (ctx, __, ___) => GestureDetector(
        onTap: () => Navigator.of(ctx).pop(),
        child: Container(
          color: Colors.black,
          alignment: Alignment.center,
          child: InteractiveViewer(child: Image.network(Inzo.media(name))),
        ),
      ),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final items = Inzo.I.items.reversed.toList();
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 8, 6),
            child: Row(children: [
              IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.arrow_back_ios_new_rounded, size: 21, color: C.ink), tooltip: context.tr('برگشت', 'Back')),
              InzoAvatar(size: 40, onStories: () => openInzoStories(context, start: 0)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  const InzoName(size: 16),
                  AutoText(context.tr('پیام‌های رسمی اینزو · پشتیبانی', 'Official Inzo messages · support'), style: TextStyle(fontSize: 13, color: C.sub)),
                ]),
              ),
              IconButton(onPressed: _menu, icon: Icon(Icons.more_horiz_rounded, color: C.ink), tooltip: context.tr('بیشتر', 'More')),
            ]),
          ),
          Container(height: 0.6, color: C.line),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          InzoAvatar(size: 72),
                          const SizedBox(height: 14),
                          AutoText(context.tr('خبرهای اینزو و قابلیت‌های تازه اینجا میاد. هر سؤالی داشتی همین‌جا بنویس.', 'News and new features from Inzo show up here. Ask us anything right here.'),
                              textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: C.sub, height: 1.6)),
                        ]),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      reverse: true,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final x = items[i];
                        final older = i + 1 < items.length ? items[i + 1] : null;
                        final newDay = older == null || older.at.day != x.at.day || older.at.month != x.at.month;
                        return Column(children: [
                          if (newDay)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                decoration: BoxDecoration(color: C.chip, borderRadius: BorderRadius.circular(10)),
                                child: AutoText(_day(x.at, fa), style: TextStyle(fontSize: 12, color: C.sub, fontWeight: FontWeight.w600)),
                              ),
                            ),
                          _bubble(x, fa),
                        ]);
                      },
                    ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: squircle(color: C.field, radius: 22),
                  child: EnterToSend(onSend: _send, child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
                    controller: _input,
                    minLines: 1,
                    maxLines: 5,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(fontSize: 16, color: C.ink, height: 1.4),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      border: InputBorder.none,
                      hintText: hintOf(context.tr('به پشتیبانی اینزو بنویس…', 'Write to Inzo support…')),
                      hintStyle: TextStyle(color: C.sub, fontSize: 16),
                    ),
                  ))),
                ),
              ),
              const SizedBox(width: 8),
              Tap(
                onTap: _input.text.trim().isEmpty ? null : _send,
                label: context.tr('بفرست', 'Send'),
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 160),
                  opacity: _input.text.trim().isEmpty ? 0.45 : 1,
                  child: Container(width: 44, height: 44, decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle), child: const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 22)),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Full-screen stories: tap the right / left side for next / back, hold to pause, swipe down to close.
class StoryViewer extends StatefulWidget {
  const StoryViewer({super.key, required this.start});
  final int start;

  @override
  State<StoryViewer> createState() => _StoryViewerState();
}

class _StoryViewerState extends State<StoryViewer> with SingleTickerProviderStateMixin {
  late int _i = widget.start;
  late final AnimationController _bar = AnimationController(vsync: this);
  VideoPlayerController? _video;
  bool _held = false;
  double _drag = 0;

  List<InzoStory> get _list => Inzo.I.stories;

  @override
  void initState() {
    super.initState();
    _bar.addStatusListener((s) {
      if (s == AnimationStatus.completed) _next();
    });
    _show();
  }

  @override
  void dispose() {
    _bar.dispose();
    _video?.dispose();
    super.dispose();
  }

  Future<void> _show() async {
    if (_i < 0 || _i >= _list.length) return;
    final s = _list[_i];
    Inzo.I.storySeen(s);
    _bar
      ..stop()
      ..value = 0;
    final old = _video;
    _video = null;
    await old?.dispose();
    if (s.video) {
      final v = VideoPlayerController.networkUrl(Uri.parse(Inzo.media(s.media)));
      _video = v;
      if (!mounted) return;
      setState(() {});
      try {
        await v.initialize();
        if (!mounted || _video != v) return;
        final d = v.value.duration;
        _bar.duration = d > Duration.zero ? d : const Duration(seconds: 10);
        await v.play();
        if (!_held) _bar.forward();
      } catch (_) {
        _bar.duration = const Duration(seconds: 3);
        _bar.forward();
      }
    } else {
      _bar.duration = const Duration(seconds: 6);
      _bar.forward();
    }
    if (mounted) setState(() {});
  }

  void _next() {
    if (_i + 1 >= _list.length) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() => _i++);
    _show();
  }

  void _back() {
    if (_i == 0) {
      _show();
      return;
    }
    setState(() => _i--);
    _show();
  }

  void _hold(bool v) {
    _held = v;
    if (v) {
      _bar.stop();
      _video?.pause();
    } else {
      _bar.forward();
      _video?.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_list.isEmpty || _i >= _list.length) return const SizedBox();
    final s = _list[_i];
    final pad = MediaQuery.paddingOf(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Transform.translate(
      offset: Offset(0, _drag),
      child: Opacity(
        opacity: (1 - _drag / 400).clamp(0.3, 1.0),
        child: Material(
          color: Colors.black,
          child: GestureDetector(
            onTapUp: (d) {
              final left = d.localPosition.dx < MediaQuery.sizeOf(context).width / 3;
              // the reading side goes forward (right in English, left in Persian)
              (left != rtl) ? _back() : _next();
            },
            onLongPressStart: (_) => _hold(true),
            onLongPressEnd: (_) => _hold(false),
            onVerticalDragUpdate: (d) => setState(() => _drag = (_drag + d.delta.dy).clamp(0, 600)),
            onVerticalDragEnd: (d) {
              if (_drag > 120 || d.velocity.pixelsPerSecond.dy > 700) {
                Navigator.of(context).maybePop();
              } else {
                setState(() => _drag = 0);
              }
            },
            child: Stack(fit: StackFit.expand, children: [
              Center(
                child: s.video
                    ? (_video != null && _video!.value.isInitialized
                        ? AspectRatio(aspectRatio: _video!.value.aspectRatio, child: VideoPlayer(_video!))
                        : const CircularProgressIndicator(color: Colors.white54, strokeWidth: 2))
                    : Image.network(
                        Inzo.media(s.media),
                        fit: BoxFit.contain,
                        width: double.infinity,
                        loadingBuilder: (_, child, p) => p == null ? child : const Center(child: CircularProgressIndicator(color: Colors.white54, strokeWidth: 2)),
                        errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined, color: Colors.white38, size: 48),
                      ),
              ),
              // bars + who
              Positioned(
                top: pad.top + 8,
                left: 10,
                right: 10,
                child: Column(children: [
                  Row(children: [
                    for (var k = 0; k < _list.length; k++)
                      Expanded(
                        child: Container(
                          height: 2.6,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(2)),
                          alignment: AlignmentDirectional.centerStart,
                          child: k < _i
                              ? Container(color: Colors.white)
                              : k == _i
                                  ? AnimatedBuilder(
                                      animation: _bar,
                                      builder: (_, __) => FractionallySizedBox(
                                        widthFactor: _bar.value,
                                        child: Container(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(2))),
                                      ),
                                    )
                                  : null,
                        ),
                      ),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                      alignment: Alignment.center,
                      child: InzoMark(size: 20),
                    ),
                    const SizedBox(width: 8),
                    const Directionality(
                      textDirection: TextDirection.ltr,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text('INZO', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, letterSpacing: 1.2, fontSize: 14)),
                        SizedBox(width: 4),
                        Icon(Icons.verified_rounded, color: Colors.white, size: 15),
                      ]),
                    ),
                    const Spacer(),
                    IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.close_rounded, color: Colors.white)),
                  ]),
                ]),
              ),
              if ((s.caption ?? '').isNotEmpty || s.link != null)
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: pad.bottom + 20,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if ((s.caption ?? '').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: AutoText(s.caption!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700, height: 1.55, shadows: [Shadow(blurRadius: 8, color: Colors.black54)])),
                      ),
                    if (s.link != null)
                      Tap(
                        onTap: () {
                          Inzo.I.storyClicked(s);
                          final link = s.link!;
                          final nav = Navigator.of(context);
                          nav.pop();
                          // the story is closed: the app's own navigator opens the page
                          openInzoLink(context, link, navigator: Companion.nav?.currentState ?? nav);
                        },
                        child: Container(
                          height: 46,
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            AutoText(s.button ?? context.tr('ببین', 'See'), style: const TextStyle(color: Colors.black, fontSize: 15, fontWeight: FontWeight.w800)),
                            const SizedBox(width: 6),
                            const Icon(Icons.north_east_rounded, size: 18, color: Colors.black),
                          ]),
                        ),
                      ),
                  ]),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

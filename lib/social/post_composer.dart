import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:inzo_native/inzo_native.dart';
import 'package:path_provider/path_provider.dart';

import '../app_state.dart';
import '../channels/telegram.dart';
import '../data.dart' show Channel;
import '../server.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';
import '../team.dart';
import '../screens/team_widgets.dart';
import 'caption_sheet.dart';
import 'ig_studio.dart' show pickIgMedia, pickJalaliDateTime, StoryStudioScreen;
import 'ig_tab.dart' show StoriesStrip;
import 'social_api.dart';
import 'social_widgets.dart';

/// One picked photo / video, with its people tags (photos: where on the picture).
class _Item {
  _Item(this.path, this.video);
  final String path;
  final bool video;
  final tags = <({String user, double x, double y})>[];
}

/// New Instagram post, carousel, reel or story — everything Instagram lets an app
/// set, so there's no need to open Instagram to finish it: caption, comments
/// on/off, first comment, collaborators, people tags, reel cover / feed / audio
/// name / mute, AI label, and publish now or at a set time.
class PostComposerScreen extends StatefulWidget {
  const PostComposerScreen({super.key, this.kind = 0, this.caption, this.when, this.telegram = false});

  /// 0 post (photo/carousel) · 1 reel · 2 story
  final int kind;

  /// Filled in from the weekly plan («همین رو بساز» / «زمان‌بندی کن»).
  final String? caption;
  final DateTime? when;

  /// C7: to the Telegram channel(s) chosen in the Studio too.
  final bool telegram;

  @override
  State<PostComposerScreen> createState() => _PostComposerScreenState();
}

class _PostComposerScreenState extends State<PostComposerScreen> {
  late int _kind = widget.kind;
  final _items = <_Item>[];
  int _page = 0;
  final _caption = TextEditingController();
  final _firstComment = TextEditingController();
  final _collab = TextEditingController();
  final _audio = TextEditingController();
  final _collaborators = <String>[];
  final _videoTags = <String>[];
  final _videoTag = TextEditingController();
  bool _comments = true;
  bool _feed = true;
  bool _mute = false;
  bool _ai = false;
  late bool _toTg = widget.telegram;
  String? _cover;
  DateTime? _when;
  bool _busy = false;
  String _progress = '';
  (int?, int?) _limit = (null, null);

  bool get _reel => _kind == 1;
  bool get _story => _kind == 2;

  /// The channels it can go to as well (chosen in Studio › انتشار), with Telegram connected.
  List<int> get _tgTo => _story || !TelegramService.I.ready ? const [] : AppScope.read(context).settings.tgPostChannels;

  Future<String?> _sendTelegram() async {
    final tg = AppScope.read(context).hub.adapterFor(Channel.tg);
    if (tg is! TelegramAdapter) return tl('تلگرام وصل نیست', 'Telegram isn’t connected');
    final bad = <String>[];
    for (final id in _tgTo) {
      final err = await tg.postToChannel(id, [for (final i in _items) (i.path, i.video)], _caption.text.trim(), at: _when);
      if (err != null) bad.add((TelegramService.I.chats[id]?['title'] ?? 'Telegram').toString());
    }
    return bad.isEmpty ? null : tl('توی تلگرام نرفت: ${bad.join('، ')}', 'Not on Telegram: ${bad.join(', ')}');
  }

  @override
  void initState() {
    super.initState();
    if (widget.caption != null) _caption.text = widget.caption!;
    if (widget.when != null && widget.when!.isAfter(DateTime.now().add(const Duration(minutes: 15)))) _when = widget.when;
    SocialApi.publishLimit().then((l) {
      if (mounted) setState(() => _limit = l);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    for (final c in [_caption, _firstComment, _collab, _audio, _videoTag]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    // Instagram's own gallery: big preview, several photos numbered in order
    final list = await pickIgMedia(context, multi: !_reel && !_story, videoOnly: _reel, story: false);
    if (list.isEmpty || !mounted) return;
    setState(() {
      if (_reel || _story) _items.clear();
      for (final (path, video) in list) {
        if (_items.length >= 10) break;
        _items.add(_Item(path, video));
      }
    });
  }

  Future<void> _pickCover() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 90);
    if (f != null && mounted) setState(() => _cover = f.path);
  }

  /// Tap on a photo: tag someone right there.
  Future<void> _tagAt(_Item it, Offset local, Size size) async {
    final user = await _ask(tl('تگ کردن', 'Tag people'), tl('یوزرنیم (بدون @)', 'Username (without @)'));
    if (user == null || user.isEmpty || !mounted) return;
    setState(() => it.tags.add((user: user.replaceAll('@', ''), x: (local.dx / size.width).clamp(0.0, 1.0), y: (local.dy / size.height).clamp(0.0, 1.0))));
  }

  Future<String?> _ask(String title, String hint) {
    final c = TextEditingController();
    return showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(title),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(controller: c, placeholder: hint, autofocus: true, textDirection: TextDirection.ltr, autocorrect: false),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: AutoText(tl('انصراف', 'Cancel'))),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, c.text.trim()), child: AutoText(tl('افزودن', 'Add'))),
        ],
      ),
    );
  }

  Future<void> _pickWhen() async {
    final at = await pickJalaliDateTime(context, initial: _when);
    if (at != null && mounted) setState(() => _when = at);
  }

  /// C2 / C3 (24-12): the assistant writes the caption, from a product, an idea, or what's picked here.
  Future<void> _write() async {
    FocusScope.of(context).unfocus();
    final photos = <String>[];
    for (final it in _items.take(4)) {
      if (!it.video) {
        photos.add(it.path);
      } else if (_cover != null) {
        photos.add(_cover!);
      } else {
        photos.addAll(await InzoNative.videoFrames(it.path, (await getTemporaryDirectory()).path));
      }
    }
    if (!mounted) return;
    final t = await CaptionSheet.open(context, photos: photos.take(4).toList());
    if (t != null && mounted) setState(() => _caption.text = t);
  }

  int get _hashtags => RegExp(r'#[^\s#]+').allMatches(_caption.text).length;

  String? get _problem {
    if (_items.isEmpty) return tl('یه عکس یا ویدیو انتخاب کن', 'Pick a photo or video');
    if (_reel && (!_items.first.video)) return tl('ریلز فقط ویدیو می‌خواد', 'Reels need a video');
    if (_caption.text.length > 2200) return tl('کپشن بیشتر از ۲۲۰۰ حرفه', 'The caption is over 2,200 characters');
    if (_hashtags > 30) return tl('اینستاگرام بیشتر از ۳۰ هشتگ قبول نمی‌کنه', 'Instagram doesn’t accept more than 30 hashtags');
    for (final it in _items) {
      final f = File(it.path);
      if (f.existsSync() && f.lengthSync() > 25 * 1024 * 1024) return tl('هر فایل حداکثر ۲۵ مگابایت', 'Each file up to 25 MB');
    }
    return null;
  }

  Future<void> _publish() async {
    final p = _problem;
    if (p != null) {
      toast(context, p);
      return;
    }
    setState(() => _busy = true);
    try {
      final media = <Map<String, dynamic>>[];
      for (var i = 0; i < _items.length; i++) {
        setState(() => _progress = _items.length > 1 ? 'آپلود ${faDigits('${i + 1}')} از ${faDigits('${_items.length}')}' : tl('آپلود…', 'Uploading…'));
        final url = await SocialApi.upload(_items[i].path);
        media.add({'url': url, 'type': _items[i].video ? 'video' : 'image'});
      }
      String? coverUrl;
      if (!mounted) return;
      if (_reel && _cover != null) {
        setState(() => _progress = tl('آپلود کاور…', 'Uploading cover…'));
        coverUrl = await SocialApi.upload(_cover!);
      }
      if (!mounted) return;
      setState(() => _progress = _when == null ? tl('در حال انتشار…', 'Publishing…') : tl('در حال زمان‌بندی…', 'Scheduling…'));
      final tags = <Map<String, dynamic>>[
        for (var i = 0; i < _items.length; i++)
          for (final t in _items[i].tags) {'username': t.user, 'x': t.x, 'y': t.y, 'index': i},
        for (final u in _videoTags) {'username': u},
      ];
      final r = await SocialApi.publish({
        'kind': switch (_kind) { 1 => 'reel', 2 => 'story', _ => 'post' },
        'caption': _caption.text.trim(),
        'media': media,
        if (!_story) 'comments': _comments,
        if (!_story && !_reel && _firstComment.text.trim().isNotEmpty) 'firstComment': _firstComment.text.trim(),
        if (!_story && _collaborators.isNotEmpty) 'collaborators': _collaborators,
        if (tags.isNotEmpty) 'tags': tags,
        if (_reel) 'shareToFeed': _feed,
        if (_reel && coverUrl != null) 'coverUrl': coverUrl,
        if (_reel && _audio.text.trim().isNotEmpty) 'audioName': _audio.text.trim(),
        if (_mute && _items.any((i) => i.video)) 'mute': true,
        if (_ai) 'ai': true,
        if (_when != null) 'schedule': _when!.toUtc().toIso8601String(),
      });
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      StoriesStrip.reset();
      String? tgErr;
      if (_toTg && _tgTo.isNotEmpty) {
        setState(() => _progress = tl('تلگرام…', 'Telegram…'));
        tgErr = await _sendTelegram();
        if (!mounted) return;
      }
      if (tgErr != null) {
        toast(context, '${tl('اینستاگرام ✓', 'Instagram ✓')} · $tgErr');
      } else {
        showHint(context, r['status'] == 'scheduled' ? tl('زمان‌بندی شد ✓', 'Scheduled ✓') : tl('منتشر شد ✓', 'Published ✓'));
      }
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _progress = '';
      });
    }
  }

  Widget _preview() {
    final w = MediaQuery.sizeOf(context).width - 32;
    final h = _story || _reel ? w * 16 / 9 * 0.62 : w;
    if (_items.isEmpty) {
      return Tap(
        scale: 0.98,
        onTap: _pick,
        child: Container(
          height: h,
          decoration: squircle(color: C.field, radius: 22),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(_reel ? Icons.movie_creation_outlined : Icons.add_photo_alternate_outlined, size: 34, color: C.sub),
            const SizedBox(height: 10),
            AutoText(_reel ? tl('انتخاب ویدیو', 'Choose a video') : (_story ? tl('انتخاب عکس یا ویدیو', 'Choose a photo or video') : tl('انتخاب عکس و ویدیو (تا ۱۰ تا)', 'Choose photos and videos (up to 10)')), style: TextStyle(fontSize: 14, color: C.sub2)),
          ]),
        ),
      );
    }
    return SizedBox(
      height: h,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Stack(children: [
          PageView.builder(
            itemCount: _items.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) {
              final it = _items[i];
              if (it.video) {
                return Container(
                  color: Colors.black,
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.play_circle_outline_rounded, color: Colors.white70, size: 44),
                      const SizedBox(height: 8),
                      AutoText(it.path.split(Platform.pathSeparator).last, maxLines: 1, style: const TextStyle(color: Colors.white54, fontSize: 12)),
                    ]),
                  ),
                );
              }
              return LayoutBuilder(builder: (context, box) {
                final size = Size(box.maxWidth, box.maxHeight);
                return GestureDetector(
                  onTapUp: _story ? null : (d) => _tagAt(it, d.localPosition, size),
                  child: Stack(fit: StackFit.expand, children: [
                    Container(color: C.field, child: Image.file(File(it.path), fit: BoxFit.contain)),
                    for (final t in it.tags)
                      Positioned(
                        left: (t.x * size.width - 40).clamp(4.0, size.width - 90),
                        top: (t.y * size.height - 12).clamp(4.0, size.height - 30),
                        child: GestureDetector(
                          onTap: () => setState(() => it.tags.remove(t)),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(color: Colors.black.withAlpha(170), borderRadius: BorderRadius.circular(8)),
                            child: Text('${t.user}  ×', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                          ),
                        ),
                      ),
                  ]),
                );
              });
            },
          ),
          if (_items.length > 1)
            Positioned(
              top: 10,
              right: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(color: Colors.black.withAlpha(140), borderRadius: BorderRadius.circular(12)),
                child: Text(faDigits('${_page + 1}/${_items.length}'), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
              ),
            ),
          if (!_story && _items.isNotEmpty && !_items[_page.clamp(0, _items.length - 1)].video)
            Positioned(
              bottom: 10,
              left: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(color: Colors.black.withAlpha(140), borderRadius: BorderRadius.circular(12)),
                child: AutoText(tl('برای تگ، روی عکس بزن', 'Tap the photo to tag'), style: TextStyle(color: Colors.white, fontSize: 12)),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _strip() {
    if (_items.isEmpty || _reel || _story) return const SizedBox.shrink();
    return SizedBox(
      height: 64,
      child: ReorderableListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(top: 10),
        buildDefaultDragHandles: false,
        itemCount: _items.length + (_items.length < 10 ? 1 : 0),
        onReorder: (a, b) {
          if (a >= _items.length) return;
          setState(() {
            if (b > a) b--;
            b = b.clamp(0, _items.length - 1);
            _items.insert(b, _items.removeAt(a));
          });
        },
        itemBuilder: (context, i) {
          if (i == _items.length) {
            return Padding(
              key: const ValueKey('add'),
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: Tap(
                onTap: _pick,
                child: Container(width: 54, decoration: squircle(color: C.field, radius: 12), child: Icon(Icons.add_rounded, color: C.sub)),
              ),
            );
          }
          final it = _items[i];
          return ReorderableDelayedDragStartListener(
            key: ValueKey(it),
            index: i,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: Stack(children: [
                Container(
                  width: 54,
                  clipBehavior: Clip.antiAlias,
                  decoration: squircle(color: C.field, radius: 12),
                  child: it.video ? Icon(Icons.videocam_rounded, color: C.sub) : Image.file(File(it.path), fit: BoxFit.cover, cacheWidth: 160),
                ),
                Positioned(
                  top: 2,
                  right: 2,
                  child: GestureDetector(
                    onTap: () => setState(() {
                      _items.removeAt(i);
                      _page = 0;
                    }),
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(color: Colors.black.withAlpha(150), shape: BoxShape.circle),
                      child: const Icon(Icons.close_rounded, size: 12, color: Colors.white),
                    ),
                  ),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }

  Widget _field(TextEditingController c, String hint, {int lines = 1, int? max, bool ltr = false, ValueChanged<String>? onSubmit}) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Directionality(textDirection: ltr ? TextDirection.ltr : fieldDir(), child: TextField(
          controller: c,
          minLines: lines,
          maxLines: lines == 1 ? 1 : lines + 6,
          maxLength: max,
          textDirection: ltr ? TextDirection.ltr : fieldDir(),
          autocorrect: !ltr,
          onChanged: (_) => setState(() {}),
          onSubmitted: onSubmit,
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          style: TextStyle(fontSize: 15, color: C.ink, height: 1.5),
          decoration: InputDecoration(border: InputBorder.none, counterText: '', hintText: hintOf(hint), hintStyle: TextStyle(color: C.sub)),
        )),
      );

  Widget _chips(List<String> list) => list.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 2),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final u in list)
              Container(
                padding: const EdgeInsetsDirectional.fromSTEB(10, 4, 6, 4),
                decoration: BoxDecoration(color: C.chip, borderRadius: BorderRadius.circular(14)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('@$u', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 13, color: C.ink)),
                  const SizedBox(width: 4),
                  GestureDetector(onTap: () => setState(() => list.remove(u)), child: Icon(Icons.close_rounded, size: 14, color: C.sub)),
                ]),
              ),
          ]),
        );

  @override
  Widget build(BuildContext context) {
    if (!context.store.can(Perm.publish)) return NoAccess(Perm.publish);
    final (used, total) = _limit;
    final hasVideo = _items.any((i) => i.video);
    final problem = _problem;
    return SettingsPage(
      title: _story ? tl('استوری جدید', 'New story') : (_reel ? tl('ریلز جدید', 'New reel') : tl('پست جدید', 'New post')),
      children: [
        const SizedBox(height: 4),
        CapsuleSwitch(
          items: [tl('پست', 'Post'), tl('ریلز', 'Reel'), tl('استوری', 'Story')],
          index: _kind,
          onChanged: (i) {
            if (i == _kind) return;
            HapticFeedback.selectionClick();
            // stories are made full screen, like on Instagram
            if (i == 2) {
              Navigator.of(context).pushReplacement(CupertinoPageRoute<void>(builder: (_) => const StoryStudioScreen()));
              return;
            }
            setState(() {
              _kind = i;
              _page = 0;
              if (_kind != 0 && _items.length > 1) _items.removeRange(1, _items.length);
              if (_kind == 1 && _items.isNotEmpty && !_items.first.video) _items.clear();
            });
          },
        ),
        const SizedBox(height: 14),
        _preview(),
        _strip(),
        if (_items.isNotEmpty && (_story || _reel))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(onPressed: _pick, icon: Icon(Icons.swap_horiz_rounded, size: 18), label: AutoText(tl('عوض کردن', 'Change'))),
          ),
        if (!_story)
          SGroup(
            header: tl('کپشن', 'Caption'),
            footer: '${faDigits('${_caption.text.length}')}/۲۲۰۰ حرف · ${faDigits('$_hashtags')}/۳۰ هشتگ',
            children: [_field(_caption, tl('یه کپشن بنویس… (#هشتگ و @منشن هم می‌شه)', 'Write a caption… (#hashtags and @mentions work)'), lines: 4, max: 2200),
              STile(icon: Icons.auto_awesome_rounded, color: const Color(0xFF5A4BDB), title: _caption.text.trim().isEmpty ? tl('با دستیار بنویس', 'Write it with the assistant') : tl('یکی دیگه با دستیار', 'Another with the assistant'), onTap: _write),
            ],
          ),
        if (!_story && !_reel)
          SGroup(
            header: tl('اولین کامنت', 'First comment'),
            footer: tl('بعد از انتشار، خودکار زیر پست کامنت می‌شه (مثلاً هشتگ‌ها یا لینک).', 'Posted under the post automatically after publishing (e.g. hashtags or a link).'),
            children: [_field(_firstComment, tl('اختیاری', 'Optional'), lines: 2, max: 2200)],
          ),
        if (_reel && _videoTags.length < 20 || (!_story && hasVideo && !_reel))
          SGroup(header: tl('تگ افراد در ویدیو', 'Tag people in the video'), children: [
            _chips(_videoTags),
            _field(_videoTag, tl('یوزرنیم و Enter', 'Username, then Enter'), ltr: true, onSubmit: (v) {
              final u = v.trim().replaceAll('@', '');
              if (u.isNotEmpty && !_videoTags.contains(u)) setState(() => _videoTags.add(u));
              _videoTag.clear();
            }),
          ]),
        if (!_story)
          SGroup(
            header: tl('همکار (Collab)', 'Collaborators'),
            footer: tl('تا ۳ پیج بیزنس یا کریتور؛ بعد از تأییدشون، پست تو پیج اونا هم دیده می‌شه.', 'Up to 3 business or creator pages; once they accept, the post shows on their page too.'),
            children: [
              _chips(_collaborators),
              if (_collaborators.length < 3)
                _field(_collab, tl('یوزرنیم و Enter', 'Username, then Enter'), ltr: true, onSubmit: (v) {
                  final u = v.trim().replaceAll('@', '');
                  if (u.isNotEmpty && !_collaborators.contains(u) && _collaborators.length < 3) setState(() => _collaborators.add(u));
                  _collab.clear();
                }),
            ],
          ),
        if (_reel)
          SGroup(header: tl('ریلز', 'Reel'), children: [
            SSwitch(icon: Icons.grid_on_rounded, color: Color(0xFF2271C3), title: tl('نمایش تو فید هم', 'Also show in feed'), subtitle: tl('خاموش: فقط تو تب ریلز', 'Off: Reels tab only'), value: _feed, onChanged: (v) => setState(() => _feed = v)),
            STile(
              icon: Icons.image_outlined,
              color: const Color(0xFF34AADC),
              title: _cover == null ? tl('کاور دلخواه', 'Custom cover') : tl('کاور انتخاب شد', 'Cover chosen'),
              value: _cover == null ? tl('فریم اول', 'First frame') : null,
              trailing: _cover == null
                  ? null
                  : GestureDetector(onTap: () => setState(() => _cover = null), child: Icon(Icons.close_rounded, size: 18, color: C.sub3)),
              onTap: _pickCover,
            ),
            _field(_audio, tl('اسم صدای ریلز (اختیاری)', 'Reel audio name (optional)'), max: 80),
          ]),
        SGroup(header: tl('تنظیمات', 'Settings'), children: [
          if (!_story)
            SSwitch(
              icon: Icons.mode_comment_outlined,
              color: const Color(0xFF5856D6),
              title: tl('کامنت‌ها', 'Comments'),
              subtitle: _comments ? tl('همه می‌تونن کامنت بذارن', 'Everyone can comment') : tl('کامنت‌ها خاموشه', 'Comments are off'),
              value: _comments,
              onChanged: (v) => setState(() => _comments = v),
            ),
          if (hasVideo)
            SSwitch(icon: Icons.volume_off_rounded, color: Color(0xFF8E8E93), title: tl('بدون صدا', 'Mute audio'), value: _mute, onChanged: (v) => setState(() => _mute = v)),
          SSwitch(
            icon: Icons.auto_awesome_outlined,
            color: const Color(0xFFAF52DE),
            title: tl('برچسب «ساخته‌شده با هوش مصنوعی»', '“Made with AI” label'),
            value: _ai,
            onChanged: (v) => setState(() => _ai = v),
          ),
          if (_tgTo.isNotEmpty)
            SSwitch(
              icon: Icons.send_rounded,
              color: const Color(0xFF2AABEE),
              title: tl('توی کانال تلگرام هم بره', 'Also to the Telegram channel'),
              subtitle: [for (final id in _tgTo) (TelegramService.I.chats[id]?['title'] ?? 'Telegram').toString()].join('، '),
              value: _toTg,
              onChanged: (v) => setState(() => _toTg = v),
            ),
          STile(
            icon: Icons.schedule_rounded,
            color: const Color(0xFFFF9500),
            title: tl('زمان انتشار', 'Publish time'),
            value: _when == null ? tl('همین حالا', 'Now') : '${jalaliLabel(_when!)} · ${faDigits('${_when!.hour.toString().padLeft(2, '0')}:${_when!.minute.toString().padLeft(2, '0')}')}',
            trailing: _when == null ? null : GestureDetector(onTap: () => setState(() => _when = null), child: Icon(Icons.close_rounded, size: 18, color: C.sub3)),
            onTap: _pickWhen,
          ),
        ]),
        if (used != null && total != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 2, 18, 0),
            child: AutoText('سهم انتشار ۲۴ ساعت: ${faDigits('$used')} از ${faDigits('$total')}', style: TextStyle(fontSize: 12, color: C.sub)),
          ),
        const SizedBox(height: 16),
        PrimaryButton(
          label: _busy ? (_progress.isEmpty ? tl('یه لحظه…', 'One moment…') : _progress) : (_when == null ? tl('انتشار', 'Share') : tl('زمان‌بندی', 'Schedule')),
          icon: _busy ? null : (_when == null ? Icons.send_rounded : Icons.schedule_send_rounded),
          color: problem == null ? C.ink : C.sub3,
          onTap: _busy ? () {} : _publish,
        ),
        const SizedBox(height: 8),
        AutoText(
          tl('استیکرهای استوری (نظرسنجی، لینک، سؤال)، فیلتر و موزیک کاتالوگ رو اینستاگرام به اپ‌ها نمی‌ده؛ اونا رو باید تو خود اینستاگرام اضافه کرد.', 'Instagram doesn’t give apps story stickers (polls, links, questions), its filters or its music catalogue — add those in Instagram itself.'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: C.sub, height: 1.6),
        ),
        const SizedBox(height: 30),
      ],
    );
  }
}

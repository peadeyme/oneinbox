import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../app_state.dart';
import '../server.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';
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
  const PostComposerScreen({super.key, this.kind = 0});

  /// 0 post (photo/carousel) · 1 reel · 2 story
  final int kind;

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
  String? _cover;
  DateTime? _when;
  bool _busy = false;
  String _progress = '';
  (int?, int?) _limit = (null, null);

  bool get _reel => _kind == 1;
  bool get _story => _kind == 2;

  @override
  void initState() {
    super.initState();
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

  static bool _isVideo(String p) {
    final l = p.toLowerCase();
    return l.endsWith('.mp4') || l.endsWith('.mov') || l.endsWith('.m4v') || l.endsWith('.webm');
  }

  Future<void> _pick() async {
    final picker = ImagePicker();
    if (_reel) {
      final v = await picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(minutes: 15));
      if (v == null) return;
      setState(() {
        _items
          ..clear()
          ..add(_Item(v.path, true));
      });
      return;
    }
    if (_story) {
      final m = await picker.pickMedia(imageQuality: 92);
      if (m == null) return;
      setState(() {
        _items
          ..clear()
          ..add(_Item(m.path, _isVideo(m.path)));
      });
      return;
    }
    final list = await picker.pickMultipleMedia(imageQuality: 92, limit: 10);
    if (list.isEmpty) return;
    setState(() {
      for (final f in list) {
        if (_items.length >= 10) break;
        _items.add(_Item(f.path, _isVideo(f.path)));
      }
    });
  }

  Future<void> _pickCover() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 90);
    if (f != null) setState(() => _cover = f.path);
  }

  /// Tap on a photo: tag someone right there.
  Future<void> _tagAt(_Item it, Offset local, Size size) async {
    final user = await _ask('تگ کردن', 'یوزرنیم (بدون @)');
    if (user == null || user.isEmpty) return;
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
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const AutoText('انصراف')),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const AutoText('افزودن')),
        ],
      ),
    );
  }

  Future<void> _pickWhen() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: _when ?? now, firstDate: now, lastDate: now.add(const Duration(days: 180)));
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_when ?? now.add(const Duration(hours: 1))));
    if (t == null) return;
    final at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    if (at.isBefore(now.add(const Duration(minutes: 5)))) {
      if (mounted) toast(context, 'زمان باید دست‌کم ۵ دقیقه بعد باشه');
      return;
    }
    setState(() => _when = at);
  }

  int get _hashtags => RegExp(r'#[^\s#]+').allMatches(_caption.text).length;

  String? get _problem {
    if (_items.isEmpty) return 'یه عکس یا ویدیو انتخاب کن';
    if (_reel && (!_items.first.video)) return 'ریلز فقط ویدیو می‌خواد';
    if (_caption.text.length > 2200) return 'کپشن بیشتر از ۲۲۰۰ حرفه';
    if (_hashtags > 30) return 'اینستاگرام بیشتر از ۳۰ هشتگ قبول نمی‌کنه';
    for (final it in _items) {
      final f = File(it.path);
      if (f.existsSync() && f.lengthSync() > 25 * 1024 * 1024) return 'هر فایل حداکثر ۲۵ مگابایت';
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
        setState(() => _progress = _items.length > 1 ? 'آپلود ${faDigits('${i + 1}')} از ${faDigits('${_items.length}')}' : 'آپلود…');
        final url = await SocialApi.upload(_items[i].path);
        media.add({'url': url, 'type': _items[i].video ? 'video' : 'image'});
      }
      String? coverUrl;
      if (_reel && _cover != null) {
        setState(() => _progress = 'آپلود کاور…');
        coverUrl = await SocialApi.upload(_cover!);
      }
      setState(() => _progress = _when == null ? 'در حال انتشار…' : 'در حال زمان‌بندی…');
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
      showHint(context, r['status'] == 'scheduled' ? 'زمان‌بندی شد ✓' : 'منتشر شد ✓');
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
            AutoText(_reel ? 'انتخاب ویدیو' : (_story ? 'انتخاب عکس یا ویدیو' : 'انتخاب عکس و ویدیو (تا ۱۰ تا)'), style: TextStyle(fontSize: 14, color: C.sub2)),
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
                child: const AutoText('برای تگ، روی عکس بزن', style: TextStyle(color: Colors.white, fontSize: 11.5)),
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
        child: TextField(
          controller: c,
          minLines: lines,
          maxLines: lines == 1 ? 1 : lines + 6,
          maxLength: max,
          textDirection: ltr ? TextDirection.ltr : null,
          autocorrect: !ltr,
          onChanged: (_) => setState(() {}),
          onSubmitted: onSubmit,
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          style: TextStyle(fontSize: 15, color: C.ink, height: 1.5),
          decoration: InputDecoration(border: InputBorder.none, counterText: '', hintText: hint, hintStyle: TextStyle(color: C.sub)),
        ),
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
    final (used, total) = _limit;
    final hasVideo = _items.any((i) => i.video);
    final problem = _problem;
    return SettingsPage(
      title: _story ? 'استوری جدید' : (_reel ? 'ریلز جدید' : 'پست جدید'),
      children: [
        const SizedBox(height: 4),
        CapsuleSwitch(
          items: const ['پست', 'ریلز', 'استوری'],
          index: _kind,
          onChanged: (i) {
            if (i == _kind) return;
            HapticFeedback.selectionClick();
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
            child: TextButton.icon(onPressed: _pick, icon: const Icon(Icons.swap_horiz_rounded, size: 18), label: const AutoText('عوض کردن')),
          ),
        if (!_story)
          SGroup(
            header: 'کپشن',
            footer: '${faDigits('${_caption.text.length}')}/۲۲۰۰ حرف · ${faDigits('$_hashtags')}/۳۰ هشتگ',
            children: [_field(_caption, 'یه کپشن بنویس… (#هشتگ و @منشن هم می‌شه)', lines: 4, max: 2200)],
          ),
        if (!_story && !_reel)
          SGroup(
            header: 'اولین کامنت',
            footer: 'بعد از انتشار، خودکار زیر پست کامنت می‌شه (مثلاً هشتگ‌ها یا لینک).',
            children: [_field(_firstComment, 'اختیاری', lines: 2, max: 2200)],
          ),
        if (_reel && _videoTags.length < 20 || (!_story && hasVideo && !_reel))
          SGroup(header: 'تگ افراد در ویدیو', children: [
            _chips(_videoTags),
            _field(_videoTag, 'یوزرنیم و Enter', ltr: true, onSubmit: (v) {
              final u = v.trim().replaceAll('@', '');
              if (u.isNotEmpty && !_videoTags.contains(u)) setState(() => _videoTags.add(u));
              _videoTag.clear();
            }),
          ]),
        if (!_story)
          SGroup(
            header: 'همکار (Collab)',
            footer: 'تا ۳ پیج بیزنس یا کریتور؛ بعد از تأییدشون، پست تو پیج اونا هم دیده می‌شه.',
            children: [
              _chips(_collaborators),
              if (_collaborators.length < 3)
                _field(_collab, 'یوزرنیم و Enter', ltr: true, onSubmit: (v) {
                  final u = v.trim().replaceAll('@', '');
                  if (u.isNotEmpty && !_collaborators.contains(u) && _collaborators.length < 3) setState(() => _collaborators.add(u));
                  _collab.clear();
                }),
            ],
          ),
        if (_reel)
          SGroup(header: 'ریلز', children: [
            SSwitch(icon: Icons.grid_on_rounded, color: const Color(0xFF2271C3), title: 'نمایش تو فید هم', subtitle: 'خاموش: فقط تو تب ریلز', value: _feed, onChanged: (v) => setState(() => _feed = v)),
            STile(
              icon: Icons.image_outlined,
              color: const Color(0xFF34AADC),
              title: _cover == null ? 'کاور دلخواه' : 'کاور انتخاب شد',
              value: _cover == null ? 'فریم اول' : null,
              trailing: _cover == null
                  ? null
                  : GestureDetector(onTap: () => setState(() => _cover = null), child: Icon(Icons.close_rounded, size: 18, color: C.sub3)),
              onTap: _pickCover,
            ),
            _field(_audio, 'اسم صدای ریلز (اختیاری)', max: 80),
          ]),
        SGroup(header: 'تنظیمات', children: [
          if (!_story)
            SSwitch(
              icon: Icons.mode_comment_outlined,
              color: const Color(0xFF5856D6),
              title: 'کامنت‌ها',
              subtitle: _comments ? 'همه می‌تونن کامنت بذارن' : 'کامنت‌ها خاموشه',
              value: _comments,
              onChanged: (v) => setState(() => _comments = v),
            ),
          if (hasVideo)
            SSwitch(icon: Icons.volume_off_rounded, color: const Color(0xFF8E8E93), title: 'بدون صدا', value: _mute, onChanged: (v) => setState(() => _mute = v)),
          SSwitch(
            icon: Icons.auto_awesome_outlined,
            color: const Color(0xFFAF52DE),
            title: 'برچسب «ساخته‌شده با هوش مصنوعی»',
            value: _ai,
            onChanged: (v) => setState(() => _ai = v),
          ),
          STile(
            icon: Icons.schedule_rounded,
            color: const Color(0xFFFF9500),
            title: 'زمان انتشار',
            value: _when == null ? 'همین حالا' : '${jalaliLabel(_when!)} · ${faDigits('${_when!.hour.toString().padLeft(2, '0')}:${_when!.minute.toString().padLeft(2, '0')}')}',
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
          label: _busy ? (_progress.isEmpty ? 'یه لحظه…' : _progress) : (_when == null ? 'انتشار' : 'زمان‌بندی'),
          icon: _busy ? null : (_when == null ? Icons.send_rounded : Icons.schedule_send_rounded),
          color: problem == null ? C.ink : C.sub3,
          onTap: _busy ? () {} : _publish,
        ),
        const SizedBox(height: 8),
        AutoText(
          'استیکرهای استوری (نظرسنجی، لینک، سؤال)، فیلتر و موزیک کاتالوگ رو اینستاگرام به اپ‌ها نمی‌ده؛ اونا رو باید تو خود اینستاگرام اضافه کرد.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11.5, color: C.sub, height: 1.6),
        ),
        const SizedBox(height: 30),
      ],
    );
  }
}

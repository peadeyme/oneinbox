import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:inzo_native/inzo_native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';
import '../media/photo_editor.dart';

/// Picked media in the chosen order: (file path, is video), the caption, and
/// whether to send as files (original quality, no compression).
typedef PickedMedia = (List<(String, bool)>, String, bool);

/// Telegram-style gallery: recent photos and videos right in the sheet,
/// numbered multi-select, then a preview where you can reorder (long-press and
/// drag) and add a caption.
Future<PickedMedia?> pickMedia(BuildContext context, {String? sendLabel, bool caption = true}) async {
  var access = false;
  try {
    access = (await PhotoManager.requestPermissionExtend()).hasAccess;
  } catch (_) {
    access = false; // e.g. Windows: use the system picker
  }
  if (!context.mounted) return null;
  if (!access) {
    // No gallery access: fall back to the system picker.
    final files = await ImagePicker().pickMultipleMedia(imageQuality: 90, maxWidth: 2560); // HEIC → JPG
    if (files.isEmpty || !context.mounted) return null;
    final list = [for (final f in files) (f.path, _isVideo(f.path))];
    return Navigator.of(context).push<PickedMedia>(MaterialPageRoute(builder: (_) => MediaPreview(items: list, sendLabel: sendLabel, caption: caption)));
  }
  final items = await showModalBottomSheet<List<(String, bool)>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => const _GallerySheet(),
  );
  if (items == null || items.isEmpty || !context.mounted) return null;
  return Navigator.of(context).push<PickedMedia>(MaterialPageRoute(builder: (_) => MediaPreview(items: items, sendLabel: sendLabel, caption: caption)));
}

bool _isVideo(String p) {
  final l = p.toLowerCase();
  return l.endsWith('.mp4') || l.endsWith('.mov') || l.endsWith('.m4v');
}

/// One sheet, like Telegram's attach menu: the gallery right away, and a tab bar
/// at the bottom (File, Camera, Library, Invoice, Payment …). Returns either the
/// picked media (in order) or the id of a tab that was tapped.
Future<Object?> showAttachSheet(BuildContext context, List<(String, IconData, String)> tabs) async {
  try {
    await PhotoManager.requestPermissionExtend();
  } catch (_) {}
  if (!context.mounted) return null;
  final r = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => _GallerySheet(tabs: tabs),
  );
  if (r is List<(String, bool)>) {
    if (r.isEmpty || !context.mounted) return null;
    return Navigator.of(context).push<PickedMedia>(MaterialPageRoute(builder: (_) => MediaPreview(items: r)));
  }
  return r;
}

class _GallerySheet extends StatefulWidget {
  const _GallerySheet({this.tabs = const []});

  final List<(String, IconData, String)> tabs;

  @override
  State<_GallerySheet> createState() => _GallerySheetState();
}

class _GallerySheetState extends State<_GallerySheet> {
  List<AssetEntity> _assets = List.of(_known);
  final _picked = <AssetEntity>[];
  // the real file of each picked item starts loading right away (iCloud photos take a moment),
  // so "next" doesn't wait
  final _files = <String, Future<File?>>{};
  // F24: what the gallery had last time shows at once, then it's brought up to date
  static List<AssetEntity> _known = [];
  static final _thumbs = <String, Uint8List?>{};
  bool _loading = _known.isEmpty;
  bool _going = false;

  Future<File?> _fileOf(AssetEntity a) => _files.putIfAbsent(a.id, () async {
        try {
          return await a.file ?? await a.originFile;
        } catch (_) {
          return null;
        }
      });

  Future<void> _next() async {
    if (_going || _picked.isEmpty) return;
    HapticFeedback.mediumImpact();
    setState(() => _going = true);
    final picked = List<AssetEntity>.from(_picked);
    final files = await Future.wait(picked.map(_fileOf));
    final items = <(String, bool)>[];
    for (var i = 0; i < picked.length; i++) {
      final f = files[i];
      if (f != null && f.existsSync()) items.add((f.path, picked[i].type == AssetType.video));
    }
    if (!mounted) return;
    if (items.isEmpty) {
      setState(() => _going = false);
      toast(context, context.tr('فایل‌ها آماده نشدن؛ دوباره امتحان کن', 'Couldn’t get the files — try again'));
      return;
    }
    Navigator.of(context).pop(items);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final paths = await PhotoManager.getAssetPathList(onlyAll: true, type: RequestType.common);
      if (paths.isNotEmpty) {
        _assets = await paths.first.getAssetListPaged(page: 0, size: 150);
        _known = _assets;
        // the first screenful is ready before the grid shows
        await Future.wait([for (final a in _assets.take(15)) _thumb(a)]).timeout(const Duration(milliseconds: 500), onTimeout: () => const []);
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<Uint8List?> _thumb(AssetEntity a) async {
    if (_thumbs.containsKey(a.id)) return _thumbs[a.id];
    final t = await a.thumbnailDataWithSize(const ThumbnailSize(260, 260));
    if (_thumbs.length > 400) _thumbs.clear();
    _thumbs[a.id] = t;
    return t;
  }

  Widget _tab(IconData icon, String label, bool active, VoidCallback? onTap) => GestureDetector(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap();
              },
        behavior: HitTestBehavior.opaque,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 25, color: active ? C.accent : C.sub2),
          const SizedBox(height: 3),
          AutoText(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: active ? FontWeight.w700 : FontWeight.w500, color: active ? C.accent : C.sub2)),
        ]),
      );

  void _toggle(AssetEntity a) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_picked.contains(a)) {
        _picked.remove(a);
      } else if (_picked.length < 10) {
        _picked.add(a);
        _fileOf(a);
      } else {
        toast(context, context.tr('حداکثر ۱۰ مورد', 'Up to 10 items'));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    return SizedBox(
      // most of the screen at once (no dragging it up to see the photos)
      height: h * 0.86,
      child: Column(children: [
        const SizedBox(height: 10),
        Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3))),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(children: [
            AutoText(context.tr('گالری', 'Gallery'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
            const Spacer(),
            if (_picked.isNotEmpty) AutoText(context.tr('${num2(_picked.length, true)} انتخاب', '${_picked.length} selected'), style: TextStyle(color: C.sub)),
          ]),
        ),
        Expanded(
          child: Stack(children: [
          Positioned.fill(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(2, 0, 2, 90),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2),
                  itemCount: _assets.length,
                  itemBuilder: (_, i) {
                    final a = _assets[i];
                    final n = _picked.indexOf(a);
                    return GestureDetector(
                      onTap: () => _toggle(a),
                      child: Stack(fit: StackFit.expand, children: [
                        FutureBuilder<Uint8List?>(
                          future: _thumb(a),
                          initialData: _thumbs[a.id],
                          builder: (_, snap) => snap.data == null ? Container(color: C.field) : Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true),
                        ),
                        AnimatedContainer(duration: const Duration(milliseconds: 160), color: n >= 0 ? const Color(0x55000000) : Colors.transparent),
                        if (a.type == AssetType.video)
                          Positioned(
                            left: 6,
                            bottom: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(color: const Color(0x8C000000), borderRadius: BorderRadius.circular(8)),
                              child: AutoText('${a.videoDuration.inMinutes}:${(a.videoDuration.inSeconds % 60).toString().padLeft(2, '0')}',
                                  style: const TextStyle(color: Colors.white, fontSize: 12)),
                            ),
                          ),
                        Positioned(
                          top: 6,
                          right: 6,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            // a dark fill and a shadow: visible on white screenshots too
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: n >= 0 ? C.accent : const Color(0x66000000),
                              border: Border.all(color: Colors.white, width: 2),
                              boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 4)],
                            ),
                            child: n >= 0 ? AutoText('${n + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)) : null,
                          ),
                        ),
                      ]),
                    );
                  },
                ),
          ),
          PositionedDirectional(
            end: 16,
            bottom: 14 + (widget.tabs.isEmpty ? MediaQuery.paddingOf(context).bottom : 0),
            child: _nextButton(),
          ),
          ]),
        ),
        if (widget.tabs.isNotEmpty)
          SafeArea(
            top: false,
            child: Container(
              decoration: BoxDecoration(border: Border(top: BorderSide(color: C.line))),
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 4),
              // up to 5 fill the width; more (sales tools) scroll sideways, 66 px each
              child: widget.tabs.length < 5
                  ? Row(children: [
                      Expanded(child: _tab(Icons.photo_library_rounded, context.tr('گالری', 'Gallery'), true, null)),
                      for (final t in widget.tabs) Expanded(child: _tab(t.$2, t.$3, false, () => Navigator.of(context).pop(t.$1))),
                    ])
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: [
                        SizedBox(width: 66, child: _tab(Icons.photo_library_rounded, context.tr('گالری', 'Gallery'), true, null)),
                        for (final t in widget.tabs) SizedBox(width: 66, child: _tab(t.$2, t.$3, false, () => Navigator.of(context).pop(t.$1))),
                      ]),
                    ),
            ),
          ),
      ]),
    );
  }

  /// Telegram-style: a round button with the count, bottom corner, answers the tap at once.
  Widget _nextButton() {
    final n = _picked.length;
    return AnimatedScale(
      scale: n == 0 ? 0 : 1,
      duration: const Duration(milliseconds: 200),
      curve: n == 0 ? Curves.easeIn : Curves.easeOutBack,
      child: Semantics(
        button: true,
        label: context.tr('بعدی', 'Next'),
        child: Tap(
          scale: 0.9,
          onTap: _next,
          child: Stack(clipBehavior: Clip.none, children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle, boxShadow: [BoxShadow(color: C.accent.withAlpha(90), blurRadius: 16, offset: const Offset(0, 6))]),
              alignment: Alignment.center,
              child: _going
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 26),
            ),
            if (n > 0)
              PositionedDirectional(
                top: -2,
                start: -2,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 22),
                  height: 22,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.accent, width: 1.6)),
                  child: AutoText(num2(n, context.isFa), style: TextStyle(color: C.accent, fontSize: 12, fontWeight: FontWeight.w800)),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Big preview of the chosen media: swipe through them, long-press and drag the
/// thumbnails to change the order (the first one is the cover), add a caption, send.
class MediaPreview extends StatefulWidget {
  const MediaPreview({super.key, required this.items, this.sendLabel, this.caption = true});

  final List<(String, bool)> items;
  final String? sendLabel;
  final bool caption;

  @override
  State<MediaPreview> createState() => _MediaPreviewState();
}

class _MediaPreviewState extends State<MediaPreview> {
  late final List<(String, bool)> _items = List.of(widget.items);
  final _caption = TextEditingController();
  final _pages = PageController();
  int _page = 0;
  bool _asFile = false;
  String? _note;
  Timer? _noteTimer;

  // videos go out smaller, like Telegram: 480 / 720 / 1080, or 0 = as they are
  int _quality = 720;
  final _vinfo = <String, (Duration, int)>{}; // path → (length, height)
  bool _preparing = false;
  double _prepared = 0;

  bool get _anyVideo => _items.any((x) => x.$2);

  static const _kbps = {480: 900, 720: 1700, 1080: 3500};

  /// Roughly how big the videos will be at this quality (MB).
  String _sizeAt(int q) {
    var bytes = 0.0;
    for (final it in _items.where((x) => x.$2)) {
      final orig = File(it.$1).existsSync() ? File(it.$1).lengthSync().toDouble() : 0.0;
      final info = _vinfo[it.$1];
      if (q == 0 || info == null) {
        bytes += orig;
      } else {
        final est = (_kbps[q]! + 96) * 1000 / 8 * info.$1.inMilliseconds / 1000;
        bytes += est < orig ? est : orig;
      }
    }
    final mb = bytes / (1024 * 1024);
    final s = mb < 10 ? mb.toStringAsFixed(1) : mb.toStringAsFixed(0);
    return context.isFa ? faDigits(s.replaceAll('.', '٫')) : s;
  }

  String _qLabel(int q) => q == 0 ? context.tr('اصلی', 'Original') : (context.isFa ? '${faDigits('$q')}p' : '${q}p');

  Future<void> _pickQuality() async {
    final maxH = _vinfo.values.fold<int>(0, (m, v) => v.$2 > m ? v.$2 : m);
    final opts = [480, 720, 1080].where((q) => maxH == 0 || q <= maxH + 60).toList()..add(0);
    final q = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: const Color(0xFF1E1E24),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: AutoText(context.tr('کیفیت ویدیو', 'Video quality'), style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
          ),
          for (final o in opts)
            ListTile(
              onTap: () => Navigator.pop(ctx, o),
              leading: Icon(o == _quality ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: o == _quality ? C.accent : Colors.white54),
              title: AutoText(_qLabel(o), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              trailing: AutoText(context.tr('حدود ${_sizeAt(o)} مگ', '~${_sizeAt(o)} MB'), style: const TextStyle(color: Colors.white60)),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (q != null && mounted) setState(() => _quality = q);
  }

  Future<void> _send() async {
    HapticFeedback.mediumImpact();
    var items = _items;
    if (_anyVideo && _quality > 0 && !_preparing) {
      setState(() {
        _preparing = true;
        _prepared = 0;
      });
      final dir = (await getTemporaryDirectory()).path;
      final vids = _items.where((x) => x.$2).length;
      var done = 0;
      final out = <(String, bool)>[];
      for (final it in _items) {
        if (!it.$2) {
          out.add(it);
          continue;
        }
        final info = _vinfo[it.$1];
        // already that small: as it is
        if (info != null && info.$2 > 0 && info.$2 <= _quality) {
          out.add(it);
        } else {
          final dst = '$dir/inzo_${DateTime.now().microsecondsSinceEpoch}_$_quality.mp4';
          final got = await InzoNative.compressVideo(it.$1, dst, _quality);
          final ok = got != null && File(got).existsSync() && File(got).lengthSync() > 0 && File(got).lengthSync() < File(it.$1).lengthSync();
          out.add(ok ? (got, true) : it);
        }
        done++;
        if (mounted) setState(() => _prepared = done / vids);
      }
      items = out;
      if (!mounted) return;
    }
    Navigator.of(context).pop<PickedMedia>((items, _caption.text.trim(), _asFile));
  }

  Future<void> _edit() async {
    final it = _items[_page];
    if (it.$2) {
      toast(context, context.tr('ویرایش ویدیو هنوز در دسترس نیست', 'Video editing is not available yet'));
      return;
    }
    final r = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => PhotoEditor(path: it.$1)));
    if (r != null && mounted) setState(() => _items[_page] = (r, false));
  }

  @override
  void dispose() {
    _noteTimer?.cancel();
    _caption.dispose();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(children: [
          Row(children: [
            IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, color: Colors.white)),
            const Spacer(),
            AutoText('${_page + 1} / ${_items.length}', style: const TextStyle(color: Colors.white70)),
            const Spacer(),
            IconButton(tooltip: context.tr('ویرایش', 'Edit'), onPressed: _edit, icon: const Icon(Icons.crop_rotate_rounded, color: Colors.white)),
            if (_items[_page].$2)
              GestureDetector(
                onTap: _pickQuality,
                child: Container(
                  margin: const EdgeInsets.only(right: 12, left: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(border: Border.all(color: Colors.white70), borderRadius: BorderRadius.circular(8)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    AutoText(_qLabel(_quality), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                    const SizedBox(width: 6),
                    AutoText(context.tr('${_sizeAt(_quality)} مگ', '${_sizeAt(_quality)} MB'), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ]),
                ),
              )
            else
            GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _asFile = !_asFile);
                // a small note under the top bar (it never covers the caption or Send, and goes away with this screen)
                _noteTimer?.cancel();
                setState(() => _note = _asFile ? context.tr('کیفیت اصلی (به‌صورت فایل)', 'Original quality (as a file)') : context.tr('فشرده، مثل عکس معمولی', 'Compressed, like a normal photo'));
                _noteTimer = Timer(const Duration(milliseconds: 1600), () {
                  if (mounted) setState(() => _note = null);
                });
              },
              child: Container(
                margin: const EdgeInsets.only(right: 12, left: 4),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: _asFile ? Colors.white : Colors.transparent, border: Border.all(color: Colors.white70), borderRadius: BorderRadius.circular(8)),
                child: AutoText('HD', style: TextStyle(color: _asFile ? Colors.black : Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
              ),
            ),
          ]),
          Expanded(
            child: Stack(children: [
            Positioned.fill(
            child: PageView.builder(
              controller: _pages,
              itemCount: _items.length,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (_, i) => _items[i].$2
                  ? _VideoPreview(
                      path: _items[i].$1,
                      onInfo: (d, h) {
                        if (mounted && _vinfo[_items[i].$1] == null) setState(() => _vinfo[_items[i].$1] = (d, h));
                      },
                    )
                  : InteractiveViewer(child: Center(child: Image.file(File(_items[i].$1), fit: BoxFit.contain))),
            ),
            ),
            Positioned(
              top: 8,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: AnimatedOpacity(
                    opacity: _note == null ? 0 : 1,
                    duration: const Duration(milliseconds: 160),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: const Color(0xCC2A2A31), borderRadius: BorderRadius.circular(14)),
                      child: AutoText(_note ?? '', style: const TextStyle(color: Colors.white, fontSize: 13)),
                    ),
                  ),
                ),
              ),
            ),
            ]),
          ),
          if (_items.length > 1)
            SizedBox(
              height: 74,
              child: ReorderableListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                itemCount: _items.length,
                onReorder: (from, to) {
                  HapticFeedback.mediumImpact();
                  setState(() {
                    if (to > from) to -= 1;
                    final x = _items.removeAt(from);
                    _items.insert(to, x);
                  });
                },
                proxyDecorator: (child, _, __) => Material(color: Colors.transparent, child: Transform.scale(scale: 1.08, child: child)),
                itemBuilder: (_, i) => GestureDetector(
                  key: ValueKey(_items[i].$1),
                  onTap: () => _pages.animateToPage(i, duration: const Duration(milliseconds: 260), curve: kEase),
                  child: Container(
                    width: 58,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: i == _page ? Colors.white : Colors.transparent, width: 2),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(fit: StackFit.expand, children: [
                      _items[i].$2 ? Container(color: const Color(0xFF2A2A31), child: const Icon(Icons.videocam_rounded, color: Colors.white)) : Image.file(File(_items[i].$1), fit: BoxFit.cover),
                      if (i == 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            color: const Color(0x99000000),
                            padding: const EdgeInsets.symmetric(vertical: 1),
                            child: AutoText(context.tr('کاور', 'Cover'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 12)),
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
          if (_items.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: AutoText(context.tr('برای جابه‌جایی، نگه دار و بکش', 'Hold and drag to reorder'), style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Row(children: [
              if (widget.caption)
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(color: const Color(0xFF2A2A31), borderRadius: BorderRadius.circular(22)),
                    child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
                      controller: _caption,
                      minLines: 1,
                      maxLines: 4,
                      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                      decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf(context.tr('کپشن…', 'Add a caption…')), hintStyle: const TextStyle(color: Colors.white54)),
                    )),
                  ),
                )
              else
                const Spacer(),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: _preparing ? null : _send,
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: squircle(color: C.accent, radius: 23),
                  alignment: Alignment.center,
                  child: Row(children: [
                    if (_preparing) ...[
                      SizedBox(width: 16, height: 16, child: CircularProgressIndicator(value: _prepared == 0 ? null : _prepared, strokeWidth: 2, color: Colors.white)),
                      const SizedBox(width: 8),
                      AutoText(context.tr('آماده‌سازی…', 'Preparing…'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    ] else ...[
                      AutoText(widget.sendLabel ?? context.tr('ارسال', 'Send'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 6),
                      const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 18),
                    ],
                  ]),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _VideoPreview extends StatefulWidget {
  const _VideoPreview({required this.path, this.onInfo});

  final String path;
  final void Function(Duration length, int height)? onInfo;

  @override
  State<_VideoPreview> createState() => _VideoPreviewState();
}

class _VideoPreviewState extends State<_VideoPreview> {
  late final VideoPlayerController _c = VideoPlayerController.file(File(widget.path));

  @override
  void initState() {
    super.initState();
    _c.initialize().then((_) {
      if (!mounted) return;
      final sz = _c.value.size;
      widget.onInfo?.call(_c.value.duration, (sz.height < sz.width ? sz.height : sz.width).round());
      setState(() {});
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_c.value.isInitialized) return const Center(child: CircularProgressIndicator(color: Colors.white));
    return GestureDetector(
      onTap: () => setState(() => _c.value.isPlaying ? _c.pause() : _c.play()),
      child: Center(child: AspectRatio(aspectRatio: _c.value.aspectRatio, child: VideoPlayer(_c))),
    );
  }
}

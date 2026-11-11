import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';

/// Picked media in the chosen order: (file path, is video), plus the caption.
typedef PickedMedia = (List<(String, bool)>, String);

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
    final files = await ImagePicker().pickMultipleMedia();
    if (files.isEmpty || !context.mounted) return null;
    final list = [for (final f in files) (f.path, _isVideo(f.path))];
    return Navigator.of(context).push<PickedMedia>(MaterialPageRoute(builder: (_) => MediaPreview(items: list, sendLabel: sendLabel, caption: caption)));
  }
  final chosen = await showModalBottomSheet<List<AssetEntity>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => const _GallerySheet(),
  );
  if (chosen == null || chosen.isEmpty || !context.mounted) return null;
  final items = <(String, bool)>[];
  for (final a in chosen) {
    // iCloud photos are fetched to the phone first, so uploads never start from a missing file.
    final f = await a.file ?? await a.originFile;
    if (f != null && f.existsSync()) items.add((f.path, a.type == AssetType.video));
  }
  if (items.isEmpty || !context.mounted) return null;
  return Navigator.of(context).push<PickedMedia>(MaterialPageRoute(builder: (_) => MediaPreview(items: items, sendLabel: sendLabel, caption: caption)));
}

bool _isVideo(String p) {
  final l = p.toLowerCase();
  return l.endsWith('.mp4') || l.endsWith('.mov') || l.endsWith('.m4v');
}

class _GallerySheet extends StatefulWidget {
  const _GallerySheet();

  @override
  State<_GallerySheet> createState() => _GallerySheetState();
}

class _GallerySheetState extends State<_GallerySheet> {
  List<AssetEntity> _assets = [];
  final _picked = <AssetEntity>[];
  final _thumbs = <String, Uint8List?>{};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final paths = await PhotoManager.getAssetPathList(onlyAll: true, type: RequestType.common);
      if (paths.isNotEmpty) _assets = await paths.first.getAssetListPaged(page: 0, size: 150);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<Uint8List?> _thumb(AssetEntity a) async {
    if (_thumbs.containsKey(a.id)) return _thumbs[a.id];
    final t = await a.thumbnailDataWithSize(const ThumbnailSize(260, 260));
    _thumbs[a.id] = t;
    return t;
  }

  void _toggle(AssetEntity a) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_picked.contains(a)) {
        _picked.remove(a);
      } else if (_picked.length < 10) {
        _picked.add(a);
      } else {
        toast(context, context.tr('حداکثر ۱۰ مورد', 'Up to 10 items'));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    return SizedBox(
      height: h * 0.78,
      child: Column(children: [
        const SizedBox(height: 10),
        Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3))),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(children: [
            Text(context.tr('گالری', 'Gallery'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
            const Spacer(),
            if (_picked.isNotEmpty) Text(context.tr('${num2(_picked.length, true)} انتخاب', '${_picked.length} selected'), style: TextStyle(color: C.sub)),
          ]),
        ),
        Expanded(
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
                          builder: (_, snap) => snap.data == null ? Container(color: C.field) : Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true),
                        ),
                        AnimatedContainer(duration: const Duration(milliseconds: 150), color: n >= 0 ? const Color(0x55000000) : Colors.transparent),
                        if (a.type == AssetType.video)
                          Positioned(
                            left: 6,
                            bottom: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(color: const Color(0x8C000000), borderRadius: BorderRadius.circular(8)),
                              child: Text('${a.videoDuration.inMinutes}:${(a.videoDuration.inSeconds % 60).toString().padLeft(2, '0')}',
                                  style: const TextStyle(color: Colors.white, fontSize: 11)),
                            ),
                          ),
                        Positioned(
                          top: 6,
                          right: 6,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: n >= 0 ? C.accent : const Color(0x33000000),
                              border: Border.all(color: Colors.white, width: 1.6),
                            ),
                            child: n >= 0 ? Text('${n + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)) : null,
                          ),
                        ),
                      ]),
                    );
                  },
                ),
        ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: _picked.isEmpty ? 0 : 76,
          child: _picked.isEmpty
              ? null
              : SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: PrimaryButton(
                      label: context.tr('بعدی · ${num2(_picked.length, true)}', 'Next · ${_picked.length}'),
                      onTap: () => Navigator.of(context).pop(List<AssetEntity>.from(_picked)),
                    ),
                  ),
                ),
        ),
      ]),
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

  @override
  void dispose() {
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
            Text('${_page + 1} / ${_items.length}', style: const TextStyle(color: Colors.white70)),
            const SizedBox(width: 16),
          ]),
          Expanded(
            child: PageView.builder(
              controller: _pages,
              itemCount: _items.length,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (_, i) => _items[i].$2
                  ? _VideoPreview(path: _items[i].$1)
                  : InteractiveViewer(child: Center(child: Image.file(File(_items[i].$1), fit: BoxFit.contain))),
            ),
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
                  onTap: () => _pages.animateToPage(i, duration: const Duration(milliseconds: 250), curve: kEase),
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
                            child: Text(context.tr('کاور', 'Cover'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 10)),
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
              child: Text(context.tr('برای جابه‌جایی، نگه دار و بکش', 'Hold and drag to reorder'), style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Row(children: [
              if (widget.caption)
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(color: const Color(0xFF2A2A31), borderRadius: BorderRadius.circular(22)),
                    child: TextField(
                      controller: _caption,
                      minLines: 1,
                      maxLines: 4,
                      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                      style: const TextStyle(color: Colors.white, fontSize: 15.5),
                      decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: context.tr('کپشن…', 'Add a caption…'), hintStyle: const TextStyle(color: Colors.white54)),
                    ),
                  ),
                )
              else
                const Spacer(),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: () {
                  HapticFeedback.mediumImpact();
                  Navigator.of(context).pop<PickedMedia>((_items, _caption.text.trim()));
                },
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(23)),
                  alignment: Alignment.center,
                  child: Row(children: [
                    Text(widget.sendLabel ?? context.tr('ارسال', 'Send'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    const SizedBox(width: 6),
                    const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 18),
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
  const _VideoPreview({required this.path});

  final String path;

  @override
  State<_VideoPreview> createState() => _VideoPreviewState();
}

class _VideoPreviewState extends State<_VideoPreview> {
  late final VideoPlayerController _c = VideoPlayerController.file(File(widget.path));

  @override
  void initState() {
    super.initState();
    _c.initialize().then((_) {
      if (mounted) setState(() {});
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

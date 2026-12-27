import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../app_state.dart';
import '../channels/social.dart';
import '../data.dart';
import '../media/photo_editor.dart';
import '../server.dart';
import '../theme.dart';
import '../widgets.dart';
import '../team.dart';
import '../screens/team_widgets.dart';
import 'ig_tab.dart' show StoriesStrip, PostCommentsScreen;
import 'page_manager.dart' show PostRulesScreen;
import 'social_api.dart';
import 'social_widgets.dart';

/// Instagram's own blue (buttons on Instagram-style screens).
const igBlue = Color(0xFF0095F6);
const igGradient = LinearGradient(
  colors: [Color(0xFFFEDA75), Color(0xFFFA7E1E), Color(0xFFD62976), Color(0xFF962FBF), Color(0xFF4F5BD5)],
  begin: Alignment.bottomLeft,
  end: Alignment.topRight,
);

// ───────────────────────── Gallery (Instagram-style) ─────────────────────────

/// Instagram's "new post" gallery: a big preview on top, the gallery below,
/// tap to choose, the stacked-squares button to choose several (numbered).
/// Story mode: tall tiles and a camera tile first. Returns (path, isVideo) list.
Future<List<(String, bool)>> pickIgMedia(BuildContext context, {bool multi = false, bool story = false, bool videoOnly = false}) async {
  var access = false;
  try {
    access = (await PhotoManager.requestPermissionExtend()).hasAccess;
  } catch (_) {}
  if (!context.mounted) return const [];
  if (!access) {
    // no gallery access: the system picker
    final p = ImagePicker();
    if (videoOnly) {
      final v = await p.pickVideo(source: ImageSource.gallery);
      return v == null ? const [] : [(v.path, true)];
    }
    if (multi) {
      final l = await p.pickMultipleMedia(limit: 10, imageQuality: 90, maxWidth: 2560);
      return [for (final f in l) (f.path, _isVideoPath(f.path))];
    }
    final m = await p.pickMedia(imageQuality: 90, maxWidth: 2560);
    return m == null ? const [] : [(m.path, _isVideoPath(m.path))];
  }
  final r = await Navigator.of(context).push<List<(String, bool)>>(
    CupertinoPageRoute(fullscreenDialog: true, builder: (_) => _IgGallery(multi: multi, story: story, videoOnly: videoOnly)),
  );
  return r ?? const [];
}

bool _isVideoPath(String p) {
  final l = p.toLowerCase();
  return l.endsWith('.mp4') || l.endsWith('.mov') || l.endsWith('.m4v') || l.endsWith('.webm');
}

class _IgGallery extends StatefulWidget {
  const _IgGallery({required this.multi, required this.story, required this.videoOnly});

  final bool multi, story, videoOnly;

  @override
  State<_IgGallery> createState() => _IgGalleryState();
}

class _IgGalleryState extends State<_IgGallery> {
  List<AssetEntity> _assets = [];
  final _thumbs = <String, Uint8List?>{};
  final _picked = <AssetEntity>[];
  AssetEntity? _focus;
  Uint8List? _big;
  bool _multi = false;
  bool _loading = true;
  bool _resolving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final paths = await PhotoManager.getAssetPathList(onlyAll: true, type: widget.videoOnly ? RequestType.video : RequestType.common);
      if (paths.isNotEmpty) _assets = await paths.first.getAssetListPaged(page: 0, size: 240);
    } catch (_) {}
    if (!mounted) return;
    setState(() => _loading = false);
    if (_assets.isNotEmpty && !widget.story) _show(_assets.first);
  }

  Future<Uint8List?> _thumb(AssetEntity a) async {
    if (_thumbs.containsKey(a.id)) return _thumbs[a.id];
    final t = await a.thumbnailDataWithSize(const ThumbnailSize(300, 300));
    _thumbs[a.id] = t;
    return t;
  }

  Future<void> _show(AssetEntity a) async {
    setState(() => _focus = a);
    final b = await a.thumbnailDataWithSize(const ThumbnailSize(1080, 1080), quality: 90);
    if (mounted && _focus == a) setState(() => _big = b);
  }

  void _tap(AssetEntity a) {
    HapticFeedback.selectionClick();
    if (widget.story) {
      _finish([a]);
      return;
    }
    if (_multi) {
      setState(() {
        if (_picked.contains(a)) {
          if (_focus == a || _picked.length == 1) _picked.remove(a);
        } else if (_picked.length < 10) {
          _picked.add(a);
        }
      });
    }
    _show(a);
  }

  Future<void> _finish(List<AssetEntity> list) async {
    if (list.isEmpty || _resolving) return;
    setState(() => _resolving = true);
    final out = <(String, bool)>[];
    for (final a in list) {
      // iCloud photos come to the phone first
      final f = await a.file ?? await a.originFile;
      if (f != null && f.existsSync()) out.add((f.path, a.type == AssetType.video));
    }
    if (!mounted) return;
    setState(() => _resolving = false);
    if (out.isEmpty) {
      toast(context, tl('فایل باز نشد؛ اگه تو iCloud هست، اینترنت رو چک کن', 'The file didn’t open — if it’s in iCloud, check the internet'));
      return;
    }
    Navigator.of(context).pop(out);
  }

  Future<void> _camera() async {
    final p = ImagePicker();
    final x = await p.pickImage(source: ImageSource.camera, imageQuality: 92);
    if (x != null && mounted) Navigator.of(context).pop(<(String, bool)>[(x.path, false)]);
  }

  String _dur(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  Widget _tile(AssetEntity a) {
    final n = _picked.indexOf(a);
    final focused = _focus == a && !widget.story;
    return GestureDetector(
      onTap: () => _tap(a),
      child: Stack(fit: StackFit.expand, children: [
        FutureBuilder<Uint8List?>(
          future: _thumb(a),
          builder: (_, s) => s.data == null ? Container(color: const Color(0xFF1C1C1E)) : Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true),
        ),
        if (focused) Container(color: const Color(0x66FFFFFF)),
        if (a.type == AssetType.video)
          PositionedDirectional(
            bottom: 4,
            end: 5,
            child: Text(_dur(a.duration),
                textDirection: TextDirection.ltr,
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600, shadows: [Shadow(blurRadius: 4, color: Color(0x99000000))])),
          ),
        if (_multi)
          PositionedDirectional(
            top: 5,
            end: 5,
            child: Container(
              width: 21,
              height: 21,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: n >= 0 ? igBlue : const Color(0x33FFFFFF),
                border: Border.all(color: Colors.white, width: 1.4),
              ),
              child: n >= 0 ? Text('${n + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)) : null,
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final cols = widget.story ? 3 : 4;
    final title = widget.story ? tl('افزودن به استوری', 'Add to story') : (widget.videoOnly ? tl('ریلز جدید', 'New reel') : tl('پست جدید', 'New post'));
    final selected = _multi ? _picked : [if (_focus != null) _focus!];
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          SizedBox(
            height: 48,
            child: Row(children: [
              IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, color: Colors.white, size: 27)),
              Expanded(child: AutoText(title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700))),
              SizedBox(
                width: 64,
                child: widget.story
                    ? null
                    : _resolving
                        ? const Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: igBlue)))
                        : TextButton(
                            onPressed: selected.isEmpty ? null : () => _finish(selected),
                            child: AutoText(tl('بعدی', 'Next'), style: TextStyle(color: selected.isEmpty ? Colors.white38 : igBlue, fontSize: 16, fontWeight: FontWeight.w700)),
                          ),
              ),
            ]),
          ),
          if (!widget.story)
            SizedBox(
              width: w,
              height: w * (widget.videoOnly ? 1.1 : 1),
              child: ColoredBox(
                color: const Color(0xFF111113),
                child: _big == null
                    ? const SizedBox()
                    : Stack(fit: StackFit.expand, children: [
                        Image.memory(_big!, fit: BoxFit.cover, gaplessPlayback: true),
                        if (_focus?.type == AssetType.video)
                          const Center(child: Icon(Icons.play_circle_fill_rounded, size: 58, color: Color(0xCCFFFFFF))),
                      ]),
              ),
            ),
          SizedBox(
            height: 50,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(children: [
                AutoText(tl('اخیر', 'Recents'), style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(width: 2),
                const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 20),
                const Spacer(),
                if (widget.multi)
                  Tap(
                    scale: 0.9,
                    onTap: () => setState(() {
                      _multi = !_multi;
                      _picked.clear();
                      if (_multi && _focus != null) _picked.add(_focus!);
                    }),
                    child: Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(color: _multi ? igBlue : const Color(0xFF2C2C2E), borderRadius: BorderRadius.circular(16)),
                      child: Row(children: [
                        const Icon(Icons.copy_all_rounded, size: 17, color: Colors.white),
                        const SizedBox(width: 5),
                        AutoText(_multi ? '${faDigits('${_picked.length}')} انتخاب' : tl('انتخاب چندتایی', 'Select multiple'), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  ),
              ]),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator.adaptive())
                : GridView.builder(
                    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 8),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisSpacing: 1.5,
                      crossAxisSpacing: 1.5,
                      childAspectRatio: widget.story ? 9 / 16 : 1,
                    ),
                    itemCount: _assets.length + (widget.story ? 1 : 0),
                    itemBuilder: (_, i) {
                      if (widget.story && i == 0) {
                        return GestureDetector(
                          onTap: _camera,
                          child: Container(
                            color: const Color(0xFF1C1C1E),
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Icon(Icons.photo_camera_outlined, color: Colors.white, size: 32),
                              SizedBox(height: 6),
                              AutoText(tl('دوربین', 'Camera'), style: TextStyle(color: Colors.white, fontSize: 13)),
                            ]),
                          ),
                        );
                      }
                      return _tile(_assets[i - (widget.story ? 1 : 0)]);
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}

// ───────────────────────── Filters (Instagram classics) ─────────────────────────

/// 4×5 colour matrices, combined like CSS filters.
class _Cm {
  static List<double> identity() => [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0];

  static List<double> mul(List<double> a, List<double> b) {
    // a ∘ b: apply b first, then a
    final out = List<double>.filled(20, 0);
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 5; c++) {
        var v = 0.0;
        for (var k = 0; k < 4; k++) {
          v += a[r * 5 + k] * b[k * 5 + c];
        }
        if (c == 4) v += a[r * 5 + 4];
        out[r * 5 + c] = v;
      }
    }
    return out;
  }

  static List<double> brightness(double b) => [b, 0, 0, 0, 0, 0, b, 0, 0, 0, 0, 0, b, 0, 0, 0, 0, 0, 1, 0];

  static List<double> contrast(double c) {
    final o = 128 * (1 - c);
    return [c, 0, 0, 0, o, 0, c, 0, 0, o, 0, 0, c, 0, o, 0, 0, 0, 1, 0];
  }

  static List<double> saturate(double s) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    return [
      r * (1 - s) + s, g * (1 - s), b * (1 - s), 0, 0, //
      r * (1 - s), g * (1 - s) + s, b * (1 - s), 0, 0,
      r * (1 - s), g * (1 - s), b * (1 - s) + s, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  static List<double> sepia(double a) {
    final i = 1 - a;
    return [
      0.393 + 0.607 * i, 0.769 - 0.769 * i, 0.189 - 0.189 * i, 0, 0, //
      0.349 - 0.349 * i, 0.686 + 0.314 * i, 0.168 - 0.168 * i, 0, 0,
      0.272 - 0.272 * i, 0.534 - 0.534 * i, 0.131 + 0.869 * i, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  static List<double> chain(List<List<double>> steps) {
    var m = identity();
    for (final s in steps) {
      m = mul(s, m);
    }
    return m;
  }
}

/// The classic Instagram looks (CSSgram values).
final igFilters = <(String, List<double>?)>[
  ('Normal', null),
  ('Clarendon', _Cm.chain([_Cm.contrast(1.2), _Cm.saturate(1.35)])),
  ('Gingham', _Cm.chain([_Cm.brightness(1.05), _Cm.saturate(0.85), _Cm.contrast(0.92)])),
  ('Moon', _Cm.chain([_Cm.saturate(0), _Cm.contrast(1.1), _Cm.brightness(1.1)])),
  ('Lark', _Cm.chain([_Cm.contrast(0.9), _Cm.brightness(1.08), _Cm.saturate(1.1)])),
  ('Reyes', _Cm.chain([_Cm.sepia(0.22), _Cm.brightness(1.1), _Cm.contrast(0.85), _Cm.saturate(0.75)])),
  ('Juno', _Cm.chain([_Cm.sepia(0.2), _Cm.contrast(1.15), _Cm.brightness(1.1), _Cm.saturate(1.5)])),
  ('Slumber', _Cm.chain([_Cm.saturate(0.66), _Cm.brightness(1.05), _Cm.sepia(0.1)])),
  ('Crema', _Cm.chain([_Cm.sepia(0.35), _Cm.contrast(1.1), _Cm.brightness(1.08), _Cm.saturate(0.9)])),
  ('Ludwig', _Cm.chain([_Cm.contrast(1.05), _Cm.saturate(1.15), _Cm.brightness(1.03)])),
  ('Aden', _Cm.chain([_Cm.brightness(1.15), _Cm.saturate(0.85), _Cm.contrast(0.9), _Cm.sepia(0.08)])),
  ('Perpetua', _Cm.chain([_Cm.contrast(1.1), _Cm.brightness(1.2), _Cm.saturate(1.1)])),
];

Uint8List _pngToJpg(Uint8List png) {
  final i = img.decodePng(png);
  if (i == null) return png;
  return Uint8List.fromList(img.encodeJpg(i, quality: 92));
}

// ───────────────────────── Jalali date + time ─────────────────────────

/// A Persian (Jalali) date and time wheel, like iOS: day · hour · minute.
Future<DateTime?> pickJalaliDateTime(BuildContext context, {DateTime? initial, int days = 180}) {
  final now = DateTime.now();
  final first = DateTime(now.year, now.month, now.day);
  final start = initial ?? now.add(const Duration(hours: 1));
  var day = start.difference(first).inDays.clamp(0, days - 1);
  var hour = start.hour;
  var minute = (start.minute ~/ 5).clamp(0, 11);
  String dayLabel(int i) {
    final d = first.add(Duration(days: i));
    if (i == 0) return tl('امروز', 'Today');
    if (i == 1) return tl('فردا', 'Tomorrow');
    const names = ['دوشنبه', 'سه‌شنبه', 'چهارشنبه', 'پنج‌شنبه', 'جمعه', 'شنبه', 'یکشنبه'];
    return '${names[d.weekday - 1]} ${jalaliLabel(d)}';
  }

  Widget wheel(int count, int initialItem, String Function(int) label, ValueChanged<int> on, {double width = 80}) => SizedBox(
        width: width,
        child: CupertinoPicker(
          itemExtent: 38,
          scrollController: FixedExtentScrollController(initialItem: initialItem),
          selectionOverlay: const CupertinoPickerDefaultSelectionOverlay(background: Color(0x14808080)),
          onSelectedItemChanged: (i) {
            HapticFeedback.selectionClick();
            on(i);
          },
          children: [for (var i = 0; i < count; i++) Center(child: AutoText(label(i), style: TextStyle(fontSize: 17, color: C.ink)))],
        ),
      );

  return showModalBottomSheet<DateTime>(
    context: context,
    backgroundColor: C.card,
    shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (ctx) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 38, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3))),
          const SizedBox(height: 12),
          AutoText(tl('زمان انتشار', 'Publish time'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
          const SizedBox(height: 8),
          SizedBox(
            height: 190,
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Expanded(child: wheel(days, day, dayLabel, (i) => day = i, width: 200)),
                wheel(24, hour, (i) => faDigits(i.toString().padLeft(2, '0')), (i) => hour = i, width: 64),
                AutoText(':', style: TextStyle(fontSize: 20, color: C.sub)),
                wheel(12, minute, (i) => faDigits((i * 5).toString().padLeft(2, '0')), (i) => minute = i, width: 64),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          PrimaryButton(
            label: tl('تأیید', 'Confirm'),
            onTap: () {
              final d = first.add(Duration(days: day));
              final at = DateTime(d.year, d.month, d.day, hour, minute * 5);
              if (at.isBefore(DateTime.now().add(const Duration(minutes: 5)))) {
                toast(ctx, tl('زمان باید دست‌کم ۵ دقیقه بعد باشه', 'The time must be at least 5 minutes from now'));
                return;
              }
              Navigator.of(ctx).pop(at);
            },
          ),
        ]),
      ),
    ),
  );
}

String jalaliDateTime(DateTime t) => '${jalaliLabel(t)} · ${faDigits('${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}')}';

// ───────────────────────── Story studio ─────────────────────────

class _StoryText {
  _StoryText(this.text, this.color, {this.box = false});
  String text;
  Color color;
  bool box;
  Offset pos = const Offset(0.5, 0.45);
  double scale = 1;
  double rotation = 0;
}

/// A new story, made like on Instagram: pick (or shoot) a photo or video, swipe
/// for filters, add text (drag, pinch, rotate, drag to the bin), draw / crop /
/// blur, then «استوری شما» to share now or schedule it.
class StoryStudioScreen extends StatefulWidget {
  const StoryStudioScreen({super.key});

  @override
  State<StoryStudioScreen> createState() => _StoryStudioScreenState();
}

class _StoryStudioScreenState extends State<StoryStudioScreen> {
  final _frame = GlobalKey();
  String? _path;
  bool _video = false;
  VideoPlayerController? _player;
  int _filter = 0;
  String? _filterName;
  Timer? _filterTimer;
  final _texts = <_StoryText>[];
  _StoryText? _moving;
  bool _overBin = false;
  double _startScale = 1, _startRot = 0;
  bool _busy = false;
  String _progress = '';
  bool _muted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _pick(first: true));
  }

  @override
  void dispose() {
    _player?.dispose();
    _filterTimer?.cancel();
    super.dispose();
  }

  Future<void> _pick({bool first = false}) async {
    final r = await pickIgMedia(context, story: true);
    if (!mounted) return;
    if (r.isEmpty) {
      if (first) Navigator.of(context).pop();
      return;
    }
    final (path, video) = r.first;
    _player?.dispose();
    _player = null;
    setState(() {
      _path = path;
      _video = video;
      _filter = 0;
      _texts.clear();
    });
    if (video) {
      final p = VideoPlayerController.file(File(path));
      _player = p;
      await p.initialize();
      await p.setLooping(true);
      await p.play();
      if (mounted) setState(() {});
    }
  }

  void _swipeFilter(double velocity) {
    if (_video || _path == null) return;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final dir = (velocity < 0) != rtl ? 1 : -1;
    final next = (_filter + dir) % igFilters.length;
    HapticFeedback.selectionClick();
    setState(() {
      _filter = next < 0 ? next + igFilters.length : next;
      _filterName = igFilters[_filter].$1;
    });
    _filterTimer?.cancel();
    _filterTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => _filterName = null);
    });
  }

  Future<void> _addText([_StoryText? edit]) async {
    final r = await Navigator.of(context).push<_StoryText?>(PageRouteBuilder(
      opaque: false,
      barrierColor: const Color(0x99000000),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, __, ___) => _TextComposer(initial: edit),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
    if (!mounted) return;
    setState(() {
      if (edit != null) {
        if (r == null || r.text.trim().isEmpty) {
          _texts.remove(edit);
        } else {
          edit
            ..text = r.text
            ..color = r.color
            ..box = r.box;
        }
      } else if (r != null && r.text.trim().isNotEmpty) {
        _texts.add(r);
      }
    });
  }

  Future<void> _edit() async {
    final p = _path;
    if (p == null || _video) return;
    final r = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => PhotoEditor(path: p)));
    if (r != null && mounted) setState(() => _path = r);
  }

  /// The finished picture (photo + filter + text) as a JPEG, 1080 wide.
  Future<String?> _render() async {
    if (_video) return _path;
    if (_filter == 0 && _texts.isEmpty) return _path;
    final b = _frame.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (b == null) return _path;
    final image = await b.toImage(pixelRatio: 1080 / b.size.width);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return _path;
    final jpg = await compute(_pngToJpg, data.buffer.asUint8List());
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/story_${DateTime.now().millisecondsSinceEpoch}.jpg');
    await f.writeAsBytes(jpg);
    return f.path;
  }

  Future<void> _share({bool schedule = false}) async {
    if (_path == null || _busy) return;
    DateTime? when;
    if (schedule) {
      when = await pickJalaliDateTime(context);
      if (when == null || !mounted) return;
    }
    final f = File(_path!);
    if (f.existsSync() && f.lengthSync() > 25 * 1024 * 1024) {
      toast(context, tl('فایل بیشتر از ۲۵ مگابایته', 'The file is over 25 MB'));
      return;
    }
    setState(() {
      _busy = true;
      _progress = tl('آماده‌سازی…', 'Preparing…');
    });
    try {
      final out = await _render();
      if (out == null) throw ApiError(0, 'render', tl('تصویر ساخته نشد', 'The image couldn’t be made'));
      if (mounted) setState(() => _progress = tl('آپلود…', 'Uploading…'));
      final url = await SocialApi.upload(out);
      if (mounted) setState(() => _progress = when == null ? tl('در حال انتشار…', 'Publishing…') : tl('در حال زمان‌بندی…', 'Scheduling…'));
      await SocialApi.publish({
        'kind': 'story',
        'media': [
          {'url': url, 'type': _video ? 'video' : 'image'},
        ],
        if (_video && _muted) 'mute': true,
        if (when != null) 'schedule': when.toUtc().toIso8601String(),
      });
      StoriesStrip.reset();
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop();
      showHint(context, when == null ? tl('استوری منتشر شد ✓', 'Story published ✓') : tl('استوری برای ${jalaliDateTime(when)} زمان‌بندی شد ✓', 'Story scheduled for ${jalaliDateTime(when)} ✓'));
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, tl('منتشر نشد؛ دوباره امتحان کن', 'Didn’t publish — try again'));
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _media() {
    final p = _path;
    if (p == null) return const ColoredBox(color: Colors.black);
    if (_video) {
      final c = _player;
      if (c == null || !c.value.isInitialized) return const ColoredBox(color: Colors.black, child: Center(child: CircularProgressIndicator.adaptive()));
      return FittedBox(fit: BoxFit.cover, child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c)));
    }
    final image = Image.file(File(p), fit: BoxFit.cover, gaplessPlayback: true);
    final m = igFilters[_filter].$2;
    return m == null ? image : ColorFiltered(colorFilter: ColorFilter.matrix(m), child: image);
  }

  Widget _round(IconData icon, VoidCallback onTap, {String? label}) => Tap(
        scale: 0.88,
        label: label,
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: const BoxDecoration(color: Color(0x59000000), shape: BoxShape.circle),
          child: Icon(icon, color: Colors.white, size: 22),
        ),
      );

  Widget _textTool() => Tap(
        scale: 0.88,
        label: tl('متن', 'Text'),
        onTap: () => _addText(),
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: Color(0x59000000), shape: BoxShape.circle),
          child: const Text('Aa', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (!context.store.can(Perm.publish)) return NoAccess(Perm.publish);
    final size = MediaQuery.sizeOf(context);
    final store = context.store;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(children: [
          // the story itself (what gets shared)
          Positioned.fill(
            bottom: 70,
            child: Center(
              child: AspectRatio(
                aspectRatio: 9 / 16,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: GestureDetector(
                    onHorizontalDragEnd: (d) {
                      if ((d.primaryVelocity ?? 0).abs() > 150) _swipeFilter(d.primaryVelocity!);
                    },
                    onTap: _texts.isEmpty && !_video ? () => _addText() : null,
                    child: LayoutBuilder(builder: (context, box) {
                      final fs = Size(box.maxWidth, box.maxHeight);
                      return RepaintBoundary(
                        key: _frame,
                        child: Stack(fit: StackFit.expand, children: [
                          _media(),
                          for (final t in _texts)
                            Positioned(
                              left: t.pos.dx * fs.width,
                              top: t.pos.dy * fs.height,
                              child: FractionalTranslation(
                                translation: const Offset(-0.5, -0.5),
                                child: GestureDetector(
                                  onTap: () => _addText(t),
                                  onScaleStart: (_) {
                                    _startScale = t.scale;
                                    _startRot = t.rotation;
                                    setState(() => _moving = t);
                                  },
                                  onScaleUpdate: (d) {
                                    final bin = d.focalPoint.dy > size.height - 150;
                                    if (bin != _overBin) HapticFeedback.selectionClick();
                                    setState(() {
                                      _overBin = bin;
                                      t.pos = Offset(
                                        (t.pos.dx + d.focalPointDelta.dx / fs.width).clamp(0.0, 1.0),
                                        (t.pos.dy + d.focalPointDelta.dy / fs.height).clamp(0.0, 1.0),
                                      );
                                      t.scale = (_startScale * d.scale).clamp(0.4, 4.0);
                                      t.rotation = _startRot + d.rotation;
                                    });
                                  },
                                  onScaleEnd: (_) => setState(() {
                                    if (_overBin) _texts.remove(t);
                                    _overBin = false;
                                    _moving = null;
                                  }),
                                  child: Transform.rotate(
                                    angle: t.rotation,
                                    child: Transform.scale(scale: t.scale, child: _StoryTextView(t: t, maxWidth: fs.width * 0.85)),
                                  ),
                                ),
                              ),
                            ),
                        ]),
                      );
                    }),
                  ),
                ),
              ),
            ),
          ),
          // filter name while swiping (like Instagram)
          Positioned.fill(
            bottom: 70,
            child: IgnorePointer(
              child: Center(
                child: AnimatedOpacity(
                  opacity: _filterName == null ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: Text(_filterName ?? '',
                      style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w600, shadows: [Shadow(blurRadius: 10, color: Color(0x99000000))])),
                ),
              ),
            ),
          ),
          if (_moving == null) ...[
            PositionedDirectional(top: 10, start: 12, child: _round(Icons.close_rounded, () => Navigator.of(context).pop(), label: tl('بستن', 'Close'))),
            PositionedDirectional(
              top: 10,
              end: 12,
              child: Column(children: [
                if (!_video) ...[
                  _textTool(),
                  const SizedBox(height: 12),
                  _round(Icons.brush_rounded, _edit, label: tl('طراحی و برش', 'Draw & crop')),
                  const SizedBox(height: 12),
                  _round(Icons.auto_awesome_rounded, () => _swipeFilter(-1), label: tl('فیلتر', 'Filter')),
                ] else ...[
                  _round(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, () {
                    setState(() => _muted = !_muted);
                    _player?.setVolume(_muted ? 0 : 1);
                  }, label: tl('صدا', 'Sound')),
                ],
                const SizedBox(height: 12),
                _round(Icons.photo_library_outlined, () => _pick(), label: tl('عوض کردن', 'Change')),
              ]),
            ),
          ],
          if (_moving != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 86,
              child: Center(
                child: AnimatedScale(
                  scale: _overBin ? 1.25 : 1,
                  duration: const Duration(milliseconds: 160),
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: _overBin ? const Color(0xFFFF3B30) : const Color(0x66000000), border: Border.all(color: Colors.white, width: 1.5)),
                    child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
                  ),
                ),
              ),
            ),
          if (_video && _path != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 76,
              child: Center(child: AutoText(tl('روی ویدیو، متن و فیلتر فعلاً گذاشته نمی‌شه', 'Text and filters can’t be added to videos yet'), style: TextStyle(color: Colors.white54, fontSize: 12))),
            ),
          // bottom: «استوری شما» · schedule · send
          Positioned(
            left: 12,
            right: 12,
            bottom: 8,
            child: Row(children: [
              Expanded(
                child: Tap(
                  scale: 0.96,
                  onTap: () => _share(),
                  child: Container(
                    height: 46,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(color: const Color(0xFF262628), borderRadius: BorderRadius.circular(24)),
                    child: Row(children: [
                      Container(
                        width: 34,
                        height: 34,
                        padding: const EdgeInsets.all(1.6),
                        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: igGradient),
                        child: Container(
                          decoration: const BoxDecoration(color: Color(0xFF262628), shape: BoxShape.circle),
                          padding: const EdgeInsets.all(1.6),
                          child: ClipOval(child: NetThumb(url: store.social?.ig?.picture, size: 28, circle: true, fallback: const Icon(Icons.person_rounded, color: Colors.white54, size: 18))),
                        ),
                      ),
                      const SizedBox(width: 8),
                      AutoText(tl('استوری شما', 'Your story'), style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Tap(
                scale: 0.94,
                onTap: () => _share(schedule: true),
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(color: const Color(0xFF262628), borderRadius: BorderRadius.circular(24)),
                  child: Row(children: [
                    Icon(Icons.schedule_rounded, color: Colors.white, size: 19),
                    SizedBox(width: 6),
                    AutoText(tl('زمان‌بندی', 'Schedule'), style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
              const SizedBox(width: 8),
              Tap(
                scale: 0.9,
                label: tl('انتشار', 'Share'),
                onTap: () => _share(),
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  child: Icon(Directionality.of(context) == TextDirection.rtl ? Icons.arrow_back_rounded : Icons.arrow_forward_rounded, color: Colors.black),
                ),
              ),
            ]),
          ),
          if (_busy)
            Positioned.fill(
              child: ColoredBox(
                color: const Color(0x99000000),
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const CircularProgressIndicator.adaptive(),
                    const SizedBox(height: 14),
                    AutoText(_progress, style: const TextStyle(color: Colors.white, fontSize: 14)),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class _StoryTextView extends StatelessWidget {
  const _StoryTextView({required this.t, required this.maxWidth});

  final _StoryText t;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final onBox = t.box ? (t.color.computeLuminance() > 0.6 ? Colors.black : Colors.white) : t.color;
    return Container(
      constraints: BoxConstraints(maxWidth: maxWidth),
      padding: EdgeInsets.symmetric(horizontal: t.box ? 12 : 2, vertical: t.box ? 6 : 0),
      decoration: t.box ? BoxDecoration(color: t.color, borderRadius: BorderRadius.circular(10)) : null,
      child: Text(
        t.text,
        textAlign: TextAlign.center,
        textDirection: dirOf(t.text),
        style: TextStyle(
          color: onBox,
          fontSize: 28,
          fontWeight: FontWeight.w800,
          height: 1.3,
          shadows: t.box ? null : const [Shadow(color: Color(0x66000000), blurRadius: 6)],
        ),
      ),
    );
  }
}

/// Instagram's text tool: type in the middle, pick a colour, tap the "A" to put it on a box.
class _TextComposer extends StatefulWidget {
  const _TextComposer({this.initial});

  final _StoryText? initial;

  @override
  State<_TextComposer> createState() => _TextComposerState();
}

class _TextComposerState extends State<_TextComposer> {
  late final _ctrl = TextEditingController(text: widget.initial?.text ?? '');
  late Color _color = widget.initial?.color ?? Colors.white;
  late bool _box = widget.initial?.box ?? false;

  static const _colors = [
    Colors.white, Colors.black, Color(0xFF0095F6), Color(0xFF58C322), Color(0xFFFDCB5C), Color(0xFFFD8D32), //
    Color(0xFFED4956), Color(0xFFD10869), Color(0xFFA307BA), Color(0xFF8A7BFF),
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _done() => Navigator.of(context).pop(_StoryText(_ctrl.text.trim(), _color, box: _box));

  @override
  Widget build(BuildContext context) {
    final onBox = _box ? (_color.computeLuminance() > 0.6 ? Colors.black : Colors.white) : _color;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(children: [
          Row(children: [
            const SizedBox(width: 8),
            Tap(
              scale: 0.9,
              onTap: () => setState(() => _box = !_box),
              child: Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: _box ? Colors.white : Colors.transparent, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white, width: 1.6)),
                child: Text('A', style: TextStyle(color: _box ? Colors.black : Colors.white, fontWeight: FontWeight.w800, fontSize: 18)),
              ),
            ),
            const Spacer(),
            TextButton(onPressed: _done, child: AutoText(tl('تمام', 'Done'), style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700))),
          ]),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: IntrinsicWidth(
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: _box ? 12 : 0, vertical: _box ? 6 : 0),
                    decoration: _box ? BoxDecoration(color: _color, borderRadius: BorderRadius.circular(10)) : null,
                    child: TextField(textDirection: fieldDir(),
                      controller: _ctrl,
                      autofocus: true,
                      maxLines: null,
                      textAlign: TextAlign.center,
                      cursorColor: onBox,
                      style: TextStyle(color: onBox, fontSize: 30, fontWeight: FontWeight.w800, height: 1.3),
                      decoration: const InputDecoration(border: InputBorder.none, isCollapsed: true),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
              for (final c in _colors)
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _color = c);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: _color == c ? 32 : 26,
                    height: _color == c ? 32 : 26,
                    margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
                    decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 6),
        ]),
      ),
    );
  }
}

// ───────────────────────── Page search ─────────────────────────

/// Look up any business / creator page by username: its profile and recent posts.
class PageSearchScreen extends StatefulWidget {
  const PageSearchScreen({super.key, this.username});

  final String? username;

  @override
  State<PageSearchScreen> createState() => _PageSearchScreenState();
}

class _PageSearchScreenState extends State<PageSearchScreen> {
  final _ctrl = TextEditingController();
  PageLookup? _page;
  String? _error;
  bool _busy = false;
  List<String> _recent = [];

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _recent = p.getStringList('ig_recent_pages') ?? []);
    });
    final u = widget.username;
    if (u != null && u.isNotEmpty) {
      _ctrl.text = u;
      WidgetsBinding.instance.addPostFrameCallback((_) => _search(u));
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _search(String q) async {
    final name = q.trim().replaceAll('@', '').replaceAll(RegExp(r'^https?://(www\.)?instagram\.com/'), '').split('/').first.split('?').first;
    if (name.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final p = await SocialApi.lookup(name);
      if (!mounted) return;
      _recent = [name, ..._recent.where((x) => x != name)].take(12).toList();
      unawaited(SharedPreferences.getInstance().then((s) => s.setStringList('ig_recent_pages', _recent)));
      setState(() => _page = p);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _busy = false);
  }

  String _n(int? v) {
    if (v == null) return '—';
    if (v >= 1000000) return '${faDigits((v / 1000000).toStringAsFixed(1)).replaceAll('.', '٫')}M';
    if (v >= 10000) return '${faDigits((v / 1000).toStringAsFixed(1)).replaceAll('.', '٫')}K';
    return faDigits('$v');
  }

  Widget _stat(String label, int? v) => Expanded(
        child: Column(children: [
          Text(_n(v), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
          const SizedBox(height: 1),
          AutoText(label, style: TextStyle(fontSize: 13, color: C.sub2)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final p = _page;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 14, 6),
            child: Row(children: [
              IconButton(onPressed: () => Navigator.of(context).pop(), icon: Icon(context.isFa ? Icons.arrow_forward_ios_rounded : Icons.arrow_back_ios_new_rounded, size: 20, color: C.ink)),
              Expanded(
                child: Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: squircle(color: C.field, radius: 12),
                  child: Row(children: [
                    Icon(Icons.search_rounded, size: 20, color: C.sub),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        autofocus: widget.username == null,
                        textDirection: TextDirection.ltr,
                        autocorrect: false,
                        textInputAction: TextInputAction.search,
                        onSubmitted: _search,
                        style: TextStyle(fontSize: 16, color: C.ink),
                        decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: tl('یوزرنیم پیج', 'Page username'), hintStyle: TextStyle(color: C.sub, fontSize: 15)),
                      ),
                    ),
                    if (_busy) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  ]),
                ),
              ),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
              if (_error != null)
                SocialMessage(icon: Icons.person_search_rounded, title: tl('پیدا نشد', 'Not found'), body: _error)
              else if (p == null) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 6),
                  child: AutoText(tl('پیج‌های کسب‌وکار و کریتور رو می‌شه دید (اینستاگرام پیج‌های شخصی رو به برنامه‌ها نشون نمی‌ده).', 'Business and creator pages can be viewed (Instagram doesn’t show personal pages to apps).'),
                      style: TextStyle(fontSize: 13, color: C.sub, height: 1.6)),
                ),
                if (_recent.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
                    child: AutoText(tl('اخیر', 'Recents'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
                  ),
                for (final r in _recent)
                  Tap(
                    scale: 0.99,
                    onTap: () {
                      _ctrl.text = r;
                      _search(r);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      child: Row(children: [
                        Container(width: 40, height: 40, decoration: BoxDecoration(color: C.field, shape: BoxShape.circle), child: Icon(Icons.history_rounded, color: C.sub)),
                        const SizedBox(width: 12),
                        Expanded(child: Text(r, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink))),
                      ]),
                    ),
                  ),
              ] else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Row(children: [
                    Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: C.line2)),
                      child: NetThumb(url: p.picture, size: 80, circle: true, fallback: Icon(Icons.person_rounded, size: 40, color: C.sub3)),
                    ),
                    const SizedBox(width: 18),
                    _stat(tl('پست', 'Post'), p.mediaCount),
                    _stat(tl('فالوور', 'Followers'), p.followers),
                    _stat(tl('فالووینگ', 'Following'), p.follows),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if ((p.name ?? '').isNotEmpty) AutoText(p.name!, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
                    Text('@${p.username}', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 14, color: C.sub)),
                    if ((p.bio ?? '').isNotEmpty) ...[
                      const SizedBox(height: 4),
                      AutoText(p.bio!, style: TextStyle(fontSize: 14, color: C.text2, height: 1.5)),
                    ],
                    if ((p.website ?? '').isNotEmpty)
                      Tap(
                        onTap: () => launchUrl(Uri.parse(p.website!.startsWith('http') ? p.website! : 'https://${p.website!}'), mode: LaunchMode.externalApplication),
                        child: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(p.website!, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 14, color: Color(0xFF00376B), fontWeight: FontWeight.w600)),
                        ),
                      ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: SizedBox(
                    height: 34,
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: C.field, foregroundColor: C.ink, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                      onPressed: () => launchUrl(Uri.parse('https://instagram.com/${p.username}'), mode: LaunchMode.externalApplication),
                      child: AutoText(tl('باز کردن تو اینستاگرام', 'Open in Instagram'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
                if (p.media.isEmpty)
                  SocialMessage(icon: Icons.grid_off_rounded, title: tl('پستی نیومد', 'No posts came in'))
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 1.5, crossAxisSpacing: 1.5, childAspectRatio: 0.8),
                    itemCount: p.media.length,
                    itemBuilder: (_, i) {
                      final m = p.media[i];
                      return GestureDetector(
                        onTap: m.permalink == null ? null : () => launchUrl(Uri.parse(m.permalink!), mode: LaunchMode.externalApplication),
                        child: Stack(fit: StackFit.expand, children: [
                          LayoutBuilder(builder: (_, b) => NetThumb(url: m.thumb, size: b.maxWidth, height: b.maxHeight, radius: 0)),
                          if (m.kind == PostKind.reel)
                            const PositionedDirectional(top: 6, end: 6, child: Icon(Icons.movie_rounded, size: 16, color: Colors.white, shadows: [Shadow(blurRadius: 6, color: Color(0x88000000))])),
                        ]),
                      );
                    },
                  ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

// ───────────────────────── Mentions / tags ─────────────────────────

/// Posts your page is tagged in (from other pages).
class IgTagsScreen extends StatefulWidget {
  const IgTagsScreen({super.key});

  @override
  State<IgTagsScreen> createState() => _IgTagsScreenState();
}

class _IgTagsScreenState extends State<IgTagsScreen> {
  List<SocialMedia>? _list;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await SocialApi.tags();
      if (mounted) setState(() => _list = l);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _list;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          BackHeader(title: tl('منشن‌ها و تگ‌ها', 'Mentions & tags')),
          Expanded(
            child: RefreshIndicator.adaptive(
              onRefresh: _load,
              child: _error != null && l == null
                  ? ListView(children: [SocialMessage(icon: Icons.cloud_off_rounded, title: tl('نیومد', 'Didn’t load'), body: _error, action: tl('دوباره', 'Retry'), onAction: _load)])
                  : l == null
                      ? const Center(child: CircularProgressIndicator.adaptive())
                      : l.isEmpty
                          ? ListView(children: [
                              SocialMessage(icon: Icons.alternate_email_rounded, title: tl('هنوز کسی پیجت رو تو پستش تگ نکرده', 'Nobody has tagged your page in a post yet'), body: tl('منشن‌های استوری هم تو دایرکت‌ها و تب کامنت‌ها میان.', 'Story mentions show up in Messages and Comments too.')),
                            ])
                          : GridView.builder(
                              padding: const EdgeInsets.fromLTRB(2, 2, 2, 40),
                              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 1.5, crossAxisSpacing: 1.5, childAspectRatio: 0.8),
                              itemCount: l.length,
                              itemBuilder: (_, i) {
                                final m = l[i];
                                return GestureDetector(
                                  onTap: m.permalink == null ? null : () => launchUrl(Uri.parse(m.permalink!), mode: LaunchMode.externalApplication),
                                  child: LayoutBuilder(builder: (_, b) => NetThumb(url: m.thumb, size: b.maxWidth, height: b.maxHeight, radius: 0)),
                                );
                              },
                            ),
            ),
          ),
        ]),
      ),
    );
  }
}

// ───────────────────────── Story numbers ─────────────────────────

/// One of your live stories: big preview, its numbers, and its smart DMs.
Future<void> showStoryInsights(BuildContext context, SocialMedia st) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.card,
    shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (ctx) => _StoryInsights(st: st),
  );
}

class _StoryInsights extends StatefulWidget {
  const _StoryInsights({required this.st});

  final SocialMedia st;

  @override
  State<_StoryInsights> createState() => _StoryInsightsState();
}

class _StoryInsightsState extends State<_StoryInsights> {
  Map<String, int>? _n;
  String? _error;

  @override
  void initState() {
    super.initState();
    SocialApi.storyInsights(widget.st.id).then((v) {
      if (mounted) setState(() => _n = v);
    }, onError: (Object e) {
      if (mounted) setState(() => _error = e is ApiError ? e.message : tl('آمار نیومد', 'Insights didn’t load'));
    });
  }

  Widget _num(String label, String key, IconData icon) => Expanded(
        child: Column(children: [
          Icon(icon, size: 20, color: C.sub2),
          const SizedBox(height: 4),
          Text(_n == null ? '…' : faDigits('${_n![key] ?? 0}'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
          AutoText(label, style: TextStyle(fontSize: 12, color: C.sub)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 38, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3))),
          const SizedBox(height: 14),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            NetThumb(url: st.thumb, size: 84, height: 150, radius: 14),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(tl('استوری', 'Story'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
                if (st.at != null) AutoText(tl('${listTime(st.at!, true)} · تا ${faDigits('${24 - DateTime.now().difference(st.at!).inHours.clamp(0, 24)}')} ساعت دیگه', '${listTime(st.at!, false)} · ${24 - DateTime.now().difference(st.at!).inHours.clamp(0, 24)} h left'), style: TextStyle(fontSize: 13, color: C.sub)),
                const SizedBox(height: 14),
                if (_error != null)
                  AutoText(_error!, style: TextStyle(fontSize: 13, color: C.sub, height: 1.5))
                else
                  Row(children: [
                    _num(tl('دیده‌شده', 'Views'), 'reach', Icons.visibility_outlined),
                    _num(tl('جواب', 'Replies'), 'replies', Icons.reply_rounded),
                    _num(tl('اشتراک', 'Shares'), 'shares', Icons.send_outlined),
                  ]),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          if (!context.store.settings.personal) PrimaryButton(
            label: tl('دایرکت هوشمند برای این استوری', 'Auto-DM for this story'),
            icon: Icons.auto_awesome_rounded,
            onTap: () {
              Navigator.of(context).pop();
              Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => PostRulesScreen(post: st)));
            },
          ),
        ]),
      ),
    );
  }
}

// ───────────────────────── Contact profile (Instagram) ─────────────────────────

/// The top of an Instagram customer's profile: big photo, handle, follows-you,
/// blue tick, and a way to open them in Instagram (like Telegram's profile).
class IgProfileHeader extends StatelessWidget {
  const IgProfileHeader({super.key, required this.conv});

  final Conversation conv;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final cust = store.customer(conv.customerId);
    final handle = cust.handle ?? cust.name;
    final isHandle = RegExp(r'^[A-Za-z0-9._]{1,30}$').hasMatch(handle);
    final follows = SocialAdapter.follows(conv);
    final verified = SocialAdapter.verified(conv);
    final w = MediaQuery.sizeOf(context).width;
    final photo = cust.photoPath;
    final a = store.socialFor(Channel.ig);

    Widget row(IconData icon, String title, String? value, {VoidCallback? onTap, Color? color}) => Tap(
          scale: 0.99,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              Icon(icon, size: 21, color: color ?? C.sub2),
              const SizedBox(width: 12),
              Expanded(child: AutoText(title, style: TextStyle(fontSize: 16, color: color ?? C.ink))),
              if (value != null) AutoText(value, style: TextStyle(fontSize: 14, color: C.sub)),
            ]),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          height: w * 0.86,
          child: Stack(fit: StackFit.expand, children: [
            if (photo != null && File(photo).existsSync())
              GestureDetector(
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _FullPhoto(path: photo))),
                child: Image.file(File(photo), fit: BoxFit.cover),
              )
            else
              Container(
                color: cust.tintColor,
                alignment: Alignment.center,
                child: AutoText(handle.isEmpty ? '?' : handle.characters.first.toUpperCase(), style: TextStyle(fontSize: 90, fontWeight: FontWeight.w700, color: cust.inkColor)),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(18, 46, 18, 14),
                decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xA6000000)])),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(
                      child: Text(cust.show(fa),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textDirection: dirOf(cust.show(fa)),
                          style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700)),
                    ),
                    if (verified) ...[const SizedBox(width: 6), const Icon(Icons.verified_rounded, color: igBlue, size: 21)],
                  ]),
                  const SizedBox(height: 2),
                  AutoText(
                    [
                      if (isHandle && handle != cust.name) '@$handle',
                      follows == null ? tl('اینستاگرام', 'Instagram') : (follows ? tl('پیجت رو فالو کرده', 'Follows your page') : tl('پیجت رو فالو نکرده', 'Doesn’t follow your page')),
                    ].join(' · '),
                    style: const TextStyle(color: Color(0xDDFFFFFF), fontSize: 14),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      Container(
        decoration: squircle(color: C.group, radius: 16),
        child: Column(children: [
          if (isHandle)
            GestureDetector(
              onLongPress: () {
                Clipboard.setData(ClipboardData(text: handle));
                HapticFeedback.mediumImpact();
                toast(context, tl('کپی شد', 'Copied'));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('@$handle', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 16, color: C.ink)),
                      const SizedBox(height: 2),
                      AutoText(tl('یوزرنیم', 'Username'), style: TextStyle(fontSize: 13, color: C.accent)),
                    ]),
                  ),
                ]),
              ),
            ),
          row(Icons.open_in_new_rounded, tl('باز کردن پیجش تو اینستاگرام', 'Open their page in Instagram'), null,
              color: C.accent,
              onTap: () => launchUrl(Uri.parse(isHandle ? 'https://instagram.com/$handle' : (a?.openInApp(conv) ?? 'https://instagram.com')), mode: LaunchMode.externalApplication)),
          if (isHandle)
            row(Icons.storefront_outlined, tl('دیدن پست‌هاش (اگه پیج کسب‌وکاره)', 'See their posts (business pages)'), null,
                onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => PageSearchScreen(username: handle)))),
        ]),
      ),
    ]);
  }
}

class _FullPhoto extends StatelessWidget {
  const _FullPhoto({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          onTap: () => Navigator.of(context).pop(),
          onVerticalDragEnd: (_) => Navigator.of(context).pop(),
          child: Center(child: InteractiveViewer(child: Image.file(File(path)))),
        ),
      );
}

/// Opens a post's comments (for "mentions" etc.).
void openPostComments(BuildContext context, SocialMedia m) => Navigator.of(context).push(CupertinoPageRoute<void>(
    builder: (_) => PostCommentsScreen(postId: m.id, thumb: m.thumb, kind: m.kind, permalink: m.permalink, caption: m.caption)));

/// Remote file for a chat attachment (used by "open in Instagram").
Future<void> openLink(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

/// Server ping so the import stays used even when nothing else here needs it.
bool get socialReady => Server.hasSession;

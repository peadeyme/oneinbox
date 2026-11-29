import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:inzo_native/inzo_native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../assistant/companion.dart';
import '../assistant/companion_ui.dart';
import '../media.dart';
import '../media_widgets.dart' show audioForPlayback, audioForRecording, micPermission, saveToGallery, shareFile;
import '../server.dart' show ApiError;
import '../theme.dart';
import '../tools.dart';
import '../widgets.dart';
import 'home_shell.dart';

/// Studio → Assistant: the companion's switch, ready-made tools (background,
/// sharper photo, voice → text, translate, text → voice, text in a photo) and
/// a short list of what you made lately.
class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

/// One thing a tool made (kept a week, newest first).
class _Made {
  _Made(this.kind, this.title, this.at, {this.path, this.text});

  final String kind; // 'bg' | 'sharp' | 'voice' | 'translate' | 'speak' | 'scan'
  final String title;
  final DateTime at;
  final String? path;
  final String? text;

  Map<String, dynamic> toJson() => {'k': kind, 't': title, 'at': at.millisecondsSinceEpoch, if (path != null) 'p': path, if (text != null) 'x': text};
  static _Made? fromJson(Map<String, dynamic> j) {
    final at = DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0);
    if (DateTime.now().difference(at).inDays > 7) return null;
    return _Made('${j['k']}', '${j['t']}', at, path: j['p'] as String?, text: j['x'] as String?);
  }
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _made = <_Made>[];
  bool _all = false;
  String? _busy; // what's being made right now

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final list = (jsonDecode(p.getString('studio_made') ?? '[]') as List).whereType<Map<String, dynamic>>().map(_Made.fromJson).whereType<_Made>();
      if (!mounted) return;
      setState(() => _made
        ..clear()
        ..addAll(list.where((m) => m.path == null || File(m.path!).existsSync())));
    } catch (_) {}
  }

  Future<void> _keep(_Made m) async {
    setState(() {
      _made.insert(0, m);
      if (_made.length > 20) _made.removeRange(20, _made.length);
    });
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('studio_made', jsonEncode(_made.map((m) => m.toJson()).toList()));
    } catch (_) {}
  }

  // ───────────── the tools ─────────────

  List<(String, IconData, String, String, Color, bool)> _tools(BuildContext context) => [
        ('bg', Icons.auto_fix_high_rounded, context.tr('حذف پس‌زمینه', 'Remove background'), context.tr('عکستو بفرست', 'Send your photo'), const Color(0xFFFF2D73), Tools.removeBg),
        ('sharp', Icons.hd_rounded, context.tr('کیفیت عکس', 'Sharper photo'), context.tr('عکس کم‌کیفیت رو بهتر کن', 'Make a blurry photo sharp'), const Color(0xFF0A84FF), Tools.upscale),
        ('voice', Icons.record_voice_over_rounded, context.tr('ویس به متن', 'Voice → text'), context.tr('همین الان بگو یا ویس بده', 'Speak now or pick a voice'), const Color(0xFFFF9500), Tools.voiceText),
        ('translate', Icons.translate_rounded, context.tr('ترجمه', 'Translate'), context.tr('فارسی ⇄ انگلیسی و…', 'Persian ⇄ English and more'), const Color(0xFF30C15A), Tools.translate),
        ('speak', Icons.campaign_rounded, context.tr('متن به صدا', 'Text → voice'), context.tr('برای استوری و پیام', 'For stories and messages'), const Color(0xFF7C69F0), Tools.speakOn),
        ('scan', Icons.document_scanner_rounded, context.tr('متن داخل عکس', 'Text in a photo'), context.tr('مثلاً شماره‌پیگیری رسید', 'e.g. a receipt’s tracking number'), const Color(0xFF8E8E93), InzoNative.canScanText),
      ];

  Future<void> _run(String kind) async {
    if (_busy != null) return;
    HapticFeedback.selectionClick();
    switch (kind) {
      case 'bg':
      case 'sharp':
        final path = await _photo();
        if (path == null || !mounted) return;
        await _work(kind == 'bg' ? context.tr('حذف پس‌زمینه…', 'Removing the background…') : context.tr('بهتر کردن کیفیت…', 'Making it sharper…'), () async {
          final out = kind == 'bg' ? await Tools.removeBackground(path) : await Tools.upscaleImage(path);
          await _keep(_Made(kind, kind == 'bg' ? context.tr('بدون پس‌زمینه', 'No background') : context.tr('عکس باکیفیت', 'Sharper photo'), DateTime.now(), path: out));
          if (mounted) _result(_made.first);
        });
      case 'scan':
        final path = await _photo();
        if (path == null || !mounted) return;
        await _work(context.tr('خوندن متن…', 'Reading the text…'), () async {
          final lines = await InzoNative.recognizeText(path) ?? const [];
          final text = lines.join('\n').trim();
          if (text.isEmpty) throw ApiError(404, 'empty', context.tr('متنی توی عکس پیدا نشد', 'No text found in the photo'));
          await _keep(_Made('scan', context.tr('متن عکس', 'Text in photo'), DateTime.now(), text: text));
          if (mounted) _result(_made.first);
        });
      case 'voice':
        final path = await _voice();
        if (path == null || !mounted) return;
        await _work(context.tr('ویس به متن…', 'Voice → text…'), () async {
          final text = await Tools.transcribe('studio_${DateTime.now().millisecondsSinceEpoch}', path, language: '', keep: false);
          await _keep(_Made('voice', context.tr('متن ویس', 'Voice text'), DateTime.now(), text: text));
          if (mounted) _result(_made.first);
        });
      case 'translate':
      case 'speak':
        final text = await _ask(kind == 'translate' ? context.tr('متنی که ترجمه بشه', 'Text to translate') : context.tr('متنی که خونده بشه', 'Text to read aloud'));
        if (text == null || text.trim().isEmpty || !mounted) return;
        if (kind == 'translate') {
          final to = Tools.isPersian(text) ? 'en' : 'fa';
          await _work(context.tr('ترجمه…', 'Translating…'), () async {
            final out = await Tools.translateText('studio_${DateTime.now().millisecondsSinceEpoch}', text, to);
            await _keep(_Made('translate', context.tr('ترجمه', 'Translation'), DateTime.now(), text: out));
            if (mounted) _result(_made.first);
          });
        } else {
          await _work(context.tr('ساختن صدا…', 'Making the voice…'), () async {
            final tmp = await Tools.speak(text, fa: Tools.isPersian(text));
            final keep = '${Media.docs.isNotEmpty ? Media.docs : (await getTemporaryDirectory()).path}/inzo_voice_${DateTime.now().millisecondsSinceEpoch}.mp3';
            await File(tmp).copy(keep);
            await _keep(_Made('speak', text.length > 40 ? '${text.substring(0, 40)}…' : text, DateTime.now(), path: keep));
            if (mounted) _result(_made.first);
          });
        }
    }
  }

  Future<void> _work(String label, Future<void> Function() job) async {
    setState(() => _busy = label);
    try {
      await job();
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, context.tr('نشد؛ دوباره امتحان کن', 'That didn’t work — try again'));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// «عکستو بفرست»: gallery or camera.
  Future<String?> _photo() async {
    final camera = await _choose(context.tr('عکستو بفرست', 'Send your photo'), [
      (Icons.photo_library_rounded, context.tr('از گالری', 'From Photos'), false),
      (Icons.photo_camera_rounded, context.tr('با دوربین', 'Take a photo'), true),
    ]);
    if (camera == null) return null;
    return Media.pick(camera: camera);
  }

  /// A voice: record it now (tap to stop), or pick a saved / forwarded voice file.
  Future<String?> _voice() async {
    final now = await _choose(context.tr('ویستو بده', 'Give me the voice'), [
      (Icons.mic_rounded, context.tr('همین الان بگو', 'Record now'), true),
      (Icons.audio_file_rounded, context.tr('یه فایل صوتی انتخاب کن', 'Pick an audio file'), false),
    ]);
    if (now == null) return null;
    if (!now) {
      final r = await FilePicker.platform.pickFiles(type: FileType.audio);
      return r?.files.firstOrNull?.path;
    }
    if (!await micPermission()) return null;
    await audioForRecording();
    final path = '${(await getTemporaryDirectory()).path}/studio_${DateTime.now().millisecondsSinceEpoch}.m4a';
    if (!await InzoNative.capStart(path)) {
      await audioForPlayback();
      if (mounted) toast(context, context.tr('میکروفون در دسترس نیست', 'The microphone isn’t available'));
      return null;
    }
    if (!mounted) return null;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: C.card,
      isDismissible: false,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const NokteFace(size: 64),
            const SizedBox(height: 12),
            AutoText(context.tr('دارم ضبط می‌کنم… حرفت تموم شد بزن «تموم»', 'Recording… tap “Done” when you finish'), textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: C.ink)),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: AutoText(context.tr('لغو', 'Cancel'), style: TextStyle(color: C.sub)))),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: C.accent),
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: AutoText(context.tr('تموم', 'Done'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
    await InzoNative.capStop();
    await audioForPlayback();
    return ok == true ? path : null;
  }

  Future<T?> _choose<T>(String title, List<(IconData, String, T)> options) => showModalBottomSheet<T>(
        context: context,
        backgroundColor: C.card,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
        builder: (ctx) => SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(padding: const EdgeInsets.all(16), child: AutoText(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink))),
            for (final o in options)
              ListTile(leading: Icon(o.$1, color: C.accent), title: AutoText(o.$2, style: TextStyle(color: C.ink)), onTap: () => Navigator.of(ctx).pop(o.$3)),
            const SizedBox(height: 8),
          ]),
        ),
      );

  Future<String?> _ask(String hint) async {
    final ctrl = TextEditingController();
    final r = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: ctrl,
            autofocus: true,
            minLines: 2,
            maxLines: 6,
            style: TextStyle(fontSize: 15.5, color: C.ink),
            decoration: InputDecoration(hintText: hint, hintStyle: TextStyle(color: C.sub), filled: true, fillColor: C.field, border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none)),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: C.accent),
              onPressed: () => Navigator.of(ctx).pop(ctrl.text),
              child: AutoText(context.tr('انجام بده', 'Go'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ),
          ),
        ]),
      ),
    );
    ctrl.dispose();
    return r;
  }

  /// What came out: a picture to save / share, a sound to play / share, or text to copy.
  void _result(_Made m) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText(m.title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
            const SizedBox(height: 12),
            if (m.path != null && (m.kind == 'bg' || m.kind == 'sharp'))
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.45),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Container(color: C.field, child: Image.file(File(m.path!), fit: BoxFit.contain)),
                ),
              ),
            if (m.text != null)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.4),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: squircle(color: C.field, radius: 16),
                  child: SingleChildScrollView(child: SelectableText(m.text!, style: TextStyle(fontSize: 15, color: C.ink, height: 1.6))),
                ),
              ),
            const SizedBox(height: 14),
            Row(children: [
              if (m.text != null)
                Expanded(
                  child: _action(Icons.copy_rounded, context.tr('کپی', 'Copy'), () {
                    Clipboard.setData(ClipboardData(text: m.text!));
                    toast(ctx, context.tr('کپی شد', 'Copied'));
                  }),
                ),
              if (m.path != null && (m.kind == 'bg' || m.kind == 'sharp'))
                Expanded(child: _action(Icons.download_rounded, context.tr('ذخیره', 'Save'), () => saveToGallery(ctx, m.path!, video: false))),
              if (m.path != null)
                Expanded(child: Builder(builder: (b) => _action(Icons.ios_share_rounded, context.tr('بفرست…', 'Send…'), () => shareFile(b, m.path!)))),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _action(IconData icon, String label, VoidCallback onTap) => Tap(
        onTap: onTap,
        child: Container(
          height: 46,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          decoration: squircle(color: C.accentSoft, radius: 23),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 18, color: C.accent),
            const SizedBox(width: 6),
            AutoText(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.accent)),
          ]),
        ),
      );

  // ───────────── the page ─────────────

  Widget _companionCard() {
    return AnimatedBuilder(
      animation: Companion.I,
      builder: (context, _) {
        final on = Companion.I.on;
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: squircle(color: C.pulseBg, radius: 20),
          child: Row(children: [
            const NokteFace(size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(context.tr('دستیار همراه', 'Companion assistant'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
                const SizedBox(height: 2),
                AutoText(
                  on
                      ? context.tr('روشنه و گوش می‌ده؛ هرچی بگی همون رو انجام می‌ده', 'On and listening — it does what you say')
                      : context.tr('روشنش کن یا لوگوی بالای چت‌ها رو نگه دار', 'Turn it on, or hold the logo above your chats'),
                  style: TextStyle(fontSize: 12.5, color: C.sub, height: 1.5),
                ),
              ]),
            ),
            Switch.adaptive(
              value: on,
              activeTrackColor: C.accent,
              onChanged: (v) => v ? Companion.I.start(context) : Companion.I.stop(),
            ),
          ]),
        );
      },
    );
  }

  String _ago(DateTime at) {
    final m = DateTime.now().difference(at).inMinutes;
    final fa = context.isFa;
    if (m < 1) return fa ? 'الان' : 'now';
    if (m < 60) return fa ? '${num2(m, true)} دقیقه پیش' : '${m}m ago';
    if (m < 60 * 24) return fa ? '${num2(m ~/ 60, true)} ساعت پیش' : '${m ~/ 60}h ago';
    return fa ? '${num2(m ~/ (60 * 24), true)} روز پیش' : '${m ~/ (60 * 24)}d ago';
  }

  IconData _icon(String kind) => switch (kind) {
        'bg' => Icons.auto_fix_high_rounded,
        'sharp' => Icons.hd_rounded,
        'voice' => Icons.record_voice_over_rounded,
        'translate' => Icons.translate_rounded,
        'speak' => Icons.campaign_rounded,
        _ => Icons.document_scanner_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final tools = _tools(context).where((t) => t.$6).toList();
    final shown = _all ? _made : _made.take(3).toList();
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, GlassTabBar.reserved + 24), children: [
          if (!widget.embedded)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AutoText(context.tr('دستیار', 'Assistant'), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: C.ink)),
            ),
          _companionCard(),
          const SizedBox(height: 20),
          AutoText(context.tr('ابزارهای آماده', 'Ready-made tools'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.sub)),
          const SizedBox(height: 10),
          if (tools.isEmpty)
            AutoText(context.tr('ابزاری فعلاً روشن نیست', 'No tools are on right now'), style: TextStyle(fontSize: 13.5, color: C.sub))
          else
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.35,
              children: [
                for (final t in tools)
                  Tap(
                    scale: 0.97,
                    onTap: () => _run(t.$1),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: squircle(color: C.group, radius: 20),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(color: t.$5, borderRadius: BorderRadius.circular(10)),
                          child: Icon(t.$2, color: Colors.white, size: 19),
                        ),
                        const Spacer(),
                        AutoText(t.$3, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: C.ink)),
                        AutoText(t.$4, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: C.sub)),
                      ]),
                    ),
                  ),
              ],
            ),
          if (_busy != null) ...[
            const SizedBox(height: 14),
            Row(children: [
              SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: C.accent)),
              const SizedBox(width: 10),
              AutoText(_busy!, style: TextStyle(fontSize: 13.5, color: C.sub)),
            ]),
          ],
          if (_made.isNotEmpty) ...[
            const SizedBox(height: 20),
            Row(children: [
              AutoText(context.tr('اخیر', 'Recent'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.sub)),
              const Spacer(),
              if (_made.length > 3)
                Tap(
                  onTap: () => setState(() => _all = !_all),
                  child: AutoText(_all ? context.tr('کمتر', 'Less') : context.tr('همه', 'All'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: C.accent)),
                ),
            ]),
            const SizedBox(height: 4),
            for (final m in shown)
              Tap(
                onTap: () => _result(m),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(children: [
                    Icon(_icon(m.kind), size: 18, color: C.accent),
                    const SizedBox(width: 10),
                    Expanded(child: AutoText(m.text?.replaceAll('\n', ' ') ?? m.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: C.ink))),
                    const SizedBox(width: 8),
                    AutoText(_ago(m.at), style: TextStyle(fontSize: 12, color: C.sub)),
                  ]),
                ),
              ),
          ],
        ]),
      ),
    );
  }
}

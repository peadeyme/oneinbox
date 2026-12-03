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

/// The assistant's page: a chat (type, or tap the mic once), the voice mode
/// switch, ready-made tools (background, sharper photo, voice → text,
/// translate, text → voice, text in a photo) and what you made lately.
/// Hold the logo or the bottom bar: it opens with the keyboard up.
class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key, this.embedded = false});

  final bool embedded;

  /// Opens it as its own page, sliding up, keyboard ready.
  static void open(NavigatorState nav) {
    nav.popUntil((r) => r.isFirst);
    nav.push(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, __, ___) => const AssistantScreen(),
      // up from the bottom, and back down the same way (no fading ghost over the chats)
      transitionsBuilder: (_, a, __, child) => SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic)),
        child: child,
      ),
    ));
  }

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

/// One line of the conversation (kept while the app is open).
class _Turn {
  _Turn.mine(this.text) : mine = true;
  _Turn.answer() : mine = false, text = '';

  final bool mine;
  String text;
  CompanionCard? card;
  bool busy = true;
  String? done; // after "yes"
  bool declined = false;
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

  // ── the chat ──
  static final _turns = <_Turn>[]; // shared by the page and Studio's tab
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  bool _listening = false;
  bool _writing = false; // the voice is being turned into text
  double _level = 0;

  /// Menus and labels follow the app's language; what you ask and what it
  /// answers follow the work language (Settings › Appearance and language).
  bool get _fa => context.isFa;
  String _tr(String f, String e) => _fa ? f : e;

  @override
  void initState() {
    super.initState();
    _load();
    // its own page: straight to typing
    if (!widget.embedded) WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    Companion.I.stopDictating();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _ask(String raw) async {
    final text = raw.trim();
    if (text.isEmpty) return;
    HapticFeedback.lightImpact();
    final store = context.store;
    // answered in the language you wrote in (Persian unless it's plainly English)
    final fa = !RegExp(r'[A-Za-z]').hasMatch(text) || Tools.isPersian(text);
    final answer = _Turn.answer();
    setState(() {
      _input.clear();
      _turns.add(_Turn.mine(text)..busy = false);
      _turns.add(answer);
      while (_turns.length > 30) {
        _turns.removeAt(0);
      }
    });
    _down();
    final t0 = DateTime.now();
    // typed: a full answer (the voice mode keeps it short)
    final (reply, kind) = await Companion.think(store, text, fa, voice: false);
    final thinkMs = DateTime.now().difference(t0).inMilliseconds;
    // a «yes» to the last question
    final card = await Companion.I.act(reply, fa, store: store);
    if (!mounted) return;
    setState(() {
      answer.busy = false;
      answer.text = reply.say;
      answer.card = card;
    });
    Companion.I.timing('typed', kind, 0, thinkMs, 0);
    _down();
  }

  Future<void> _yes(_Turn t) async {
    final c = t.card;
    if (c == null || !c.asks || c.busy) return;
    HapticFeedback.mediumImpact();
    setState(() => c.busy = true);
    String said;
    try {
      said = await c.onYes!();
    } catch (_) {
      said = _tr('انجام نشد؛ دوباره امتحان کن', 'That didn’t work — try again');
    }
    if (!mounted) return;
    setState(() {
      c.busy = false;
      c.done = true;
      t.done = said;
    });
    _down();
  }

  void _no(_Turn t) {
    final c = t.card;
    if (c == null || !c.asks) return;
    final said = c.onNo?.call() ?? '';
    setState(() {
      c.done = true;
      t.declined = true;
      t.done = said.isEmpty ? null : said;
    });
  }

  /// Tap: listen → «دارم می‌نویسم…» → the words land in the box (you send them).
  Future<void> _mic() async {
    if (_writing) return;
    if (_listening) {
      Companion.I.stopDictating();
      return;
    }
    if (Companion.I.on) {
      toast(context, _tr('حالت صوتی روشنه؛ همین الان بگو', 'Voice mode is on — just say it'));
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();
    setState(() => _listening = true);
    final typed = _input.text.trimRight();
    final text = await Companion.I.listenOnce(
      onWords: (t) {
        if (!mounted || t.isEmpty) return;
        final v = typed.isEmpty ? t : '$typed $t';
        _input.value = TextEditingValue(text: v, selection: TextSelection.collapsed(offset: v.length));
      },
      onLevel: (l) {
        if (mounted) setState(() => _level = l);
      },
      onWriting: () {
        if (mounted) setState(() => _writing = true);
      },
    );
    if (!mounted) return;
    setState(() {
      _listening = false;
      _writing = false;
      _level = 0;
    });
    if (text == null) {
      toast(context, _tr('چیزی نشنیدم', 'I didn’t hear anything'));
      return;
    }
    // added to what was typed before the mic (the live words already showed there); never sent on its own
    final before = typed;
    final all = before.isEmpty ? text : '$before $text';
    _input.value = TextEditingValue(text: all, selection: TextSelection.collapsed(offset: all.length));
    HapticFeedback.lightImpact();
    _focus.requestFocus();
  }

  void _down() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
    });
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
        ('bg', Icons.auto_fix_high_rounded, _tr('حذف پس‌زمینه', 'Remove background'), _tr('عکستو بفرست', 'Send your photo'), const Color(0xFFFF2D73), Tools.removeBg),
        ('sharp', Icons.hd_rounded, _tr('کیفیت عکس', 'Sharper photo'), _tr('عکس کم‌کیفیت رو بهتر کن', 'Make a blurry photo sharp'), const Color(0xFF0A84FF), Tools.upscale),
        ('voice', Icons.record_voice_over_rounded, _tr('ویس به متن', 'Voice → text'), _tr('همین الان بگو یا ویس بده', 'Speak now or pick a voice'), const Color(0xFFFF9500), Tools.voiceText),
        ('translate', Icons.translate_rounded, _tr('ترجمه', 'Translate'), _tr('فارسی ⇄ انگلیسی و…', 'Persian ⇄ English and more'), const Color(0xFF30C15A), Tools.translate),
        ('speak', Icons.campaign_rounded, _tr('متن به صدا', 'Text → voice'), _tr('برای استوری و پیام', 'For stories and messages'), const Color(0xFF7C69F0), Tools.speakOn),
        ('scan', Icons.document_scanner_rounded, _tr('متن داخل عکس', 'Text in a photo'), _tr('مثلاً شماره‌پیگیری رسید', 'e.g. a receipt’s tracking number'), const Color(0xFF8E8E93), InzoNative.canScanText),
      ];

  Future<void> _run(String kind) async {
    if (_busy != null) return;
    HapticFeedback.selectionClick();
    switch (kind) {
      case 'bg':
      case 'sharp':
        final path = await _photo();
        if (path == null || !mounted) return;
        await _work(kind == 'bg' ? _tr('حذف پس‌زمینه…', 'Removing the background…') : _tr('بهتر کردن کیفیت…', 'Making it sharper…'), () async {
          final out = kind == 'bg' ? await Tools.removeBackground(path) : await Tools.upscaleImage(path);
          await _keep(_Made(kind, kind == 'bg' ? _tr('بدون پس‌زمینه', 'No background') : _tr('عکس باکیفیت', 'Sharper photo'), DateTime.now(), path: out));
          if (mounted) _result(_made.first);
        });
      case 'scan':
        final path = await _photo();
        if (path == null || !mounted) return;
        await _work(_tr('خوندن متن…', 'Reading the text…'), () async {
          final lines = await InzoNative.recognizeText(path) ?? const [];
          final text = lines.join('\n').trim();
          if (text.isEmpty) throw ApiError(404, 'empty', _tr('متنی توی عکس پیدا نشد', 'No text found in the photo'));
          await _keep(_Made('scan', _tr('متن عکس', 'Text in photo'), DateTime.now(), text: text));
          if (mounted) _result(_made.first);
        });
      case 'voice':
        final path = await _voice();
        if (path == null || !mounted) return;
        await _work(_tr('ویس به متن…', 'Voice → text…'), () async {
          final text = await Tools.transcribe('studio_${DateTime.now().millisecondsSinceEpoch}', path, language: '', keep: false);
          await _keep(_Made('voice', _tr('متن ویس', 'Voice text'), DateTime.now(), text: text));
          if (mounted) _result(_made.first);
        });
      case 'translate':
      case 'speak':
        final text = await _askText(kind == 'translate' ? _tr('متنی که ترجمه بشه', 'Text to translate') : _tr('متنی که خونده بشه', 'Text to read aloud'));
        if (text == null || text.trim().isEmpty || !mounted) return;
        if (kind == 'translate') {
          final to = Tools.isPersian(text) ? 'en' : 'fa';
          await _work(_tr('ترجمه…', 'Translating…'), () async {
            final out = await Tools.translateText('studio_${DateTime.now().millisecondsSinceEpoch}', text, to);
            await _keep(_Made('translate', _tr('ترجمه', 'Translation'), DateTime.now(), text: out));
            if (mounted) _result(_made.first);
          });
        } else {
          await _work(_tr('ساختن صدا…', 'Making the voice…'), () async {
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
      if (mounted) toast(context, _tr('نشد؛ دوباره امتحان کن', 'That didn’t work — try again'));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// «عکستو بفرست»: gallery or camera.
  Future<String?> _photo() async {
    final camera = await _choose(_tr('عکستو بفرست', 'Send your photo'), [
      (Icons.photo_library_rounded, _tr('از گالری', 'From Photos'), false),
      (Icons.photo_camera_rounded, _tr('با دوربین', 'Take a photo'), true),
    ]);
    if (camera == null) return null;
    return Media.pick(camera: camera);
  }

  /// A voice: record it now (tap to stop), or pick a saved / forwarded voice file.
  Future<String?> _voice() async {
    final now = await _choose(_tr('ویستو بده', 'Give me the voice'), [
      (Icons.mic_rounded, _tr('همین الان بگو', 'Record now'), true),
      (Icons.audio_file_rounded, _tr('یه فایل صوتی انتخاب کن', 'Pick an audio file'), false),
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
      if (mounted) toast(context, _tr('میکروفون در دسترس نیست', 'The microphone isn’t available'));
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
            AutoText(_tr('دارم ضبط می‌کنم… حرفت تموم شد بزن «تموم»', 'Recording… tap “Done” when you finish'), textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: C.ink)),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: AutoText(_tr('لغو', 'Cancel'), style: TextStyle(color: C.sub)))),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: C.accentFill),
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: AutoText(_tr('تموم', 'Done'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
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

  Future<String?> _askText(String hint) async {
    final ctrl = TextEditingController();
    final r = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(textDirection: fieldDir(),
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
              style: FilledButton.styleFrom(backgroundColor: C.accentFill),
              onPressed: () => Navigator.of(ctx).pop(ctrl.text),
              child: AutoText(_tr('انجام بده', 'Go'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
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
                  child: _action(Icons.copy_rounded, _tr('کپی', 'Copy'), () {
                    Clipboard.setData(ClipboardData(text: m.text!));
                    toast(ctx, _tr('کپی شد', 'Copied'));
                  }),
                ),
              if (m.path != null && (m.kind == 'bg' || m.kind == 'sharp'))
                Expanded(child: _action(Icons.download_rounded, _tr('ذخیره', 'Save'), () => saveToGallery(ctx, m.path!, video: false))),
              if (m.path != null)
                Expanded(child: Builder(builder: (b) => _action(Icons.ios_share_rounded, _tr('بفرست…', 'Send…'), () => shareFile(b, m.path!)))),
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

  /// The voice mode: on, it listens like Siri all over the app (the dot at the top).
  Widget _voiceButton() {
    return AnimatedBuilder(
      animation: Companion.I,
      builder: (context, _) {
        final on = Companion.I.on;
        return Tap(
          onTap: () => on ? Companion.I.askOff() : Companion.I.start(context),
          label: on ? _tr('حالت صوتی روشنه', 'Voice mode is on') : _tr('حالت صوتی', 'Voice mode'),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: on ? C.accent : C.accentSoft, borderRadius: BorderRadius.circular(17)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.graphic_eq_rounded, size: 18, color: on ? Colors.white : C.accent),
              const SizedBox(width: 6),
              AutoText(on ? _tr('صوتی روشنه', 'Voice on') : _tr('حالت صوتی', 'Voice mode'),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? Colors.white : C.accent)),
            ]),
          ),
        );
      },
    );
  }

  /// Tools and what you made, in a sheet (the chat stays clean).
  void _toolsSheet() {
    FocusManager.instance.primaryFocus?.unfocus();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
          child: StatefulBuilder(
            builder: (ctx, set) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 16, 16, 16), children: [
              AutoText(_tr('ابزارهای آماده', 'Ready-made tools'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
              const SizedBox(height: 12),
              _toolGrid(onRun: (k) {
                Navigator.of(ctx).pop();
                _run(k);
              }),
              ..._recent(ctx, set),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _toolGrid({required void Function(String kind) onRun}) {
    final tools = _tools(context).where((t) => t.$6).toList();
    if (tools.isEmpty) return AutoText(_tr('ابزاری فعلاً روشن نیست', 'No tools are on right now'), style: TextStyle(fontSize: 13.5, color: C.sub));
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.5,
      children: [
        for (final t in tools)
          Tap(
            scale: 0.97,
            onTap: () => onRun(t.$1),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: squircle(color: C.group, radius: 18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(color: t.$5, borderRadius: BorderRadius.circular(10)),
                  child: Icon(t.$2, color: Colors.white, size: 18),
                ),
                const Spacer(),
                AutoText(t.$3, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink)),
                AutoText(t.$4, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: C.sub)),
              ]),
            ),
          ),
      ],
    );
  }

  List<Widget> _recent(BuildContext ctx, StateSetter set) {
    if (_made.isEmpty) return const [];
    final shown = _all ? _made : _made.take(3).toList();
    return [
      const SizedBox(height: 18),
      Row(children: [
        AutoText(_tr('اخیر', 'Recent'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.sub)),
        const Spacer(),
        if (_made.length > 3)
          Tap(
            onTap: () {
              setState(() => _all = !_all);
              set(() {});
            },
            child: AutoText(_all ? _tr('کمتر', 'Less') : _tr('همه', 'All'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: C.accent)),
          ),
      ]),
      for (final m in shown)
        Tap(
          onTap: () {
            Navigator.of(ctx).pop();
            _result(m);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(children: [
              Icon(_icon(m.kind), size: 18, color: C.accent),
              const SizedBox(width: 10),
              Expanded(child: AutoText(m.text?.replaceAll('\n', ' ') ?? m.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: C.ink))),
              const SizedBox(width: 8),
              AutoText(_ago(m.at), style: TextStyle(fontSize: 12, color: C.sub)),
            ]),
          ),
        ),
    ];
  }

  String _ago(DateTime at) {
    final m = DateTime.now().difference(at).inMinutes;
    final fa = _fa;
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

  Widget _suggestions() {
    // things you'd say: in the work language
    final fa = context.store.workFa;
    final ideas = [
      fa ? 'کیا منتظر جوابن؟' : 'Who’s waiting for a reply?',
      fa ? 'فروش امروز چقدره؟' : 'How much did I sell today?',
      fa ? 'کی رسید فرستاده؟' : 'Who sent a receipt?',
      fa ? 'پیامای نخونده' : 'Unread messages',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Column(children: [
        const NokteFace(size: 64),
        const SizedBox(height: 10),
        AutoText(_tr('چی کار کنم برات؟', 'What can I do for you?'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
        const SizedBox(height: 4),
        AutoText(_tr('بنویس یا میکروفون رو بزن', 'Type, or tap the mic'), style: TextStyle(fontSize: 13, color: C.sub)),
        const SizedBox(height: 16),
        Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
          for (final i in ideas)
            Tap(
              onTap: () => _ask(i),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(18)),
                child: AutoText(i, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: C.accent)),
              ),
            ),
        ]),
      ]),
    );
  }

  Widget _bubble(_Turn t) {
    if (t.mine) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Container(
          margin: const EdgeInsets.fromLTRB(56, 4, 12, 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(18)),
          child: AutoText(t.text, textDirection: dirOf(t.text), style: const TextStyle(fontSize: 15, color: Colors.white, height: 1.5)),
        ),
      );
    }
    final c = t.card;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: GestureDetector(
        // hold an answer to copy it (a caption, a translation…)
        onLongPress: t.busy || t.text.isEmpty
            ? null
            : () {
                Clipboard.setData(ClipboardData(text: [t.text, if (c != null && c.sub.isNotEmpty) c.sub].join('\n\n')));
                HapticFeedback.mediumImpact();
                toast(context, _tr('کپی شد', 'Copied'));
              },
        child: Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 40, 4),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(color: C.group, borderRadius: BorderRadius.circular(18)),
        child: t.busy
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                const NokteFace(size: 22),
                const SizedBox(width: 8),
                AutoText(_tr('یه لحظه…', 'One moment…'), style: TextStyle(fontSize: 14, color: C.sub)),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                AutoText(c?.title ?? t.text, textDirection: dirOf(c?.title ?? t.text), style: TextStyle(fontSize: 15, color: C.ink, height: 1.55)),
                if (c != null && c.sub.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  AutoText(c.sub, textDirection: dirOf(c.sub), style: TextStyle(fontSize: 13.5, color: C.sub, height: 1.55)),
                ],
                if (c != null && c.photo != null && File(c.photo!).existsSync()) ...[
                  const SizedBox(height: 8),
                  ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.file(File(c.photo!), height: 120, fit: BoxFit.cover, cacheHeight: 360)),
                ],
                if (c != null && c.items.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final it in c.items)
                      Tap(
                        onTap: it.convId == null ? null : () => Companion.I.openChat(it.convId!),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14)),
                          child: AutoText([it.title, if (it.convId == null && (it.trailing ?? '').isNotEmpty) it.trailing!].join(' · '),
                              maxLines: 1, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.ink)),
                        ),
                      ),
                  ]),
                ],
                if (c != null && c.onYes != null && t.done == null && !t.declined) ...[
                  const SizedBox(height: 10),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Tap(
                      onTap: c.busy ? null : () => _yes(t),
                      child: Container(
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(18)),
                        child: c.busy
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : AutoText(c.yes ?? _tr('آره', 'Yes'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tap(
                      onTap: () => _no(t),
                      child: Container(
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(18)),
                        child: AutoText(c.no ?? _tr('نه', 'No'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.accent)),
                      ),
                    ),
                  ]),
                ],
                if (t.done != null) ...[
                  const SizedBox(height: 6),
                  AutoText(t.done!, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: t.declined ? C.sub : const Color(0xFF2EAA5C))),
                ],
              ]),
        ),
      ),
    );
  }

  Widget _inputBar() {
    final hasText = _input.text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Tap(
          onTap: _toolsSheet,
          label: _tr('ابزارها', 'Tools'),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: C.field, shape: BoxShape.circle),
            child: Icon(Icons.apps_rounded, color: C.accent, size: 22),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: squircle(color: C.field, radius: 22),
            child: _listening
                ? Row(children: [
                    const NokteFace(size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AutoText(_writing ? _tr('دارم می‌نویسم…', 'Writing it down…') : _tr('دارم گوش می‌دم…', 'Listening…'),
                          style: TextStyle(fontSize: 15, color: C.accent)),
                    ),
                    if (_writing)
                      SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: C.accent))
                    else
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 70),
                        width: 40 * (0.2 + _level),
                        height: 4,
                        decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(2)),
                      ),
                  ])
                : EnterToSend(onSend: () {
                      if (_input.text.trim().isNotEmpty && !_writing) _ask(_input.text);
                    }, child: TextField(textDirection: fieldDir(),
                    controller: _input,
                    focusNode: _focus,
                    minLines: 1,
                    maxLines: 6,
                    // Enter = a new line; it's sent only with the button
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(fontSize: 15.5, color: C.ink, height: 1.4),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      border: InputBorder.none,
                      hintText: _tr('از دستیار بپرس…', 'Ask the assistant…'),
                      hintStyle: TextStyle(color: C.sub, fontSize: 15.5),
                    ),
                  )),
          ),
        ),
        const SizedBox(width: 8),
        Tap(
          onTap: _writing ? null : (hasText && !_listening ? () => _ask(_input.text) : _mic),
          label: hasText ? _tr('بفرست', 'Send') : _tr('بگو', 'Speak'),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle),
            child: Icon(hasText && !_listening ? Icons.arrow_upward_rounded : (_listening ? Icons.stop_rounded : Icons.mic_rounded), color: Colors.white, size: 22),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    final bottomGap = widget.embedded ? (kb > 0 ? kb : GlassTabBar.reserved) : (kb > 0 ? kb : MediaQuery.paddingOf(context).bottom);
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(widget.embedded ? 16 : 4, 4, 12, 4),
            child: Row(children: [
              if (!widget.embedded)
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: Icon(Icons.keyboard_arrow_down_rounded, color: C.ink, size: 28),
                  tooltip: _tr('بستن', 'Close'),
                ),
              if (!widget.embedded) AutoText(_tr('دستیار', 'Assistant'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: C.ink)),
              const Spacer(),
              _voiceButton(),
            ]),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: _turns.isEmpty
                  ? ListView(children: [_suggestions()])
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.only(top: 8, bottom: 8),
                      itemCount: _turns.length,
                      itemBuilder: (_, i) => _bubble(_turns[i]),
                    ),
            ),
          ),
          if (_busy != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Row(children: [
                SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: C.accent)),
                const SizedBox(width: 8),
                AutoText(_busy!, style: TextStyle(fontSize: 13, color: C.sub)),
              ]),
            ),
          AnimatedPadding(
            duration: const Duration(milliseconds: 120),
            padding: EdgeInsets.only(bottom: bottomGap),
            child: _inputBar(),
          ),
        ]),
      ),
    );
  }
}

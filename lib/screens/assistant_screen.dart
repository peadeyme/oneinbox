import 'dart:convert';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:inzo_native/inzo_native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../assistant/companion.dart';
import '../assistant/brain.dart' show AsstReply;
import '../assistant/companion_ui.dart';
import '../assistant/smart.dart';
import '../assistant/threads.dart';
import '../data.dart' show OrderStatus;
import '../media.dart';
import '../media_widgets.dart' show audioForPlayback, audioForRecording, micPermission, saveToGallery, shareFile;
import '../server.dart' show ApiError;
import '../theme.dart';
import '../tools.dart';
import '../ui_kit.dart';
import '../widgets.dart';
import '../ai/sales_agent.dart' show SalesAgent;
import 'assistant_history.dart';
import 'today_screen.dart' show TodayScreen;
import 'receipt_review_screen.dart' show ReceiptReviewScreen;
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

  static final _live = <_AssistantScreenState>[];

  /// C1 (24-12): a caption or a report asked for by voice: its place is here, in Studio › دستیار,
  /// and it stays in the history.
  static void put(String asked, AsstReply reply, CompanionCard card) {
    final th = _AssistantScreenState._cur ??= AsstThreads.I.fresh();
    if (asked.trim().isNotEmpty) {
      _AssistantScreenState._turns.add(_Turn.mine(asked.trim())..busy = false);
      AsstThreads.I.add(th, AsstLine(true, asked.trim()));
    }
    _AssistantScreenState._turns.add(_Turn.answer()
      ..busy = false
      ..text = reply.say
      ..card = card);
    AsstThreads.I.add(th, AsstLine(false, [reply.say, reply.note].where((x) => x.trim().isNotEmpty).join('\n')));
    for (final s in _live) {
      s._came();
    }
  }

  /// C10: a photo or voice tool, from anywhere («پس‌زمینه‌ی عکس رو بردار»).
  static void tool(NavigatorState nav, String kind) {
    if (_live.isEmpty) open(nav);
    var tries = 0;
    void go() {
      if (_live.isNotEmpty && _live.last.mounted) {
        FocusManager.instance.primaryFocus?.unfocus();
        _live.last._run(kind);
      } else if (tries++ < 20) {
        Future<void>.delayed(const Duration(milliseconds: 60), go);
      }
    }

    Future<void>.delayed(const Duration(milliseconds: 420), go);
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
  /// Next steps after it was done.
  List<(String, String)> after = const [];
  bool declined = false;
  /// C36: the answer opened a screen (Radar…): a button to open it again.
  String? goTo;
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
  static AsstThread? _cur; // the chat on screen (kept in the history once something is said)
  AsstThread get _thread => _cur ??= AsstThreads.I.fresh();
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
    AssistantScreen._live.add(this);
    _load();
    AsstThreads.I.load().then((_) {
      if (mounted) setState(() {});
    });
    // its own page: straight to typing
    if (!widget.embedded) WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    AssistantScreen._live.remove(this);
    Companion.I.stopDictating();
    // the voice mode elsewhere starts clean, without this chat's project
    SmartAssistant.useThread(const [], project: '');
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _came() {
    if (!mounted) return;
    setState(() {});
    _down();
  }

  /// [as]: what a button means («job:…»); the page shows what it says.
  Future<void> _ask(String raw, {String? as}) async {
    final text = raw.trim();
    if (text.isEmpty) return;
    HapticFeedback.lightImpact();
    final store = context.store;
    // answered in the language you wrote in (Persian unless it's plainly English)
    final fa = !RegExp(r'[A-Za-z]').hasMatch(text) || Tools.isPersian(text);
    final answer = _Turn.answer();
    final th = _thread;
    // this chat's own last turns and its project's instructions go with the question
    SmartAssistant.useThread(AsstThreads.history(th), project: AsstThreads.I.project(th.projectId)?.instructions ?? '');
    AsstThreads.I.add(th, AsstLine(true, text));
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
    final (reply, kind) = await Companion.think(store, as ?? text, fa, voice: false, onPiece: (soFar) {
      // RT4 (22-12): the answer appears as it's written
      if (!mounted) return;
      setState(() {
        answer.busy = false;
        answer.text = soFar;
      });
      _down();
    });
    final thinkMs = DateTime.now().difference(t0).inMilliseconds;
    // a «yes» to the last question
    final card = await Companion.I.act(reply, fa, store: store);
    if (!mounted) return;
    setState(() {
      answer.busy = false;
      answer.text = reply.say;
      answer.card = card;
      answer.goTo = reply.goTo;
    });
    final said = [card?.title ?? reply.say, if (card != null && card.sub.isNotEmpty) card.sub else if (reply.note.isNotEmpty) reply.note].where((x) => x.trim().isNotEmpty).join('\n');
    if (said.isNotEmpty) AsstThreads.I.add(th, AsstLine(false, said));
    Companion.I.timing('typed', kind, 0, thinkMs, 0);
    _down();
    // AU7: the sentence's second job
    final next = reply.next;
    if (next != null && !(card?.asks ?? false)) {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final (r2, _) = await Companion.think(store, next, fa, voice: false);
      final c2 = await Companion.I.act(r2, fa, store: store);
      if (!mounted) return;
      setState(() => _turns.add(_Turn.answer()
        ..busy = false
        ..text = r2.say
        ..card = c2));
      _down();
    }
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
      t.after = AsstReply.after;
      AsstReply.after = const [];
    });
    if (said.trim().isNotEmpty) AsstThreads.I.add(_thread, AsstLine(false, said));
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
        ('scan', Icons.document_scanner_rounded, _tr('متن داخل عکس', 'Text in a photo'), context.store.settings.personal ? _tr('مثلاً متن یه صفحه یا آدرس', 'e.g. a page or an address') : _tr('مثلاً شماره‌پیگیری رسید', 'e.g. a receipt’s tracking number'), const Color(0xFF8E8E93), InzoNative.canScanText),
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
          Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
            controller: ctrl,
            autofocus: true,
            minLines: 2,
            maxLines: 6,
            style: TextStyle(fontSize: 16, color: C.ink),
            decoration: InputDecoration(hintText: hintOf(hint), hintStyle: TextStyle(color: C.sub), filled: true, fillColor: C.field, border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none)),
          )),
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

  static const _toolTints = [Color(0xFF5A4BDB), Color(0xFF2271C3), Color(0xFF219B70), Color(0xFFE1306C), Color(0xFFC47615), Color(0xFF8E44EC)];

  Widget _toolGrid({required void Function(String kind) onRun}) {
    final tools = _tools(context).where((t) => t.$6).toList();
    if (tools.isEmpty) return AutoText(_tr('ابزاری فعلاً روشن نیست', 'No tools are on right now'), style: TextStyle(fontSize: 14, color: C.sub));
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.5,
      children: [
        for (final (i, t) in tools.indexed)
          Tap(
            scale: 0.97,
            onTap: () => onRun(t.$1),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: squircle(color: C.group, radius: 18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // 0.75: each tool its own colour (they all looked the same), darker sub-line
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: _toolTints[i % _toolTints.length].withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
                  child: Icon(t.$2, color: _toolTints[i % _toolTints.length], size: 19),
                ),
                const Spacer(),
                AutoText(t.$3, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink)),
                AutoText(t.$4, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: C.sub2)),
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
            child: AutoText(_all ? _tr('کمتر', 'Less') : _tr('همه', 'All'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.accent)),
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
              Icon(_icon(m.kind), size: 18, color: C.sub),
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

  // ───────────── chats and projects ─────────────

  void _openThread(AsstThread t) {
    HapticFeedback.selectionClick();
    setState(() {
      _cur = t;
      _turns
        ..clear()
        ..addAll(t.lines.map((l) => l.mine ? (_Turn.mine(l.text)..busy = false) : (_Turn.answer()
          ..busy = false
          ..text = l.text)));
    });
    _down();
  }

  void _newChat({String? projectId}) => _openThread(AsstThreads.I.fresh(projectId: projectId ?? _thread.projectId));

  Future<void> _history() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final t = await pushSideDrawer<AsstThread>(context, const AssistantHistoryPage(inDrawer: true));
    if (t != null && mounted) _openThread(t);
  }

  Future<void> _project(AsstProject p) async {
    final t = await Navigator.of(context).push<AsstThread>(MaterialPageRoute(builder: (_) => AssistantProjectPage(project: p)));
    if (t != null && mounted) _openThread(t);
  }

  Future<void> _newProject() async {
    final n = await asstAskName(context, _tr('پروژه‌ی جدید', 'New project'), '');
    if (n == null || n.trim().isEmpty || !mounted) return;
    await _project(AsstThreads.I.newProject(n));
  }

  // ───────────── the first screen ─────────────

  /// Quick asks above the input (only on the empty screen).
  List<(String, VoidCallback)> _quick() {
    final fa = context.store.workFa;
    final me = context.store.settings.personal;
    // in the Studio: what the Studio is for
    if (widget.embedded) {
      return [
        (_tr('برام کپشن بنویس', 'Write a caption'), () => _ask(_tr('برام کپشن بنویس', 'Write me a caption'), as: 'job:caption:')),
        if (!me) (_tr('پیجمو آنالیز کن', 'Analyse my page'), () => _ask(_tr('پیجمو آنالیز کن', 'Analyse my page'), as: 'job:page_report:')),
        if (!me) (_tr('دایرکت هوشمند برای پست بعدی', 'Smart DM for the next post'), () => _ask(_tr('دایرکت هوشمند بذار برای پست بعدی', 'A smart DM for my next post'), as: 'job:dm_next:')),
        (_tr('سناریوی ریلز', 'Reel script'), () => _ask(_tr('سناریوی ریلز بنویس', 'Write a reel script'), as: 'job:reel_script:')),
        if (!me) (_tr('برنامه‌ی هفته', 'My week'), () => _ask(_tr('برنامه‌ی این هفته رو بچین', 'Plan my week'), as: 'job:week_plan:')),
        if (!me) (_tr('کامنت‌های بی‌جواب', 'Open comments'), () => _ask(_tr('کامنت‌های بی‌جواب رو جواب بده', 'Answer the open comments'), as: 'job:comments_answer:')),
        (_tr('ابزارها', 'Tools'), _toolsSheet),
      ];
    }
    if (me) {
      return [
        (_tr('کیا منتظرن؟', 'Who’s waiting?'), () => _ask(fa ? 'کیا منتظر جوابن؟' : 'Who’s waiting for a reply?')),
        (_tr('نخونده‌ها', 'Unread'), () => _ask(fa ? 'چند تا پیام نخونده دارم؟' : 'How many unread messages?')),
        (_tr('امروز چه خبر؟', 'Today'), () => _ask(fa ? 'خلاصه امروز' : 'today summary')),
        (_tr('ابزارها', 'Tools'), _toolsSheet),
      ];
    }
    return [
      (_tr('فروش امروز', 'Today’s sales'), () => _ask(fa ? 'فروش امروز چقدره؟' : 'How much did I sell today?')),
      (_tr('کیا منتظرن؟', 'Who’s waiting?'), () => _ask(fa ? 'کیا منتظر جوابن؟' : 'Who’s waiting for a reply?')),
      (_tr('فروشنده چی فروخته؟', 'What did the seller sell?'), () => _ask(_tr('فروشنده امروز چی فروخته؟', 'What did the seller sell today?'), as: 'job:seller_report:')),
      (_tr('رسیدهای امروز', 'Today’s receipts'), () => _ask(fa ? 'کی رسید فرستاده؟' : 'Who sent a receipt?')),
      (_tr('ابزارها', 'Tools'), _toolsSheet),
    ];
  }

  /// The empty screen: one line and what needs you (chats and projects live in the side menu).
  Widget _home() {
    final store = context.store;
    final fa = store.workFa;
    final waiting = store.conversations.where(store.needsYou).length;
    final me = store.settings.personal;
    final unpaid = me ? 0 : store.orders.where((o) => o.status == OrderStatus.pending).length;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.edge)),
            child: Icon(Icons.auto_awesome_outlined, size: 22, color: C.accent),
          ),
          const SizedBox(height: 10),
          AutoText(_tr('چی کار کنیم؟', 'What shall we do?'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: C.text2)),
          const SizedBox(height: 14),
          // 0.75 (19-12): today's real things first, each opens its place
          _todayRow(Icons.schedule_rounded, C.amberText, C.amberBg,
              waiting > 0 ? _tr('${num2(waiting, true)} نفر منتظر جواب', '$waiting waiting for a reply') : _tr('کسی منتظر جواب نیست', 'Nobody is waiting'),
              waiting > 0 ? _tr('شروع', 'Start') : null,
              () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const TodayScreen()))),
          if (!me && SalesAgent.toConfirm(store).isNotEmpty)
            _todayRow(Icons.receipt_long_rounded, C.greenInk, C.greenBg,
                _tr('${num2(SalesAgent.toConfirm(store).length, true)} رسید منتظر تأیید', '${SalesAgent.toConfirm(store).length} receipts to confirm'), _tr('ببین', 'Open'),
                () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const ReceiptReviewScreen()))),
          if (unpaid > 0)
            _todayRow(Icons.payments_outlined, C.accent, C.accentSoft, _tr('${num2(unpaid, true)} سفارش پرداخت‌نشده', '$unpaid unpaid orders'), null,
                () => _ask(fa ? 'سفارش‌های پرداخت‌نشده کدومان؟' : 'Which orders are unpaid?')),
          const SizedBox(height: 10),
          Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
            AnimatedBuilder(
              animation: Companion.I,
              builder: (context, _) => SoftChip(
                label: Companion.I.on ? _tr('صوتی روشنه', 'Voice on') : _tr('حالت صوتی', 'Voice mode'),
                icon: Icons.graphic_eq_rounded,
                on: Companion.I.on,
                height: 30,
                onTap: () => Companion.I.on ? Companion.I.askOff() : Companion.I.start(context),
              ),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _todayRow(IconData icon, Color ink, Color bg, String title, String? action, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Tap(
          scale: 0.98,
          onTap: onTap,
          child: Container(
            height: 54,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.edge)),
            child: Row(children: [
              Container(width: 34, height: 34, decoration: BoxDecoration(color: bg, shape: BoxShape.circle), child: Icon(icon, size: 18, color: ink)),
              const SizedBox(width: 12),
              Expanded(child: AutoText(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink))),
              if (action != null) AutoText(action, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.accent)),
            ]),
          ),
        ),
      );

  // ───────────── the chat ─────────────

  Widget _bubble(_Turn t) {
    if (t.mine) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Container(
          margin: const EdgeInsets.fromLTRB(56, 6, 16, 6),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(color: C.card, border: Border.all(color: C.edge), borderRadius: BorderRadius.circular(18)),
          child: AutoText(t.text, textDirection: dirOf(t.text), style: TextStyle(fontSize: 15, color: C.ink, height: 1.6)),
        ),
      );
    }
    final c = t.card;
    // the answer: plain text on the page (no bubble), cards and buttons under it
    return GestureDetector(
      onLongPress: t.busy || t.text.isEmpty
          ? null
          : () {
              Clipboard.setData(ClipboardData(text: [t.text, if (c != null && c.sub.isNotEmpty) c.sub].join('\n\n')));
              HapticFeedback.mediumImpact();
              toast(context, _tr('کپی شد', 'Copied'));
            },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
        child: t.busy
            ? Row(children: [
                const NokteFace(size: 22),
                const SizedBox(width: 8),
                AutoText(_tr('یه لحظه…', 'One moment…'), style: TextStyle(fontSize: 14, color: C.sub)),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                AutoText(c?.title ?? t.text, textDirection: dirOf(c?.title ?? t.text), style: TextStyle(fontSize: 16, color: C.ink, height: 1.75)),
                if (c != null && c.sub.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: C.card, border: Border.all(color: C.edge), borderRadius: BorderRadius.circular(16)),
                    child: AutoText(c.sub, textDirection: dirOf(c.sub), style: TextStyle(fontSize: 14, color: C.text2, height: 1.7)),
                  ),
                ],
                if (c != null && c.photo != null && File(c.photo!).existsSync()) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.file(File(c.photo!), height: 140, fit: BoxFit.cover, cacheHeight: 420)),
                  ),
                ],
                if (c != null && c.items.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final it in c.items)
                      SoftChip(
                        label: [it.title, if (it.convId == null && (it.trailing ?? '').isNotEmpty) it.trailing!].join(' · '),
                        onTap: it.convId == null ? null : () => Companion.I.openChat(it.convId!),
                      ),
                  ]),
                ],
                if (c != null && !t.declined && t.done == null && (c.chips.isNotEmpty || c.copy.isNotEmpty)) ...[
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    if (c.copy.isNotEmpty)
                      SoftChip(
                          label: _tr('کپی', 'Copy'),
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: c.copy));
                            HapticFeedback.mediumImpact();
                            toast(context, _tr('کپی شد', 'Copied'));
                          }),
                    for (final (label, cmd) in c.chips) SoftChip(label: label, onTap: () => _ask(label, as: cmd)),
                  ]),
                ],
                if (c != null && c.onYes != null && t.done == null && !t.declined) ...[
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: Tap(
                        onTap: c.busy ? null : () => _yes(t),
                        child: Container(
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: C.accentFill, borderRadius: BorderRadius.circular(12)),
                          child: c.busy
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : AutoText(c.yes ?? _tr('آره', 'Yes'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tap(
                      onTap: () => _no(t),
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: C.card, border: Border.all(color: C.edge), borderRadius: BorderRadius.circular(12)),
                        child: AutoText(c.no ?? _tr('نه', 'No'), style: TextStyle(fontSize: 14, color: C.ink)),
                      ),
                    ),
                  ]),
                ],
                if (t.done != null) ...[
                  const SizedBox(height: 6),
                  Row(children: [
                    Icon(t.declined ? Icons.close_rounded : Icons.check_rounded, size: 15, color: C.sub),
                    const SizedBox(width: 4),
                    Expanded(child: AutoText(t.done!, style: TextStyle(fontSize: 13, color: C.sub, height: 1.6))),
                  ]),
                  if (t.after.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: [for (final (label, cmd) in t.after) SoftChip(label: label, onTap: () => _ask(label, as: cmd))]),
                  ],
                ],
                if (t.goTo == 'radar' || t.goTo == 'receipts' && !context.store.settings.personal) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Tap(
                      onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(
                          builder: (_) => t.goTo == 'radar' ? const TodayScreen() : const ReceiptReviewScreen())),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 36),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(12)),
                        child: AutoText(t.goTo == 'radar' ? _tr('باز کن', 'Open') : _tr('رسیدها رو باز کن', 'Open receipts'),
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.accent)),
                      ),
                    ),
                  ),
                ],
              ]),
      ),
    );
  }

  Widget _inputBar() {
    final hasText = _input.text.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        CircleBtn(icon: Icons.add_rounded, label: _tr('ابزارها', 'Tools'), iconColor: C.sub, onTap: _toolsSheet),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: C.edge)),
            child: _listening
                ? Row(children: [
                    const NokteFace(size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AutoText(_writing ? _tr('دارم می‌نویسم…', 'Writing it down…') : _tr('دارم گوش می‌دم…', 'Listening…'), style: TextStyle(fontSize: 15, color: C.accent)),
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
                : EnterToSend(
                    onSend: () {
                      if (_input.text.trim().isNotEmpty && !_writing) _ask(_input.text);
                    },
                    child: Directionality(textDirection: fieldDir(), child: TextField(
                      textDirection: fieldDir(),
                      controller: _input,
                      focusNode: _focus,
                      minLines: 1,
                      maxLines: 6,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(fontSize: 16, color: C.ink, height: 1.4),
                      decoration: InputDecoration(
                        isCollapsed: true,
                        border: InputBorder.none,
                        hintText: hintOf(_turns.isEmpty ? _tr('از دستیار بپرس…', 'Ask the assistant…') : _tr('ادامه بده…', 'Keep going…')),
                        hintStyle: TextStyle(color: C.sub, fontSize: 16),
                      ),
                    )),
                  ),
          ),
        ),
        const SizedBox(width: 8),
        CircleBtn(
          icon: hasText && !_listening ? Icons.arrow_upward_rounded : (_listening ? Icons.stop_rounded : Icons.mic_none_rounded),
          label: hasText ? _tr('بفرست', 'Send') : _tr('بگو', 'Speak'),
          filled: true,
          onTap: _writing ? null : (hasText && !_listening ? () => _ask(_input.text) : _mic),
        ),
      ]),
    );
  }

  /// E8 (24-12): inside Studio the page around this one has already moved up above the keyboard, so
  /// with it open only a little air is needed; the bottom bar's room is only for when it's closed.
  @override
  Widget build(BuildContext context) => KeyboardBuilder(
      builder: (context, kb) => _page(context, widget.embedded ? (kb > 0 ? 8 : GlassTabBar.reserved) : (kb > 0 ? kb : MediaQuery.paddingOf(context).bottom)));

  Widget _page(BuildContext context, double bottomGap) {
    return AnimatedBuilder(
      animation: AsstThreads.I,
      builder: (context, _) {
        final th = _thread;
        final project = AsstThreads.I.project(th.projectId);
        final inChat = _turns.isNotEmpty;
        return Scaffold(
          backgroundColor: C.canvas,
          resizeToAvoidBottomInset: false,
          body: SafeArea(
            bottom: false,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                child: Row(children: [
                  if (!widget.embedded) ...[
                    CircleBtn(icon: Icons.keyboard_arrow_down_rounded, label: _tr('بستن', 'Close'), onTap: () => Navigator.of(context).maybePop()),
                    const SizedBox(width: 8),
                  ],
                  CircleBtn(icon: Icons.menu_rounded, label: _tr('گفتگوها و پروژه‌ها', 'Chats and projects'), onTap: _history),
                  const SizedBox(width: 8),
                  HeaderPill(
                    title: inChat && th.title.isNotEmpty ? th.title : _tr('دستیار', 'Assistant'),
                    sub: project != null ? _tr('پروژه‌ی ${project.name}', 'Project: ${project.name}') : null,
                    onTap: project == null ? null : () => _project(project),
                  ),
                  const SizedBox(width: 8),
                  CircleBtn(icon: Icons.edit_outlined, label: _tr('گفتگوی جدید', 'New chat'), onTap: inChat ? () => _newChat() : null),
                ]),
              ),
              Expanded(
                child: Stack(children: [
                  // the chat runs under the input: only the input row itself is frosted,
                  // the quick asks above it float with nothing behind them
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                      child: !inChat
                          ? Padding(padding: EdgeInsets.only(bottom: 110 + bottomGap), child: _home())
                          : ListView.builder(
                              controller: _scroll,
                              padding: EdgeInsets.only(top: 8, bottom: 80 + bottomGap + (_busy != null ? 24 : 0)),
                              itemCount: _turns.length,
                              itemBuilder: (_, i) => _bubble(_turns[i]),
                            ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (_busy != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                          child: Row(children: [
                            SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: C.accent)),
                            const SizedBox(width: 8),
                            AutoText(_busy!, style: TextStyle(fontSize: 13, color: C.sub)),
                          ]),
                        ),
                      if (!inChat)
                        SizedBox(
                          height: 40,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            reverse: context.isFa,
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                            children: [
                              for (final q in _quick()) Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: SoftChip(label: q.$1, height: 34, onTap: q.$2)),
                            ],
                          ),
                        ),
                      ClipRect(
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                          child: ColoredBox(
                            color: C.canvas.withValues(alpha: 0.55),
                            child: AnimatedPadding(
                              duration: const Duration(milliseconds: 120),
                              padding: EdgeInsets.only(bottom: bottomGap),
                              child: _inputBar(),
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}

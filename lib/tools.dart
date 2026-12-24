import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'server.dart';
import 'media/shenava_stt.dart';
import 'media/voice_engine.dart';

/// Extra tools that run on Inzo's server (through Nest API): voice → text,
/// translation, background removal and photo upscaling. Each one shows in the
/// app only when the admin panel has it switched on.
class Tools {
  Tools._();

  static bool get voiceText => Server.on('tool_voice_text', fallback: false);
  static bool get translate => Server.on('tool_translate', fallback: false);
  static bool get removeBg => Server.on('tool_remove_bg', fallback: false);
  static bool get upscale => Server.on('tool_upscale', fallback: false);
  static bool get anyPhoto => removeBg || upscale;
  static bool get speakOn => Server.on('tool_speak', fallback: false);

  /// [text] read aloud (Persian or English voice) → an MP3 on the phone.
  static Future<String> speak(String text, {required bool fa, int voice = 0}) async {
    final bytes = await Server.callBytes('POST', '/tools/speak', body: {'text': text, 'lang': fa ? 'fa' : 'en', if (voice > 0) 'v': voice});
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/say_${DateTime.now().millisecondsSinceEpoch}.mp3');
    await f.writeAsBytes(bytes, flush: true);
    return f.path;
  }

  /// Persian letters in it (the assistant answers in the language you spoke).
  static bool isPersian(String text) => RegExp(r'[\u0600-\u06FF]').hasMatch(text);

  // ── results, kept on the phone (chats can reload their messages; these stay) ──
  static final _tr = <String, String>{}; // voice → text
  static final _tl = <String, String>{}; // translations
  static bool _loaded = false;

  /// Shown under a message: changes here redraw the bubbles.
  static final tick = ValueNotifier<int>(0);

  /// Voice messages whose text is open.
  static final open = <String>{};

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      for (final e in p.getStringList('inzo_tr') ?? const <String>[]) {
        final i = e.indexOf('\u0000');
        if (i > 0) _tr[e.substring(0, i)] = e.substring(i + 1);
      }
      for (final e in p.getStringList('inzo_tl') ?? const <String>[]) {
        final i = e.indexOf('\u0000');
        if (i > 0) _tl[e.substring(0, i)] = e.substring(i + 1);
      }
      tick.value++;
    } catch (_) {}
  }

  static Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      List<String> keep(Map<String, String> m) {
        final l = m.entries.map((e) => '${e.key}\u0000${e.value}').toList();
        return l.length > 600 ? l.sublist(l.length - 600) : l;
      }
      await p.setStringList('inzo_tr', keep(_tr));
      await p.setStringList('inzo_tl', keep(_tl));
    } catch (_) {}
  }

  static String? transcriptOf(String id) => _tr[id];

  /// The words heard while you recorded this voice (shown under it, like «→م»).
  static void keepTranscript(String id, String text, {bool show = true}) {
    final t = text.trim();
    if (t.isEmpty) return;
    _tr[id] = t;
    if (show) open.add(id);
    tick.value++;
    _save();
  }
  static String? translationOf(String id) => _tl[id];

  static void hideTranslation(String id) {
    if (_tl.remove(id) != null) {
      tick.value++;
      _save();
    }
  }

  static void toggleOpen(String id) {
    open.contains(id) ? open.remove(id) : open.add(id);
    tick.value++;
  }

  /// Persian text goes to English; anything else to Persian.
  static String targetFor(String text) => RegExp(r'[\u0600-\u06FF]').allMatches(text).length * 2 >= text.replaceAll(RegExp(r'\s'), '').length ? 'en' : 'fa';

  /// Messages being worked on right now (the bubble shows a spinner).
  static final busy = ValueNotifier<Set<String>>(<String>{});

  static void _mark(String id, bool on) {
    final s = {...busy.value};
    on ? s.add(id) : s.remove(id);
    busy.value = s;
  }

  /// The text of a voice message (only for this user; nothing is sent to the customer).
  static Future<String> transcribe(String id, String audioPath, {String language = 'fa', bool keep = true, bool live = false, bool show = true}) async {
    _mark(id, true);
    try {
      var t = '';
      // Persian voice messages (OGG): read on the phone when the model is here —
      // free, nothing leaves the phone, about as fast as Telegram's own
      final lower = audioPath.toLowerCase();
      if (!live && language == 'fa' && (lower.endsWith('.ogg') || lower.endsWith('.oga')) && ShenavaStt.I.ready) {
        try {
          t = (await ShenavaStt.I.transcribePcm(await VoiceEngine.pcm16k(audioPath)))?.trim() ?? '';
        } catch (_) {}
      }
      if (t.isEmpty) {
        final j = await Server.upload('/tools/voice-text', audioPath, fields: {if (language.isNotEmpty) 'language': language, if (live) 'live': '1'});
        t = (j['text'] ?? '').toString().trim();
      }
      if (t.isEmpty) throw ApiError(502, 'empty', 'متنی ازش درنیومد');
      if (!keep) return t;
      _tr[id] = t;
      if (show) open.add(id);
      tick.value++;
      _save();
      return t;
    } finally {
      _mark(id, false);
    }
  }

  /// [text] in [to] ('fa', 'en', …).
  static Future<String> translateText(String id, String text, String to) async {
    _mark(id, true);
    try {
      final j = await Server.call('POST', '/tools/translate', body: {'text': text, 'to': to});
      final t = (j['text'] ?? '').toString().trim();
      if (t.isEmpty) throw ApiError(502, 'empty', 'ترجمه نشد');
      _tl[id] = t;
      tick.value++;
      _save();
      return t;
    } finally {
      _mark(id, false);
    }
  }

  /// The photo without its background (a PNG on the phone).
  static Future<String> removeBackground(String imagePath) async {
    final j = await Server.upload('/tools/remove-bg', imagePath);
    return _download((j['url'] ?? '').toString(), 'nobg');
  }

  /// The photo at 2× (or 3×, 4×) its size.
  static Future<String> upscaleImage(String imagePath, {int scale = 2}) async {
    final j = await Server.upload('/tools/upscale', imagePath, fields: {'scale': '$scale'});
    return _download((j['url'] ?? '').toString(), 'hd');
  }

  static Future<String> _download(String url, String tag) async {
    if (!url.startsWith('https://')) throw ApiError(502, 'no_url', 'نتیجه نیومد');
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await http.getUrl(Uri.parse(url));
      final res = await req.close().timeout(const Duration(seconds: 60));
      if (res.statusCode >= 400) throw ApiError(res.statusCode, 'download', 'نتیجه دانلود نشد');
      final type = res.headers.contentType?.mimeType ?? '';
      final ext = type.contains('png') ? 'png' : (type.contains('webp') ? 'webp' : 'jpg');
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/${tag}_${DateTime.now().millisecondsSinceEpoch}.$ext');
      final sink = f.openWrite();
      await res.pipe(sink);
      return f.path;
    } on ApiError {
      rethrow;
    } catch (_) {
      throw ApiError(0, 'download', 'نتیجه دانلود نشد؛ اینترنت رو چک کن');
    } finally {
      http.close();
    }
  }
}

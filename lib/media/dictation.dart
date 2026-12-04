import 'dart:async';

import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'server_stt.dart';
import 'whisper_stt.dart';

/// Voice typing: words come out while you speak — from the phone's own recogniser
/// when it knows the language (Android), else from Whisper on the phone once its
/// model is downloaded (iPhone). With neither, [canLive] is false and the caller
/// records and asks the server (the words then arrive when you let go).
class Dictation {
  Dictation._();
  static final I = Dictation._();

  final _s = SpeechToText();
  bool? _inited;
  final _locales = <String, String?>{};

  /// Words heard so far in this go.
  String words = '';

  // The recogniser is one for the whole app; the assistant's voice mode listens to it
  // too. Its listeners are put aside while we type and given back after.
  (SpeechStatusListener?, SpeechErrorListener?)? _saved;

  void _borrow() {
    _saved ??= (_s.statusListener, _s.errorListener);
    _s
      ..statusListener = null
      ..errorListener = null;
  }

  void _giveBack() {
    final v = _saved;
    if (v == null) return;
    _s
      ..statusListener = v.$1
      ..errorListener = v.$2;
    _saved = null;
  }
  bool get listening => _s.isListening;

  Future<bool> _init() async {
    if (_inited != null) return _inited!;
    try {
      _inited = await _s.initialize(onError: (_) {}, onStatus: (_) {});
    } catch (_) {
      _inited = false;
    }
    return _inited!;
  }

  /// The phone's locale id for 'fa' / 'en', or null when it doesn't have one.
  Future<String?> _locale(String lang) async {
    if (_locales.containsKey(lang)) return _locales[lang];
    String? id;
    try {
      final all = await _s.locales();
      final want = lang == 'fa' ? ['fa_IR', 'fa-IR', 'fa'] : ['en_US', 'en-US', 'en_GB', 'en'];
      for (final w in want) {
        final hit = all.where((l) => l.localeId.toLowerCase().replaceAll('-', '_') == w.toLowerCase().replaceAll('-', '_'));
        if (hit.isNotEmpty) {
          id = hit.first.localeId;
          break;
        }
      }
      id ??= all.where((l) => l.localeId.toLowerCase().startsWith(lang)).map((l) => l.localeId).firstOrNull;
    } catch (_) {}
    _locales[lang] = id;
    return id;
  }

  /// The phone's own recogniser knows [lang].
  Future<bool> phoneKnows(String lang) async => await _init() && await _locale(lang) != null;

  /// Whether this phone can write [lang] live (its own recogniser, Inzo's server, or Whisper on it).
  Future<bool> canLive(String lang) async => await phoneKnows(lang) || ServerStt.I.available || WhisperStt.I.ready;

  /// Which one is listening now.
  bool _whisper = false;
  bool _server = false;

  /// Starts listening. [onWords] gets the whole text so far each time it grows;
  /// [onLevel] 0…1 for the wave. False: couldn't start (use the server instead).
  Future<bool> start(String lang, {required void Function(String text) onWords, void Function(double level)? onLevel, void Function()? onDone, Duration pause = const Duration(seconds: 6)}) async {
    words = '';
    _whisper = false;
    _server = false;
    if (!await phoneKnows(lang)) {
      // nobody says when you stopped talking: quiet for [pause] after speech = done
      DateTime? spoke, quietFrom;
      void level(double l) {
        onLevel?.call(l);
        final now = DateTime.now();
        if (l > 0.1) {
          spoke ??= now;
          quietFrom = null;
        } else if (spoke != null) {
          quietFrom ??= now;
          if (now.difference(quietFrom!) >= pause) onDone?.call();
        }
      }

      void got(String t) {
        words = t;
        onWords(t);
      }

      // the server writes Persian far better than a small model on the phone
      if (ServerStt.I.available && await ServerStt.I.start(lang, onWords: got, onLevel: level)) {
        _server = true;
        return true;
      }
      if (!WhisperStt.I.ready) return false;
      _whisper = true;
      return WhisperStt.I.start(lang, onWords: got, onLevel: level);
    }
    final id = await _locale(lang);
    if (id == null) return false;
    _borrow();
    try {
      await _s.listen(
        localeId: id,
        listenFor: const Duration(minutes: 2),
        pauseFor: pause,
        onResult: (SpeechRecognitionResult r) {
          words = r.recognizedWords;
          onWords(words);
          if (r.finalResult) onDone?.call();
        },
        onSoundLevelChange: onLevel == null ? null : (db) => onLevel(((db + 2) / 12).clamp(0.0, 1.0)),
        listenOptions: SpeechListenOptions(partialResults: true, listenMode: ListenMode.dictation, cancelOnError: true),
      );
      return true;
    } catch (_) {
      _giveBack();
      return false;
    }
  }

  /// Stops and gives the final words (a moment for the last ones to land).
  Future<String> stop() async {
    if (_server) {
      _server = false;
      return words = await ServerStt.I.stop();
    }
    if (_whisper) {
      _whisper = false;
      return words = await WhisperStt.I.stop();
    }
    try {
      await _s.stop();
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 350));
    _giveBack();
    return words.trim();
  }

  Future<void> cancel() async {
    words = '';
    if (_server) {
      _server = false;
      await ServerStt.I.cancel();
      return;
    }
    if (_whisper) {
      _whisper = false;
      await WhisperStt.I.cancel();
      return;
    }
    try {
      await _s.cancel();
    } catch (_) {}
    _giveBack();
  }
}

import 'package:flutter/widgets.dart';

import 'companion.dart';

export 'companion.dart' show Companion, Composers, ComposerHook;

/// The assistant's door for older callers: it now runs as a companion
/// (see [Companion]) — a dot at the top that listens and acts in the app.
class VoiceAssistant {
  VoiceAssistant._();

  /// The chat on screen, so "send him …" knows who.
  static String? get chatId => Companion.chatId;
  static set chatId(String? v) => Companion.chatId = v;

  static bool get isOpen => Companion.I.on;

  /// Turns the assistant on (or, if it's on, asks to turn it off).
  static Future<void> open(BuildContext context, {Offset? origin, bool hold = false, bool inChat = false}) async {
    if (Companion.I.on) {
      Companion.I.askOff();
      return;
    }
    await Companion.I.start(context);
  }

  static void release() {}
}

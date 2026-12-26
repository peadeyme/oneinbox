import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The voice assistant's own settings (23-12), kept on this phone.
class AsstPrefs {
  AsstPrefs._();

  /// P11: minutes of silence until it turns itself off (0 = never).
  static int idle = 2;

  /// The pointer: 0 slow · 1 normal · 2 fast.
  static int speed = 1;

  /// Small vibrations when it presses.
  static bool buzz = true;

  /// 26-12: its voice is on only when you ask («صداتو فعال کن»), for half an hour from the last time
  /// you asked. The end is kept, so it's still on when the assistant or the app was closed meanwhile.
  static DateTime? talkUntil;
  static const talkFor = Duration(minutes: 30);
  static bool get talks => talkUntil != null && DateTime.now().isBefore(talkUntil!);

  /// «صدای ۱» or «صدای ۲».
  static int voice = 0;

  static Future<void> talk(bool on) async {
    talkUntil = on ? DateTime.now().add(talkFor) : null;
    await save();
  }

  /// D6 (24-12): at most one word at the right time (a receipt an hour old, a customer waiting).
  static bool nudges = true;

  /// Where you put its small circle on pages without the logo (null = it finds an empty place).
  static bool dockLeft = false;
  static double? dockY;

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      idle = p.getInt('asst_idle') ?? 2;
      speed = (p.getInt('asst_speed') ?? 1).clamp(0, 2).toInt();
      buzz = p.getBool('asst_buzz') ?? true;
      final until = p.getInt('asst_talk_until') ?? 0;
      talkUntil = until == 0 ? null : DateTime.fromMillisecondsSinceEpoch(until);
      // the clock was changed meanwhile: never longer than the half hour
      if (talkUntil != null && talkUntil!.difference(DateTime.now()) > talkFor) talkUntil = null;
      voice = (p.getInt('asst_voice') ?? 0).clamp(0, 1).toInt();
      nudges = p.getBool('asst_nudges') ?? true;
      dockLeft = p.getBool('asst_dock_left') ?? false;
      dockY = p.getDouble('asst_dock_y');
    } catch (_) {}
  }

  static Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('asst_idle', idle);
      await p.setInt('asst_speed', speed);
      await p.setBool('asst_buzz', buzz);
      await p.setInt('asst_talk_until', talkUntil?.millisecondsSinceEpoch ?? 0);
      await p.setInt('asst_voice', voice);
      await p.setBool('asst_nudges', nudges);
      await p.setBool('asst_dock_left', dockLeft);
      if (dockY != null) await p.setDouble('asst_dock_y', dockY!);
    } catch (_) {}
  }

  static Future<void> tick() async {
    if (buzz) await HapticFeedback.selectionClick();
  }

  static Future<void> bump() async {
    if (buzz) await HapticFeedback.mediumImpact();
  }
}

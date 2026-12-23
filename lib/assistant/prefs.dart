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

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      idle = p.getInt('asst_idle') ?? 2;
      speed = (p.getInt('asst_speed') ?? 1).clamp(0, 2).toInt();
      buzz = p.getBool('asst_buzz') ?? true;
    } catch (_) {}
  }

  static Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('asst_idle', idle);
      await p.setInt('asst_speed', speed);
      await p.setBool('asst_buzz', buzz);
    } catch (_) {}
  }

  static Future<void> tick() async {
    if (buzz) await HapticFeedback.selectionClick();
  }

  static Future<void> bump() async {
    if (buzz) await HapticFeedback.mediumImpact();
  }
}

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

  /// Where you put its small circle on pages without the logo (null = it finds an empty place).
  static bool dockLeft = false;
  static double? dockY;

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      idle = p.getInt('asst_idle') ?? 2;
      speed = (p.getInt('asst_speed') ?? 1).clamp(0, 2).toInt();
      buzz = p.getBool('asst_buzz') ?? true;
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

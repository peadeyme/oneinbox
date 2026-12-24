import 'dart:io';

import 'package:flutter/services.dart';

/// Native helpers that Flutter plugins don't offer:
/// - text in a photo (iPhone: Apple's on-device Vision; nothing leaves the phone)
/// - video in picture-in-picture (iPhone: the system player; Android: the PiP window)
class InzoNative {
  static const _c = MethodChannel('inzo/native');

  /// Text scan works on iPhone (Apple Vision).
  static bool get canScanText => Platform.isIOS;

  /// Lines of text found in the image, top to bottom. Empty when none, null on failure.
  static Future<List<String>?> recognizeText(String path) async {
    if (!canScanText) return null;
    try {
      return await _c.invokeListMethod<String>('ocr', {'path': path});
    } catch (_) {
      return null;
    }
  }

  /// A smaller copy of a video at this height (480 / 720 / 1080), made on the
  /// phone. The new file's path, or null if it couldn't (then send the original).
  static Future<String?> compressVideo(String path, String out, int height) async {
    if (!Platform.isIOS && !Platform.isAndroid) return null;
    try {
      return await _c.invokeMethod<String>('compressVideo', {'path': path, 'out': out, 'height': height});
    } catch (_) {
      return null;
    }
  }

  /// A few still pictures (JPEG files in [dir]) spread over a video's length. Empty when it can't.
  static Future<List<String>> videoFrames(String path, String dir, {int count = 3}) async {
    if (!Platform.isIOS && !Platform.isAndroid) return const [];
    try {
      return await _c.invokeListMethod<String>('videoFrames', {'path': path, 'dir': dir, 'count': count}) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// iPhone: plays the file in the system player (picture-in-picture, AirPlay).
  static Future<bool> playInSystemPlayer(String path, {Duration position = Duration.zero, double speed = 1}) async {
    if (!Platform.isIOS) return false;
    try {
      return await _c.invokeMethod<bool>('playNative', {'path': path, 'position': position.inMilliseconds / 1000.0, 'speed': speed}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Android: whether this phone can show a picture-in-picture window.
  static Future<bool> pipSupported() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _c.invokeMethod<bool>('pipSupported') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Android: shrinks the app into a floating window with this aspect ratio.
  static Future<bool> enterPip(int width, int height) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _c.invokeMethod<bool>('enterPip', {'w': width, 'h': height}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Android: still in the floating window?
  static Future<bool> inPip() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _c.invokeMethod<bool>('inPip') ?? false;
    } catch (_) {
      return false;
    }
  }

  // ── the phone's safe (Keychain / Keystore) ──

  /// Puts a secret in the safe; null takes it out. Throws when the safe doesn't work.
  static Future<void> secretSet(String key, String? value) => _c.invokeMethod<bool>('secretSet', {'k': key, 'v': value});

  static Future<String?> secretGet(String key) => _c.invokeMethod<String>('secretGet', {'k': key});

  // ── the assistant's ears ──

  /// Starts a small voice recording (AAC in .m4a) that can say how loud it is.
  static Future<bool> capStart(String path) async {
    if (!Platform.isIOS && !Platform.isAndroid) return false;
    try {
      return await _c.invokeMethod<bool>('capStart', {'path': path}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// How loud it is right now, in dB: 0 is the loudest, about -50 is a quiet room, -160 when not recording.
  static Future<double> capLevel() async {
    try {
      return (await _c.invokeMethod<num>('capLevel'))?.toDouble() ?? -160;
    } catch (_) {
      return -160;
    }
  }

  static Future<void> capStop() async {
    try {
      await _c.invokeMethod<bool>('capStop');
    } catch (_) {}
  }

  /// The home-screen widget (Android): today's sales, who's waiting, what's owed.
  static Future<void> updateWidget({required String title, required String sales, required String waiting, required String owed, required String l1, required String l2, required String l3}) async {
    try {
      await _c.invokeMethod<bool>('updateWidget', {'title': title, 'sales': sales, 'waiting': waiting, 'owed': owed, 'l1': l1, 'l2': l2, 'l3': l3});
    } catch (_) {}
  }
}

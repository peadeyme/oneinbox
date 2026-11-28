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
}

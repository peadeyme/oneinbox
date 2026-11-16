/// Does nothing: on Windows opus_flutter.load() stays unimplemented and the
/// app skips converting Telegram voice messages (the call is already in a try).
class OpusFlutterWindows {
  static void registerWith() {}
}

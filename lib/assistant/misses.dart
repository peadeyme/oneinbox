import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../server.dart';
import 'pointer.dart';

/// Section C-14 (13-12): with your OK only, what the assistant didn't get is sent to
/// Inzo — the heard sentence, what you corrected it to, and the button labels on screen
/// (no audio, no chats) — so the commands everyone uses get better (panel › صدا).
class AsstMisses {
  AsstMisses._();
  static final I = AsstMisses._();

  bool on = false;
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      on = (await SharedPreferences.getInstance()).getBool('asst_share_misses') ?? false;
    } catch (_) {}
  }

  Future<void> set(bool v) async {
    on = v;
    try {
      await (await SharedPreferences.getInstance()).setBool('asst_share_misses', v);
    } catch (_) {}
  }

  DateTime _last = DateTime(2000);

  /// kind: 'unsure' (didn't understand) · 'fix' (you corrected the words) · 'name' (wrong chat).
  void report({required String heard, String? fixed, required String kind, required bool fa}) {
    unawaited(_send(heard, fixed, kind, fa));
  }

  Future<void> _send(String heard, String? fixed, String kind, bool fa) async {
    await load();
    if (!on || heard.trim().isEmpty || !Server.hasSession) return;
    // a few a minute at most
    if (DateTime.now().difference(_last).inSeconds < 8) return;
    _last = DateTime.now();
    var labels = <String>[];
    try {
      // short button names only (a chat row's label carries a name and a message: left out)
      labels = AsstScreen.labels(max: 40).where((l) => l.length <= 22 && !RegExp(r'[0-9۰-۹:]').hasMatch(l)).take(20).toList();
    } catch (_) {}
    try {
      await Server.call('POST', '/assistant/miss', body: {
        'heard': heard.length > 200 ? heard.substring(0, 200) : heard,
        if (fixed != null) 'fixed': fixed.length > 200 ? fixed.substring(0, 200) : fixed,
        'kind': kind,
        'lang': fa ? 'fa' : 'en',
        'labels': labels,
      });
    } catch (_) {}
  }
}

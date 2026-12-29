import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:inzo_native/inzo_native.dart';
import 'package:path_provider/path_provider.dart';

import '../ai/privacy.dart';
import '../data.dart';
import '../media.dart';
import '../pay_guard.dart';
import '../server.dart';
import '../sync/blobs.dart' show shrinkForSync;
import '../tools.dart';
import 'shenava_stt.dart';
import 'voice_engine.dart';

/// What was found in a photo or a voice before a team member sends it.
enum MediaVerdict {
  /// Nothing like a card, or only the shop's own.
  ok,

  /// A card or Sheba that isn't the shop's: it doesn't go.
  foreign,

  /// Something like a card number, not sure enough: it waits for the owner.
  like,

  /// Couldn't be looked into: it goes, and the owner is told.
  unread,
}

class MediaLook {
  const MediaLook(this.verdict, {this.number = '', this.seen = '', this.pic});
  final MediaVerdict verdict;
  final String number;

  /// The words that were read or heard (the owner sees them when deciding).
  final String seen;

  /// The picture as small JPEG bytes (for the owner's yes).
  final List<int>? pic;
}

/// 26-12: the card lock for photos, voices and videos of the team. It can't be perfect (a blurred
/// or handwritten number may not be read), so what it isn't sure about goes to the owner.
class MediaGuard {
  MediaGuard._();

  static const _pictures = {'jpg', 'jpeg', 'png', 'webp', 'heic', 'heif', 'gif', 'bmp'};
  static const _sounds = {'ogg', 'oga', 'opus', 'mp3', 'm4a', 'aac', 'wav', 'amr'};

  /// Tests put their own reading here.
  static Future<({String text, bool card, bool read})> Function(String path, String kind)? fake;

  /// Files already found clean (their fingerprint): the same product photo isn't read twice.
  static final _clean = <String>{};

  /// 'photo' | 'voice' | 'video' | 'file' for what must be looked into, null for the rest.
  static String? kindOf(Message m) {
    if ((m.localPath ?? '').isEmpty) return null;
    switch (m.kind) {
      case MsgKind.photo:
        return 'photo';
      case MsgKind.voice:
      case MsgKind.audio:
        return 'voice';
      case MsgKind.video:
      case MsgKind.videoNote:
        return 'video';
      case MsgKind.file:
        final ext = (m.fileName ?? m.localPath!).split('.').last.toLowerCase();
        return _pictures.contains(ext) ? 'photo' : (_sounds.contains(ext) ? 'voice' : 'file');
      default:
        return null;
    }
  }

  static Future<MediaLook> look(Message m, {required String card, required String sheba, bool ai = true, bool fa = true}) async {
    final kind = kindOf(m);
    if (kind == null) return const MediaLook(MediaVerdict.ok);
    final path = Media.resolve(m.localPath!);
    String? print;
    try {
      final f = File(path);
      if (fake == null) {
        print = (await sha256.bind(f.openRead()).first).toString();
        if (_clean.contains('$print$card$sheba')) return const MediaLook(MediaVerdict.ok);
      }
      // may it leave the phone? (asked once; not at all when AI is off)
      final out = fake == null && kind != 'file' && ai && await AiPrivacy.ensureGuard(fa: fa);
      final r = fake != null
          ? await fake!(path, kind)
          : switch (kind) {
              'photo' => await _photo(path, out),
              'voice' => await _voice(path, out),
              'video' => await _video(path, out),
              _ => (text: '', card: false, read: false),
            };
      final v = judge(r.text, voice: kind == 'voice', bankcard: r.card, read: r.read, card: card, sheba: sheba);
      if (v.verdict == MediaVerdict.ok && print != null) {
        if (_clean.length > 400) _clean.clear();
        _clean.add('$print$card$sheba');
      }
      if (v.verdict != MediaVerdict.like || kind != 'photo') return v;
      List<int>? small;
      try {
        small = await shrinkForSync(await f.readAsBytes());
        if (small.length > 280 * 1024) small = null;
      } catch (_) {}
      return MediaLook(v.verdict, number: v.number, seen: v.seen, pic: small);
    } catch (_) {
      return const MediaLook(MediaVerdict.unread);
    }
  }

  /// The decision itself, from what was read or heard.
  static MediaLook judge(String raw, {required bool voice, required bool read, required String card, required String sheba, bool bankcard = false}) {
    final text = voice ? '$raw\n${PayGuard.spoken(raw)}' : raw;
    final n = PayGuard.foreign(text, card: card, sheba: sheba) ?? PayGuard.foreignInPieces([voice ? PayGuard.spoken(raw) : raw], card: card, sheba: sheba);
    if (n != null) return MediaLook(MediaVerdict.foreign, number: n, seen: raw);
    if (!read) return MediaLook(MediaVerdict.unread, seen: raw);
    final own = PayGuard.hasOwn(voice ? PayGuard.spoken(raw) : raw, card: card, sheba: sheba);
    if (PayGuard.looksLike(voice ? PayGuard.spoken(raw) : raw, card: card, sheba: sheba) || (bankcard && !own)) return MediaLook(MediaVerdict.like, seen: raw);
    return MediaLook(MediaVerdict.ok, seen: raw);
  }

  static Future<({String text, bool card, bool read})> _photo(String path, bool out) async {
    // on the iPhone itself first: a clear foreign card is caught without leaving the phone
    final lines = await InzoNative.recognizeText(path);
    final here = (lines ?? const <String>[]).join('\n');
    if (!out || PayGuard.numbers(here).isNotEmpty) return (text: here, card: false, read: lines != null);
    try {
      final bytes = await shrinkForSync(await File(path).readAsBytes());
      final j = await Server.call('POST', '/team/look', body: {'pic': base64Encode(bytes)}, wait: const Duration(seconds: 45));
      if (j['read'] == true) return (text: '$here\n${j['text'] ?? ''}', card: j['card'] == true, read: true);
    } catch (_) {}
    return (text: here, card: false, read: lines != null);
  }

  static Future<({String text, bool card, bool read})> _voice(String path, bool out) async {
    final ext = path.split('.').last.toLowerCase();
    final here = ShenavaStt.I.ready && (ext == 'ogg' || ext == 'oga');
    if (!out && !here) return (text: '', card: false, read: false);
    try {
      // without a yes, only the model on this phone hears it
      final t = out ? await Tools.transcribe('guard', path, keep: false, show: false) : (await ShenavaStt.I.transcribePcm(await VoiceEngine.pcm16k(path)) ?? '');
      // the marks TinyASR writes between the numbers («۶۰۳۷، ۹۹۱۱») don't break a card number in pieces
      return (text: t.replaceAll(RegExp('[،؛,.:؟!?]+'), ' '), card: false, read: t.trim().isNotEmpty);
    } catch (_) {
      return (text: '', card: false, read: false);
    }
  }

  static Future<({String text, bool card, bool read})> _video(String path, bool out) async {
    final dir = await getTemporaryDirectory();
    final frames = await InzoNative.videoFrames(path, dir.path);
    var text = '', card = false, read = frames.isNotEmpty;
    for (final f in frames) {
      final r = await _photo(f, out);
      text = '$text\n${r.text}';
      card = card || r.card;
      read = read && r.read;
      try {
        File(f).deleteSync();
      } catch (_) {}
    }
    return (text: text, card: card, read: read);
  }
}

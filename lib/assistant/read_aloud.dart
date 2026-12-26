import '../ai/private_words.dart';
import '../app_state.dart';
import '../data.dart';
import 'brain.dart';

/// What you say about its voice (26-12), told apart before anything else.
enum VoiceAsk {
  /// «صداتو فعال کن»، «حرف بزن»: half an hour with its voice.
  on,

  /// «ساکت شو»: silent at once.
  off,

  /// «بلند بخون»، «دستم بنده، بگو چی نوشته»: reads the messages, and the half hour starts.
  read,
  next,
  again,
  slower,
  faster,

  /// «رمزش رو هم بخون»: what was left out for privacy.
  secret,

  /// «بسه» in the middle of reading.
  enough;

  static const _voice = r'(?:صدا(?:ت|تو|ی خودت)?(?: رو| را)?)';
  static final _on = RegExp(
      r'^(?:خب |لطفا |اینزو )*(?:' '$_voice' r' (?:فعال|روشن|وصل|باز) ?(?:کن|ش کن|بشه)|(?:باهام |با من |برام )?حرف بزن(?: باهام| برام)?|با صدا (?:جواب بده|بگو|حرف بزن|باهام حرف بزن)|بلند (?:جواب بده|حرف بزن|بگو)|(?:باهام )?صحبت کن(?: باهام)?|turn (?:on )?your voice(?: on)?|voice on|talk to me|speak(?: up| to me)?)$');
  static final _off = RegExp(
      r'^(?:خب |لطفا |اینزو )*(?:ساکت(?: شو| باش)?|دیگه حرف نزن|حرف نزن|هیس|' '$_voice' r' (?:قطع|خاموش|غیر ?فعال|بی ?صدا) کن|' '$_voice' r' (?:ببند|ببر)|بی ?صدا (?:شو|باش|جواب بده)|بدون صدا(?: جواب بده)?|be quiet|quiet|mute|voice off|stop talking)$');
  static final _busy = RegExp(
      r'(?:دست(?:م|ام|هام) (?:بنده|گیره|پره|خیسه|کثیفه|بند هست)|(?:پشت فرمون(?:م| هستم)?|دارم رانندگی میکنم|رانندگی میکنم)|نمی ?(?:تونم|توانم) (?:نگاه(?:ش| کنم)?(?: کنم)?|ببینم|بخونم|گوشی رو نگاه کنم)|my hands are full|i.?m driving|i can.?t look)');
  static final _aloud = RegExp(
      r'(?:بلند(?: بلند)? بخون|با صدا بخون|برام بخون|بخون برام|بخونش(?:ون)?(?: برام)?$|^بخون$|(?:پیام|پیاما|پیامها|پیام ها)\S*(?: \S+){0,4} (?:رو |را )?(?:برام )?بخون|read .*(?:aloud|out loud|to me|messages?))');
  static final _what = RegExp(r'(?:چی ?(?:نوشته|گفته|میگه|فرستاده|نوشتن|گفتن)|چی ?ان پیاما)');

  /// [reading]: messages are being read now, so «بعدی» and «بسه» are about them.
  /// [voiceOn]: its voice is on, so «چی نوشته» is answered by reading.
  static VoiceAsk? of(String said, {bool reading = false, bool voiceOn = false}) {
    final s = AssistantBrain.norm(said);
    if (s.isEmpty) return null;
    final short = s.split(' ').length <= 5;
    if (reading) {
      if (RegExp(r'^(?:بسه|کافیه|تمومش کن|نخون|دیگه نخون|ولش کن|بس کن|enough|stop)(?: دیگه)?$').hasMatch(s)) return enough;
      if (RegExp(r'^(?:خب |آره |اره )?(?:بعدی|بعدیش|بعدیو|بعدی رو|برو بعدی|ادامه|ادامه بده|بقیه ?ش|بقیه رو|next|go on|continue)(?: بخون| رو بخون)?$').hasMatch(s)) return next;
      if (RegExp(r'^(?:دوباره|یه بار دیگه|یک بار دیگه|نشنیدم|چی گفتی|again|repeat)(?: بخون(?:ش)?| بگو)?$').hasMatch(s)) return again;
    }
    if ((reading || voiceOn) && short) {
      if (RegExp(r'(?:آروم ?تر|یواش ?تر|slower)').hasMatch(s)) return slower;
      if (RegExp(r'^(?:تند ?تر|سریع ?تر|faster)').hasMatch(s)) return faster;
      if (RegExp(r'(?:رمز|پسورد|کد|شماره کارت|شبا|رقم)\S*(?: \S+){0,2} (?:رو |را )?(?:هم )?(?:بخون|بگو)').hasMatch(s)) return secret;
    }
    if (_off.hasMatch(s)) return off;
    if (_on.hasMatch(s)) return on;
    // «متن عکس رو بخون», «سفارشا رو بخون» are other jobs
    if (RegExp(r'(?:عکس|تصویر|سفارش|رسید|آدرس|محصول|کامنت|اسم)').hasMatch(s)) return null;
    if (_aloud.hasMatch(s)) return read;
    if (_busy.hasMatch(s) && (_what.hasMatch(s) || RegExp(r'بخون|پیام').hasMatch(s))) return read;
    if (voiceOn && _what.hasMatch(s) && short) return read;
    // «دستم بنده» by itself: it answers aloud from now on
    return _busy.hasMatch(s) && s.replaceAll(_busy, '').trim().split(' ').where((w) => w.length > 2).isEmpty ? on : null;
  }

  /// «دستم بنده» and the like taken out, for a command that also says that («دستم بنده، چند نفر منتظرن»).
  static String? rest(String said) {
    final s = AssistantBrain.norm(said);
    if (!_busy.hasMatch(s)) return null;
    final r = s.replaceAll(_busy, ' ').replaceAll(RegExp(r'^(?:\s+|و\s|بهم\s|بگو(?= (?:چند|کی|چی)))+|\s+$'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
    return r.split(' ').length >= 2 ? r : null;
  }
}

/// One chat's messages as they're read: «سارا نوشته: …».
class ReadItem {
  ReadItem(this.convId, this.text, this.whole);
  final String convId;

  /// What's said ([whole]: with the passwords and cards in it, only when you ask).
  final String text, whole;
  bool get hides => text != whole;
}

/// The messages being read, one chat at a time.
class ReadAloud {
  ReadAloud._();
  static final I = ReadAloud._();

  List<ReadItem> list = const [];
  int at = 0;
  DateTime _last = DateTime(2000);

  /// «بعدی» still means these for a few minutes.
  bool get active => list.isNotEmpty && DateTime.now().difference(_last).inMinutes < 4;
  bool get more => at + 1 < list.length;
  ReadItem? get now {
    _last = DateTime.now();
    return at < list.length ? list[at] : null;
  }

  void start(List<ReadItem> l) {
    list = l;
    at = 0;
    _last = DateTime.now();
  }

  ReadItem? next() {
    if (!more) return null;
    at++;
    return now;
  }

  void clear() {
    list = const [];
    at = 0;
  }

  /// What to read: [chat] (one you named, or the open one), or every chat waiting for you.
  static List<ReadItem> of(AppState store, {Conversation? chat, bool fa = true}) {
    if (chat != null) {
      final x = item(store, chat, fa);
      return [if (x != null) x];
    }
    return [
      for (final c in store.sortedConversations.where((c) => !c.archived && !c.muted && c.kind != 'channel' && c.kind != 'saved' && c.unread > 0).take(15))
        if (item(store, c, fa) case final x?) x,
    ];
  }

  /// The messages they sent since your last answer (the last one, if you answered them all).
  static ReadItem? item(AppState store, Conversation c, bool fa) {
    final all = c.messages.where((m) => m.kind != MsgKind.handoff && m.sender != Sender.system && !m.service).toList();
    final theirs = <Message>[];
    for (final m in all.reversed) {
      if (m.mine) {
        if (theirs.isNotEmpty) break;
        continue; // you wrote last: what they said before that
      }
      theirs.insert(0, m);
      if (theirs.length >= 8) break;
    }
    if (theirs.isEmpty) return null;
    final name = store.customer(c.customerId).first(fa);
    final said = StringBuffer(), whole = StringBuffer();
    String? who;
    var asked = false;
    for (final m in theirs) {
      final by = m.fromFirst ?? name;
      final (hid, full) = words(m, fa, after: asked);
      asked = PrivateWords.about(m.text);
      final head = by == who ? '. ' : '${who == null ? '' : '. '}$by${c.kind == 'group' && who == null ? (fa ? ' توی گروه $name' : ' in $name') : ''}${m.kind == MsgKind.text ? (fa ? ' نوشته: ' : ' wrote: ') : ' '}';
      said.write('$head$hid');
      whole.write('$head$full');
      who = by;
    }
    return ReadItem(c.id, '$said', '$whole');
  }

  /// Passwords, login codes, cards and Shebas are named, not read (a phone number is read).
  static String mask(String raw, bool fa, {bool after = false}) => PrivateWords.each(raw, (kind, w) {
        final n = PrivateWords.latin(w).replaceAll(RegExp(r'\D'), '');
        return switch (kind) {
          'رمز' => fa ? ' یه رمز که نمی‌خونم ' : ' a password I won’t read ',
          'شبا' => fa ? ' یه شماره شبا ' : ' an IBAN ',
          'شماره' => n.length == 16 ? (fa ? ' یه شماره کارت ' : ' a card number ') : w,
          _ => w,
        };
      }, after: after);

  /// (as it's read, with nothing left out)
  static (String, String) words(Message m, bool fa, {bool after = false}) {
    String t(String a, String b) => fa ? a : b;
    var raw = m.kind == MsgKind.text ? m.text.trim() : m.caption.trim();
    if (raw.length > 600) raw = '${raw.substring(0, 600)}${t('… بقیه‌ش بلنده', '… and more')}';
    final hid = mask(raw, fa, after: after);
    final what = switch (m.kind) {
      MsgKind.photo => t('یه عکس فرستاده', 'sent a photo'),
      MsgKind.video => t('یه ویدیو فرستاده', 'sent a video'),
      MsgKind.videoNote => t('یه ویدیو مسیج فرستاده', 'sent a video message'),
      MsgKind.voice => t('یه ویس فرستاده', 'sent a voice message'),
      MsgKind.audio => t('یه آهنگ فرستاده', 'sent a song'),
      MsgKind.file => t('یه فایل فرستاده', 'sent a file'),
      MsgKind.sticker => t('یه استیکر فرستاده', 'sent a sticker'),
      _ => '',
    };
    if (what.isEmpty) return (hid, raw);
    if (raw.isEmpty || m.kind == MsgKind.sticker || m.kind == MsgKind.voice) return (what, what);
    return ('$what${t(' و نوشته: ', ' and wrote: ')}$hid', '$what${t(' و نوشته: ', ' and wrote: ')}$raw');
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:photo_manager/photo_manager.dart' as pm;
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:video_player/video_player.dart';

import 'app_state.dart';
import 'channels/social.dart';
import 'channels/telegram.dart';
import 'data.dart';
import 'media.dart';
import 'media/voice_engine.dart';
import 'media/viewer.dart';
import 'net_type.dart';
import 'server.dart' show ApiError;
import 'theme.dart';
import 'tools.dart';
import 'widgets.dart';

/// Playback mode: always the bottom (loud) speaker, keeps playing in the background.
/// The recorder switches iOS to "call" mode, which routes sound to the earpiece —
/// so before every playback we switch back.
Future<void> audioForPlayback() async {
  try {
    final s = await AudioSession.instance;
    await s.configure(const AudioSessionConfiguration.music());
    await s.setActive(true);
  } catch (_) {}
}

/// Recording mode (only while recording), still using the loud speaker.
/// Like Instagram, the voice is always taken from the phone's own microphone, even with
/// Bluetooth headphones on (their call-quality mic sounds thin); sound still plays through
/// them. iPhone: only A2DP (listening) is allowed, not the Bluetooth hands-free mic.
Future<void> audioForRecording() async {
  try {
    final s = await AudioSession.instance;
    await s.configure(AudioSessionConfiguration(
      avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
      avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.defaultToSpeaker | AVAudioSessionCategoryOptions.allowBluetoothA2dp,
      avAudioSessionMode: AVAudioSessionMode.defaultMode,
    ));
    await s.setActive(true);
  } catch (_) {}
}

/// Android asks for the microphone at runtime; recording without it crashes the
/// recorder. iPhone asks by itself the first time the recorder starts.
Future<bool> micPermission() async {
  if (!Platform.isAndroid) return true;
  try {
    final s = SpeechToText();
    if (await s.hasPermission) return true;
    await s.initialize(); // shows Android's "allow microphone?" prompt
    return await s.hasPermission;
  } catch (_) {
    return false;
  }
}

Future<void> setupAudio() async {
  VoiceEngine.I.beforePlayback = audioForPlayback;
  await audioForPlayback();
}

Future<void> _activateAudio() => audioForPlayback();

/// Local file for a message's media, downloading it from Telegram when needed.
Future<String?> resolveMedia(BuildContext context, Message m) => resolveMediaWith(AppScope.read(context), m);

/// The same without a screen (music keeps going after its chat is closed).
Future<String?> resolveMediaWith(AppState store, Message m) async {
  if (m.localPath != null) {
    final p = Media.resolve(m.localPath!);
    if (File(p).existsSync()) return p;
  }
  // Instagram / WhatsApp: ask for a fresh link and download it
  if (m.remote != null) {
    final p = await SocialAdapter.fetchRemote(m);
    if (p != null) store.liveTick();
    return p;
  }
  if (m.fileId == null) return null;
  final a = store.hub.adapterFor(Channel.tg);
  if (a is TelegramAdapter) return a.mediaPath(m);
  return null;
}

/// Opens a photo full screen, a video in the built-in player, or a file in the system viewer.
Future<void> openMedia(BuildContext context, Message m, {List<Message>? gallery, String Function(Message)? senderOf}) async {
  HapticFeedback.selectionClick();
  final fa = context.isFa;
  // Photos and videos open in the chat-wide gallery (swipe between them, like Telegram).
  if (m.kind == MsgKind.photo || m.kind == MsgKind.video) {
    final items = (gallery ?? [m]).where((x) => x.kind == MsgKind.photo || x.kind == MsgKind.video).toList();
    if (!items.contains(m)) items.add(m);
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, __, ___) => MediaGallery(items: items, initial: items.indexOf(m), senderOf: senderOf),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
    return;
  }
  final p = await resolveMedia(context, m);
  if (!context.mounted) return;
  if (p == null) {
    toast(context, fa ? 'دانلود فایل انجام نشد؛ اتصال اینترنت یا پراکسی رو چک کن' : 'Download failed — check the connection or proxy');
    return;
  }
  if (m.kind == MsgKind.photo || m.kind == MsgKind.sticker) {
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (_, __, ___) => PhotoViewer(path: p),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
  } else if (m.kind == MsgKind.video || m.kind == MsgKind.videoNote) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => VideoScreen(path: p)));
  } else {
    final r = await OpenFilex.open(p);
    if (r.type != ResultType.done && context.mounted) {
      toast(context, fa ? 'برنامه‌ای برای باز کردن این فایل نیست' : 'No app can open this file');
    }
  }
}

/// What the media viewer can do in the chat it was opened from (set by the open chat).
class MediaActions {
  static String? chatId;
  static void Function(Message m)? forward;
  static void Function(Message m)? showInChat;
  static void Function(String path)? sendPhoto;
  static void Function(Message m)? addToProducts;

  static void clear(String id) {
    if (chatId != id) return;
    chatId = null;
    forward = null;
    showInChat = null;
    sendPhoto = null;
    addToProducts = null;
  }
}

/// Saves a photo or video file to the phone's gallery.
Future<bool> saveToGallery(BuildContext context, String path, {required bool video}) async {
  try {
    final perm = await pm.PhotoManager.requestPermissionExtend(
      requestOption: const pm.PermissionRequestOption(iosAccessLevel: pm.IosAccessLevel.addOnly),
    );
    if (!perm.hasAccess && perm != pm.PermissionState.limited) {
      if (context.mounted) toast(context, context.tr('اجازه‌ی دسترسی به گالری داده نشد', 'No permission for Photos'));
      return false;
    }
    final name = path.split('/').last;
    if (video) {
      await pm.PhotoManager.editor.saveVideo(File(path), title: name);
    } else {
      await pm.PhotoManager.editor.saveImageWithPath(path, title: name);
    }
    HapticFeedback.lightImpact();
    if (context.mounted) toast(context, context.tr('در گالری ذخیره شد', 'Saved to Photos'));
    return true;
  } catch (_) {
    if (context.mounted) toast(context, context.tr('ذخیره نشد', 'Could not save'));
    return false;
  }
}

/// The system share sheet (send to another app, AirDrop, save to Files…).
Future<void> shareFile(BuildContext context, String path) async {
  try {
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(ShareParams(
      files: [XFile(path)],
      sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ));
  } catch (_) {
    await OpenFilex.open(path);
  }
}

/// Called when you play a voice / video message (reports "listened" to the channel).
void Function(Message m)? onListened;

/// Download progress of a message's file (0..1) while it downloads, null otherwise.
double? _progress(Message m) => TelegramService.I.progressOf(m.fileId);

/// Thin ring that fills while a file downloads.
class DownloadRing extends StatelessWidget {
  const DownloadRing({super.key, required this.message, required this.size, required this.color, required this.child});

  final Message message;
  final double size;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: TelegramService.I.fileTick,
      builder: (context, _, __) {
        // downloading (no local file yet) or uploading (your message still sending)
        final p = (message.localPath == null || message.status == 0) ? _progress(message) : null;
        return Stack(alignment: Alignment.center, children: [
          child,
          if (p != null)
            SizedBox(
              width: size,
              height: size,
              child: CircularProgressIndicator(value: p == 0 ? null : p, strokeWidth: 2.5, color: color, backgroundColor: color.withAlpha(50)),
            ),
        ]);
      },
    );
  }
}

/// Full-screen photo with pinch-to-zoom; swipe down or tap ✕ to close.
class PhotoViewer extends StatelessWidget {
  const PhotoViewer({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(
          child: GestureDetector(
            onVerticalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0).abs() > 300) Navigator.of(context).pop();
            },
            child: InteractiveViewer(maxScale: 5, child: Center(child: Image.file(File(path)))),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: AlignmentDirectional.topEnd,
            child: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28)),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: IconButton(onPressed: () => OpenFilex.open(path), icon: const Icon(Icons.ios_share_rounded, color: Colors.white, size: 26)),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Built-in video player (full screen).
class VideoScreen extends StatefulWidget {
  const VideoScreen({super.key, required this.path});

  final String path;

  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  late final VideoPlayerController _c = VideoPlayerController.file(File(widget.path));
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _activateAudio();
    _c.initialize().then((_) {
      if (!mounted) return;
      setState(() => _ready = true);
      _c.play();
    });
    _c.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = _c.value;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Center(
          child: _ready
              ? GestureDetector(
                  onTap: () => v.isPlaying ? _c.pause() : _c.play(),
                  child: AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(_c)),
                )
              : const CircularProgressIndicator(color: Colors.white),
        ),
        if (_ready && !v.isPlaying)
          IgnorePointer(
            child: Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(color: Color(0x8C000000), shape: BoxShape.circle),
                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 40),
              ),
            ),
          ),
        SafeArea(
          child: Align(
            alignment: AlignmentDirectional.topEnd,
            child: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28)),
          ),
        ),
        if (_ready)
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: VideoProgressIndicator(_c, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Colors.white, bufferedColor: Color(0x55FFFFFF))),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Small blurred preview that Telegram sends with photos and videos.
Widget miniThumb(String? b64, {BoxFit fit = BoxFit.cover}) {
  // no preview at all (Instagram / WhatsApp send none): a calm frosted tile, not a black box
  if (b64 == null || b64.isEmpty) return const _NoThumb();
  try {
    // Telegram's preview is only ~40 px: a soft blur turns the blocky pixels
    // into a smooth, Telegram-like placeholder.
    return ClipRect(
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 9, sigmaY: 9, tileMode: TileMode.clamp),
        child: Image.memory(base64Decode(b64), fit: fit, gaplessPlayback: true, filterQuality: FilterQuality.medium),
      ),
    );
  } catch (_) {
    return const _NoThumb();
  }
}

class _NoThumb extends StatelessWidget {
  const _NoThumb();

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: C.dark ? const [Color(0xFF2C2C33), Color(0xFF1E1E24)] : const [Color(0xFFE9E9EE), Color(0xFFDADAE1)],
          ),
        ),
      );
}

/// A hairline around a photo / video in the chat, so its edge shows on any background (0.50).
BoxDecoration mediaEdge(BorderRadius r) => BoxDecoration(
      borderRadius: r,
      border: Border.all(color: (C.dark ? Colors.white : Colors.black).withValues(alpha: C.dark ? 0.10 : 0.07), width: 0.7),
    );

/// Photos download by themselves once they're on screen (Telegram's default
/// "auto-download photos"), so the chat shows real pictures, not blurry ones.
/// Only photos up to 3 MB; videos and files still wait for a tap.
class AutoFetch extends StatefulWidget {
  const AutoFetch({super.key, required this.message, required this.child});

  final Message message;
  final Widget child;

  static final Set<String> _tried = {};
  static const int maxBytes = 3 * 1024 * 1024;

  /// Photos up to 3 MB and voices up to 1 MB come down by themselves (play shows straight away).
  static bool wants(Message m) =>
      (m.kind == MsgKind.photo || m.kind == MsgKind.voice) &&
      (m.fileId != null || m.remote != null) &&
      m.size <= (m.kind == MsgKind.voice ? 1024 * 1024 : maxBytes) &&
      (m.localPath == null || !File(Media.resolve(m.localPath!)).existsSync());

  @override
  State<AutoFetch> createState() => _AutoFetchState();
}

class _AutoFetchState extends State<AutoFetch> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _go());
  }

  Future<void> _go() async {
    final m = widget.message;
    if (!mounted || !AutoFetch.wants(m)) return;
    // respects Settings › Data › auto-download photos
    final st = AppScope.read(context).settings;
    final on = m.kind == MsgKind.voice ? st.autoVoice : st.autoPhotos;
    if (!on || !(st.autoOnMobile || NetType.wifi) || !AutoFetch._tried.add(m.id)) return;
    try {
      final p = await resolveMedia(context, m);
      if (p != null && mounted) AppScope.read(context).liveTick();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

String mmss(int seconds) => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// The same in the app's language (Persian digits in Persian).
String mmssOf(BuildContext context, int seconds) => context.isFa ? faDigits(mmss(seconds)) : mmss(seconds);

/// Telegram's voice waveform: 5-bit samples packed in a byte string.
List<double> decodeWaveform(String? b64, {int bars = 34}) {
  List<int> samples = [];
  if (b64 != null && b64.isNotEmpty) {
    try {
      final bytes = base64Decode(b64);
      final count = bytes.length * 8 ~/ 5;
      for (var i = 0; i < count; i++) {
        final bit = i * 5;
        final byte = bit >> 3;
        final shift = bit & 7;
        var v = bytes[byte] >> shift;
        if (shift > 3 && byte + 1 < bytes.length) v |= bytes[byte + 1] << (8 - shift);
        samples.add(v & 31);
      }
    } catch (_) {
      samples = [];
    }
  }
  if (samples.isEmpty) {
    final rnd = math.Random(7);
    return List.generate(bars, (_) => 0.25 + rnd.nextDouble() * 0.75);
  }
  return List.generate(bars, (i) {
    final from = i * samples.length ~/ bars;
    final to = math.max(from + 1, (i + 1) * samples.length ~/ bars);
    var peak = 0;
    for (var j = from; j < to && j < samples.length; j++) {
      peak = math.max(peak, samples[j]);
    }
    return 0.15 + 0.85 * peak / 31;
  });
}

/// The recorder's waveform as Telegram's packed 5-bit string (what [decodeWaveform] reads).
/// Accepts plain 0–31 samples or bytes that are already packed.
String? waveformFromRecorder(List<int> data) {
  if (data.isEmpty) return null;
  final samples = data.every((v) => v >= 0 && v <= 31);
  if (!samples) return base64Encode(data.map((v) => v & 0xff).toList());
  // keep it to ~100 samples like Telegram
  final src = data.length > 100 ? List.generate(100, (i) => data[i * data.length ~/ 100]) : data;
  final bytes = List<int>.filled((src.length * 5 + 7) ~/ 8, 0);
  for (var i = 0; i < src.length; i++) {
    final bit = i * 5;
    final byte = bit >> 3;
    final shift = bit & 7;
    final v = src[i] & 31;
    bytes[byte] |= (v << shift) & 0xff;
    if (shift > 3 && byte + 1 < bytes.length) bytes[byte + 1] |= v >> (8 - shift);
  }
  return base64Encode(bytes);
}

/// Voice message, Telegram-style: play / pause, drag on the waveform to seek,
/// 1x / 1.5x / 2x, download ring, and the next voice plays by itself.
class VoiceMessage extends StatelessWidget {
  const VoiceMessage({super.key, required this.message, required this.mine, required this.meta, this.title});

  final Message message;
  final bool mine;
  final Widget meta;
  final String? title;

  Future<void> _play(BuildContext context, {double? at}) async {
    final e = VoiceEngine.I;
    if (message.fileId == null && message.localPath == null && message.remote == null) {
      toast(context, context.tr('این پیام صوتی هنوز در دسترس نیست', 'This voice message isn’t available yet'));
      return;
    }
    if (e.isCurrent(message.id) && at == null) {
      e.playing ? await e.pause() : await e.play(message.id, '', title: title);
      return;
    }
    if (e.isCurrent(message.id) && at != null) {
      await e.seekFraction(at);
      return;
    }
    HapticFeedback.selectionClick();
    final p = await resolveMedia(context, message);
    if (!context.mounted) return;
    if (p == null) {
      toast(context, context.tr('پیام صوتی دانلود نشد؛ اتصال رو چک کن', 'Could not download the voice message'));
      return;
    }
    await _activateAudio();
    try {
      await e.play(message.id, p, title: title);
      if (!message.listened && !message.mine) onListened?.call(message);
      if (at != null) await e.seekFraction(at);
    } catch (_) {
      if (context.mounted) toast(context, context.tr('این پیام صوتی پخش نشد', 'This voice message could not be played'));
    }
  }

  /// Voice → text, only for you (Telegram Premium's "→A", for everyone).
  Future<void> _transcribe(BuildContext context) async {
    if (Tools.transcriptOf(message.id) != null) {
      HapticFeedback.selectionClick();
      Tools.toggleOpen(message.id);
      return;
    }
    if (Tools.busy.value.contains(message.id)) return;
    HapticFeedback.selectionClick();
    final p = await resolveMedia(context, message);
    if (!context.mounted) return;
    if (p == null) {
      toast(context, context.tr('پیام صوتی دانلود نشد؛ اتصال رو چک کن', 'Could not download the voice message'));
      return;
    }
    try {
      await Tools.transcribe(message.id, p, language: context.isFa ? 'fa' : '');
    } on ApiError catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bars = decodeWaveform(message.waveform);
    return AnimatedBuilder(
      animation: Listenable.merge([VoiceEngine.I, TelegramService.I.fileTick, Tools.busy, Tools.tick]),
      builder: (context, _) {
        final e = VoiceEngine.I;
        final current = e.isCurrent(message.id);
        final playing = current && e.playing;
        final dur = current ? e.duration.inMilliseconds : 0;
        final frac = current && dur > 0 ? (e.position.inMilliseconds / dur).clamp(0.0, 1.0) : 0.0;
        final on = mine ? Colors.white : C.accent;
        final off = mine ? const Color(0x80FFFFFF) : C.sub3;
        final shown = current ? (e.position.inSeconds) : message.duration;
        final said = Tools.transcriptOf(message.id);
        final working = Tools.busy.value.contains(message.id);
        final row = Row(children: [
          MediaButton(
            message: message,
            size: 42,
            bg: mine ? Colors.white : C.accent,
            fg: mine ? C.accent : Colors.white,
            readyIcon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            playAfterDownload: false,
            onReady: () => _play(context),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              LayoutBuilder(builder: (context, box) {
                void seek(double dx) => _play(context, at: (dx / box.maxWidth).clamp(0.0, 1.0));
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => seek(d.localPosition.dx),
                  onHorizontalDragUpdate: (d) {
                    if (current) seek(d.localPosition.dx);
                  },
                  child: SizedBox(
                    height: 24,
                    width: double.infinity,
                    child: _LiveWave(bars: bars, on: on, off: off, current: current, playing: playing, frac: frac),
                  ),
                );
              }),
              const SizedBox(height: 4),
              Row(children: [
                AutoText(mmssOf(context, shown), style: TextStyle(fontSize: 11.5, color: mine ? const Color(0xE6FFFFFF) : C.sub, fontFeatures: const [FontFeature.tabularFigures()])),
                // not played yet (yours: by them; theirs: by you) — like Telegram
                if (!message.listened && !current)
                  Container(margin: const EdgeInsets.only(left: 5), width: 6, height: 6, decoration: BoxDecoration(color: mine ? Colors.white : C.accent, shape: BoxShape.circle)),
                if (current) ...[
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      e.cycleSpeed();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: mine ? const Color(0x33FFFFFF) : C.accentSoft, borderRadius: BorderRadius.circular(8)),
                      child: AutoText(e.speed == 1.0 ? '1x' : (e.speed == 1.5 ? '1.5x' : '2x'),
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: mine ? Colors.white : C.accent)),
                    ),
                  ),
                ],
                const Spacer(),
                meta,
              ]),
            ]),
          ),
          if (Tools.voiceText || said != null) ...[
            const SizedBox(width: 8),
            // →A  : the voice as text
            Tap(
              onTap: () => _transcribe(context),
              label: context.tr('متن ویس', 'Voice to text'),
              scale: 0.88,
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: mine ? const Color(0x33FFFFFF) : C.accentSoft, borderRadius: BorderRadius.circular(11)),
                child: working
                    ? Padding(padding: const EdgeInsets.all(9), child: CircularProgressIndicator(strokeWidth: 2, color: mine ? Colors.white : C.accent))
                    : said != null && Tools.open.contains(message.id)
                        ? Icon(Icons.keyboard_arrow_up_rounded, size: 19, color: mine ? Colors.white : C.accent)
                        // like Telegram's «→A»: clearly «to text»
                        : Center(
                            child: Text(context.isFa ? '→م' : '→A',
                                textDirection: TextDirection.ltr,
                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, height: 1, color: mine ? Colors.white : C.accent)),
                          ),
              ),
            ),
          ],
        ]);
        if (said == null || !Tools.open.contains(message.id)) return row;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          row,
          const SizedBox(height: 6),
          GestureDetector(
            onLongPress: () {
              Clipboard.setData(ClipboardData(text: said));
              HapticFeedback.selectionClick();
              toast(context, context.tr('متن ویس کپی شد', 'Copied'));
            },
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
              decoration: BoxDecoration(color: mine ? const Color(0x1FFFFFFF) : C.accentSoft, borderRadius: BorderRadius.circular(12)),
              child: AutoText(
                said,
                textDirection: dirOf(said),
                style: TextStyle(fontSize: 14.5, height: 1.45, color: mine ? Colors.white : C.ink),
              ),
            ),
          ),
        ]);
      },
    );
  }
}

/// Opens the full-screen player (music and voice messages).
void openFullPlayer(BuildContext context) {
  HapticFeedback.selectionClick();
  Navigator.of(context).push(PageRouteBuilder<void>(
    opaque: false,
    transitionDuration: const Duration(milliseconds: 380),
    reverseTransitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (_, __, ___) => const MusicPlayerScreen(),
    transitionsBuilder: (_, a, __, child) =>
        SlideTransition(position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: kEase, reverseCurve: Curves.easeInCubic)), child: child),
  ));
}

String _speedLabel(double s) => s == 1.0 ? '1x' : (s == 1.5 ? '1.5x' : '2x');

/// While something plays: a slim capsule under the folder tabs in the chat list
/// (play / pause, title, time, speed, close). Tap it for the full player.
class InboxMiniPlayer extends StatelessWidget {
  const InboxMiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: VoiceEngine.I,
      builder: (context, _) {
        final e = VoiceEngine.I;
        final show = e.currentId != null && e.currentKind != 'assistant';
        final dur = e.duration.inMilliseconds;
        final frac = dur > 0 ? (e.position.inMilliseconds / dur).clamp(0.0, 1.0) : 0.0;
        final fa = context.isFa;
        final title = e.currentTitle ?? (e.currentKind == 'audio' ? context.tr('موزیک', 'Music') : context.tr('پیام صوتی', 'Voice message'));
        final left = e.duration > e.position ? e.duration - e.position : Duration.zero;
        return AnimatedSize(
          duration: Motion.d(260),
          curve: kEase,
          alignment: Alignment.topCenter,
          child: !show
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                  child: Tap(
                    scale: 0.98,
                    onTap: () => openFullPlayer(context),
                    child: Container(
                      height: 44,
                      clipBehavior: Clip.antiAlias,
                      decoration: squircle(color: C.capsule, radius: 22),
                      child: Stack(children: [
                        // progress fills the capsule softly from the start edge
                        Positioned.fill(
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: FractionallySizedBox(widthFactor: frac, heightFactor: 1, child: ColoredBox(color: C.accent.withAlpha(C.dark ? 40 : 22))),
                          ),
                        ),
                        Row(children: [
                          const SizedBox(width: 4),
                          Tap(
                            onTap: () => e.playing ? e.pause() : e.play(e.currentId!, ''),
                            scale: 0.85,
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle),
                              child: AnimatedSwitcher(
                                duration: Motion.d(180),
                                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                                child: Icon(e.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey(e.playing), color: Colors.white, size: 22),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              AutoText(title, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: dirOf(title), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: C.ink, height: 1.2)),
                              AutoText(
                                [if ((e.currentArtist ?? '').isNotEmpty) e.currentArtist!, '-${fa ? faDigits(mmss(left.inSeconds)) : mmss(left.inSeconds)}'].join(' · '),
                                maxLines: 1,
                                style: TextStyle(fontSize: 11.5, color: C.sub, height: 1.2),
                              ),
                            ]),
                          ),
                          Tap(
                            onTap: e.cycleSpeed,
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(color: e.speed == 1.0 ? Colors.transparent : C.accentSoft, borderRadius: BorderRadius.circular(8), border: Border.all(color: e.speed == 1.0 ? C.line2 : C.accentSoft)),
                              child: Text(_speedLabel(e.speed), textDirection: TextDirection.ltr, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: e.speed == 1.0 ? C.sub : C.accent)),
                            ),
                          ),
                          Tap(
                            onTap: e.stop,
                            label: context.tr('بستن', 'Close'),
                            child: SizedBox(width: 38, height: 44, child: Icon(Icons.close_rounded, size: 20, color: C.sub)),
                          ),
                        ]),
                      ]),
                    ),
                  ),
                ),
        );
      },
    );
  }
}

/// Inside a chat, what's playing sits under the contact's name in the header
/// (tap for the full player). Shows [child] otherwise.
class HeaderNowPlaying extends StatelessWidget {
  const HeaderNowPlaying({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: VoiceEngine.I,
      builder: (context, _) {
        final e = VoiceEngine.I;
        final fa = context.isFa;
        final on = e.currentId != null && e.currentKind != 'assistant';
        final title = e.currentTitle ?? (e.currentKind == 'audio' ? context.tr('موزیک', 'Music') : context.tr('پیام صوتی', 'Voice message'));
        final t = fa ? faDigits(mmss(e.position.inSeconds)) : mmss(e.position.inSeconds);
        return AnimatedSwitcher(
          duration: Motion.d(240),
          transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(a), child: c)),
          child: !on
              ? KeyedSubtree(key: const ValueKey('sub'), child: child)
              : GestureDetector(
                  key: const ValueKey('np'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => openFullPlayer(context),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        e.playing ? e.pause() : e.play(e.currentId!, '');
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Icon(e.playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded, size: 16, color: C.accent),
                      ),
                    ),
                    Flexible(
                      child: AutoText('$title · $t', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: C.accent, fontWeight: FontWeight.w600)),
                    ),
                  ]),
                ),
        );
      },
    );
  }
}

/// Telegram's bar under the chat header while music or a voice plays:
/// play / pause · title — artist · speed · ✕, with a thin progress line.
/// Tap it for the full player.
class ChatNowPlayingBar extends StatelessWidget {
  const ChatNowPlayingBar({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: VoiceEngine.I,
      builder: (context, _) {
        final e = VoiceEngine.I;
        final on = e.currentId != null && e.currentKind != 'assistant';
        final dur = e.duration.inMilliseconds;
        final frac = dur > 0 ? (e.position.inMilliseconds / dur).clamp(0.0, 1.0) : 0.0;
        final voice = e.currentKind != 'audio';
        final title = e.currentTitle ?? (voice ? context.tr('پیام صوتی', 'Voice message') : context.tr('موزیک', 'Music'));
        final artist = e.currentArtist ?? '';
        return AnimatedSize(
          duration: Motion.d(240),
          curve: kEase,
          alignment: Alignment.topCenter,
          child: !on
              ? const SizedBox(width: double.infinity)
              : Material(
                  color: C.glass,
                  child: InkWell(
                    onTap: () => openFullPlayer(context),
                    child: SizedBox(
                      height: 42,
                      child: Stack(children: [
                        Row(children: [
                          Tap(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              e.playing ? e.pause() : e.play(e.currentId!, '');
                            },
                            label: e.playing ? context.tr('توقف', 'Pause') : context.tr('پخش', 'Play'),
                            child: SizedBox(
                              width: 48,
                              height: 42,
                              child: AnimatedSwitcher(
                                duration: Motion.d(160),
                                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                                child: Icon(e.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey(e.playing), color: C.accent, size: 26),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text.rich(
                              TextSpan(children: [
                                TextSpan(text: title, style: TextStyle(fontWeight: FontWeight.w600, color: C.ink)),
                                if (artist.isNotEmpty) TextSpan(text: '  ·  $artist', style: TextStyle(color: C.sub)),
                              ]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textDirection: dirOf(title),
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                          Tap(
                            onTap: e.cycleSpeed,
                            label: context.tr('سرعت', 'Speed'),
                            child: SizedBox(
                              width: 44,
                              height: 42,
                              child: Center(
                                child: Text(_speedLabel(e.speed), textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: e.speed == 1.0 ? C.sub : C.accent)),
                              ),
                            ),
                          ),
                          Tap(
                            onTap: e.stop,
                            label: context.tr('بستن', 'Close'),
                            child: SizedBox(width: 44, height: 42, child: Icon(Icons.close_rounded, size: 20, color: C.sub)),
                          ),
                        ]),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(widthFactor: frac, child: Container(height: 2, color: C.accent)),
                            ),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
        );
      },
    );
  }
}

/// Bar above the chat while a voice message plays (kept for wide layouts).
class VoiceMiniPlayer extends StatelessWidget {
  const VoiceMiniPlayer({super.key});

  @override
  Widget build(BuildContext context) => const InboxMiniPlayer();
}

/// Round video message that plays inside its circle, like Telegram: drag around the
/// ring to seek, tap the badge for 1.5x / 2x.
class VideoNoteMessage extends StatefulWidget {
  const VideoNoteMessage({super.key, required this.message, required this.timeLabel});

  final Message message;
  final String timeLabel;

  @override
  State<VideoNoteMessage> createState() => _VideoNoteMessageState();
}

class _VideoNoteMessageState extends State<VideoNoteMessage> {
  VideoPlayerController? _c;
  bool _loading = false;
  double _speed = 1.0;

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    HapticFeedback.selectionClick();
    final c = _c;
    if (c != null) {
      c.value.isPlaying ? c.pause() : c.play();
      setState(() {});
      return;
    }
    if (VoiceEngine.I.playing) VoiceEngine.I.pause();
    setState(() => _loading = true);
    final p = await resolveMedia(context, widget.message);
    if (!mounted) return;
    if (p == null) {
      setState(() => _loading = false);
      toast(context, context.tr('ویدیو مسیج دانلود نشد؛ اتصال رو چک کن', 'Could not download the video message'));
      return;
    }
    await _activateAudio();
    final ctrl = VideoPlayerController.file(File(p));
    try {
      await ctrl.initialize();
    } catch (_) {
      ctrl.dispose();
      if (mounted) {
        setState(() => _loading = false);
        toast(context, context.tr('این ویدیو پخش نشد', 'This video could not be played'));
      }
      return;
    }
    ctrl.addListener(() {
      if (!mounted) return;
      final v = ctrl.value;
      if (v.isInitialized && !v.isPlaying && v.duration > Duration.zero && v.position >= v.duration) ctrl.seekTo(Duration.zero);
      setState(() {});
    });
    await ctrl.setPlaybackSpeed(_speed);
    if (!widget.message.listened && !widget.message.mine) onListened?.call(widget.message);
    setState(() {
      _c = ctrl;
      _loading = false;
    });
    ctrl.play();
  }

  void _seekAt(Offset local) {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    final dx = local.dx - 105, dy = local.dy - 105;
    var a = math.atan2(dy, dx) + math.pi / 2; // 0 at the top, clockwise
    if (a < 0) a += 2 * math.pi;
    final f = a / (2 * math.pi);
    c.seekTo(Duration(milliseconds: (c.value.duration.inMilliseconds * f).round()));
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final v = c?.value;
    final playing = v?.isPlaying ?? false;
    final progress = (v == null || v.duration.inMilliseconds == 0) ? 0.0 : v.position.inMilliseconds / v.duration.inMilliseconds;
    return GestureDetector(
      onTap: _tap,
      onPanUpdate: c == null ? null : (d) => _seekAt(d.localPosition),
      child: SizedBox(
        width: 210,
        height: 210,
        child: Stack(alignment: Alignment.center, children: [
          ClipOval(
            child: SizedBox(
              width: 200,
              height: 200,
              child: c != null && v!.isInitialized
                  ? FittedBox(fit: BoxFit.cover, child: SizedBox(width: v.size.width, height: v.size.height, child: VideoPlayer(c)))
                  : miniThumb(widget.message.thumb),
            ),
          ),
          if (c != null)
            SizedBox(
              width: 208,
              height: 208,
              child: CircularProgressIndicator(value: progress.clamp(0.0, 1.0), strokeWidth: 3.5, color: Colors.white, backgroundColor: const Color(0x33FFFFFF)),
            )
          else
            MediaButton(
              message: widget.message,
              size: 52,
              readyIcon: Icons.play_arrow_rounded,
              playAfterDownload: false,
              onReady: _tap,
            ),
          if (c != null && !playing)
            Container(
              width: 52,
              height: 52,
              decoration: const BoxDecoration(color: Color(0x8C000000), shape: BoxShape.circle),
              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 32),
            ),
          if (c != null)
            Positioned(
              top: 14,
              right: 22,
              child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  _speed = _speed == 1.0 ? 1.5 : (_speed == 1.5 ? 2.0 : 1.0);
                  c.setPlaybackSpeed(_speed);
                  setState(() {});
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(10)),
                  child: AutoText(_speed == 1.0 ? '1x' : (_speed == 1.5 ? '1.5x' : '2x'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white)),
                ),
              ),
            ),
          Positioned(
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: const Color(0x8C000000), borderRadius: BorderRadius.circular(10)),
              child: AutoText(
                c != null ? mmssOf(context, v!.position.inSeconds) : '${mmssOf(context, widget.message.duration)}${widget.message.listened ? '' : ' •'} · ${widget.timeLabel}',
                style: const TextStyle(fontSize: 11, color: Colors.white),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}


/// Waveform drawn with one painter; while this voice plays it updates every frame
/// (smooth like Telegram) instead of every few hundred milliseconds.
class _LiveWave extends StatefulWidget {
  const _LiveWave({required this.bars, required this.on, required this.off, required this.current, required this.playing, required this.frac});

  final List<double> bars;
  final Color on;
  final Color off;
  final bool current;
  final bool playing;
  final double frac;

  @override
  State<_LiveWave> createState() => _LiveWaveState();
}

class _LiveWaveState extends State<_LiveWave> with SingleTickerProviderStateMixin {
  late final _ticker = createTicker((_) {
    if (mounted) setState(() {});
  });

  @override
  void didUpdateWidget(_LiveWave old) {
    super.didUpdateWidget(old);
    final run = widget.current && widget.playing;
    if (run && !_ticker.isActive) _ticker.start();
    if (!run && _ticker.isActive) _ticker.stop();
  }

  @override
  void initState() {
    super.initState();
    if (widget.current && widget.playing) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var f = widget.frac;
    if (widget.current) {
      final e = VoiceEngine.I;
      final d = e.duration.inMilliseconds;
      if (d > 0) f = (e.position.inMilliseconds / d).clamp(0.0, 1.0);
    }
    return CustomPaint(painter: _WavePainter(widget.bars, f, widget.on, widget.off));
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.bars, this.frac, this.on, this.off);

  final List<double> bars;
  final double frac;
  final Color on;
  final Color off;

  @override
  void paint(Canvas canvas, Size size) {
    final n = bars.length;
    final slot = size.width / n;
    final w = math.min(2.8, slot * 0.6);
    final pOn = Paint()..color = on;
    final pOff = Paint()..color = off;
    for (var i = 0; i < n; i++) {
      final h = 3 + (size.height - 5) * bars[i];
      final x = slot * i + (slot - w) / 2;
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(x, (size.height - h) / 2, w, h), Radius.circular(w));
      canvas.drawRRect(r, (i + 0.5) / n <= frac ? pOn : pOff);
    }
  }

  @override
  bool shouldRepaint(_WavePainter o) => o.frac != frac || o.on != on || o.off != off;
}


String fmtBytes(int b) {
  if (b <= 0) return '';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// Telegram's download cycle on every media button:
/// ↓ (not downloaded) → ✕ with a progress ring (downloading, tap to cancel) → ready icon (play / open).
class MediaButton extends StatelessWidget {
  const MediaButton({
    super.key,
    required this.message,
    required this.readyIcon,
    required this.onReady,
    this.size = 44,
    this.bg = const Color(0x8C000000),
    this.fg = Colors.white,
    this.playAfterDownload = false,
  });

  final Message message;
  final IconData readyIcon;
  final VoidCallback onReady;
  final double size;
  final Color bg;
  final Color fg;
  final bool playAfterDownload;

  bool get _local => message.localPath != null && File(Media.resolve(message.localPath!)).existsSync();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([TelegramService.I.fileTick, SocialAdapter.downloading, SocialAdapter.progressTick]),
      builder: (context, _) {
        final demo = message.fileId == null && message.remote == null;
        final prog = TelegramService.I.progressOf(message.fileId) ?? SocialAdapter.fractionOf(message.remote);
        final uploading = message.mine && message.status == 0 && prog != null;
        final ready = demo || (_local && !uploading);
        final loading = !ready && prog != null;
        final icon = ready ? readyIcon : (loading ? Icons.close_rounded : Icons.arrow_downward_rounded);
        return GestureDetector(
          onTap: () async {
            HapticFeedback.selectionClick();
            if (ready) {
              onReady();
            } else if (loading) {
              if (message.fileId != null) TelegramService.I.cancelDownload(message.fileId!);
              if (message.remote != null) SocialAdapter.cancelDownload(message.remote!);
            } else {
              final p = await resolveMedia(context, message);
              if (p != null && playAfterDownload && context.mounted) onReady();
            }
          },
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(alignment: Alignment.center, children: [
              Container(width: size, height: size, decoration: BoxDecoration(color: bg, shape: BoxShape.circle)),
              if (loading)
                SizedBox(
                  width: size - 4,
                  height: size - 4,
                  child: CircularProgressIndicator(value: prog == 0 ? null : prog, strokeWidth: 2.4, color: fg, backgroundColor: Colors.transparent),
                ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
                child: Icon(icon, key: ValueKey(icon), color: fg, size: size * (loading ? 0.42 : 0.56)),
              ),
            ]),
          ),
        );
      },
    );
  }
}

/// Size line under files and music: "0.8 / 4.3 MB" while downloading, "4.3 MB" otherwise.
/// While your photo / video is being sent: a dim layer, a ring that fills up and
/// "2.4 / 7.7 MB" (like Telegram), instead of only a clock until the tick.
class UploadOverlay extends StatelessWidget {
  const UploadOverlay({super.key, required this.message});

  final Message message;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: TelegramService.I.fileTick,
      builder: (context, _, __) {
        if (!message.mine || message.status != 0) return const SizedBox.shrink();
        final b = TelegramService.I.bytesOf(message.fileId);
        final total = b != null && b.$2 > 0 ? b.$2 : message.size;
        final frac = b != null && b.$2 > 0 ? (b.$1 / b.$2).clamp(0.0, 1.0) : null;
        return Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: Color(0x59000000)),
          Center(
            child: SizedBox(
              width: 50,
              height: 50,
              child: Stack(alignment: Alignment.center, children: [
                Container(decoration: const BoxDecoration(color: Color(0x8C000000), shape: BoxShape.circle)),
                SizedBox(
                  width: 46,
                  height: 46,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: frac ?? 0),
                    duration: const Duration(milliseconds: 250),
                    builder: (_, v, __) => CircularProgressIndicator(value: frac == null ? null : v, strokeWidth: 2.4, color: Colors.white, backgroundColor: Colors.transparent),
                  ),
                ),
                const Icon(Icons.close_rounded, color: Colors.white, size: 22),
                // tap the ring to cancel, like Telegram
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      final store = AppScope.read(context);
                      for (final c in store.conversations) {
                        if (c.messages.contains(message)) {
                          store.deleteMessage(c, message);
                          break;
                        }
                      }
                    },
                  ),
                ),
              ]),
            ),
          ),
          if (total > 0)
            Positioned(
              left: 8,
              top: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(color: const Color(0x8C17171C), borderRadius: BorderRadius.circular(10)),
                child: Text(b == null ? fmtBytes(total) : '${fmtBytes(b.$1).replaceAll(' MB', '').replaceAll(' KB', '')} / ${fmtBytes(total)}',
                    textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 11, color: Colors.white, fontFeatures: [FontFeature.tabularFigures()])),
              ),
            ),
        ]);
      },
    );
  }
}

class BytesLabel extends StatelessWidget {
  const BytesLabel({super.key, required this.message, required this.style, this.pill = false});

  final Message message;
  final TextStyle style;

  /// On a photo / video: a small dark capsule (hidden while the size is unknown).
  final bool pill;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([TelegramService.I.fileTick, SocialAdapter.progressTick]),
      builder: (context, _) {
        final r = message.remote;
        final b = TelegramService.I.bytesOf(message.fileId) ?? (r == null ? null : SocialAdapter.progress[r]);
        final total = b != null && b.$2 > 0 ? b.$2 : message.size;
        if (total <= 0 && b == null) return const SizedBox.shrink();
        final text = b != null ? '${fmtBytes(b.$1).replaceAll(' MB', '').replaceAll(' KB', '')} / ${fmtBytes(total)}' : fmtBytes(total);
        final t = Text(text, textDirection: TextDirection.ltr, style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]));
        if (!pill) return t;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(color: const Color(0x8C17171C), borderRadius: BorderRadius.circular(10)),
          child: t,
        );
      },
    );
  }
}

/// Music file, like Telegram: play button (over the album cover), title, artist, progress.
/// Plays in the background and shows on the lock screen.
class AudioMessage extends StatelessWidget {
  const AudioMessage({super.key, required this.message, required this.mine, required this.meta});

  final Message message;
  final bool mine;
  final Widget meta;

  Future<void> _play(BuildContext context) async {
    final e = VoiceEngine.I;
    if (e.isCurrent(message.id)) {
      e.playing ? await e.pause() : await e.play(message.id, '');
      return;
    }
    final p = await resolveMedia(context, message);
    if (p == null) return;
    try {
      await e.play(message.id, p, title: message.title ?? message.fileName, artist: message.performer, cover: message.thumbPath, kind: 'audio');
    } catch (_) {
      if (context.mounted) toast(context, context.tr('این فایل پخش نشد', 'This file could not be played'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ink = mine ? Colors.white : C.ink;
    final sub = mine ? const Color(0xCCFFFFFF) : C.sub;
    return AnimatedBuilder(
      animation: VoiceEngine.I,
      builder: (context, _) {
        final e = VoiceEngine.I;
        final current = e.isCurrent(message.id);
        final playing = current && e.playing;
        final d = e.duration.inMilliseconds;
        final frac = current && d > 0 ? (e.position.inMilliseconds / d).clamp(0.0, 1.0) : 0.0;
        return Row(children: [
          SizedBox(
            width: 48,
            height: 48,
            child: Stack(alignment: Alignment.center, children: [
              if (message.thumbPath != null)
                ClipOval(child: Image.file(File(message.thumbPath!), width: 48, height: 48, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox())),
              MediaButton(
                message: message,
                size: 46,
                bg: message.thumbPath != null ? const Color(0x66000000) : (mine ? Colors.white : C.accent),
                fg: message.thumbPath != null ? Colors.white : (mine ? C.accent : Colors.white),
                readyIcon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                playAfterDownload: false,
                onReady: () => _play(context),
              ),
            ]),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              AutoText(message.title ?? message.fileName ?? 'Music', maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: dirOf(message.title ?? ''), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: ink)),
              const SizedBox(height: 2),
              if (current)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(value: frac, minHeight: 3, color: ink, backgroundColor: sub.withAlpha(60)),
                  ),
                )
              else
                AutoText((message.performer ?? '').isEmpty ? mmssOf(context, message.duration) : '${message.performer} · ${mmssOf(context, message.duration)}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: sub)),
              Row(children: [
                BytesLabel(message: message, style: TextStyle(fontSize: 11.5, color: sub)),
                const Spacer(),
                meta,
              ]),
            ]),
          ),
        ]);
      },
    );
  }
}

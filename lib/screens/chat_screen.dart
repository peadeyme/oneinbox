import '../ui/glass.dart';
import '../ui/chat_wall.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:ogg_opus_player/ogg_opus_player.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart' as pm;

import '../ai/fake_ai.dart';
import '../assistant/chat_ai.dart';
import '../ui/motion.dart';
import '../assistant/voice_assistant.dart';
import '../assistant/pointer.dart';
import '../assistant/memory.dart';
import '../assistant/companion.dart' show Companion;
import '../server.dart' show ApiError;
import '../tools.dart';
import '../ai/privacy.dart';
import '../app_state.dart';
import '../ops.dart';
import '../receipt_check.dart';
import '../receipt_watch.dart';
import '../chat_bubbles.dart';
import '../media.dart';
import '../media_widgets.dart';
import '../channels/telegram.dart';
import '../channels/social.dart';
import 'social_connect_screen.dart' show groupNum;
import '../printing/send_docs.dart';
import '../media/album_view.dart';
import '../media/text_scan.dart';
import '../media/voice_engine.dart';
import '../store/store_screens.dart' show ProductEditor;
import '../store/site.dart' show SiteProduct;
import 'package:inzo_native/inzo_native.dart';
import 'media_picker.dart';
import 'video_note_recorder.dart';
import '../media/aac_recorder.dart';
import '../media/hq_voice_recorder.dart';
import 'voice_rec_ui.dart';
import 'voice_typing.dart';
import '../media/dictation.dart';
import '../media/shenava_stt.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import '../msg_text.dart';
import 'customer_detail_screen.dart';
import 'orders_screen.dart';
import 'subscription_screen.dart';
import 'settings_screen.dart' show MediaLibraryPage;
import '../settings_kit.dart' show pushPage;
import '../team.dart';
import 'team_widgets.dart';
import '../emoji_panel.dart';

const _reactions = ['❤️', '👍', '🔥', '🥰', '😂', '🙏', '👏']; // D11: 7, like Telegram

class ChatScreen extends StatefulWidget {
  ChatScreen({super.key, required this.conversationId, this.embedded = false, this.draft});

  final bool embedded;

  /// A message waiting in the box (from the sales radar); sent only when you tap send.
  final String? draft;

  final String conversationId;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final _scroll = ScrollController();
  final _input = TextEditingController();
  /// The text in the box was typed by the assistant (purple frame until you touch it).
  bool _assisted = false;

  /// Typing a note for the team instead of a message to the customer.
  bool _noteMode = false;
  final _noteInput = TextEditingController();
  late final ComposerHook _hook = ComposerHook(
    record: _assistantVoice,
    // the box's own tools, by command («رسمی‌ترش کن»…): the same ones you'd tap
    rewrite: (how) async {
      final c = context.store.conversation(widget.conversationId);
      if (c == null) return;
      switch (how) {
        case 'formal':
          await _enhance(c, EnhanceStyle.formal);
        case 'friendly':
          await _enhance(c, EnhanceStyle.friendly);
        case 'shorter':
          await _enhance(c, EnhanceStyle.short);
        case 'better':
          await _enhance(c, EnhanceStyle.polite);
        case 'ai': // X3: «/ai» by voice, as if the button was tapped
          _startAi(c, context.store.customer(c.customerId));
        case 'en' || 'fa':
          await _runAi(c, how == 'en' ? 'این متن رو به انگلیسی ترجمه کن. Translate this text into English.' : 'این متن رو به فارسی ترجمه کن. Translate this text into Persian.', draft: _input.text);
      }
    },
    fill: (text) {
      if (!mounted) return;
      _input.text = text;
      _input.selection = TextSelection.collapsed(offset: text.length);
      setState(() => _assisted = text.isNotEmpty);
    },
    send: () {
      final c = context.store.conversation(widget.conversationId);
      if (c != null && mounted) _sendTyped(c);
    },
    text: () => _input.text,
  );
  final _focus = FocusNode();
  final _initialIds = <String>{};
  bool _formal = false;

  // ── «/ai» ──
  bool get _aiMode => RegExp(r'^/ai(\s|$)', caseSensitive: false).hasMatch(_input.text);
  bool _aiBusy = false;
  bool _aiWrote = false; // the text in the box is the AI's (offer «shorter / formal…»)
  String _aiAsk = '';
  (String, String)? _aiCard; // a summary / translation above the box
  bool _suggestExpanded = false;
  bool _collapsing = false;
  String? _handledFor; // customer message whose suggestion was used or dismissed
  Message? _replyTo;
  Message? _editing;
  int _lastLen = 0;
  bool _lastTyping = false;
  final _keys = <String, GlobalKey>{};
  String? _liftedId; // message currently lifted into the long-press menu
  String? _highlightId; // message flashed after tapping a quote
  bool _showDown = false;
  /// Height of what floats under the chat (input, bars), so the last message clears it.
  double _dockH = 0;
  /// The floating header (and its bars): the messages start under it.
  double _topH = 0;
  int _newWhileUp = 0;

  GlobalKey _keyFor(String id) => _keys.putIfAbsent(id, () => GlobalKey());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focus.addListener(() {
      // Opening the keyboard: keep the last message visible, like Telegram.
      if (_focus.hasFocus) Future<void>.delayed(const Duration(milliseconds: 80), () => _keepBottom());
      // C2 (19-12): you took the box → the assistant's «بفرستم؟» card folds into a small pill
      if (_focus.hasFocus) Companion.I.composerFocused(widget.conversationId);
      // C27 (19-12): you started typing in a customer's chat → you answer it, the smart seller
      // steps out of THIS chat (until you hand it back from the bar under the header)
      if (_focus.hasFocus && _storeRef.settings.salesAgent) {
        final c = _storeRef.conversation(widget.conversationId);
        if (c != null && SellerBar.applies(_storeRef, c) && c.aiOwner != 'me') _storeRef.setAiOwner(c, 'me');
      }
    });
    _storeRef = AppScope.read(context);
    // the customer's latest photos: one may be the receipt for their unpaid order
    final conv = _storeRef.conversation(widget.conversationId);
    if (conv != null) {
      for (final m in conv.messages.reversed.where((m) => m.kind == MsgKind.photo && m.sender == Sender.customer).take(3)) {
        ReceiptWatch.look(_storeRef, conv, m).then((_) {
          if (mounted && ReceiptWatch.hints.containsKey(m.id)) setState(() {});
        });
      }
    }
    // a reply the AI got ready from «answer them all» waits in the box (never sent by itself)
    final draft = widget.draft ?? _storeRef.aiDrafts.remove(widget.conversationId);
    if (draft != null && draft.isNotEmpty) {
      _input.text = draft;
      _input.selection = TextSelection.collapsed(offset: draft.length);
      _assisted = true;
    }
    final store = _storeRef;
    final convId = widget.conversationId;
    // voice typing: load the on-phone model now, so the first words come at once
    if (store.settings.voiceTyping) Dictation.I.warm(store.sttLang);
    // the chat whose music is playing (it may be another one than the chat open now)
    Conversation? musicConv() {
      final cur = VoiceEngine.I.currentId;
      if (cur != null && VoiceEngine.I.currentKind == 'audio') {
        for (final c in store.conversations) {
          if (c.messages.any((m) => m.id == cur)) return c;
        }
      }
      return store.conversation(convId);
    }

    List<Message> songs() {
      final conv = musicConv();
      if (conv == null) return const [];
      final l = conv.messages.where((m) => m.kind == MsgKind.audio).toList();
      // Telegram's default: the next song is the one above (newer → older)
      return VoiceEngine.I.upward ? l.reversed.toList() : l;
    }

    Future<void> playSong(Message next) async {
      final p = await resolveMediaWith(store, next);
      if (p != null) {
        VoiceEngine.I.play(next.id, p, title: next.title ?? next.fileName, artist: next.performer, cover: next.thumbPath, kind: 'audio');
      }
    }

    Future<void> step(int dir) async {
      final e = VoiceEngine.I;
      if (e.currentId == null) return;
      final l = songs();
      final i = l.indexWhere((m) => m.id == e.currentId);
      final j = i + dir;
      if (i < 0 || j < 0 || j >= l.length) return;
      await playSong(l[j]);
    }

    VoiceEngine.I.onPrev = () => step(-1);
    VoiceEngine.I.onNext = () => step(1);
    VoiceEngine.I.playlist = () => [
          for (final m in songs())
            QueueTrack(
              id: m.id,
              title: m.title ?? m.fileName ?? 'Audio',
              artist: m.performer,
              cover: m.thumbPath,
              seconds: m.duration,
            ),
        ];
    VoiceEngine.I.playTrack = (id) async {
      final l = songs();
      final i = l.indexWhere((m) => m.id == id);
      if (i >= 0) await playSong(l[i]);
    };
    // the next song is fetched ahead while one plays (and from the lock screen)
    VoiceEngine.I.fetch = (id) async {
      final conv = musicConv();
      final m = conv?.messages.where((x) => x.id == id).firstOrNull;
      return m == null ? null : resolveMediaWith(store, m);
    };
    VoiceEngine.I.onFinished = (id) async {
      if (id == null) return;
      Conversation? conv;
      for (final c in store.conversations) {
        if (c.messages.any((m) => m.id == id)) {
          conv = c;
          break;
        }
      }
      if (conv == null) return;
      final i = conv.messages.indexWhere((m) => m.id == id);
      if (i < 0) return;
      final kind = conv.messages[i].kind;
      if (kind == MsgKind.audio) {
        // music follows the list order (⇅ in the player), in the chat it came from
        final all = conv.messages.where((m) => m.kind == MsgKind.audio).toList();
        final l = VoiceEngine.I.upward ? all.reversed.toList() : all;
        final k = l.indexWhere((m) => m.id == id);
        if (k >= 0 && k + 1 < l.length) await playSong(l[k + 1]);
        return;
      }
      if (!mounted) return; // voices go on only while their chat is open
      for (final next in conv.messages.skip(i + 1)) {
        if (next.kind != kind) continue;
        final p = await resolveMedia(context, next);
        if (p == null || !mounted) return;
        VoiceEngine.I.play(next.id, p, title: VoiceEngine.I.currentTitle);
        return;
      }
    };
    _storeRef.openChatId = widget.conversationId;
    VoiceAssistant.chatId = widget.conversationId;
    Composers.register(widget.conversationId, _hook);
    // what the full-screen media viewer can do in this chat
    MediaActions.chatId = widget.conversationId;
    MediaActions.forward = (m) {
      final conv = _storeRef.conversation(widget.conversationId);
      if (conv != null && mounted) _forward(conv, m);
    };
    MediaActions.showInChat = (m) => _showInChat(m.id);
    MediaActions.sendPhoto = (path) {
      final conv = _storeRef.conversation(widget.conversationId);
      if (conv != null) _storeRef.sendPhoto(conv, path);
    };
    MediaActions.addToProducts = (m) => _addToProducts(m);
    final c = AppScope.read(context).conversation(widget.conversationId);
    // the on-phone model loads now, so holding the mic writes your words from the first second
    if (AppScope.read(context).sttLang == 'fa') {
      unawaited(ShenavaStt.I.check().then((_) {
        if (ShenavaStt.I.ready) return ShenavaStt.I.warm();
        return false;
      }).catchError((_) => false));
    }
    // opened by you (not the assistant) right after it opened another one: it learns from that
    if (Companion.openingByMe != widget.conversationId) {
      AsstMemory.I.openedByHand(widget.conversationId);
    }
    Companion.openingByMe = null;
    if (c != null) {
      _initialIds.addAll(c.messages.map((m) => m.id));
      // D7 (20-12): the «unread» line at the first unread message, and the chat opens there
      _unreadAtOpen = c.unread;
      _markFirstUnread(c);
      _lastLen = c.messages.length;
      _scrollDown(animate: false);
      if (_firstUnreadId != null) WidgetsBinding.instance.addPostFrameCallback((_) => _openAtUnread());
      // Real channels: pull the latest history from the platform.
      AppScope.read(context).hub.adapterFor(c.channel).loadHistory(c).then((_) {
        if (!mounted) return;
        final had = _firstUnreadId;
        _markFirstUnread(c);
        if (_firstUnreadId != null && (had == null || had != _firstUnreadId || !_openedAtUnread)) {
          setState(() {});
          WidgetsBinding.instance.addPostFrameCallback((_) => _openAtUnread());
        } else if (_firstUnreadId == null) {
          _scrollDown(animate: false);
        }
      });
      // a Telegram group with topics: its topic list (a strip above the messages)
      if (!c.isPrivate) AppScope.read(context).hub.adapterFor(c.channel).loadTopics(c);
    }
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      final far = _scroll.offset > 280;
      _nearBottom = _scroll.offset < 120;
      if (far != _showDown) {
        setState(() {
          _showDown = far;
          if (!far) _newWhileUp = 0;
        });
      }
    });
  }

  @override
  void dispose() {
    _noteInput.dispose();
    if (_dictOn) {
      _dictRec?.stop();
      unawaited(Dictation.I.cancel());
    }
    _dictWords.dispose();
    _dictLevel.dispose();
    WidgetsBinding.instance.removeObserver(this);
    if (VoiceAssistant.chatId == widget.conversationId) VoiceAssistant.chatId = null;
    Composers.unregister(widget.conversationId, _hook);
    // music from this chat keeps its list after the chat closes (next / previous from the
    // lock screen, headphones or the mini player); anything else lets go of it
    final music = VoiceEngine.I.currentKind == 'audio' && (_storeRef.conversation(widget.conversationId)?.messages.any((m) => m.id == VoiceEngine.I.currentId) ?? false);
    if (!music) {
      VoiceEngine.I.onFinished = null;
      VoiceEngine.I.playlist = null;
      VoiceEngine.I.playTrack = null;
      VoiceEngine.I.onPrev = null;
      VoiceEngine.I.onNext = null;
      VoiceEngine.I.fetch = null;
    }
    MediaActions.clear(widget.conversationId);
    if (_storeRef.openChatId == widget.conversationId) _storeRef.openChatId = null;
    _recTimer?.cancel();
    _recTick?.cancel();
    _recorder?.dispose();
    _scroll.dispose();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _scrollDown({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      const target = 0.0; // reversed list: 0 is the newest message
      if (animate) {
        _scroll.animateTo(target, duration: Duration(milliseconds: 420), curve: kEase);
      } else {
        _scroll.jumpTo(target);
      }
    });
  }

  // ───────────── sending ─────────────

  String _suggestion(Customer cust, Message last, bool fa) => FakeAI.suggest(
        customerText: fa ? last.text : (last.textEn ?? last.text),
        firstName: cust.first(fa),
        fa: fa,
        formal: _formal,
      );

  /// The customer's message there's a suggestion for right now. One at a time: none while
  /// a reply is already in the box, none for friends.
  Message? _sgFor(Conversation c) {
    // E12 (21-12, Pedram): no automatic reply suggestion in the box any more (felt childish);
    // the ✨ button still writes / improves a reply when you ask for it
    if (const bool.fromEnvironment('INZO_SUGGEST') == false) return null;
    final store = context.store;
    final last = c.lastFromCustomer;
    return (last != null && c.awaitingReply && last.kind == MsgKind.text && _handledFor != last.id && _editing == null && store.aiLeft > 0 &&
            _input.text.trim().isEmpty && !c.personal && !store.settings.personal && c.isPrivate && !_dictOn)
        ? last
        : null;
  }

  /// ⇥ on the faint suggestion: it goes into the box to check and send.
  void _takeGhost(Conversation c, Customer cust, Message last) {
    if (!context.store.spendAi(feature: 'seller')) {
      _noAi();
      return;
    }
    HapticFeedback.lightImpact();
    final t = _suggestion(cust, last, context.store.writeFaFor(c));
    _input.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
    setState(() => _assisted = true);
    _focus.requestFocus();
  }

  void _sendSuggestion(Conversation c, Customer cust, Message last) {
    if (_collapsing) return;
    if (!context.store.spendAi(feature: 'seller')) {
      _noAi();
      return;
    }
    HapticFeedback.lightImpact();
    setState(() => _collapsing = true);
    Future<void>.delayed(Duration(milliseconds: 230), () {
      if (!mounted) return;
      context.store.send(c, _suggestion(cust, last, true), textEn: _suggestion(cust, last, false), replyToId: _replyTo?.id);
      setState(() {
        _collapsing = false;
        _suggestExpanded = false;
        _handledFor = last.id;
        _replyTo = null;
      });
    });
  }

  void _noAi() {
    toast(context, context.tr('سهمیه‌ی هوش مصنوعی تموم شده', 'AI quota used up'));
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => SubscriptionScreen()));
  }

  late final AppState _storeRef;
  String? _firstUnreadId;
  int _unreadAtOpen = 0;
  Color get _wallTop => ChatWall.of(context.store.settings.chatWall).colors.first;
  bool _openedAtUnread = false;

  /// D7: the first unread message from what's loaded (incoming only, counted from the end).
  void _markFirstUnread(Conversation c) {
    final n = _unreadAtOpen;
    if (n <= 0) return;
    var left = n;
    for (var i = c.messages.length - 1; i >= 0; i--) {
      final m = c.messages[i];
      if (m.mine || m.service) continue;
      left--;
      if (left == 0) {
        _firstUnreadId = m.id;
        return;
      }
    }
    // more unread than loaded: the line goes on the oldest incoming one we have
    final firstIn = c.messages.where((m) => !m.mine && !m.service).firstOrNull;
    _firstUnreadId = firstIn?.id;
  }

  /// D7: open with the unread line near the top (Telegram) — only when there's more unread
  /// than fits on the screen; a few unread stay at the bottom as before.
  Future<void> _openAtUnread() async {
    final id = _firstUnreadId;
    if (id == null || _openedAtUnread || !mounted || _unreadAtOpen < 4) return;
    for (var i = 0; i < 30 && mounted; i++) {
      if (_keys[id]?.currentContext != null) break;
      if (!_scroll.hasClients || _scroll.offset >= _scroll.position.maxScrollExtent) break;
      _scroll.jumpTo((_scroll.offset + 700).clamp(0.0, _scroll.position.maxScrollExtent));
      await WidgetsBinding.instance.endOfFrame;
    }
    final ctx = _keys[id]?.currentContext;
    if (ctx == null || !mounted) return;
    _openedAtUnread = true;
    // reversed list: alignment counts from the bottom, so 0.86 = near the top
    await Scrollable.ensureVisible(ctx, duration: Duration.zero, alignment: 0.86);
  }
  final _openedAt = DateTime.now().subtract(const Duration(seconds: 2));
  // NX6: the messages that flew out of the box (they keep that widget, so nothing replays)
  final _flown = <String>{};
  Key _flyKey(String id) {
    _flown.add(id);
    return ValueKey(id);
  }

  final _openTime = DateTime.now(); // E8: the cascade on opening
  Offset? _tapAt; // E8: where a double tap landed (the reaction burst)
  bool _nearBottom = true;

  /// The keyboard (or anything else) changed the screen size: stay glued to the
  /// newest message while it animates, the way messaging apps do.
  @override
  void didChangeMetrics() {
    if (!_nearBottom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _keepBottom());
  }

  void _keepBottom() {
    if (!mounted || !_scroll.hasClients || !_nearBottom) return;
    _scroll.jumpTo(0);
  }
  // ───────────── voice recording ─────────────
  // hold   = finger on the mic (release sends, slide left cancels, slide up locks)
  // locked = recording hands-free (stop → preview, send, or bin)
  // preview = listen before sending (play / bin / send)

  // OggOpusRecorder (Telegram, Bale…) or AacVoiceRecorder (Instagram, WhatsApp: no OGG there)
  dynamic _recorder;
  /// Recording through the on-phone model: what you say is written live above the bar
  /// (like Telegram's «Listening…») and stays under the voice once it's sent.
  bool _recLive = false;
  final _recWords = ValueNotifier<String>('');
  final _recLevel = ValueNotifier<double>(0);
  String _recSaid = '';
  String? _recPath;
  _Rec _rec = _Rec.off;
  bool get _recording => _rec == _Rec.hold || _rec == _Rec.locked;
  bool get _recLocked => _rec == _Rec.locked;
  final _recWatch = Stopwatch();
  Timer? _recTick;
  Timer? _recTimer;
  double _recDrag = 0;
  double _recUp = 0;
  bool _cancelArmed = false;
  bool _lockArmed = false;
  bool _binAnim = false;
  int _recSecs = 0;

  // preview
  List<double> _pvBars = const [];
  String? _pvWave;
  int _pvSecs = 0;

  static const _cancelAt = 120.0;
  static const _lockAt = 80.0;

  /// Cached once so pressing the mic never waits on the file system.
  static String? _tmpDir;

  Future<void> _startRec() async {
    if (_rec != _Rec.off) return;
    _recPath = null;
    // 1) Feedback first: the recording UI appears the moment the finger lands
    //    (Telegram-like). The recorder warms up right behind it.
    HapticFeedback.mediumImpact();
    _recWatch
      ..reset()
      ..start();
    _recTick?.cancel();
    // the clock shows hundredths, like Telegram
    _recTick = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (mounted && _recording) setState(() {});
    });
    _recTimer?.cancel();
    _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _recSecs++);
    });
    setState(() {
      _rec = _Rec.hold;
      _recSecs = 0;
      _recDrag = 0;
      _recUp = 0;
      _cancelArmed = false;
      _lockArmed = false;
    });
    // 2) Then the slow part.
    try {
      _tmpDir ??= (await getTemporaryDirectory()).path;
      final ch = AppScope.read(context).conversation(widget.conversationId)?.channel;
      final aac = ch == Channel.ig || ch == Channel.wa;
      final path = '$_tmpDir/voice_${DateTime.now().millisecondsSinceEpoch}.${aac ? 'm4a' : 'ogg'}';
      if (!await micPermission()) throw StateError('mic');
      if (VoiceEngine.I.playing) await VoiceEngine.I.pause();
      await audioForRecording();
      // finger already lifted / cancelled while warming up
      if (!mounted || _rec == _Rec.off) return;
      _recWords.value = '';
      _recSaid = '';
      _recLive = false;
      // Persian + the on-phone model (or the server's live writing): one microphone gives
      // the voice AND its words. Otherwise the plain recorder.
      final store = AppScope.read(context);
      // only when the model is already loaded: a voice never waits for it
      // (W1, 17-12: Instagram / WhatsApp refuse OGG — their voice from this path is saved as WAV)
      if (store.sttLang == 'fa' && ShenavaStt.I.warmNow && !_videoMode) {
        final live = await Dictation.I.start(store.sttLang, onWords: (t) {
          if (mounted && _recLive) _recWords.value = t;
        }, onLevel: (l) {
          if (mounted) _recLevel.value = l;
        });
        if (live && Dictation.I.hasAudio) {
          if (!mounted || _rec == _Rec.off) {
            unawaited(Dictation.I.cancel());
            return;
          }
          _recLive = true;
          _recPath = '$_tmpDir/voice_${DateTime.now().millisecondsSinceEpoch}.${aac ? 'wav' : 'ogg'}';
          _recWatch
            ..reset()
            ..start();
          return;
        }
        if (live) await Dictation.I.cancel();
        if (!mounted || _rec == _Rec.off) return;
      }
      _recPath = path;
      // E7 (21-12): 48 kHz, no call-style processing (the old recorders were 16 kHz / 44 kHz 64 kbps)
      _recorder = HqVoiceRecorder(path);
      _recorder.start();
      // the audio started a little after the clock: line them up
      _recWatch
        ..reset()
        ..start();
    } catch (_) {
      _recTimer?.cancel();
      _recTick?.cancel();
      _recWatch.stop();
      if (mounted) {
        setState(() => _rec = _Rec.off);
        toast(context, context.tr('میکروفون در دسترس نیست', 'Microphone not available'));
      }
    }
  }

  /// Finger moved while holding the mic.
  void _recMove(Conversation c, Offset d) {
    if (_rec != _Rec.hold) return;
    final dx = d.dx.clamp(-_cancelAt - 30, 0.0);
    final dy = d.dy.clamp(-_lockAt - 20, 0.0);
    // one direction at a time feels steadier (like Telegram)
    final horizontal = -dx > -dy;
    setState(() {
      _recDrag = horizontal ? dx : 0.0;
      _recUp = horizontal ? 0.0 : dy;
    });
    final armed = -_recDrag > _cancelAt * 0.6;
    if (armed != _cancelArmed) {
      HapticFeedback.selectionClick();
      _cancelArmed = armed;
    }
    final lockArmed = -_recUp > _lockAt * 0.55;
    if (lockArmed != _lockArmed) {
      HapticFeedback.selectionClick();
      _lockArmed = lockArmed;
    }
    if (-_recDrag >= _cancelAt) {
      _cancelRec();
    } else if (-_recUp >= _lockAt) {
      HapticFeedback.heavyImpact();
      setState(() {
        _rec = _Rec.locked;
        _recDrag = 0;
        _recUp = 0;
      });
    }
  }

  void _recRelease(Conversation c) {
    if (_rec == _Rec.hold) _finishRec(c, send: true);
    if (mounted) {
      setState(() {
        _recDrag = 0;
        _recUp = 0;
      });
    }
  }

  /// Stops the recorder; returns (seconds, waveform for the bubble).
  Future<(int, String?)> _stopRecorder() async {
    _recTimer?.cancel();
    _recTick?.cancel();
    _recWatch.stop();
    if (_recLive) {
      _recLive = false;
      _recSaid = _recWords.value;
      try {
        final (secs, wave) = _recPath!.endsWith('.wav') ? await Dictation.I.saveVoiceWav(_recPath!) : await Dictation.I.saveVoice(_recPath!);
        await audioForPlayback();
        return (secs, wave);
      } catch (_) {
        await audioForPlayback();
        return (0, null);
      }
    }
    final r = _recorder;
    _recorder = null;
    if (r == null) return (0, null);
    await r.stop();
    String? wave;
    try {
      wave = waveformFromRecorder(await r.getWaveformData());
    } catch (_) {}
    r.dispose();
    await audioForPlayback(); // back to the bottom speaker
    final secs = (_recWatch.elapsedMilliseconds / 1000).round();
    return (secs, wave);
  }

  Future<void> _finishRec(Conversation c, {required bool send}) async {
    if (_rec == _Rec.off) return;
    final wasPreview = _rec == _Rec.preview;
    setState(() => _rec = _Rec.off);
    var secs = _pvSecs;
    var wave = _pvWave;
    if (!wasPreview) {
      (secs, wave) = await _stopRecorder();
    } else if (VoiceEngine.I.isCurrent('rec-preview')) {
      await VoiceEngine.I.stop();
    }
    if (!mounted) return;
    if (!send || _recPath == null) return;
    if (secs < 1) {
      toast(context, context.tr('برای ضبط، دکمه رو نگه دار', 'Hold to record'));
      return;
    }
    HapticFeedback.lightImpact();
    final path = _recPath!;
    context.store.sendMedia(c, MsgKind.voice, path, duration: secs, replyToId: _replyTo?.id, waveform: wave);
    // what you said, under the voice (no second trip to the server)
    final sent = c.messages.lastWhere((m) => m.localPath == path, orElse: () => c.messages.last);
    if (_recSaid.trim().isNotEmpty) {
      Tools.keepTranscript(sent.id, _recSaid, show: false);
    } else if (context.store.sttLang == 'fa' && ShenavaStt.I.ready && path.endsWith('.ogg')) {
      // recorded before the model was ready: its words, right after it's sent (on the phone)
      unawaited(Tools.transcribe(sent.id, path, language: 'fa', show: false).then((_) {}, onError: (_) {}));
    }
    _recSaid = '';
    setState(() => _replyTo = null);
  }

  /// One mic (13-12): while recording, tap the live words — they go into the box as
  /// text and no voice is sent (voice typing without a second button).
  Future<void> _recToBox() async {
    if (_rec == _Rec.off || !_recLive) return;
    final said = _recWords.value.trim();
    if (said.isEmpty) {
      toast(context, context.tr('هنوز چیزی نشنیدم', "I haven't heard anything yet"));
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _rec = _Rec.off;
      _recDrag = 0;
      _recUp = 0;
    });
    _recLive = false;
    _recTimer?.cancel();
    _recTick?.cancel();
    _recWatch.stop();
    await Dictation.I.cancel();
    await audioForPlayback();
    final path = _recPath;
    if (path != null) {
      try {
        File(path).deleteSync();
      } catch (_) {}
    }
    _recSaid = '';
    _recWords.value = '';
    if (!mounted) return;
    final now = _input.text.trimRight();
    final text = now.isEmpty ? said : '$now $said';
    setState(() {
      _input.text = text;
      _input.selection = TextSelection.collapsed(offset: text.length);
      _dictated = true;
    });
  }

  /// Slide-to-cancel or the bin button: the recording drops into the bin.
  Future<void> _cancelRec() async {
    if (_rec == _Rec.off) return;
    final wasPreview = _rec == _Rec.preview;
    HapticFeedback.heavyImpact();
    setState(() {
      _rec = _Rec.off;
      _recDrag = 0;
      _recUp = 0;
      _binAnim = true;
    });
    if (!wasPreview) {
      if (_recLive) {
        // cancelled: nothing kept
        _recLive = false;
        _recTimer?.cancel();
        _recTick?.cancel();
        _recWatch.stop();
        await Dictation.I.cancel();
        await audioForPlayback();
      } else {
        await _stopRecorder();
      }
    } else if (VoiceEngine.I.isCurrent('rec-preview')) {
      await VoiceEngine.I.stop();
    }
    _recSaid = '';
    _recWords.value = '';
    final path = _recPath;
    if (path != null) {
      try {
        File(path).deleteSync();
      } catch (_) {}
    }
    Future<void>.delayed(const Duration(milliseconds: 1150), () {
      if (mounted) setState(() => _binAnim = false);
    });
  }

  // ───────────── voice typing ─────────────
  // hold the mic: the words are written as you speak (the glass over the chat);
  // slide up = hands-free, slide left = drop it. Let go: the words wait on the glass —
  // drag down (or wait a moment) and they're in the box, or send what you said as a voice.

  bool _dictOn = false;
  bool _dictLocked = false;
  DictPhase _dictPhase = DictPhase.listening;
  /// The box holds what was just said: «مرتبش کن» shows.
  bool _dictated = false;
  /// What's heard so far and the voice level: only the glass and the mic follow these
  /// (the chat isn't rebuilt for every bit of sound — that heated the phone).
  final _dictWords = ValueNotifier<(String, int)>(('', 0));
  final _dictLevel = ValueNotifier<double>(0);
  String get _dictText => _dictWords.value.$1;
  double _dictUp = 0;
  double _dictLeft = 0;
  /// Nothing here writes live: we record, and the server writes it when you let go.
  OggOpusRecorder? _dictRec;
  String? _dictPath;
  bool _dictBusy = false;

  bool get _voiceTyping => context.store.settings.voiceTyping && !_videoMode;

  Future<void> _startDictation() async {
    if (_dictOn || _rec != _Rec.off) return;
    HapticFeedback.mediumImpact();
    final lang = context.store.sttLang;
    Ops.event('use', k: 'voice_typing');
    setState(() {
      _dictOn = true;
      _dictLocked = false;
      _dictPhase = DictPhase.listening;
      _dictated = false;
      _dictUp = 0;
      _dictLeft = 0;
    });
    _dictWords.value = ('', 0);
    _dictLevel.value = 0;
    if (!await micPermission()) {
      if (mounted) {
        setState(() => _dictOn = false);
        toast(context, context.tr('میکروفون در دسترس نیست', 'Microphone not available'));
      }
      return;
    }
    if (VoiceEngine.I.playing) await VoiceEngine.I.pause();
    await audioForRecording();
    final auto = _autoVoice;
    final live = await Dictation.I.start(
      lang,
      onWords: (t) {
        if (mounted && _dictOn) _dictWords.value = (t, Dictation.I.stable);
      },
      onLevel: (l) {
        if (mounted && _dictOn) _dictLevel.value = l;
      },
      // from the assistant: 2 s of quiet after you spoke = the voice goes
      onDone: auto
          ? () {
              final cv = context.store.conversation(widget.conversationId);
              if (mounted && _dictOn && _autoVoice && cv != null) _dictToVoice(cv);
            }
          : null,
      pause: auto ? const Duration(seconds: 2) : const Duration(seconds: 6),
    );
    if (!mounted || !_dictOn) {
      if (live) unawaited(Dictation.I.cancel());
      return;
    }
    setState(() {}); // the engine badge
    if (!live) {
      try {
        _tmpDir ??= (await getTemporaryDirectory()).path;
        _dictPath = '$_tmpDir/dict_${DateTime.now().millisecondsSinceEpoch}.ogg';
        if (!mounted || !_dictOn) return;
        _dictRec = OggOpusRecorder(_dictPath!)..start();
      } catch (_) {
        await _cancelDictation();
        if (mounted) toast(context, context.tr('میکروفون در دسترس نیست', 'Microphone not available'));
      }
    }
  }

  /// Finger moving on the mic: up = hands-free, left = drop it.
  void _dictMove(Offset d) {
    if (!_dictOn || _dictLocked || _dictPhase != DictPhase.listening) return;
    final dx = d.dx.clamp(-_cancelAt - 30, 0.0);
    final dy = d.dy.clamp(-_lockAt - 20, 0.0);
    final horizontal = -dx > -dy;
    setState(() {
      _dictLeft = horizontal ? dx : 0.0;
      _dictUp = horizontal ? 0.0 : dy;
    });
    if (-_dictLeft >= _cancelAt) {
      HapticFeedback.heavyImpact();
      _cancelDictation();
    } else if (-_dictUp >= _lockAt) {
      HapticFeedback.heavyImpact();
      setState(() {
        _dictLocked = true;
        _dictUp = 0;
      });
    }
  }

  Future<String> _stopDictRecorder() async {
    final r = _dictRec, path = _dictPath;
    _dictRec = null;
    if (r == null || path == null) return '';
    try {
      await r.stop();
      r.dispose();
    } catch (_) {}
    await audioForPlayback();
    try {
      if (!mounted) return '';
      return (await Tools.transcribe('dict', path, language: context.store.sttLang, keep: false)).trim();
    } catch (_) {
      return '';
    }
  }

  /// Let go (or stop when hands-free): the last words are written and wait on the glass.
  Future<void> _endDictation() async {
    if (!_dictOn || _dictPhase != DictPhase.listening) return;
    HapticFeedback.lightImpact();
    setState(() {
      _dictPhase = DictPhase.writing;
      _dictUp = 0;
      _dictLeft = 0;
    });
    _dictLevel.value = 0;
    final text = _dictRec != null ? await _stopDictRecorder() : await Dictation.I.stop();
    await audioForPlayback();
    if (!mounted || !_dictOn) return;
    if (text.isEmpty) {
      // panel › صدا: how often a go comes back empty, with which engine and how long
      Ops.event('stt_empty', k: Dictation.I.engine.name, num: (Dictation.I.seconds * 1000).round());
      await _cancelDictation();
      if (mounted) toast(context, context.tr('چیزی نشنیدم؛ دوباره بگو', 'Didn’t catch that — try again'));
      return;
    }
    _dictWords.value = (text, 1 << 20);
    setState(() => _dictPhase = DictPhase.ready);
  }

  /// The words go into the message box.
  void _dropDictation() {
    if (!_dictOn) return;
    if (_dictPhase == DictPhase.listening) {
      _endDictation().then((_) => _dropDictation());
      return;
    }
    if (_dictPhase != DictPhase.ready) return;
    final text = _dictText.trim();
    final keep = _input.text.trim();
    final t = keep.isEmpty ? text : '$keep $text';
    _input.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
    HapticFeedback.lightImpact();
    _closeDictation();
    setState(() {
      _dictated = true;
      _assisted = false;
    });
  }

  // the assistant's «ویس بگیر»: records here, sends itself after 2 s of quiet
  Completer<bool>? _voiceDone;
  bool _autoVoice = false;
  /// Voice typing started from its own button (not the assistant): the mic shows ✓ and writes.
  bool _dictTyping = false;
  bool _voiceSent = false;

  Future<bool> _assistantVoice() async {
    if (_dictOn || _rec != _Rec.off) return false;
    _voiceSent = false;
    _autoVoice = true;
    final done = _voiceDone = Completer<bool>();
    await _startDictation();
    if (!mounted || !_dictOn) {
      _autoVoice = false;
      _voiceDone = null;
      return false;
    }
    setState(() => _dictLocked = true);
    return done.future;
  }

  void _closeDictation() {
    final d = _voiceDone;
    _voiceDone = null;
    _autoVoice = false;
    _dictTyping = false;
    if (d != null && !d.isCompleted) d.complete(_voiceSent);
    _voiceSent = false;
    setState(() {
      _dictOn = false;
      _dictLocked = false;
      _dictUp = 0;
      _dictLeft = 0;
    });
    unawaited(Dictation.I.cancel());
    final p = _dictPath;
    _dictPath = null;
    if (p != null) {
      try {
        File(p).deleteSync();
      } catch (_) {}
    }
  }

  Future<void> _cancelDictation() async {
    if (!_dictOn) return;
    if (_dictRec != null) {
      final r = _dictRec;
      _dictRec = null;
      try {
        await r!.stop();
        r.dispose();
      } catch (_) {}
    }
    if (!mounted) return;
    _closeDictation();
    await audioForPlayback();
  }

  /// «ویس بفرست»: what you just said goes as a voice message (nothing is recorded again).
  Future<void> _dictToVoice(Conversation c) async {
    if (!_dictOn || _dictBusy) return;
    _dictBusy = true;
    _voiceSent = true;
    try {
      HapticFeedback.mediumImpact();
      // our own recording (no live writing here): it is the voice already
      if (_dictRec != null || (_dictPath != null && File(_dictPath!).existsSync())) {
        final r = _dictRec;
        _dictRec = null;
        try {
          await r?.stop();
          r?.dispose();
        } catch (_) {}
        final path = _dictPath!;
        _dictPath = null;
        await audioForPlayback();
        final secs = await _oggSeconds(path);
        if (!mounted) return;
        _closeDictation();
        if (secs >= 1) context.store.sendMedia(c, MsgKind.voice, path, duration: secs, replyToId: _replyTo?.id);
        setState(() => _replyTo = null);
        return;
      }
      if (Dictation.I.hasAudio && Dictation.I.seconds >= 0.8) {
        _tmpDir ??= (await getTemporaryDirectory()).path;
        final wav = c.channel == Channel.ig || c.channel == Channel.wa;
        final path = '$_tmpDir/vt_${DateTime.now().millisecondsSinceEpoch}.${wav ? 'wav' : 'ogg'}';
        if (_dictPhase == DictPhase.listening) await Dictation.I.pauseForVoice();
        final (secs, wave) = wav ? await Dictation.I.saveVoiceWav(path) : await Dictation.I.saveVoice(path);
        await audioForPlayback();
        if (!mounted) return;
        _closeDictation();
        context.store.sendMedia(c, MsgKind.voice, path, duration: secs < 1 ? 1 : secs, replyToId: _replyTo?.id, waveform: wave);
        setState(() => _replyTo = null);
        return;
      }
      // the phone's own recogniser kept nothing: record the voice now, hands-free
      await _cancelDictation();
      if (!mounted) return;
      await _startRec();
      if (mounted && _rec == _Rec.hold) setState(() => _rec = _Rec.locked);
    } finally {
      _dictBusy = false;
    }
  }

  Future<int> _oggSeconds(String path) async {
    try {
      final b = await File(path).readAsBytes();
      // the last page's granule position, in 48 kHz units
      for (var i = b.length - 27; i >= 0; i--) {
        if (b[i] == 0x4F && b[i + 1] == 0x67 && b[i + 2] == 0x67 && b[i + 3] == 0x53) {
          var g = 0;
          for (var k = 7; k >= 0; k--) {
            g = (g << 8) | b[i + 6 + k];
          }
          return (g / 48000).round();
        }
      }
    } catch (_) {}
    return 1;
  }

  // ───────────── «بهترش کن» ─────────────
  bool _enhBusy = false;
  /// What you wrote before the last «بهترش کن» (↶ brings it back).
  String? _enhUndo;

  Future<void> _enhance(Conversation c, EnhanceStyle style) async {
    final draft = _input.text.trim();
    if (draft.isEmpty || _enhBusy) return;
    if (!ChatAi.available) {
      toast(context, context.tr('هوش مصنوعی فعلاً روشن نیست', 'AI isn’t on right now'));
      return;
    }
    final store = context.store;
    HapticFeedback.lightImpact();
    // C39: the AI question first — «دارم می‌نویسم…» only once something is really being written
    if (!await AiPrivacy.ensure(fa: store.isFa) || !mounted) return;
    setState(() => _enhBusy = true);
    try {
      final out = await ChatAi.run(store, c, style.ask(context), fa: store.writeFaFor(c), draft: draft, feature: 'enhance');
      Ops.event('use', k: 'enhance', v: style.name);
      if (!mounted) return;
      final t = out.trim().replaceAll(RegExp(r'^["«“]+|["»”]+$'), '').trim();
      if (t.isEmpty) return;
      // the new text is typed out fast, letter by letter, with small taps you feel (13-12)
      setState(() => _enhBusy = false);
      await _typeOut(t);
      if (!mounted) return;
      setState(() {
        _enhUndo = draft;
        _assisted = true;
        _aiWrote = true;
        _dictated = false;
      });
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, context.tr('نشد؛ دوباره امتحان کن', 'That didn’t work — try again'));
    } finally {
      if (mounted) setState(() => _enhBusy = false);
    }
  }

  /// Writes [t] into the box quickly, a few letters at a time, with a light tap every few.
  Future<void> _typeOut(String t) async {
    final chars = t.characters.toList();
    if (chars.isEmpty) return;
    // about a second for a short text, never more than ~1.6 s
    final total = (chars.length * 22).clamp(350, 1600);
    final step = (chars.length / (total / 16)).ceil().clamp(1, 8);
    _input.value = const TextEditingValue(text: '');
    for (var i = step; ; i += step) {
      if (!mounted) return;
      final n = i.clamp(0, chars.length);
      final part = chars.take(n).join();
      _input.value = TextEditingValue(text: part, selection: TextSelection.collapsed(offset: part.length));
      if ((n ~/ step) % 3 == 0) HapticFeedback.selectionClick();
      if (n >= chars.length) break;
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    HapticFeedback.lightImpact();
  }

  void _enhanceUndo() {
    final u = _enhUndo;
    if (u == null) return;
    _input.value = TextEditingValue(text: u, selection: TextSelection.collapsed(offset: u.length));
    setState(() {
      _enhUndo = null;
      _assisted = false;
    });
  }

  /// Locked → stop and listen before sending.
  Future<void> _toPreview() async {
    if (_rec != _Rec.locked) return;
    HapticFeedback.selectionClick();
    final (secs, wave) = await _stopRecorder();
    if (!mounted) return;
    setState(() {
      _rec = _Rec.preview;
      _pvSecs = secs;
      _pvWave = wave;
      _pvBars = decodeWaveform(wave, bars: 46);
    });
  }

  Future<void> _playPreview() async {
    final e = VoiceEngine.I;
    if (_recPath == null) return;
    HapticFeedback.selectionClick();
    if (e.isCurrent('rec-preview')) {
      e.playing ? await e.pause() : await e.play('rec-preview', _recPath!);
    } else {
      await e.play('rec-preview', _recPath!, title: context.tr('پیش‌نمایش', 'Preview'));
    }
  }

  String _recClock() {
    final ms = _recWatch.elapsedMilliseconds;
    final cs = (ms ~/ 10) % 100;
    final sec = (ms ~/ 1000) % 60;
    final min = ms ~/ 60000;
    return '$min:${sec.toString().padLeft(2, '0')},${cs.toString().padLeft(2, '0')}';
  }

  /// The bar that takes the place of the text field while recording / previewing.
  Widget _recRow(Conversation c) {
    final fa = context.isFa;
    Widget binButton() => Tap(
          onTap: _cancelRec,
          label: context.tr('حذف', 'Delete'),
          child: SizedBox(width: 40, height: 44, child: Icon(Icons.delete_outline_rounded, size: 24, color: C.red)),
        );
    if (_rec == _Rec.preview) {
      return SizedBox(
        height: 44,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Row(children: [
            binButton(),
            Expanded(
              child: AnimatedBuilder(
                animation: VoiceEngine.I,
                builder: (context, _) {
                  final e = VoiceEngine.I;
                  final cur = e.isCurrent('rec-preview');
                  final d = e.duration.inMilliseconds;
                  final prog = cur && d > 0 ? (e.position.inMilliseconds / d).clamp(0.0, 1.0) : 0.0;
                  final left = cur && e.playing ? e.position.inSeconds : _pvSecs;
                  return Container(
                    height: 34,
                    padding: const EdgeInsets.only(left: 4, right: 10),
                    decoration: squircle(color: C.accent, radius: 17),
                    child: Row(children: [
                      Tap(
                        onTap: _playPreview,
                        label: context.tr('پخش', 'Play'),
                        child: SizedBox(
                          width: 30,
                          height: 30,
                          child: AnimatedSwitcher(
                            duration: Motion.d(160),
                            transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w),
                            child: Icon(cur && e.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey(cur && e.playing), color: Colors.white, size: 24),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: SizedBox(height: 22, child: PreviewWave(bars: _pvBars, progress: prog, on: Colors.white, off: const Color(0x73FFFFFF))),
                      ),
                      const SizedBox(width: 8),
                      AutoText(fa ? faDigits(mmss(left)) : mmss(left),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white, fontFeatures: [FontFeature.tabularFigures()])),
                    ]),
                  );
                },
              ),
            ),
          ]),
        ),
      );
    }
    final pull = (-_recDrag / _cancelAt).clamp(0.0, 1.0);
    // 13-12: only ● the clock and «لغو» (locked) / «‹ برای لغو بکش» (held) — no bin, stop or wave
    return SizedBox(
      height: 44,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(children: [
          const SizedBox(width: 8),
          const RecDot(size: 10),
          const SizedBox(width: 6),
          SizedBox(
            width: 64,
            child: AutoText(_recClock(), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: C.ink, fontFeatures: const [FontFeature.tabularFigures()])),
          ),
          Expanded(
            child: _recLocked
                ? Center(
                    child: Tap(
                      onTap: _cancelRec,
                      label: context.tr('لغو', 'Cancel'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        child: AutoText(context.tr('لغو', 'Cancel'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.accent)),
                      ),
                    ),
                  )
                : Transform.translate(
                    offset: Offset(_recDrag * 0.55, 0),
                    child: Opacity(
                      opacity: 1 - pull * 0.7,
                      child: Center(child: SlideToCancel(text: context.tr('برای لغو بکش', 'Slide to cancel'), pull: pull)),
                    ),
                  ),
          ),
          const SizedBox(width: 30), // room for the big button
        ]),
      ),
    );
  }

  Future<void> _sendGallery(Conversation c) async {
    final r = await pickMedia(context);
    if (r == null || !mounted || r.$1.isEmpty) return;
    final store = context.store;
    if (r.$1.length == 1) {
      final (path, video) = r.$1.first;
      if (video) {
        store.sendMedia(c, MsgKind.video, path, replyToId: _replyTo?.id);
      } else {
        store.sendPhoto(c, path, replyToId: _replyTo?.id);
      }
      if (r.$2.isNotEmpty) store.send(c, r.$2);
    } else {
      store.sendAlbum(c, r.$1, r.$2);
    }
    setState(() => _replyTo = null);
  }

  /// Mic button mode: voice or round video (tap to switch, like Telegram).
  bool _videoMode = false;

  Future<void> _recordVideoNote(Conversation c) async {
    final r = await recordVideoNote(context);
    if (r == null || !mounted) return;
    context.store.sendMedia(c, MsgKind.videoNote, r.$1, duration: r.$2, replyToId: _replyTo?.id);
    setState(() => _replyTo = null);
  }

  Future<void> _sendVideo(Conversation c) async {
    final x = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (x == null || !mounted) return;
    context.store.sendMedia(c, MsgKind.video, x.path, replyToId: _replyTo?.id);
    setState(() => _replyTo = null);
  }

  Future<void> _sendFile(Conversation c) async {
    final files = pickedFiles(await FilePicker.platform.pickFiles());
    final f = files.isEmpty ? null : files.first;
    if (f?.path == null || !mounted) return;
    context.store.sendMedia(c, MsgKind.file, f!.path!, fileName: f.name, replyToId: _replyTo?.id);
    setState(() => _replyTo = null);
  }

  Future<void> _forward(Conversation from, Message m) async {
    final store = context.store;
    final fa = store.isFa;
    final to = await showModalBottomSheet<Conversation>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: AutoText(context.tr('فوروارد به…', 'Forward to…'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
            ),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final t in store.sortedConversations.where((x) => x.id != from.id))
                  Tap(
                    scale: 0.98,
                    onTap: () => Navigator.of(ctx).pop(t),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(children: [
                        Avatar(customer: store.customer(t.customerId), channel: t.channel, size: 40),
                        const SizedBox(width: 12),
                        Expanded(child: AutoText(store.customer(t.customerId).show(fa), style: TextStyle(fontSize: 16, color: C.ink))),
                      ]),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
    if (to == null || !mounted) return;
    store.forwardMessage(from, m, to);
    toast(context, context.tr('فوروارد شد', 'Forwarded'));
  }

  /// Long-press send → send later (Telegram keeps it and sends it on time).
  Future<void> _schedule(Conversation c) async {
    final store = context.store;
    final text = _input.text.trim();
    if (text.isEmpty) return;
    if (!c.id.startsWith('tg:')) {
      toast(context, context.tr('ارسال زمان‌بندی‌شده فعلاً برای تلگرام واقعیه', 'Scheduled sending works on real Telegram chats'));
      return;
    }
    final now = DateTime.now();
    final tonight = DateTime(now.year, now.month, now.day, 21);
    final morning = DateTime(now.year, now.month, now.day + 1, 9);
    final pick = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.all(16), child: AutoText(context.tr('ارسال در زمان دیگه', 'Send later'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink))),
          for (final o in [
            (context.tr('یک ساعت دیگه', 'In one hour'), now.add(const Duration(hours: 1))),
            if (now.isBefore(tonight)) (context.tr('امشب ساعت ۲۱', 'Tonight at 21:00'), tonight),
            (context.tr('فردا ساعت ۹ صبح', 'Tomorrow at 9:00'), morning),
          ])
            ListTile(title: AutoText(o.$1, style: TextStyle(color: C.ink)), leading: Icon(Icons.schedule_rounded, color: C.accent), onTap: () => Navigator.of(ctx).pop(o.$2)),
          ListTile(title: AutoText(context.tr('انتخاب تاریخ و ساعت', 'Pick date and time'), style: TextStyle(color: C.ink)), leading: Icon(Icons.event_rounded, color: C.accent), onTap: () => Navigator.of(ctx).pop('custom')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted || pick == null) return;
    DateTime? at = pick is DateTime ? pick : null;
    if (pick == 'custom') {
      final d = await showDatePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 365)), initialDate: now);
      if (d == null || !mounted) return;
      final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))));
      if (t == null || !mounted) return;
      at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    }
    if (at == null || at.isBefore(DateTime.now().add(const Duration(seconds: 30)))) return;
    final ok = await store.scheduleMessage(c, text, at);
    if (!mounted) return;
    if (ok) {
      _input.clear();
      setState(() {});
    } else {
      toast(context, context.tr('زمان‌بندی نشد؛ اتصال تلگرام رو چک کن', 'Could not schedule — check the Telegram connection'));
    }
  }

  // ───────────── search inside the chat ─────────────
  String? _search;

  Widget _searchBar() => Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(children: [
          Expanded(
            child: Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: squircle(color: C.field, radius: 12),
              child: Row(children: [
                Icon(Icons.search_rounded, size: 20, color: C.sub),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(textDirection: fieldDir(),
                    autofocus: true,
                    onChanged: (v) => setState(() => _search = v),
                    style: TextStyle(fontSize: 15, color: C.ink),
                    decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: context.tr('جستجو در این گفتگو', 'Search this chat'), hintStyle: TextStyle(color: C.sub)),
                  ),
                ),
              ]),
            ),
          ),
          Tap(
            onTap: () => setState(() => _search = null),
            child: Padding(padding: const EdgeInsets.all(8), child: AutoText(context.tr('بستن', 'Close'), style: TextStyle(color: C.accent, fontSize: 15))),
          ),
        ]),
      );

  Widget _searchResults(Conversation c, bool fa) {
    final q = (_search ?? '').trim();
    final hits = q.isEmpty ? <Message>[] : c.messages.where((m) => m.show(fa).contains(q)).toList().reversed.toList();
    if (q.isEmpty) return Center(child: AutoText(context.tr('چیزی بنویس…', 'Type to search…'), style: TextStyle(color: C.sub)));
    if (hits.isEmpty) return Center(child: AutoText(context.tr('چیزی پیدا نشد', 'No results'), style: TextStyle(color: C.sub)));
    return ListView.builder(
      itemCount: hits.length,
      itemBuilder: (_, i) {
        final m = hits[i];
        return Tap(
          scale: 0.99,
          onTap: () {
            setState(() => _search = null);
            WidgetsBinding.instance.addPostFrameCallback((_) => _jumpTo(m.id));
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              Expanded(child: AutoText(m.show(fa), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: C.ink))),
              const SizedBox(width: 10),
              AutoText(clock(m.at, fa), style: TextStyle(fontSize: 12, color: C.sub)),
            ]),
          ),
        );
      },
    );
  }

  /// Opened from a link and not part of the inbox yet: one tap keeps it (like Telegram's "Join").
  Widget _peekBar(Conversation c, bool fa) {
    return Tap(
      scale: 0.99,
      onTap: () {
        final a = context.store.hub.adapterFor(Channel.tg);
        if (a is TelegramAdapter) a.keepChat(c);
        HapticFeedback.mediumImpact();
        toast(context, context.tr('به گفتگوهای Inzo اضافه شد', 'Added to your Inzo chats'));
      },
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        decoration: BoxDecoration(color: C.accentSoft, border: Border(bottom: BorderSide(color: C.line))),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.add_circle_outline_rounded, size: 19, color: C.accent),
          SizedBox(width: 8),
          AutoText(context.tr('افزودن این گفتگو به Inzo', 'Add this chat to Inzo'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.accent)),
        ]),
      ),
    );
  }

  Widget _pinnedBar(Conversation c, bool fa, {bool inPanel = false}) {
    final m = c.byId(c.pinnedMsgId);
    if (m == null) return const SizedBox.shrink();
    return Tap(
      scale: 0.99,
      onTap: () => _jumpTo(m.id),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
        decoration: inPanel ? null : BoxDecoration(color: C.card, border: Border(bottom: BorderSide(color: C.line))),
        child: Row(children: [
          Container(width: 3, height: 32, decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(context.tr('پیام پین‌شده', 'Pinned message'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.accent)),
              AutoText(m.show(fa).replaceAll('\n', ' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: C.text2)),
            ]),
          ),
          Tap(
            onTap: () => context.store.pinMessage(c, m),
            child: Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.close_rounded, size: 18, color: C.sub)),
          ),
        ]),
      ),
    );
  }

  String? _presence(Conversation c, bool fa) {
    final a = context.store.hub.adapterFor(c.channel);
    return a is TelegramAdapter ? a.presence(c, fa) : null;
  }

  Future<void> _sendPhoto(Conversation c, {bool camera = false, String? path}) async {
    final p = path ?? await Media.pick(camera: camera);
    if (p == null || !mounted) return;
    HapticFeedback.lightImpact();
    context.store.sendPhoto(c, p, replyToId: _replyTo?.id);
    setState(() => _replyTo = null);
  }

  /// Telegram-style attach: the gallery opens right away, other actions are tabs at the bottom.
  Future<void> _attachSheet(Conversation c) async {
    FocusScope.of(context).unfocus();
    // invoices and payment requests are for customers (not Saved Messages, groups or channels)
    final selling = c.isPrivate && c.kind != 'saved' && context.store.customer(c.customerId).special == null && !context.store.settings.personal;
    final r = await showAttachSheet(context, [
      ('file', Icons.insert_drive_file_rounded, context.tr('فایل', 'File')),
      ('camera', Icons.photo_camera_rounded, context.tr('دوربین', 'Camera')),
      ('library', Icons.collections_bookmark_rounded, context.tr('کتابخانه', 'Library')),
      // sales tools one tap away (were behind ✦ › ابزارها)
      if (selling) ('order', Icons.add_shopping_cart_rounded, context.tr('سفارش', 'Order')),
      if (selling) ('invoice', Icons.request_quote_rounded, context.tr('فاکتور', 'Invoice')),
      if (selling) ('payment', Icons.credit_card_rounded, context.tr('پرداخت', 'Payment')),
      if (selling) ('address', Icons.home_rounded, context.tr('آدرس', 'Address')),
      // D10 (20-12): the team note lives here now (no chip row above the box)
      if (selling && context.store.hasTeam) ('note', Icons.sticky_note_2_rounded, context.tr('یادداشت تیم', 'Team note')),
    ]);
    if (!mounted || r == null) return;
    if (r is PickedMedia) {
      _sendPicked(c, r);
      return;
    }
    switch (r) {
      case 'file':
        _sendFile(c);
      case 'camera':
        _sendPhoto(c, camera: true);
      case 'library':
        _libraryPicker(c);
      case 'order':
        final o = await showCreateOrderSheet(context, c.customerId);
        if (o != null && mounted) {
          context.store.sendPaymentRequest(c, o.total, order: o);
          toast(context, context.tr('سفارش ثبت شد و فاکتورش رفت', 'Order saved and its invoice sent'));
        }
      case 'invoice':
        _sendInvoice(c);
      case 'payment':
        _sendPaymentRequest(c);
      case 'address':
        context.store.send(c, context.store.addressRequestText(c, true), textEn: context.store.addressRequestText(c, false));
      case 'note':
        setState(() => _noteMode = true);
    }
  }

  void _sendPicked(Conversation c, PickedMedia r) {
    if (r.$1.isEmpty) return;
    final store = context.store;
    if (r.$3) {
      // "HD": original quality, sent as files
      for (final it in r.$1) {
        store.sendMedia(c, MsgKind.file, it.$1, fileName: it.$1.split('/').last, replyToId: _replyTo?.id);
      }
      if (r.$2.isNotEmpty) store.send(c, r.$2);
      setState(() => _replyTo = null);
      return;
    }
    if (r.$1.length == 1) {
      final (path, video) = r.$1.first;
      if (video) {
        store.sendMedia(c, MsgKind.video, path, replyToId: _replyTo?.id);
      } else {
        store.sendPhoto(c, path, replyToId: _replyTo?.id);
      }
      if (r.$2.isNotEmpty) store.send(c, r.$2);
    } else {
      store.sendAlbum(c, r.$1, r.$2);
    }
    setState(() => _replyTo = null);
  }

  /// Library = every inventory product with a photo + the photos you saved. Always
  /// has «+» (add a photo) and «مدیریت» (the full page), even when it's empty.
  void _libraryPicker(Conversation c) {
    final store = context.store;
    final fa = store.isFa;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => ListenableBuilder(
        listenable: store,
        builder: (ctx, _) {
          final prods = [for (final p in store.products) if (p.active && p.images.any((i) => File(i).existsSync())) p];
          final photos = store.mediaLibrary;
          Widget head(String t) => Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                child: AutoText(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.sub)),
              );
          Widget tile(Widget child, VoidCallback onTap, {String? label}) => Tap(
                scale: 0.96,
                onTap: onTap,
                label: label,
                child: ClipRRect(borderRadius: BorderRadius.circular(12), child: child),
              );
          return SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.78),
              child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(12, 14, 12, 12), children: [
                Row(children: [
                  Expanded(child: AutoText(context.tr('کتابخانه', 'Library'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.ink))),
                  Tap(
                    onTap: () {
                      Navigator.of(ctx).pop();
                      pushPage(context, MediaLibraryPage());
                    },
                    child: Padding(padding: const EdgeInsets.all(8), child: AutoText(context.tr('مدیریت', 'Manage'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w700))),
                  ),
                ]),
                if (prods.isNotEmpty) ...[
                  head(context.tr('محصول‌های انبار (عکس + اسم و قیمت می‌ره)', 'Inventory products (photo + name and price)')),
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.74,
                    children: [
                      for (final p in prods)
                        tile(
                          Container(
                            color: C.field,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              Expanded(child: Image.file(File(p.images.firstWhere((i) => File(i).existsSync())), fit: BoxFit.cover, cacheWidth: 260)),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(6, 4, 6, 5),
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.ink)),
                                  Text(money(p.price, fa), maxLines: 1, style: TextStyle(fontSize: 11, color: C.sub)),
                                ]),
                              ),
                            ]),
                          ),
                          () {
                            Navigator.of(ctx).pop();
                            _sendProductCard(c, p);
                          },
                          label: p.name,
                        ),
                    ],
                  ),
                ],
                head(context.tr('عکس‌های ذخیره‌شده', 'Saved photos')),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  children: [
                    tile(
                      Container(
                        color: C.field,
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(Icons.add_photo_alternate_rounded, size: 30, color: C.accent),
                          const SizedBox(height: 4),
                          AutoText(context.tr('افزودن', 'Add'), style: TextStyle(fontSize: 13, color: C.accent, fontWeight: FontWeight.w700)),
                        ]),
                      ),
                      () async {
                        final p = await Media.pick();
                        if (p != null) store.addMedia(p);
                      },
                      label: context.tr('افزودن عکس', 'Add photo'),
                    ),
                    for (final p in photos)
                      tile(
                        Image.file(File(Media.resolve(p)), fit: BoxFit.cover, cacheWidth: 260, errorBuilder: (_, __, ___) => Container(color: C.field)),
                        () {
                          Navigator.of(ctx).pop();
                          _sendPhoto(c, path: p);
                        },
                      ),
                  ],
                ),
              ]),
            ),
          );
        },
      ),
    );
  }

  /// A product from the inventory: its photo, then name, price, colours, sizes.
  void _sendProductCard(Conversation c, SiteProduct p) {
    final store = context.store;
    final fa = store.isFa;
    final img = p.images.firstWhere((i) => File(i).existsSync(), orElse: () => '');
    if (img.isNotEmpty) store.sendPhoto(c, img, replyToId: _replyTo?.id);
    final lines = <String>[
      p.name,
      '${fa ? 'قیمت' : 'Price'}: ${money(p.price, fa)}',
      if (p.colors.isNotEmpty) '${fa ? 'رنگ' : 'Colours'}: ${p.colors.map((x) => x.name).join(fa ? '، ' : ', ')}',
      if (p.sizes.isNotEmpty) '${fa ? 'سایز' : 'Sizes'}: ${p.sizes.join(fa ? '، ' : ', ')}',
      if (!p.inStock) fa ? '(فعلاً موجود نیست)' : '(out of stock for now)',
      if (p.description.trim().isNotEmpty) p.description.trim(),
    ];
    store.send(c, lines.join('\n'));
    setState(() => _replyTo = null);
  }

  Future<void> _addWaitlist(Conversation c) async {
    final ctrl = TextEditingController();
    final item = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoText(context.tr('افزودن به لیست انتظار', 'Add to waitlist'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
          SizedBox(height: 4),
          AutoText(context.tr('وقتی موجود شد، از صفحه‌ی سفارش‌ها خبرش کن.', 'When it is back, notify them from the Orders tab.'), style: TextStyle(fontSize: 13, color: C.sub)),
          SizedBox(height: 14),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: squircle(color: C.field, radius: 14),
            child: TextField(textDirection: fieldDir(),
              controller: ctrl,
              autofocus: true,
              onSubmitted: (v) => Navigator.of(ctx).pop(v),
              decoration: InputDecoration(
                  isCollapsed: true, border: InputBorder.none, hintText: context.tr('نام کالا، مثلاً «کیف چرم مشکی»', 'Item, e.g. "Black leather bag"'), hintStyle: TextStyle(color: C.sub)),
            ),
          ),
          SizedBox(height: 12),
          PrimaryButton(label: context.tr('افزودن', 'Add'), onTap: () => Navigator.of(ctx).pop(ctrl.text)),
        ]),
      ),
    );
    if (item == null || item.trim().isEmpty || !mounted) return;
    context.store.addToWaitlist(c, item);
    toast(context, context.tr('به لیست انتظار اضافه شد', 'Added to the waitlist'));
  }

  void _sendTyped(Conversation c) {
    final t = _input.text.trim();
    if (t.isEmpty) return;
    if (_editing == null && !_aiMode) SendFly.from(AsstTarget.rectOf('chat:input', onScreen: false));
    _dictated = false;
    _enhUndo = null;
    if (_aiMode) {
      _runAi(c, t.replaceFirst(RegExp(r'^/ai\s*', caseSensitive: false), ''));
      return;
    }
    HapticFeedback.lightImpact();
    final store = context.store;
    if (_editing != null) {
      store.editMessage(c, _editing!, t);
    } else {
      store.send(c, t, replyToId: _replyTo?.id);
      // the first to answer a waiting chat takes it
      if (store.hasTeam && c.assignee == null) store.assign(c, store.myId);
    }
    _input.clear();
    setState(() {
      _assisted = false;
      _handledFor = c.lastFromCustomer?.id;
      _replyTo = null;
      _editing = null;
    });
  }

  /// Pick one of the customer's unpaid orders, or create a new one.
  Future<Order?> _pickOrder(Conversation c) async {
    final store = context.store;
    final pending = store.ordersOf(c.customerId).where((o) => o.status == OrderStatus.pending).toList();
    if (pending.isEmpty) return showCreateOrderSheet(context, c.customerId);
    final fa = store.isFa;
    final choice = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 18, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText(context.tr('کدوم سفارش؟', 'Which order?'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            SizedBox(height: 8),
            for (final o in pending)
              Tap(
                scale: 0.98,
                onTap: () => Navigator.of(ctx).pop(o),
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                  child: Row(children: [
                    AutoText('#${num2(o.number, fa)}', style: TextStyle(fontWeight: FontWeight.w700)),
                    SizedBox(width: 10),
                    Expanded(
                      child: AutoText(o.items.map((i) => i.show(fa)).join('، '),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: C.sub, fontSize: 13)),
                    ),
                    AutoText(money(o.total, fa), style: TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            Divider(height: 16),
            Tap(
              scale: 0.98,
              onTap: () => Navigator.of(ctx).pop('new'),
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                child: Row(children: [
                  Icon(Icons.add_rounded, color: C.accent),
                  SizedBox(width: 8),
                  AutoText(context.tr('سفارش جدید', 'New order'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
    if (!mounted) return null;
    if (choice is Order) return choice;
    if (choice == 'new') return showCreateOrderSheet(context, c.customerId);
    return null;
  }

  Future<void> _sendInvoice(Conversation c) async {
    final store = context.store;
    final o = await _pickOrder(c);
    if (o == null || !mounted) return;
    store.markRead(c);
    await sendInvoice(context, c, o);
  }

  Future<void> _sendPaymentRequest(Conversation c) async {
    final store = context.store;
    final o = await _pickOrder(c);
    if (o == null || !mounted) return;
    store.sendPaymentRequest(c, o.total, order: o);
  }

  /// A photo that reads like a receipt for this customer's unpaid order: one tap to register it.
  Widget _receiptBar(Conversation c, bool fa) {
    final store = context.store;
    if (!store.can(Perm.receipts)) return const SizedBox.shrink();
    Message? photo;
    for (final m in c.messages.reversed.take(30)) {
      final h = ReceiptWatch.hints[m.id];
      if (h != null && store.orders.any((o) => o.id == h.$2 && o.status == OrderStatus.pending)) {
        photo = m;
        break;
      }
    }
    if (photo == null) return const SizedBox.shrink();
    final info = ReceiptWatch.hints[photo.id]!.$1;
    final p = photo;
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 4, 10, 4),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: squircle(color: C.greenBg, radius: 14),
      child: Row(children: [
        Icon(Icons.receipt_long_rounded, size: 18, color: C.greenInk),
        const SizedBox(width: 8),
        Expanded(
          child: AutoText(
            info.amount == null
                ? context.tr('یه رسید پرداخت فرستاده', 'Sent a payment receipt')
                : context.tr('رسید ${faDigits(money(info.amount!, true))} فرستاده', 'Sent a receipt for ${money(info.amount!, false)}'),
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.greenInk),
          ),
        ),
        Tap(
          onTap: () => _registerReceipt(c, p),
          child: Padding(padding: const EdgeInsets.all(8), child: AutoText(context.tr('ثبت رسید', 'Register'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: C.greenInk))),
        ),
      ]),
    );
  }

  /// Long-press a customer photo → confirm it as a payment receipt.
  Future<void> _registerReceipt(Conversation c, Message photo) async {
    final store = context.store;
    if (!store.can(Perm.receipts)) {
      toast(context, context.tr('دسترسی تأیید رسید نداری؛ یه یادداشت تیم بذار', 'You can’t confirm receipts — leave a team note'));
      return;
    }
    final order = await _pickOrder(c);
    if (order == null || !mounted) return;
    final fa = store.isFa;
    final ctrl = TextEditingController(text: '${order.total}');
    // Read the amount and tracking number from the receipt photo (on the phone).
    ReceiptInfo read = const ReceiptInfo();
    final local = photo.localPath == null ? null : Media.resolve(photo.localPath!);
    if (InzoNative.canScanText && local != null && File(local).existsSync()) {
      final lines = await InzoNative.recognizeText(local);
      if (lines != null) read = parseReceipt(lines);
      if (read.amount != null) ctrl.text = '${read.amount}';
      if (!mounted) return;
    }
    final refCtrl = TextEditingController(text: read.tracking ?? order.payRef);
    final amount = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoText(context.tr('ثبت رسید پرداخت', 'Register payment receipt'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          SizedBox(height: 4),
          AutoText('${context.tr('سفارش', 'Order')} #${num2(order.number, fa)} · ${money(order.total, fa)}', style: TextStyle(fontSize: 13, color: C.sub)),
          SizedBox(height: 14),
          AutoText(context.tr('مبلغ واریزی (تومان)', 'Amount paid (Toman)'), style: TextStyle(fontSize: 13, color: C.sub2)),
          SizedBox(height: 6),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: squircle(color: C.field, radius: 14),
            child: TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              decoration: InputDecoration(isCollapsed: true, border: InputBorder.none),
            ),
          ),
          if (read.amount != null)
            Padding(
              padding: EdgeInsets.only(top: 6),
              child: Row(children: [
                Icon(Icons.document_scanner_rounded, size: 14, color: C.greenInk),
                SizedBox(width: 5),
                AutoText(context.tr('مبلغ از روی رسید خونده شد — چک کن', 'Read from the receipt — please check'), style: TextStyle(fontSize: 12, color: C.greenInk)),
              ]),
            ),
          SizedBox(height: 12),
          AutoText(context.tr('شماره پیگیری (اختیاری)', 'Tracking number (optional)'), style: TextStyle(fontSize: 13, color: C.sub2)),
          SizedBox(height: 6),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: squircle(color: C.field, radius: 14),
            child: TextField(
              controller: refCtrl,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              decoration: InputDecoration(isCollapsed: true, border: InputBorder.none),
            ),
          ),
          SizedBox(height: 14),
          PrimaryButton(
            label: context.tr('ثبت پرداخت', 'Confirm payment'),
            icon: Icons.check_rounded,
            onTap: () {
              final v = int.tryParse(ctrl.text);
              if (v == null || v <= 0) return;
              Navigator.of(ctx).pop(v);
            },
          ),
        ]),
      ),
    );
    if (amount == null || !mounted) return;
    // the same tracking number or the very same picture, already registered for another order
    final ref = latinDigits(refCtrl.text.trim());
    final fp = await receiptPrint(local);
    final prev = store.receiptSeenBefore(ref: ref, print: fp, orderId: order.id);
    if (prev != null) {
      if (!mounted) return;
      final sameRef = ref.isNotEmpty && prev.payRef.replaceAll(RegExp(r'\D'), '') == ref.replaceAll(RegExp(r'\D'), '');
      if (!await confirmDuplicateReceipt(context, store, prev, sameRef: sameRef) || !mounted) return;
    }
    HapticFeedback.mediumImpact();
    store.registerReceipt(c, photo, amount, order, ref: ref, print: fp);
    toast(context, context.tr('پرداخت ثبت شد و سفارش «پرداخت شده» شد', 'Payment recorded — order marked as paid'));
  }

  // ───────────── menus ─────────────

  /// The message's words in a sheet where any part can be selected and copied.
  void _selectText(String text) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: SelectableText(text, textDirection: dirOf(text), style: TextStyle(fontSize: 17, height: 1.6, color: C.ink)),
          ),
        ),
      ),
    );
  }

  Future<void> _messageMenu(Conversation c, Message m) async {
    FocusScope.of(context).unfocus();
    final a = context.store.hub.adapterFor(c.channel);
    if (a is TelegramAdapter) {
      await a.refreshPermissions(m);
      if (!mounted) return;
    }
    // Let the keyboard finish closing so the menu never hides behind it.
    if (MediaQuery.viewInsetsOf(context).bottom > 0) await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;
    final store = context.store;
    final origin = rectOf(_keyFor(m.id));
    if (origin == null) return;
    final live = c.id.startsWith('tg:');
    final canEdit = live ? (m.mine && m.canEdit && m.kind == MsgKind.text) : (c.channel.canEditOrDeleteMessages && m.mine && m.kind == MsgKind.text);
    // other channels: delete for me = gone from Inzo on every device (the channel keeps it)
    final delSelf = live ? m.canDeleteSelf : m.kind != MsgKind.handoff;
    final delAll = live ? m.canDeleteAll : canEdit;
    setState(() => _liftedId = m.id);
    final all = <MenuAction>[
        MenuAction(
          icon: c.pinnedMsgId == m.id ? Icons.push_pin_outlined : Icons.push_pin_rounded,
          label: c.pinnedMsgId == m.id ? context.tr('برداشتن پین', 'Unpin') : context.tr('پین کردن', 'Pin'),
          onTap: () => store.pinMessage(c, m),
        ),
        MenuAction(icon: Icons.shortcut_rounded, label: context.tr('فوروارد', 'Forward'), onTap: () => _forward(c, m)),
        MenuAction(
          icon: Icons.reply_rounded,
          label: context.tr('پاسخ', 'Reply'),
          onTap: () {
            setState(() {
              _replyTo = m;
              _editing = null;
            });
            _focus.requestFocus();
          },
        ),
        // any message with words (a caption, a bot's text) can be copied, whole or in part
        if (m.show(store.isFa).trim().isNotEmpty && m.kind != MsgKind.handoff) ...[
          MenuAction(
            icon: Icons.copy_rounded,
            label: context.tr('کپی', 'Copy'),
            onTap: () {
              Clipboard.setData(ClipboardData(text: m.show(store.isFa)));
              HapticFeedback.lightImpact();
              toast(context, context.tr('کپی شد', 'Copied'));
            },
          ),
          MenuAction(
            icon: Icons.text_fields_rounded,
            label: context.tr('انتخاب متن', 'Select text'),
            onTap: () => _selectText(m.show(store.isFa)),
          ),
        ],
        if (m.kind == MsgKind.text && Tools.translate && m.text.trim().isNotEmpty)
          MenuAction(
            icon: Icons.translate_rounded,
            label: Tools.translationOf(m.id) != null ? context.tr('برداشتن ترجمه', 'Hide translation') : context.tr('ترجمه', 'Translate'),
            onTap: () async {
              if (Tools.translationOf(m.id) != null) {
                Tools.hideTranslation(m.id);
                return;
              }
              final text = m.show(store.isFa);
              try {
                await Tools.translateText(m.id, text, Tools.targetFor(text));
              } on ApiError catch (e) {
                if (mounted) toast(context, e.message);
              }
            },
          ),
        if (m.kind != MsgKind.text && m.caption.isNotEmpty)
          MenuAction(
            icon: Icons.copy_rounded,
            label: context.tr('کپی متن', 'Copy text'),
            onTap: () {
              Clipboard.setData(ClipboardData(text: m.caption));
              toast(context, context.tr('کپی شد', 'Copied'));
            },
          ),
        if ((m.kind == MsgKind.photo || m.kind == MsgKind.video) && (m.localPath ?? '').isNotEmpty && File(m.localPath!).existsSync())
          MenuAction(
            icon: Icons.download_rounded,
            label: m.kind == MsgKind.photo ? context.tr('ذخیره در گالری', 'Save to Photos') : context.tr('ذخیره‌ی ویدیو در گالری', 'Save video to Photos'),
            onTap: () => _saveToGallery(m),
          ),
        if (firstLink(m) != null)
          MenuAction(
            icon: Icons.link_rounded,
            label: context.tr('کپی لینک', 'Copy link'),
            onTap: () {
              Clipboard.setData(ClipboardData(text: firstLink(m)!));
              toast(context, context.tr('لینک کپی شد', 'Link copied'));
            },
          ),
        if (m.kind == MsgKind.text && m.sender == Sender.customer)
          MenuAction(
            icon: Icons.home_rounded,
            label: context.tr('ذخیره به‌عنوان آدرس', 'Save as address'),
            onTap: () {
              store.saveAddressFrom(store.customer(c.customerId), m.show(true));
              toast(context, context.tr('آدرس تو پروفایل مشتری ذخیره شد', 'Address saved to the customer profile'));
            },
          ),
        if (m.kind == MsgKind.photo && (m.localPath ?? '').isNotEmpty && File(Media.resolve(m.localPath!)).existsSync())
          MenuAction(
            icon: Icons.add_business_outlined,
            label: context.tr('افزودن به محصولات', 'Add to products'),
            onTap: () => _addToProducts(m),
          ),
        if (m.kind == MsgKind.photo && (m.localPath ?? '').isNotEmpty && InzoNative.canScanText && File(Media.resolve(m.localPath!)).existsSync())
          MenuAction(
            icon: Icons.document_scanner_outlined,
            label: context.tr('کپی متن داخل عکس', 'Copy text from photo'),
            onTap: () => showTextScan(context, Media.resolve(m.localPath!)),
          ),
        if (m.kind == MsgKind.photo && m.sender == Sender.customer && !m.paid)
          MenuAction(
            icon: Icons.receipt_long_outlined,
            label: context.tr('ثبت رسید پرداخت', 'Register as receipt'),
            onTap: () => _registerReceipt(c, m),
          ),
        if (canEdit)
          MenuAction(
            icon: Icons.edit_outlined,
            label: context.tr('ویرایش', 'Edit'),
            onTap: () {
              _input.text = m.show(store.isFa);
              setState(() {
                _editing = m;
                _replyTo = null;
              });
              _focus.requestFocus();
            },
          ),
        if (m.kind != MsgKind.text && m.kind != MsgKind.handoff)
          MenuAction(icon: Icons.open_in_new_rounded, label: context.tr('باز کردن', 'Open'), onTap: () => openMedia(context, m)),
        if (delSelf)
          MenuAction(
            icon: Icons.delete_outline_rounded,
            label: context.tr('حذف برای من', 'Delete for me'),
            destructive: true,
            onTap: () {
              store.deleteMessage(c, m, forEveryone: false);
              if (c.channel == Channel.ig && m.mine) {
                toast(context, context.tr('فقط از اینزو پاک شد؛ اینستاگرام اجازه نمی‌ده پیام از سمت مشتری پاک بشه (از خود اپ اینستاگرام می‌شه «Unsend» کرد).',
                    'Removed from Inzo only — Instagram doesn’t let apps unsend; use Unsend in the Instagram app.'));
              }
            },
          ),
        if (delAll)
          MenuAction(
            icon: Icons.delete_forever_rounded,
            label: context.tr('حذف برای هر دو طرف', 'Delete for everyone'),
            destructive: true,
            onTap: () => store.deleteMessage(c, m),
          ),
      ];
    // D11 (20-12): ONE menu like Telegram — every action in it (no «More…» second sheet),
    // the usual ones first, the deleting ones last after a gap
    const order = [Icons.reply_rounded, Icons.copy_rounded, Icons.translate_rounded, Icons.edit_outlined, Icons.push_pin_rounded, Icons.push_pin_outlined, Icons.shortcut_rounded, Icons.download_rounded, Icons.text_fields_rounded];
    final normal = all.where((a) => !a.destructive).toList()
      ..sort((a, b) {
        final ia = order.indexOf(a.icon), ib = order.indexOf(b.icon);
        return (ia < 0 ? 50 : ia).compareTo(ib < 0 ? 50 : ib);
      });
    final menuActions = [...normal, ...all.where((a) => a.destructive)];
    showAnchoredMenu(
      context,
      origin: origin,
      alignRight: m.mine,
      child: MessageBubble(conv: c, message: m, preview: true),
      reactions: _reactions,
      currentReaction: m.reaction,
      onReact: (e) {
        HapticFeedback.lightImpact();
        store.react(c, m, e);
      },
      actions: menuActions,
    ).then((_) {
      // Let the lifted copy fly back before showing the original again.
      Future<void>.delayed(Duration(milliseconds: 360), () {
        if (mounted) setState(() => _liftedId = null);
      });
    });
  }

  /// Saves a downloaded photo / video to the phone's gallery.
  Future<void> _saveToGallery(Message m) async {
    final path = m.localPath;
    if (path == null) return;
    try {
      final perm = await pm.PhotoManager.requestPermissionExtend(
        requestOption: const pm.PermissionRequestOption(iosAccessLevel: pm.IosAccessLevel.addOnly),
      );
      if (!perm.hasAccess && perm != pm.PermissionState.limited) {
        if (mounted) toast(context, context.tr('اجازه‌ی دسترسی به گالری داده نشد', 'No permission for Photos'));
        return;
      }
      final name = path.split('/').last;
      if (m.kind == MsgKind.video) {
        await pm.PhotoManager.editor.saveVideo(File(path), title: name);
      } else {
        await pm.PhotoManager.editor.saveImageWithPath(path, title: name);
      }
      HapticFeedback.lightImpact();
      if (mounted) toast(context, context.tr('در گالری ذخیره شد', 'Saved to Photos'));
    } catch (_) {
      if (mounted) toast(context, context.tr('ذخیره نشد', 'Could not save'));
    }
  }

  /// Tap a quote → scroll to the original message and flash it.
  /// "Show in chat" from the media viewer: scrolls back until that message is on screen.
  Future<void> _showInChat(String id) async {
    for (var i = 0; i < 40 && mounted; i++) {
      if (_keys[id]?.currentContext != null) break;
      if (!_scroll.hasClients || _scroll.offset >= _scroll.position.maxScrollExtent) break;
      await _scroll.animateTo((_scroll.offset + 900).clamp(0.0, _scroll.position.maxScrollExtent), duration: const Duration(milliseconds: 90), curve: Curves.linear);
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    if (mounted) _jumpTo(id);
  }

  /// Long-press a photo → "Add to products": opens the product editor with this photo.
  Future<void> _addToProducts(Message m) async {
    final store = context.store;
    final path = m.localPath == null ? null : Media.resolve(m.localPath!);
    if (path == null || !File(path).existsSync()) {
      toast(context, context.tr('اول عکس دانلود بشه', 'Download the photo first'));
      return;
    }
    if (store.site == null) {
      toast(context, context.tr('اول فروشگاهت رو از استودیو بساز', 'Create your shop in Studio first'));
      return;
    }
    await Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => ProductEditor(product: null, initialImage: path, initialName: m.caption)));
  }

  void _jumpTo(String id) {
    final ctx = _keys[id]?.currentContext;
    if (ctx == null) return;
    HapticFeedback.selectionClick();
    Scrollable.ensureVisible(ctx, duration: Duration(milliseconds: 420), curve: kEase, alignment: 0.4);
    setState(() => _highlightId = id);
    Future<void>.delayed(Duration(milliseconds: 1500), () {
      if (mounted && _highlightId == id) setState(() => _highlightId = null);
    });
  }

  void _aiSheet(Conversation c, Customer cust) {
    final fa = context.isFa;
    final last = c.lastFromCustomer;
    final actions = <(IconData, String, Color, VoidCallback)>[
      (Icons.reply_rounded, context.tr('پیشنهاد پاسخ', 'Suggest reply'), Color(0xFF4F3BD8), () {
        if (last == null || last.kind != MsgKind.text) {
          toast(context, context.tr('پیام متنی برای پاسخ نیست', 'No text message to reply to'));
          return;
        }
        if (!context.store.spendAi(feature: 'seller')) return _noAi();
        _input.text = _suggestion(cust, last, fa);
        setState(() {});
        _focus.requestFocus();
      }),
      (Icons.hourglass_top_rounded, context.tr('لیست انتظار', 'Waitlist'), Color(0xFF0F7A5C), () => _addWaitlist(c)),
      (Icons.home_rounded, context.tr('درخواست آدرس', 'Ask for address'), Color(0xFFE5732E), () => context.store.send(c, context.store.addressRequestText(c, true), textEn: context.store.addressRequestText(c, false))),
      (Icons.short_text_rounded, context.tr('خلاصه', 'Summary'), C.tgBlue,
          () => _info(context.tr('خلاصه‌ی گفتگو', 'Conversation summary'), FakeAI.summarize(c, cust.show(fa), fa))),
      (Icons.request_quote_outlined, context.tr('فاکتور', 'Invoice'), Color(0xFF7A4800), () => _sendInvoice(c)),
      (Icons.credit_card_rounded, context.tr('درخواست پرداخت', 'Payment request'), Color(0xFF177A44), () => _sendPaymentRequest(c)),
      (Icons.event_repeat_rounded, context.tr('پیگیری', 'Follow-up'), Color(0xFFC1356B), () {
        final t = DateTime.now().add(Duration(days: 1));
        context.store.setFollowUp(c, DateTime(t.year, t.month, t.day, 10));
        toast(context, context.tr('یادآوری پیگیری برای فردا ساعت ۱۰ ثبت شد', 'Follow-up set for tomorrow at 10:00'));
      }),
      (Icons.person_outline_rounded, context.tr('پروفایل', 'Profile'), Color(0xFF4A2FB0),
          () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => CustomerDetailScreen(customerId: cust.id)))),
    ];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      barrierColor: C.scrim,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 10, 18, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3)))),
            SizedBox(height: 14),
            AutoText(context.tr('ابزارهای این گفتگو', 'Tools for this chat'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            SizedBox(height: 14),
            GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.8,
              children: [
                for (var i = 0; i < actions.length; i++)
                  Appear(
                    delay: Duration(milliseconds: 100 + i * 35),
                    offset: 12,
                    child: Tap(
                      onTap: () {
                        Navigator.of(ctx).pop();
                        actions[i].$4();
                      },
                      child: Container(
                        decoration: squircle(color: C.group, radius: 16),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.line2)),
                            child: Icon(actions[i].$1, size: 20, color: actions[i].$3),
                          ),
                          SizedBox(height: 6),
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: 2),
                            child: AutoText(actions[i].$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: C.text2)),
                          ),
                        ]),
                      ),
                    ),
                  ),
              ],
            ),
          ]),
        ),
      ),
    );
  }

  void _info(String title, String body) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.auto_awesome_rounded, size: 18, color: C.accent),
              SizedBox(width: 8),
              AutoText(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
            SizedBox(height: 12),
            AutoText(body, style: TextStyle(fontSize: 15, height: 1.7, color: C.text2)),
          ]),
        ),
      ),
    );
  }

  // ───────────── build ─────────────

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final c = store.conversation(widget.conversationId);
    if (c == null) return Scaffold(body: SizedBox());
    final cust = store.customer(c.customerId);

    if (c.messages.length != _lastLen || c.typing != _lastTyping) {
      final grew = c.messages.length > _lastLen || (c.typing && !_lastTyping);
      _lastLen = c.messages.length;
      _lastTyping = c.typing;
      if (grew) {
        if (_showDown) {
          _newWhileUp++;
        } else {
          _scrollDown();
        }
      }
      if (c.unread > 0) WidgetsBinding.instance.addPostFrameCallback((_) => store.markRead(c));
    }

    final sg = _sgFor(c);

    return Scaffold(
      backgroundColor: C.canvas,
      // E13 (21-12): the wallpaper runs behind the whole screen — status bar and home bar too
      body: Stack(children: [
        Positioned.fill(child: IgnorePointer(child: ChatWallpaper(wall: ChatWall.of(store.settings.chatWall)))),
        SafeArea(
        // the header floats too (liquid glass, 0.65): the messages run behind it
        child: Stack(children: [
        Positioned.fill(child: Column(children: [
          if (_search != null) ...[_searchBar(), Container(height: 1, color: C.line)],
          Expanded(
            child: Stack(children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                  child: _search == null ? _messages(c, fa) : _searchResults(c, fa),
                ),
              ),
              // voice typing: the glass over the chat
              if (_dictOn)
                Positioned(
                  left: 0,
                  right: 0,
                  top: _search == null ? _topH : 0,
                  // sits right above the input (which floats over the chat)
                  bottom: _dockH,
                  child: VoiceTypingOverlay(
                    words: _dictWords,
                    level: _dictLevel,
                    phase: _dictPhase,
                    locked: _dictLocked,
                    onCancel: _cancelDictation,
                    onDrop: _dropDictation,
                    onVoice: () => _dictToVoice(c),
                    // ready: only «بذار تو کادر» (tidying is the «بهترش کن» bar over the box)
                    engine: switch (Dictation.I.engine) {
                      DictEngine.shenava => true,
                      DictEngine.server => false,
                      _ => _dictRec != null ? false : null,
                    },
                  ),
                ),
              // everything under the chat floats over it: the messages run behind and
              // only the input row is frosted (see _composer)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _MeasureSize(
                  onChange: (h) {
                    if ((h - _dockH).abs() > 0.5) setState(() => _dockH = h);
                  },
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_input.text.startsWith('/') && !_aiMode) _quickReplies(),
                  AnimatedSize(
                    duration: Duration(milliseconds: 200),
                    curve: kEase,
                    alignment: Alignment.bottomCenter,
                    child: _aiPanel(c, cust),
                  ),
                  AnimatedSize(
                    duration: Duration(milliseconds: 320),
                    curve: kEase,
                    alignment: Alignment.bottomCenter,
                    // collapsed, the suggestion is the faint text in the message box (⇥ takes it);
                    // opened, the full card
                    child: sg != null && _suggestExpanded
                        ? Appear(
                            key: ValueKey('sg-${sg.id}'),
                            delay: Duration(milliseconds: 500),
                            offset: 16,
                            child: AnimatedOpacity(
                              opacity: _collapsing ? 0 : 1,
                              duration: Duration(milliseconds: 200),
                              child: AnimatedSlide(
                                offset: _collapsing ? Offset(0, 0.12) : Offset.zero,
                                duration: Duration(milliseconds: 200),
                                child: _suggestExpanded ? _suggestCard(c, cust, sg, fa) : _suggestChip(c, cust, sg, fa),
                              ),
                            ),
                          )
                        : SizedBox(width: double.infinity),
                  ),
                  AnimatedSize(
                    duration: Duration(milliseconds: 260),
                    curve: kEase,
                    child: (_replyTo != null || _editing != null) ? _contextBar(fa) : SizedBox(width: double.infinity),
                  ),
                  ..._socialGate(c, cust),
                  ]),
                ),
              ),
            ]),
          ),
        ])),
        if (_search == null)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: _MeasureSize(
              onChange: (h) {
                if ((h - _topH).abs() > 0.5) setState(() => _topH = h);
              },
              // a soft fade behind the floating capsules, so what scrolls under them doesn't
              // fight with them (13-12, Q3)
              child: DecoratedBox(
                decoration: BoxDecoration(
                  // E1 (21-12): the fade takes the wallpaper's own top colour (it was the app's
                  // plain white and cut the wallpaper with a hard band)
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [
                    _wallTop.withValues(alpha: 0.94),
                    _wallTop.withValues(alpha: 0.72),
                    _wallTop.withValues(alpha: 0),
                  ], stops: const [0, 0.6, 1]),
                ),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // E8: the header capsules drop in when the chat opens
                Appear(offset: -14, duration: const Duration(milliseconds: 420), curve: Curves.easeOutBack, child: _header(c, cust, fa)),
                const ChatNowPlayingBar(),
                AssignBar(conv: c),
                SellerBar(conv: c),
                _receiptBar(c, fa),
                if (c.followUp != null) _followUpBar(c, fa),
                if (store.peekIds.contains(c.id)) _peekBar(c, fa),
                // topics + the pinned message: one glass panel under the header, like Telegram
                if ((c.topics?.isNotEmpty ?? false) || c.byId(c.pinnedMsgId) != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                    child: GlassBox(
                      radius: 22,
                      bend: GlassBend.text,
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (c.topics?.isNotEmpty ?? false) _topicStrip(c),
                        if ((c.topics?.isNotEmpty ?? false) && c.byId(c.pinnedMsgId) != null) Divider(height: 1, thickness: 0.5, color: C.line),
                        if (c.byId(c.pinnedMsgId) != null) _pinnedBar(c, fa, inPanel: true),
                      ]),
                    ),
                  ),
              ]),
              ),
            ),
          ),
        ]),
      ),
      ]),
    );
  }

  /// Instagram / WhatsApp rules: after 24 h (Instagram: 7 days) the customer has to write first;
  /// WhatsApp also stops at the month's free replies.
  List<Widget> _socialGate(Conversation c, Customer cust) {
    final store = context.store;
    // the sample shop: look around, send nothing (0.50)
    if (store.isDemo) {
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Tap(
            onTap: () => store.exitDemo(),
            child: Container(
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(24)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.lock_outline_rounded, size: 17, color: C.sub),
                const SizedBox(width: 8),
                AutoText(context.tr('توی نمونه نمی‌شه پیام فرستاد — ', 'Nothing is sent in the preview — '), style: TextStyle(fontSize: 14, color: C.sub)),
                AutoText(context.tr('ورود', 'Sign in'), style: TextStyle(fontSize: 14, color: C.accent, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        ),
      ];
    }
    // a team: a note for the team, or (with permission) a message to the customer
    // only in a chat with a customer: groups, channels, Saved Messages and Inzo's own chats have no one to reply to
    final customerChat = c.isPrivate && c.kind != 'saved' && store.customer(c.customerId).special == null && !c.personal;
    if (store.hasTeam && customerChat) {
      final canReply = store.can(Perm.reply);
      final note = _noteMode || !canReply;
      return [
        // hidden while voice typing (the glass is there); back after
        AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          child: AnimatedOpacity(
            opacity: _dictOn ? 0 : 1,
            duration: const Duration(milliseconds: 200),
            // D10 (20-12): the chips row only while writing a note (to go back), or without the
            // right to reply; replying to the customer needs no row above the box
            child: _dictOn || (!note && canReply) ? const SizedBox(width: double.infinity) : Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: Row(children: [
            if (canReply) _modeChip(context.tr('جواب به مشتری', 'Reply to customer'), !note, () => setState(() => _noteMode = false)),
            if (canReply) const SizedBox(width: 6),
            _modeChip(context.tr('یادداشت تیم', 'Team note'), note, () => setState(() => _noteMode = true), amber: true),
            if (!canReply) ...[
              const SizedBox(width: 8),
              Expanded(child: AutoText(context.tr('دسترسی جواب دادن به مشتری نداری', 'You can’t reply to customers'), style: TextStyle(fontSize: 12, color: C.sub))),
            ],
          ]),
        ),
          ),
        ),
        if (note) _noteComposer(c) else ..._socialGateInner(c, cust),
      ];
    }
    return _socialGateInner(c, cust);
  }

  Widget _modeChip(String label, bool on, VoidCallback onTap, {bool amber = false}) => Tap(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: squircle(color: on ? (amber ? kNoteBg : C.accentSoft) : C.field, radius: 12),
          child: AutoText(label, style: TextStyle(fontSize: 13, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: on ? (amber ? kNoteAccent : C.accent) : C.sub)),
        ),
      );

  /// Typing a note only the team sees (nothing goes to the customer).
  Widget _noteComposer(Conversation c) {
    void send() {
      final t = _noteInput.text.trim();
      if (t.isEmpty) return;
      HapticFeedback.lightImpact();
      context.store.addTeamNote(c, t);
      _noteInput.clear();
      setState(() {});
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(22), border: Border.all(color: kNoteAccent, width: 1.5)),
            child: EnterToSend(
              onSend: send,
              child: TextField(textDirection: fieldDir(),
                controller: _noteInput,
                minLines: 1,
                maxLines: 5,
                onChanged: (_) => setState(() {}),
                style: TextStyle(fontSize: 16, color: C.ink, height: 1.4),
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  hintText: context.tr('یادداشت برای تیم… (مشتری نمی‌بینه)', 'Note for the team… (the customer won’t see it)'),
                  hintStyle: TextStyle(color: C.sub, fontSize: 15),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Tap(
          onTap: send,
          label: context.tr('ثبت یادداشت', 'Add note'),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: _noteInput.text.trim().isEmpty ? C.field : kNoteAccent, shape: BoxShape.circle),
            child: Icon(Icons.arrow_upward_rounded, color: _noteInput.text.trim().isEmpty ? C.sub : const Color(0xFF2A1F0C), size: 22),
          ),
        ),
      ]),
    );
  }

  List<Widget> _socialGateInner(Conversation c, Customer cust) {
    final store = context.store;
    if ((c.channel != Channel.ig && c.channel != Channel.wa) || store.socialFor(c.channel)?.isLive != true) return [_composer(c, cust)];
    final w = SocialAdapter.windowOf(c);
    final wa = c.channel == Channel.wa;
    Widget note(IconData icon, String text, {bool strong = false}) => strong
        ? Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(12, 2, 12, 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: squircle(color: C.field, radius: 20),
            child: Row(children: [
              Icon(icon, size: 19, color: C.sub),
              const SizedBox(width: 10),
              Expanded(child: AutoText(text, style: TextStyle(fontSize: 14, color: C.text2, height: 1.5))),
            ]),
          )
        // a quiet one-liner above the box, not a coloured banner
        : Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 2),
            child: Row(children: [
              Icon(icon, size: 14, color: C.sub),
              const SizedBox(width: 6),
              Expanded(child: AutoText(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: C.sub))),
            ]),
          );
    // the history couldn't be fetched: say so, with a way to try again
    final err = SocialAdapter.historyError[c.id];
    List<Widget> withErr(List<Widget> l) => err == null
        ? l
        : [
            Tap(
              scale: 0.98,
              onTap: () {
                SocialAdapter.historyError.remove(c.id);
                setState(() {});
                store.socialFor(c.channel)?.loadHistory(c);
              },
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(12, 2, 12, 4),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: squircle(color: C.field, radius: 14),
                child: Row(children: [
                  Icon(Icons.refresh_rounded, size: 17, color: C.accent),
                  const SizedBox(width: 8),
                  Expanded(child: AutoText(err, maxLines: 2, style: TextStyle(fontSize: 13, color: C.text2, height: 1.4))),
                  AutoText('دوباره', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.accent)),
                ]),
              ),
            ),
            ...l,
          ];
    if (wa && SocialAdapter.waCapped) {
      return withErr([note(Icons.lock_clock_rounded, 'سقف ${groupNum(SocialAdapter.waCap, true)} جواب رایگان واتس‌اپ این ماه پر شده؛ اول ماه بعد دوباره باز می‌شه.', strong: true)]);
    }
    if (w == ReplyWindow.closed) {
      return withErr([
        note(
          Icons.lock_clock_rounded,
          wa
              ? 'بیشتر از ۲۴ ساعت از آخرین پیام مشتری گذشته؛ تا خودش دوباره پیام نده، واتس‌اپ اجازه‌ی پیام نمی‌ده.'
              : 'بیشتر از ۷ روز از آخرین پیام مشتری گذشته؛ تا خودش دوباره پیام نده، اینستاگرام اجازه‌ی پیام نمی‌ده.',
          strong: true,
        ),
      ]);
    }
    return withErr([
      if (w == ReplyWindow.humanOnly) note(Icons.schedule_rounded, 'بعد از ۲۴ ساعت فقط خودت جواب می‌دی (نه دستیار)، تا ۷ روز'),
      if (wa && SocialAdapter.waCap > 0 && SocialAdapter.waUsed >= SocialAdapter.waCap * 0.8)
        note(Icons.data_usage_rounded, '${groupNum(SocialAdapter.waUsed, true)} از ${groupNum(SocialAdapter.waCap, true)} جواب رایگان این ماه'),
      _composer(c, cust),
    ]);
  }

  Widget _header(Conversation c, Customer cust, bool fa) {
    // the full profile straight away (13-12); search lives there now
    Widget page(BuildContext _) => CustomerDetailScreen(customerId: cust.id, conversationId: c.id, onSearch: () => setState(() => _search = ''));
    // NX8: from the photo, it grows into the customer's page
    void profile() {
      final r = AsstTarget.rectOf('hdr:photo', onScreen: false);
      Navigator.of(context).push(r == null || widget.embedded || Motion.reduced ? CupertinoPageRoute<void>(builder: page) : RevealRoute<void>(builder: page, from: r));
    }
    final sub = c.typing ? context.tr('در حال نوشتن…', 'typing…') : (c.kind == 'saved' ? '' : (_presence(c, fa) ?? _subtitle(c, cust, fa)));
    final unread = context.store.unreadTotal - c.unread;
    // separate glass capsules like Telegram: back (with what's unread elsewhere) · name · photo
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Row(children: [
        if (!widget.embedded) ...[
          Tap(
            onTap: () => Navigator.of(context).maybePop(),
            label: context.tr('بازگشت', 'Back'),
            child: GlassBox(
              radius: 24,
              bend: GlassBend.clear,
              padding: EdgeInsets.symmetric(horizontal: unread > 0 ? 8 : 0),
              child: SizedBox(
                height: 48,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 48),
                  child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.chevron_left_rounded, size: 28, color: C.ink),
                    if (unread > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(10)),
                        child: AutoText(num2(unread, fa), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                      ),
                  ]),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Center(
            child: Tap(
              scale: 0.98,
              onTap: profile,
              // L1: the assistant rests just under this capsule while you're in a chat
              child: AsstTarget(
              id: 'hdr:capsule',
              child: GlassBox(
                radius: 24,
                bend: GlassBend.text,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  height: 48,
                  child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                    AutoText(cust.show(fa), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: dirOf(cust.show(fa)), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.25, color: C.ink)),
                    if (sub.isNotEmpty)
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        child: AutoText(sub, key: ValueKey(c.typing), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 1.25, color: c.typing ? C.accent : C.sub)),
                      ),
                  ]),
                ),
              ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Tap(
          onTap: profile,
          label: cust.show(fa),
          child: AsstTarget(id: 'hdr:photo', child: GlassBox(radius: 24, bend: GlassBend.clear, padding: const EdgeInsets.all(2), child: Avatar(customer: cust, size: 44))),
        ),
      ]),
    );
  }

  String _subtitle(Conversation c, Customer cust, bool fa) {
    final store = context.store;
    final n = store.ordersOf(cust.id).length;
    final ch = fa ? c.channel.nameFa : c.channel.nameEn;
    if (n == 0) return ch;
    final spent = money(store.totalSpent(cust.id), fa);
    return fa ? '$ch · ${num2(n, true)} سفارش · $spent' : '$ch · $n orders · $spent';
  }

  /// One quiet line above the composer; tap to see the full suggestion.
  Widget _suggestChip(Conversation c, Customer cust, Message last, bool fa) {
    final text = _suggestion(cust, last, fa).replaceAll('\n', ' ');
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 2, 12, 6),
      child: Row(children: [
        Expanded(
          child: Tap(
            scale: 0.98,
            onTap: () => setState(() => _suggestExpanded = true),
            child: Container(
              height: 40,
              padding: EdgeInsetsDirectional.fromSTEB(12, 0, 8, 0),
              decoration: BoxDecoration(color: C.pulseBg, borderRadius: BorderRadius.circular(20), border: Border.all(color: C.pulseTrack)),
              child: Row(children: [
                Icon(Icons.auto_awesome_rounded, size: 16, color: C.accent),
                SizedBox(width: 8),
                Expanded(child: AutoText(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: C.botInk))),
                Icon(Icons.keyboard_arrow_up_rounded, size: 20, color: C.sub),
              ]),
            ),
          ),
        ),
        SizedBox(width: 8),
        Tap(
          onTap: () => _sendSuggestion(c, cust, last),
          label: context.tr('ارسال پیشنهاد', 'Send suggestion'),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle),
            child: Icon(Icons.arrow_upward_rounded, size: 20, color: Colors.white),
          ),
        ),
      ]),
    );
  }

  Widget _customerStrip(Customer cust, bool fa) {
    final store = context.store;
    Widget cell(String k, String v, {Color? color, double size = 15, int flex = 1}) => Expanded(
          flex: flex,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AutoText(k, style: TextStyle(fontSize: 11, color: C.sub)),
            AutoText(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: color ?? C.ink)),
          ]),
        );
    final tags = cust.tags.map((t) => tagLabel(t, fa)).join(' · ');
    return Container(
      color: C.group,
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(children: [
        cell(context.tr('سفارش', 'Orders'), num2(store.ordersOf(cust.id).length, fa)),
        cell(context.tr('مجموع خرید', 'Total spent'), money(store.totalSpent(cust.id), fa), flex: 2),
        cell(context.tr('برچسب', 'Tags'), tags.isEmpty ? '—' : tags, color: C.accent, size: 12.5, flex: 2),
      ]),
    );
  }

  Widget _followUpBar(Conversation c, bool fa) {
    final f = c.followUp!;
    final when = '${fa ? faDigits('${f.month}/${f.day}') : '${f.month}/${f.day}'} · ${hhmm(f.hour * 60 + f.minute, fa)}';
    return Container(
      color: C.amberBg,
      padding: EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6),
      child: Row(children: [
        Icon(Icons.event_repeat_rounded, size: 16, color: C.amberText),
        SizedBox(width: 8),
        Expanded(child: AutoText('${context.tr('پیگیری', 'Follow-up')}: $when', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.amberText))),
        Tap(
          onTap: () => context.store.setFollowUp(c, null),
          label: context.tr('حذف یادآوری', 'Remove follow-up'),
          child: SizedBox(width: 36, height: 30, child: Icon(Icons.close_rounded, size: 18, color: C.amberText)),
        ),
      ]),
    );
  }

  /// A small note at the top of a brand-new customer's chat (where and when they first wrote).
  Widget _newCustomerCard(Conversation c, bool fa) {
    final store = context.store;
    final ch = c.channel;
    final d = store.firstMessageAt(c.customerId) ?? c.messages.first.at;
    final date = fa ? jalaliLabel(d, withYear: d.year != DateTime.now().year) : englishDayLabel(d);
    return Center(
      child: Container(
        margin: const EdgeInsets.fromLTRB(0, 10, 0, 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: squircle(color: C.group.withAlpha(C.dark ? 200 : 230), radius: 14),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.waving_hand_rounded, size: 14, color: C.accent),
          const SizedBox(width: 6),
          AutoText(context.tr('مشتری جدید', 'New customer'), style: TextStyle(fontSize: 13, color: C.accent, fontWeight: FontWeight.w600)),
          AutoText(' · ', style: TextStyle(fontSize: 13, color: C.sub)),
          BrandIcon(channel: ch, size: 13),
          const SizedBox(width: 4),
          AutoText(context.tr('اولین پیام $date', 'First message $date'), style: TextStyle(fontSize: 13, color: C.sub2)),
        ]),
      ),
    );
  }

  String _dayLabel(DateTime d, bool fa) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return context.tr('امروز', 'Today');
    if (diff == 1) return context.tr('دیروز', 'Yesterday');
    return fa ? jalaliLabel(d, withYear: d.year != now.year) : englishDayLabel(d, withYear: d.year != now.year);
  }

  /// Topics of a Telegram group, as a strip of chips: «همه» + each topic.
  Widget _topicStrip(Conversation c) {
    final tps = c.topics;
    if (tps == null || tps.isEmpty) return const SizedBox.shrink();
    Widget chip(String label, bool on, VoidCallback tap) => Tap(
          scale: 0.95,
          onTap: tap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            decoration: BoxDecoration(color: on ? C.accent : Colors.transparent, borderRadius: BorderRadius.circular(16)),
            child: AutoText(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? Colors.white : C.ink)),
          ),
        );
    return SizedBox(
      height: 44,
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 5, 12, 5), children: [
        chip(context.tr('همه', 'All'), c.topic == null, () => setState(() => c.topic = null)),
        for (final e in tps.entries) ...[
          const SizedBox(width: 6),
          chip(e.value == 'General' ? context.tr('عمومی', 'General') : e.value, c.topic == e.key, () {
            HapticFeedback.selectionClick();
            setState(() => c.topic = e.key);
            _scrollDown(animate: false);
          }),
        ],
      ]),
    );
  }

  Widget _messages(Conversation c, bool fa) {
    final items = <Widget>[];
    final store = context.store;
    if (store.isNewCustomer(c.customerId)) items.add(_newCustomerCard(c, fa));
    var initialIndex = 0;
    DateTime? lastDay;
    // a group with topics: only the open topic's messages (General = messages without a topic)
    final t = c.topics == null ? null : c.topic;
    final general = t != null && c.topics![t] == 'General';
    final msgs = t == null ? c.messages : c.messages.where((m) => general ? (m.topic == null || m.topic == t) : m.topic == t).toList();
    final shownAlbums = <String>{};
    // the team's notes, in time order between the messages
    // (personal mode has no team: no team notes)
    final notes = store.hasTeam ? store.notesOf(c) : const <TeamNote>[];
    var ni = 0;
    for (var idx = 0; idx < msgs.length; idx++) {
      final m = msgs[idx];
      while (ni < notes.length && !notes[ni].at.isAfter(m.at)) {
        items.add(TeamNoteBubble(key: ValueKey('tn-${notes[ni].id}'), note: notes[ni]));
        ni++;
      }
      if (m.albumId != null && shownAlbums.contains(m.albumId)) continue;
      final next = idx + 1 < msgs.length ? msgs[idx + 1] : null;
      final sameRun = next != null && next.sender == m.sender && next.kind != MsgKind.handoff && next.at.difference(m.at).inMinutes < 3 && next.at.day == m.at.day;
      final day = DateTime(m.at.year, m.at.month, m.at.day);
      if (lastDay == null || day != lastDay) {
        lastDay = day;
        items.add(Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Center(
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              decoration: squircle(color: C.field, radius: 12),
              child: AutoText(_dayLabel(m.at, fa), style: TextStyle(fontSize: 13, color: C.sub2, fontWeight: FontWeight.w500)),
            ),
          ),
        ));
      }
      if (m.id == _firstUnreadId) {
        items.add(Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.symmetric(vertical: 5),
          color: C.pulseBg,
          alignment: Alignment.center,
          child: AutoText(context.tr('پیام‌های خوانده‌نشده', 'Unread messages'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.accent)),
        ));
      }
      final isInitial = _initialIds.contains(m.id) || m.at.isBefore(_openedAt);
      final delay = isInitial ? Duration(milliseconds: (120 + 40 * initialIndex++).clamp(0, 600).toInt()) : Duration.zero;
      Widget bubble;
      if (m.albumId != null) {
        shownAlbums.add(m.albumId!);
        final album = msgs.where((x) => x.albumId == m.albumId).toList();
        final last = album.last;
        bubble = KeyedSubtree(
          key: _keyFor(m.id),
          child: Align(
            alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
            child: AlbumView(
              items: album,
              mine: m.mine,
              meta: mediaMeta(last, fa),
            ),
          ),
        );
      } else {
        bubble = KeyedSubtree(
          key: _keyFor(m.id),
          child: MessageBubble(conv: c, message: m, highlight: _highlightId == m.id, onQuoteTap: _jumpTo, tail: !sameRun),
        );
      }
      if (m.kind != MsgKind.handoff) {
        bubble = GestureDetector(
          // D11 (20-12): keep holding and slide onto a menu row / reaction, lift to pick it
          onLongPressStart: (_) {
            MenuDrag.start();
            _messageMenu(c, m);
          },
          onLongPressMoveUpdate: (d) => MenuDrag.move(d.globalPosition),
          onLongPressEnd: (_) => MenuDrag.release(),
          onSecondaryTap: () => _messageMenu(c, m),
          onDoubleTapDown: (d) => _tapAt = d.globalPosition,
          onDoubleTap: () {
            HapticFeedback.lightImpact();
            final at = _tapAt;
            if (at != null) showReactBurst(context, at, '❤️');
            context.store.react(c, m, '❤️');
          },
          child: SwipeToReply(
            onReply: () {
              setState(() {
                _replyTo = m;
                _editing = null;
              });
              _focus.requestFocus();
            },
            child: PressSink(child: bubble),
          ),
        );
      }
      items.add(Padding(
        padding: EdgeInsets.only(bottom: sameRun ? 2 : 7),
        child: Opacity(
          opacity: _liftedId == m.id ? 0 : 1,
          // existing messages appear instantly (like Telegram); only new ones animate in
          // E8 (21-12): on opening, the last messages rise in a quick cascade (newest first,
          // 30 ms apart); older ones and later rebuilds show at once
          child: isInitial
              ? (msgs.length - 1 - idx < 10 && DateTime.now().difference(_openTime).inMilliseconds < 700
                  ? Appear(key: ValueKey(m.id), delay: Duration(milliseconds: 60 + 30 * (msgs.length - 1 - idx)), offset: 18, curve: Curves.easeOutCubic, duration: const Duration(milliseconds: 420), child: bubble)
                  : KeyedSubtree(key: ValueKey(m.id), child: bubble))
              : m.mine && m.kind == MsgKind.text && (SendFly.fresh || _flown.contains(m.id))
                  ? FlyFromBox(key: _flyKey(m.id), child: bubble)
              : Appear(key: ValueKey(m.id), delay: delay, offset: 26, curve: Curves.easeOutBack, duration: const Duration(milliseconds: 420), child: bubble),
        ),
      ));
    }
    for (; ni < notes.length; ni++) {
      items.add(TeamNoteBubble(key: ValueKey('tn-${notes[ni].id}'), note: notes[ni]));
    }
    if (c.typing) {
      items.add(Appear(
        key: ValueKey('typing'),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(color: C.field, borderRadius: kInRadius),
            child: TypingDots(),
          ),
        ),
      ));
    }
    return Stack(children: [
      // D4: the wallpaper now sits behind the whole screen (E13)
      // Built from the bottom (like Telegram / Instagram): the chat opens on the
      // latest message straight away — no scroll from the top.
      ListView.builder(
        reverse: true,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        controller: _scroll,
        padding: EdgeInsets.fromLTRB(10, 6 + (_search == null ? _topH : 0), 10, 10 + _dockH),
        itemCount: items.length,
        itemBuilder: (_, i) => items[items.length - 1 - i],
      ),
      Positioned(
        right: 12,
        bottom: 10 + _dockH,
        child: IgnorePointer(
          ignoring: !_showDown,
          child: AnimatedScale(
            scale: _showDown ? 1 : 0.5,
            duration: Duration(milliseconds: 260),
            curve: kEase,
            child: AnimatedOpacity(
              opacity: _showDown ? 1 : 0,
              duration: Duration(milliseconds: 200),
              child: Tap(
                onTap: () {
                  setState(() => _newWhileUp = 0);
                  _scrollDown();
                },
                label: context.tr('برو پایین', 'Scroll to bottom'),
                child: Stack(clipBehavior: Clip.none, children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: C.card,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: Color(0x26000000), blurRadius: 12, offset: Offset(0, 4))],
                    ),
                    child: Icon(Icons.keyboard_arrow_down_rounded, size: 26, color: C.sub2),
                  ),
                  if (_newWhileUp > 0)
                    Positioned(
                      top: -6,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: squircle(color: C.accent, radius: 10),
                          child: AutoText(num2(_newWhileUp, fa), style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _suggestCard(Conversation c, Customer cust, Message last, bool fa) {
    final text = _suggestion(cust, last, fa);
    return Container(
      margin: EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: EdgeInsets.all(12),
      decoration: BoxDecoration(color: C.pulseBg, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.pulseTrack)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.auto_awesome_rounded, size: 15, color: C.accent),
          SizedBox(width: 6),
          AutoText(context.tr('پیشنهاد پاسخ', 'Suggested reply'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.accent)),
          Spacer(),
          CupertinoSlidingSegmentedControl<bool>(
            groupValue: _formal,
            backgroundColor: C.segBg,
            thumbColor: Colors.white,
            padding: EdgeInsets.all(2),
            onValueChanged: (v) {
              if (v != null) {
                HapticFeedback.selectionClick();
                setState(() => _formal = v);
              }
            },
            children: {
              false: _seg(context.tr('صمیمی', 'Friendly'), !_formal),
              true: _seg(context.tr('رسمی', 'Formal'), _formal),
            },
          ),
          Tap(
            onTap: () => setState(() => _handledFor = last.id),
            label: context.tr('بستن', 'Dismiss'),
            child: SizedBox(width: 32, height: 32, child: Icon(Icons.close_rounded, size: 18, color: C.sub)),
          ),
        ]),
        SizedBox(height: 10),
        AnimatedSwitcher(
          duration: Duration(milliseconds: 320),
          switchInCurve: kEase,
          layoutBuilder: (current, previous) => Stack(alignment: AlignmentDirectional.topStart, children: [...previous, if (current != null) current]),
          child: AutoText(text, key: ValueKey('$_formal${last.id}'), style: TextStyle(fontSize: 15, color: C.botInk, height: 1.55)),
        ),
        SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Tap(
              onTap: () => _sendSuggestion(c, cust, last),
              haptic: false,
              child: Container(
                height: 44,
                decoration: squircle(color: C.accent, radius: 12),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.send_rounded, size: 17, color: Colors.white),
                  SizedBox(width: 6),
                  AutoText(context.tr('ارسال', 'Send'), style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                ]),
              ),
            ),
          ),
          SizedBox(width: 8),
          Tap(
            onTap: () {
              _input.text = text;
              setState(() => _handledFor = last.id);
              _focus.requestFocus();
            },
            child: Container(
              height: 44,
              padding: EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.pulseTrack)),
              child: AutoText(context.tr('ویرایش', 'Edit'), style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: C.text2)),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _seg(String label, bool on) => Padding(
        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: AutoText(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: on ? C.accent : C.sub)),
      );

  /// "Replying to…" / "Editing" bar above the composer.
  Widget _contextBar(bool fa) {
    final editing = _editing != null;
    final m = _editing ?? _replyTo!;
    final store = context.store;
    final c = store.conversation(widget.conversationId)!;
    final who = editing
        ? context.tr('ویرایش پیام', 'Edit message')
        : (m.sender == Sender.customer ? store.customer(c.customerId).first(fa) : context.tr('شما', 'You'));
    final text = m.kind == MsgKind.photo ? context.tr('📷 عکس', '📷 Photo') : m.show(fa).replaceAll('\n', ' ');
    return Container(
      padding: EdgeInsetsDirectional.fromSTEB(16, 8, 6, 4),
      child: Row(children: [
        Icon(editing ? Icons.edit_outlined : Icons.reply_rounded, size: 20, color: C.accent),
        SizedBox(width: 10),
        Container(width: 2.5, height: 32, color: C.accent),
        SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AutoText(who, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.accent)),
            AutoText(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.sub2)),
            if (!editing && c.channel == Channel.ig && c.id.startsWith('ig:'))
              AutoText('اینستاگرام به اپ‌ها اجازه‌ی نقل‌قول نمی‌ده؛ پیام عادی می‌ره', maxLines: 1, style: TextStyle(fontSize: 11, color: C.sub)),
          ]),
        ),
        Tap(
          onTap: () {
            if (editing) _input.clear();
            setState(() {
              _replyTo = null;
              _editing = null;
            });
          },
          label: context.tr('لغو', 'Cancel'),
          child: SizedBox(width: 40, height: 40, child: Icon(Icons.close_rounded, size: 20, color: C.sub)),
        ),
      ]),
    );
  }


  // ───────────── «/ai» ─────────────

  /// ✦ or typing «/ai»: the box switches to AI and the ready asks show.
  void _startAi(Conversation c, Customer cust) {
    if (!ChatAi.available) {
      _aiSheet(c, cust);
      return;
    }
    HapticFeedback.selectionClick();
    if (!_aiMode) {
      final keep = _input.text.trim();
      _input.text = keep.isEmpty ? '/ai ' : '/ai $keep';
      _input.selection = TextSelection.collapsed(offset: _input.text.length);
    }
    setState(() => _assisted = false);
    _focus.requestFocus();
  }

  /// Writes into the box (you send it), or explains on a card.
  Future<void> _runAi(Conversation c, String ask, {String? draft}) async {
    if (_aiBusy) return;
    final store = context.store;
    if (!ChatAi.available) {
      toast(context, context.tr('هوش مصنوعی فعلاً روشن نیست', 'AI isn’t on right now'));
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.lightImpact();
    setState(() {
      _aiBusy = true;
      _aiAsk = ask;
      _aiCard = null;
    });
    try {
      // a message: in the work language (or this customer's); a summary: in yours
      final explain = ChatAi.explains(ask);
      final title = ask.trim().isEmpty ? context.tr('هوش مصنوعی', 'AI') : ask.trim();
      // the answer appears as it's written: in the card, or straight in the message box
      final out = await ChatAi.run(store, c, ask, fa: explain ? store.workFa : store.writeFaFor(c), draft: draft, onPiece: (soFar) {
        if (!mounted) return;
        if (explain) {
          setState(() => _aiCard = (title, soFar));
        } else {
          final t = soFar.replaceAll(RegExp(r'^["«“]+'), '');
          _input.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
        }
      });
      if (!mounted) return;
      if (ChatAi.explains(ask)) {
        setState(() {
          _aiCard = (ask.trim().isEmpty ? context.tr('هوش مصنوعی', 'AI') : ask.trim(), out);
          if (_aiMode) _input.clear();
        });
      } else {
        _input.value = TextEditingValue(text: out, selection: TextSelection.collapsed(offset: out.length));
        setState(() {
          _assisted = true; // purple frame: check it, then send
          _aiWrote = true;
        });
        _focus.requestFocus();
      }
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, context.tr('نشد؛ دوباره امتحان کن', 'That didn’t work — try again'));
    } finally {
      if (mounted) setState(() => _aiBusy = false);
    }
  }

  Widget _aiChip(String label, IconData icon, VoidCallback onTap) => Tap(
        scale: 0.96,
        onTap: onTap,
        child: Container(
          height: 34,
          padding: EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(18)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 16, color: C.accent),
            SizedBox(width: 6),
            AutoText(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.accent)),
          ]),
        ),
      );

  /// Above the box: what /ai can do, «writing…», «shorter / formal…», or a summary card.
  Widget _aiPanel(Conversation c, Customer cust) {
    // every chip in view (wraps to a second line instead of running off the edge)
    Widget row(List<Widget> chips) => Padding(
          padding: EdgeInsets.fromLTRB(12, 2, 12, 6),
          child: Align(alignment: AlignmentDirectional.centerStart, child: Wrap(spacing: 6, runSpacing: 6, children: chips)),
        );
    // Saved Messages, groups, channels: your own notes — nothing to reply to
    final notes = !c.isPrivate || c.kind == 'saved' || context.store.customer(c.customerId).special != null;
    if (_aiBusy) {
      return Padding(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Row(children: [
          SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: C.accent)),
          SizedBox(width: 8),
          AutoText(ChatAi.explains(_aiAsk) ? context.tr('دارم می‌خونم…', 'Reading…') : context.tr('دارم می‌نویسم…', 'Writing…'),
              style: TextStyle(fontSize: 14, color: C.accent, fontWeight: FontWeight.w600)),
        ]),
      );
    }
    if (_aiCard != null) {
      final card = _aiCard!;
      return Container(
        margin: EdgeInsets.fromLTRB(12, 2, 12, 8),
        padding: EdgeInsets.fromLTRB(14, 10, 8, 12),
        constraints: BoxConstraints(maxHeight: 260),
        decoration: BoxDecoration(color: C.pulseBg, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.pulseTrack)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Icon(Icons.auto_awesome_rounded, size: 15, color: C.accent),
            SizedBox(width: 6),
            Expanded(child: AutoText(card.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.accent))),
            Tap(
              onTap: () {
                Clipboard.setData(ClipboardData(text: card.$2));
                toast(context, context.tr('کپی شد', 'Copied'));
              },
              label: context.tr('کپی', 'Copy'),
              child: SizedBox(width: 34, height: 30, child: Icon(Icons.copy_rounded, size: 17, color: C.sub)),
            ),
            Tap(
              onTap: () => setState(() => _aiCard = null),
              label: context.tr('بستن', 'Close'),
              child: SizedBox(width: 34, height: 30, child: Icon(Icons.close_rounded, size: 19, color: C.sub)),
            ),
          ]),
          SizedBox(height: 4),
          Flexible(
            child: SingleChildScrollView(
              child: AutoText(card.$2, textDirection: Tools.isPersian(card.$2) ? TextDirection.rtl : TextDirection.ltr, style: TextStyle(fontSize: 15, height: 1.65, color: C.ink)),
            ),
          ),
        ]),
      );
    }
    if (_aiWrote && _assisted && _input.text.trim().isNotEmpty) {
      final draft = _input.text;
      return row([
        // clearly different versions, not a word or two changed
        _aiChip(context.tr('کوتاه‌تر', 'Shorter'), Icons.compress_rounded,
            () => _runAi(c, 'بازنویسی: خیلی کوتاه‌ترش کن، حداکثر نصف طولش، فقط حرف اصلی. Rewrite: much shorter, half the length at most.', draft: draft)),
        _aiChip(context.tr('رسمی‌تر', 'More formal'), Icons.business_center_outlined,
            () => _runAi(c, 'بازنویسی: کاملاً رسمی و مؤدبانه، با «شما»، بدون اصطلاح عامیانه و ایموجی. Rewrite: fully formal and polite, no slang, no emoji.', draft: draft)),
        _aiChip(context.tr('صمیمی‌تر', 'Friendlier'), Icons.favorite_border_rounded,
            () => _runAi(c, 'بازنویسی: کاملاً صمیمی و خودمونی، محاوره‌ای و گرم، با یه ایموجی. Rewrite: very warm and casual, with one emoji.', draft: draft)),
        _aiChip(context.tr('یکی دیگه', 'Another'), Icons.refresh_rounded,
            () => _runAi(c, '${_aiAsk.isEmpty ? 'یه جواب مناسب به آخرین پیام مشتری بنویس' : _aiAsk} — یه نسخه‌ی کاملاً متفاوت با جمله‌بندی دیگه بنویس (a clearly different version)', draft: draft)),
      ]);
    }
    if (_aiMode && _input.text.trim().toLowerCase() == '/ai') {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: AutoText(
              notes
                  ? context.tr('بنویس چی بنویسم (مثلاً «یه کپشن برای مانتو مشکی»)، یا یکی رو بزن:', 'Say what to write (e.g. “a caption for the black coat”), or tap one:')
                  : context.tr('بنویس چی بنویسم (مثلاً «بگو فردا ارسال می‌شه»)، یا یکی رو بزن:', 'Say what to write (e.g. “say it ships tomorrow”), or tap one:'),
              style: TextStyle(fontSize: 13, color: C.sub)),
        ),
        row([
          if (!notes) _aiChip(context.tr('جواب پیشنهادی', 'Suggest a reply'), Icons.reply_rounded, () => _runAi(c, '')),
          _aiChip(context.tr('خلاصه‌ی گفتگو', 'Summarize'), Icons.short_text_rounded, () => _runAi(c, context.tr('خلاصه‌ی این گفتگو', 'summarize this chat'))),
          _aiChip(context.tr('ترجمه‌ی پیام آخر', 'Translate last'), Icons.translate_rounded,
              () => _runAi(c, context.store.workFa ? 'آخرین پیام مشتری رو به فارسی ترجمه کن' : 'translate the customer’s last message into English')),
          if (!notes) _aiChip(context.tr('قیمت و موجودی', 'Price & stock'), Icons.sell_outlined,
              () => _runAi(c, context.tr('با قیمت و موجودی محصولی که پرسیده جواب بده', 'answer with the price and stock of what they asked about'))),
          _aiChip(context.tr('ابزارها', 'Tools'), Icons.apps_rounded, () => _aiSheet(c, cust)),
        ]),
      ]);
    }
    return SizedBox(width: double.infinity);
  }

  Widget _quickReplies() {
    final store = context.store;
    final q = _input.text.substring(1).trim();
    final list = store.quickReplies.where((r) => q.isEmpty || r.shortcut.contains(q)).toList();
    final ai = ChatAi.available && 'ai'.startsWith(q.toLowerCase());
    if (list.isEmpty && !ai) return SizedBox();
    return Container(
      constraints: BoxConstraints(maxHeight: 180),
      margin: EdgeInsets.fromLTRB(12, 0, 12, 6),
      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.line)),
      child: ListView(shrinkWrap: true, padding: EdgeInsets.symmetric(vertical: 4), children: [
        if (ai)
          Tap(
            scale: 0.98,
            onTap: () {
              _input.text = '/ai ';
              _input.selection = TextSelection.collapsed(offset: 4);
              setState(() {});
            },
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(children: [
                Icon(Icons.auto_awesome_rounded, size: 16, color: C.accent),
                SizedBox(width: 6),
                AutoText('/ai', style: TextStyle(fontWeight: FontWeight.w700, color: C.accent, fontSize: 14)),
                SizedBox(width: 10),
                Expanded(child: AutoText(context.tr('هوش مصنوعی برات بنویسه', 'Let AI write it'), maxLines: 1, style: TextStyle(fontSize: 13, color: C.sub2))),
              ]),
            ),
          ),
        for (final r in list)
          Tap(
            scale: 0.98,
            onTap: () {
              if (r.media.isNotEmpty) {
                final store = context.store;
                final conv = store.conversation(widget.conversationId);
                if (conv != null) {
                  for (final p in r.media) {
                    store.sendPhoto(conv, p);
                  }
                }
              }
              _input.text = r.text;
              _input.selection = TextSelection.collapsed(offset: r.text.length);
              setState(() {});
            },
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText('/${r.shortcut}', style: TextStyle(fontWeight: FontWeight.w700, color: C.accent, fontSize: 14)),
                SizedBox(width: 10),
                Expanded(child: AutoText(r.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.sub2))),
              ]),
            ),
          ),
      ]),
    );
  }

  /// AI on the left, voice/send on the right — in both languages.
  /// Computer: the emoji panel above the message box is open.
  bool _emojiOpen = false;

  void _insertEmoji(String e) {
    final t = _input.text;
    final sel = _input.selection;
    final start = sel.isValid ? sel.start : t.length;
    final end = sel.isValid ? sel.end : t.length;
    _input.value = TextEditingValue(text: t.replaceRange(start, end, e), selection: TextSelection.collapsed(offset: start + e.length));
    setState(() {});
    _focus.requestFocus();
  }

  Widget _composer(Conversation c, Customer cust) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      // «بهترش کن» — small, over the box, while there's something written
      AnimatedSize(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: Alignment.bottomLeft,
        child: !_dictOn && !_aiMode && _editing == null && _rec == _Rec.off && !context.store.settings.aiOff && (_input.text.trim().length >= 6 || _enhUndo != null)
            ? Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 2),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: EnhanceBar(busy: _enhBusy, canUndo: _enhUndo != null, onEnhance: (s) => _enhance(c, s), onUndo: _enhanceUndo),
                ),
              )
            : const SizedBox(width: double.infinity),
      ),
      if (_emojiOpen && EnterToSend.desktop) EmojiPanel(onPick: _insertEmoji),
      _composerRow(c, cust),
    ]);
  }

  Widget _composerRow(Conversation c, Customer cust) {
    final hasText = _input.text.trim().isNotEmpty;
    final ghostMsg = _suggestExpanded ? null : _sgFor(c);
    final ghost = ghostMsg == null ? null : _suggestion(cust, ghostMsg, context.store.writeFaFor(c)).replaceAll('\n', ' ');
    final appDir = Directionality.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(10, 4, 10, 8),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          // separate glass pieces like Telegram (13-12): 📎 circle · the box · mic
          if (_rec == _Rec.off && !_binAnim) ...[
            Tap(
              onTap: () => _attachSheet(c),
              label: context.tr('پیوست', 'Attach'),
              child: GlassBox(radius: 22, bend: GlassBend.clear, child: SizedBox(width: 44, height: 44, child: Icon(Icons.attach_file_rounded, size: 22, color: C.sub))),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: _rec != _Rec.off
                ? Column(mainAxisSize: MainAxisSize.min, children: [
                    // the words: their own pill above the bar, a small gap between (like Telegram)
                    if (_rec != _Rec.preview && _recLive) ...[
                      Tap(
                        onTap: _recToBox,
                        label: context.tr('بذار تو کادر', 'Put it in the box'),
                        child: GlassBox(radius: 20, bend: GlassBend.text, child: LiveWordsField(words: _recWords, level: _recLevel)),
                      ),
                      const SizedBox(height: 6),
                    ],
                    GlassBox(radius: 22, bend: GlassBend.clear, padding: const EdgeInsets.symmetric(horizontal: 6), child: _recRow(c)),
                  ])
                : GlassBox(
              radius: 22,
              bend: GlassBend.clear,
              child: Container(
              constraints: BoxConstraints(minHeight: 44),
              padding: EdgeInsets.fromLTRB(4, 0, 14, 0),
              // purple frame: the assistant wrote this (say «بفرست»)
              foregroundDecoration: _assisted
                  ? BoxDecoration(borderRadius: BorderRadius.circular(22), border: Border.all(color: C.accent.withValues(alpha: 0.55), width: 1.5))
                  : null,
              // liquid glass (0.65): the chat bends behind it
              child: _binAnim
                      ? Row(children: [const SizedBox(width: 2), const BinDrop(), const Spacer()])
                      : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                const SizedBox(width: 8),
                if (EnterToSend.desktop)
                  Tap(
                    onTap: () => setState(() => _emojiOpen = !_emojiOpen),
                    label: context.tr('ایموجی', 'Emoji'),
                    child: SizedBox(width: 34, height: 44, child: Icon(_emojiOpen ? Icons.keyboard_rounded : Icons.emoji_emotions_outlined, size: 21, color: _emojiOpen ? C.accent : C.sub)),
                  ),
                // ✦ = «/ai» (hold: this chat's tools); gone when AI is off in the privacy centre
                if (!context.store.settings.aiOff)
                GestureDetector(
                  onLongPress: () => _aiSheet(c, cust),
                  child: Tap(
                    onTap: () => _startAi(c, cust),
                    label: context.tr('هوش مصنوعی', 'AI'),
                    child: SizedBox(width: 34, height: 44, child: Icon(Icons.auto_awesome_rounded, size: 20, color: _aiMode ? C.accent : C.sub)),
                  ),
                ),
                Expanded(
                  child: AsstTarget(id: 'chat:input', child: Directionality(
                    textDirection: appDir,
                    child: Stack(children: [
                      Opacity(opacity: _enhBusy ? 0.45 : 1, child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 11),
                      // C41 (19-12): the hint («پیام») follows the box's direction too (it sat on the left)
                      child: EnterToSend(onSend: () => _sendTyped(c), child: Directionality(
                        textDirection: _input.text.trim().isEmpty ? (ghost != null ? dirOf(ghost) : fieldDir()) : dirOf(_input.text),
                        child: TextField(
                        controller: _input,
                        focusNode: _focus,
                        readOnly: _enhBusy,
                        minLines: 1,
                        maxLines: 5,
                        // like Instagram and Telegram: the box follows the first letter typed
                        // (Persian right-to-left, English left-to-right), not the app's language
                        textDirection: _input.text.trim().isEmpty ? (ghost != null ? dirOf(ghost) : fieldDir()) : dirOf(_input.text),
                        textAlign: TextAlign.start,
                        onChanged: (_) {
                          setState(() {
                            _assisted = false;
                            _dictated = false;
                            _enhUndo = null;
                          });
                          context.store.hub.adapterFor(c.channel).typing(c);
                        },
                        style: TextStyle(fontSize: 16, color: C.ink, height: 1.4),
                        decoration: InputDecoration(
                          isCollapsed: true,
                          border: InputBorder.none,
                          hintText: ghost ?? context.tr('پیام', 'Message'),
                          hintMaxLines: ghost == null ? 1 : 2,
                          hintStyle: ghost == null ? TextStyle(color: C.sub, fontSize: 16) : TextStyle(color: C.accent.withValues(alpha: 0.5), fontSize: 15, height: 1.4),
                        ),
                      ))),
                    )),
                      if (_enhBusy) const Positioned.fill(child: ClipRect(child: EnhanceShimmer())),
                    ]),
                  )),
                ),
                // (one mic only, 13-12: voice typing = hold the mic, then tap the live words)
                // the faint text is the assistant's idea: ⇥ puts it in the box (hold: see it whole)
                if (ghost != null && !hasText)
                  Tap(
                    onTap: () => _takeGhost(c, cust, ghostMsg!),
                    onLongPress: () => setState(() => _suggestExpanded = true),
                    label: context.tr('استفاده از پیشنهاد', 'Use the suggestion'),
                    child: Container(
                      width: 34,
                      height: 30,
                      margin: const EdgeInsets.only(bottom: 7, left: 2),
                      decoration: BoxDecoration(color: C.dark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(16)),
                      child: Icon(Icons.keyboard_tab_rounded, size: 18, color: C.sub2),
                    ),
                  ),
              ]),
            ),
            ),
          ),
          SizedBox(width: 8),
          AsstTarget(id: 'chat:mic', child: Stack(clipBehavior: Clip.none, children: [
            // locked: the same rings stay (behind the ➤), alive with your voice (13-12)
            if (_rec == _Rec.locked)
              Positioned(
                left: 22 - RecBlob.box / 2,
                top: 22 - RecBlob.box / 2,
                child: IgnorePointer(child: RecBlob(cancelPull: 0, locking: false, locked: true, level: _recLive ? _recLevel : null)),
              ),
            // locked: «‖» in its own small circle above (stop and listen first)
            if (_rec == _Rec.locked)
              Positioned(
                left: 2,
                bottom: 74,
                child: Tap(
                  onTap: _toPreview,
                  label: context.tr('توقف و پیش‌نمایش', 'Stop and preview'),
                  child: GlassBox(radius: 20, bend: GlassBend.clear, child: SizedBox(width: 40, height: 40, child: Icon(Icons.pause_rounded, size: 22, color: C.ink))),
                ),
              ),
            RawGestureDetector(
              // 180 ms instead of the default 500 ms: recording starts almost
              // on touch, but a quick tap still switches voice ⇄ video.
              gestures: hasText
                  ? const {}
                  : {
                      LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                        () => LongPressGestureRecognizer(duration: const Duration(milliseconds: 160)),
                        (r) {
                          r.onLongPressStart = _rec != _Rec.off || _dictOn
                              ? null
                              : (_) {
                                  // like Telegram: holding the mic always records a voice message (let go = it's sent);
                                  // voice typing has its own button in the box
                                  _videoMode ? _recordVideoNote(c) : _startRec();
                                };
                          r.onLongPressMoveUpdate = (d) {
                            _dictOn ? _dictMove(d.offsetFromOrigin) : _recMove(c, d.offsetFromOrigin);
                          };
                          r.onLongPressEnd = (_) {
                            if (_dictOn) {
                              if (!_dictLocked) _endDictation();
                            } else {
                              _recRelease(c);
                            }
                          };
                          r.onLongPressCancel = () {
                            if (_dictOn) {
                              if (!_dictLocked) _endDictation();
                            } else {
                              _recRelease(c);
                            }
                          };
                        },
                      ),
                    },
              child: Tap(
                // voice typing: this button sends what you said as a voice;
                // the words themselves (tap them, or the ✓ in their corner) go into the box
                onTap: _dictOn
                    ? () {
                        // voice typing (its own button): the mic is «done» — the words go into the box
                        if (_dictTyping) {
                          _dictTyping = false;
                          _dropDictation();
                          return;
                        }
                        if (_dictPhase == DictPhase.ready || _dictLocked) _dictToVoice(c);
                      }
                    : hasText
                    ? () => _sendTyped(c)
                    : () {
                        if (_rec == _Rec.locked || _rec == _Rec.preview) {
                          _finishRec(c, send: true);
                        } else if (_rec == _Rec.off) {
                          HapticFeedback.selectionClick();
                          setState(() => _videoMode = !_videoMode);
                          toast(context, _videoMode ? context.tr('نگه دار برای ویدیو مسیج', 'Hold for a video message') : context.tr('نگه دار برای پیام صوتی', 'Hold for a voice message'));
                        }
                      },
                onLongPress: hasText && _editing == null ? () => _schedule(c) : null,
                label: _dictOn ? (_dictTyping ? context.tr('تموم شد؛ بنویس', 'Done — write it') : context.tr('ارسال ویس', 'Send voice')) : (hasText || _rec == _Rec.locked || _rec == _Rec.preview ? context.tr('ارسال', 'Send') : context.tr('پیام صوتی', 'Voice message')),
                child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                  if (_dictOn && _dictPhase == DictPhase.listening) DictRings(level: _dictLevel, size: 44),
                  AnimatedScale(
                    scale: _dictOn && _dictPhase == DictPhase.listening ? 1.08 : 1,
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeOutQuint,
                    child: AnimatedOpacity(
                  // while holding (and locked), the big button over it takes over
                  opacity: _rec == _Rec.hold || _rec == _Rec.locked ? 0 : 1,
                  duration: Motion.d(120),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: C.accentFill, shape: BoxShape.circle),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
                      child: _dictOn
                          ? Icon(_dictTyping ? Icons.check_rounded : (_dictPhase == DictPhase.ready || _dictLocked ? Icons.arrow_upward_rounded : Icons.mic_rounded), key: ValueKey('dict$_dictLocked$_dictPhase$_dictTyping'), color: Colors.white, size: 22)
                          : Icon(
                        hasText
                            ? (_editing != null ? Icons.check_rounded : (_aiMode ? Icons.auto_awesome_rounded : Icons.arrow_upward_rounded))
                            : (_rec != _Rec.off ? Icons.arrow_upward_rounded : (_videoMode ? Icons.radio_button_checked_rounded : Icons.mic_none_rounded)),
                        key: ValueKey('$hasText${_editing != null}${_rec != _Rec.off}$_videoMode$_aiMode'),
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                ),
                  ),
                ]),
              ),
            ),
            // the blob follows your finger (left = cancel, up = lock)
            if (_rec == _Rec.hold)
              Positioned(
                left: 22 - RecBlob.box / 2 + _recDrag * 0.85,
                top: 22 - RecBlob.box / 2 + _recUp,
                child: IgnorePointer(child: RecBlob(cancelPull: (-_recDrag / _cancelAt).clamp(0.0, 1.0), locking: -_recUp > _lockAt * 0.55, level: _recLive ? _recLevel : null)),
              ),
            // voice typing: the same lock to keep talking hands-free
            if (_dictOn && !_dictLocked && _dictPhase == DictPhase.listening)
              Positioned(
                bottom: 196 - _dictUp * 0.5,
                left: 3,
                child: IgnorePointer(child: LockPill(progress: -_dictUp / _lockAt)),
              ),
            // Telegram's lock: slide up to keep recording hands-free
            if (_rec == _Rec.hold)
              Positioned(
                bottom: 74 - _recUp * 0.5,
                left: 3,
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 320),
                    curve: kEase,
                    builder: (_, v, child) => Opacity(opacity: v * (1 - (-_recDrag / _cancelAt).clamp(0.0, 1.0)), child: Transform.translate(offset: Offset(0, 16 * (1 - v)), child: child)),
                    child: LockPill(progress: -_recUp / _lockAt),
                  ),
                ),
              ),
          ])),
        ]),
      ),
    );
  }
}



/// Quiet Inzo pattern behind the messages (rings and beads from the logo).
class ChatPattern extends CustomPainter {
  ChatPattern(this.dark);

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = (dark ? const Color(0xFFFFFFFF) : const Color(0xFF4F3BD8)).withAlpha(dark ? 5 : 11);
    final dot = Paint()..color = (dark ? const Color(0xFFFFFFFF) : const Color(0xFF4F3BD8)).withAlpha(dark ? 6 : 13);
    final step = dark ? 96.0 : 80.0;
    var row = 0;
    for (var y = 20.0; y < size.height + step; y += step, row++) {
      for (var x = (row.isEven ? 18.0 : 55.0); x < size.width + step; x += step) {
        final k = ((x * 7 + y * 13) ~/ 1) % 3;
        if (k == 0) {
          canvas.drawArc(Rect.fromCircle(center: Offset(x, y), radius: 9), 4.2, 4.1, false, ring);
        } else if (k == 1) {
          canvas.drawCircle(Offset(x, y), 3, dot);
          canvas.drawCircle(Offset(x + 9, y + 2), 2.2, dot);
        } else {
          canvas.drawCircle(Offset(x, y), 5.5, ring);
        }
      }
    }
  }

  @override
  bool shouldRepaint(ChatPattern old) => old.dark != dark;
}

enum _Rec { off, hold, locked, preview }

/// The picked files, whichever shape this file_picker version returns.
List<PlatformFile> pickedFiles(Object? r) {
  if (r == null) return const [];
  if (r is List) return r.whereType<PlatformFile>().toList();
  try {
    return ((r as dynamic).files as List).whereType<PlatformFile>().toList();
  } catch (_) {
    return const [];
  }
}


/// Reports its child's height after each layout.
class _MeasureSize extends SingleChildRenderObjectWidget {
  const _MeasureSize({required this.onChange, required Widget super.child});
  final void Function(double h) onChange;

  @override
  RenderObject createRenderObject(BuildContext context) => _MeasureBox(onChange);

  @override
  void updateRenderObject(BuildContext context, _MeasureBox renderObject) => renderObject.onChange = onChange;
}

class _MeasureBox extends RenderProxyBox {
  _MeasureBox(this.onChange);
  void Function(double h) onChange;
  double? _last;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (h != _last) {
      _last = h;
      WidgetsBinding.instance.addPostFrameCallback((_) => onChange(h));
    }
  }
}

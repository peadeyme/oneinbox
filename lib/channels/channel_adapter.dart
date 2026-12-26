import 'dart:async';
import 'dart:math';

import '../app_state.dart';
import '../data.dart';
import '../seed.dart';

/// The "socket" every channel plugs into. Instagram, WhatsApp and Telegram
/// each get their own adapter later; the rest of the app never changes.
abstract class ChannelAdapter {
  ChannelAdapter(this.channel);

  final Channel channel;

  /// True when this channel is connected to a real account.
  bool get isLive;

  void start();
  void stop();

  /// Deliver a message you wrote to the customer.
  void send(Conversation c, Message m);

  // Optional platform features — demo adapters simply ignore them.
  void markRead(Conversation c) {}
  void edit(Conversation c, Message m) {}
  void delete(Conversation c, Message m, {bool forEveryone = true}) {}
  void setChatFlags(Conversation c, {bool? pinned, bool? muted, bool? archived, bool? unread}) {}
  void typing(Conversation c) {}
  void pin(Conversation c, Message m, bool pinned) {}

  /// Is [m] the very first message in this chat, by the platform's own history
  /// (not just what this phone has loaded)? The welcome message waits for a yes.
  Future<bool> isFirstContact(Conversation c, Message m) async => true;

  /// Forwards inside the same platform. Returns false when the channel can't (Inzo then copies it).
  bool forward(Conversation from, Message m, Conversation to) => false;

  /// Sends later, handled by the platform's own servers. Returns false when not supported.
  Future<bool> sendScheduled(Conversation c, String text, DateTime at) async => false;
  void react(Conversation c, Message m) {}
  /// Telegram groups with topics: fills [Conversation.topics].
  Future<void> loadTopics(Conversation c) async {}
  /// A tap on a bot's button: the bot's answer text (shown as a toast), or null.
  Future<String?> pressButton(Conversation c, Message m, MsgButton b) async => null;
  void deleteChat(Conversation c) {}
  Future<void> loadHistory(Conversation c) async {}
  /// Brings the message [id] that was answered and isn't loaded here, into [Conversation.quoted].
  void loadQuote(Conversation c, Message m) {}
  /// The small photo of someone in a group (Message.fromId), or null until it's on the phone.
  String? faceOf(String id) => null;
}

/// Owns one adapter per channel. Today all three are demo adapters.
class ChannelHub {
  ChannelHub(this.store) {
    for (final ch in Channel.values) {
      _adapters[ch] = DemoChannelAdapter(ch, store);
    }
  }

  final AppState store;
  final Map<Channel, ChannelAdapter> _adapters = {};
  Timer? _ticker;
  final _rnd = Random();

  ChannelAdapter adapterFor(Channel ch) => _adapters[ch]!;

  /// Swap in a real adapter (e.g. Telegram).
  void plug(ChannelAdapter a) {
    _adapters[a.channel]?.stop();
    _adapters[a.channel] = a;
    a.start();
  }

  /// Back to the demo adapter (e.g. after logging out of Telegram).
  void unplug(Channel ch) {
    _adapters[ch]?.stop();
    _adapters[ch] = DemoChannelAdapter(ch, store);
  }

  void start() {
    for (final a in _adapters.values) {
      a.start();
    }
    // Demo mode: a new customer message every 25–40 seconds.
    _ticker?.cancel();
    _ticker = Timer.periodic(Duration(seconds: 30), (_) {
      if (!store.settings.demoMode || store.conversations.isEmpty) return;
      // A real channel is connected: no more sample messages (unless sample chats are shown).
      if (_adapters[Channel.tg]?.isLive == true) return;
      // Now and then a brand-new customer writes in.
      if (_rnd.nextInt(4) == 0) {
        final ch = Channel.core[_rnd.nextInt(Channel.core.length)];
        final adapter = _adapters[ch];
        if (adapter is DemoChannelAdapter) adapter.simulateNewCustomer();
        return;
      }
      final open = store.conversations.where((c) => !c.archived).toList();
      if (open.isEmpty) return;
      final c = open[_rnd.nextInt(open.length)];
      final adapter = _adapters[c.channel];
      if (adapter is DemoChannelAdapter) adapter.simulateIncoming(c);
    });
  }

  void stop() {
    _ticker?.cancel();
    for (final a in _adapters.values) {
      a.stop();
    }
  }
}

/// Fake channel for demos and development: echoes realistic customer behaviour.
class DemoChannelAdapter extends ChannelAdapter {
  DemoChannelAdapter(super.channel, this.store);

  final AppState store;
  final _rnd = Random();
  final _timers = <Timer>[];

  @override
  bool get isLive => false;

  @override
  void start() {}

  @override
  void stop() {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
  }

  void _later(int ms, void Function() f) => _timers.add(Timer(Duration(milliseconds: ms), f));

  static const _newNames = [
    ('الناز رحیمی', 'Elnaz Rahimi'), ('آرمان کاظمی', 'Arman Kazemi'), ('ترانه موسوی', 'Taraneh Mousavi'),
    ('یاسمن جعفری', 'Yasaman Jafari'), ('کیان شریفی', 'Kian Sharifi'), ('رها نوروزی', 'Raha Nowruzi'),
  ];

  void simulateNewCustomer() {
    final n = _newNames[_rnd.nextInt(_newNames.length)];
    final c = store.newCustomerConversation(channel, n.$1, n.$2);
    final pick = Seed.incoming[_rnd.nextInt(Seed.incoming.length)];
    store.receive(c, Message(id: Seed.id('m'), sender: Sender.customer, kind: MsgKind.text, text: pick.$1, textEn: pick.$2, at: DateTime.now()));
  }

  void simulateIncoming(Conversation c) {
    final pick = Seed.incoming[_rnd.nextInt(Seed.incoming.length)];
    store.setTyping(c, true);
    _later(1800, () {
      store.receive(c, Message(id: Seed.id('m'), sender: Sender.customer, kind: MsgKind.text, text: pick.$1, textEn: pick.$2, at: DateTime.now()));
    });
  }

  @override
  void send(Conversation c, Message m) {
    // No sample shop: nothing on the other side to answer.
    if (!store.settings.demoMode) return;
    final t = '${m.text} ${m.textEn ?? ''}'.toLowerCase();
    // Customer pays by card transfer and sends a photo of the receipt.
    if (t.contains('شماره کارت') || t.contains('card number')) {
      _later(1500, () => store.setTyping(c, true));
      _later(3400, () {
        store.receive(
          c,
          Message(id: Seed.id('m'), sender: Sender.customer, kind: MsgKind.photo, text: 'عکس', textEn: 'Photo', at: DateTime.now()),
          openNow: true,
        );
      });
      return;
    }
    // Sometimes the customer says thanks.
    if (_rnd.nextInt(3) == 0) {
      _later(2500, () => store.setTyping(c, true));
      _later(4200, () {
        store.receive(c, Message(id: Seed.id('m'), sender: Sender.customer, kind: MsgKind.text, text: 'ممنون 🙏', textEn: 'Thanks 🙏', at: DateTime.now()), openNow: true);
      });
    }
  }
}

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

  /// Swap in a real adapter (e.g. Telegram in stage 4).
  void plug(ChannelAdapter a) {
    _adapters[a.channel]?.stop();
    _adapters[a.channel] = a;
    a.start();
  }

  void start() {
    for (final a in _adapters.values) {
      a.start();
    }
    // Demo mode: a new customer message every 25–40 seconds.
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!store.settings.demoMode || store.conversations.isEmpty) return;
      final c = store.conversations[_rnd.nextInt(store.conversations.length)];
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

  void simulateIncoming(Conversation c) {
    final pick = Seed.incoming[_rnd.nextInt(Seed.incoming.length)];
    store.setTyping(c, true);
    _later(1800, () {
      store.receive(c, Message(id: Seed.id('m'), sender: Sender.customer, kind: MsgKind.text, text: pick.$1, textEn: pick.$2, at: DateTime.now()));
    });
  }

  @override
  void send(Conversation c, Message m) {
    final t = '${m.text} ${m.textEn ?? ''}'.toLowerCase();
    // Customer reacts to a payment link with a card-transfer receipt.
    if (m.kind == MsgKind.payLink || t.contains('لینک پرداخت') || t.contains('payment link')) {
      final amount = m.amount ?? _pendingAmount(c) ?? 2950000;
      _later(1500, () => store.setTyping(c, true));
      _later(3200, () {
        store.receive(
          c,
          Message(id: Seed.id('m'), sender: Sender.customer, kind: MsgKind.receipt, text: 'رسید واریز', textEn: 'Transfer receipt', at: DateTime.now(), amount: amount),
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

  int? _pendingAmount(Conversation c) {
    final p = store.ordersOf(c.customerId).where((o) => o.status == OrderStatus.pending);
    return p.isEmpty ? null : p.first.total;
  }
}

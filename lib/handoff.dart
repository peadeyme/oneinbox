import 'dart:async';

import 'app_state.dart';
import 'background.dart';
import 'data.dart';
import 'server.dart';
import 'store/publish.dart';
import 'team.dart';

/// What happens to a chat that's waiting for a person: after the shop's wait time,
/// tell someone, hand it to an operator and, if the shop wants, send the customer a
/// short «someone will answer soon». Each step is done once for the whole shop
/// (the server decides which device does it), never twice to the same customer.
class Handoff {
  Handoff._();
  static final I = Handoff._();

  AppState? _store;
  Timer? _sweep;

  /// Waiting stretches already handled on this device (chat|first unanswered message).
  final _done = <String>{};

  void start(AppState store) {
    _store = store;
    _sweep?.cancel();
    var n = 0;
    _sweep = Timer.periodic(const Duration(seconds: 20), (_) {
      check();
      // orders placed on the shop's site, every minute
      if (++n % 3 == 0) unawaited(StorePublisher.pullOrders(store));
    });
  }

  void stop() {
    _sweep?.cancel();
    _sweep = null;
    _done.clear();
  }

  /// A new customer message: check again once the assistant has had its turn.
  void soon() => Timer(const Duration(milliseconds: 2400), check);

  /// The first customer message nobody has answered yet (the start of this wait).
  static Message? waitingSince(Conversation c) {
    Message? first;
    for (var i = c.messages.length - 1; i >= 0; i--) {
      final m = c.messages[i];
      if (m.sender == Sender.system || m.service) continue;
      if (m.mine) break;
      if (m.sender == Sender.customer) first = m;
    }
    return first;
  }

  final _reminded = <String>{};

  /// Reminders that came due: a notification, and the message ready in the chat's box.
  void _dueReminders(AppState store) {
    final now = DateTime.now();
    for (final c in store.conversations) {
      final at = c.followUp;
      if (at == null || at.isAfter(now) || now.difference(at).inHours >= 12) continue;
      final key = '${c.id}|${at.millisecondsSinceEpoch}';
      if (!_reminded.add(key)) continue;
      final note = store.followNotes[c.id];
      if (note != null && note.isNotEmpty) store.aiDrafts[c.id] = note;
      final fa = store.isFa;
      final who = store.customer(c.customerId).show(fa);
      unawaited(Notifier.show(
        store.locked ? 'Inzo' : (fa ? 'یادآوری پیگیری' : 'Follow-up reminder'),
        store.locked || store.settings.hidePreviews ? (fa ? 'وقت یه پیگیریه' : 'A follow-up is due') : (fa ? 'وقت پیام به $who${note == null ? '' : ' · متنش آماده‌ست'}' : 'Time to message $who${note == null ? '' : ' · the text is ready'}'),
      ));
    }
  }

  void check() {
    final store = _store;
    if (store == null || store.account == null) return;
    _dueReminders(store);
    final s = store.settings;
    if (s.personal) return;
    final now = DateTime.now();
    for (final c in store.conversations) {
      if (!store.needsYou(c) || !c.isPrivate || c.personal) continue;
      final since = waitingSince(c);
      if (since == null) continue;
      // only fresh waits (an old chat opened again isn't a new wait)
      final waited = now.difference(since.at);
      if (waited.inHours >= 12) continue;
      if (waited.inSeconds < s.handoffWait * 60 + (s.handoffWait == 0 ? 2 : 0)) continue;
      final key = '${c.id}|${since.id}';
      if (!_done.add(key)) continue;
      unawaited(_handle(store, c, key));
    }
  }

  Future<void> _handle(AppState store, Conversation c, String key) async {
    final s = store.settings;
    final team = store.team;

    // 1) hand it to an operator (the owner's choice: in turn, or whoever has the fewest)
    if (s.autoAssign != 'off' && c.assignee == null && team != null && team.hasPeople) {
      final who = pickOperator(store, c, s.autoAssign);
      if (who != null && await _claim('a|$key')) {
        store.assign(c, who);
        store.addSystemNote(c, 'گفتگو خودکار به ${team.nameOf(who, true)} سپرده شد', 'Handed to ${team.nameOf(who, false)} automatically');
      }
    }

    // 2) tell the people who should know
    final mine = c.assignee != null && c.assignee == store.myId;
    final owner = team == null || team.isOwner;
    final tell = mine || (s.waitNotify == 'team' && store.can(Perm.reply)) || (s.waitNotify == 'owner' && owner);
    if (tell && s.handoffWait > 0 && s.localNotifs && !c.muted) {
      final name = store.customer(c.customerId).show(store.isFa);
      final mins = s.handoffWait;
      unawaited(Notifier.show(
        store.locked ? 'Inzo' : (store.isFa ? 'مشتری منتظره' : 'A customer is waiting'),
        store.locked || s.hidePreviews
            ? (store.isFa ? 'یه مشتری منتظر جوابه' : 'A customer is waiting for an answer')
            : (store.isFa ? '$name ${faDigits('$mins')} دقیقه‌ست منتظر جوابه' : '$name has waited $mins min for an answer'),
      ));
    }

    // 3) a short «we'll answer soon» to the customer (once per wait, from one device)
    if (s.interimOn && s.interimMsg.trim().isNotEmpty && store.hub.adapterFor(c.channel).isLive) {
      if (await _claim('i|$key') && store.needsYou(c) && store.tgAutoOk(c, true)) {
        store.sendAuto(c, s.interimMsg.trim());
      }
    }
  }

  /// Whoever should take the chat: active members who can reply (not the owner).
  /// «round»: spread chats evenly by the chat itself, so every device picks the same person;
  /// «least»: the one with the fewest open chats right now.
  static String? pickOperator(AppState store, Conversation c, String how) {
    final team = store.team;
    if (team == null) return null;
    final people = team.active.where((m) => m.perms.contains(Perm.reply) || m.role == 'admin').map((m) => m.id).toList()..sort();
    if (people.isEmpty) return null;
    if (how == 'least') {
      int open(String id) => store.conversations.where((x) => x.assignee == id && store.needsYou(x)).length;
      people.sort((a, b) {
        final d = open(a) - open(b);
        return d != 0 ? d : a.compareTo(b);
      });
      return people.first;
    }
    var h = 0;
    for (final u in c.id.codeUnits) {
      h = (h * 31 + u) & 0x7fffffff;
    }
    return people[h % people.length];
  }

  /// Only one device of the shop does a step. Without a server (offline test build) it's this one.
  static Future<bool> _claim(String k) async {
    if (!Server.hasSession) return true;
    try {
      final j = await Server.call('POST', '/team/claim', body: {'k': k});
      return j['won'] == true;
    } catch (_) {
      return false;
    }
  }

  static String waitLabel(int m, bool fa) => m == 0 ? (fa ? 'همون لحظه' : 'Right away') : (fa ? '${faDigits('$m')} دقیقه' : '$m min');
}

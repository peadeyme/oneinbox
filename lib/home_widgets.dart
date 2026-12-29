import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai/sales_agent.dart';
import 'app_state.dart';
import 'assistant/companion.dart';
import 'books.dart';
import 'data.dart';
import 'screens/chat_screen.dart';
import 'screens/receipt_review_screen.dart';

/// K2 (17-12): what Inzo's home-screen and lock-screen widgets show (iOS WidgetKit +
/// Android app widgets; native parts in tool/ios/widgets and tool/android/widgets).
/// The app writes one small JSON whenever its chats or orders change; the widgets read it.
/// A receipt confirmed on the widget is kept there («ثبت شد») and done here the moment
/// Inzo runs again: order → paid, the customer is told (as from the receipts screen).
class HomeWidgets {
  HomeWidgets._();
  static final I = HomeWidgets._();

  static const group = 'group.com.peadey.inzo';
  static bool get _here => Platform.isIOS || Platform.isAndroid;

  AppState? _store;
  Timer? _soon;
  String _last = '';
  String _key = '';

  Future<void> start(AppState store) async {
    if (!_here) return;
    _store = store;
    try {
      if (Platform.isIOS) await HomeWidget.setAppGroupId(group);
    } catch (_) {}
    try {
      final p = await SharedPreferences.getInstance();
      _key = p.getString('widget_key') ?? '';
      if (_key.isEmpty) {
        final r = Random.secure();
        _key = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
        await p.setString('widget_key', _key);
      }
    } catch (_) {}
    store.addListener(_changed);
    await applyConfirms();
    _changed();
  }

  /// The tap came from Inzo's own widget.
  bool isOurs(Uri u) => _key.isNotEmpty && u.queryParameters['k'] == _key;

  void _changed() {
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 3), () => unawaited(push()));
  }

  /// The numbers and the rows, written for the widgets (only when something changed).
  Future<void> push() async {
    final store = _store;
    if (store == null) return;
    final fa = store.isFa;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final waiting = <(Conversation, Message)>[];
    for (final c in store.sortedConversations) {
      if (!store.needsYou(c)) continue;
      final m = c.messages.lastWhere((x) => !x.service && x.sender == Sender.customer, orElse: () => c.messages.last);
      waiting.add((c, m));
    }
    waiting.sort((a, b) => a.$2.at.compareTo(b.$2.at)); // oldest first
    // personal: the widget keeps only who's waiting
    final biz = !store.settings.personal;
    final orders = !biz ? <Order>[] : store.orders.where((o) => o.status != OrderStatus.canceled && !o.createdAt.isBefore(today)).toList();
    final receipts = !biz ? <Order>[] : store.orders.where((o) => o.status == OrderStatus.pending && o.receiptAt != null).toList()..sort((a, b) => a.receiptAt!.compareTo(b.receiptAt!));
    final low = !biz ? <String>[] : store.products.where((p) => p.active && p.stock.isNotEmpty && p.totalStock <= 2).map((p) => p.name).take(3).toList();
    String preview(Message m) => switch (m.kind) {
          MsgKind.photo => fa ? '📷 عکس' : '📷 Photo',
          MsgKind.voice => fa ? '🎤 ویس' : '🎤 Voice',
          MsgKind.video => fa ? '🎬 ویدیو' : '🎬 Video',
          _ => m.text,
        };
    final data = {
      'fa': fa,
      // the widget's own key: a web page that opens inzo://assistant doesn't know it
      'k': _key,
      'at': now.millisecondsSinceEpoch,
      'waiting': waiting.length,
      'oldestMin': waiting.isEmpty ? 0 : now.difference(waiting.first.$2.at).inMinutes,
      'people': [
        for (final (c, m) in waiting.take(3))
          {
            'id': c.id,
            'name': store.customer(c.customerId).show(fa),
            'text': preview(m),
            'ch': c.channel.name,
            'min': now.difference(m.at).inMinutes,
          },
      ],
      'sales': !biz ? 0 : Books.sold(store.orders, today),
      'orders': orders.length,
      'receipts': [
        for (final o in receipts.take(2))
          {
            'id': o.id,
            'name': store.customer(o.customerId).show(fa),
            'amount': o.receiptAmount > 0 ? o.receiptAmount : o.due,
          },
      ],
      'receiptsAll': receipts.length,
      'toShip': !biz ? 0 : store.orders.where((o) => o.status == OrderStatus.paid).length,
      'low': low,
      'personal': !biz,
    };
    final s = jsonEncode(data);
    if (s == _last) return;
    _last = s;
    try {
      await HomeWidget.saveWidgetData<String>('inzo', s);
      for (final n in const ['InzoWaiting', 'InzoAssistant', 'InzoToday']) {
        await HomeWidget.updateWidget(iOSName: n, qualifiedAndroidName: 'com.peadey.inzo.${n}Widget');
      }
      // Android has the three-people list as its own widget (iOS: the medium size of InzoWaiting)
      if (Platform.isAndroid) await HomeWidget.updateWidget(qualifiedAndroidName: 'com.peadey.inzo.InzoListWidget');
    } catch (_) {}
  }

  /// Receipts confirmed on the widget while Inzo wasn't running: done now.
  Future<void> applyConfirms() async {
    final store = _store;
    if (store == null) return;
    try {
      if (store.settings.personal) return; // they wait for the shop to come back
      final raw = await HomeWidget.getWidgetData<String>('pendingConfirms');
      if (raw == null || raw.isEmpty) return;
      await HomeWidget.saveWidgetData<String>('pendingConfirms', '');
      for (final id in raw.split(',').where((x) => x.isNotEmpty).toSet()) {
        final o = store.orders.where((x) => x.id == id && x.status == OrderStatus.pending).firstOrNull;
        if (o == null) continue;
        if (o.byAi) {
          SalesAgent.confirm(store, o);
        } else {
          store.setOrderStatus(o, OrderStatus.paid);
        }
      }
      _last = '';
      _changed();
    } catch (_) {}
  }
}

/// A tap on a widget: a person's chat, the assistant (listening), the list of who's waiting,
/// or the receipts screen.
void openFromWidget(BuildContext ctx, AppState store, Uri uri) {
  final nav = Navigator.of(ctx);
  switch (uri.host) {
    case 'chat':
      final id = uri.pathSegments.isNotEmpty ? Uri.decodeComponent(uri.pathSegments.first) : '';
      if (store.conversation(id) != null) {
        nav.popUntil((r) => r.isFirst);
        nav.push(CupertinoPageRoute<void>(builder: (_) => ChatScreen(conversationId: id)));
      }
    case 'assistant':
      if (Companion.I.on) return;
      if (HomeWidgets.I.isOurs(uri)) {
        unawaited(Companion.I.start(ctx));
        return;
      }
      // the microphone never opens because of a link: ask first
      showCupertinoDialog<bool>(
        context: ctx,
        builder: (d) => CupertinoAlertDialog(
          title: Text(store.isFa ? 'دستیار روشن بشه؟' : 'Turn the assistant on?'),
          content: Text(store.isFa ? 'یه لینک خواست دستیار اینزو رو باز کنه؛ دستیار به میکروفون گوش می‌ده.' : 'A link asked to open Inzo’s assistant, which listens to the microphone.'),
          actions: [
            CupertinoDialogAction(child: Text(store.isFa ? 'نه' : 'No'), onPressed: () => Navigator.of(d).pop(false)),
            CupertinoDialogAction(isDefaultAction: true, child: Text(store.isFa ? 'روشن کن' : 'Turn on'), onPressed: () => Navigator.of(d).pop(true)),
          ],
        ),
      ).then((ok) {
        if (ok == true && ctx.mounted) unawaited(Companion.I.start(ctx));
      });
    case 'waiting':
      nav.popUntil((r) => r.isFirst);
    case 'receipts':
      nav.popUntil((r) => r.isFirst);
      if (store.settings.personal) return;
      nav.push(CupertinoPageRoute<void>(builder: (_) => const ReceiptReviewScreen()));
  }
}

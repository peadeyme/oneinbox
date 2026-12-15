import 'dart:async';
import 'dart:io';

import 'package:inzo_native/inzo_native.dart';

import 'ai/sales_agent.dart';
import 'app_state.dart';
import 'background.dart';
import 'data.dart';
import 'media.dart';
import 'media/text_scan.dart';
import 'team.dart';

/// A customer with an unpaid order sends a photo: read it on the phone, and if it
/// looks like a bank receipt (an amount or a tracking number), say so in the chat
/// and offer to register it. Nothing leaves the device; nothing is registered by itself.
class ReceiptWatch {
  ReceiptWatch._();

  /// Photo message id → what was read and for which order.
  static final hints = <String, (ReceiptInfo, String)>{};
  static final _looked = <String>{};

  /// The order this customer still has to pay (newest first, last 14 days).
  static Order? unpaidOf(AppState store, String customerId) {
    final now = DateTime.now();
    final l = store.ordersOf(customerId).where((o) => o.status == OrderStatus.pending && now.difference(o.createdAt).inDays < 14).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return l.firstOrNull;
  }

  /// Called for a customer's new photo (and for recent ones when a chat opens).
  static Future<void> look(AppState store, Conversation c, Message m) async {
    if (m.kind != MsgKind.photo || m.sender != Sender.customer || !InzoNative.canScanText) return;
    if (!_looked.add(m.id) || DateTime.now().difference(m.at).inDays >= 3) return;
    final order = unpaidOf(store, c.customerId);
    if (order == null) return;
    // the photo may still be downloading
    String? path;
    for (var i = 0; i < 30; i++) {
      final p = m.localPath == null ? null : Media.resolve(m.localPath!);
      if (p != null && File(p).existsSync()) {
        path = p;
        break;
      }
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    if (path == null) {
      _looked.remove(m.id);
      return;
    }
    final lines = await InzoNative.recognizeText(path);
    if (lines == null) return;
    final info = parseReceipt(lines);
    if (info.isEmpty) return;
    hints[m.id] = (info, order.id);
    // the smart seller's order: it tells the customer it waits for you (never marks it paid)
    if (order.byAi) SalesAgent.gotReceipt(store, c, m, order, info);
    final fa = store.isFa;
    final amount = info.amount == null ? '' : (fa ? ' · ${faDigits(_money(info.amount!))} تومان' : ' · ${_money(info.amount!)} T');
    store.addSystemNote(c, '🧾 این عکس شبیه رسید پرداخته$amount (سفارش #${faDigits('${order.number}')})',
        '🧾 This photo looks like a payment receipt$amount (order #${order.number})');
    if (store.can(Perm.receipts) && store.settings.localNotifs && (!store.appActive || store.openChatId != c.id)) {
      unawaited(Notifier.show(
        store.locked ? 'Inzo' : (fa ? 'رسید پرداخت رسید' : 'A payment receipt came in'),
        store.locked || store.settings.hidePreviews ? (fa ? 'یه رسید تازه' : 'A new receipt') : '${store.customer(c.customerId).show(fa)}$amount',
      ));
    }
  }

  static String _money(int n) {
    final s = '$n';
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }
}

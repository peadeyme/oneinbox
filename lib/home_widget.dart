import 'dart:async';
import 'dart:io';

import 'package:inzo_native/inzo_native.dart';

import 'app_state.dart';
import 'data.dart';

/// Keeps the home-screen widget (Android) up to date: today's sales, chats waiting for
/// you and money still owed — a few seconds after things change, never more often.
class HomeWidgetSync {
  static Timer? _t;
  static String _last = '';

  static void soon(AppState s) {
    if (!Platform.isAndroid) return;
    _t?.cancel();
    _t = Timer(const Duration(seconds: 4), () => _push(s));
  }

  static Future<void> _push(AppState s) async {
    if (s.account == null || s.settings.personal) return;
    final fa = s.isFa;
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final sales = s.orders.where((o) => o.status != OrderStatus.canceled && o.status != OrderStatus.pending && !o.createdAt.isBefore(today)).fold<int>(0, (a, o) => a + o.total);
    final owed = s.orders.where((o) => o.status == OrderStatus.pending).fold<int>(0, (a, o) => a + o.total);
    final waiting = s.conversations.where(s.needsYou).length;
    String m(int v) => v == 0 ? num2(0, fa) : moneyShort(v, fa).replaceAll(fa ? ' تومان' : ' Toman', '');
    final data = [
      fa ? 'اینزو — امروز' : 'Inzo — today',
      m(sales),
      num2(waiting, fa),
      m(owed),
      fa ? 'فروش امروز' : 'Sold today',
      fa ? 'منتظر جواب' : 'Waiting',
      fa ? 'پرداخت‌نشده' : 'Unpaid',
    ];
    final key = data.join('|');
    if (key == _last) return;
    _last = key;
    await InzoNative.updateWidget(title: data[0], sales: data[1], waiting: data[2], owed: data[3], l1: data[4], l2: data[5], l3: data[6]);
  }
}

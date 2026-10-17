import 'package:flutter/material.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';
import 'customers_screen.dart';
import 'inbox_screen.dart';
import 'orders_screen.dart';
import 'settings_screen.dart';

/// Main app with the four bottom tabs.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final tabs = [
      (Icons.chat_bubble_rounded, Icons.chat_bubble_outline_rounded, context.tr('صندوق', 'Inbox')),
      (Icons.people_alt_rounded, Icons.people_alt_outlined, context.tr('مشتری‌ها', 'Customers')),
      (Icons.receipt_long_rounded, Icons.receipt_long_outlined, context.tr('سفارش‌ها', 'Orders')),
      (Icons.tune_rounded, Icons.tune_rounded, context.tr('تنظیمات', 'Settings')),
    ];
    final unread = store.unreadTotal;
    return Scaffold(
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        switchInCurve: kEase,
        child: KeyedSubtree(
          key: ValueKey(store.lang),
          child: IndexedStack(
            index: _tab,
            children: const [InboxScreen(), CustomersScreen(), OrdersScreen(), SettingsScreen()],
          ),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: C.line))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                for (var i = 0; i < tabs.length; i++)
                  Tap(
                    onTap: () => setState(() => _tab = i),
                    label: tabs[i].$3,
                    child: SizedBox(
                      width: 76,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Stack(clipBehavior: Clip.none, children: [
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            child: Icon(
                              i == _tab ? tabs[i].$1 : tabs[i].$2,
                              key: ValueKey(i == _tab),
                              size: 24,
                              color: i == _tab ? C.accent : C.sub,
                            ),
                          ),
                          if (i == 0 && unread > 0)
                            PositionedDirectional(
                              top: -5,
                              end: -10,
                              child: Container(
                                constraints: const BoxConstraints(minWidth: 18),
                                height: 18,
                                padding: const EdgeInsets.symmetric(horizontal: 5),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE5484D),
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(color: Colors.white, width: 2),
                                ),
                                child: Text(num2(unread, fa),
                                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800, height: 1.1)),
                              ),
                            ),
                        ]),
                        const SizedBox(height: 3),
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: TextStyle(
                            fontFamily: 'Vazirmatn',
                            fontSize: 11.5,
                            fontWeight: i == _tab ? FontWeight.w800 : FontWeight.w600,
                            color: i == _tab ? C.accent : C.sub,
                          ),
                          child: Text(tabs[i].$3),
                        ),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

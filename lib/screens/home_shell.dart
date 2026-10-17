import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../theme.dart';
import 'customers_screen.dart';
import 'inbox_screen.dart';
import 'orders_screen.dart';
import 'settings_screen.dart';

/// Main app with the four tabs and a floating glass tab bar.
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
    return Scaffold(
      extendBody: true,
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
      bottomNavigationBar: GlassTabBar(
        index: _tab,
        onChanged: (i) {
          if (i == _tab) return;
          HapticFeedback.selectionClick();
          setState(() => _tab = i);
        },
        items: [
          GlassTabItem(Icons.chat_bubble_rounded, Icons.chat_bubble_outline_rounded, context.tr('صندوق', 'Inbox'), badge: store.unreadTotal),
          GlassTabItem(Icons.people_alt_rounded, Icons.people_alt_outlined, context.tr('مشتری‌ها', 'Customers')),
          GlassTabItem(Icons.receipt_long_rounded, Icons.receipt_long_outlined, context.tr('سفارش‌ها', 'Orders')),
          GlassTabItem(Icons.settings_rounded, Icons.settings_outlined, context.tr('تنظیمات', 'Settings')),
        ],
      ),
    );
  }
}

class GlassTabItem {
  const GlassTabItem(this.active, this.idle, this.label, {this.badge = 0});

  final IconData active;
  final IconData idle;
  final String label;
  final int badge;
}

/// Floating, frosted-glass tab bar with a bubble that slides to the selected tab.
class GlassTabBar extends StatelessWidget {
  const GlassTabBar({super.key, required this.index, required this.items, required this.onChanged});

  final int index;
  final List<GlassTabItem> items;
  final ValueChanged<int> onChanged;

  /// Height the pages should keep free at the bottom.
  static const double reserved = 96;

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final n = items.length;
    final x = n == 1 ? 0.0 : -1 + 2 * index / (n - 1);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
        child: Container(
          height: 64,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            boxShadow: const [BoxShadow(color: Color(0x1F17171C), blurRadius: 30, offset: Offset(0, 10))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: const Color(0xC7FFFFFF),
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: const Color(0x99FFFFFF), width: 1),
                ),
                child: Stack(children: [
                  // Sliding selection bubble.
                  AnimatedAlign(
                    duration: const Duration(milliseconds: 380),
                    curve: const Cubic(0.3, 1.25, 0.4, 1),
                    alignment: AlignmentDirectional(x, 0),
                    child: FractionallySizedBox(
                      widthFactor: 1 / n,
                      heightFactor: 1,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0x1F4F3BD8),
                          borderRadius: BorderRadius.circular(27),
                        ),
                      ),
                    ),
                  ),
                  Row(children: [
                    for (var i = 0; i < n; i++)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: i == index,
                          label: items[i].label,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => onChanged(i),
                            child: _TabButton(item: items[i], selected: i == index, fa: fa),
                          ),
                        ),
                      ),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({required this.item, required this.selected, required this.fa});

  final GlassTabItem item;
  final bool selected;
  final bool fa;

  @override
  Widget build(BuildContext context) {
    final color = selected ? C.accent : const Color(0xFF55555F);
    return Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      Stack(clipBehavior: Clip.none, children: [
        AnimatedScale(
          scale: selected ? 1.08 : 1,
          duration: const Duration(milliseconds: 300),
          curve: kEase,
          child: Icon(selected ? item.active : item.idle, size: 23, color: color),
        ),
        if (item.badge > 0)
          PositionedDirectional(
            top: -4,
            end: -11,
            child: Container(
              constraints: const BoxConstraints(minWidth: 17),
              height: 17,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFE5484D),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: Text(num2(item.badge, fa), style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w700, height: 1.1)),
            ),
          ),
      ]),
      const SizedBox(height: 2),
      Text(item.label, maxLines: 1, style: TextStyle(fontSize: 10.5, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: color)),
    ]);
  }
}

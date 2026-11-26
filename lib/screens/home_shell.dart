import 'dart:io' show Platform;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_screen.dart';
import 'studio_screen.dart';
import 'contacts_screen.dart';
import 'inbox_screen.dart';
import 'settings_screen.dart';
import 'splash_screen.dart';
import 'support_screen.dart';

/// Main app with the four tabs and a floating glass tab bar.
class HomeShell extends StatefulWidget {
  HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  ValueNotifier<int>? _tick;
  DateTime? _lastBack;

  /// Android back button on the main screen: first go to Chats, then
  /// "press again to exit" (a small hint), like other Android apps.
  void _onBack() {
    if (_tab != 0) {
      HapticFeedback.selectionClick();
      setState(() => _tab = 0);
      return;
    }
    final now = DateTime.now();
    if (_lastBack != null && now.difference(_lastBack!) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBack = now;
    showHint(context, context.tr('برای خروج دوباره بزنید', 'Press back again to exit'));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _tick = context.store.serverTick..addListener(_serverNote);
      _serverNote();
    });
  }

  @override
  void dispose() {
    _tick?.removeListener(_serverNote);
    super.dispose();
  }

  /// A notice or new message from the Inzo team (admin panel).
  void _serverNote() {
    if (mounted && ModalRoute.of(context)?.isCurrent == true) maybeShowServerNote(context);
  }
  final _seen = <int>{0};

  /// Tabs are built the first time they are opened (and then kept).
  List<Widget> _pages() => [
        InboxScreen(),
        _seen.contains(1) ? const ContactsScreen() : SizedBox(),
        _seen.contains(2) ? StudioScreen() : SizedBox(),
        _seen.contains(3) ? SettingsScreen() : SizedBox(),
      ];

  /// Wide windows (Windows / iPad / desktop): side rail + list + open chat.
  Widget _desktop(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final items = [
      (Icons.chat_bubble_rounded, Icons.chat_bubble_outline_rounded, context.tr('گفتگوها', 'Chats')),
      (Icons.people_alt_rounded, Icons.people_alt_outlined, context.tr('مخاطبین', 'Contacts')),
      (Icons.auto_awesome_rounded, Icons.auto_awesome_outlined, context.tr('استودیو', 'Studio')),
      (Icons.settings_rounded, Icons.settings_outlined, context.tr('تنظیمات', 'Settings')),
    ];
    final pages = _pages();
    final chatId = store.desktopChatId;
    final chatExists = chatId != null && store.conversation(chatId) != null;

    return Scaffold(
      body: Row(children: [
        // Navigation rail
        Container(
          width: 84,
          decoration: BoxDecoration(color: C.group, border: BorderDirectional(end: BorderSide(color: C.line))),
          child: SafeArea(
            child: Column(children: [
              SizedBox(height: 14),
              InzoMark(size: 38),
              SizedBox(height: 22),
              for (var i = 0; i < items.length; i++)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 4),
                  child: Tap(
                    onTap: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      setState(() {
                        _tab = i;
                        _seen.add(i);
                      });
                    },
                    label: items[i].$3,
                    child: AnimatedContainer(
                      duration: Duration(milliseconds: 200),
                      width: 64,
                      padding: EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(color: _tab == i ? C.accentSoft : Colors.transparent, borderRadius: BorderRadius.circular(16)),
                      child: Column(children: [
                        Stack(clipBehavior: Clip.none, children: [
                          Icon(_tab == i ? items[i].$1 : items[i].$2, color: _tab == i ? C.accent : C.sub2, size: 24),
                          if (i == 0 && store.unreadTotal > 0)
                            PositionedDirectional(
                              top: -5,
                              end: -10,
                              child: Container(
                                padding: EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: squircle(color: C.red, radius: 9),
                                child: AutoText(badgeText(store.unreadTotal, fa), style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
                              ),
                            ),
                        ]),
                        SizedBox(height: 4),
                        AutoText(items[i].$3, style: TextStyle(fontSize: 11.5, color: _tab == i ? C.accent : C.sub2, fontWeight: _tab == i ? FontWeight.w700 : FontWeight.w500)),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ),
        if (_tab == 0) ...[
          SizedBox(width: 380, child: pages[0]),
          Container(width: 1, color: C.line),
          Expanded(
            child: chatExists
                ? ChatScreen(key: ValueKey(chatId), conversationId: chatId, embedded: true)
                : Container(
                    color: C.group,
                    child: Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        InzoMark(size: 64),
                        SizedBox(height: 12),
                        AutoText(context.tr('یه گفتگو رو از لیست انتخاب کن', 'Pick a conversation from the list'), style: TextStyle(fontSize: 15, color: C.sub)),
                      ]),
                    ),
                  ),
          ),
        ] else
          Expanded(child: IndexedStack(index: _tab, children: pages)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    if (MediaQuery.sizeOf(context).width >= 900) return _desktop(context);
    return PopScope(
      canPop: !Platform.isAndroid,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: _mobile(context, store),
    );
  }

  Widget _mobile(BuildContext context, AppState store) {
    return Scaffold(
      extendBody: true,
      body: AnimatedSwitcher(
        duration: Duration(milliseconds: 300),
        switchInCurve: kEase,
        child: KeyedSubtree(
          key: ValueKey(store.lang),
          child: IndexedStack(
            index: _tab,
            children: _pages(),
          ),
        ),
      ),
      bottomNavigationBar: GlassTabBar(
        index: _tab,
        onChanged: (i) {
          if (i == _tab) return;
          HapticFeedback.selectionClick();
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() {
            _tab = i;
            _seen.add(i);
          });
        },
        items: [
          GlassTabItem(Icons.chat_bubble_rounded, Icons.chat_bubble_outline_rounded, context.tr('گفتگوها', 'Chats'), badge: store.unreadTotal),
          GlassTabItem(Icons.people_alt_rounded, Icons.people_alt_outlined, context.tr('مخاطبین', 'Contacts')),
          GlassTabItem(Icons.auto_awesome_rounded, Icons.auto_awesome_outlined, context.tr('استودیو', 'Studio')),
          GlassTabItem(Icons.settings_rounded, Icons.settings_outlined, context.tr('تنظیمات', 'Settings')),
        ],
      ),
    );
  }
}

class GlassTabItem {
  GlassTabItem(this.active, this.idle, this.label, {this.badge = 0});

  final IconData active;
  final IconData idle;
  final String label;
  final int badge;
}

/// Floating, frosted-glass tab bar with a bubble that slides to the selected tab.
class GlassTabBar extends StatelessWidget {
  GlassTabBar({super.key, required this.index, required this.items, required this.onChanged});

  final int index;
  final List<GlassTabItem> items;
  final ValueChanged<int> onChanged;

  /// Height the pages should keep free at the bottom.
  static const double reserved = 112;

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final n = items.length;
    final x = n == 1 ? 0.0 : -1 + 2 * index / (n - 1);
    return SafeArea(
      top: false,
      minimum: EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: EdgeInsets.fromLTRB(28, 0, 28, 4),
        child: Container(
          height: 56,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            boxShadow: [BoxShadow(color: Color(C.dark ? 0x66000000 : 0x1A17171C), blurRadius: 28, offset: Offset(0, 10))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              // frosted glass: the list stays visible, blurred, behind the bar
              filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
              child: Container(
                padding: EdgeInsets.all(4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: C.glassBorder, width: 0.8),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [C.glassTop, C.glass],
                  ),
                ),
                child: Stack(children: [
                  // Sliding selection bubble.
                  AnimatedAlign(
                    duration: Duration(milliseconds: 380),
                    curve: Cubic(0.3, 1.25, 0.4, 1),
                    alignment: AlignmentDirectional(x, 0),
                    child: FractionallySizedBox(
                      widthFactor: 1 / n,
                      heightFactor: 1,
                      child: Container(
                        decoration: BoxDecoration(
                          color: C.dark ? Colors.white.withAlpha(22) : Colors.black.withAlpha(12),
                          borderRadius: BorderRadius.circular(24),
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
  _TabButton({required this.item, required this.selected, required this.fa});

  final GlassTabItem item;
  final bool selected;
  final bool fa;

  @override
  Widget build(BuildContext context) {
    final color = selected ? C.ink : C.sub2;
    return Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      Stack(clipBehavior: Clip.none, children: [
        AnimatedScale(
          scale: selected ? 1.08 : 1,
          duration: Duration(milliseconds: 300),
          curve: kEase,
          child: Icon(selected ? item.active : item.idle, size: 21, color: color),
        ),
        if (item.badge > 0)
          PositionedDirectional(
            top: -5,
            start: 13,
            child: UnreadBadge(count: item.badge, size: 15, ring: C.card, color: C.red),
          ),
      ]),
      SizedBox(height: 1),
      AutoText(item.label, maxLines: 1, style: TextStyle(fontSize: 10, fontWeight: selected ? FontWeight.w600 : FontWeight.w500, color: color, letterSpacing: -0.1)),
    ]);
  }
}

/// The real unread total on badges (no "999+").
String badgeText(int n, bool fa) => countText(n, fa);

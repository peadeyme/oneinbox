import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../assistant/voice_assistant.dart';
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

  static const _slotOf = [2, 0, 1, 3]; // page → place in the bar
  static const _pageAt = [1, 2, 0, 3]; // place in the bar → page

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
      // fixed order in every language, left → right: Contacts · Studio · Chats · Settings
      // (pages: 0 Chats, 1 Contacts, 2 Studio, 3 Settings)
      bottomNavigationBar: Directionality(
        textDirection: TextDirection.ltr,
        child: GlassTabBar(
          index: _slotOf[_tab],
          // hold the bar: the assistant (listens while you hold, answers when you let go)
          onHold: (at) => VoiceAssistant.open(context, origin: at, hold: true),
          onHoldEnd: VoiceAssistant.release,
          onChanged: (slot) {
            final i = _pageAt[slot];
            if (i == _tab) return;
            HapticFeedback.selectionClick();
            FocusManager.instance.primaryFocus?.unfocus();
            setState(() {
              _tab = i;
              _seen.add(i);
            });
          },
          items: [
            GlassTabItem(Icons.people_alt_rounded, Icons.people_alt_outlined, context.tr('مخاطبین', 'Contacts')),
            GlassTabItem(Icons.auto_awesome_rounded, Icons.auto_awesome_outlined, context.tr('استودیو', 'Studio')),
            GlassTabItem(Icons.chat_bubble_rounded, Icons.chat_bubble_outline_rounded, context.tr('گفتگوها', 'Chats'), badge: store.unreadTotal),
            GlassTabItem(Icons.settings_rounded, Icons.settings_outlined, context.tr('تنظیمات', 'Settings')),
          ],
        ),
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

/// Floating "liquid glass" tab bar (iOS 26 style): the list shows through,
/// blurred and a little more colourful; a glass drop slides (and stretches while
/// it moves) to the selected tab, and you can slide your finger along the bar.
class GlassTabBar extends StatefulWidget {
  GlassTabBar({super.key, required this.index, required this.items, required this.onChanged, this.onHold, this.onHoldEnd});

  final int index;
  final List<GlassTabItem> items;
  final ValueChanged<int> onChanged;

  /// Holding the bar (the assistant): where the finger is, and when it lets go.
  final ValueChanged<Offset>? onHold;
  final VoidCallback? onHoldEnd;

  /// Height the pages should keep free at the bottom.
  static const double reserved = 104;

  @override
  State<GlassTabBar> createState() => _GlassTabBarState();
}

class _GlassTabBarState extends State<GlassTabBar> with SingleTickerProviderStateMixin {
  late final AnimationController _pos = AnimationController.unbounded(vsync: this, value: widget.index.toDouble());
  double? _drag;
  bool _pressed = false;

  @override
  void didUpdateWidget(GlassTabBar old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index && _drag == null) _springTo(widget.index.toDouble());
  }

  void _springTo(double target) {
    final sim = SpringSimulation(const SpringDescription(mass: 1, stiffness: 420, damping: 30), _pos.value, target, _pos.velocity);
    _pos.animateWith(sim);
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  int _slotAt(double dx, double width, bool rtl) {
    final n = widget.items.length;
    var i = (dx / (width / n)).floor().clamp(0, n - 1);
    if (rtl) i = n - 1 - i;
    return i;
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final n = widget.items.length;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(26, 0, 26, 2),
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          final slot = (w - 8) / n;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapCancel: () => setState(() => _pressed = false),
            onTapUp: (d) {
              setState(() => _pressed = false);
              widget.onChanged(_slotAt(d.localPosition.dx, w, rtl));
            },
            onLongPressStart: widget.onHold == null
                ? null
                : (d) {
                    setState(() => _pressed = false);
                    widget.onHold!(d.globalPosition);
                  },
            onLongPressEnd: widget.onHoldEnd == null ? null : (_) => widget.onHoldEnd!(),
            onLongPressCancel: widget.onHoldEnd,
            onHorizontalDragStart: (d) => setState(() {
              _pressed = true;
              _drag = _pos.value;
            }),
            onHorizontalDragUpdate: (d) {
              final step = (rtl ? -d.delta.dx : d.delta.dx) / slot;
              _drag = ((_drag ?? _pos.value) + step).clamp(-0.15, n - 0.85);
              _pos.value = _drag!;
              final i = _drag!.round().clamp(0, n - 1);
              if (i != widget.index) widget.onChanged(i);
            },
            onHorizontalDragEnd: (_) {
              setState(() {
                _pressed = false;
                _drag = null;
              });
              _springTo(widget.index.toDouble());
            },
            child: AnimatedScale(
              scale: _pressed ? 1.035 : 1,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutBack,
              child: LiquidGlass(
                height: 58,
                radius: 29,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Stack(children: [
                    // the glass drop under the selected tab
                    AnimatedBuilder(
                      animation: _pos,
                      builder: (context, _) {
                        final v = _pos.value.clamp(-0.2, n - 0.8);
                        final speed = _pos.isAnimating || _drag != null ? (_pos.velocity.abs() / 12).clamp(0.0, 0.35) : 0.0;
                        final width = slot * (1 + speed);
                        final left = v * slot - (width - slot) / 2;
                        return PositionedDirectional(
                          start: left,
                          top: 0,
                          bottom: 0,
                          width: width,
                          child: Transform.scale(
                            scaleY: 1 - speed * 0.25,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(25),
                                color: C.dark ? Colors.white.withAlpha(_pressed ? 40 : 26) : Colors.black.withAlpha(_pressed ? 20 : 13),
                                border: Border.all(color: Colors.white.withAlpha(C.dark ? 30 : 140), width: 0.6),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    Row(children: [
                      for (var i = 0; i < n; i++)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: i == widget.index,
                            label: widget.items[i].label,
                            child: _TabButton(item: widget.items[i], selected: i == widget.index, fa: fa),
                          ),
                        ),
                    ]),
                  ]),
                ),
              ),
            ),
          );
        }),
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
    final color = selected ? C.accent : C.ink.withAlpha(C.dark ? 200 : 190);
    return Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      Stack(clipBehavior: Clip.none, children: [
        AnimatedScale(
          scale: selected ? 1.06 : 1,
          duration: const Duration(milliseconds: 300),
          curve: kEase,
          child: Icon(selected ? item.active : item.idle, size: 22, color: color),
        ),
        if (item.badge > 0)
          PositionedDirectional(
            top: -4,
            start: 14,
            child: _TabBadge(count: item.badge),
          ),
      ]),
      const SizedBox(height: 2),
      AutoText(item.label, maxLines: 1, style: TextStyle(fontSize: 10, fontWeight: selected ? FontWeight.w600 : FontWeight.w500, color: color, letterSpacing: -0.1)),
    ]);
  }
}

/// Small red counter on a tab icon (narrow, like iOS).
class _TabBadge extends StatelessWidget {
  const _TabBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final text = countText(count, context.isFa);
    return Container(
      height: 16,
      constraints: const BoxConstraints(minWidth: 16),
      padding: EdgeInsets.symmetric(horizontal: text.length > 1 ? 4 : 0),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(8)),
      child: Text(text,
          textDirection: TextDirection.ltr,
          style: const TextStyle(color: Colors.white, fontSize: 9.5, height: 1.1, fontWeight: FontWeight.w700, letterSpacing: -0.3, fontFeatures: [FontFeature.tabularFigures()])),
    );
  }
}

/// The real unread total on badges (no "999+").
String badgeText(int n, bool fa) => countText(n, fa);

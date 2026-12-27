import 'dart:math' as math;
import '../assistant/pointer.dart';
import '../assistant/prefs.dart';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import '../ui/tab_icons.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../ops.dart';
import '../assistant/voice_assistant.dart';
import '../distribution.dart';
import 'account_screen.dart';
import 'assistant_screen.dart';
import 'job_pages.dart';
import '../theme.dart';
import '../widgets.dart';
import '../ui/glass.dart';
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

  /// Width of the chat list next to the open chat (drag the line between them).
  double _listW = 380;
  static const _kListW = 'desk.listW';

  bool get _isDesktop => Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  /// Telegram Desktop's keys: Ctrl+L lock, Ctrl+F search, Esc close the chat,
  /// Alt+↑/↓ or Ctrl+(Shift+)Tab previous / next chat, Ctrl+Shift+↑/↓ previous / next tab.
  bool _keys(KeyEvent e) {
    if (e is! KeyDownEvent || !mounted) return false;
    final store = context.store;
    final k = HardwareKeyboard.instance;
    final ctrl = k.isControlPressed || k.isMetaPressed;
    final key = e.logicalKey;
    if (ctrl && key == LogicalKeyboardKey.keyL) {
      if (store.settings.appLock) {
        store.lockNow();
      } else {
        toast(context, context.tr('اول از تنظیمات ← حریم خصوصی و امنیت، کد قفل بذار', 'Set a passcode first in Settings → Privacy and security'));
      }
      return true;
    }
    // the rest only on the chats tab, with nothing open over it
    if (_tab != 0 || ModalRoute.of(context)?.isCurrent != true) return false;
    if (ctrl && key == LogicalKeyboardKey.keyF) {
      store.desk('search');
      return true;
    }
    if (key == LogicalKeyboardKey.escape && store.desktopChatId != null) {
      if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) FocusManager.instance.primaryFocus?.unfocus();
      store.closeDesktopChat();
      return true;
    }
    final down = key == LogicalKeyboardKey.arrowDown, up = key == LogicalKeyboardKey.arrowUp;
    if (ctrl && k.isShiftPressed && (down || up)) {
      store.desk(down ? 'tab+1' : 'tab-1');
      return true;
    }
    if ((k.isAltPressed && (down || up)) || (ctrl && key == LogicalKeyboardKey.tab)) {
      final next = key == LogicalKeyboardKey.tab ? !k.isShiftPressed : down;
      store.desk(next ? 'chat+1' : 'chat-1');
      return true;
    }
    return false;
  }
  ValueNotifier<int>? _tick;
  DateTime? _lastBack;

  /// Android back button on the main screen: first go to Chats, then
  /// "press again to exit" (a small hint), like other Android apps.
  void _onBack() {
    if (_tab != 0) {
      HapticFeedback.selectionClick();
      setState(() => _tab = 0);
      Companion.I.setHomeTab(0);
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
    // hold the logo or the bottom bar: the assistant's chat, keyboard up
    Companion.openAssistant = () {
      final nav = Companion.nav?.currentState;
      if (nav != null) AssistantScreen.open(nav);
    };
    registerJobPages();
    AsstPrefs.load();
    // the assistant can switch tabs («برو تنظیمات»)
    Companion.goTab = (where) {
      final i = const {'chats': 0, 'contacts': 1, 'studio': 2, 'settings': 3}[where];
      if (i == null || !mounted) return;
      setState(() {
        _tab = i;
        Companion.I.setHomeTab(_tab);
        _seen.add(i);
      });
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _tick = context.store.serverTick..addListener(_serverNote);
      _serverNote();
    });
    if (_isDesktop) {
      HardwareKeyboard.instance.addHandler(_keys);
      SharedPreferences.getInstance().then((p) {
        final w = p.getDouble(_kListW);
        if (w != null && mounted) setState(() => _listW = w);
      });
    }
  }

  @override
  void dispose() {
    _tick?.removeListener(_serverNote);
    if (_isDesktop) HardwareKeyboard.instance.removeHandler(_keys);
    super.dispose();
  }

  /// A notice or new message from the Inzo team (admin panel).
  void _serverNote() {
    if (mounted && ModalRoute.of(context)?.isCurrent == true) maybeShowServerNote(context);
    // once per start: what's new since the last version, or (rarely) the satisfaction question
    if (!_opsDone && mounted && context.store.account != null) {
      _opsDone = true;
      Future<void>.delayed(const Duration(seconds: 3), () {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) Ops.afterStart(context);
      });
    }
  }
  bool _opsDone = false;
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
    final waiting = store.conversations.where(store.needsYou).length;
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
                        Companion.I.setHomeTab(_tab);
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
                          if (i == 0 && waiting > 0)
                            PositionedDirectional(
                              top: -5,
                              end: -10,
                              child: Container(
                                padding: EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: squircle(color: const Color(0xFFB86E00), radius: 9),
                                child: AutoText(badgeText(waiting, fa), style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                              ),
                            ),
                        ]),
                        SizedBox(height: 4),
                        AutoText(items[i].$3, style: TextStyle(fontSize: 12, color: _tab == i ? C.accent : C.sub2, fontWeight: _tab == i ? FontWeight.w700 : FontWeight.w500)),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ),
        if (_tab == 0) ...[
          SizedBox(width: _listW, child: pages[0]),
          // drag to make the list wider or narrower (kept for next time)
          MouseRegion(
            cursor: SystemMouseCursors.resizeColumn,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragUpdate: (d) {
                final rtl = Directionality.of(context) == TextDirection.rtl;
                setState(() => _listW = (_listW + (rtl ? -d.delta.dx : d.delta.dx)).clamp(300.0, 620.0));
              },
              onHorizontalDragEnd: (_) => SharedPreferences.getInstance().then((p) => p.setDouble(_kListW, _listW)),
              child: SizedBox(width: 7, child: Center(child: Container(width: 1, color: C.line))),
            ),
          ),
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
          // C31/C32 (19-12): on a wide window the other pages sit in a readable column (not
          // 1300 px rows), and what they open stays in this area — the side bar stays in sight
          Expanded(
            child: ColoredBox(
              color: C.bg,
              child: IndexedStack(index: _tab, children: [
                const SizedBox(),
                for (var i = 1; i < 4; i++)
                  _seen.contains(i)
                      ? Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 860),
                            child: _DeskPane(navKey: _deskKeys[i]!, page: switch (i) { 1 => const ContactsScreen(), 2 => StudioScreen(), _ => SettingsScreen() }),
                          ),
                        )
                      : const SizedBox(),
              ]),
            ),
          ),
      ]),
    );
  }

  final _deskKeys = {for (var i = 1; i < 4; i++) i: GlobalKey<NavigatorState>()};

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    // nobody signed in: the Inzo account comes first, before any app or data
    if (Backend.live && store.account == null) return const SignInScreen(gate: true);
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
        duration: Duration(milliseconds: 320),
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
          // C42 (20-12): four tabs only — no assistant tab or middle circle
          // hold the bar: the assistant turns on (the logo at the top becomes its dot)
          // hold the bar: the floating assistant turns on and the pointer rises from your finger
          onHold: (at) {
            HapticFeedback.mediumImpact();
            if (!Companion.I.on) Companion.I.start(context, from: at);
          },
          onChanged: (slot) {
            final i = _pageAt[slot];
            if (i == _tab) return;
            HapticFeedback.selectionClick();
            FocusManager.instance.primaryFocus?.unfocus();
            setState(() {
              _tab = i;
              Companion.I.setHomeTab(_tab);
              _seen.add(i);
            });
          },
          items: [
            GlassTabItem(Icons.people_alt_rounded, Icons.people_alt_outlined, context.tr('مخاطبین', 'Contacts'), target: 'home:contacts',
                draw: (c, _) => TabIcons.svg(TabIcons.contacts, c, 26)),
            GlassTabItem(Icons.auto_awesome_rounded, Icons.auto_awesome_outlined, context.tr('استودیو', 'Studio'), target: 'home:studio',
                draw: (c, _) => TabIcons.svg(TabIcons.studio, c, 26)),
            GlassTabItem(Icons.chat_bubble_rounded, Icons.chat_bubble_outline_rounded, context.tr('گفتگوها', 'Chats'), badge: store.sortedConversations.where(store.needsYou).length, target: 'home:chats',
                draw: (c, _) => TabIcons.svg(TabIcons.chats, c, 26)),
            GlassTabItem(Icons.settings_rounded, Icons.settings_outlined, context.tr('تنظیمات', 'Settings'), target: 'home:settings',
                draw: (c, sel) => !store.settings.personal
                    ? ShopTabAvatar(photo: store.settings.shopLogo, name: store.settings.shopTitle, selected: sel, accent: C.accent)
                    : store.settings.myName.trim().isEmpty
                        ? Icon(Icons.account_circle_rounded, color: c, size: 27)
                        : ShopTabAvatar(photo: '', name: store.settings.myName, selected: sel, accent: C.accent)),
          ],
        ),
      ),
    );
  }
}

class GlassTabItem {
  GlassTabItem(this.active, this.idle, this.label, {this.badge = 0, this.target, this.draw});

  /// C42: draws the icon itself (filled SVG / the shop's photo) in the given colour.
  final Widget Function(Color color, bool selected)? draw;

  /// The name the assistant's pointer knows it by ('home:chats'…).
  final String? target;

  final IconData active;
  final IconData idle;
  final String label;
  final int badge;
}

/// Floating "liquid glass" tab bar (iOS 26 style): the list shows through,
/// blurred and a little more colourful; a glass drop slides (and stretches while
/// it moves) to the selected tab, and you can slide your finger along the bar.
class GlassTabBar extends StatefulWidget {
  GlassTabBar({super.key, required this.index, required this.items, required this.onChanged, this.onHold, this.onHoldEnd, this.center});

  /// C17 (19-12): the raised round button in the middle (the assistant), between the tabs.
  final Widget? center;
  static const double centerGap = 76;

  final int index;
  final List<GlassTabItem> items;
  final ValueChanged<int> onChanged;

  /// Holding the bar (the assistant): where the finger is, and when it lets go.
  final ValueChanged<Offset>? onHold;
  final VoidCallback? onHoldEnd;

  /// Height the pages should keep free at the bottom.
  static const double reserved = 104; // C42 (20-12): taller Telegram-like bar, no middle button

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

  /// C17 (19-12): every tab the same width (icon + name fill the cell); with a [center] button,
  /// a gap in the middle for it.
  double get _gap => widget.center == null ? 0 : GlassTabBar.centerGap;
  double _slotW(double inner) => (inner - _gap) / widget.items.length;
  double _xOf(int i, double inner) => i * _slotW(inner) + (widget.center != null && i >= widget.items.length / 2 ? _gap : 0);

  int _slotAt(double dx, double width, bool rtl) {
    final n = widget.items.length;
    final inner = width - 10;
    final x = (rtl ? width - dx : dx) - 5;
    for (var i = n - 1; i >= 0; i--) {
      if (x >= _xOf(i, inner)) {
        // a tap in the middle gap (around the button) keeps the tab
        if (x > _xOf(i, inner) + _slotW(inner) && widget.center != null) return widget.index;
        return i;
      }
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final n = widget.items.length;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // the list fades out under the bar (nothing peeks out at its sides)
    // the bar is glass: the list shows (bent) through it
    return Stack(clipBehavior: Clip.none, children: [
      SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 2),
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
              scale: _pressed ? 1.03 : 1,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutBack,
              child: GlassBox(
                radius: 35,
                bend: GlassBend.clear,
                child: Container(
                height: 68,
                padding: const EdgeInsets.all(5),
                child: AnimatedBuilder(
                  animation: _pos,
                  builder: (context, _) {
                    final v = _pos.value.clamp(0.0, n - 1.0);
                    final inner = w - 10;
                    final sw = _slotW(inner);
                    // the tinted pill fills the selected cell, sliding between cells
                    final lo = v.floor().clamp(0, n - 1), hi = v.ceil().clamp(0, n - 1);
                    final f = v - lo;
                    // E8 (21-12): the pill stretches while it travels and settles back (Telegram)
                    final stretch = sw * 0.45 * math.sin(math.pi * f);
                    final start = _xOf(lo, inner) * (1 - f) + _xOf(hi, inner) * f - stretch / 2;
                    final pillW = sw + stretch;
                    return Stack(children: [
                      PositionedDirectional(
                        start: start,
                        top: 0,
                        bottom: 0,
                        width: pillW,
                        child: DecoratedBox(
                          // C42 (20-12): Telegram-like neutral pill; the selected icon + name go purple
                          decoration: BoxDecoration(color: (C.dark ? Colors.white : const Color(0xFF767680)).withAlpha(C.dark ? 30 : 36), borderRadius: BorderRadius.circular(30)),
                        ),
                      ),
                      // F33 (22-12): the row filled only its own height at the top of the bar
                      Positioned.fill(child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                        for (var i = 0; i < n; i++) ...[
                          if (widget.center != null && i == (n / 2).ceil()) SizedBox(width: _gap),
                          SizedBox(
                            width: sw,
                            child: Semantics(
                              button: true,
                              selected: i == widget.index,
                              label: widget.items[i].label,
                              child: AsstTarget(
                                id: widget.items[i].target ?? 'home:$i',
                                child: _TabButton(item: widget.items[i], selected: i == widget.index, open: (1 - (i - v).abs()).clamp(0.0, 1.0), fa: fa),
                              ),
                            ),
                          ),
                        ],
                      ])),
                    ]);
                  },
                ),
              ),
              ),
            ),
          );
        }),
      ),
      ),
      if (widget.center != null)
        Positioned(
          left: 0,
          right: 0,
          bottom: MediaQuery.paddingOf(context).bottom.clamp(8.0, 60.0) + 2 + 60 - 46,
          child: Center(child: widget.center!),
        ),
    ]);
  }
}

class _TabButton extends StatelessWidget {
  _TabButton({required this.item, required this.selected, required this.open, required this.fa});

  final GlassTabItem item;
  final bool selected;

  /// 0..1: how open this tab is (its name shows as it opens).
  final double open;
  final bool fa;

  @override
  Widget build(BuildContext context) {
    final color = Color.lerp(C.ink, C.accent, open)!;
    // 0.75 (19-12): every tab says its name (icons alone were guesswork)
    // C17/C12 (19-12): icon 21, name 12 semibold — and on a small phone / large text the name
    // shrinks to fit instead of being cut
    return Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
      Stack(clipBehavior: Clip.none, children: [
        // E8: a small springy bounce when a tab gets selected
        TweenAnimationBuilder<double>(
          key: ValueKey('tb-${item.label}-$selected'),
          tween: Tween(begin: selected ? 0.72 : 1, end: 1),
          duration: Duration(milliseconds: selected ? 520 : 1),
          curve: Curves.elasticOut,
          builder: (_, s, c) => Transform.scale(scale: s, child: c),
          child: item.draw?.call(color, selected) ?? Icon(selected ? item.active : item.idle, size: 24, color: color),
        ),
        if (item.badge > 0)
          PositionedDirectional(
            top: -5,
            start: 16,
            child: _TabBadge(count: item.badge),
          ),
      ]),
      const SizedBox(height: 2),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.15,
            child: AutoText(item.label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w600, color: color, letterSpacing: -0.1)),
          ),
        ),
      ),
    ]);
  }
}

/// Small red counter on a tab icon (narrow, like iOS).
class _TabBadge extends StatelessWidget {
  const _TabBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final text = count > 99 ? (context.isFa ? '۹۹+' : '99+') : countText(count, context.isFa);
    return Container(
      height: 18,
      constraints: const BoxConstraints(minWidth: 18),
      padding: EdgeInsets.symmetric(horizontal: text.length > 1 ? 5 : 0),
      alignment: Alignment.center,
      // 0.75: the customers waiting for you (orange), not every unread message (red «۹۹+»)
      decoration: BoxDecoration(color: const Color(0xFFB86E00), borderRadius: BorderRadius.circular(9)),
      child: Text(text,
          textDirection: TextDirection.ltr,
          style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.1, fontWeight: FontWeight.w700, letterSpacing: -0.3, fontFeatures: [FontFeature.tabularFigures()])),
    );
  }
}

/// The real unread total on badges (no "999+").
String badgeText(int n, bool fa) => countText(n, fa);

/// C32: a page on a wide window with its own navigator — what it opens stays beside the side bar.
class _DeskPane extends StatelessWidget {
  const _DeskPane({required this.navKey, required this.page});
  final GlobalKey<NavigatorState> navKey;
  final Widget page;

  @override
  Widget build(BuildContext context) => Navigator(
        key: navKey,
        onGenerateRoute: (_) => PageRouteBuilder<void>(pageBuilder: (_, __, ___) => page, transitionDuration: Duration.zero),
      );
}

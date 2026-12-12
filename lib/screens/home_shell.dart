import '../assistant/pointer.dart';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../ops.dart';
import '../assistant/voice_assistant.dart';
import '../distribution.dart';
import 'account_screen.dart';
import 'assistant_screen.dart';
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
          Expanded(child: IndexedStack(index: _tab, children: pages)),
      ]),
    );
  }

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
            GlassTabItem(Icons.people_alt_rounded, Icons.people_alt_outlined, context.tr('مخاطبین', 'Contacts'), target: 'home:contacts'),
            GlassTabItem(Icons.auto_awesome_rounded, Icons.auto_awesome_outlined, context.tr('استودیو', 'Studio'), target: 'home:studio'),
            GlassTabItem(Icons.chat_bubble_rounded, Icons.chat_bubble_outline_rounded, context.tr('گفتگوها', 'Chats'), badge: store.unreadTotal, target: 'home:chats'),
            GlassTabItem(Icons.settings_rounded, Icons.settings_outlined, context.tr('تنظیمات', 'Settings'), target: 'home:settings'),
          ],
        ),
      ),
    );
  }
}

class GlassTabItem {
  GlassTabItem(this.active, this.idle, this.label, {this.badge = 0, this.target});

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

  /// How wide each tab is when [v] is the (sliding) selection: the open tab
  /// grows to make room for its name, the others are just icons.
  List<double> _weights(double v) => [for (var i = 0; i < widget.items.length; i++) 1 + 0.95 * (1 - (i - v).abs()).clamp(0.0, 1.0)];

  int _slotAt(double dx, double width, bool rtl) {
    final n = widget.items.length;
    final ws = _weights(widget.index.toDouble());
    final total = ws.fold<double>(0, (a, b) => a + b);
    final x = rtl ? width - dx : dx;
    var acc = 0.0;
    for (var i = 0; i < n; i++) {
      acc += ws[i] / total * width;
      if (x < acc) return i;
    }
    return n - 1;
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final n = widget.items.length;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // the list fades out under the bar (nothing peeks out at its sides)
    return Stack(clipBehavior: Clip.none, children: [
      Positioned(
        left: 0,
        right: 0,
        top: -34,
        bottom: 0,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [C.canvas.withAlpha(0), C.canvas.withAlpha(235), C.canvas], stops: const [0, 0.55, 1]),
            ),
          ),
        ),
      ),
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
              child: Container(
                height: 60,
                decoration: BoxDecoration(
                  color: C.dark ? const Color(0xF21C1B22) : const Color(0xF5FFFFFF),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: C.dark ? const Color(0x14FFFFFF) : const Color(0x1215151C)),
                  boxShadow: [
                    BoxShadow(color: Color(C.dark ? 0x73000000 : 0x1F15151C), blurRadius: 28, offset: const Offset(0, 10)),
                    BoxShadow(color: Color(C.dark ? 0x33000000 : 0x0F15151C), blurRadius: 2, offset: const Offset(0, 1)),
                  ],
                ),
                padding: const EdgeInsets.all(5),
                child: AnimatedBuilder(
                  animation: _pos,
                  builder: (context, _) {
                    final v = _pos.value.clamp(0.0, n - 1.0);
                    final ws = _weights(v);
                    final total = ws.fold<double>(0, (a, b) => a + b);
                    final inner = w - 10;
                    final widths = [for (final x in ws) x / total * inner];
                    // the tinted pill: from the tab on the left of v to the one on its right
                    final lo = v.floor().clamp(0, n - 1), hi = v.ceil().clamp(0, n - 1);
                    final f = v - lo;
                    var start = 0.0;
                    for (var i = 0; i < lo; i++) {
                      start += widths[i];
                    }
                    start += f * widths[lo];
                    final pillW = widths[lo] * (1 - f) + widths[hi] * f;
                    return Stack(children: [
                      PositionedDirectional(
                        start: start,
                        top: 0,
                        bottom: 0,
                        width: pillW,
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(25)),
                        ),
                      ),
                      Row(children: [
                        for (var i = 0; i < n; i++)
                          SizedBox(
                            width: widths[i],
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
                      ]),
                    ]);
                  },
                ),
              ),
            ),
          );
        }),
      ),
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
    final color = Color.lerp(C.ink.withAlpha(C.dark ? 190 : 175), C.accent, open)!;
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      Stack(clipBehavior: Clip.none, children: [
        Icon(selected ? item.active : item.idle, size: 22, color: color),
        if (item.badge > 0)
          PositionedDirectional(
            top: -6,
            start: 13,
            child: _TabBadge(count: item.badge),
          ),
      ]),
      if (open > 0.05)
        Flexible(
          child: ClipRect(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: open,
              child: Opacity(
                opacity: ((open - 0.35) / 0.65).clamp(0.0, 1.0),
                child: Padding(
                  padding: EdgeInsetsDirectional.only(start: item.badge > 0 ? 12 : 7),
                  child: AutoText(item.label, maxLines: 1, softWrap: false, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color, letterSpacing: -0.2)),
                ),
              ),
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

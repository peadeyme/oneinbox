import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../channels/telegram.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';

/// Pick any Telegram chat one by one (a PV, Saved Messages, one group or channel),
/// on top of the chat kinds already chosen, and pin the ones that matter.
class TgChatPicker extends StatefulWidget {
  const TgChatPicker({super.key});

  @override
  State<TgChatPicker> createState() => _TgChatPickerState();
}

class _TgChatPickerState extends State<TgChatPicker> {
  late final AppState _store = AppScope.read(context);
  late final Set<int> _picked = {..._store.settings.tgPicked};
  late final Set<int> _pins = {..._store.settings.tgPins};
  String _q = '';
  String _kind = 'all';
  List<(int, String, String)> _chats = [];
  TelegramAdapter? _tg;

  @override
  void initState() {
    super.initState();
    final a = _store.hub.adapterFor(Channel.tg);
    if (a is TelegramAdapter) {
      _tg = a;
      _chats = a.allChats();
    }
  }

  bool _changed() {
    final s = _store.settings;
    return _picked.length != s.tgPicked.length ||
        !_picked.containsAll(s.tgPicked) ||
        _pins.length != s.tgPins.length ||
        !_pins.containsAll(s.tgPins);
  }

  void _save() {
    HapticFeedback.mediumImpact();
    _store.updateSettings((x) {
      x.tgPicked = _picked.toList();
      x.tgPins = _pins.toList();
    });
    for (final c in _store.conversations) {
      if (!c.id.startsWith('tg:')) continue;
      final id = int.tryParse(c.id.substring(3));
      if (id != null) c.pinned = _pins.contains(id);
    }
    _store.telegramResync();
    Navigator.pop(context);
  }

  void _toggle(int id, bool already) {
    HapticFeedback.selectionClick();
    setState(() {
      if (already) {
        // comes in anyway (by kind): the checkbox only pins / unpins
        _pins.contains(id) ? _pins.remove(id) : _pins.add(id);
        return;
      }
      if (_picked.contains(id)) {
        _picked.remove(id);
        _pins.remove(id);
      } else {
        _picked.add(id);
      }
    });
  }

  String _title((int, String, String) c, bool fa) => c.$3 == 'saved' ? (fa ? 'پیام‌های ذخیره‌شده' : 'Saved Messages') : (c.$2.isEmpty ? 'Telegram' : c.$2);

  String _kindLabel(String k, bool fa) => switch (k) {
        'saved' => fa ? 'یادداشت‌های خودت' : 'Your notes',
        'private' => fa ? 'پیوی' : 'Private chat',
        'bot' => fa ? 'ربات' : 'Bot',
        'group' => fa ? 'گروه' : 'Group',
        _ => fa ? 'کانال' : 'Channel',
      };

  IconData _kindIcon(String k) => switch (k) {
        'saved' => Icons.bookmark_rounded,
        'private' => Icons.person_rounded,
        'bot' => Icons.smart_toy_rounded,
        'group' => Icons.groups_rounded,
        _ => Icons.campaign_rounded,
      };

  /// Small round photo (Telegram's, once downloaded) or the first letter.
  Widget _avatar((int, String, String) c, bool fa, {double size = 44}) {
    final saved = c.$3 == 'saved';
    String? path;
    final photo = ((TelegramService.I.chats[c.$1]?['photo'] as Map?)?['small'] as Map?)?['local'] as Map?;
    if (photo != null && photo['is_downloading_completed'] == true) path = photo['path']?.toString();
    path ??= _store.conversation('tg:${c.$1}') == null ? null : _store.customer(_store.conversation('tg:${c.$1}')!.customerId).photoPath;
    final palette = [const Color(0xFFFF8A65), const Color(0xFF4DB6AC), const Color(0xFF7986CB), const Color(0xFFBA68C8), const Color(0xFF4FC3F7), const Color(0xFFFFB74D), const Color(0xFF81C784)];
    final color = saved ? C.tgBlue : palette[c.$1.abs() % palette.length];
    Widget inner;
    if (!saved && path != null && path.isNotEmpty && File(path).existsSync()) {
      inner = Image.file(File(path), width: size, height: size, fit: BoxFit.cover, cacheWidth: (size * 3).round());
    } else {
      final t = _title(c, fa);
      inner = Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withAlpha(200), color]),
        ),
        alignment: Alignment.center,
        child: saved
            ? Icon(Icons.bookmark_rounded, color: Colors.white, size: size * 0.48)
            : Text(t.characters.isEmpty ? '?' : t.characters.first.toUpperCase(), style: TextStyle(color: Colors.white, fontSize: size * 0.4, fontWeight: FontWeight.w700, height: 1.1)),
      );
    }
    return ClipOval(child: SizedBox(width: size, height: size, child: inner));
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final tg = _tg;
    final q = _q.trim().toLowerCase();
    final list = _chats.where((c) {
      if (_kind != 'all') {
        if (_kind == 'private' && c.$3 != 'private' && c.$3 != 'saved') return false;
        if (_kind != 'private' && c.$3 != _kind) return false;
      }
      return q.isEmpty || _title(c, fa).toLowerCase().contains(q);
    }).toList();
    final selected = _chats.where((c) => _picked.contains(c.$1)).toList();

    return Scaffold(
      backgroundColor: C.bg,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          BackHeader(
            title: fa ? 'افزودن گفتگو' : 'Add chats',
            trailing: Tap(
              onTap: _changed() ? _save : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                child: AutoText(fa ? 'تمام' : 'Done', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _changed() ? C.accent : C.sub3)),
              ),
            ),
          ),
          // chosen ones, like Telegram's "add members" strip
          AnimatedSize(
            duration: Motion.d(260),
            curve: Curves.easeOutCubic,
            child: selected.isEmpty
                ? const SizedBox(width: double.infinity)
                : SizedBox(
                    height: 86,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        for (final c in selected)
                          Tap(
                            key: ValueKey('sel${c.$1}'),
                            onTap: () => _toggle(c.$1, false),
                            child: Appear(
                              child: SizedBox(
                                width: 66,
                                child: Column(children: [
                                  const SizedBox(height: 6),
                                  Stack(clipBehavior: Clip.none, children: [
                                    _avatar(c, fa, size: 48),
                                    PositionedDirectional(
                                      end: -2,
                                      top: -2,
                                      child: Container(
                                        width: 19,
                                        height: 19,
                                        decoration: BoxDecoration(color: C.sub, shape: BoxShape.circle, border: Border.all(color: C.bg, width: 2)),
                                        child: const Icon(Icons.close_rounded, size: 11, color: Colors.white),
                                      ),
                                    ),
                                  ]),
                                  const SizedBox(height: 5),
                                  AutoText(_title(c, fa), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: C.text2)),
                                ]),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: squircle(color: C.field, radius: 12),
              child: Row(children: [
                Icon(Icons.search_rounded, size: 20, color: C.sub),
                const SizedBox(width: 8),
                Expanded(
                  child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
                    onChanged: (v) => setState(() => _q = v),
                    style: TextStyle(fontSize: 15, color: C.ink),
                    decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf(fa ? 'جستجوی گفتگو' : 'Search chats'), hintStyle: TextStyle(color: C.sub, fontSize: 15)),
                  )),
                ),
              ]),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final k in const ['all', 'private', 'group', 'channel', 'bot'])
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Tap(
                      scale: 0.95,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _kind = k);
                      },
                      child: AnimatedContainer(
                        duration: Motion.d(200),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: _kind == k ? C.accent : C.chip, borderRadius: BorderRadius.circular(20)),
                        child: AutoText(
                          switch (k) {
                            'all' => fa ? 'همه' : 'All',
                            'private' => fa ? 'پیوی' : 'Private',
                            'group' => fa ? 'گروه' : 'Groups',
                            'channel' => fa ? 'کانال' : 'Channels',
                            _ => fa ? 'ربات' : 'Bots',
                          },
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _kind == k ? Colors.white : C.text2),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: tg == null || !tg.isLive
                ? EmptyState(
                    icon: Icons.send_rounded,
                    title: fa ? 'تلگرام وصل نیست' : 'Telegram isn’t connected',
                    body: fa ? 'اول تلگرام رو وصل کن تا گفتگوهات اینجا بیان.' : 'Connect Telegram first to see your chats here.',
                  )
                : list.isEmpty
                    ? EmptyState(icon: Icons.search_off_rounded, title: fa ? 'چیزی پیدا نشد' : 'Nothing found', body: fa ? 'اسم دیگه‌ای رو امتحان کن.' : 'Try another name.')
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 40),
                        itemCount: list.length,
                        itemBuilder: (context, i) {
                          final c = list[i];
                          final already = tg.wantedByKind(c.$1);
                          final on = already || _picked.contains(c.$1);
                          final pinned = _pins.contains(c.$1);
                          return Tap(
                            scale: 0.99,
                            onTap: () => _toggle(c.$1, already),
                            child: Container(
                              color: Colors.transparent,
                              padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
                              child: Row(children: [
                                _avatar(c, fa),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    AutoText(_title(c, fa), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink)),
                                    const SizedBox(height: 2),
                                    Row(children: [
                                      Icon(_kindIcon(c.$3), size: 13, color: C.sub),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: AutoText(
                                          already ? '${_kindLabel(c.$3, fa)} · ${fa ? 'از قبل تو Inzo' : 'already in Inzo'}' : _kindLabel(c.$3, fa),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 13, color: C.sub),
                                        ),
                                      ),
                                    ]),
                                  ]),
                                ),
                                // pin (only for chats that come into Inzo)
                                AnimatedOpacity(
                                  opacity: on ? 1 : 0,
                                  duration: Motion.d(160),
                                  child: IgnorePointer(
                                    ignoring: !on,
                                    child: Tap(
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        setState(() => pinned ? _pins.remove(c.$1) : _pins.add(c.$1));
                                      },
                                      label: fa ? 'پین' : 'Pin',
                                      child: Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: AnimatedSwitcher(
                                          duration: Motion.d(200),
                                          transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w),
                                          child: Icon(
                                            pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                                            key: ValueKey(pinned),
                                            size: 21,
                                            color: pinned ? C.accent : C.sub3,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                // round check like Telegram's
                                AnimatedContainer(
                                  duration: Motion.d(200),
                                  curve: kEase,
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: on ? (already ? C.sub3 : C.accent) : Colors.transparent,
                                    border: Border.all(color: on ? (already ? C.sub3 : C.accent) : C.sub3, width: 1.8),
                                  ),
                                  child: AnimatedScale(
                                    scale: on ? 1 : 0,
                                    duration: Motion.d(260),
                                    curve: Curves.easeOutBack,
                                    child: const Icon(Icons.check_rounded, size: 16, color: Colors.white),
                                  ),
                                ),
                              ]),
                            ),
                          );
                        },
                      ),
          ),
        ]),
      ),
    );
  }
}

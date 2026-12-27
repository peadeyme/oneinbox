import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'distribution.dart';
import 'server.dart';
import 'settings_kit.dart';
import 'theme.dart';
import 'widgets.dart';

/// 0.47: what the admin panel's new pages learn from the app — counts only, never
/// message text — plus the panel's what's new, help, satisfaction question and banner.
class Ops {
  static final _queue = <Map<String, dynamic>>[];
  static Timer? _flush;

  /// One count: [n] voice engine (stt), model download (stt_dl), decode speed (stt_speed),
  /// setup step done (setup), a feature used (use), personal ⇄ business (mode).
  static void event(String n, {String k = '', String v = '', int num = 0}) {
    if (Backend.mock) return;
    _queue.add({'n': n, 'k': k, 'v': v, 'num': num});
    if (_queue.length > 200) _queue.removeRange(0, _queue.length - 200);
    _flush ??= Timer(const Duration(seconds: 20), send);
  }

  /// Sends what's waiting (also when the app goes to the background).
  static Future<void> send() async {
    _flush?.cancel();
    _flush = null;
    if (_queue.isEmpty) return;
    final batch = List<Map<String, dynamic>>.from(_queue.take(50));
    try {
      await Server.call('POST', '/events', body: {'events': batch}, auth: Server.hasSession);
      _queue.removeRange(0, batch.length);
      if (_queue.isNotEmpty) _flush = Timer(const Duration(seconds: 3), send);
    } catch (_) {
      // offline: try again later (kept in memory only)
      _flush = Timer(const Duration(minutes: 2), send);
    }
  }

  /// Once per thing per device (setup steps): true the first time.
  static Future<bool> once(String key) async {
    final p = await SharedPreferences.getInstance();
    if (p.getBool('ops.once.$key') == true) return false;
    await p.setBool('ops.once.$key', true);
    return true;
  }

  static Future<void> setupDone(String step) async {
    if (await once('setup.$step')) event('setup', k: step);
  }

  /// After start (home screen): what's new since the last version, then — rarely — the
  /// satisfaction question.
  static Future<void> afterStart(BuildContext context) async {
    if (Backend.mock || !Server.hasSession) return;
    final p = await SharedPreferences.getInstance();
    final last = p.getString('ops.lastVersion');
    if (last != AppInfo.version) {
      await p.setString('ops.lastVersion', AppInfo.version);
      p.setInt('ops.firstSeen', p.getInt('ops.firstSeen') ?? DateTime.now().millisecondsSinceEpoch);
      if (last != null && context.mounted) {
        try {
          final j = await Server.call('GET', '/whatsnew?from=${Uri.encodeQueryComponent(last)}');
          final list = [for (final x in (j['list'] as List? ?? const [])) if (x is Map) Map<String, dynamic>.from(x)];
          if (list.isNotEmpty && context.mounted) await _whatsNew(context, list);
        } catch (_) {}
        return; // one sheet per start is enough
      }
    }
    if (!context.mounted) return;
    await _maybeNps(context, p);
  }

  static Future<void> _maybeNps(BuildContext context, SharedPreferences p) async {
    final every = AppScope.read(context).npsDays;
    if (every <= 0) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final first = p.getInt('ops.firstSeen') ?? now;
    if (p.getInt('ops.firstSeen') == null) p.setInt('ops.firstSeen', now);
    // not in the first two weeks, and then once every [every] days
    if (now - first < 14 * 86400000) return;
    final asked = p.getInt('ops.npsAt') ?? 0;
    if (now - asked < every * 86400000) return;
    await p.setInt('ops.npsAt', now);
    if (context.mounted) await _nps(context);
  }

  static Future<void> _whatsNew(BuildContext context, List<Map<String, dynamic>> list) => showCupertinoModalPopup<void>(
        context: context,
        builder: (ctx) => _Sheet(
          title: ctx.tr('چه خبر؟', 'What’s new'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            for (final w in list) ...[
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: squircle(color: C.accentSoft, radius: 8),
                  child: Text('${w['version']}', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.accent)),
                ),
                const SizedBox(width: 8),
                Expanded(child: AutoText('${w['title']}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: C.ink))),
              ]),
              const SizedBox(height: 6),
              for (final line in '${w['body']}'.split('\n').where((l) => l.trim().isNotEmpty))
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(padding: const EdgeInsets.only(top: 7), child: Container(width: 5, height: 5, decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle))),
                    const SizedBox(width: 8),
                    Expanded(child: AutoText(line.trim().replaceFirst(RegExp(r'^[-•*]\s*'), ''), style: TextStyle(fontSize: 14, height: 1.6, color: C.ink))),
                  ]),
                ),
              const SizedBox(height: 12),
            ],
            PrimaryButton(label: ctx.tr('عالیه', 'Great'), onTap: () => Navigator.of(ctx).pop()),
          ]),
        ),
      );

  static Future<void> _nps(BuildContext context) async {
    int? score;
    final note = TextEditingController();
    final sent = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => _Sheet(
          title: ctx.tr('یه سؤال کوتاه', 'A quick question'),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText(ctx.store.settings.personal ? ctx.tr('چقدر احتمال داره اینزو رو به دوستات پیشنهاد کنی؟', 'How likely are you to recommend Inzo to a friend?') : ctx.tr('چقدر احتمال داره اینزو رو به یه فروشنده‌ی دیگه پیشنهاد کنی؟', 'How likely are you to recommend Inzo to another seller?'),
                style: TextStyle(fontSize: 15, height: 1.6, color: C.ink)),
            const SizedBox(height: 12),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Row(children: [
                for (var i = 0; i <= 10; i++)
                  Expanded(
                    child: Tap(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        set(() => score = i);
                      },
                      child: Container(
                        height: 36,
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        alignment: Alignment.center,
                        decoration: squircle(color: score == i ? C.accent : C.chip, radius: 8),
                        child: Text(ctx.isFa ? faDigits('$i') : '$i', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: score == i ? Colors.white : C.ink)),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 4),
            Row(children: [
              AutoText(ctx.tr('اصلاً', 'Not at all'), style: TextStyle(fontSize: 12, color: C.sub)),
              const Spacer(),
              AutoText(ctx.tr('حتماً', 'Definitely'), style: TextStyle(fontSize: 12, color: C.sub)),
            ]),
            if (score != null) ...[
              const SizedBox(height: 12),
              CupertinoTextField(
                controller: note,
                maxLines: 3,
                minLines: 2,
                maxLength: 500,
                placeholder: ctx.tr(score! >= 9 ? 'چی بیشتر از همه به دردت خورده؟ (اختیاری)' : 'چی رو بهتر کنیم؟ (اختیاری)', score! >= 9 ? 'What helped you most? (optional)' : 'What should we improve? (optional)'),
                textDirection: ctx.isFa ? TextDirection.rtl : TextDirection.ltr,
              ),
            ],
            const SizedBox(height: 12),
            Opacity(
              opacity: score == null ? 0.45 : 1,
              child: PrimaryButton(label: ctx.tr('بفرست', 'Send'), onTap: () {
                if (score != null) Navigator.of(ctx).pop(true);
              }),
            ),
            const SizedBox(height: 4),
            Tap(onTap: () => Navigator.of(ctx).pop(false), child: Padding(padding: const EdgeInsets.all(10), child: Center(child: AutoText(ctx.tr('الان نه', 'Not now'), style: TextStyle(color: C.sub, fontSize: 14))))),
          ]),
        ),
      ),
    );
    final text = note.text.trim();
    note.dispose();
    try {
      if (sent == true && score != null) {
        await Server.call('POST', '/nps', body: {'score': score, 'comment': text});
        if (context.mounted) toast(context, context.tr('ممنون! نظرت به تیم اینزو رسید', 'Thanks! The Inzo team got it'));
      } else {
        await Server.call('POST', '/nps/skip', body: {});
      }
    } catch (_) {}
  }

  /// The panel's questions & answers (cached for the session).
  static List<(String, String)>? _help;
  static Future<List<(String, String)>> help() async {
    if (_help != null) return _help!;
    try {
      final j = await Server.call('GET', '/help', auth: false);
      _help = [for (final x in (j['list'] as List? ?? const [])) if (x is Map) ('${x['q']}', '${x['a']}')];
    } catch (_) {
      return const [];
    }
    return _help!;
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
          decoration: BoxDecoration(color: C.card, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
          padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + MediaQuery.of(context).padding.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 38, height: 5, decoration: BoxDecoration(color: C.line, borderRadius: BorderRadius.circular(3)))),
            const SizedBox(height: 12),
            AutoText(title, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: C.ink)),
            const SizedBox(height: 12),
            Flexible(child: SingleChildScrollView(child: child)),
          ]),
        ),
      );
}

/// The panel's emergency / notice bar over the chat list (until the notice changes or,
/// for a plain notice, until it's closed).
class NoticeBar extends StatefulWidget {
  const NoticeBar({super.key});

  @override
  State<NoticeBar> createState() => _NoticeBarState();
}

class _NoticeBarState extends State<NoticeBar> {
  String? _closed;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _closed = p.getString('ops.noticeClosed') ?? '');
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final text = store.serverNotice;
    if (text.isEmpty || _closed == null) return const SizedBox.shrink();
    final level = store.noticeLevel;
    // an outage notice can't be closed: it stays while the panel keeps it
    if (level != 'down' && _closed == text) return const SizedBox.shrink();
    final (bg, fg, icon) = switch (level) {
      'down' => (const Color(0xFFFEE2E2), const Color(0xFFB91C1C), Icons.cloud_off_rounded),
      'warn' => (C.amberBg, C.amberText, Icons.warning_amber_rounded),
      _ => (C.accentSoft, C.accent, Icons.campaign_rounded),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        decoration: squircle(color: bg, radius: 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 8),
          Expanded(child: AutoText(text, style: TextStyle(fontSize: 14, height: 1.55, fontWeight: FontWeight.w600, color: fg))),
          if (level != 'down')
            Tap(
              onTap: () async {
                setState(() => _closed = text);
                final p = await SharedPreferences.getInstance();
                await p.setString('ops.noticeClosed', text);
              },
              child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.close_rounded, size: 16, color: fg)),
            ),
        ]),
      ),
    );
  }
}

/// Support page: the panel's questions & answers (open one to read it).
class HelpGroup extends StatefulWidget {
  const HelpGroup({super.key});

  @override
  State<HelpGroup> createState() => _HelpGroupState();
}

class _HelpGroupState extends State<HelpGroup> {
  List<(String, String)> _list = const [];
  int? _open;

  @override
  void initState() {
    super.initState();
    Ops.help().then((l) {
      if (mounted) setState(() => _list = l);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_list.isEmpty) return const SizedBox.shrink();
    return SGroup(header: context.tr('سؤال‌های رایج', 'Common questions'), children: [
      for (var i = 0; i < _list.length; i++)
        Tap(
          scale: 0.995,
          onTap: () => setState(() => _open = _open == i ? null : i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: AutoText(_list[i].$1, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink))),
                Icon(_open == i ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: C.sub, size: 20),
              ]),
              if (_open == i) ...[
                const SizedBox(height: 6),
                AutoText(_list[i].$2, style: TextStyle(fontSize: 14, height: 1.7, color: C.sub)),
              ],
            ]),
          ),
        ),
    ]);
  }
}


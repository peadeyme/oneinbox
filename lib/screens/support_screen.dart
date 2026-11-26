import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../distribution.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';
import 'account_screen.dart';
import 'splash_screen.dart';

// ───────────────────────── Support (tickets) ─────────────────────────

class _Ticket {
  _Ticket(this.id, this.subject, this.status, this.updatedAt);
  final int id;
  final String subject;
  final String status; // open | waiting | closed
  final DateTime updatedAt;
}

class _TicketMsg {
  _TicketMsg(this.fromSupport, this.text, this.at);
  final bool fromSupport;
  final String text;
  final DateTime at;
}

DateTime _date(Object? v) => DateTime.tryParse('$v')?.toLocal() ?? DateTime.now();

String _when(DateTime t, bool fa) {
  final now = DateTime.now();
  final clock = hhmm(t.hour * 60 + t.minute, fa);
  if (t.year == now.year && t.month == now.month && t.day == now.day) return clock;
  final d = fa ? faDigits('${t.month}/${t.day}') : '${t.month}/${t.day}';
  return '$d · $clock';
}

/// Chat with the Inzo team; answers come from the admin panel › Support.
Future<void> openSupport(BuildContext context) async {
  final ok = await ensureSignedIn(context, reason: context.tr('برای گفتگو با پشتیبانی، با شماره‌ات وارد شو تا جواب‌ها به خودت برسه.', 'Sign in with your number so our answers reach you.'));
  if (ok && context.mounted) pushPage(context, const SupportScreen());
}

class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  List<_Ticket>? _list;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final j = await Server.call('GET', '/tickets');
      final list = [
        for (final x in (j['list'] as List? ?? const []))
          if (x is Map) _Ticket((x['id'] as num).toInt(), '${x['subject']}', '${x['status']}', _date(x['updatedAt'])),
      ];
      if (mounted) setState(() {
        _list = list;
        _error = null;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _new() async {
    final id = await Navigator.of(context).push<int>(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const _NewTicket()));
    if (id == null || !mounted) return;
    await _load();
    if (!mounted) return;
    final t = _list?.where((x) => x.id == id).firstOrNull;
    if (t != null) await Navigator.of(context).push(CupertinoPageRoute(builder: (_) => _Thread(ticket: t)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final list = _list;
    return SettingsPage(title: context.tr('پشتیبانی', 'Support'), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
        child: AutoText(
          context.tr('سؤال یا مشکلی داری؟ بنویس؛ تیم Inzo همین‌جا جوابت رو می‌ده و وقتی جواب اومد خبرت می‌کنیم.', 'A question or a problem? Write to us — the Inzo team answers right here.'),
          style: TextStyle(fontSize: 14, color: C.sub, height: 1.6),
        ),
      ),
      const SizedBox(height: 12),
      PrimaryButton(label: context.tr('گفتگوی جدید', 'New conversation'), icon: Icons.add_comment_rounded, onTap: _new),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            AutoText(_error!, textAlign: TextAlign.center, style: TextStyle(color: C.sub, fontSize: 14)),
            const SizedBox(height: 8),
            Tap(onTap: _load, child: Padding(padding: const EdgeInsets.all(8), child: AutoText(context.tr('تلاش دوباره', 'Try again'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w600)))),
          ]),
        )
      else if (list == null)
        const Padding(padding: EdgeInsets.all(30), child: Center(child: CupertinoActivityIndicator()))
      else if (list.isNotEmpty)
        SGroup(header: context.tr('گفتگوهای تو', 'Your conversations'), children: [
          for (final t in list)
            STile(
              icon: t.status == 'closed' ? Icons.check_circle_rounded : (t.status == 'waiting' ? Icons.mark_chat_unread_rounded : Icons.schedule_rounded),
              color: t.status == 'closed' ? const Color(0xFF8E8E93) : (t.status == 'waiting' ? const Color(0xFF30C15A) : const Color(0xFFFF9500)),
              title: t.subject,
              subtitle: '${t.status == 'closed' ? context.tr('بسته شده', 'Closed') : (t.status == 'waiting' ? context.tr('جواب داده شد', 'Answered') : context.tr('در حال بررسی', 'In review'))} · ${_when(t.updatedAt, fa)}',
              onTap: () async {
                await Navigator.of(context).push(CupertinoPageRoute(builder: (_) => _Thread(ticket: t)));
                _load();
              },
            ),
        ]),
      SGroup(children: [
        STile(icon: Icons.mail_rounded, color: const Color(0xFF0A84FF), title: context.tr('ایمیل پشتیبانی', 'Email support'), value: Links.supportEmail, onTap: () => openLink(context, 'mailto:${Links.supportEmail}')),
      ]),
    ]);
  }
}

class _NewTicket extends StatefulWidget {
  const _NewTicket();

  @override
  State<_NewTicket> createState() => _NewTicketState();
}

class _NewTicketState extends State<_NewTicket> {
  final _subject = TextEditingController();
  final _text = TextEditingController();
  bool _busy = false;

  static const _topicsFa = ['اتصال تلگرام', 'خرید و اشتراک', 'هوش مصنوعی', 'سایت فروشگاه', 'پیشنهاد', 'مشکل دیگه'];
  static const _topicsEn = ['Telegram connection', 'Purchase and subscription', 'AI', 'Online store', 'Suggestion', 'Something else'];

  @override
  void dispose() {
    _subject.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final subject = _subject.text.trim(), text = _text.text.trim();
    if (subject.isEmpty || text.isEmpty || _busy) {
      toast(context, context.tr('موضوع و متن رو بنویس', 'Add a subject and a message'));
      return;
    }
    setState(() => _busy = true);
    try {
      final j = await Server.call('POST', '/tickets', body: {'subject': subject, 'text': '$text\n\n— Inzo ${AppInfo.version} · ${Server.platform}'});
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop((j['id'] as num?)?.toInt());
    } on ApiError catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, e.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final topics = fa ? _topicsFa : _topicsEn;
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: context.tr('گفتگوی جدید', 'New conversation')),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              AutoText(context.tr('درباره‌ی چی؟', 'What about?'), style: TextStyle(fontSize: 13.5, color: C.sub)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final t in topics)
                  Tap(
                    onTap: () => setState(() => _subject.text = t),
                    child: AnimatedContainer(
                      duration: Motion.d(160),
                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                      decoration: BoxDecoration(color: _subject.text == t ? C.accent : C.card, borderRadius: BorderRadius.circular(20)),
                      child: AutoText(t, style: TextStyle(fontSize: 13.5, color: _subject.text == t ? Colors.white : C.ink)),
                    ),
                  ),
              ]),
              const SizedBox(height: 16),
              _box(_subject, context.tr('موضوع', 'Subject'), lines: 1, onChanged: (_) => setState(() {})),
              const SizedBox(height: 10),
              _box(_text, context.tr('مشکل یا سؤالت رو کامل بنویس…', 'Describe it in full…'), lines: 6),
              const SizedBox(height: 8),
              AutoText(context.tr('نسخه‌ی برنامه و نوع گوشی خودکار کنار پیامت می‌ره تا سریع‌تر بررسی بشه.', 'Your app version and phone type are attached so we can check faster.'), style: TextStyle(fontSize: 12.5, color: C.sub3, height: 1.5)),
              const SizedBox(height: 18),
              PrimaryButton(label: _busy ? context.tr('در حال ارسال…', 'Sending…') : context.tr('ارسال', 'Send'), icon: Icons.send_rounded, onTap: _busy ? () {} : _send),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _box(TextEditingController c, String hint, {int lines = 1, ValueChanged<String>? onChanged}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14)),
        child: TextField(
          controller: c,
          minLines: lines,
          maxLines: lines == 1 ? 1 : 10,
          onChanged: onChanged,
          style: TextStyle(fontSize: 15.5, color: C.ink, height: 1.5),
          decoration: InputDecoration(border: InputBorder.none, hintText: hint, hintStyle: TextStyle(color: C.sub3)),
        ),
      );
}

class _Thread extends StatefulWidget {
  const _Thread({required this.ticket});
  final _Ticket ticket;

  @override
  State<_Thread> createState() => _ThreadState();
}

class _ThreadState extends State<_Thread> {
  List<_TicketMsg>? _msgs;
  late String _status = widget.ticket.status;
  /// 1–5 stars once support has answered (null = not rated yet).
  int? _rating;
  bool _justRated = false;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _busy = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final r = p.getInt('inzo_ticket_rated_${widget.ticket.id}');
      if (r != null && mounted) setState(() => _rating = r);
    });
    _load();
    // new answers show up while the page is open
    _poll = Timer.periodic(const Duration(seconds: 20), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _apply(Map<String, dynamic> j) {
    final msgs = [
      for (final x in (j['msgs'] as List? ?? const []))
        if (x is Map) _TicketMsg(x['fromSupport'] == true, '${x['text']}', _date(x['at'])),
    ];
    final grew = (_msgs?.length ?? 0) != msgs.length;
    setState(() {
      _msgs = msgs;
      _status = '${j['status'] ?? _status}';
      final r = j['rating'];
      if (r is num && r > 0) _rating = r.toInt();
    });
    if (grew) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: Motion.d(260), curve: kEase);
      });
    }
  }

  Future<void> _load() async {
    try {
      final j = await Server.call('GET', '/tickets/${widget.ticket.id}');
      if (mounted) _apply(j);
    } catch (_) {}
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final j = await Server.call('POST', '/tickets/${widget.ticket.id}', body: {'text': text});
      if (!mounted) return;
      _input.clear();
      HapticFeedback.lightImpact();
      _apply(j);
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rate(int stars) async {
    HapticFeedback.mediumImpact();
    final before = _rating;
    setState(() {
      _rating = stars;
      _justRated = true;
    });
    try {
      await Server.call('POST', '/tickets/${widget.ticket.id}/rate', body: {'stars': stars});
      (await SharedPreferences.getInstance()).setInt('inzo_ticket_rated_${widget.ticket.id}', stars);
      Timer(const Duration(milliseconds: 1600), () {
        if (mounted) setState(() => _justRated = false);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _rating = before;
        _justRated = false;
      });
      toast(context, context.tr('امتیاز ثبت نشد؛ دوباره امتحان کن', 'Could not send your rating — try again'));
    }
  }

  /// After an answer from support: "How was our answer?" with five stars.
  Widget _rateCard() {
    final answered = (_msgs ?? const []).any((m) => m.fromSupport) && _status != 'open';
    final show = answered && (_rating == null || _justRated);
    return AnimatedSize(
      duration: Motion.d(280),
      curve: kEase,
      child: !show
          ? const SizedBox(width: double.infinity)
          : Container(
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: squircle(color: C.group, radius: 20),
              child: Column(children: [
                AnimatedSwitcher(
                  duration: Motion.d(220),
                  child: AutoText(
                    _rating == null ? context.tr('جوابمون چطور بود؟', 'How was our answer?') : context.tr('ممنون که امتیاز دادی!', 'Thanks for rating!'),
                    key: ValueKey(_rating == null),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink),
                  ),
                ),
                const SizedBox(height: 8),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    for (var i = 1; i <= 5; i++)
                      Tap(
                        scale: 0.8,
                        onTap: _rating == null ? () => _rate(i) : null,
                        label: '$i',
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: AnimatedScale(
                            scale: (_rating ?? 0) >= i ? 1.12 : 1,
                            duration: Duration(milliseconds: 180 + i * 50),
                            curve: Curves.easeOutBack,
                            child: Icon((_rating ?? 0) >= i ? Icons.star_rounded : Icons.star_outline_rounded, size: 34, color: (_rating ?? 0) >= i ? const Color(0xFFFFB020) : C.sub3),
                          ),
                        ),
                      ),
                  ]),
                ),
              ]),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final msgs = _msgs;
    return Scaffold(
      backgroundColor: C.bg,
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: widget.ticket.subject),
          Expanded(
            child: msgs == null
                ? const Center(child: CupertinoActivityIndicator())
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    itemCount: msgs.length + 1,
                    itemBuilder: (_, i) {
                      if (i == msgs.length) {
                        return _status == 'open'
                            ? Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: AutoText(context.tr('پیامت رسید؛ معمولاً تا چند ساعت جواب می‌دیم.', 'Got it — we usually answer within a few hours.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: C.sub3)),
                              )
                            : const SizedBox();
                      }
                      final m = msgs[i];
                      final mine = !m.fromSupport;
                      return Align(
                        alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                        child: Container(
                          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
                          margin: const EdgeInsets.symmetric(vertical: 3),
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                          decoration: BoxDecoration(
                            color: mine ? C.accent : C.card,
                            borderRadius: BorderRadiusDirectional.only(
                              topStart: const Radius.circular(18),
                              topEnd: const Radius.circular(18),
                              bottomStart: Radius.circular(mine ? 18 : 6),
                              bottomEnd: Radius.circular(mine ? 6 : 18),
                            ),
                          ),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                            if (!mine) AutoText(context.tr('پشتیبانی Inzo', 'Inzo support'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: C.accent)),
                            SelectableText(m.text, style: TextStyle(fontSize: 15, height: 1.55, color: mine ? Colors.white : C.ink, fontFamily: 'Vazirmatn')),
                            const SizedBox(height: 2),
                            AutoText(_when(m.at, fa), style: TextStyle(fontSize: 11, color: mine ? Colors.white70 : C.sub3)),
                          ]),
                        ),
                      );
                    },
                  ),
          ),
          _rateCard(),
          if (_status == 'closed')
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: AutoText(context.tr('این گفتگو بسته شده؛ اگه باز هم سؤالی داری بنویس تا دوباره باز بشه.', 'This conversation is closed — write again to reopen it.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: C.sub)),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            decoration: BoxDecoration(color: C.card, border: Border(top: BorderSide(color: C.line))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(22)),
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 5,
                    style: TextStyle(fontSize: 15.5, color: C.ink),
                    decoration: InputDecoration(border: InputBorder.none, hintText: context.tr('پیام…', 'Message…'), hintStyle: TextStyle(color: C.sub3)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Tap(
                onTap: _send,
                label: context.tr('ارسال', 'Send'),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle),
                  child: _busy ? const CupertinoActivityIndicator(color: Colors.white) : const Icon(Icons.arrow_upward_rounded, color: Colors.white),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ───────────────────────── Messages from Inzo ─────────────────────────

class NotesScreen extends StatelessWidget {
  const NotesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    return ValueListenableBuilder<List<InboxNote>>(
      valueListenable: store.notes,
      builder: (context, notes, _) => SettingsPage(title: context.tr('پیام‌های Inzo', 'Messages from Inzo'), children: [
        if (notes.isEmpty)
          Padding(
            padding: const EdgeInsets.all(40),
            child: AutoText(context.tr('فعلاً پیامی نیست.', 'No messages yet.'), textAlign: TextAlign.center, style: TextStyle(color: C.sub, fontSize: 14.5)),
          )
        else
          for (final n in notes)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Tap(
                scale: 0.99,
                onTap: () => showNoteSheet(context, n),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(16)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      if (!n.seen) Container(width: 8, height: 8, margin: const EdgeInsetsDirectional.only(end: 8), decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle)),
                      Expanded(child: AutoText(n.title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: C.ink))),
                      AutoText(_when(n.at, fa), style: TextStyle(fontSize: 12, color: C.sub3)),
                    ]),
                    const SizedBox(height: 4),
                    AutoText(n.body, maxLines: 3, style: TextStyle(fontSize: 14, color: C.sub, height: 1.55)),
                  ]),
                ),
              ),
            ),
      ]),
    );
  }
}

/// One message from the Inzo team, as a bottom sheet.
Future<void> showNoteSheet(BuildContext context, InboxNote n, {String? title}) async {
  final store = AppScope.read(context);
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: C.card,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              InzoMark(size: 34),
              const SizedBox(width: 10),
              Expanded(child: AutoText(title ?? n.title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: C.ink))),
            ]),
            const SizedBox(height: 14),
            SelectableText(n.body, style: TextStyle(fontSize: 15.5, color: C.text2, height: 1.7, fontFamily: 'Vazirmatn')),
            const SizedBox(height: 20),
            if (n.link != null) ...[
              PrimaryButton(
                label: ctx.tr('مشاهده', 'Open'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  openLink(context, n.link!);
                },
              ),
              const SizedBox(height: 4),
            ],
            Tap(
              onTap: () => Navigator.of(ctx).pop(),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: AutoText(ctx.tr(n.link == null ? 'باشه' : 'بستن', n.link == null ? 'OK' : 'Close'), textAlign: TextAlign.center, style: TextStyle(color: n.link == null ? C.accent : C.sub, fontSize: 15.5, fontWeight: FontWeight.w600)),
              ),
            ),
          ]),
        ),
      ),
    ),
  );
  if (n.id > 0) store.markNoteSeen(n);
}

bool _sheetOpen = false;
final _shownThisRun = <int>{};

/// Shows the admin panel's notice / newest unread message once, on the home screen.
Future<void> maybeShowServerNote(BuildContext context) async {
  if (_sheetOpen) return;
  final store = AppScope.read(context);
  final prefs = await SharedPreferences.getInstance();
  if (!context.mounted) return;
  final notice = store.serverNotice;
  if (notice.isNotEmpty && prefs.getString('inzo_notice_seen') != notice) {
    _sheetOpen = true;
    await prefs.setString('inzo_notice_seen', notice);
    if (context.mounted) await showNoteSheet(context, InboxNote(id: 0, title: '', body: notice, at: DateTime.now()), title: context.tr('اطلاعیه', 'Notice'));
    _sheetOpen = false;
    return;
  }
  final next = store.notes.value.where((n) => !n.seen && !_shownThisRun.contains(n.id)).firstOrNull;
  if (next == null) return;
  _shownThisRun.add(next.id);
  _sheetOpen = true;
  await showNoteSheet(context, next);
  _sheetOpen = false;
}

// ───────────────────────── Update required ─────────────────────────

class UpdateRequired extends StatelessWidget {
  const UpdateRequired({super.key});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: C.bg,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            InzoMark(size: 88),
            const SizedBox(height: 26),
            AutoText(context.tr('نسخه‌ی جدید Inzo آماده‌ست', 'A new version of Inzo is ready'), textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: C.ink)),
            const SizedBox(height: 10),
            AutoText(
              context.tr('این نسخه دیگه پشتیبانی نمی‌شه. برای ادامه، Inzo رو به‌روز کن؛ گفتگوها و تنظیماتت سر جاشون می‌مونن.', 'This version is no longer supported. Update Inzo to continue — your chats and settings stay as they are.'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: C.sub, height: 1.7),
            ),
            const SizedBox(height: 28),
            PrimaryButton(label: context.tr('دریافت نسخه‌ی جدید', 'Get the update'), icon: Icons.download_rounded, onTap: () => openLink(context, Links.site)),
          ]),
        ),
      ),
    );
  }
}

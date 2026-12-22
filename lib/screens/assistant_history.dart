import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../assistant/threads.dart';
import '../theme.dart';
import '../ui_kit.dart';
import '../widgets.dart';

String _t(BuildContext c, String f, String e) => c.isFa ? f : e;

/// When a chat was last used: «امروز ۱۰:۴۲», «دیروز», «شنبه», «۱۸ آذر».
String asstWhen(BuildContext context, DateTime at) {
  final fa = context.isFa;
  final now = DateTime.now();
  final d = DateTime(at.year, at.month, at.day);
  final today = DateTime(now.year, now.month, now.day);
  final days = today.difference(d).inDays;
  if (days == 0) {
    final z = fa ? '۰' : '0';
    return '${num2(at.hour, fa).padLeft(2, z)}:${num2(at.minute, fa).padLeft(2, z)}';
  }
  if (days == 1) return fa ? 'دیروز' : 'Yesterday';
  if (days < 7) {
    const fw = ['دوشنبه', 'سه‌شنبه', 'چهارشنبه', 'پنجشنبه', 'جمعه', 'شنبه', 'یکشنبه'];
    const ew = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return fa ? fw[at.weekday - 1] : ew[at.weekday - 1];
  }
  return fa ? '${num2(days, true)} روز پیش' : '${days}d ago';
}

/// Rename / move / pin / delete a chat (hold it in a list).
Future<void> asstThreadMenu(BuildContext context, AsstThread t) async {
  final store = AsstThreads.I;
  HapticFeedback.mediumImpact();
  final pick = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => SafeArea(
      top: false,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          child: AutoText(t.title.isEmpty ? _t(ctx, 'گفتگو', 'Chat') : t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
        ),
        _menuRow(ctx, Icons.push_pin_outlined, t.pinned ? _t(ctx, 'برداشتن سنجاق', 'Unpin') : _t(ctx, 'سنجاق کن', 'Pin'), 'pin'),
        _menuRow(ctx, Icons.drive_file_rename_outline_rounded, _t(ctx, 'تغییر اسم', 'Rename'), 'rename'),
        _menuRow(ctx, Icons.folder_outlined, _t(ctx, 'بردن به پروژه', 'Move to project'), 'move'),
        _menuRow(ctx, Icons.delete_outline_rounded, _t(ctx, 'حذف', 'Delete'), 'delete', red: true),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (pick == null || !context.mounted) return;
  switch (pick) {
    case 'pin':
      t.pinned = !t.pinned;
      store.save();
    case 'rename':
      final n = await asstAskName(context, _t(context, 'اسم گفتگو', 'Chat name'), t.title);
      if (n != null && n.trim().isNotEmpty) {
        t.title = AsstThreads.shortTitle(n);
        store.save();
      }
    case 'move':
      final to = await _pickProject(context, t.projectId);
      if (to != null) {
        t.projectId = to.isEmpty ? null : to;
        store.save();
      }
    case 'delete':
      final ok = await _confirm(context, _t(context, 'این گفتگو حذف بشه؟', 'Delete this chat?'), _t(context, 'حذف', 'Delete'));
      if (ok) store.deleteThread(t);
  }
}

Widget _menuRow(BuildContext ctx, IconData icon, String label, String value, {bool red = false}) => ListTile(
      leading: Icon(icon, color: red ? C.red : C.sub),
      title: AutoText(label, style: TextStyle(fontSize: 15, color: red ? C.red : C.ink)),
      onTap: () => Navigator.of(ctx).pop(value),
    );

Future<bool> _confirm(BuildContext context, String title, String yes) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: C.card,
      title: AutoText(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: AutoText(_t(ctx, 'نه', 'No'), style: TextStyle(color: C.sub))),
        TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: AutoText(yes, style: TextStyle(color: C.red, fontWeight: FontWeight.w700))),
      ],
    ),
  );
  return r == true;
}

/// A one-line name (a project, a chat).
Future<String?> asstAskName(BuildContext context, String title, String initial) async {
  final ctrl = TextEditingController(text: initial);
  final r = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(16, 18, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AutoText(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
        const SizedBox(height: 12),
        TextField(
          textDirection: fieldDir(),
          controller: ctrl,
          autofocus: true,
          maxLength: 60,
          style: TextStyle(fontSize: 16, color: C.ink),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
          decoration: InputDecoration(counterText: '', filled: true, fillColor: C.field, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 46,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: C.accentFill),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: AutoText(_t(ctx, 'ذخیره', 'Save'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ),
        ),
      ]),
    ),
  );
  ctrl.dispose();
  return r;
}

/// → a project id, '' for «no project», null if closed.
Future<String?> _pickProject(BuildContext context, String? current) => showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.all(18), child: AutoText(_t(ctx, 'بردن به پروژه', 'Move to project'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink))),
          ListTile(
            leading: Icon(Icons.close_rounded, color: C.sub),
            title: AutoText(_t(ctx, 'بدون پروژه', 'No project'), style: TextStyle(color: C.ink)),
            trailing: current == null ? Icon(Icons.check_rounded, color: C.accent) : null,
            onTap: () => Navigator.of(ctx).pop(''),
          ),
          for (final p in AsstThreads.I.projects)
            ListTile(
              leading: Icon(Icons.folder_outlined, color: C.sub),
              title: AutoText(p.name, style: TextStyle(color: C.ink)),
              trailing: current == p.id ? Icon(Icons.check_rounded, color: C.accent) : null,
              onTap: () => Navigator.of(ctx).pop(p.id),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );

/// A row in a list of chats.
class AsstThreadRow extends StatelessWidget {
  const AsstThreadRow({super.key, required this.thread, required this.onOpen, this.showProject = true, this.twoLines = false});

  final AsstThread thread;
  final VoidCallback onOpen;
  final bool showProject;

  /// The last answer under the title (a project's page).
  final bool twoLines;

  @override
  Widget build(BuildContext context) {
    final p = showProject ? AsstThreads.I.project(thread.projectId) : null;
    final last = thread.lines.where((l) => !l.mine).lastOrNull?.text ?? '';
    return Tap(
      onTap: onOpen,
      onLongPress: () => asstThreadMenu(context, thread),
      scale: 0.99,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Row(children: [
          if (thread.pinned) ...[Icon(Icons.push_pin_outlined, size: 15, color: C.sub), const SizedBox(width: 8)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(thread.title.isEmpty ? _t(context, 'گفتگو', 'Chat') : thread.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: C.ink)),
              if (twoLines && last.isNotEmpty)
                AutoText(last.replaceAll('\n', ' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.sub)),
            ]),
          ),
          const SizedBox(width: 8),
          if (p != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(8)),
              child: AutoText(p.name, maxLines: 1, style: TextStyle(fontSize: 12, color: C.sub)),
            )
          else
            AutoText(asstWhen(context, thread.updatedAt), style: TextStyle(fontSize: 12, color: C.sub)),
        ]),
      ),
    );
  }
}

/// The assistant's chats and projects. Pops with the chat to open.
class AssistantHistoryPage extends StatefulWidget {
  const AssistantHistoryPage({super.key, this.inDrawer = false});

  /// Shown as the left panel over the assistant (no close button; tap outside).
  final bool inDrawer;

  @override
  State<AssistantHistoryPage> createState() => _AssistantHistoryPageState();
}

class _AssistantHistoryPageState extends State<AssistantHistoryPage> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _open(AsstThread t) => Navigator.of(context).pop(t);

  Future<void> _project(AsstProject p) async {
    final t = await Navigator.of(context).push<AsstThread>(MaterialPageRoute(builder: (_) => AssistantProjectPage(project: p)));
    if (t != null && mounted) _open(t);
  }

  Future<void> _newProject() async {
    final n = await asstAskName(context, _t(context, 'پروژه‌ی جدید', 'New project'), '');
    if (n == null || n.trim().isEmpty || !mounted) return;
    final p = AsstThreads.I.newProject(n);
    await _project(p);
  }

  @override
  Widget build(BuildContext context) {
    final s = AsstThreads.I;
    return AnimatedBuilder(
      animation: s,
      builder: (context, _) {
        final q = _q.text.trim();
        final list = s.search(q);
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        int age(AsstThread t) => today.difference(DateTime(t.updatedAt.year, t.updatedAt.month, t.updatedAt.day)).inDays;
        final pinned = q.isEmpty ? list.where((t) => t.pinned).toList() : const <AsstThread>[];
        final rest = q.isEmpty ? list.where((t) => !t.pinned).toList() : list;
        final groups = <(String, List<AsstThread>)>[
          (_t(context, 'امروز', 'Today'), rest.where((t) => age(t) == 0).toList()),
          (_t(context, 'دیروز', 'Yesterday'), rest.where((t) => age(t) == 1).toList()),
          (_t(context, '۷ روز اخیر', 'Last 7 days'), rest.where((t) => age(t) > 1 && age(t) < 7).toList()),
          (_t(context, 'قدیمی‌تر', 'Older'), rest.where((t) => age(t) >= 7).toList()),
        ];
        return Scaffold(
          backgroundColor: widget.inDrawer ? C.bg : C.card,
          body: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: Row(children: [
                  if (!widget.inDrawer) ...[
                    CircleBtn(icon: Icons.close_rounded, label: _t(context, 'بستن', 'Close'), onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(22)),
                      child: Row(children: [
                        Icon(Icons.search_rounded, size: 19, color: C.sub),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Directionality(textDirection: fieldDir(), child: TextField(
                            controller: _q,
                            textDirection: fieldDir(),
                            onChanged: (_) => setState(() {}),
                            style: TextStyle(fontSize: 15, color: C.ink),
                            decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf(_t(context, 'جستجو در گفتگوها', 'Search chats')), hintStyle: TextStyle(color: C.sub)),
                          )),
                        ),
                      ]),
                    ),
                  ),
                ]),
              ),
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                  Tap(
                    onTap: () => _open(s.fresh()),
                    scale: 0.98,
                    child: Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(color: C.accentFill, borderRadius: BorderRadius.circular(14)),
                      child: Row(children: [
                        const Icon(Icons.edit_outlined, size: 20, color: Colors.white),
                        const SizedBox(width: 10),
                        AutoText(_t(context, 'گفتگوی جدید', 'New chat'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white)),
                      ]),
                    ),
                  ),
                  if (q.isEmpty) ...[
                    const SizedBox(height: 16),
                    KitLabel(
                      _t(context, 'پروژه‌ها', 'Projects'),
                      trailing: Tap(onTap: _newProject, child: AutoText(_t(context, '+ پروژه', '+ Project'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.accent))),
                    ),
                    if (s.projects.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
                        child: AutoText(_t(context, 'کارهای بزرگ‌تر (مثل یه حراج) رو توی یه پروژه نگه دار تا همه‌ی گفتگوهاش دستورالعملش رو بدونن.', 'Keep bigger jobs (like a sale) in a project so all its chats know its instructions.'),
                            style: TextStyle(fontSize: 13, color: C.sub, height: 1.6)),
                      ),
                    for (final p in s.projects)
                      Tap(
                        onTap: () => _project(p),
                        scale: 0.99,
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(children: [
                            Icon(Icons.folder_outlined, size: 20, color: C.sub),
                            const SizedBox(width: 12),
                            Expanded(child: AutoText(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: C.ink))),
                            AutoText(num2(s.inProject(p.id).length, context.isFa), style: TextStyle(fontSize: 12, color: C.sub)),
                          ]),
                        ),
                      ),
                  ],
                  if (pinned.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    KitLabel(_t(context, 'سنجاق‌شده', 'Pinned')),
                    for (final t in pinned) AsstThreadRow(thread: t, onOpen: () => _open(t)),
                  ],
                  for (final g in groups)
                    if (g.$2.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      KitLabel(g.$1),
                      for (final t in g.$2) AsstThreadRow(thread: t, onOpen: () => _open(t)),
                    ],
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 32),
                      child: AutoText(q.isEmpty ? _t(context, 'هنوز گفتگویی نیست', 'No chats yet') : _t(context, 'چیزی پیدا نشد', 'Nothing found'),
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: C.sub)),
                    ),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}

/// A project: its instructions and its chats. Pops with the chat to open.
class AssistantProjectPage extends StatefulWidget {
  const AssistantProjectPage({super.key, required this.project});

  final AsstProject project;

  @override
  State<AssistantProjectPage> createState() => _AssistantProjectPageState();
}

class _AssistantProjectPageState extends State<AssistantProjectPage> {
  AsstProject get p => widget.project;

  Future<void> _editInstructions() async {
    final ctrl = TextEditingController(text: p.instructions);
    final r = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 18, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoText(_t(ctx, 'دستورالعمل پروژه', 'Project instructions'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
          const SizedBox(height: 4),
          AutoText(_t(ctx, 'هر گفتگوی این پروژه این رو می‌دونه: کد تخفیف، تاریخ، لحن، شرط ارسال…', 'Every chat in this project knows this: a code, dates, tone, shipping…'),
              style: TextStyle(fontSize: 13, color: C.sub)),
          const SizedBox(height: 12),
          TextField(
            textDirection: fieldDir(),
            controller: ctrl,
            autofocus: true,
            minLines: 4,
            maxLines: 10,
            maxLength: 700,
            style: TextStyle(fontSize: 15, color: C.ink, height: 1.6),
            decoration: InputDecoration(filled: true, fillColor: C.field, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 46,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: C.accentFill),
              onPressed: () => Navigator.of(ctx).pop(ctrl.text),
              child: AutoText(_t(ctx, 'ذخیره', 'Save'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ),
          ),
        ]),
      ),
    );
    ctrl.dispose();
    if (r == null) return;
    p.instructions = r.trim();
    AsstThreads.I.save();
  }

  Future<void> _menu() async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          _menuRow(ctx, Icons.drive_file_rename_outline_rounded, _t(ctx, 'تغییر اسم پروژه', 'Rename project'), 'rename'),
          _menuRow(ctx, Icons.delete_outline_rounded, _t(ctx, 'حذف پروژه (گفتگوها می‌مونن)', 'Delete project (chats stay)'), 'delete', red: true),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted || pick == null) return;
    if (pick == 'rename') {
      final n = await asstAskName(context, _t(context, 'اسم پروژه', 'Project name'), p.name);
      if (n != null && n.trim().isNotEmpty) {
        p.name = n.trim();
        AsstThreads.I.save();
      }
    } else {
      final ok = await _confirm(context, _t(context, 'این پروژه حذف بشه؟ گفتگوهاش بدون پروژه می‌مونن.', 'Delete this project? Its chats stay, without a project.'), _t(context, 'حذف', 'Delete'));
      if (ok && mounted) {
        AsstThreads.I.deleteProject(p);
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    return AnimatedBuilder(
      animation: AsstThreads.I,
      builder: (context, _) {
        final chats = AsstThreads.I.inProject(p.id);
        return Scaffold(
          backgroundColor: C.canvas,
          body: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(children: [
                  CircleBtn(icon: Icons.chevron_left_rounded, label: _t(context, 'برگشت', 'Back'), onTap: () => Navigator.of(context).pop()),
                  const Spacer(),
                  CircleBtn(icon: Icons.more_horiz_rounded, label: _t(context, 'تنظیمات پروژه', 'Project settings'), onTap: _menu),
                ]),
              ),
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
                  Directionality(
                    textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
                    child: Row(children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.edge)),
                        child: Icon(Icons.folder_outlined, size: 24, color: C.ink),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          AutoText(p.name, maxLines: 2, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: C.ink)),
                          AutoText(_t(context, '${num2(chats.length, true)} گفتگو', '${chats.length} chats'), style: TextStyle(fontSize: 13, color: C.sub)),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 18),
                  CardBox(
                    onTap: _editInstructions,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Expanded(child: AutoText(_t(context, 'دستورالعمل پروژه', 'Project instructions'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink))),
                        AutoText(_t(context, 'ویرایش', 'Edit'), style: TextStyle(fontSize: 13, color: C.accent)),
                      ]),
                      const SizedBox(height: 6),
                      AutoText(
                        p.instructions.isEmpty
                            ? _t(context, 'مثلاً: «کد تخفیف YALDA20 تا ۳۰ آذر، لحن صمیمی، ارسال رایگان بالای ۲ میلیون». همه‌ی گفتگوهای این پروژه این رو می‌دونن.',
                                'e.g. “Code YALDA20 until Dec 20, friendly tone, free shipping over 2M”. Every chat in this project knows it.')
                            : p.instructions,
                        style: TextStyle(fontSize: 14, height: 1.7, color: p.instructions.isEmpty ? C.sub : C.text2),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 20),
                  KitLabel(_t(context, 'گفتگوها', 'Chats')),
                  if (chats.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                      child: AutoText(_t(context, 'هنوز گفتگویی توی این پروژه نیست', 'No chats in this project yet'), style: TextStyle(fontSize: 14, color: C.sub)),
                    ),
                  for (final t in chats) AsstThreadRow(thread: t, showProject: false, twoLines: true, onOpen: () => Navigator.of(context).pop(t)),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Tap(
                  onTap: () => Navigator.of(context).pop(AsstThreads.I.fresh(projectId: p.id)),
                  scale: 0.98,
                  child: Container(
                    height: 48,
                    decoration: BoxDecoration(color: C.accentFill, borderRadius: BorderRadius.circular(14)),
                    alignment: Alignment.center,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.add_rounded, color: Colors.white, size: 20),
                      const SizedBox(width: 8),
                      AutoText(_t(context, 'گفتگوی تازه در این پروژه', 'New chat in this project'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white)),
                    ]),
                  ),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}

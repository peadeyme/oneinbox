import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/projects.dart';
import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';

/// A project: name, standing instructions, reference files, and its own chats.
class ProjectScreen extends StatefulWidget {
  const ProjectScreen({super.key, required this.project});

  final AiProject project;

  @override
  State<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends State<ProjectScreen> {
  late final _name = TextEditingController(text: widget.project.name);
  late final _ins = TextEditingController(text: widget.project.instructions);

  @override
  void dispose() {
    _name.dispose();
    _ins.dispose();
    super.dispose();
  }

  void _save() {
    widget.project
      ..name = _name.text.trim().isEmpty ? widget.project.name : _name.text.trim()
      ..instructions = _ins.text.trim();
    context.store.saveAi();
  }

  Future<void> _addFile() async {
    final files = _picked(await FilePicker.platform.pickFiles());
    if (files.isEmpty || !mounted) return;
    final p = files.first.path;
    if (p == null) return;
    setState(() => widget.project.files.add(p));
    context.store.saveAi();
  }

  void _openChat(AiChat? chat) {
    final p = widget.project;
    final c = chat ?? AiChat(id: 'c${DateTime.now().microsecondsSinceEpoch}', title: context.tr('گفتگوی جدید', 'New chat'));
    if (chat == null) {
      p.chats.insert(0, c);
      context.store.saveAi();
    }
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => AiChatScreen(project: p, chat: c))).then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.project;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          BackHeader(
            title: '${p.emoji}  ${p.name}',
            trailing: Tap(
              onTap: () async {
                final ok = await showCupertinoDialog<bool>(
                  context: context,
                  builder: (ctx) => CupertinoAlertDialog(
                    title: AutoText(context.tr('حذف پروژه؟', 'Delete project?')),
                    actions: [
                      CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
                      CupertinoDialogAction(isDestructiveAction: true, child: AutoText(context.tr('حذف', 'Delete')), onPressed: () => Navigator.of(ctx).pop(true)),
                    ],
                  ),
                );
                if (ok == true && mounted) {
                  context.store.projects.remove(p);
                  context.store.saveAi();
                  Navigator.of(context).pop();
                }
              },
              child: SizedBox(width: 44, height: 44, child: Icon(Icons.delete_outline_rounded, color: C.sub)),
            ),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 30), children: [
              _label(context.tr('نام', 'Name')),
              _box(TextField(textDirection: fieldDir(),
                controller: _name,
                onChanged: (_) => _save(),
                onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                style: TextStyle(fontSize: 16, color: C.ink, fontWeight: FontWeight.w600),
                decoration: const InputDecoration(isCollapsed: true, border: InputBorder.none),
              )),
              _label(context.tr('دستورالعمل', 'Instructions')),
              _box(Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
                controller: _ins,
                minLines: 4,
                maxLines: 10,
                onChanged: (_) => _save(),
                onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                style: TextStyle(fontSize: 15, color: C.ink, height: 1.55),
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  hintText: hintOf(context.tr('مثلاً: لحن برند ما صمیمیه، همیشه با یه ایموجی 🌸 تموم کن، قیمت‌ها به تومانه…', 'e.g. Our brand voice is warm; end with an emoji 🌸; prices are in Toman…')),
                  hintStyle: TextStyle(color: C.sub, height: 1.55),
                ),
              ))),
              _label(context.tr('فایل‌های مرجع', 'Reference files')),
              Container(
                decoration: squircle(color: C.group, radius: 16),
                child: Column(children: [
                  for (final f in p.files)
                    ListTile(
                      leading: Icon(Icons.insert_drive_file_rounded, color: C.accent),
                      title: AutoText(f.split('/').last, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: C.ink, fontSize: 15)),
                      trailing: IconButton(
                        icon: Icon(Icons.close_rounded, color: C.sub3, size: 20),
                        onPressed: () {
                          setState(() => p.files.remove(f));
                          context.store.saveAi();
                        },
                      ),
                    ),
                  ListTile(
                    onTap: _addFile,
                    leading: Icon(Icons.add_rounded, color: C.accent),
                    title: AutoText(context.tr('افزودن فایل (لیست قیمت، کاتالوگ…)', 'Add a file (price list, catalogue…)'), style: TextStyle(color: C.accent, fontSize: 15)),
                  ),
                ]),
              ),
              _label(context.tr('گفتگوها', 'Chats')),
              Container(
                decoration: squircle(color: C.group, radius: 16),
                child: Column(children: [
                  ListTile(
                    onTap: () => _openChat(null),
                    leading: Icon(Icons.add_comment_rounded, color: C.accent),
                    title: AutoText(context.tr('گفتگوی جدید', 'New chat'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w600)),
                  ),
                  for (final c in p.chats)
                    ListTile(
                      onTap: () => _openChat(c),
                      leading: Icon(Icons.chat_bubble_outline_rounded, color: C.sub),
                      title: AutoText(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: C.ink)),
                      subtitle: AutoText(context.tr('${num2(c.messages.length, true)} پیام', '${c.messages.length} messages'), style: TextStyle(color: C.sub, fontSize: 13)),
                    ),
                ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(4, 18, 4, 8),
        child: AutoText(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.sub)),
      );

  Widget _box(Widget child) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: squircle(color: C.field, radius: 16),
        child: child,
      );
}

/// Chat with the assistant (full screen: the composer never sits on the tab bar).
class AiChatScreen extends StatefulWidget {
  const AiChatScreen({super.key, required this.project, required this.chat, this.model = 'Inzo'});

  final AiProject project;
  final AiChat chat;
  final String model;

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final t = _input.text.trim();
    if (t.isEmpty) return;
    HapticFeedback.lightImpact();
    final c = widget.chat;
    setState(() {
      if (c.messages.isEmpty) c.title = t.length > 40 ? '${t.substring(0, 40)}…' : t;
      c.messages.add(AiMsg(true, t, DateTime.now()));
      _input.clear();
    });
    context.store.saveAi();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 320), curve: kEase);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.chat;
    final p = widget.project;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: c.title),
          if (p.id != 'general')
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: AutoText('${p.emoji} ${p.name}', style: TextStyle(fontSize: 13, color: C.sub)),
            ),
          Expanded(
            child: GestureDetector(
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: ListView(
                controller: _scroll,
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  if (c.messages.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 80),
                      child: Column(children: [
                        Icon(Icons.auto_awesome_rounded, size: 40, color: C.accent),
                        const SizedBox(height: 12),
                        AutoText(context.tr('هر چی می‌خوای بپرس', 'Ask anything'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: C.ink)),
                        const SizedBox(height: 6),
                        AutoText(
                          p.instructions.isEmpty ? context.tr('مدل: ${widget.model}', 'Model: ${widget.model}') : context.tr('با دستورالعمل این پروژه', "Using this project's instructions"),
                          style: TextStyle(color: C.sub),
                        ),
                      ]),
                    ),
                  for (final m in c.messages) ...[
                    Align(
                      alignment: m.user ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                      child: Container(
                        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(color: m.user ? C.field : Colors.transparent, borderRadius: BorderRadius.circular(18)),
                        child: AutoText(m.text, textDirection: dirOf(m.text), style: TextStyle(fontSize: 16, height: 1.55, color: C.ink)),
                      ),
                    ),
                    if (m.user)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: squircle(color: C.pulseBg, radius: 14),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.schedule_rounded, size: 16, color: C.accent),
                            const SizedBox(width: 6),
                            AutoText(context.tr('پاسخ‌دهی هوش مصنوعی به‌زودی فعال می‌شه', 'AI replies are coming soon'), style: TextStyle(fontSize: 13, color: C.botInk)),
                          ]),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Container(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 6, 4),
              decoration: BoxDecoration(
                color: C.card,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: C.line2),
                boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 18, offset: Offset(0, 6))],
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: EnterToSend(onSend: _send, child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
                      controller: _input,
                      minLines: 1,
                      maxLines: 6,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(fontSize: 16, color: C.ink),
                      decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf(context.tr('از ${widget.model} بپرس…', 'Ask ${widget.model}…')), hintStyle: TextStyle(color: C.sub)),
                    ))),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Tap(
                    onTap: _send,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: _input.text.trim().isEmpty ? C.line2 : C.accent, shape: BoxShape.circle),
                      child: Icon(Icons.arrow_upward_rounded, color: _input.text.trim().isEmpty ? C.sub : Colors.white, size: 20),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// The picked files, whichever shape this file_picker version returns.
List<PlatformFile> _picked(Object? r) {
  if (r == null) return const [];
  if (r is List) return r.whereType<PlatformFile>().toList();
  try {
    return ((r as dynamic).files as List).whereType<PlatformFile>().toList();
  } catch (_) {
    return const [];
  }
}

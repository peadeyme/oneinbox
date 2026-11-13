import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';
import 'home_shell.dart';
import 'ai_screens.dart';
import '../ai/projects.dart';
import 'package:flutter/cupertino.dart';

/// AI assistant tab — the full experience is ready; the model connection comes later.
class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  int _model = 0;

  static const _models = [
    ('Inzo', 'سریع و اقتصادی', 'Fast and light', 1),
    ('GPT', 'همه‌کاره', 'All-round', 3),
    ('Claude', 'نوشتن و تحلیل', 'Writing and analysis', 3),
    ('Gemini', 'تصویر و جستجو', 'Images and search', 3),
    ('DeepSeek', 'منطق و حساب', 'Reasoning', 2),
  ];

  List<(IconData, String, String, Color)> _tools(BuildContext context) => [
        (Icons.edit_note_rounded, context.tr('کپشن محصول', 'Product caption'), context.tr('از روی عکس یا توضیح کوتاه', 'From a photo or a short note'), const Color(0xFFFF2D73)),
        (Icons.insights_rounded, context.tr('خلاصه‌ی فروش هفته', "This week's sales"), context.tr('از گزارش‌های خود Inzo', "From Inzo's own reports"), const Color(0xFF0A84FF)),
        (Icons.support_agent_rounded, context.tr('جواب به مشتری ناراضی', 'Reply to an upset customer'), context.tr('مؤدبانه و حرفه‌ای', 'Calm and professional'), const Color(0xFFFF9500)),
        (Icons.campaign_rounded, context.tr('متن کمپین و تخفیف', 'Campaign copy'), context.tr('برای پیام گروهی', 'For bulk messages'), const Color(0xFF30C15A)),
      ];

  void _soon() {
    HapticFeedback.selectionClick();
    toast(context, context.tr('دستیار هوشمند به‌زودی فعال می‌شه', 'The AI assistant is coming soon'));
  }

  /// Opens a fresh full-screen chat (outside any project).
  void _newChat() {
    HapticFeedback.selectionClick();
    final store = context.store;
    final c = AiChat(id: 'c${DateTime.now().microsecondsSinceEpoch}', title: context.tr('گفتگوی جدید', 'New chat'));
    store.generalAi.chats.insert(0, c);
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => AiChatScreen(project: store.generalAi, chat: c, model: _models[_model].$1))).then((_) {
      if (c.messages.isEmpty) store.generalAi.chats.remove(c);
      store.saveAi();
      if (mounted) setState(() {});
    });
  }

  Future<void> _newProject() async {
    HapticFeedback.selectionClick();
    final store = context.store;
    final p = AiProject(id: 'p${DateTime.now().microsecondsSinceEpoch}', name: context.tr('پروژه‌ی جدید', 'New project'), emoji: ['🛍️', '📦', '🎯', '💬', '📈', '🌸'][store.projects.length % 6]);
    store.projects.insert(0, p);
    store.saveAi();
    await Navigator.of(context).push(CupertinoPageRoute(builder: (_) => ProjectScreen(project: p)));
    if (mounted) setState(() {});
  }

  Widget _projects() {
    final store = context.store;
    return SizedBox(
      height: 112,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        Tap(
          scale: 0.96,
          onTap: _newProject,
          child: Container(
            width: 110,
            margin: const EdgeInsetsDirectional.only(end: 10),
            decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(20), border: Border.all(color: C.line2)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.create_new_folder_rounded, color: C.accent, size: 28),
              const SizedBox(height: 8),
              AutoText(context.tr('پروژه‌ی جدید', 'New project'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.text2)),
            ]),
          ),
        ),
        for (final p in store.projects)
          Tap(
            scale: 0.96,
            onTap: () async {
              await Navigator.of(context).push(CupertinoPageRoute(builder: (_) => ProjectScreen(project: p)));
              if (mounted) setState(() {});
            },
            child: Container(
              width: 150,
              margin: const EdgeInsetsDirectional.only(end: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: C.group, borderRadius: BorderRadius.circular(20)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(p.emoji, style: const TextStyle(fontSize: 26)),
                const Spacer(),
                AutoText(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
                AutoText(context.tr('${num2(p.chats.length, true)} گفتگو · ${num2(p.files.length, true)} فایل', '${p.chats.length} chats · ${p.files.length} files'),
                    style: TextStyle(fontSize: 12, color: C.sub)),
              ]),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(children: [
        SafeArea(
        bottom: false,
        child: Column(children: [
          if (!widget.embedded) Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 16, 6),
            child: Row(children: [
              AutoText(context.tr('دستیار', 'Assistant'), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: C.ink, letterSpacing: -0.3)),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(10)),
                child: AutoText(context.tr('به‌زودی', 'Coming soon'), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: C.bg)),
              ),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, GlassTabBar.reserved + 96), children: [
              AutoText(
                context.tr('چت با بهترین مدل‌های هوش مصنوعی، بدون اشتراک جداگانه؛ و دستیاری که فروشگاهت رو می‌شناسه.',
                    'Chat with leading AI models without a separate subscription — and an assistant that knows your shop.'),
                style: TextStyle(fontSize: 14.5, color: C.sub, height: 1.6),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 74,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _models.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final m = _models[i];
                    final on = _model == i;
                    return Tap(
                      scale: 0.96,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _model = i);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: 128,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: on ? C.ink : C.field,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                          AutoText(m.$1, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: on ? C.bg : C.ink)),
                          const SizedBox(height: 2),
                          AutoText(fa ? m.$2 : m.$3, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: on ? C.bg.withAlpha(190) : C.sub)),
                        ]),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 22),
              AutoText(context.tr('پروژه‌ها', 'Projects'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.sub)),
              const SizedBox(height: 10),
              _projects(),
              const SizedBox(height: 22),
              AutoText(context.tr('برای کسب‌وکارت', 'For your business'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.sub)),
              const SizedBox(height: 10),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.95,
                children: [
                  for (final t in _tools(context))
                    Tap(
                      scale: 0.97,
                      onTap: _soon,
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: C.group, borderRadius: BorderRadius.circular(20)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(color: t.$4, borderRadius: BorderRadius.circular(11)),
                            child: Icon(t.$1, color: Colors.white, size: 20),
                          ),
                          const Spacer(),
                          AutoText(t.$2, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
                          const SizedBox(height: 2),
                          AutoText(t.$3, maxLines: 2, style: TextStyle(fontSize: 12, color: C.sub, height: 1.4)),
                        ]),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: C.pulseBg, borderRadius: BorderRadius.circular(16)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.info_outline_rounded, size: 18, color: C.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AutoText(
                      fa
                          ? 'هر مدل از سهمیه‌ی هوش مصنوعی اشتراکت استفاده می‌کنه (مدل ${_models[_model].$1}: ${num2(_models[_model].$4, true)} واحد برای هر پیام).'
                          : 'Each model uses your plan\'s AI quota (${_models[_model].$1}: ${_models[_model].$4} credit per message).',
                      style: TextStyle(fontSize: 13, color: C.botInk, height: 1.55),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        ]),
      ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, GlassTabBar.reserved + 10),
        child: Tap(
          scale: 0.99,
          onTap: _newChat,
          child: Container(
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(25)),
            child: Row(children: [
              Icon(Icons.auto_awesome_rounded, color: C.accent, size: 20),
              const SizedBox(width: 10),
              Expanded(child: AutoText(context.tr('از ${_models[_model].$1} بپرس…', 'Ask ${_models[_model].$1}…'), style: TextStyle(fontSize: 15.5, color: C.sub))),
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: C.line2, shape: BoxShape.circle),
                child: Icon(Icons.arrow_upward_rounded, size: 18, color: C.sub),
              ),
            ]),
          ),
        ),
      ),
        ),
      ]),
    );
  }
}

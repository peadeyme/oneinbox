import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../channels/telegram.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import '../store/store_screens.dart';
import '../server.dart';
import '../social/post_composer.dart';
import '../social/tg_channel_stats.dart';
import 'settings_screen.dart' show openChannelConnect;
import 'assistant_screen.dart';
import 'home_shell.dart';
import 'media_picker.dart';
import 'story_editor.dart';

/// Studio: publish posts and stories everywhere at once, plus the AI assistant.
class StudioScreen extends StatefulWidget {
  const StudioScreen({super.key});

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  int _seg = 0;

  @override
  Widget build(BuildContext context) {
    // Store and assistant can also be switched off from the admin panel (Features).
    // the store lives in Settings › Online store (one place, not two)
    const storeOn = false;
    // the assistant tab is always there: its own rules work without the AI
    final seg = (_seg == 1 && !storeOn) ? 0 : _seg;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 16, 0),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: AutoText(context.tr('استودیو', 'Studio'), maxLines: 1, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: C.ink, letterSpacing: -0.3)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<int>(
                groupValue: seg,
                backgroundColor: C.chip,
                thumbColor: C.card,
                onValueChanged: (v) {
                  if (v == null) return;
                  HapticFeedback.selectionClick();
                  FocusManager.instance.primaryFocus?.unfocus();
                  setState(() => _seg = v);
                },
                children: {
                  0: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7), child: AutoText(context.tr('انتشار', 'Publish'), style: TextStyle(fontSize: 13.5, color: C.ink))),
                  if (storeOn) 1: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7), child: AutoText(context.tr('فروشگاه', 'Store'), style: TextStyle(fontSize: 13.5, color: C.ink))),
                  2: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7), child: AutoText(context.tr('دستیار', 'Assistant'), style: TextStyle(fontSize: 13.5, color: C.ink))),
                },
              ),
            ),
          ),
          Expanded(child: seg == 0 ? const _Publish() : (seg == 1 ? const StoreHub(embedded: true) : const AssistantScreen(embedded: true))),
        ]),
      ),
    );
  }
}

class _Publish extends StatefulWidget {
  const _Publish();

  @override
  State<_Publish> createState() => _PublishState();
}

class _PublishState extends State<_Publish> {
  List<(String, bool)> _media = [];
  final _caption = TextEditingController();
  bool _story = false;
  bool _tgOn = true;
  bool _busy = false;
  String _storyLink = '';
  List<(int, DateTime, int, int)>? _stories;

  Future<void> _loadStories() async {
    final tg = _tg;
    if (tg == null) return;
    try {
      final s = await tg.myStories();
      if (mounted) setState(() => _stories = s);
    } catch (_) {}
  }

  Future<void> _viewers(int storyId) async {
    final tg = _tg;
    if (tg == null) return;
    final list = await tg.storyViewers(storyId);
    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(padding: const EdgeInsets.all(16), child: AutoText(context.tr('بازدیدکننده‌ها', 'Viewers'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink))),
            if (list.isEmpty) Padding(padding: const EdgeInsets.all(20), child: AutoText(context.tr('هنوز کسی ندیده', 'No views yet'), style: TextStyle(color: C.sub))),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final v in list)
                  ListTile(
                    title: AutoText(v.$1, textDirection: dirOf(v.$1), style: TextStyle(color: C.ink)),
                    trailing: v.$2 == null ? null : AutoText(v.$2!, style: const TextStyle(fontSize: 24)),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  TelegramAdapter? get _tg {
    final a = context.store.hub.adapterFor(Channel.tg);
    return a is TelegramAdapter && a.isLive ? a : null;
  }

  Future<void> _pick() async {
    final r = await pickMedia(context, sendLabel: context.tr('انتخاب', 'Done'), caption: false);
    if (r == null || !mounted || r.$1.isEmpty) return;
    if (_story) {
      final first = r.$1.first;
      if (first.$2) {
        setState(() => _media = [first]);
        return;
      }
      final edited = await Navigator.of(context).push<(String, String)>(MaterialPageRoute(builder: (_) => StoryEditor(path: first.$1)));
      if (edited == null || !mounted) return;
      setState(() {
        _media = [(edited.$1, false)];
        _storyLink = edited.$2;
      });
      return;
    }
    setState(() => _media = r.$1);
  }

  Future<void> _chooseChannels() async {
    final tg = _tg;
    if (tg == null) return;
    final store = context.store;
    final all = await tg.adminChannels();
    if (!mounted) return;
    if (all.isEmpty) {
      toast(context, context.tr('کانالی پیدا نشد که توش ادمین باشی', 'No channels where you are an admin'));
      return;
    }
    final picked = {...store.settings.tgPostChannels};
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(padding: const EdgeInsets.all(16), child: AutoText(context.tr('کانال‌های کسب‌وکار', 'Business channels'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink))),
            for (final ch in all)
              ListTile(
                leading: BrandIcon(channel: Channel.tg, size: 22),
                title: AutoText(ch.$2, textDirection: dirOf(ch.$2), style: TextStyle(color: C.ink)),
                trailing: Icon(picked.contains(ch.$1) ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: picked.contains(ch.$1) ? C.accent : C.sub3),
                onTap: () => set(() => picked.contains(ch.$1) ? picked.remove(ch.$1) : picked.add(ch.$1)),
              ),
            const SizedBox(height: 10),
          ]),
        ),
      ),
    );
    store.updateSettings((x) => x.tgPostChannels = picked.toList());
  }

  Future<void> _publish() async {
    final tg = _tg;
    final store = context.store;
    final fa = store.isFa;
    if (_media.isEmpty && (_story || _caption.text.trim().isEmpty)) {
      toast(context, context.tr('اول عکس یا ویدیو انتخاب کن', 'Pick a photo or video first'));
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _busy = true);
    final report = <(String, String?)>[];
    if (_tgOn && tg != null) {
      if (_story) {
        for (final m in _media) {
          final err = await tg.postStory(m.$1, m.$2, _caption.text.trim(), link: _storyLink);
          report.add((context.tr('استوری تلگرام', 'Telegram story'), err));
        }
      } else {
        final channels = store.settings.tgPostChannels;
        if (channels.isEmpty) report.add((context.tr('کانال تلگرام', 'Telegram channel'), fa ? 'کانالی انتخاب نشده' : 'No channel selected'));
        for (final id in channels) {
          final title = (TelegramService.I.chats[id]?['title'] ?? 'Telegram').toString();
          report.add((title, await tg.postToChannel(id, _media, _caption.text.trim())));
        }
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    HapticFeedback.mediumImpact();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.all(16), child: AutoText(context.tr('نتیجه‌ی انتشار', 'Publishing result'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink))),
          if (report.isEmpty) Padding(padding: const EdgeInsets.all(16), child: AutoText(context.tr('مقصدی فعال نبود', 'No destination was on'), style: TextStyle(color: C.sub))),
          for (final r in report)
            ListTile(
              leading: Icon(r.$2 == null ? Icons.check_circle_rounded : Icons.error_rounded, color: r.$2 == null ? const Color(0xFF30C15A) : C.red),
              title: AutoText(r.$1, style: TextStyle(color: C.ink)),
              subtitle: r.$2 == null ? null : AutoText(r.$2!, style: TextStyle(color: C.sub, fontSize: 12.5)),
            ),
          const SizedBox(height: 12),
        ]),
      ),
    );
    if (report.isNotEmpty && report.every((r) => r.$2 == null) && mounted) {
      setState(() {
        _media = [];
        _storyLink = '';
        _caption.clear();
      });
      if (_story) _loadStories();
    }
  }

  Widget _dest({required Widget icon, required String title, required String status, required Color statusColor, bool? value, ValueChanged<bool>? onChanged, VoidCallback? onTap, bool off = false}) {
    // not possible yet: shown quieter than what you can use
    if (off) {
      return Opacity(
        opacity: 0.45,
        child: _dest(icon: icon, title: title, status: status, statusColor: C.sub),
      );
    }
    return Tap(
      scale: 0.99,
      onTap: onTap ?? (value == null ? null : () => onChanged?.call(!value)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          SizedBox(width: 28, child: Center(child: icon)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: C.ink)),
              AutoText(status, style: TextStyle(fontSize: 12.5, color: statusColor)),
            ]),
          ),
          if (value != null) OiSwitch(value: value),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final tg = _tg;
    final channels = store.settings.tgPostChannels;
    final channelNames = channels.map((id) => (TelegramService.I.chats[id]?['title'] ?? '').toString()).where((t) => t.isNotEmpty).join('، ');

    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, GlassTabBar.reserved + 20), children: [
      Row(children: [
        for (final t in [(false, context.tr('پست', 'Post'), Icons.grid_view_rounded), (true, context.tr('استوری', 'Story'), Icons.amp_stories_rounded)])
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Tap(
                scale: 0.97,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _story = t.$1);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: 46,
                  decoration: BoxDecoration(color: _story == t.$1 ? C.accentFill : C.field, borderRadius: BorderRadius.circular(14)),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(t.$3, size: 19, color: _story == t.$1 ? Colors.white : C.text2),
                    const SizedBox(width: 6),
                    AutoText(t.$2, style: TextStyle(fontWeight: FontWeight.w700, color: _story == t.$1 ? Colors.white : C.text2)),
                  ]),
                ),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 14),
      // media strip (order = publishing order; first is the cover)
      SizedBox(
        height: 110,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          Tap(
            scale: 0.97,
            onTap: _pick,
            child: Container(
              width: 96,
              margin: const EdgeInsetsDirectional.only(end: 8),
              decoration: squircle(color: C.field, radius: 16),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.add_photo_alternate_rounded, color: C.accent, size: 28),
                const SizedBox(height: 6),
                AutoText(_media.isEmpty ? context.tr('انتخاب رسانه', 'Add media') : context.tr('تغییر', 'Change'), style: TextStyle(fontSize: 12.5, color: C.text2)),
              ]),
            ),
          ),
          for (var i = 0; i < _media.length; i++)
            Container(
              width: 96,
              margin: const EdgeInsetsDirectional.only(end: 8),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: C.field),
              child: Stack(fit: StackFit.expand, children: [
                _media[i].$2 ? Container(color: const Color(0xFF2A2A31), child: const Icon(Icons.videocam_rounded, color: Colors.white)) : Image.file(File(_media[i].$1), fit: BoxFit.cover),
                Positioned(
                  top: 6,
                  left: 6,
                  child: Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle),
                    child: AutoText('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
                  ),
                ),
              ]),
            ),
        ]),
      ),
      if (_media.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: AutoText(context.tr('ترتیب رو موقع انتخاب با نگه داشتن و کشیدن عوض کن؛ اولی کاوره.', 'Reorder by holding and dragging in the picker; the first is the cover.'),
              style: TextStyle(fontSize: 12, color: C.sub)),
        ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: squircle(color: C.field, radius: 16),
        child: TextField(textDirection: fieldDir(),
          controller: _caption,
          minLines: 3,
          maxLines: 8,
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          onChanged: (_) => setState(() {}),
          style: TextStyle(fontSize: 15.5, color: C.ink, height: 1.5),
          decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: context.tr('کپشن…', 'Caption…'), hintStyle: TextStyle(color: C.sub)),
        ),
      ),
      if (_caption.text.length > 1024)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: AutoText(context.tr('کپشن تلگرام حداکثر ۱۰۲۴ کاراکتره', 'Telegram captions are limited to 1024 characters'), style: TextStyle(fontSize: 12, color: C.amberText)),
        ),
      const SizedBox(height: 18),
      AutoText(context.tr('کجا منتشر بشه', 'Where to publish'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.sub)),
      const SizedBox(height: 8),
      Container(
        decoration: squircle(color: C.group, radius: 18),
        child: Column(children: [
          _dest(
            icon: BrandIcon(channel: Channel.tg, size: 22),
            title: _story ? context.tr('استوری تلگرام', 'Telegram story') : context.tr('کانال تلگرام', 'Telegram channel'),
            status: tg == null
                ? (context.store.isDemo ? context.tr('توی نسخه‌ی نمایشی چیزی منتشر نمی‌شه', 'Nothing is published in the demo') : context.tr('اول تلگرام رو وصل کن', 'Connect Telegram first'))
                : (_story ? context.tr('روی اکانت شخصی', 'On your own account') : (channelNames.isEmpty ? context.tr('برای انتخاب کانال بزن', 'Tap to choose channels') : channelNames)),
            statusColor: tg == null ? C.amberText : C.sub,
            value: tg == null ? null : _tgOn,
            onChanged: (v) => setState(() => _tgOn = v),
            onTap: tg != null && !_story ? _chooseChannels : null,
          ),
          Divider(height: 0.5, color: C.line2),
          // Instagram has its own composer (cover, carousel, reel, schedule): open it
          if (store.socialFor(Channel.ig) != null && Server.on('instagram'))
            _dest(
              icon: BrandIcon(channel: Channel.ig, size: 22),
              title: _story ? context.tr('استوری اینستاگرام', 'Instagram story') : context.tr('پست اینستاگرام', 'Instagram post'),
              status: context.tr('بزن تا با سازنده‌ی پست اینستاگرام منتشر کنی', 'Tap to publish with the Instagram composer'),
              statusColor: C.accent,
              onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => PostComposerScreen(kind: _story ? 2 : 0))),
            )
          else
            _dest(
              icon: BrandIcon(channel: Channel.ig, size: 22),
              title: _story ? context.tr('استوری اینستاگرام', 'Instagram story') : context.tr('پست اینستاگرام', 'Instagram post'),
              status: context.tr('اول اینستاگرام رو وصل کن', 'Connect Instagram first'),
              statusColor: C.amberText,
              onTap: () => openChannelConnect(context, Channel.ig),
            ),
          Divider(height: 0.5, color: C.line2),
          _dest(
            icon: BrandIcon(channel: Channel.wa, size: 22),
            title: _story ? context.tr('استاتوس واتس‌اپ', 'WhatsApp status') : context.tr('کانال واتس‌اپ', 'WhatsApp channel'),
            status: context.tr('واتس‌اپ فعلاً این امکان رو به برنامه‌ها نمی‌ده', 'WhatsApp does not allow this for apps yet'),
            statusColor: C.sub,
            off: true,
          ),
        ]),
      ),
      const SizedBox(height: 20),
      // nothing to publish yet → the button says so (faded)
      Builder(builder: (context) {
        final ready = _media.isNotEmpty || (!_story && _caption.text.trim().isNotEmpty);
        return AnimatedOpacity(
          opacity: _busy || !ready ? 0.45 : 1,
          duration: const Duration(milliseconds: 200),
          child: PrimaryButton(
            label: _busy ? context.tr('در حال انتشار…', 'Publishing…') : context.tr('انتشار', 'Publish'),
            icon: Icons.send_rounded,
            onTap: _busy || !ready ? () {} : _publish,
          ),
        );
      }),
      if (_story && tg != null) ...[
        const SizedBox(height: 22),
        Row(children: [
          Expanded(child: AutoText(context.tr('استوری‌های فعال', 'Active stories'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.sub))),
          Tap(onTap: _loadStories, child: Padding(padding: const EdgeInsets.all(6), child: Icon(Icons.refresh_rounded, size: 20, color: C.accent))),
        ]),
        const SizedBox(height: 6),
        if (_stories == null)
          Tap(
            onTap: _loadStories,
            child: Padding(padding: const EdgeInsets.all(10), child: AutoText(context.tr('نمایش آمار استوری‌ها', 'Show story stats'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w600))),
          )
        else if (_stories!.isEmpty)
          Padding(padding: const EdgeInsets.all(10), child: AutoText(context.tr('استوری فعالی نداری', 'No active stories'), style: TextStyle(color: C.sub)))
        else
          Container(
            decoration: squircle(color: C.group, radius: 18),
            child: Column(children: [
              for (final st in _stories!)
                ListTile(
                  onTap: () => _viewers(st.$1),
                  leading: Icon(Icons.amp_stories_rounded, color: C.accent),
                  title: AutoText(ago(st.$2, store.isFa), style: TextStyle(color: C.ink)),
                  subtitle: AutoText(context.tr('${num2(st.$3, true)} بازدید · ${num2(st.$4, true)} ری‌اکشن', '${st.$3} views · ${st.$4} reactions'), style: TextStyle(color: C.sub)),
                  trailing: Icon(Icons.chevron_right_rounded, color: C.sub3),
                ),
            ]),
          ),
      ],
      if (tg != null) ...[
        const SizedBox(height: 22),
        Tap(
          scale: 0.99,
          onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const TgChannelsPage())),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: squircle(color: C.group, radius: 18),
            child: Row(children: [
              Icon(Icons.insights_rounded, color: const Color(0xFF2AABEE)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  AutoText(context.tr('آمار کانال تلگرام', 'Telegram channel stats'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
                  AutoText(context.tr('بازدید پست‌ها و بهترین ساعت انتشار', 'Post views and the best time to post'), style: TextStyle(fontSize: 12.5, color: C.sub)),
                ]),
              ),
              Icon(context.isFa ? Icons.chevron_left_rounded : Icons.chevron_right_rounded, color: C.sub3),
            ]),
          ),
        ),
      ],
    ]);
  }
}

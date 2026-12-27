import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../channels/telegram.dart';
import '../data.dart';
import '../theme.dart';
import '../ui_kit.dart' show KeyboardBuilder;
import '../widgets.dart';
import '../store/store_screens.dart';
import '../server.dart';
import '../social/post_composer.dart';
import '../social/my_page.dart';
import '../social/social_api.dart';
import '../media/ig_media.dart';
import '../social/tg_channel_stats.dart';
import 'settings_screen.dart' show openChannelConnect;
import 'assistant_screen.dart';
import 'home_shell.dart';
import 'media_picker.dart';
import 'story_editor.dart';

/// Studio: publish posts and stories everywhere at once, plus the AI assistant.
class StudioScreen extends StatefulWidget {
  const StudioScreen({super.key});

  /// Another part of it, asked for from outside (0 publish · 3 my page · 2 assistant).
  static final want = ValueNotifier<int?>(null);

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  int _seg = 0;

  @override
  void initState() {
    super.initState();
    StudioScreen.want.addListener(_wanted);
    _wanted();
  }

  @override
  void dispose() {
    StudioScreen.want.removeListener(_wanted);
    super.dispose();
  }

  void _wanted() {
    final v = StudioScreen.want.value;
    if (v == null) return;
    StudioScreen.want.value = null;
    if (mounted) setState(() => _seg = v);
  }

  @override
  Widget build(BuildContext context) {
    // Store and assistant can also be switched off from the admin panel (Features).
    // the store lives in Settings › Online store (one place, not two)
    const storeOn = false;
    // the assistant tab is always there: its own rules work without the AI
    // «پیج من» (sales numbers, smart DMs, the shop's weekly plan) belongs to business mode
    final me = context.store.settings.personal;
    final seg = (_seg == 1 && !storeOn) || (_seg == 3 && me) ? 0 : _seg;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          // no big title: the segments are the header (more room for the work)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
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
                  0: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7), child: AutoText(context.tr('انتشار', 'Publish'), style: TextStyle(fontSize: 14, color: C.ink))),
                  if (!me) 3: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7), child: AutoText(context.tr('پیج من', 'My page'), style: TextStyle(fontSize: 14, color: C.ink))),
                  if (storeOn) 1: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7), child: AutoText(context.tr('فروشگاه', 'Store'), style: TextStyle(fontSize: 14, color: C.ink))),
                  2: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7), child: AutoText(context.tr('دستیار', 'Assistant'), style: TextStyle(fontSize: 14, color: C.ink))),
                },
              ),
            ),
          ),
          Expanded(
            child: switch (seg) {
              0 => const _Publish(),
              1 => const StoreHub(embedded: true),
              3 => const MyPageScreen(embedded: true),
              _ => const AssistantScreen(embedded: true),
            },
          ),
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
  bool _igOn = true;
  /// Instagram: '' = picked from the media (1 video → reel, 1 photo → post, 2–10 → carousel)
  String _igType = '';
  bool _igOwnCaption = false;
  final _igCaption = TextEditingController();
  String _progress = '';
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
    _igCaption.dispose();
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
            Padding(padding: const EdgeInsets.all(16), child: AutoText(context.store.settings.personal ? context.tr('کانال‌های من', 'My channels') : context.tr('کانال‌های کسب‌وکار', 'Business channels'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink))),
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

  bool get _igLive => context.store.socialFor(Channel.ig)?.isLive == true && Server.on('instagram');

  /// What Instagram gets: 'reel' | 'post' | 'carousel' (stories: 'story').
  String get _igAuto {
    if (_media.length > 1) return 'carousel';
    if (_media.length == 1 && _media.first.$2) return 'reel';
    return 'post';
  }

  String get _igKind => _story ? 'story' : (_igType.isEmpty ? _igAuto : _igType);

  /// Why Instagram can't take this (null = fine).
  String? _igProblem() {
    final k = _igKind;
    if (_media.isEmpty) return tl('اینستاگرام بدون عکس یا ویدیو پست نمی‌گیره', 'Instagram needs a photo or video');
    if (k == 'reel' && (_media.length != 1 || !_media.first.$2)) return tl('ریلز فقط یه ویدیو می‌خواد', 'A reel takes exactly one video');
    if (k == 'post' && _media.length != 1) return tl('پست تکی یه عکس یا ویدیو می‌خواد؛ برای چندتا «اسلایدی» رو بزن', 'A single post takes one item — pick Carousel for more');
    if (k == 'carousel' && (_media.length < 2 || _media.length > 10)) return tl('پست اسلایدی ۲ تا ۱۰ عکس/ویدیو می‌خواد', 'A carousel takes 2–10 items');
    if (k == 'story' && _media.length != 1) return tl('استوری یه عکس یا ویدیو می‌خواد', 'A story takes one item');
    final cap = (_igOwnCaption ? _igCaption.text : _caption.text).trim();
    if (cap.length > 2200) return tl('کپشن اینستاگرام حداکثر ۲۲۰۰ کاراکتره', 'Instagram captions are limited to 2,200 characters');
    return null;
  }

  Future<String?> _publishIg() async {
    final p = _igProblem();
    if (p != null) return p;
    try {
      final media = <Map<String, dynamic>>[];
      for (var i = 0; i < _media.length; i++) {
        if (mounted) setState(() => _progress = _media.length > 1 ? tl('آپلود ${faDigits('${i + 1}')} از ${faDigits('${_media.length}')}', 'Uploading ${i + 1} of ${_media.length}') : tl('آپلود…', 'Uploading…'));
        final (ready, why) = await IgMedia.prepare(_media[i].$1, photo: !_media[i].$2, video: _media[i].$2, audio: false);
        if (ready == null) return why;
        media.add({'url': await SocialApi.upload(ready), 'type': _media[i].$2 ? 'video' : 'image'});
      }
      if (mounted) setState(() => _progress = tl('در حال انتشار…', 'Publishing…'));
      await SocialApi.publish({
        'kind': switch (_igKind) { 'reel' => 'reel', 'story' => 'story', _ => 'post' },
        'caption': (_igOwnCaption ? _igCaption.text : _caption.text).trim(),
        'media': media,
        if (_igKind == 'reel') 'shareToFeed': true,
      });
      return null;
    } on ApiError catch (e) {
      return e.message;
    } catch (e) {
      return tl('منتشر نشد؛ اینترنت رو چک کن', 'Not published — check your internet');
    }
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
    if (_igOn && _igLive && mounted) {
      final name = switch (_igKind) {
        'reel' => context.tr('ریلز اینستاگرام', 'Instagram reel'),
        'story' => context.tr('استوری اینستاگرام', 'Instagram story'),
        'carousel' => context.tr('پست اسلایدی اینستاگرام', 'Instagram carousel'),
        _ => context.tr('پست اینستاگرام', 'Instagram post'),
      };
      report.add((name, await _publishIg()));
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _progress = '';
    });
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
              subtitle: r.$2 == null ? null : AutoText(r.$2!, style: TextStyle(color: C.sub, fontSize: 13)),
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
        _igCaption.clear();
        _igType = '';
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
              AutoText(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink)),
              AutoText(status, style: TextStyle(fontSize: 13, color: statusColor)),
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

    // 0.75 (19-12): the publish button stays in sight, just above the bottom bar (it used to sit under it)
    // C14 (19-12): while you type the caption the button steps aside (it came up over the text);
    // it's back as soon as the keyboard goes
    return KeyboardBuilder(builder: (context, kb) {
      final typing = kb > 0;
      return Stack(children: [
      _list(context, store, tg, channels, channelNames, typing: typing),
      if (!typing)
      Positioned(
        left: 0,
        right: 0,
        bottom: GlassTabBar.reserved,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [C.canvas.withValues(alpha: 0), C.canvas.withValues(alpha: 0.96)], stops: const [0, 0.35]),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Builder(builder: (context) {
              final ready = _media.isNotEmpty || (!_story && _caption.text.trim().isNotEmpty);
              final igOn = _igOn;
              final where = [if (_tg != null && channels.isNotEmpty) context.tr('تلگرام', 'Telegram'), if (igOn) context.tr('اینستاگرام', 'Instagram')];
              return AnimatedOpacity(
                opacity: _busy || !ready ? 0.45 : 1,
                duration: const Duration(milliseconds: 200),
                child: PrimaryButton(
                  label: _busy
                      ? (_progress.isNotEmpty ? _progress : context.tr('در حال انتشار…', 'Publishing…'))
                      : (where.isEmpty ? context.tr('انتشار', 'Publish') : context.tr('انتشار در ${where.join(' و ')}', 'Publish to ${where.join(' & ')}')),
                  icon: Icons.send_rounded,
                  onTap: _busy || !ready ? () {} : _publish,
                ),
              );
            }),
          ),
        ),
      ),
      ]);
    });
  }

  /// «۱ · عکس یا ویدیو»: the steps of publishing, numbered.
  Widget _step(BuildContext context, int n, String title, {String? trailing}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          AutoText('${num2(n, context.isFa)} · $title', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.sub2)),
          const Spacer(),
          if (trailing != null) AutoText(trailing, style: TextStyle(fontSize: 12, color: C.sub)),
        ]),
      );

  Widget _list(BuildContext context, AppState store, TelegramAdapter? tg, List<dynamic> channels, String channelNames, {bool typing = false}) {
    return ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, typing ? 24 : GlassTabBar.reserved + 84), children: [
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
      _step(context, 1, context.tr('عکس یا ویدیو', 'Photo or video')),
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
                AutoText(_media.isEmpty ? context.tr('انتخاب رسانه', 'Add media') : context.tr('تغییر', 'Change'), style: TextStyle(fontSize: 13, color: C.text2)),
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
                    child: AutoText('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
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
      const SizedBox(height: 16),
      _step(context, 2, context.tr('کپشن', 'Caption'), trailing: '${num2(_caption.text.characters.length, context.isFa)} / ${context.isFa ? '۲٬۲۰۰' : '2,200'}'),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: squircle(color: C.field, radius: 16),
        child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
          controller: _caption,
          minLines: 3,
          maxLines: 8,
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          onChanged: (_) => setState(() {}),
          style: TextStyle(fontSize: 16, color: C.ink, height: 1.5),
          decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf(context.tr('کپشن…', 'Caption…')), hintStyle: TextStyle(color: C.sub)),
        )),
      ),
      if (_caption.text.length > 1024)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: AutoText(context.tr('کپشن تلگرام حداکثر ۱۰۲۴ کاراکتره', 'Telegram captions are limited to 1024 characters'), style: TextStyle(fontSize: 12, color: C.amberText)),
        ),
      const SizedBox(height: 18),
      _step(context, 3, context.tr('کجا منتشر بشه', 'Where to publish')),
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
          if (_igLive)
            _dest(
              icon: BrandIcon(channel: Channel.ig, size: 22),
              title: _story ? context.tr('استوری اینستاگرام', 'Instagram story') : context.tr('اینستاگرام', 'Instagram'),
              // C33: «with Telegram» only when Telegram is really connected here
              status: _media.isEmpty
                  ? (tg != null
                      ? context.tr('همزمان با تلگرام منتشر می‌شه', 'Goes out together with Telegram')
                      : context.tr('اول عکس یا ویدیو رو انتخاب کن', 'Pick a photo or video first'))
                  : (_igProblem() ?? context.tr('آماده', 'Ready')),
              statusColor: _media.isNotEmpty && _igProblem() != null ? C.amberText : C.sub,
              value: _igOn,
              onChanged: (v) => setState(() => _igOn = v),
            )
          else
            _dest(
              icon: BrandIcon(channel: Channel.ig, size: 22),
              title: _story ? context.tr('استوری اینستاگرام', 'Instagram story') : context.tr('اینستاگرام', 'Instagram'),
              status: context.tr('اول اینستاگرام رو وصل کن', 'Connect Instagram first'),
              statusColor: C.amberText,
              onTap: () => openChannelConnect(context, Channel.ig),
            ),
          if (_igLive && _igOn && !_story) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(54, 0, 14, 10),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final t in [('post', context.tr('پست', 'Post')), ('reel', context.tr('ریلز', 'Reel')), ('carousel', context.tr('اسلایدی', 'Carousel'))])
                  ChoiceChip(
                    label: AutoText(t.$2 + (_igType.isEmpty && _igAuto == t.$1 ? context.tr(' (خودکار)', ' (auto)') : ''), style: TextStyle(fontSize: 13, color: _igKind == t.$1 ? Colors.white : C.ink)),
                    selected: _igKind == t.$1,
                    selectedColor: C.accent,
                    backgroundColor: C.field,
                    showCheckmark: false,
                    side: BorderSide.none,
                    onSelected: (_) => setState(() => _igType = _igAuto == t.$1 ? '' : t.$1),
                  ),
              ]),
            ),
          ],
          if (_igLive && _igOn) ...[
            Divider(height: 0.5, color: C.line2),
            _dest(
              icon: Icon(Icons.short_text_rounded, color: C.sub),
              title: context.tr('کپشن جدا برای اینستاگرام', 'A separate Instagram caption'),
              status: context.tr('خاموش: همون کپشن بالا', 'Off: the same caption as above'),
              statusColor: C.sub,
              value: _igOwnCaption,
              onChanged: (v) => setState(() => _igOwnCaption = v),
            ),
            if (_igOwnCaption)
              Container(
                margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: squircle(color: C.field, radius: 14),
                child: Directionality(textDirection: fieldDir(), child: TextField(
                  textDirection: fieldDir(),
                  controller: _igCaption,
                  minLines: 2,
                  maxLines: 6,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 15, color: C.ink, height: 1.5),
                  decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hintOf(context.tr('کپشن اینستاگرام…', 'Instagram caption…')), hintStyle: TextStyle(color: C.sub)),
                )),
              ),
            Divider(height: 0.5, color: C.line2),
            // cover, tags, collaborators, first comment, schedule: the full composer
            _dest(
              icon: Icon(Icons.tune_rounded, color: C.sub),
              title: context.tr('بیشتر', 'More'),
              status: context.tr('کاور، تگ، همکار، کامنت اول، زمان‌بندی', 'Cover, tags, collaborators, first comment, schedule'),
              statusColor: C.sub,
              onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => PostComposerScreen(kind: _story ? 2 : (_igKind == 'reel' ? 1 : 0)))),
            ),
          ],
        ]),
      ),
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
                  AutoText(context.tr('بازدید پست‌ها و بهترین ساعت انتشار', 'Post views and the best time to post'), style: TextStyle(fontSize: 13, color: C.sub)),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, color: C.sub3),
            ]),
          ),
        ),
      ],
    ]);
  }
}

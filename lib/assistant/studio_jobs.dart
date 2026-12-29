import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ai/privacy.dart';
import '../ai/seller_brain.dart' show FindItem, GuardFacts, ProductFinder, ReplyGuard;
import '../app_state.dart';
import '../data.dart';
import '../media.dart';
import '../media/small_picture.dart';
import '../server.dart';
import '../social/ice_breakers.dart';
import '../social/insights.dart';
import '../social/page_manager.dart';
import '../social/post_composer.dart';
import '../social/social_api.dart';
import '../social/week_plan.dart';
import '../store/site.dart';
import '../widgets.dart' show jalaliLabel;
import 'brain.dart';
import 'chat_ai.dart' show faNumbers;
import 'jobs.dart';

/// Text written by the AI for the Studio: one place for the consent, the AI switch and the count.
class StudioAi {
  StudioAi._();

  static Future<void> ready(AppState store, {required bool fa, String feature = 'caption'}) async {
    if (store.settings.aiOff) throw ApiError(403, 'ai_off', fa ? 'هوش مصنوعی رو از «حریم خصوصی» خاموش کردی' : 'AI is off (Privacy)');
    if (!await AiPrivacy.ensure(fa: store.isFa)) throw ApiError(403, 'no_consent', fa ? 'بدون موافقتت چیزی برای هوش مصنوعی فرستاده نمی‌شه' : 'Nothing goes to AI without your OK');
    if (!store.spendAi(feature: feature)) throw ApiError(402, 'no_ai', fa ? 'سهم هوش مصنوعی این ماهت تموم شده' : 'You’re out of AI this month');
  }

  static Future<String> write(AppState store, String prompt, {required bool fa, String feature = 'caption', bool first = true}) async {
    if (first) await ready(store, fa: fa, feature: feature);
    final j = await Server.call('POST', '/assistant/chat', body: {
      'task': 'write',
      'feature': feature,
      'lang': fa ? 'fa' : 'en',
      'mode': 'chat',
      'messages': [
        {'role': 'user', 'content': prompt},
      ],
    }, wait: const Duration(seconds: 60));
    final t = ((j['message'] as Map?)?['content'] ?? '').toString().trim();
    if (t.isEmpty) throw ApiError(502, 'empty', fa ? 'جوابی نیومد؛ دوباره امتحان کن' : 'No answer — try again');
    return t;
  }

  static Map<String, dynamic>? json(String t) {
    final a = t.indexOf('{'), b = t.lastIndexOf('}');
    if (a < 0 || b <= a) return null;
    try {
      final v = jsonDecode(t.substring(a, b + 1));
      return v is Map ? Map<String, dynamic>.from(v) : null;
    } catch (_) {
      return null;
    }
  }
}

/// The caption being worked on: its versions, and what it's about.
class CaptionDraft {
  CaptionDraft({required this.versions, this.about = '', this.productId, this.shows = ''}) : at = DateTime.now();

  final List<(String, String)> versions;
  final String about, shows;
  final String? productId;
  DateTime at;
  int pick = 0;

  String get text => versions.isEmpty ? '' : versions[pick.clamp(0, versions.length - 1)].$2;
  String get label => versions.isEmpty ? '' : versions[pick.clamp(0, versions.length - 1)].$1;

  static CaptionDraft? last;
  static bool get fresh => last != null && DateTime.now().difference(last!.at).inMinutes < 30;
}

/// C2, C3: captions, from the shop's real product and the page's own way of writing. A price or a
/// promise that isn't the shop's own never gets into one (the seller's own guard checks it).
class Captions {
  Captions._();

  static const kinds = [('warm', 'صمیمی', 'Warm'), ('sell', 'فروش', 'Selling'), ('short', 'کوتاه', 'Short')];

  static SiteProduct? product(AppState store, String about) {
    if (about.trim().isEmpty || store.settings.personal) return null;
    final r = ProductFinder.rank([for (final p in store.products) FindItem(id: p.id, name: p.name, category: p.category, colors: [for (final c in p.colors) c.name])], [(about, 1.0)]);
    return r.isEmpty || r.first.$2 < 3 ? null : store.productById(r.first.$1.id);
  }

  static GuardFacts _facts(AppState store, SiteProduct? p, String about, String shows) {
    final s = store.settings;
    // personal: nothing of the shop is known here
    if (s.personal) return GuardFacts(prices: const [], ships: const [], freeOver: 0, text: [about, shows].join('\n'));
    return GuardFacts(
      prices: p == null ? const [] : [p.price, if (p.comparePrice > 0) p.comparePrice],
      ships: [for (final e in s.shipMethods) e.price],
      freeOver: s.freeShipOver,
      text: [about, shows, s.shopFactsFa(), if (p != null) ...[p.name, p.description, '${p.price}']].join('\n'),
    );
  }

  static String _about(AppState store, SiteProduct? p, String about, String shows) {
    final s = store.settings;
    final old = [
      for (final m in (SocialApi.lastMedia?.posts ?? const <SocialMedia>[]).where((m) => m.caption.trim().length > 20).take(4)) '- «${_cut(m.caption, 220)}»',
    ];
    return [
      if (s.personal) 'این پیج شخصیه، نه فروشگاه: هیچ محصول، قیمت یا دعوت به خریدی ننویس.'
      else 'فروشگاه: ${s.storeName.isEmpty ? '—' : s.storeName}${s.bizAbout.trim().isEmpty ? '' : ' · ${_cut(s.bizAbout, 500)}'}',
      if (!s.personal && s.shopFactsFa().isNotEmpty) 'اطلاعات فروشگاه: ${_cut(s.shopFactsFa(), 600)}',
      if (p != null)
        'محصول: ${p.name} · قیمت ${p.price} تومان${p.comparePrice > p.price ? ' (قبلاً ${p.comparePrice})' : ''}${p.colors.isEmpty ? '' : ' · رنگ‌ها: ${p.colors.map((c) => c.name).join('، ')}'}${p.sizes.isEmpty ? '' : ' · سایزها: ${p.sizes.join('، ')}'}${p.description.trim().isEmpty ? '' : '\nتوضیح محصول: ${_cut(p.description, 600)}'}',
      if (about.trim().isNotEmpty && p == null) 'موضوع پست: ${_cut(about, 300)}',
      if (shows.isNotEmpty) 'تو عکس دیده می‌شه: ${_cut(shows, 400)}',
      if (old.isNotEmpty) 'چند کپشن قبلی همین پیج (لحنش همینه):\n${old.join('\n')}',
    ].join('\n');
  }

  static String _cut(String s, int n) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length > n ? '${t.substring(0, n)}…' : t;
  }

  static const _rules = 'قانون‌ها:\n'
      '- فقط از همین اطلاعات استفاده کن؛ قیمت، تخفیف، جنس، ارسال رایگان یا قولی که اینجا نیست ننویس.\n'
      '- فارسی روان و خودمونی، با لحن خود همین پیج؛ شروعش یه جمله‌ی گیرا، آخرش یه دعوت ساده (دایرکت یا کامنت).\n'
      '- هشتگ‌ها خط آخر، ۴ تا ۷ تا و مرتبط.\n'
      '- فقط JSON بده، بدون هیچ متن دیگه‌ای.';

  static Future<CaptionDraft> write(AppState store, String about, {required bool fa, String shows = '', String how = ''}) async {
    await StudioAi.ready(store, fa: fa);
    if (SocialApi.lastMedia == null && store.socialFor(Channel.ig)?.isLive == true) {
      try {
        await SocialApi.media().timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
    final p = product(store, about);
    final f = _facts(store, p, about, shows);
    final ask = [
      _about(store, p, about, shows),
      '',
      'سه کپشن اینستاگرام برای این پست بنویس: warm = صمیمی و گرم؛ sell = ${store.settings.personal ? 'جذاب و گیرا' : 'فروشنده و قانع‌کننده'}؛ short = خیلی کوتاه (حداکثر دو خط)${how.isEmpty ? '' : '؛ همه‌شون ${StudioJobs.howFa(how)}'}.',
      _rules,
      'قالب: {"warm":"","sell":"","short":""}',
    ].join('\n');
    var j = StudioAi.json(await StudioAi.write(store, ask, fa: fa, first: false));
    final bad = [for (final k in kinds) ...ReplyGuard.check('${j?[k.$1] ?? ''}', f)];
    if (j == null || bad.isNotEmpty) {
      j = StudioAi.json(await StudioAi.write(store, '$ask\n${bad.isEmpty ? 'فقط JSON.' : ReplyGuard.retry(bad)}', fa: fa, first: false)) ?? j;
    }
    final out = <(String, String)>[];
    for (final (k, l, e) in kinds) {
      var t = '${j?[k] ?? ''}'.trim();
      if (ReplyGuard.check(t, f).isNotEmpty) t = _strip(t, f);
      final catchy = k == 'sell' && store.settings.personal;
      if (t.isNotEmpty) out.add((catchy ? (fa ? 'جذاب' : 'Catchy') : (fa ? l : e), faNumbers(t)));
    }
    if (out.isEmpty) throw ApiError(502, 'bad', fa ? 'کپشن درست نوشته نشد؛ دوباره بگو' : 'The caption didn’t come out right — try again');
    return CaptionDraft.last = CaptionDraft(versions: out, about: about, productId: p?.id, shows: shows);
  }

  /// Line by line, so the shape of the caption stays.
  static String _strip(String t, GuardFacts f) => [for (final l in t.split('\n')) if (l.trim().isEmpty) '' else ReplyGuard.check(l, f).isEmpty ? l : ReplyGuard.strip(l, f)].join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();

  static Future<CaptionDraft> change(AppState store, CaptionDraft d, String how, {required bool fa}) async {
    if (how == 'notags') {
      final t = d.text.split('\n').map((l) => l.replaceAll(RegExp(r'#[^\s#]+'), '').trimRight()).join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
      return _put(d, t);
    }
    final p = d.productId == null ? null : store.productById(d.productId!);
    final f = _facts(store, p, d.about, d.shows);
    final ask = 'این کپشن اینستاگرام رو ${StudioJobs.howFa(how)}. چیزی که تو متن یا اطلاعات زیر نیست اضافه نکن. فقط خود کپشن رو بده.\n\n${_about(store, p, d.about, d.shows)}\n\nکپشن:\n${d.text}';
    var t = (await StudioAi.write(store, ask, fa: fa)).replaceAll(RegExp(r'^["«“]+|["»”]+$'), '').trim();
    if (ReplyGuard.check(t, f).isNotEmpty) t = _strip(t, f);
    if (t.isEmpty) return d;
    return _put(d, faNumbers(t));
  }

  static CaptionDraft _put(CaptionDraft d, String t) {
    final i = d.pick.clamp(0, d.versions.length - 1);
    final n = CaptionDraft(versions: [for (var k = 0; k < d.versions.length; k++) k == i ? (d.versions[k].$1, t) : d.versions[k]], about: d.about, productId: d.productId, shows: d.shows)..pick = i;
    return CaptionDraft.last = n;
  }

  /// C3: what's in the photo (the photo goes to the AI once, made small, and isn't kept).
  static Future<String> look(AppState store, List<String> paths, {required bool fa}) async {
    if (!store.settings.aiOff && !await AiPrivacy.ensurePhoto(fa: store.isFa)) throw ApiError(403, 'no_consent', fa ? 'بدون موافقتت عکسی فرستاده نمی‌شه' : 'No photo is sent without your OK');
    await StudioAi.ready(store, fa: fa, feature: 'vision');
    final pics = <String>[];
    for (final p in paths.take(4)) {
      final x = await smallPicture(p);
      if (x != null) pics.add(x);
    }
    if (pics.isEmpty) throw ApiError(422, 'bad_input', fa ? 'عکس باز نشد' : 'The photo didn’t open');
    final j = await Server.call('POST', '/assistant/see', body: {'ask': 'caption', 'pics': pics}, wait: const Duration(seconds: 45));
    return ((j['see'] as Map?)?['shows'] ?? '').toString().trim();
  }
}

/// C5: the smart DM that sat on a new post by itself: said once, with «این نبود».
class NextBound {
  NextBound(this.rule, this.post, this.title, this.thumb, this.late, this.at);
  final int rule, late;
  final String post, title;
  final String? thumb;
  final DateTime at;

  static final last = ValueNotifier<NextBound?>(null);
  static const _k = 'next_bound_v1';

  Map<String, dynamic> toJson() => {'rule': rule, 'post': post, 'title': title, 'thumb': thumb, 'late': late, 'at': at.toIso8601String()};

  static NextBound? from(Map<String, dynamic> j, [DateTime? at]) {
    final r = j['rule'] is num ? (j['rule'] as num).toInt() : int.tryParse('${j['rule']}') ?? 0;
    if (r <= 0) return null;
    final u = '${j['thumb'] ?? ''}';
    return NextBound(r, '${j['post'] ?? ''}', '${j['title'] ?? ''}', u.startsWith('http') ? u : null, j['late'] is num ? (j['late'] as num).toInt() : 0, at ?? DateTime.tryParse('${j['at']}') ?? DateTime.now());
  }

  static Future<void> came(Map<String, dynamic> j, DateTime at) async {
    final n = from(j, at);
    if (n == null || DateTime.now().difference(at).inHours > 48) return;
    last.value = n;
    await (await SharedPreferences.getInstance()).setString(_k, jsonEncode(n.toJson()));
  }

  static Future<void> load() async {
    if (last.value != null) return;
    try {
      final s = (await SharedPreferences.getInstance()).getString(_k);
      final n = s == null ? null : from(Map<String, dynamic>.from(jsonDecode(s) as Map));
      if (n != null && DateTime.now().difference(n.at).inHours < 48) last.value = n;
    } catch (_) {}
  }

  /// «درسته» (seen).
  static Future<void> ok() async {
    last.value = null;
    await (await SharedPreferences.getInstance()).remove(_k);
  }

  static Future<void> wrong() async {
    final n = last.value;
    if (n == null) return;
    await SocialApi.nextWrong(n.rule);
    await ok();
  }
}

/// The jobs of the Studio and the Instagram page (C1–C10).
class StudioJobs {
  StudioJobs(this.store, this.fa, this.a);
  final AppState store;
  final bool fa;
  final Map<String, dynamic> a;

  String t(String f, String e) => fa ? f : e;
  String s(String k) => '${a[k] ?? ''}'.trim();
  String d(Object x) => fa ? faDigits('$x') : '$x';

  /// Set by the app: a part of the Studio (0 publish, 2 assistant, 3 page), and the photo tools.
  static void Function(int seg)? goStudio;
  static void Function(String kind)? tool;

  static String howFa(String how) => switch (how) {
        'warm' => 'صمیمی‌تر و خودمونی‌تر کن',
        'formal' => 'رسمی‌تر و محترمانه‌تر کن',
        'short' => 'کوتاه‌تر کن (حداکثر سه خط)',
        'long' => 'کامل‌تر کن',
        'sell' => 'فروشنده‌تر و جذاب‌تر کن',
        'noprice' => 'بدون قیمت بنویس (هیچ عدد قیمتی توش نباشه)',
        'again' => 'از نو و یه جور دیگه بنویس',
        _ => how,
      };

  static String when(DateTime at, bool fa) {
    final n = DateTime.now();
    final days = DateTime(at.year, at.month, at.day).difference(DateTime(n.year, n.month, n.day)).inDays;
    final h = hhmm(at.hour * 60 + at.minute, fa);
    final day = days == 0 ? (fa ? (at.hour >= 18 ? 'امشب' : 'امروز') : 'today') : (days == 1 ? (fa ? 'فردا' : 'tomorrow') : (fa ? jalaliLabel(at) : '${at.month}/${at.day}'));
    return fa ? '$day ساعت $h' : '$day at $h';
  }

  DateTime? _at(String k) {
    final x = DateTime.tryParse(s(k));
    return x == null ? null : x.toLocal();
  }

  bool get _pageLive => store.socialFor(Channel.ig)?.isLive == true && Server.on('instagram');
  JobOut get _noPage => JobOut(t('اول پیج اینستاگرامت رو وصل کن', 'Connect your Instagram page first'), bad: true, open: goStudio == null ? null : (_) => goStudio!(3));

  Future<JobOut?> run(String id) async {
    try {
      return await switch (id) {
        'caption' => _caption(),
        'caption_change' => _captionChange(),
        'caption_use' || 'post_new' => _compose(id),
        'scheduled' => _scheduled(),
        'post_move' => _move(),
        'week_plan' => _week(),
        'week_idea' => _idea(),
        'reel_script' => _reel(),
        'photo_tool' => _photo(),
        'page_report' || 'page_best' || 'page_time' || 'page_change' => _page(id),
        'dm_next' => _dmNext(),
        'dm_post' => _dmPost(),
        'dm_off' => _dmOff(),
        'dm_wrong' => _dmWrong(),
        'dm_stats' => _dmStats(),
        'comments_answer' => _answerComments(),
        'comments_price' => _priceAsked(),
        'page_welcome' => Future.value(_pageLive ? JobOut(t('باشه', 'OK'), open: (n) => n.push(CupertinoPageRoute<void>(builder: (_) => const IceBreakersScreen()))) : _noPage),
        _ => Future<JobOut?>.value(),
      };
    } on ApiError catch (e) {
      return JobOut(e.message, bad: true);
    } catch (_) {
      return JobOut(t('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'), bad: true);
    }
  }

  // ───── captions ─────

  JobOut _showCaption(CaptionDraft c, String say) => JobOut(
        say,
        note: c.text,
        copy: c.text,
        chips: [
          for (var i = 0; i < c.versions.length; i++)
            if (i != c.pick) (t('نسخه‌ی ${c.versions[i].$1}', '${c.versions[i].$1} version'), 'job:caption_change:how=v$i'),
          (t('بذارش رو پست', 'Put it on a post'), 'job:caption_use:'),
          (t('کوتاه‌ترش کن', 'Shorter'), 'job:caption_change:how=short'),
          if (c.text.contains('#')) (t('بدون هشتگ', 'No hashtags'), 'job:caption_change:how=notags'),
        ],
        data: {'caption': c.text, 'versions': [for (final v in c.versions) v.$1]},
      );

  Future<JobOut> _caption() async {
    var shows = '';
    if (s('photo') == 'pick') {
      final p = await Media.pick(camera: false);
      if (p == null) return JobOut(t('عکسی انتخاب نشد', 'No photo picked'), bad: true);
      shows = await Captions.look(store, [p], fa: fa);
    }
    final about = s('about').isEmpty ? s('product') : s('about');
    if (about.isEmpty && shows.isEmpty) {
      final me = store.settings.personal;
      return JobOut(me ? t('درباره‌ی چی بنویسم؟ موضوع پست رو بگو', 'About what? Say the idea') : t('برای چی بنویسم؟ اسم محصول یا موضوع پست رو بگو', 'About what? Say the product or the idea'), chips: [
        (t('از روی یه عکس', 'From a photo'), 'job:caption:photo=pick'),
        if (!me) for (final p in store.products.where((p) => p.active && p.inStock).take(4)) (p.name, 'job:caption:about=${p.name}'),
      ]);
    }
    final c = await Captions.write(store, about, fa: fa, shows: shows, how: s('how'));
    if (c.productId != null) JobMemory.product(c.productId!);
    return _showCaption(c, t('سه مدل نوشتم؛ این «${c.label}»ه:', 'Three versions; this is the ${c.label} one:'));
  }

  Future<JobOut> _captionChange() async {
    final c = CaptionDraft.last;
    if (c == null || !CaptionDraft.fresh) return JobOut(t('کپشنی که تازه نوشته باشم نیست؛ بگو «برام کپشن بنویس»', 'No fresh caption — say “write me a caption”'), bad: true);
    final how = s('how');
    final v = RegExp(r'^v(\d)$').firstMatch(how);
    if (v != null) {
      c.pick = int.parse(v[1]!).clamp(0, c.versions.length - 1);
      c.at = DateTime.now();
      return _showCaption(c, t('این نسخه‌ی «${c.label}»ه:', 'The ${c.label} version:'));
    }
    final n = await Captions.change(store, c, how, fa: fa);
    return _showCaption(n, t('عوضش کردم:', 'Changed:'));
  }

  Future<JobOut> _compose(String id) async {
    if (!_pageLive) return _noPage;
    final at = _at('at');
    final kind = switch (s('kind')) { 'reel' => 1, 'story' => 2, _ => 0 };
    final cap = CaptionDraft.fresh && kind != 2 ? CaptionDraft.last!.text : (s('caption').isEmpty ? null : s('caption'));
    return JobOut(
      at == null
          ? t('صفحه‌ی انتشار رو باز کردم؛ عکس یا ویدیو رو بذار، «انتشار» با خودته', 'The composer is open; add the photo or video — publishing is yours')
          : t('${when(at, true)} گذاشتم؛ عکس یا ویدیو رو اضافه کن و «زمان‌بندی» رو بزن', 'Set for ${when(at, false)}; add the media and tap Schedule'),
      open: (n) => n.push(CupertinoPageRoute<void>(builder: (_) => PostComposerScreen(kind: kind, caption: cap, when: at, telegram: s('tg') == 'yes'))),
    );
  }

  Future<JobOut> _scheduled() async {
    if (!_pageLive) return _noPage;
    final l = (await SocialApi.scheduled())..sort((x, y) => (x.at ?? DateTime(2100)).compareTo(y.at ?? DateTime(2100)));
    final cancel = s('cancel');
    if (cancel.isNotEmpty) {
      final p = l.where((x) => x.id == cancel).firstOrNull;
      if (p == null) return JobOut(t('این پست دیگه تو صف نیست', 'It isn’t scheduled any more'), bad: true);
      return JobOut(t('این پست زمان‌بندی‌شده لغو بشه؟', 'Cancel this scheduled post?'),
          ask: JobAsk('${p.at == null ? '' : '${when(p.at!.toLocal(), fa)}\n'}${Captions._cut(p.caption, 160)}', () async {
            await SocialApi.cancelScheduled(p.id);
            return JobDone(t('لغو شد', 'Cancelled'));
          }));
    }
    if (l.isEmpty) return JobOut(t('هیچ پستی زمان‌بندی نشده', 'Nothing is scheduled'), chips: [(t('یه پست بذار', 'New post'), 'job:post_new:')]);
    _shown = l.length == 1 ? l.first.id : '';
    String line(ScheduledPost p) => '${p.at == null ? '' : '${when(p.at!.toLocal(), fa)} · '}${switch (p.kind) { 'reel' => t('ریلز', 'Reel'), 'story' => t('استوری', 'Story'), _ => t('پست', 'Post') }}${p.caption.trim().isEmpty ? '' : ' · ${Captions._cut(p.caption, 50)}'}';
    return JobOut(t('${d(l.length)} پست تو صفه', '${l.length} scheduled'),
        note: l.take(8).map(line).join('\n'), chips: [for (final p in l.take(2)) (t('لغو ${p.at == null ? '' : when(p.at!.toLocal(), true)}', 'Cancel ${p.at == null ? '' : when(p.at!.toLocal(), false)}'), 'job:scheduled:cancel=${p.id}')]);
  }

  /// The scheduled post last shown (or the nearest one), at another time.
  static String _shown = '';

  Future<JobOut> _move() async {
    if (!_pageLive) return _noPage;
    final l = (await SocialApi.scheduled()).where((x) => x.at != null).toList()..sort((x, y) => x.at!.compareTo(y.at!));
    if (l.isEmpty) return JobOut(t('هیچ پستی زمان‌بندی نشده', 'Nothing is scheduled'), chips: [(t('یه پست بذار', 'New post'), 'job:post_new:')]);
    var at = _at('at');
    if (at == null) return JobOut(t('برای کی؟ مثلاً «فردا ساعت ۹ شب»', 'For when? Like “tomorrow at 9 pm”'));
    final id = s('id').isEmpty ? _shown : s('id');
    final p = l.where((x) => x.id == id).firstOrNull ?? (l.length == 1 ? l.first : null);
    if (p == null) {
      return JobOut(t('کدومشون؟', 'Which one?'), chips: [
        for (final x in l.take(5)) ('${when(x.at!.toLocal(), fa)}${x.caption.trim().isEmpty ? '' : ' · ${Captions._cut(x.caption, 18)}'}', 'job:post_move:id=${x.id};at=${at.toIso8601String()}${s('day').isEmpty ? '' : ';day=yes'}'),
      ]);
    }
    final was = p.at!.toLocal();
    if (s('day') == 'yes') at = DateTime(at.year, at.month, at.day, was.hour, was.minute);
    if (!at.isAfter(DateTime.now().add(const Duration(minutes: 12)))) return JobOut(t('این زمان گذشته یا خیلی نزدیکه', 'That time has passed or is too close'), bad: true);
    final to = at;
    return JobOut(t('زمان این پست عوض بشه؟', 'Move this post?'),
        ask: JobAsk('${when(was, fa)} ← ${when(to, fa)}${p.caption.trim().isEmpty ? '' : '\n${Captions._cut(p.caption, 120)}'}'.replaceFirst('←', fa ? '←' : '→'), () async {
          await SocialApi.moveScheduled(p.id, to);
          _shown = p.id;
          return JobDone(t('رفت برای ${when(to, true)}', 'Moved to ${when(to, false)}'), undo: () => unawaited(SocialApi.moveScheduled(p.id, was)));
        }));
  }

  // ───── the week, the reel, the photo tools ─────

  Future<(SocialMediaList, PageReport)> _numbers() async {
    final m = await SocialApi.media();
    final i = await SocialApi.insights().then<Map<String, dynamic>?>((v) => v, onError: (_) => null);
    return (m, PageReport.build(m, i));
  }

  Future<JobOut> _week() async {
    var p = await WeekPlan.load();
    if (p == null || p.stale) {
      if (!_pageLive) return _noPage;
      await StudioAi.ready(store, fa: fa, feature: 'plan');
      final (m, r) = await _numbers();
      p = await WeekPlanner.make(store, m, r);
      await p.save();
    }
    final l = p.days.where((x) => !x.at.isBefore(DateTime.now().subtract(const Duration(hours: 12)))).toList();
    return JobOut(t('برنامه‌ی این هفته آماده‌ست', 'This week’s plan is ready'),
        note: [
          for (final x in l) '${when(x.at, fa)} · ${x.type}: ${x.idea}',
          if (p.summary.isNotEmpty) '\n${p.summary}',
        ].join('\n'),
        chips: [if (goStudio != null) (t('با کپشن‌ها ببین', 'See it with captions'), 'job:week_plan:show=true'), if (l.isNotEmpty) (t('سناریوی ریلز', 'A reel script'), 'job:reel_script:about=${l.where((x) => x.type == 'ریلز').firstOrNull?.idea.replaceAll(RegExp('[;=]'), ' ') ?? ''}')],
        open: a['show'] == true && goStudio != null ? (_) => goStudio!(3) : null);
  }

  /// C8: «برای شنبه یه ایده‌ی دیگه بده».
  Future<JobOut> _idea() async {
    final p = await WeekPlan.load();
    if (p == null || p.stale) return JobOut(t('هنوز برنامه‌ی این هفته چیده نشده', 'There’s no plan for this week yet'), chips: [(t('برنامه‌ی هفته رو بچین', 'Plan my week'), 'job:week_plan:')], bad: true);
    if (!_pageLive) return _noPage;
    final w = s('day').replaceAll('‌', ' ');
    final i = p.days.indexWhere((x) {
      final n = PageReport.dayFa(x.day.weekday).replaceAll('‌', ' ').replaceAll(' ', '');
      if (w == 'فردا') return x.day.difference(DateTime.now()).inHours < 24;
      return n == w.replaceAll(' ', '');
    });
    if (i < 0) return JobOut(t('«$w» تو برنامه‌ی این هفته نیست', '“$w” isn’t in this week’s plan'), bad: true);
    await StudioAi.ready(store, fa: fa, feature: 'plan');
    final (m, r) = await _numbers();
    final x = await WeekPlanner.another(store, m, r, p, p.days[i]);
    p.days[i] = x;
    await p.save();
    CaptionDraft.last = CaptionDraft(versions: [(t('کپشن', 'Caption'), x.fullCaption)], about: x.idea);
    return JobOut('${when(x.at, fa)} · ${x.type}: ${x.idea}', note: x.fullCaption, copy: x.fullCaption, chips: [(t('بذارش رو پست', 'Put it on a post'), 'job:post_new:at=${x.at.toIso8601String()};kind=${const ['post', 'reel', 'story'][x.composerKind]}'), (t('یکی دیگه', 'Another one'), 'job:week_idea:day=$w')]);
  }

  Future<JobOut> _reel() async {
    final about = s('about');
    final p = Captions.product(store, about);
    final f = Captions._facts(store, p, about, '');
    final ask = [
      Captions._about(store, p, about, ''),
      '',
      'یه سناریوی ریلز اینستاگرام ۱۵ تا ۳۰ ثانیه‌ای بنویس که با گوشی و یه نفر بشه ساختش.',
      'hook = جمله‌ی سه ثانیه‌ی اول؛ shots = ۴ تا ۶ نما، هر کدوم یه خط («چی دیده می‌شه» و چند ثانیه)؛ text = نوشته‌های روی ویدیو؛ end = جمله‌ی آخر که مخاطب کاری بکنه.',
      'فقط از همین اطلاعات؛ قیمت، تخفیف یا قولی که اینجا نیست ننویس. فقط JSON.',
      'قالب: {"hook":"","shots":[""],"text":[""],"end":""}',
    ].join('\n');
    final j = StudioAi.json(await StudioAi.write(store, ask, fa: fa));
    if (j == null) throw ApiError(502, 'bad', t('سناریو درست نوشته نشد؛ دوباره بگو', 'The script didn’t come out right — try again'));
    List<String> ls(String k) => [for (final x in (j[k] as List? ?? const [])) if ('$x'.trim().isNotEmpty && ReplyGuard.check('$x', f).isEmpty) '$x'.trim()];
    final shots = ls('shots'), text = ls('text');
    final out = faNumbers([
      '🎬 شروع: ${ReplyGuard.check('${j['hook']}', f).isEmpty ? j['hook'] : ''}',
      '',
      for (var i = 0; i < shots.length; i++) '${i + 1}. ${shots[i]}',
      if (text.isNotEmpty) '\nنوشته‌ی روی ویدیو:\n${text.map((x) => '• $x').join('\n')}',
      if ('${j['end'] ?? ''}'.trim().isNotEmpty && ReplyGuard.check('${j['end']}', f).isEmpty) '\nآخرش: ${j['end']}',
    ].join('\n'));
    if (p != null) JobMemory.product(p.id);
    return JobOut(t('سناریو آماده‌ست', 'The script is ready'),
        note: out, copy: out, chips: [(t('کپشنش رو هم بنویس', 'Its caption too'), 'job:caption:about=${(p?.name ?? about).replaceAll(RegExp('[;=]'), ' ')}'), (t('یکی دیگه', 'Another one'), 'job:reel_script:about=${about.replaceAll(RegExp('[;=]'), ' ')}')]);
  }

  Future<JobOut> _photo() async {
    final k = s('what');
    if (!const {'bg', 'sharp', 'scan', 'voice', 'translate', 'speak'}.contains(k)) return JobOut(t('کدوم؟ پس‌زمینه، کیفیت، متن عکس، ویس به متن', 'Which? Background, quality, text in a photo, voice to text'), bad: true);
    return JobOut(t('باشه', 'OK'), open: (_) => tool?.call(k));
  }

  // ───── the page (C4): only its own numbers, and how many posts they come from ─────

  Future<JobOut> _page(String id) async {
    if (!_pageLive) return _noPage;
    final (m, r) = await _numbers();
    final posts = m.posts.where((p) => p.kind != PostKind.story).toList();
    if (posts.isEmpty) return JobOut(t('پیج هنوز پستی نداره که بررسیش کنم', 'There are no posts to look at yet'));
    final from = '${t('از کجا فهمیدم: ${d(posts.length)} پست آخر پیج${r.reach != null || r.views != null ? ' و آمار ۳۰ روزه‌ی خود اینستاگرام' : ''}', 'From: the last ${posts.length} posts${r.reach != null || r.views != null ? ' and Instagram’s 30-day numbers' : ''}')}${r.enough ? '' : t('. تعداد پست‌ها کمه، پس این‌ها حدودیه', '. Few posts, so this is rough')}';
    String one(SocialMedia p) => '«${Captions._cut(p.title, 40)}»: ${d(p.likes)} ${t('لایک', 'likes')}، ${d(p.comments)} ${t('کامنت', 'comments')}${p.views > 0 ? '، ${d(p.views)} ${t('بازدید', 'views')}' : ''}';
    final avg = posts.map(PageReport.engagement).reduce((x, y) => x + y) / posts.length;
    switch (id) {
      case 'page_best':
        final l = r.top;
        return JobOut(t('بهترین پستت: ${one(l.first)}', 'Your best post: ${one(l.first)}'),
            note: [
              for (final p in l.skip(1)) one(p),
              '',
              if (l.first.kind == PostKind.reel && r.reelAvg > r.postAvg) t('ریلز بوده و ریلزهات از پست‌ها بهتر می‌گیرن', 'It’s a reel, and your reels do better than posts'),
              if (avg > 0) t('${d((PageReport.engagement(l.first) / avg).toStringAsFixed(1).replaceAll('.', '٫'))} برابر میانگین پیجت تعامل گرفته', '${(PageReport.engagement(l.first) / avg).toStringAsFixed(1)}× your average'),
              '',
              from,
            ].join('\n').trim());
      case 'page_time':
        if (r.bestHour == null) return JobOut(t('هنوز داده‌ی کافی نیست؛ حداقل ۶ پست لازمه تا بشه گفت', 'Not enough posts to tell yet (6 needed)'), note: from);
        return JobOut(t('${r.bestDay == null ? '' : '${PageReport.dayFa(r.bestDay!)}‌ها '}حدود ساعت ${d(r.bestHour!)}', 'Around ${r.bestHour}:00'), note: from, chips: [(t('یه پست برای اون ساعت', 'A post for then'), 'job:post_new:at=${_next(r.bestDay, r.bestHour!).toIso8601String()}')]);
      case 'page_change':
        final now = DateTime.now();
        List<SocialMedia> of(int x, int y) => posts.where((p) => p.at != null && now.difference(p.at!).inDays >= x && now.difference(p.at!).inDays < y).toList();
        final a1 = of(0, 30), a0 = of(30, 60);
        if (a1.isEmpty || a0.isEmpty) return JobOut(t('برای مقایسه تو هر دو ماه باید پست داشته باشی (${d(a0.length)} و ${d(a1.length)})', 'Both months need posts to compare (${a0.length} and ${a1.length})'), note: from);
        double av(List<SocialMedia> l) => l.map(PageReport.engagement).reduce((x, y) => x + y) / l.length;
        final v1 = av(a1), v0 = av(a0);
        final pct = v0 == 0 ? 0 : ((v1 - v0) * 100 / v0).round();
        int sum(List<SocialMedia> l, int Function(SocialMedia) g) => l.fold(0, (x, p) => x + g(p));
        return JobOut(pct == 0 ? t('تعامل هر پست مثل ماه قبلشه', 'Each post does about the same') : t('تعامل هر پست ${d(pct.abs())}٪ ${pct > 0 ? 'بیشتر' : 'کمتر'} از ماه قبلش شده', 'Each post got ${pct.abs()}% ${pct > 0 ? 'more' : 'less'} than the month before'),
            note: [
              t('پست‌ها: ${d(a0.length)} ← ${d(a1.length)}', 'Posts: ${a0.length} → ${a1.length}'),
              t('لایک‌ها: ${d(sum(a0, (p) => p.likes))} ← ${d(sum(a1, (p) => p.likes))}', 'Likes: ${sum(a0, (p) => p.likes)} → ${sum(a1, (p) => p.likes)}'),
              t('کامنت‌ها: ${d(sum(a0, (p) => p.comments))} ← ${d(sum(a1, (p) => p.comments))}', 'Comments: ${sum(a0, (p) => p.comments)} → ${sum(a1, (p) => p.comments)}'),
              if (r.followerDelta != null) t('فالوور تو ۳۰ روز: ${r.followerDelta! >= 0 ? '+' : '−'}${d(r.followerDelta!.abs())}', 'Followers in 30 days: ${r.followerDelta}'),
              '',
              from,
            ].join('\n'));
      default:
        final weak = [...posts]..sort((x, y) => PageReport.engagement(x).compareTo(PageReport.engagement(y)));
        return JobOut(
          r.tips.isEmpty ? t('پیجت رو بررسی کردم', 'I looked at your page') : r.tips.first.title,
          note: [
            if (r.followers != null) t('فالوور: ${d(r.followers!)}${r.followerDelta == null ? '' : ' (${r.followerDelta! >= 0 ? '+' : '−'}${d(r.followerDelta!.abs())} تو ۳۰ روز)'}', 'Followers: ${r.followers}'),
            if (r.reach != null) t('آدم‌هایی که تو ۳۰ روز دیدنت: ${d(r.reach!)}', '30-day reach: ${r.reach}'),
            '',
            t('خوب جواب داده:', 'What works:'),
            for (final p in r.top.take(2)) '• ${one(p)}',
            if (posts.length >= 6) ...['', t('ضعیف بوده:', 'What didn’t:'), '• ${one(weak.first)}'],
            '',
            t('سه کار این هفته:', 'Three things for this week:'),
            for (final (i, x) in r.tips.take(3).indexed) '${d(i + 1)}. ${x.body}',
            '',
            from,
          ].join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim(),
          chips: [(t('برنامه‌ی هفته رو بچین', 'Plan my week'), 'job:week_plan:'), (t('بهترین پست‌ها', 'Best posts'), 'job:page_best:'), (t('نسبت به ماه پیش', 'Against last month'), 'job:page_change:')],
          data: {'followers': r.followers, 'follower_change': r.followerDelta, 'reach_30d': r.reach, 'reel_avg': r.reelAvg.round(), 'post_avg': r.postAvg.round(), 'best_hour': r.bestHour, 'posts': posts.length, 'tips': [for (final x in r.tips.take(3)) x.body]},
        );
    }
  }

  static DateTime _next(int? day, int hour) {
    final n = DateTime.now();
    var x = DateTime(n.year, n.month, n.day, hour);
    while (!x.isAfter(n.add(const Duration(minutes: 20))) || (day != null && x.weekday != day)) {
      x = x.add(const Duration(days: 1));
    }
    return x;
  }

  // ───── smart DMs (C5, C6) ─────

  String _dmText() {
    if (s('text').isNotEmpty) return s('text');
    final last = JobMemory.lastProduct;
    final p = last == null ? null : store.productById(last);
    if (p != null && p.price > 0) return 'سلام 🌸 ${p.name}، ${money(p.price, true)}. برای سفارش همین‌جا رنگ و سایزت رو بنویس.';
    return 'سلام 🌸 ممنون که کامنت گذاشتی. بگو کدوم رو می‌خوای تا راهنماییت کنم.';
  }

  String _dmPreview(Automation x) => [
        x.keywords.isEmpty ? t('هر کی هر کامنتی بذاره', 'Anyone who comments') : t('هر کی بنویسه «${x.keywords.join('» یا «')}»', 'Whoever writes “${x.keywords.join('” or “')}”'),
        t('این دایرکت براش می‌ره:', 'gets this DM:'),
        '«${x.dms.first}»',
        if (x.replies.isNotEmpty) '${t('زیر کامنتش هم:', 'and under the comment:')} «${x.replies.first}»',
        if (x.fromAt != null) t('از ${when(x.fromAt!, true)} به بعد؛ پست قبل از اون حساب نیست', 'Counting posts after ${when(x.fromAt!, false)}'),
      ].join('\n');

  Automation _rule(String word) => Automation(
        keywords: word == '*' ? [] : [for (final w in word.split(RegExp('[،,]'))) if (w.trim().isNotEmpty) w.trim()],
        dms: [_dmText()],
        replies: ['برات دایرکت فرستادم 🌸'],
      );

  /// The word isn't guessed: it's asked, once, with the usual ones to tap.
  JobOut _askWord(String id) {
    String c(String w) => 'job:$id:${[
          for (final e in {...a, 'word': w}.entries) if ('${e.value}'.isNotEmpty) '${e.key}=${'${e.value}'.replaceAll(RegExp('[;=]'), ' ')}'
        ].join(';')}';
    return JobOut(t('مردم چی کامنت کنن تا دایرکت براشون بره؟', 'What should people comment to get the DM?'), chips: [(t('«قیمت»', '“قیمت”'), c('قیمت')), (t('«می‌خوام»', '“می‌خوام”'), c('می‌خوام')), (t('«لینک»', '“لینک”'), c('لینک')), (t('هر کامنتی', 'Any comment'), c('*'))]);
  }

  Future<JobOut> _dmNext() async {
    if (!_pageLive) return _noPage;
    if (s('word').isEmpty) return _askWord('dm_next');
    final x = _rule(s('word'))
      ..postId = 'next'
      ..postType = s('kind').isEmpty ? null : s('kind')
      ..fromAt = _at('from');
    if (a['edit'] == true) return JobOut(t('باشه', 'OK'), open: (n) => n.push(CupertinoPageRoute<void>(builder: (_) => AutomationEditor(initial: x))));
    return JobOut(
      t('این رو بذارم برای ${x.postType == 'reel' ? 'ریلز' : 'پست'} بعدیت؟', 'Set this for your next ${x.postType == 'reel' ? 'reel' : 'post'}?'),
      ask: JobAsk('${_dmPreview(x)}\n\n${t('پست که اومد، خودش روش می‌شینه و عکس همون پست رو نشونت می‌دم', 'When the post is out it goes on by itself, and I’ll show you which post')}', () async {
        final r = await SocialApi.saveAutomation(x);
        return JobDone(t('گذاشتمش؛ منتظر پست بعدیته', 'Set; it waits for your next post'), undo: () => SocialApi.deleteAutomation(r.id).ignore());
      }, yes: 'آره، بذار', yesEn: 'Yes, set it'),
      chips: [(t('خودم ویرایشش کنم', 'Let me edit it'), 'job:dm_next:${[for (final e in {...a, 'edit': true}.entries) if ('${e.value}'.isNotEmpty) '${e.key}=${'${e.value}'.replaceAll(RegExp('[;=]'), ' ')}'].join(';')}')],
    );
  }

  Future<JobOut> _dmPost() async {
    if (!_pageLive) return _noPage;
    final m = await SocialApi.media();
    var l = m.posts.where((p) => p.kind != PostKind.story && (s('kind') != 'reel' || p.kind == PostKind.reel)).toList()..sort((x, y) => (y.at ?? DateTime(2000)).compareTo(x.at ?? DateTime(2000)));
    if (l.isEmpty) return JobOut(t('پستی پیدا نکردم', 'No post found'), bad: true);
    final w = s('which');
    SocialMedia? p;
    if (w.isEmpty || w == 'last') {
      p = l.first;
    } else if (w == 'yesterday') {
      final y = DateTime.now().subtract(const Duration(days: 1));
      p = l.where((x) => x.at != null && x.at!.toLocal().day == y.day && x.at!.toLocal().month == y.month).firstOrNull;
      if (p == null) return JobOut(t('دیروز پستی نذاشتی', 'There’s no post from yesterday'), bad: true);
    } else if (w == 'reel') {
      p = l.where((x) => x.kind == PostKind.reel).firstOrNull;
    } else {
      p = l.where((x) => x.id == w).firstOrNull;
      if (p == null) {
        final r = ProductFinder.rank([for (final x in l) FindItem(id: x.id, name: Captions._cut(x.caption, 160))], [(w, 1.0)]);
        if (r.isNotEmpty) p = l.where((x) => x.id == r.first.$1.id).firstOrNull;
      }
    }
    if (p == null) return JobOut(t('پستی با «$w» پیدا نکردم', 'No post like “$w”'), bad: true);
    final post = p;
    final autos = await SocialApi.automations();
    final has = autos.where((x) => x.postId == post.id).firstOrNull;
    if (has != null) {
      return JobOut(t('این پست خودش دایرکت هوشمند داره: «${post.title}»', 'This post already has a smart DM: “${post.title}”'), note: _dmPreview(has..dms.addAll(has.dms.isEmpty ? [''] : [])), open: null, chips: [(t('ویرایشش کن', 'Edit it'), 'job:dm_post:which=${post.id};edit=true')]);
    }
    if (s('word').isEmpty) return _askWord('dm_post');
    final x = _rule(s('word'))
      ..postId = post.id
      ..postTitle = post.title
      ..thumb = post.thumb
      ..postType = post.type;
    if (a['edit'] == true) return JobOut(t('باشه', 'OK'), open: (n) => n.push(CupertinoPageRoute<void>(builder: (_) => AutomationEditor(initial: x))));
    return JobOut(t('روی این پست بذارم؟ «${post.title}»', 'Set it on this post? “${post.title}”'),
        ask: JobAsk(_dmPreview(x), () async {
          final r = await SocialApi.saveAutomation(x);
          return JobDone(t('دایرکت هوشمند روی «${post.title}» روشن شد', 'Smart DM is on for “${post.title}”'), undo: () => SocialApi.deleteAutomation(r.id).ignore());
        }, yes: 'آره، بذار', yesEn: 'Yes, set it'));
  }

  Future<JobOut> _dmOff() async {
    if (!_pageLive) return _noPage;
    final on = a['on'] == true;
    var l = (await SocialApi.automations()).where((x) => x.active != on).toList();
    if (s('which') == 'last') {
      final m = await SocialApi.media();
      final p = (m.posts.where((p) => p.kind != PostKind.story).toList()..sort((x, y) => (y.at ?? DateTime(2000)).compareTo(x.at ?? DateTime(2000)))).firstOrNull;
      l = l.where((x) => x.postId == p?.id).toList();
    }
    if (l.isEmpty) return JobOut(on ? t('دایرکت هوشمند خاموشی نداری', 'No smart DM is off') : t('دایرکت هوشمند روشنی نیست', 'No smart DM is on'));
    String line(Automation x) => '• ${x.postId == 'next' ? t('پست بعدی', 'Next post') : (x.general ? t('همه‌ی پست‌ها', 'All posts') : (x.postTitle.isEmpty ? t('یه پست', 'A post') : x.postTitle))}${x.keywords.isEmpty ? '' : ' («${x.keywords.first}»)'}';
    return JobOut(on ? t('این ${d(l.length)} تا روشن بشه؟', 'Turn these ${l.length} on?') : t('این ${d(l.length)} تا خاموش بشه؟', 'Turn these ${l.length} off?'),
        ask: JobAsk([for (final x in l.take(8)) line(x), if (l.length > 8) '…'].join('\n'), () async {
          final did = <Automation>[];
          for (final x in l) {
            await SocialApi.setAutomationActive(x.id, on);
            did.add(x);
          }
          return JobDone(on ? t('${d(did.length)} تا روشن شد', '${did.length} on') : t('${d(did.length)} تا خاموش شد؛ پاک نشدن', '${did.length} off; none deleted'), undo: () async {
            for (final x in did) {
              await SocialApi.setAutomationActive(x.id, !on);
            }
          });
        }));
  }

  Future<JobOut> _dmWrong() async {
    if (!_pageLive) return _noPage;
    await NextBound.load();
    final n = NextBound.last.value;
    if (n == null) return JobOut(t('دایرکت هوشمندی که تازه خودش روی پستی نشسته باشه نیست', 'No smart DM has just gone on a post by itself'), bad: true);
    return JobOut(t('از روی «${n.title}» برش دارم و بذارم برای پست بعدی؟', 'Take it off “${n.title}” and wait for the next post?'), ask: JobAsk(t('دایرکت‌هایی که تا الان رفته برنمی‌گرده', 'DMs already sent stay sent'), () async {
      await NextBound.wrong();
      return JobDone(t('برداشتمش؛ منتظر پست بعدیه', 'Off; waiting for the next post'));
    }));
  }

  Future<JobOut> _dmStats() async {
    if (!_pageLive) return _noPage;
    final l = await SocialApi.automations();
    if (l.isEmpty) return JobOut(t('هنوز دایرکت هوشمندی نساختی', 'No smart DMs yet'), chips: [(t('برای پست بعدی بذار', 'One for the next post'), 'job:dm_next:')]);
    int sum(String k) => l.fold(0, (x, r) => x + (r.stats[k] ?? 0));
    final top = [...l]..sort((x, y) => (y.stats['people'] ?? 0) - (x.stats['people'] ?? 0));
    return JobOut(t('${d(sum('people'))} نفر دایرکت گرفتن', '${sum('people')} people got a DM'),
        note: [
          t('${d(l.where((x) => x.active).length)} تا روشنه از ${d(l.length)}', '${l.where((x) => x.active).length} of ${l.length} on'),
          if (sum('uniqueClicks') > 0) t('${d(sum('uniqueClicks'))} نفر دکمه‌ی لینک رو زدن', '${sum('uniqueClicks')} tapped the link'),
          for (final x in top.where((x) => (x.stats['people'] ?? 0) > 0).take(3)) '• ${x.postTitle.isEmpty ? t('همه‌ی پست‌ها', 'All posts') : x.postTitle}: ${d(x.stats['people'] ?? 0)}',
        ].join('\n'),
        data: {'people': sum('people'), 'sent': sum('sent'), 'clicks': sum('uniqueClicks'), 'on': l.where((x) => x.active).length});
  }

  // ───── comments (C9) ─────

  static final _price = RegExp(r'قیمت|چنده|چند\s*(?:تومن|تومان|ه\b|؟|\?|$)|چقدره|price|how much', caseSensitive: false);

  Future<List<SocialComment>> _open() async => (await SocialApi.recentComments()).where((c) => !c.isReply && !c.isStoryDm && c.replies.isEmpty && !c.hidden && c.text.trim().isNotEmpty).toList();

  /// C9: the prepared answers, when they're gone through one by one.
  static List<(SocialComment, String)> _queue = [];

  JobOut _nextComment() {
    if (_queue.isEmpty) return JobOut(t('تموم شد؛ دیگه جواب آماده‌ای نمونده', 'That’s all of them'));
    final (c, r) = _queue.first;
    final more = _queue.length > 1;
    return JobOut(t('این جواب بره؟${more ? ' (${d(_queue.length)} تا مونده)' : ''}', 'Post this one?${more ? ' (${_queue.length} left)' : ''}'),
        chips: [(more ? t('این نه، بعدی', 'Not this, next') : t('این نه', 'Not this'), 'job:comments_answer:one=skip')],
        ask: JobAsk('${c.who}: ${Captions._cut(c.text, 160)}\n← $r', () async {
          await SocialApi.replyComment(c.postId, c.id, r);
          _queue = [for (final x in _queue) if (x.$1.id != c.id) x];
          return JobDone(t('جواب ${c.who} رفت', 'Replied to ${c.who}'), chips: [if (_queue.isNotEmpty) (t('بعدی', 'Next'), 'job:comments_answer:one=next')]);
        }, yes: 'بفرست', yesEn: 'Post it'));
  }

  Future<JobOut> _answerComments() async {
    if (!_pageLive) return _noPage;
    if (s('one').isNotEmpty) {
      if (s('one') == 'skip' && _queue.isNotEmpty) _queue = _queue.sublist(1);
      return _nextComment();
    }
    final l = (await _open()).take(8).toList();
    if (l.isEmpty) return JobOut(t('کامنت بی‌جوابی نیست', 'No comments are waiting'));
    await StudioAi.ready(store, fa: fa, feature: 'enhance');
    // names stay here; the AI gets the words of the comment and the shop's own data
    final said = [for (final c in l) (c.text, 1.0)];
    final near = ProductFinder.pick([for (final p in store.products.where((p) => p.active)) FindItem(id: p.id, name: p.name, category: p.category, colors: [for (final c in p.colors) c.name], sizes: p.sizes, price: p.price, inStock: p.inStock)], said);
    final ps = [for (final x in near.list.take(40)) store.productById(x.id)!];
    final facts = store.settings.shopFactsFa();
    final j = StudioAi.json(await StudioAi.write(
        store,
        [
          'فروشگاه: ${store.settings.storeName}',
          if (facts.isNotEmpty) 'اطلاعات: ${Captions._cut(facts, 700)}',
          if (ps.isNotEmpty) 'محصول‌ها: ${ps.map((p) => '${p.name} ${p.price} تومان${p.inStock ? '' : ' (ناموجود)'}').join('، ')}',
          '',
          'کامنت‌های بی‌جواب پیج:',
          for (var i = 0; i < l.length; i++) '${i + 1}. زیر پست «${Captions._cut(l[i].caption, 80)}»: ${AiPrivacy.redact(Captions._cut(l[i].text, 200))}',
          '',
          'برای هر کامنت یه جواب خیلی کوتاه، گرم و محترمانه بنویس (یه جمله). اگه چیزی پرسیده که اینجا نیست، بگو «دایرکت بده راهنماییت می‌کنیم». قیمت فقط اگه دقیقاً معلومه کدوم محصوله. به توهین یا اسپم جواب نده و خالی بذار.',
          'فقط JSON: {"r":[{"n":1,"a":""}]}',
        ].join('\n'),
        fa: fa,
        feature: 'enhance',
        first: false));
    final guard = GuardFacts(prices: [for (final p in ps) ...[p.price, if (p.comparePrice > 0) p.comparePrice]], ships: [for (final e in store.settings.shipMethods) e.price], freeOver: store.settings.freeShipOver, text: facts);
    final out = <(SocialComment, String)>[];
    for (final x in (j?['r'] as List? ?? const []).whereType<Map>()) {
      final n = x['n'] is num ? (x['n'] as num).toInt() : int.tryParse('${x['n']}') ?? 0;
      var t = '${x['a'] ?? ''}'.trim();
      if (n < 1 || n > l.length || t.isEmpty) continue;
      if (ReplyGuard.check(t, guard).isNotEmpty) t = 'دایرکت بده تا دقیق راهنماییت کنیم 🌸';
      out.add((l[n - 1], faNumbers(t)));
    }
    if (out.isEmpty) return JobOut(t('جوابی که بشه فرستاد درنیومد؛ خودت ببینشون', 'Nothing good to send — take a look yourself'), open: goStudio == null ? null : (_) => goStudio!(3));
    _queue = [...out];
    return JobOut(t('این ${d(out.length)} جواب بره زیر کامنت‌ها؟', 'Post these ${out.length} replies?'),
        chips: [if (out.length > 1) (t('یکی‌یکی ببینم', 'One by one'), 'job:comments_answer:one=next')],
        ask: JobAsk([for (final (c, r) in out) '${c.who}: ${Captions._cut(c.text, 60)}\n← $r'].join('\n\n'), () async {
          var ok = 0;
          for (final (c, r) in out) {
            try {
              await SocialApi.replyComment(c.postId, c.id, r);
              _queue = [for (final x in _queue) if (x.$1.id != c.id) x];
              ok++;
            } on ApiError catch (_) {}
            await Future<void>.delayed(const Duration(milliseconds: 900));
          }
          return JobDone(ok == out.length ? t('${d(ok)} جواب رفت', '$ok replies posted') : t('${d(ok)} تا از ${d(out.length)} جواب رفت؛ بقیه رو اینستاگرام قبول نکرد', '$ok of ${out.length} posted; Instagram refused the rest'), ok: ok > 0);
        }, yes: 'بفرست', yesEn: 'Post them'));
  }

  Future<JobOut> _priceAsked() async {
    final from = DateTime.now().subtract(const Duration(days: 3));
    // the same question in the DMs counts too
    final chats = store.sortedConversations.where((c) => c.isPrivate && !c.personal && store.needsYou(c) && c.messages.any((m) => m.sender == Sender.customer && m.at.isAfter(from) && _price.hasMatch(m.text))).take(6).toList();
    final com = _pageLive ? (await _open()).where((c) => _price.hasMatch(c.text)).toList() : const <SocialComment>[];
    if (com.isEmpty && chats.isEmpty) return JobOut(t('کسی که قیمت پرسیده و بی‌جواب مونده باشه نیست', 'Nobody who asked the price is waiting'));
    return JobOut(
      t('${d(com.length)} کامنت و ${d(chats.length)} چت قیمت پرسیدن و منتظرن', '${com.length} comments and ${chats.length} chats ask the price'),
      note: [for (final c in com.take(6)) '${c.who}: ${Captions._cut(c.text, 60)}'].join('\n'),
      items: [for (final c in chats) AsstItem(title: store.customer(c.customerId).show(fa), subtitle: fa ? c.channel.nameFa : c.channel.nameEn, customer: store.customer(c.customerId), channel: c.channel, convId: c.id)],
      chips: [if (com.isNotEmpty) (t('کامنت‌ها رو جواب بده', 'Answer the comments'), 'job:comments_answer:')],
    );
  }
}

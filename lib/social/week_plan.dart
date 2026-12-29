import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../server.dart';
import '../widgets.dart' show jalaliLabel;
import 'insights.dart';
import 'social_api.dart';

/// One day of the AI weekly plan.
class WeekDay {
  WeekDay({required this.day, required this.type, required this.hour, required this.idea, this.product = '', this.caption = '', this.hashtags = '', this.why = ''});

  final DateTime day;
  String type; // پست | ریلز | استوری | اسلایدی
  int hour;
  String idea, product, caption, hashtags, why;

  /// For the composer: 0 post/carousel · 1 reel · 2 story.
  int get composerKind => type == 'ریلز' ? 1 : (type == 'استوری' ? 2 : 0);

  DateTime get at => DateTime(day.year, day.month, day.day, hour.clamp(0, 23));

  String get fullCaption => [caption.trim(), hashtags.trim()].where((x) => x.isNotEmpty).join('\n\n');

  Map<String, dynamic> toJson() =>
      {'day': day.toIso8601String(), 'type': type, 'hour': hour, 'idea': idea, 'product': product, 'caption': caption, 'hashtags': hashtags, 'why': why};

  factory WeekDay.fromJson(Map<String, dynamic> j) => WeekDay(
        day: DateTime.tryParse('${j['day']}') ?? DateTime.now(),
        type: _type('${j['type'] ?? ''}'),
        hour: (j['hour'] is num ? (j['hour'] as num).toInt() : int.tryParse('${j['hour']}') ?? 19).clamp(0, 23),
        idea: '${j['idea'] ?? ''}',
        product: '${j['product'] ?? ''}',
        caption: '${j['caption'] ?? ''}',
        hashtags: '${j['hashtags'] ?? ''}',
        why: '${j['why'] ?? ''}',
      );

  static String _type(String t) {
    final s = t.toLowerCase();
    if (s.contains('ریلز') || s.contains('reel')) return 'ریلز';
    if (s.contains('استوری') || s.contains('story')) return 'استوری';
    if (s.contains('اسلاید') || s.contains('carousel')) return 'اسلایدی';
    return 'پست';
  }
}

/// A post that worked (or didn't), and why — from the page's own numbers.
class PostNote {
  PostNote(this.post, this.why);
  final String post, why;
  Map<String, dynamic> toJson() => {'post': post, 'why': why};
  factory PostNote.fromJson(Map<String, dynamic> j) => PostNote('${j['post'] ?? ''}', '${j['why'] ?? ''}');
}

class WeekPlan {
  WeekPlan({required this.made, required this.days, this.worked = const [], this.didnt = const [], this.summary = ''});

  final DateTime made;
  final List<WeekDay> days;
  final List<PostNote> worked, didnt;
  final String summary;

  /// A week old: time for a new one.
  bool get stale => DateTime.now().difference(made).inDays >= 7;

  Map<String, dynamic> toJson() => {
        'made': made.toIso8601String(),
        'days': days.map((d) => d.toJson()).toList(),
        'worked': worked.map((d) => d.toJson()).toList(),
        'didnt': didnt.map((d) => d.toJson()).toList(),
        'summary': summary,
      };

  factory WeekPlan.fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> ls(Object? v) => v is List ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const [];
    return WeekPlan(
      made: DateTime.tryParse('${j['made']}') ?? DateTime(2000),
      days: ls(j['days']).map(WeekDay.fromJson).toList(),
      worked: ls(j['worked']).map(PostNote.fromJson).toList(),
      didnt: ls(j['didnt']).map(PostNote.fromJson).toList(),
      summary: '${j['summary'] ?? ''}',
    );
  }

  static const _key = 'ig_week_plan_v1';

  static Future<WeekPlan?> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString(_key);
      if (s == null) return null;
      return WeekPlan.fromJson(Map<String, dynamic>.from(jsonDecode(s) as Map));
    } catch (_) {
      return null;
    }
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(toJson()));
  }
}

/// Makes the weekly plan with the AI from the page's real posts, Instagram's numbers,
/// the business profile and the products. The AI is told to use only these facts.
class WeekPlanner {
  static String _pageFacts(AppState store, SocialMediaList media, PageReport r) {
    final now = DateTime.now();
    final posts = media.posts.where((p) => p.kind != PostKind.story).take(30).toList();
    String kind(SocialMedia p) => switch (p.kind) { PostKind.reel => 'ریلز', PostKind.story => 'استوری', _ => p.type.toLowerCase().contains('carousel') ? 'اسلایدی' : 'پست' };
    final lines = [
      for (final p in posts)
        '- ${kind(p)}${p.at == null ? '' : ' · ${PageReport.dayFa(p.at!.weekday)} ساعت ${p.at!.hour} · ${now.difference(p.at!).inDays} روز پیش'}'
            ' · لایک ${p.likes} · کامنت ${p.comments}${p.views > 0 ? ' · بازدید ${p.views}' : ''}${p.saves > 0 ? ' · ذخیره ${p.saves}' : ''}${p.shares > 0 ? ' · فرستادن برای بقیه ${p.shares}' : ''}'
            ' · «${_short(p.caption)}»',
    ];
    final stories = media.stories.length;
    final s = store.settings;
    final products = store.products.where((p) => p.active).take(15).map((p) => '${p.name}${p.inStock ? '' : ' (ناموجود)'}').join('، ');
    return [
      'فروشگاه: ${s.storeName.isEmpty ? '—' : s.storeName} · نوع: ${s.shopType}',
      if (s.bizAbout.trim().isNotEmpty) 'درباره‌ی کسب‌وکار (از زبان خود فروشنده):\n${s.bizAbout.trim()}',
      if (r.followers != null) 'فالوور: ${r.followers}${r.followerDelta != null ? ' (تغییر اخیر: ${r.followerDelta})' : ''}',
      if (r.reach != null) 'آدم‌هایی که تو ۳۰ روز پیج رو دیدن: ${r.reach}${r.reachBefore != null ? ' (۳۰ روز قبلش: ${r.reachBefore})' : ''}',
      if (r.views != null) 'بازدید ۳۰ روز: ${r.views}${r.viewsBefore != null ? ' (قبلش: ${r.viewsBefore})' : ''}',
      if (r.profileViews != null) 'بازدید پروفایل ۳۰ روز: ${r.profileViews}${r.profileBefore != null ? ' (قبلش: ${r.profileBefore})' : ''}',
      if (r.bestHour != null) 'بهترین زمان طبق داده: ${r.bestDay == null ? '' : '${PageReport.dayFa(r.bestDay!)} '}ساعت ${r.bestHour}',
      'میانگین تعامل ریلز: ${r.reelAvg.toStringAsFixed(1)} (${r.reelCount} تا) · پست: ${r.postAvg.toStringAsFixed(1)} (${r.postCount} تا) · استوری فعال: $stories',
      if (products.isNotEmpty) 'محصول‌ها: $products',
      if (lines.isNotEmpty) 'پست‌های اخیر پیج (جدیدترین اول):\n${lines.join('\n')}' else 'پیج هنوز پستی نداره.',
    ].join('\n');
  }

  static String _short(String c) {
    final t = c.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length > 90 ? '${t.substring(0, 90)}…' : t;
  }

  static List<DateTime> _next7() {
    final n = DateTime.now();
    final d0 = DateTime(n.year, n.month, n.day).add(const Duration(days: 1));
    return [for (var i = 0; i < 7; i++) d0.add(Duration(days: i))];
  }

  static Future<String> _ask(AppState store, String prompt) async {
    final j = await Server.call('POST', '/assistant/chat', body: {
      'task': 'write',
      'feature': 'plan',
      'lang': 'fa',
      'mode': 'chat',
      'messages': [
        {'role': 'user', 'content': prompt},
      ],
    }, wait: const Duration(seconds: 90));
    return ((j['message'] as Map?)?['content'] ?? '').toString();
  }

  static Map<String, dynamic>? _json(String t) {
    final a = t.indexOf('{'), b = t.lastIndexOf('}');
    if (a < 0 || b <= a) return null;
    try {
      final v = jsonDecode(t.substring(a, b + 1));
      return v is Map ? Map<String, dynamic>.from(v) : null;
    } catch (_) {
      return null;
    }
  }

  static const _rules = 'قانون‌ها:\n'
      '- فقط از همین اطلاعات استفاده کن؛ عدد، محصول، تخفیف یا ادعایی که اینجا نیست نساز.\n'
      '- «why» باید به یه داده‌ی واقعی از بالا اشاره کنه (مثلاً «ریلزهات میانگین تعامل بیشتری از پست‌ها داشتن»). اگه داده کمه، صادقانه بگو «داده هنوز کمه؛ برای امتحان».\n'
      '- ساعت رو از بهترین زمان یا ساعت پست‌های موفق بردار.\n'
      '- مناسبت تقویم ایران رو فقط وقتی بیار که مطمئنی دقیقاً تو یکی از همین تاریخ‌ها می‌افته.\n'
      '- کپشن کوتاه، خودمونی، به فارسی و با لحن خود فروشنده؛ هشتگ‌ها جدا (۵ تا ۸ تا، مرتبط).\n'
      '- فقط JSON بده، بدون هیچ متن دیگه‌ای.';

  /// The whole week: 7 days + what worked / didn't.
  static Future<WeekPlan> make(AppState store, SocialMediaList media, PageReport r) async {
    final days = _next7();
    final prompt = [
      _pageFacts(store, media, r),
      '',
      'روزهای برنامه: ${days.map((d) => '${PageReport.dayFa(d.weekday)} ${jalaliLabel(d)} (${d.toIso8601String().substring(0, 10)})').join(' · ')}',
      '',
      'یه برنامه‌ی محتوای ۷ روزه برای همین پیج بساز (هر روز یه محتوا؛ ترکیب پست، ریلز، اسلایدی و استوری بر اساس اینکه کدوم برای این پیج بهتر جواب داده).',
      'برای هر روز: type (پست/ریلز/اسلایدی/استوری)، hour (۰ تا ۲۳)، idea (ایده‌ی مشخص در یه خط: کدوم محصول، چه زاویه‌ای)، product (اسم محصول یا خالی)، caption، hashtags، why.',
      'بعد از پست‌های اخیر: worked = تا ۳ پستی که خوب جواب دادن و چرا؛ didnt = تا ۳ پستی که ضعیف بودن و چرا (post = چند کلمه‌ی اول کپشنش). اگه پست کمه، خالی بذار.',
      'summary = یه جمله‌ی کوتاه: مهم‌ترین نکته‌ی این هفته.',
      _rules,
      'قالب: {"days":[{"date":"YYYY-MM-DD","type":"","hour":19,"idea":"","product":"","caption":"","hashtags":"","why":""}],"worked":[{"post":"","why":""}],"didnt":[{"post":"","why":""}],"summary":""}',
    ].join('\n');
    final j = _json(await _ask(store, prompt));
    if (j == null) throw ApiError(502, 'bad_plan', tl('برنامه درست ساخته نشد؛ دوباره امتحان کن', 'The plan didn’t come out right — try again'));
    final raw = (j['days'] as List?)?.whereType<Map>().toList() ?? const [];
    final out = <WeekDay>[];
    for (var i = 0; i < days.length; i++) {
      final m = i < raw.length ? Map<String, dynamic>.from(raw[i]) : <String, dynamic>{};
      final d = WeekDay.fromJson({...m, 'day': days[i].toIso8601String()});
      if (d.idea.trim().isEmpty) continue;
      out.add(d);
    }
    if (out.isEmpty) throw ApiError(502, 'bad_plan', tl('برنامه درست ساخته نشد؛ دوباره امتحان کن', 'The plan didn’t come out right — try again'));
    List<PostNote> notes(Object? v) => (v as List?)?.whereType<Map>().map((e) => PostNote.fromJson(Map<String, dynamic>.from(e))).where((n) => n.why.isNotEmpty).take(3).toList() ?? const [];
    return WeekPlan(made: DateTime.now(), days: out, worked: notes(j['worked']), didnt: notes(j['didnt']), summary: '${j['summary'] ?? ''}');
  }

  /// Another idea for one day (the rest of the week stays).
  static Future<WeekDay> another(AppState store, SocialMediaList media, PageReport r, WeekPlan plan, WeekDay day) async {
    final others = plan.days.where((d) => d != day).map((d) => '- ${d.type}: ${d.idea}').join('\n');
    final prompt = [
      _pageFacts(store, media, r),
      '',
      'برنامه‌ی بقیه‌ی هفته (تکراری نشه):\n$others',
      'ایده‌ی قبلی این روز که فروشنده نخواست: ${day.type} — ${day.idea}',
      'یه ایده‌ی دیگه برای ${PageReport.dayFa(day.day.weekday)} ${jalaliLabel(day.day)} بده.',
      _rules,
      'قالب: {"type":"","hour":19,"idea":"","product":"","caption":"","hashtags":"","why":""}',
    ].join('\n');
    final j = _json(await _ask(store, prompt));
    final d = j == null ? null : WeekDay.fromJson({...j, 'day': day.day.toIso8601String()});
    if (d == null || d.idea.trim().isEmpty) throw ApiError(502, 'bad_plan', tl('ایده‌ی تازه نیومد؛ دوباره امتحان کن', 'No new idea — try again'));
    return d;
  }
}

import 'dart:math';

import '../app_state.dart' show tl;
import 'social_api.dart';

/// Page numbers and growth advice, computed on the phone from Instagram's own
/// figures and the page's recent posts. No guessing: every tip comes from the data
/// (when there isn't enough data, the tip says so).
class PageReport {
  PageReport({
    required this.followers,
    required this.followerDelta,
    required this.reach,
    required this.views,
    required this.profileViews,
    required this.posts30,
    required this.top,
    required this.bestDay,
    required this.bestHour,
    required this.reelAvg,
    required this.postAvg,
    required this.reelCount,
    required this.postCount,
    required this.tips,
    required this.enough,
    this.reachBefore,
    this.viewsBefore,
    this.profileBefore,
    this.week = const WeekPosts(0, 0, 0),
  });

  /// The same three numbers over the 30 days before (null = Instagram didn't give them).
  final int? reachBefore, viewsBefore, profileBefore;
  final WeekPosts week;

  final int? followers;
  final int? followerDelta;
  final int? reach;
  final int? views;
  final int? profileViews;
  final int posts30;
  final List<SocialMedia> top;
  final int? bestDay; // DateTime.weekday (1 = Monday)
  final int? bestHour;
  final double reelAvg, postAvg;
  final int reelCount, postCount;
  final List<GrowthTip> tips;
  /// Enough posts to say something useful.
  final bool enough;

  /// What a post did: a save or a share says more than a comment, a comment more than a like.
  /// (Instagram gives saves and shares only for the page's own posts; 0 = none, or not given.)
  static double engagement(SocialMedia m) => m.likes + m.comments * 3 + (m.saves + m.shares) * 4 + m.views / 40;

  static PageReport build(SocialMediaList media, Map<String, dynamic>? raw, {DateTime? now0, Duration? zone}) {
    final insights = raw?['insights'];
    final followersRaw = raw?['followers'];
    final now = now0 ?? DateTime.now();
    final posts = media.posts.where((p) => p.kind != PostKind.story).toList();

    // ── headline numbers ──
    var followers = media.followers ?? _deepNum(insights, const ['followers', 'followersCount', 'followers_count', 'currentFollowers']);
    final series = _series(followersRaw);
    int? delta;
    if (series.length >= 2) {
      delta = series.last - series.first;
      followers ??= series.last;
    }
    final reach = _deepNum(insights, const ['reach', 'accountsReached', 'accounts_reached']);
    final views = _deepNum(insights, const ['views', 'impressions', 'plays']);
    final profileViews = _deepNum(insights, const ['profile_views', 'profileViews', 'profileVisits']);

    // ── posts ──
    final recent = posts.where((p) => p.at != null && now.difference(p.at!).inDays <= 30).toList();
    final sorted = [...posts]..sort((a, b) => engagement(b).compareTo(engagement(a)));
    final top = sorted.take(3).toList();
    final reels = posts.where((p) => p.kind == PostKind.reel).toList();
    final normal = posts.where((p) => p.kind != PostKind.reel).toList();
    double avg(List<SocialMedia> l) => l.isEmpty ? 0 : l.map(engagement).reduce((a, b) => a + b) / l.length;
    final reelAvg = avg(reels), postAvg = avg(normal);

    // ── best time: Instagram's own answer if it gave one, otherwise our posts ──
    // no posts → no "best time" (it would be a guess)
    var (bestDay, bestHour) = posts.length >= 3 ? bestTimeFrom(raw?['bestTime'], zone ?? now.timeZoneOffset) : (null, null);
    if (bestHour == null) {
      final byDay = <int, List<double>>{}, byHour = <int, List<double>>{};
      for (final p in posts) {
        final t = p.at;
        if (t == null) continue;
        byDay.putIfAbsent(t.weekday, () => []).add(engagement(p));
        byHour.putIfAbsent(t.hour, () => []).add(engagement(p));
      }
      int? best(Map<int, List<double>> m) {
        int? k;
        var v = -1.0;
        m.forEach((key, l) {
          if (l.length < 2 && m.length > 3) return; // one lucky post isn't a pattern
          final a = l.reduce((x, y) => x + y) / l.length;
          if (a > v) {
            v = a;
            k = key;
          }
        });
        return k;
      }

      if (posts.length >= 6) {
        bestDay ??= best(byDay);
        bestHour = best(byHour);
      }
    }

    final enough = posts.length >= 6;
    final tips = <GrowthTip>[];

    // 1) what to post
    if (reels.length >= 2 && normal.length >= 2) {
      if (reelAvg > postAvg * 1.25) {
        tips.add(GrowthTip('🎬', tl('ریلز بیشتر بذار', 'Post more reels'), tl('میانگین تعامل ریلزهات ${_x(reelAvg / max(postAvg, 1))} برابر پست‌های عکسه. هفته‌ای دست‌کم ۲ تا ریلز کوتاه (۷ تا ۱۵ ثانیه) بذار.', 'Your reels get ${_x(reelAvg / max(postAvg, 1))}× the engagement of photo posts. Post at least 2 short reels (7–15 s) a week.')));
      } else if (postAvg > reelAvg * 1.25) {
        tips.add(GrowthTip('🖼', tl('پست عکس/اسلایدی جواب می‌ده', 'Photo / carousel posts work'), tl('پست‌های عکس و اسلایدی‌ت ${_x(postAvg / max(reelAvg, 1))} برابر ریلزها تعامل گرفتن. اسلاید «قبل و بعد» یا «راهنمای خرید» امتحان کن.', 'Your photo and carousel posts got ${_x(postAvg / max(reelAvg, 1))}× the engagement of reels. Try a “before & after” or “buying guide” carousel.')));
      } else {
        tips.add(GrowthTip('⚖️', tl('ریلز و پست هر دو خوبن', 'Reels and posts both work'), tl('ریلز و پست‌هات تقریباً هم‌اندازه تعامل گرفتن؛ ترکیبی ادامه بده (مثلاً ۲ ریلز + ۱ پست در هفته).', 'Reels and posts get about the same engagement — keep mixing (e.g. 2 reels + 1 post a week).')));
      }
    } else if (reels.length < 2 && posts.length >= 3) {
      tips.add(GrowthTip('🎬', tl('ریلز رو امتحان کن', 'Try reels'), tl('تو پست‌های اخیرت ریلز کم بوده. ریلز بیشترین شانس دیده شدن توسط غیرفالوورها رو داره؛ این هفته ۲ تا ریلز کوتاه از محصولت بذار.', 'Few of your recent posts are reels. Reels reach non-followers best — post 2 short reels of your product this week.')));
    }

    // 2) when
    if (bestHour != null) {
      final day = bestDay == null ? '' : '${_dayFa(bestDay)}‌ها ';
      tips.add(GrowthTip('⏰', tl('بهترین زمان پست', 'Best time to post'),
          tl('${day}حدود ساعت ${_fa(bestHour)} بیشترین تعامل رو گرفتی؛ پست‌های مهم رو یه ساعت قبلش آماده کن و همون موقع منتشر کن.', 'Your posts did best around $bestHour:00; have the important ones ready an hour before.')));
    }

    // 3) how often
    if (enough || recent.isNotEmpty) {
      final perWeek = recent.length / 4.3;
      if (perWeek < 2) {
        tips.add(GrowthTip('📅', tl('منظم‌تر پست بذار', 'Post more regularly'), tl('تو ۳۰ روز گذشته ${_fa(recent.length)} پست گذاشتی. هدف: هفته‌ای ۳ پست، همیشه تو روزها و ساعت‌های ثابت.', 'You posted ${_fa(recent.length)} times in the last 30 days. Aim for 3 posts a week on fixed days and times.')));
      } else if (perWeek > 10) {
        tips.add(GrowthTip('📅', tl('کیفیت رو فدای تعداد نکن', 'Don’t trade quality for quantity'), tl('ماهی ${_fa(recent.length)} پست زیاده؛ اگه تعامل هر پست پایین اومده، تعداد رو کمتر و کیفیت رو بیشتر کن.', '${_fa(recent.length)} posts a month is a lot — if engagement per post dropped, post less and better.')));
      } else {
        tips.add(GrowthTip('📅', tl('ریتم خوبی داری', 'Good rhythm'), tl('ماهی ${_fa(recent.length)} پست ریتم مناسبیه؛ همین رو حفظ کن.', '${_fa(recent.length)} posts a month is a good pace — keep it up.')));
      }
    }

    // 4) captions & hashtags of the best posts
    if (sorted.length >= 6) {
      final best = sorted.take(3).toList(), worst = sorted.reversed.take(3).toList();
      double len(List<SocialMedia> l) => l.map((p) => p.caption.length).reduce((a, b) => a + b) / l.length;
      double tags(List<SocialMedia> l) => l.map((p) => '#'.allMatches(p.caption).length).reduce((a, b) => a + b) / l.length;
      final ask = best.where((p) => p.caption.contains('؟') || p.caption.contains('?')).length;
      if (len(best) > len(worst) * 1.4) {
        tips.add(GrowthTip('✍️', tl('کپشن کامل‌تر بنویس', 'Write fuller captions'), tl('پست‌های پرتعاملت کپشن بلندتری داشتن (حدود ${_fa(len(best).round())} حرف). قیمت، سایز و نحوه‌ی سفارش رو تو کپشن بنویس.', 'Your best posts had longer captions (about ${_fa(len(best).round())} characters). Put price, sizes and how to order in the caption.')));
      } else if (len(best) * 1.4 < len(worst)) {
        tips.add(GrowthTip('✍️', tl('کپشن کوتاه و سرراست', 'Short, direct captions'), tl('پست‌های پرتعاملت کپشن کوتاه‌تری داشتن؛ جمله‌ی اول رو جذاب کن و بقیه رو خلاصه.', 'Your best posts had shorter captions — make the first line catchy and keep the rest brief.')));
      }
      if (ask >= 2) {
        tips.add(GrowthTip('💬', tl('سؤال بپرس', 'Ask a question'), tl('تو کپشن ${_fa(ask)} تا از بهترین پست‌هات سؤال بوده؛ آخر هر کپشن یه سؤال ساده بپرس تا کامنت بیشتری بگیری.', '${_fa(ask)} of your best posts asked a question — end each caption with a simple question to get more comments.')));
      }
      final bt = tags(best);
      if (bt >= 1) {
        tips.add(GrowthTip('#️⃣', tl('هشتگ', 'Hashtags'), tl('پست‌های پرتعاملت حدود ${_fa(bt.round())} هشتگ داشتن. ۳ تا ۵ هشتگ دقیق و مرتبط از ده‌ها هشتگ عمومی بهتره.', 'Your best posts had about ${_fa(bt.round())} hashtags. 3–5 precise, relevant hashtags beat dozens of generic ones.')));
      }
    }

    // 5) comments → sales
    final talky = sorted.where((p) => p.comments >= 5).length;
    if (talky > 0) {
      tips.add(GrowthTip('🤖', tl('کامنت‌ها رو به فروش تبدیل کن', 'Turn comments into sales'), tl('${_fa(talky)} تا از پست‌هات ۵ کامنت یا بیشتر دارن. برای پرکامنت‌ترین‌ها از «دایرکت هوشمند» قانون بذار تا قیمت یا لینک خودکار بره.', '${_fa(talky)} of your posts have 5+ comments. Add an auto-DM to the busiest ones in Manage page so the price or link goes out by itself.')));
    }

    if (!enough) {
      tips.add(GrowthTip('📈', tl('داده کمه', 'Not enough data'), tl('برای پیشنهادهای دقیق‌تر دست‌کم ۶ پست لازمه؛ با هر پست جدید، این بخش دقیق‌تر می‌شه.', 'At least 6 posts are needed for sharper tips — this gets better with every new post.')));
    }

    return PageReport(
      followers: followers,
      followerDelta: delta,
      reach: reach,
      views: views,
      profileViews: profileViews,
      posts30: recent.length,
      top: top,
      bestDay: bestDay,
      bestHour: bestHour,
      reelAvg: reelAvg,
      postAvg: postAvg,
      reelCount: reels.length,
      postCount: normal.length,
      tips: tips,
      enough: enough,
      reachBefore: _deepNum(raw?['before'], const ['reach', 'accountsReached', 'accounts_reached']),
      viewsBefore: _deepNum(raw?['before'], const ['views', 'impressions', 'plays']),
      profileBefore: _deepNum(raw?['before'], const ['profile_views', 'profileViews', 'profileVisits']),
      week: WeekPosts.of(posts, now),
    );
  }

  // ── reading Instagram's numbers (shapes vary; look for the first number under a known name) ──
  static int? _deepNum(Object? v, List<String> keys, [int depth = 0]) {
    if (v == null || depth > 5) return null;
    if (v is Map) {
      for (final k in keys) {
        if (!v.containsKey(k)) continue;
        final x = v[k];
        if (x is num) return x.toInt();
        if (x is Map) {
          for (final n in const ['total', 'value', 'count', 'sum']) {
            if (x[n] is num) return (x[n] as num).toInt();
          }
          final s = _series(x);
          if (s.isNotEmpty) return s.reduce((a, b) => a + b);
        }
        if (x is List) {
          final s = _series(x);
          if (s.isNotEmpty) return s.reduce((a, b) => a + b);
        }
      }
      for (final x in v.values) {
        final r = _deepNum(x, keys, depth + 1);
        if (r != null) return r;
      }
    } else if (v is List) {
      for (final x in v) {
        final r = _deepNum(x, keys, depth + 1);
        if (r != null) return r;
      }
    }
    return null;
  }

  /// [{date, value}] / [{followers}] / {values:[…]} → numbers in order.
  static List<int> _series(Object? v, [int depth = 0]) {
    if (v == null || depth > 4) return const [];
    if (v is List) {
      final out = <int>[];
      for (final x in v) {
        if (x is num) {
          out.add(x.toInt());
        } else if (x is Map) {
          for (final n in const ['followers', 'value', 'count', 'total', 'followersCount']) {
            if (x[n] is num) {
              out.add((x[n] as num).toInt());
              break;
            }
          }
        }
      }
      if (out.isNotEmpty) return out;
      for (final x in v) {
        final r = _series(x, depth + 1);
        if (r.isNotEmpty) return r;
      }
      return const [];
    }
    if (v is Map) {
      for (final k in const ['data', 'values', 'series', 'stats', 'history', 'daily']) {
        final r = _series(v[k], depth + 1);
        if (r.isNotEmpty) return r;
      }
      for (final x in v.values) {
        if (x is List || x is Map) {
          final r = _series(x, depth + 1);
          if (r.isNotEmpty) return r;
        }
      }
    }
    return const [];
  }

  /// Instagram's best time to post → (weekday 1 = Monday, hour) on this phone's clock.
  /// Zernio gives each slot as `day_of_week` (0 = Monday), `hour` in UTC, the average engagement
  /// and how many posts it's from. Day and hour move together: 21:00 UTC on Thursday is Friday in Iran.
  static (int?, int?) bestTimeFrom(Object? v, Duration zone) {
    final slots = <Map>[];
    void walk(Object? x, int d) {
      if (d > 5 || x == null) return;
      if (x is Map) {
        if (x['hour'] is num) slots.add(x);
        for (final y in x.values) {
          walk(y, d + 1);
        }
      } else if (x is List) {
        for (final y in x) {
          walk(y, d + 1);
        }
      }
    }

    walk(v, 0);
    double avg(Map m) {
      for (final k in const ['avg_engagement', 'avgEngagement', 'averageEngagement', 'engagement', 'engagementRate', 'score', 'value']) {
        if (m[k] is num) return (m[k] as num).toDouble();
      }
      return 0;
    }

    double posts(Map m) => ((m['post_count'] ?? m['postCount'] ?? 1) as num).toDouble();
    slots.removeWhere((m) => avg(m) <= 0 || (m['post_count'] ?? m['postCount'] ?? 1) is! num || posts(m) <= 0);
    if (slots.isEmpty) return (null, null);
    // one lucky post isn't a pattern: a slot of few posts is pulled toward the page's average
    final n = slots.fold<double>(0, (x, m) => x + posts(m));
    final mean = slots.fold<double>(0, (x, m) => x + avg(m) * posts(m)) / n;
    double score(Map m) => (avg(m) * posts(m) + mean * 3) / (posts(m) + 3);
    slots.sort((a, b) => score(b).compareTo(score(a)));
    final s = slots.first;
    int? day; // 1 = Monday, still in UTC
    final z = s['day_of_week'], js = s['dayOfWeek'] ?? s['day'] ?? s['weekday'];
    if (z is num) {
      day = z.toInt() % 7 + 1;
    } else if (js is num) {
      day = js.toInt() == 0 ? 7 : (js >= 1 && js <= 7 ? js.toInt() : null); // 0 = Sunday
    } else if (js is String) {
      const names = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
      final i = names.indexWhere(js.toLowerCase().startsWith);
      day = i < 0 ? null : i + 1;
    }
    // the slot is a whole hour; its middle, on this clock, names the hour (17:00–18:00 UTC → 21 in Iran)
    final min = (s['hour'] as num).toInt().clamp(0, 23) * 60 + 30 + zone.inMinutes;
    final shift = (min / 1440).floor();
    final hour = (min - shift * 1440) ~/ 60;
    return (day == null ? null : (day - 1 + shift + 7) % 7 + 1, hour);
  }

  static String _fa(int n) {
    const d = '۰۱۲۳۴۵۶۷۸۹';
    return '$n'.replaceAllMapped(RegExp(r'\d'), (m) => d[int.parse(m[0]!)]);
  }

  static String _x(double r) {
    final v = (r * 10).round() / 10;
    final s = v == v.roundToDouble() ? '${v.toInt()}' : '$v';
    return s.replaceAll('.', '٫').replaceAllMapped(RegExp(r'\d'), (m) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(m[0]!)]);
  }

  static String dayFa(int weekday) => _dayFa(weekday);

  static String _dayFa(int weekday) => const {
        1: 'دوشنبه',
        2: 'سه‌شنبه',
        3: 'چهارشنبه',
        4: 'پنج‌شنبه',
        5: 'جمعه',
        6: 'شنبه',
        7: 'یکشنبه',
      }[weekday]!;
}

class GrowthTip {
  GrowthTip(this.emoji, this.title, this.body);
  final String emoji, title, body;
}

/// This week's posts (the week starts on Saturday).
class WeekPosts {
  const WeekPosts(this.posts, this.reels, this.perWeek);

  /// Out since Saturday: all of them, and the reels among them.
  final int posts, reels;

  /// How many a week, over the last 30 days.
  final double perWeek;

  static DateTime start(DateTime now) => DateTime(now.year, now.month, now.day - (now.weekday + 1) % 7);

  static WeekPosts of(List<SocialMedia> posts, DateTime now) {
    final from = start(now);
    final l = posts.where((p) => p.at != null && !p.at!.isBefore(from)).toList();
    final month = posts.where((p) => p.at != null && now.difference(p.at!).inDays < 30).length;
    return WeekPosts(l.length, l.where((p) => p.kind == PostKind.reel).length, month / 30 * 7);
  }
}

/// One of this week's three things to do, with where it stands.
class WeekTask {
  const WeekTask(this.id, this.title, this.why, this.done, this.target);

  /// 'comments' | 'posts' | 'reels' | 'rules' | 'time'
  final String id;
  final String title, why;
  final int done, target;
  bool get over => done >= target;

  /// The three that matter most now, each from a number of the page's own.
  /// [waiting]: comments nobody answered (null = not known). [covered]: posts that have their own smart DM.
  static List<WeekTask> of(PageReport r, List<SocialMedia> posts, {int? waiting, Set<String>? covered}) {
    String n(num x) => PageReport._fa(x.round());
    final out = <WeekTask>[];
    if ((waiting ?? 0) > 0) {
      out.add(WeekTask('comments', tl('${n(waiting!)} کامنت بی‌جواب رو جواب بده', 'Answer $waiting waiting comments'),
          tl('هر کامنت بی‌جواب ممکنه یه مشتری باشه.', 'Each of them may be a customer.'), 0, waiting));
    }
    final target = r.week.perWeek.ceil().clamp(2, 5).toInt();
    out.add(WeekTask('posts', tl('این هفته ${n(target)} تا پست یا ریلز بذار', 'Post $target times this week'),
        r.posts30 == 0
            ? tl('۳۰ روزه چیزی نذاشتی.', 'Nothing went out in 30 days.')
            : tl('۳۰ روز گذشته ${n(r.posts30)} تا گذاشتی، یعنی هفته‌ای حدود ${PageReport._x(r.week.perWeek)} تا.', 'You posted ${r.posts30} times in 30 days, about ${r.week.perWeek.toStringAsFixed(1)} a week.'),
        r.week.posts, target));
    if (covered != null) {
      final talky = posts.where((p) => p.kind != PostKind.story && p.comments >= 5).take(10).toList();
      final has = talky.where((p) => covered.contains(p.id)).length;
      if (talky.length > has) {
        out.add(WeekTask('rules', tl('برای پست‌های پرکامنتت دایرکت هوشمند بذار', 'Smart DMs on your busiest posts'),
            tl('${n(talky.length)} تا از پست‌های اخیرت ۵ کامنت یا بیشتر گرفتن.', '${talky.length} recent posts got 5 or more comments.'), has, talky.length));
      }
    }
    if (r.reelCount >= 2 && r.postCount >= 2 && r.reelAvg > r.postAvg * 1.25) {
      out.add(WeekTask('reels', tl('۲ تاش ریلز باشه', 'Make two of them reels'),
          tl('تعامل ریلزهات ${PageReport._x(r.reelAvg / max(r.postAvg, 1))} برابر پست‌هاته.', 'Your reels get ${(r.reelAvg / max(r.postAvg, 1)).toStringAsFixed(1)}× your posts.'), r.week.reels, 2));
    }
    if (out.length < 3 && r.bestHour != null) {
      final d = r.bestDay == null ? '' : '${PageReport.dayFa(r.bestDay!)} ';
      out.add(WeekTask('time', tl('مهم‌ترین پستت رو $dحدود ساعت ${n(r.bestHour!)} بذار', 'Put your main post up around ${r.bestHour}:00'),
          tl('پست‌هات اون موقع بیشترین تعامل رو گرفتن.', 'That’s when your posts did best.'), 0, 1));
    }
    return out.take(3).toList();
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:inzo/social/insights.dart';
import 'package:inzo/social/social_api.dart';

/// 0.89 (29-12): the Instagram page's numbers.
void main() {
  const iran = Duration(hours: 3, minutes: 30);
  (int?, int?) best(List<Map<String, Object>> slots, [Duration z = iran]) => PageReport.bestTimeFrom({'slots': slots}, z);

  group('P1: the best time, on the shop\'s clock', () {
    test('0 is Monday, and the hour is UTC', () {
      expect(best([{'day_of_week': 0, 'hour': 17, 'avg_engagement': 9.0, 'post_count': 5}]), (1, 21));
      expect(best([{'day_of_week': 6, 'hour': 5, 'avg_engagement': 9.0, 'post_count': 5}]), (7, 9));
    });
    test('after midnight here it\'s the next day', () {
      expect(best([{'day_of_week': 3, 'hour': 21, 'avg_engagement': 9.0, 'post_count': 5}]), (5, 1)); // Thursday → Friday 01:00
      expect(best([{'day_of_week': 6, 'hour': 23, 'avg_engagement': 9.0, 'post_count': 5}]), (1, 3)); // Sunday → Monday
      expect(best([{'day_of_week': 0, 'hour': 2, 'avg_engagement': 9.0, 'post_count': 5}], const Duration(hours: -5)), (7, 21)); // west: the day before
    });
    test('one lucky post doesn\'t beat ten steady ones', () {
      expect(
          best([
            {'day_of_week': 1, 'hour': 10, 'avg_engagement': 120.0, 'post_count': 1},
            {'day_of_week': 4, 'hour': 16, 'avg_engagement': 100.0, 'post_count': 10},
            {'day_of_week': 2, 'hour': 8, 'avg_engagement': 20.0, 'post_count': 10},
          ]),
          (5, 20));
    });
    test('nothing known: nothing said', () {
      expect(best(const []), (null, null));
      expect(best([{'day_of_week': 1, 'hour': 10, 'avg_engagement': 0, 'post_count': 0}]), (null, null));
      expect(PageReport.bestTimeFrom(null, iran), (null, null));
    });
  });

  SocialMedia post(int i, {String type = 'post', int likes = 10, int comments = 0, int saves = 0, int shares = 0, DateTime? at}) =>
      SocialMedia(id: 'x$i', type: type, likes: likes, comments: comments, saves: saves, shares: shares, at: at ?? DateTime(2026, 12, 20 - i));

  test('P3: a save and a share count', () {
    expect(PageReport.engagement(post(1, saves: 5, shares: 2)) - PageReport.engagement(post(1)), 28);
    expect(SocialMedia.fromJson({'id': '1', 'type': 'reel', 'saves': 4, 'shares': 3, 'reach': 90}).saves, 4);
  });

  test('P2 and the month before', () {
    final r = PageReport.build(SocialMediaList([post(1)], const [], 'x'), {
      'insights': {'metrics': {'reach': {'total': 900}, 'views': {'total': 1500}, 'profile_views': {'total': 70}}},
      'before': {'metrics': {'reach': {'total': 600}, 'views': {'total': 1000}, 'profile_views': {'total': 35}}},
    });
    expect([r.reach, r.views, r.profileViews, r.reachBefore, r.viewsBefore, r.profileBefore], [900, 1500, 70, 600, 1000, 35]);
  });

  test('the week\'s three things, each with its number', () {
    final now = DateTime(2026, 12, 29, 12); // a Tuesday; the week began on Saturday the 26th
    expect(WeekPosts.start(now), DateTime(2026, 12, 26));
    expect(WeekPosts.start(DateTime(2026, 12, 26, 1)), DateTime(2026, 12, 26));
    expect(WeekPosts.start(DateTime(2026, 12, 25, 23)), DateTime(2026, 12, 19));
    final posts = [
      post(1, at: DateTime(2026, 12, 27), type: 'reel', likes: 100, comments: 9),
      post(2, at: DateTime(2026, 12, 25), type: 'reel', likes: 90),
      post(3, at: DateTime(2026, 12, 10)),
      post(4, at: DateTime(2026, 12, 5), comments: 6),
    ];
    final r = PageReport.build(SocialMediaList(posts, const [], 'x'), null, now0: now, zone: iran);
    expect([r.week.posts, r.week.reels, r.posts30], [1, 1, 4]);
    final t = WeekTask.of(r, posts, waiting: 3, covered: {'x1'});
    expect([for (final x in t) (x.id, x.done, x.target)], [('comments', 0, 3), ('posts', 1, 2), ('rules', 1, 2)]);
    final u = WeekTask.of(r, posts, waiting: 0, covered: {'x1', 'x4'});
    expect([for (final x in u) x.id], ['posts', 'reels']);
  });

  test('a rule keeps everything it was given', () {
    final a = Automation(dms: ['سلام'], exclude: ['ارزون'], quick: ['قیمت؟'], cardTitle: 'مانتو', cardSub: '۵۰۰', pid: 'p1', gateText: 'فالو کن');
    final b = a.copy();
    expect([b.exclude, b.quick, b.cardTitle, b.cardSub, b.pid, b.gateText], [['ارزون'], ['قیمت؟'], 'مانتو', '۵۰۰', 'p1', 'فالو کن']);
  });
}

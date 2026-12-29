import '../app_state.dart';
import '../data.dart';
import 'social_api.dart';

/// Someone touched a post or a smart DM before they bought.
class Touch {
  Touch(String user, this.at, {this.post = '', this.rule = ''}) : user = clean(user);
  final String user, post, rule;
  final DateTime at;

  static String clean(String u) => u.replaceAll('@', '').trim().toLowerCase();
}

/// What a post (or a smart DM) sold — honestly: only people who commented on it or got its DM and
/// bought within a week. Someone who only saw it can't be known, and isn't counted.
class PostSales {
  PostSales._();

  /// post / rule → (orders, money that came for them).
  final Map<String, (int, int)> byPost = {}, byRule = {};

  /// The list of a rule was cut short (more people than it gives): the numbers are «at least».
  bool partial = false;

  static const window = Duration(days: 7);

  static PostSales of(AppState store, Iterable<Touch> touches) {
    final out = PostSales._();
    final who = <String, List<Touch>>{};
    for (final t in touches) {
      if (t.user.isNotEmpty) (who[t.user] ??= []).add(t);
    }
    if (who.isEmpty) return out;
    for (final c in store.customers) {
      final l = who[Touch.clean(c.handle ?? '')];
      if (l == null) continue;
      for (final o in store.ordersOf(c.id)) {
        if (o.status == OrderStatus.canceled || o.received <= 0) continue;
        // an order counts once: for the last thing they touched before it
        Touch? post, rule;
        for (final t in l) {
          if (t.at.isAfter(o.createdAt) || o.createdAt.difference(t.at) > window) continue;
          if (t.post.isNotEmpty && (post == null || t.at.isAfter(post.at))) post = t;
          if (t.rule.isNotEmpty && (rule == null || t.at.isAfter(rule.at))) rule = t;
        }
        if (post != null) {
          final x = out.byPost[post.post] ?? (0, 0);
          out.byPost[post.post] = (x.$1 + 1, x.$2 + o.received);
        }
        if (rule != null) {
          final x = out.byRule[rule.rule] ?? (0, 0);
          out.byRule[rule.rule] = (x.$1 + 1, x.$2 + o.received);
        }
      }
    }
    return out;
  }

  static PostSales? _last;
  static DateTime _at = DateTime(2000);
  static PostSales? get last => _last;

  /// From the last comments and the lists of the rules that sent something (eight at most, one after the other).
  static Future<PostSales> load(AppState store, List<Automation> autos, {List<SocialComment>? comments}) async {
    if (_last != null && DateTime.now().difference(_at).inMinutes < 10) return _last!;
    final touches = <Touch>[for (final c in comments ?? const <SocialComment>[]) if (!c.isReply && c.conv == null) Touch(c.user, c.at, post: c.postId)];
    var partial = false;
    final l = autos.where((a) => a.postId != 'next' && (a.stats['sent'] ?? 0) > 0).toList()..sort((a, b) => (b.stats['sent'] ?? 0).compareTo(a.stats['sent'] ?? 0));
    for (final a in l.take(8)) {
      try {
        final (people, all) = await SocialApi.rulePeople(a.id);
        partial = partial || !all;
        for (final p in people) {
          if (p.status == 'sent' && p.at != null) touches.add(Touch(p.user, p.at!, post: a.postId, rule: a.id));
        }
      } catch (_) {
        partial = true;
      }
    }
    _at = DateTime.now();
    return _last = of(store, touches)..partial = partial || l.length > 8;
  }
}

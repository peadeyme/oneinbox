import 'dart:async';

import '../data.dart' show MsgButton;
import '../server.dart';
import 'card_sync.dart';

/// Instagram / WhatsApp through Inzo's server (which talks to Zernio).
/// Nothing here holds a key: the phone only ever sees api.inzochat.ir.
class SocialApi {
  SocialApi._();

  static String pf(bool ig) => ig ? 'instagram' : 'whatsapp';

  static Future<SocialStatus> status() async => SocialStatus.fromJson(await Server.call('GET', '/social'));

  /// A one-time link to Instagram's / Meta's own page.
  static Future<String> connectUrl(bool ig) async => (await Server.call('POST', '/social/connect', body: {'platform': pf(ig)}))['url'].toString();

  static Future<void> disconnect(bool ig) => Server.call('POST', '/social/disconnect', body: {'platform': pf(ig)});

  static Future<(List<SocialConv>, String?)> conversations(bool ig, {String? cursor, String? since}) async {
    final j = await Server.call('GET',
        '/social/conversations?platform=${pf(ig)}&cursor=${Uri.encodeQueryComponent(cursor ?? '')}&since=${Uri.encodeQueryComponent(since ?? '')}');
    lastServerTime = _s(j['now']) ?? lastServerTime;
    return (_list(j['list']).map(SocialConv.fromJson).toList(), _s(j['next']));
  }

  /// Photo, full name and last message for chats the list left blank (cached on the server).
  /// A customer's profile photo through Inzo (when Instagram's own link doesn't open).
  static Future<List<int>> pic(bool ig, String conv) => Server.callBytes('GET', '/social/pic?platform=${pf(ig)}&conv=${Uri.encodeQueryComponent(conv)}');

  static Future<List<SocialConv>> enrich(bool ig, List<String> convs) async {
    final j = await Server.call('POST', '/social/enrich', body: {'platform': pf(ig), 'convs': convs});
    return _list(j['list']).map(SocialConv.fromJson).toList();
  }

  /// Server clock of the last conversations answer (for "what changed since").
  static String? lastServerTime;

  static Future<(List<SocialMsg>, String?)> messages(bool ig, String conv, {String? cursor}) async {
    final j = await Server.call('GET', '/social/messages?platform=${pf(ig)}&conv=${Uri.encodeQueryComponent(conv)}&cursor=${Uri.encodeQueryComponent(cursor ?? '')}');
    return (_list(j['list']).map(SocialMsg.fromJson).toList(), _s(j['next']));
  }

  /// → the sent message's id, when the service says it.
  static Future<String?> send(bool ig, String conv,
          {String text = '', String? url, String type = 'image', bool humanAgent = false, String? replyTo, bool heart = false, String? sharedMediaId}) async {
    final j = await Server.call('POST', '/social/send', body: {
        'platform': pf(ig),
        'conv': conv,
        'text': text,
        if (url != null) 'url': url,
        if (url != null) 'type': type,
        if (humanAgent) 'humanAgent': true,
        if (replyTo != null) 'replyTo': replyTo,
        if (heart) 'sticker': 'like_heart',
        if (sharedMediaId != null) 'sharedMediaId': sharedMediaId,
      });
    return j['id'] == null ? null : '${j['id']}';
  }

  /// A fresh link for a DM photo / video (Instagram's links expire after a while).
  static Future<String?> attachmentUrl(bool ig, String conv, String msg, int index) async {
    final j = await Server.call('GET', '/social/att?platform=${pf(ig)}&conv=${Uri.encodeQueryComponent(conv)}&msg=${Uri.encodeQueryComponent(msg)}&i=$index');
    return _url(j['url']);
  }

  /// Another business / creator page: profile + recent posts.
  static Future<PageLookup> lookup(String username) async =>
      PageLookup.fromJson(await Server.call('GET', '/social/lookup?username=${Uri.encodeQueryComponent(username)}'));

  /// Posts your page is tagged in.
  static Future<List<SocialMedia>> tags() async =>
      _list((await Server.call('GET', '/social/tags'))['list']).map(SocialMedia.fromJson).toList();

  /// A live story's numbers.
  static Future<Map<String, int>> storyInsights(String id) async {
    final j = await Server.call('GET', '/social/stories/$id/insights');
    return {for (final e in j.entries) if (e.value is num) e.key: (e.value as num).toInt()};
  }

  static Future<void> read(bool ig, String conv) => Server.call('POST', '/social/read', body: {'platform': pf(ig), 'conv': conv});

  static Future<String> upload(String filePath) async => (await Server.upload('/social/upload', filePath))['url'].toString();

  static Future<List<SocialEvent>> events(int after) async =>
      _list((await Server.call('GET', '/social/events?after=$after'))['list']).map(SocialEvent.fromJson).toList();

  // ── comments ──
  static Future<List<SocialComment>> recentComments() async =>
      _list((await Server.call('GET', '/social/comments'))['list']).map(SocialComment.fromFeed).toList();

  static Future<(List<SocialComment>, Map<String, dynamic>?)> postComments(String postId) async {
    final j = await Server.call('GET', '/social/comments/${Uri.encodeComponent(postId)}');
    final post = j['post'] is Map ? Map<String, dynamic>.from(j['post'] as Map) : null;
    return (_list(j['list']).map((c) => SocialComment.fromPost(c, postId)).toList(), post);
  }

  static Future<void> replyComment(String postId, String commentId, String text, {bool private = false}) =>
      Server.call('POST', '/social/comments/reply', body: {'postId': postId, 'commentId': commentId, 'text': text, 'private': private});

  static Future<void> hideComment(String postId, String commentId, bool hide) =>
      Server.call('POST', '/social/comments/hide', body: {'postId': postId, 'commentId': commentId, 'hide': hide});

  static Future<void> deleteComment(String postId, String commentId) =>
      Server.call('POST', '/social/comments/delete', body: {'postId': postId, 'commentId': commentId});

  // ── page ──
  /// C34 (19-12): the last answer, shown at once next time while a fresh one loads.
  static SocialMediaList? lastMedia;
  static List<Automation>? lastAutos;

  static Future<SocialMediaList> media({bool fresh = false}) async =>
      lastMedia = SocialMediaList.fromJson(await Server.call('GET', fresh ? '/social/media?fresh=1' : '/social/media'));

  static Future<Map<String, dynamic>> insights() => Server.call('GET', '/social/insights');

  // ── publishing ──
  static Future<Map<String, dynamic>> publish(Map<String, dynamic> body) => Server.call('POST', '/social/publish', body: body);

  static Future<(int?, int?)> publishLimit() async {
    final j = await Server.call('GET', '/social/publish/limit');
    int? n(Object? v) => v is num ? v.toInt() : int.tryParse('$v');
    return (n(j['used']), n(j['total']));
  }

  static Future<List<ScheduledPost>> scheduled() async =>
      _list((await Server.call('GET', '/social/scheduled'))['list']).map(ScheduledPost.fromJson).toList();

  static Future<void> cancelScheduled(String id) => Server.call('DELETE', '/social/scheduled/$id');

  /// C7 (24-12): a scheduled post at another time.
  static Future<void> moveScheduled(String id, DateTime at) => Server.call('PATCH', '/social/scheduled/$id', body: {'at': at.toUtc().toIso8601String()});

  // ── smart DMs ──
  static Future<List<Automation>> automations() async {
    final l = lastAutos = _list((await Server.call('GET', '/social/automations'))['list']).map(Automation.fromJson).toList();
    unawaited(CardSync.learn(l));
    return l;
  }

  /// What the last save couldn't take off (Instagram's side kept it): 'replies' · 'image'.
  static List<String> lastKept = const [];

  /// Who got a rule's DM, newest first, and whether that's all of them.
  static Future<(List<RulePerson>, bool)> rulePeople(String id) async {
    final j = await Server.call('GET', '/social/automations/$id/people', wait: const Duration(seconds: 40));
    return (_list(j['list']).map(RulePerson.fromJson).toList(), j['more'] != true);
  }

  static Future<Automation> saveAutomation(Automation a) async {
    lastKept = const [];
    final j = a.id.isEmpty
        ? await Server.call('POST', '/social/automations', body: a.toJson())
        : await Server.call('PATCH', '/social/automations/${a.id}', body: a.toJson());
    lastKept = [for (final x in (j['kept'] as List? ?? const [])) '$x'];
    return Automation.fromJson(Map<String, dynamic>.from(j['automation'] as Map));
  }

  static Future<void> setAutomationActive(String id, bool on) => Server.call('PATCH', '/social/automations/$id', body: {'active': on});

  /// C5: the next-post rule landed on the wrong post: off it, and it waits for the next one again.
  static Future<void> nextWrong(int rule) => Server.call('POST', '/social/automations/next-$rule/wrong');

  static Future<void> deleteAutomation(String id) => Server.call('DELETE', '/social/automations/$id');

  /// Instagram ice breakers: up to 4 (question, answer) a person can tap before writing.
  static Future<List<(String, String)>> iceBreakers() async =>
      _list((await Server.call('GET', '/social/icebreakers'))['list']).map((x) => ('${x['q'] ?? ''}', '${x['a'] ?? ''}')).toList();

  static Future<void> saveIceBreakers(List<(String, String)> list) =>
      Server.call('PUT', '/social/icebreakers', body: {'list': [for (final x in list) {'q': x.$1, 'a': x.$2}]});

  static Future<(bool, String)> welcome(bool ig) async {
    final j = await Server.call('GET', '/social/settings?platform=${pf(ig)}');
    return (j['welcomeOn'] == true, (j['welcomeText'] ?? '').toString());
  }

  static Future<void> setWelcome(bool ig, bool on, String text) =>
      Server.call('POST', '/social/settings', body: {'platform': pf(ig), 'welcomeOn': on, 'welcomeText': text});

  // ── helpers ──
  static List<Map<String, dynamic>> _list(Object? v) =>
      v is List ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];

  static String? _s(Object? v) => v == null || '$v'.isEmpty ? null : '$v';
}

DateTime? _date(Object? v) {
  if (v == null) return null;
  if (v is num) return DateTime.fromMillisecondsSinceEpoch(v > 1e12 ? v.toInt() : v.toInt() * 1000);
  return DateTime.tryParse('$v')?.toLocal();
}

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

String? _url(Object? v) => v is String && v.startsWith('http') ? v : null;

class SocialAccount {
  SocialAccount(this.id, this.username, this.name, this.picture);
  final String id;
  final String username;
  final String name;
  final String? picture;

  static SocialAccount? fromJson(Object? j) {
    if (j is! Map) return null;
    return SocialAccount('${j['id'] ?? ''}', '${j['username'] ?? ''}', '${j['name'] ?? ''}', _url(j['picture']));
  }
}

class SocialStatus {
  SocialStatus({
    required this.ready,
    required this.business,
    required this.active,
    required this.igOn,
    required this.waOn,
    this.ig,
    this.wa,
    this.waUsed = 0,
    this.waCap = 1000,
    this.lastEvent = 0,
  });

  final bool ready, business, active, igOn, waOn;
  final SocialAccount? ig, wa;
  final int waUsed, waCap, lastEvent;

  factory SocialStatus.fromJson(Map<String, dynamic> j) {
    final en = j['enabled'] is Map ? j['enabled'] as Map : const {};
    final w = j['wa'] is Map ? j['wa'] as Map : const {};
    return SocialStatus(
      ready: j['ready'] == true,
      business: j['business'] != false,
      active: j['active'] == true,
      igOn: en['instagram'] != false,
      waOn: en['whatsapp'] != false,
      ig: SocialAccount.fromJson(j['instagram']),
      wa: SocialAccount.fromJson(j['whatsapp']),
      waUsed: _int(w['used']),
      waCap: w['cap'] == null ? 1000 : _int(w['cap']),
      lastEvent: _int(j['lastEvent']),
    );
  }
}

class SocialConv {
  SocialConv(this.id, this.name, this.username, this.picture, this.last, this.at, this.unread,
      {this.follows, this.verified = false, this.archived = false, this.url, this.lastOut, this.lastKind, this.participant = ''});
  final String id, name, username, last;
  /// The person's own account id (the same whichever chat id they come under).
  final String participant;
  final String? picture, url;
  final DateTime? at;
  final int unread;
  /// Instagram: whether this person follows your page (null = unknown).
  final bool? follows;
  final bool verified;
  final bool archived;

  /// Who wrote the last message (true = you) and what it was, when the server knows.
  final bool? lastOut;
  final String? lastKind;

  factory SocialConv.fromJson(Map<String, dynamic> j) => SocialConv(
        '${j['id'] ?? ''}',
        '${j['name'] ?? ''}',
        '${j['username'] ?? ''}',
        _url(j['picture']),
        '${j['last'] ?? ''}',
        _date(j['at']),
        _int(j['unread']),
        follows: j['follows'] is bool ? j['follows'] as bool : null,
        verified: j['verified'] == true,
        archived: j['status'] == 'archived',
        url: _url(j['url']),
        lastOut: j['lastOut'] is bool ? j['lastOut'] as bool : (j['out'] is bool ? j['out'] as bool : null),
        lastKind: j['lastKind'] is String ? j['lastKind'] as String : (j['kind'] is String ? j['kind'] as String : null),
        participant: '${j['participant'] ?? ''}',
      );

  String get title => name.isNotEmpty ? name : (username.isNotEmpty ? username : 'کاربر');
}

class SocialAtt {
  SocialAtt(this.type, this.kind, this.url, this.name,
      {this.mime = '', this.preview, this.title, this.subtitle, this.link, this.refresh = false, this.index = 0, this.buttons = const []});
  /// Template buttons (link / reply / other).
  final List<MsgButton> buttons;
  final String type, kind, mime;
  final String? url, name, preview, title, subtitle, link;
  /// Instagram can hand out a fresh link later (through /social/att).
  final bool refresh;
  final int index;

  factory SocialAtt.fromJson(Map<String, dynamic> j) => SocialAtt(
        '${j['type'] ?? 'file'}',
        '${j['kind'] ?? ''}',
        _url(j['url']),
        j['name']?.toString(),
        mime: '${j['mime'] ?? ''}',
        preview: _url(j['preview']),
        title: j['title']?.toString(),
        subtitle: j['subtitle']?.toString(),
        link: _url(j['link']),
        refresh: j['refresh'] == true,
        index: _int(j['index']),
        buttons: socialButtons(j['buttons']),
      );
}

List<MsgButton> socialButtons(Object? v) => v is List
    ? [for (final b in v.whereType<Map>()) MsgButton.fromJson(Map<String, dynamic>.from(b))].where((b) => b.text.isNotEmpty).toList()
    : const [];

/// Another Instagram page (business discovery).
class PageLookup {
  PageLookup({required this.username, this.name, this.bio, this.website, this.picture, this.followers, this.follows, this.mediaCount, this.media = const []});
  final String username;
  final String? name, bio, website, picture;
  final int? followers, follows, mediaCount;
  final List<SocialMedia> media;

  factory PageLookup.fromJson(Map<String, dynamic> j) {
    int? n(Object? v) => v is num ? v.toInt() : null;
    return PageLookup(
      username: '${j['username'] ?? ''}',
      name: j['name']?.toString(),
      bio: j['bio']?.toString(),
      website: j['website']?.toString(),
      picture: _url(j['picture']),
      followers: n(j['followers']),
      follows: n(j['follows']),
      mediaCount: n(j['mediaCount']),
      media: SocialApi._list(j['media']).map(SocialMedia.fromJson).toList(),
    );
  }
}

class SocialMsg {
  SocialMsg({
    required this.id,
    required this.out,
    required this.text,
    required this.at,
    required this.att,
    this.storyReply = false,
    this.storyUrl,
    this.storyMention = false,
    this.deleted = false,
    this.read = false,
    this.quoted,
    this.reaction,
    this.hidden = false,
    this.failed = false,
    this.quick = const [],
  });

  /// Quick replies under the message.
  final List<MsgButton> quick;
  final String id;
  final bool out;
  final String text;
  final DateTime at;
  final List<SocialAtt> att;
  final bool storyReply, storyMention, deleted, read, hidden, failed;
  final String? storyUrl, quoted, reaction;

  factory SocialMsg.fromJson(Map<String, dynamic> j) => SocialMsg(
        id: '${j['id'] ?? ''}',
        out: j['out'] == true,
        text: '${j['text'] ?? ''}',
        at: _date(j['at']) ?? DateTime.now(),
        att: SocialApi._list(j['att']).map(SocialAtt.fromJson).toList(),
        storyReply: j['storyReply'] != null,
        storyUrl: _url(j['storyReply']),
        storyMention: j['storyMention'] == true,
        deleted: j['deleted'] == true,
        read: j['read'] == true,
        quoted: j['quoted'] == null || '${j['quoted']}'.isEmpty ? null : '${j['quoted']}',
        reaction: j['reactions'] is List && (j['reactions'] as List).isNotEmpty && (j['reactions'] as List).first is Map
            ? '${((j['reactions'] as List).first as Map)['emoji'] ?? ''}'
            : null,
        hidden: j['hidden'] == true,
        failed: j['status'] == 'failed',
        quick: socialButtons(j['quick']),
      );
}

class SocialEvent {
  SocialEvent(this.id, this.platform, this.kind, this.data, this.at);
  final int id;
  final String platform, kind;
  final Map<String, dynamic> data;
  final DateTime at;

  bool get ig => platform == 'instagram';

  factory SocialEvent.fromJson(Map<String, dynamic> j) => SocialEvent(
        _int(j['id']),
        '${j['platform'] ?? ''}',
        '${j['kind'] ?? ''}',
        j['data'] is Map ? Map<String, dynamic>.from(j['data'] as Map) : {},
        _date(j['at']) ?? DateTime.now(),
      );
}

/// Where a comment came from.
enum PostKind { post, reel, story, live, ad }

PostKind postKindOf(String? t) => switch (t) {
      'reel' || 'video' => PostKind.reel,
      'story' => PostKind.story,
      _ => PostKind.post,
    };

class SocialComment {
  SocialComment({
    required this.id,
    required this.postId,
    required this.text,
    required this.user,
    required this.name,
    this.picture,
    required this.at,
    this.kind = PostKind.post,
    this.thumb,
    this.caption = '',
    this.permalink,
    this.hidden = false,
    this.likes = 0,
    this.isReply = false,
    this.replies = const [],
    this.conv,
    this.mention = false,
  });

  final String id, postId, text, user, name, caption;
  /// Story replies / mentions arrive as DMs: the conversation to answer in.
  final String? conv;
  final bool mention;
  bool get isStoryDm => conv != null;
  final String? picture, thumb, permalink;
  final DateTime at;
  final PostKind kind;
  bool hidden;
  final int likes;
  final bool isReply;
  final List<SocialComment> replies;

  /// Live replies you sent from Inzo (shown under the comment).
  final mine = <String>[];

  String get who => user.isNotEmpty ? '@$user' : (name.isNotEmpty ? name : 'کاربر');

  /// From the recent-comments feed (webhook events).
  factory SocialComment.fromFeed(Map<String, dynamic> j) => SocialComment(
        id: '${j['commentId'] ?? j['eventId'] ?? ''}',
        postId: '${j['postId'] ?? ''}',
        text: '${j['text'] ?? ''}',
        user: '${j['user'] ?? j['username'] ?? ''}',
        name: '${j['name'] ?? ''}',
        picture: _url(j['picture']),
        at: _date(j['at']) ?? DateTime.now(),
        kind: j['story'] != null
            ? PostKind.story
            : j['live'] == true
                ? PostKind.live
                : (j['ad'] == true ? PostKind.ad : postKindOf(j['postType']?.toString())),
        conv: j['story'] != null && '${j['conv'] ?? ''}'.isNotEmpty ? '${j['conv']}' : null,
        mention: j['story'] == 'mention',
        thumb: _url(j['thumb']),
        caption: '${j['caption'] ?? ''}',
        permalink: _url(j['permalink']),
        isReply: j['isReply'] == true,
      );

  /// From one post's full comment list.
  factory SocialComment.fromPost(Map<String, dynamic> j, String postId) => SocialComment(
        id: '${j['id'] ?? ''}',
        postId: postId,
        text: '${j['text'] ?? ''}',
        user: '${j['user'] ?? ''}',
        name: '${j['name'] ?? ''}',
        picture: _url(j['picture']),
        at: _date(j['at']) ?? DateTime.now(),
        hidden: j['hidden'] == true,
        likes: _int(j['likes']),
        replies: SocialApi._list(j['replies']).map((r) => SocialComment.fromPost(r, postId)).toList(),
      );
}

class SocialMedia {
  SocialMedia({required this.id, required this.type, this.thumb, this.caption = '', this.permalink, this.at, this.likes = 0, this.comments = 0, this.views = 0, this.reach = 0, this.saves = 0, this.shares = 0});
  final String id, type, caption;
  final String? thumb, permalink;
  final DateTime? at;
  final int likes, comments, views, reach, saves, shares;

  PostKind get kind => postKindOf(type);

  /// A short name for the post (first words of the caption).
  String get title {
    final c = caption.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (c.isEmpty) return kind == PostKind.story ? 'استوری' : (kind == PostKind.reel ? 'ریلز' : 'پست');
    return c.length > 40 ? '${c.substring(0, 40)}…' : c;
  }

  factory SocialMedia.fromJson(Map<String, dynamic> j) => SocialMedia(
        id: '${j['id'] ?? ''}',
        type: '${j['type'] ?? 'post'}',
        thumb: _url(j['thumb']),
        caption: '${j['caption'] ?? ''}',
        permalink: _url(j['permalink']),
        at: _date(j['at']),
        likes: _int(j['likes']),
        comments: _int(j['comments']),
        views: _int(j['views']),
        reach: _int(j['reach']),
        saves: _int(j['saves']),
        shares: _int(j['shares']),
      );
}

class SocialMediaList {
  SocialMediaList(this.posts, this.stories, this.username, {this.followers, this.mediaCount});
  final List<SocialMedia> posts, stories;
  final String username;
  final int? followers, mediaCount;

  factory SocialMediaList.fromJson(Map<String, dynamic> j) => SocialMediaList(
        SocialApi._list(j['posts']).map(SocialMedia.fromJson).toList(),
        SocialApi._list(j['stories']).map(SocialMedia.fromJson).toList(),
        '${j['username'] ?? ''}',
        followers: j['followers'] is num ? (j['followers'] as num).toInt() : null,
        mediaCount: j['mediaCount'] is num ? (j['mediaCount'] as num).toInt() : null,
      );
}

/// Someone a rule answered.
class RulePerson {
  RulePerson({this.user = '', this.name = '', this.at, this.status = '', this.clicked = false, this.error = ''});
  final String user, name, error;
  final DateTime? at;

  /// 'sent' | 'failed' | 'skipped' | 'gated' | 'pending'
  final String status;
  final bool clicked;

  factory RulePerson.fromJson(Map<String, dynamic> j) =>
      RulePerson(user: '${j['user'] ?? ''}', name: '${j['name'] ?? ''}', at: _date(j['at']), status: '${j['status'] ?? ''}', clicked: j['clicked'] == true, error: '${j['error'] ?? ''}');
}

/// A smart DM rule (comment → public reply + DM), run by the server side even when the phone is off.
class Automation {
  Automation({
    this.id = '',
    this.name = '',
    this.trigger = 'comment',
    this.postId = '',
    this.postTitle = '',
    this.thumb,
    this.postType,
    List<String>? keywords,
    this.match = 'contains',
    List<String>? replies,
    List<String>? dms,
    this.buttonTitle = '',
    this.buttonUrl = '',
    this.imageUrl = '',
    this.followersOnly = false,
    this.gateText = '',
    this.everyComment = false,
    this.likeComment = false,
    this.alsoDm = false,
    this.active = true,
    this.endsAt,
    this.fromAt,
    this.stats = const {},
    List<String>? exclude,
    List<String>? quick,
    this.cardTitle = '',
    this.cardSub = '',
    this.cardImage = '',
    this.pid = '',
  })  : exclude = exclude ?? [],
        quick = quick ?? [],
        keywords = keywords ?? [],
        replies = replies ?? [],
        dms = dms ?? [];

  String id, name, trigger, postId, postTitle, match, buttonTitle, buttonUrl, imageUrl, gateText;
  String? thumb, postType;
  List<String> keywords, replies, dms;
  bool followersOnly, everyComment, likeComment, active;
  /// The keywords also answer people who DM the word (not only comment it).
  bool alsoDm;
  DateTime? endsAt;

  /// C5 (24-12): a next-post rule only counts posts from this time on.
  DateTime? fromAt;
  Map<String, int> stats;

  /// 29-12: comments with one of these words never get it («ارزون‌تر دارید؟»).
  List<String> exclude;

  /// Ready answers to tap under the DM (not together with a button or a card).
  List<String> quick;

  /// A product's card in place of the text: its title, the line under it and its photo's address.
  /// [pid]: the product it's from; the app keeps the price and stock on it right.
  String cardTitle, cardSub, cardImage, pid;
  bool get hasCard => cardTitle.isNotEmpty;

  /// Applies to every post (no post chosen).
  bool get general => postId.isEmpty;

  factory Automation.fromJson(Map<String, dynamic> j) {
    List<String> ls(Object? v) => v is List ? v.map((e) => '$e').where((e) => e.isNotEmpty).toList() : <String>[];
    final st = j['stats'] is Map ? (j['stats'] as Map).map((k, v) => MapEntry('$k', _int(v))) : <String, int>{};
    return Automation(
      id: '${j['id'] ?? ''}',
      name: '${j['name'] ?? ''}',
      trigger: '${j['trigger'] ?? 'comment'}',
      postId: '${j['postId'] ?? ''}',
      postTitle: '${j['postTitle'] ?? ''}',
      thumb: _url(j['thumb']),
      postType: j['postType']?.toString(),
      keywords: ls(j['keywords']),
      match: '${j['match'] ?? 'contains'}',
      replies: ls(j['replies']),
      dms: ls(j['dms']),
      buttonTitle: '${j['buttonTitle'] ?? ''}',
      buttonUrl: '${j['buttonUrl'] ?? ''}',
      imageUrl: '${j['imageUrl'] ?? ''}',
      followersOnly: j['followersOnly'] == true,
      everyComment: j['everyComment'] == true,
      likeComment: j['likeComment'] == true,
      alsoDm: j['alsoDm'] == true,
      active: j['active'] != false,
      endsAt: _date(j['endsAt']),
      fromAt: _date(j['fromAt']),
      stats: st,
      exclude: ls(j['exclude']),
      quick: ls(j['quick']),
      cardTitle: j['card'] is Map ? '${(j['card'] as Map)['title'] ?? ''}' : '',
      cardSub: j['card'] is Map ? '${(j['card'] as Map)['sub'] ?? ''}' : '',
      cardImage: j['card'] is Map ? '${(j['card'] as Map)['image'] ?? ''}' : '',
      pid: '${j['pid'] ?? ''}',
      gateText: '${j['gateText'] ?? ''}',
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'trigger': trigger,
        'postId': postId,
        'postTitle': postTitle,
        'thumb': thumb ?? '',
        'postType': postType ?? '',
        'keywords': keywords,
        'match': match,
        'replies': replies,
        'dms': dms,
        'buttonTitle': buttonTitle,
        'buttonUrl': buttonUrl,
        'imageUrl': imageUrl,
        'followersOnly': followersOnly,
        'gateText': gateText,
        'everyComment': everyComment,
        'likeComment': likeComment,
        'alsoDm': alsoDm,
        'active': active,
        'endsAt': endsAt?.toUtc().toIso8601String(),
        'exclude': exclude,
        'quick': quick,
        'card': hasCard ? {'title': cardTitle, 'sub': cardSub, 'image': cardImage} : null,
        if (pid.isNotEmpty) 'pid': pid,
        if (fromAt != null) 'fromAt': fromAt!.toUtc().toIso8601String(),
      };

  Automation copy() => Automation.fromJson({...toJson(), 'id': id, 'stats': stats, 'endsAt': endsAt?.toIso8601String()})..gateText = gateText;
}

class ScheduledPost {
  ScheduledPost(this.id, this.caption, this.at, this.thumb, this.kind);
  final String id, caption, kind;
  final DateTime? at;
  final String? thumb;

  factory ScheduledPost.fromJson(Map<String, dynamic> j) =>
      ScheduledPost('${j['id'] ?? ''}', '${j['caption'] ?? ''}', _date(j['at']), _url(j['thumb']), '${j['kind'] ?? 'post'}');
}

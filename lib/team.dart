import 'server.dart';

/// What a team member may do. The owner (and a member with the «admin» role) can do all.
class Perm {
  static const reply = 'reply';
  static const allChats = 'allChats';
  static const orders = 'orders';
  static const receipts = 'receipts';
  static const reports = 'reports';
  static const customerPhone = 'customerPhone';
  static const stock = 'stock';
  static const settings = 'settings';
  static const publish = 'publish';
  static const automation = 'automation';

  /// Taking messages, photos, chats and orders away. Off for everyone, the manager too,
  /// until the owner turns it on.
  static const delete = 'delete';

  static const all = [reply, allChats, orders, receipts, reports, customerPhone, stock, settings, publish, automation, delete];

  static String fa(String p) => switch (p) {
        reply => 'جواب دادن به مشتری‌ها',
        allChats => 'دیدن همه‌ی چت‌ها (نه فقط چت‌های خودش)',
        orders => 'ثبت سفارش و فاکتور',
        receipts => 'تأیید رسید پرداخت',
        reports => 'دیدن سود و گزارش‌ها',
        customerPhone => 'دیدن شماره و آدرس مشتری',
        stock => 'محصول‌ها و موجودی انبار',
        settings => 'تنظیمات فروشگاه و متن‌های آماده',
        publish => 'انتشار پست، ریلز و استوری',
        automation => 'دایرکت هوشمند و پیام خوش‌آمد',
        delete => 'پاک کردن یا ویرایش پیام، عکس، چت و سفارش',
        _ => p,
      };

  static String en(String p) => switch (p) {
        reply => 'Reply to customers',
        allChats => 'See every chat (not only their own)',
        orders => 'Make orders and invoices',
        receipts => 'Confirm payment receipts',
        reports => 'See profit and reports',
        customerPhone => 'See customer phone and address',
        stock => 'Products and stock',
        settings => 'Shop settings and ready texts',
        publish => 'Publish posts, reels and stories',
        automation => 'Smart DMs and the welcome message',
        delete => 'Delete or edit messages, photos, chats and orders',
        _ => p,
      };
}

class TeamRole {
  static const roles = ['admin', 'operator', 'content', 'accountant', 'stock'];

  static String fa(String r) => switch (r) {
        'owner' => 'صاحب فروشگاه',
        'admin' => 'مدیر',
        'operator' => 'اپراتور',
        'content' => 'تولیدکننده‌ی محتوا',
        'accountant' => 'حسابدار',
        'stock' => 'انباردار',
        _ => r,
      };

  static String en(String r) => switch (r) {
        'owner' => 'Owner',
        'admin' => 'Manager',
        'operator' => 'Operator',
        'content' => 'Content maker',
        'accountant' => 'Accountant',
        'stock' => 'Stock keeper',
        _ => r,
      };

  /// What each role starts with (same as the server).
  static List<String> defaults(String r) => switch (r) {
        'admin' => [for (final p in Perm.all) if (p != Perm.delete) p],
        'content' => const [Perm.publish],
        'operator' => const [Perm.reply, Perm.orders],
        'accountant' => const [Perm.allChats, Perm.orders, Perm.receipts, Perm.reports, Perm.customerPhone],
        'stock' => const [Perm.stock],
        _ => const [],
      };
}

class TeamMember {
  TeamMember({
    required this.id,
    required this.name,
    this.phone,
    required this.role,
    required this.perms,
    this.maxDevices = 1,
    this.status = 'active',
    this.devices = 0,
    this.lastSeen,
    this.leaveReq = false,
    this.phones = const [],
  });

  /// The phones they're signed in on: (name, last seen). Only the owner gets these.
  final List<(String, DateTime?)> phones;

  /// Asked to leave the team (the owner decides).
  final bool leaveReq;
  final String id;
  final String name;
  final String? phone;
  final String role;
  final List<String> perms;
  final int maxDevices;
  final String status;
  final int devices;
  final DateTime? lastSeen;

  bool get invited => status == 'invited';

  factory TeamMember.fromJson(Map<String, dynamic> j) => TeamMember(
        id: '${j['id']}',
        name: '${j['name'] ?? ''}',
        phone: j['phone'] as String?,
        role: '${j['role'] ?? 'operator'}',
        perms: ((j['perms'] as List?) ?? const []).map((e) => '$e').toList(),
        maxDevices: (j['maxDevices'] as num?)?.toInt() ?? 1,
        status: '${j['status'] ?? 'active'}',
        devices: (j['devices'] as num?)?.toInt() ?? 0,
        lastSeen: DateTime.tryParse('${j['lastSeen'] ?? ''}')?.toLocal(),
        leaveReq: j['leaveReq'] == true,
        phones: [
          for (final p in (j['phones'] as List? ?? const []))
            if (p is Map) ('${p['name'] ?? p['model'] ?? ''}', DateTime.tryParse('${p['lastSeen'] ?? ''}')?.toLocal()),
        ],
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        'role': role,
        'perms': perms,
        'maxDevices': maxDevices,
        'status': status,
        'devices': devices,
        'lastSeen': lastSeen?.toIso8601String(),
        'leaveReq': leaveReq,
      };
}

/// The shop's team as this device sees it.
class Team {
  Team({required this.me, required this.role, required this.perms, required this.ownerId, required this.members, this.max = 5, this.leaveReq = false});

  /// This member asked the owner to let them go.
  final bool leaveReq;

  /// This person: 'o<id>' the owner, 'm<id>' a member.
  final String me;
  final String role;
  final List<String> perms;
  final String ownerId;
  final List<TeamMember> members;
  final int max;

  bool get isOwner => role == 'owner';
  bool get isMember => !isOwner;
  bool get hasPeople => members.isNotEmpty;

  bool can(String p) => isOwner || (role == 'admin' && p != Perm.delete) || perms.contains(p);

  List<TeamMember> get active => members.where((m) => !m.invited).toList();

  /// A name for an id ('o…' is the owner).
  String nameOf(String? id, bool fa) {
    if (id == null) return '';
    if (id == me) return fa ? 'خودت' : 'You';
    if (id == 'site') return fa ? 'سایت فروشگاه' : 'The shop’s site';
    if (id == ownerId) return fa ? 'صاحب فروشگاه' : 'The owner';
    return members.where((m) => m.id == id).map((m) => m.name).firstOrNull ?? (fa ? 'عضو قبلی' : 'Former member');
  }

  factory Team.fromJson(Map<String, dynamic> j) => Team(
        me: '${j['me']}',
        role: '${j['role'] ?? 'owner'}',
        perms: ((j['perms'] as List?) ?? const []).map((e) => '$e').toList(),
        ownerId: '${(j['owner'] as Map?)?['id'] ?? ''}',
        members: [for (final m in (j['members'] as List? ?? const [])) if (m is Map) TeamMember.fromJson(Map<String, dynamic>.from(m))],
        max: (j['max'] as num?)?.toInt() ?? 5,
        leaveReq: j['leaveReq'] == true,
      );

  Map<String, dynamic> toJson() => {
        'leaveReq': leaveReq,
        'me': me,
        'role': role,
        'perms': perms,
        'owner': {'id': ownerId},
        'members': members.map((m) => m.toJson()).toList(),
        'max': max,
      };
}

class TeamInvite {
  TeamInvite(this.id, this.role, this.name, this.shop);
  final String id;
  final String role;
  final String name;
  final String shop;

  factory TeamInvite.fromJson(Map<String, dynamic> j) => TeamInvite('${j['id']}', '${j['role']}', '${j['name'] ?? ''}', '${j['shop'] ?? ''}');
}

/// The server's /team routes.
class TeamApi {
  static Team? _team(Map<String, dynamic> j) => j['team'] is Map ? Team.fromJson(Map<String, dynamic>.from(j['team'] as Map)) : null;

  static Future<Team> load() async => Team.fromJson(await Server.call('GET', '/team'));

  static Future<Team?> invite({required String phone, required String name, required String role, List<String>? perms, int maxDevices = 1}) async =>
      _team(await Server.call('POST', '/team/invite', body: {'phone': phone, 'name': name, 'role': role, if (perms != null) 'perms': perms, 'maxDevices': maxDevices}));

  static Future<Team?> update(String id, {String? name, String? role, List<String>? perms, int? maxDevices}) async => _team(await Server.call('POST', '/team/update',
      body: {'id': id, if (name != null) 'name': name, if (role != null) 'role': role, if (perms != null) 'perms': perms, if (maxDevices != null) 'maxDevices': maxDevices}));

  static Future<Team?> revoke(String id) async => _team(await Server.call('POST', '/team/revoke', body: {'id': id}));

  static Future<Team?> accept(String id) async => _team(await Server.call('POST', '/team/accept', body: {'id': id}));

  static Future<void> decline(String id) => Server.call('POST', '/team/decline', body: {'id': id});

  /// The shop's team log (owner only): who looked at or took out customers' details, access changes.
  static Future<List<Map<String, dynamic>>> audit() async {
    final j = await Server.call('GET', '/team/audit');
    return [for (final x in (j['list'] as List? ?? const [])) if (x is Map) Map<String, dynamic>.from(x)];
  }

  /// 26-12: photos and voices of the team that wait for the owner's yes (the owner's list), or
  /// what the owner said about this member's own ones.
  static Future<List<Map<String, dynamic>>> holds() async {
    final j = await Server.call('GET', '/team/holds');
    return [for (final x in (j['list'] as List? ?? const [])) if (x is Map) Map<String, dynamic>.from(x)];
  }

  static Future<void> decideHold(String id, bool ok) => Server.call('POST', '/team/hold/decide', body: {'id': id, 'ok': ok ? 1 : 0});

  /// Asks the owner to let this member go (or takes the request back).
  static Future<void> requestLeave({bool cancel = false}) => Server.call('POST', '/team/leave-request', body: {if (cancel) 'cancel': 1});
}

/// A note inside a chat that only the team sees (synced, sealed like everything else).
class TeamNote {
  TeamNote({required this.id, required this.conv, required this.text, required this.by, required this.at});
  final String id;
  final String conv;
  final String text;
  final String by;
  final DateTime at;

  Map<String, dynamic> toJson() => {'id': id, 'c': conv, 't': text, 'b': by, 'a': at.millisecondsSinceEpoch};

  factory TeamNote.fromJson(Map<String, dynamic> j) => TeamNote(
        id: '${j['id']}',
        conv: '${j['c']}',
        text: '${j['t'] ?? ''}',
        by: '${j['b'] ?? ''}',
        at: DateTime.fromMillisecondsSinceEpoch((j['a'] as num?)?.toInt() ?? 0),
      );
}

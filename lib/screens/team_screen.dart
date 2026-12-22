
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../digits.dart';
import '../app_state.dart';
import '../handoff.dart';
import 'handoff_screen.dart';
import '../data.dart';
import '../server.dart';
import '../settings_kit.dart';
import '../team.dart';
import '../theme.dart';
import '../widgets.dart';

/// Settings → Team: the owner invites people and sets what each may do; a member
/// sees their role and can ask the owner to let them go.
class TeamScreen extends StatefulWidget {
  const TeamScreen({super.key});

  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  bool _loading = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final store = AppScope.read(context);
    try {
      final t = await TeamApi.load();
      store.setTeam(t.isOwner && !t.hasPeople ? null : t);
      _err = null;
    } on ApiError catch (e) {
      _err = e.message;
    } catch (_) {
      _err = context.tr('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _invite() async {
    final t = await Navigator.of(context).push<Team?>(CupertinoPageRoute(builder: (_) => const _InvitePage()));
    if (t != null && mounted) context.store.setTeam(t);
  }

  /// A member can't leave on their own: the request goes to the shop's owner.
  Future<void> _requestLeave(bool cancel) async {
    final store = context.store;
    final ok = cancel
        ? true
        : await showCupertinoDialog<bool>(
            context: context,
            builder: (ctx) => CupertinoAlertDialog(
              title: AutoText(context.tr('درخواست خروج بدی؟', 'Ask to leave?')),
              content: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: AutoText(context.tr('صاحب فروشگاه باخبر می‌شه و اگه موافقت کنه، دسترسی‌ات رو برمی‌داره. تا اون موقع عضو تیم می‌مونی.',
                    'The shop’s owner is told, and removes your access if they agree. You stay on the team until then.')),
              ),
              actions: [
                CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
                CupertinoDialogAction(child: AutoText(context.tr('بفرست', 'Send')), onPressed: () => Navigator.of(ctx).pop(true)),
              ],
            ),
          );
    if (ok != true || !mounted) return;
    try {
      await TeamApi.requestLeave(cancel: cancel);
      await store.syncWithServer();
      if (mounted) toast(context, cancel ? context.tr('درخواست پس گرفته شد', 'Request taken back') : context.tr('درخواست برای صاحب فروشگاه رفت', 'Sent to the shop’s owner'));
    } catch (_) {
      if (mounted) toast(context, context.tr('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final t = store.team;
    if (store.account == null) {
      return SettingsPage(title: context.tr('تیم فروش', 'Sales team'), children: [
        SGroup(footer: context.tr('برای ساختن تیم اول وارد حسابت شو.', 'Sign in first to build a team.'), children: const []),
      ]);
    }
    final owner = t == null || t.isOwner;
    return SettingsPage(title: context.tr('تیم فروش', 'Sales team'), children: [
      if (_loading && t == null) const Padding(padding: EdgeInsets.all(30), child: CupertinoActivityIndicator()),
      if (_err != null) SGroup(footer: _err, children: const []),
      if (owner) ...[
        SGroup(
          header: t == null ? null : context.tr('${num2(t.members.length + 1, true)} از ${num2(t.max + 1, true)} نفر', '${t.members.length + 1} of ${t.max + 1} people'),
          footer: context.tr('هر نفر با شماره و گوشی خودش وارد می‌شه و رمز تلگرام و اینستاگرام دست خودت می‌مونه.', 'Everyone signs in with their own number on their own phone; your Telegram and Instagram passwords stay with you.'),
          children: [
            _personTile(context,
                name: context.tr('خودت', 'You'),
                role: fa ? TeamRole.fa('owner') : TeamRole.en('owner'),
                sub: context.tr('همه‌ی دسترسی‌ها · ${faDigits(store.account!.phone)}', 'Everything · ${store.account!.phone}')),
            for (final m in t?.members ?? const <TeamMember>[])
              _personTile(
                context,
                name: m.name,
                role: fa ? TeamRole.fa(m.role) : TeamRole.en(m.role),
                sub: m.leaveReq
                    ? context.tr('درخواست خروج داده · بزن و «قطع دسترسی» رو بزن تا بره', 'Asked to leave · open and remove them to let them go')
                    : m.invited
                    ? context.tr('دعوت‌شده · هنوز وارد نشده', 'Invited · not signed in yet')
                    : m.lastSeen == null
                        ? ''
                        : DateTime.now().difference(m.lastSeen!).inMinutes < 2
                            ? context.tr('آنلاین', 'Online')
                            : context.tr('آخرین فعالیت ${agoText(m.lastSeen!, true)}', 'Active ${agoText(m.lastSeen!, false)}'),
                amber: m.invited || m.leaveReq,
                onTap: () async {
                  final nt = await Navigator.of(context).push<Team?>(CupertinoPageRoute(builder: (_) => _MemberPage(member: m)));
                  if (nt != null && context.mounted) context.store.setTeam(nt.hasPeople ? nt : null);
                },
              ),
          ],
        ),
        if (t == null || t.members.length < t.max)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: PrimaryButton(label: context.tr('دعوت با شماره', 'Invite by number'), icon: Icons.person_add_alt_1_rounded, onTap: _invite),
          ),
        SGroup(
          header: context.tr('تلگرام روی گوشی اعضا', 'Telegram on members’ phones'),
          footer: context.tr(
              'لازم نیست کد یا رمز تلگرامت رو به کسی بدی: روی گوشی عضو «اتصال تلگرام ← ورود با QR» رو بزنه و تو با تلگرام گوشی خودت (تنظیمات ← دستگاه‌ها ← اتصال دستگاه) QR رو اسکن کن. هر وقت خواستی از همون‌جا قطعش کن.',
              'Never give anyone your Telegram code or password: on the member’s phone tap «Connect Telegram → Sign in with QR», then scan it with Telegram on your phone (Settings → Devices → Link Desktop Device). You can end it there any time.'),
          children: const [],
        ),
        if (t != null && t.hasPeople)
          SGroup(children: [
            STile(
              icon: Icons.support_agent_rounded,
              color: const Color(0xFF7D5CFF),
              title: context.tr('سپردن چت به اپراتور', 'Handing chats to people'),
              value: Handoff.waitLabel(store.settings.handoffWait, fa),
              onTap: () => pushPage(context, const HandoffPage()),
            ),
            STile(
              icon: Icons.history_rounded,
              color: const Color(0xFF8E8E93),
              title: context.tr('سوابق تیم', 'Team log'),
              onTap: () => pushPage(context, const _AuditPage()),
            ),
          ]),
        if (t != null && t.hasPeople) _TeamReport(team: t),
      ] else ...[
        SGroup(
          header: context.tr('تو عضو تیم این فروشگاهی', 'You’re on this shop’s team'),
          children: [
            STile(icon: Icons.badge_rounded, color: const Color(0xFF5E5CE6), title: context.tr('نقش تو', 'Your role'), value: fa ? TeamRole.fa(t.role) : TeamRole.en(t.role)),
            for (final p in Perm.all)
              STile(
                icon: t.can(p) ? Icons.check_circle_rounded : Icons.block_rounded,
                color: t.can(p) ? const Color(0xFF30C15A) : const Color(0xFF8E8E93),
                title: fa ? Perm.fa(p) : Perm.en(p),
              ),
          ],
        ),
        SGroup(children: [
          t.leaveReq
              ? STile(icon: Icons.undo_rounded, color: const Color(0xFF8E8E93), title: context.tr('پس گرفتن درخواست خروج', 'Take back the leave request'), onTap: () => _requestLeave(true))
              : STile(icon: Icons.logout_rounded, color: const Color(0xFF8E8E93), title: context.tr('درخواست خروج از تیم', 'Ask to leave the team'), onTap: () => _requestLeave(false)),
        ]),
      ],
    ]);
  }

  Widget _personTile(BuildContext context, {required String name, required String role, String sub = '', bool amber = false, VoidCallback? onTap}) => Tap(
        scale: 0.99,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(children: [
            CircleAvatar(
              radius: 19,
              backgroundColor: C.accentSoft,
              child: AutoText(name.isEmpty ? '?' : name.characters.first, style: TextStyle(color: C.accent, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
                if (sub.isNotEmpty) AutoText(sub, style: TextStyle(fontSize: 13, color: amber ? C.amberText : C.sub)),
              ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: squircle(color: C.field, radius: 9),
              child: AutoText(role, style: TextStyle(fontSize: 12, color: C.ink)),
            ),
            if (onTap != null) ...[const SizedBox(width: 4), Icon(Icons.chevron_right_rounded, color: C.sub3)],
          ]),
        ),
      );
}

/// This month, by person: orders made and their total, and chats in hand.
class _TeamReport extends StatelessWidget {
  const _TeamReport({required this.team});
  final Team team;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    if (!store.can(Perm.reports)) return const SizedBox.shrink();
    final fa = store.isFa;
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, 1);
    final people = [team.ownerId, for (final m in team.active) m.id];
    final rows = <Widget>[];
    for (final id in people) {
      final mine = store.orders.where((o) => o.by == id && o.createdAt.isAfter(from) && o.status != OrderStatus.canceled).toList();
      final sum = mine.fold<int>(0, (a, o) => a + o.total);
      final open = store.conversations.where((c) => c.assignee == id && c.status == ConvStatus.waiting).length;
      rows.add(STile(
        icon: Icons.person_rounded,
        color: C.accent,
        title: team.nameOf(id, fa),
        subtitle: context.tr('${num2(mine.length, true)} سفارش · ${num2(open, true)} چت منتظر جواب', '${mine.length} orders · $open chats waiting'),
        value: fa ? '${faDigitsData(groupDigits(sum))} ت' : groupDigits(sum),
      ));
    }
    return SGroup(
      header: context.tr('عملکرد این ماه', 'This month'),
      footer: context.tr('سفارش‌هایی که هر نفر ثبت کرده (لغوشده‌ها حساب نمی‌شن) و چت‌هایی که الان دستشه.', 'Orders each person made (canceled ones excluded) and the chats they hold now.'),
      children: rows,
    );
  }
}

String groupDigits(int n) {
  final s = '$n';
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

class _InvitePage extends StatefulWidget {
  const _InvitePage();

  @override
  State<_InvitePage> createState() => _InvitePageState();
}

class _InvitePageState extends State<_InvitePage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  String _role = 'operator';
  int _devices = 1;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final t = await TeamApi.invite(phone: _phone.text.trim(), name: _name.text.trim(), role: _role, maxDevices: _devices);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      await showCupertinoDialog<void>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: AutoText(context.tr('دعوت ثبت شد', 'Invitation saved')),
          content: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: AutoText(context.tr('به ${_name.text.trim()} بگو اینزو رو نصب کنه و با همین شماره وارد بشه؛ دعوتت همون‌جا براش میاد.',
                'Tell ${_name.text.trim()} to install Inzo and sign in with this number; your invitation will be waiting.')),
          ),
          actions: [CupertinoDialogAction(isDefaultAction: true, child: AutoText(context.tr('باشه', 'OK')), onPressed: () => Navigator.of(ctx).pop())],
        ),
      );
      if (mounted) Navigator.of(context).pop(t);
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, context.tr('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final ready = _name.text.trim().isNotEmpty && _phone.text.replaceAll(RegExp(r'\D'), '').length >= 10;
    return SettingsPage(title: context.tr('دعوت به تیم', 'Invite to the team'), children: [
      SGroup(children: [
        _field(_name, context.tr('اسم (مثلاً سارا)', 'Name (e.g. Sara)')),
        _field(_phone, context.tr('شماره‌ی موبایل', 'Mobile number'), phone: true),
      ]),
      SGroup(
        header: context.tr('نقش', 'Role'),
        footer: fa ? 'دسترسی‌ها رو بعد از دعوت هم می‌شه یکی‌یکی عوض کرد.' : 'Permissions can be changed one by one after inviting.',
        children: [
          for (final r in TeamRole.roles)
            STile(
              icon: Icons.badge_rounded,
              color: const Color(0xFF5E5CE6),
              title: fa ? TeamRole.fa(r) : TeamRole.en(r),
              subtitle: TeamRole.defaults(r).map((p) => fa ? Perm.fa(p) : Perm.en(p)).join(fa ? '، ' : ', '),
              onTap: () => setState(() => _role = r),
              trailing: _role == r ? Icon(Icons.check_rounded, color: C.accent) : const SizedBox(width: 24),
            ),
        ],
      ),
      SGroup(
        header: context.tr('تعداد دستگاه این نفر', 'Devices for this person'),
        children: [
          for (final n in [1, 2, 3])
            STile(
              icon: Icons.devices_rounded,
              color: const Color(0xFFFF9500),
              title: context.tr('${num2(n, true)} دستگاه', '$n device${n > 1 ? 's' : ''}'),
              onTap: () => setState(() => _devices = n),
              trailing: _devices == n ? Icon(Icons.check_rounded, color: C.accent) : const SizedBox(width: 24),
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: _busy ? const CupertinoActivityIndicator() : Opacity(opacity: ready ? 1 : 0.5, child: PrimaryButton(label: context.tr('دعوت', 'Invite'), onTap: ready ? _send : () {})),
      ),
    ]);
  }

  Widget _field(TextEditingController c, String hint, {bool phone = false}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: TextField(
          controller: c,
          keyboardType: phone ? TextInputType.phone : TextInputType.name,
          inputFormatters: phone ? const [LatinDigits()] : null,
          textDirection: phone ? TextDirection.ltr : null,
          onChanged: (_) => setState(() {}),
          style: TextStyle(fontSize: 16, color: C.ink),
          decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hint, hintStyle: TextStyle(color: C.sub)),
        ),
      );
}

class _MemberPage extends StatefulWidget {
  const _MemberPage({required this.member});
  final TeamMember member;

  @override
  State<_MemberPage> createState() => _MemberPageState();
}

class _MemberPageState extends State<_MemberPage> {
  late String _role = widget.member.role;
  late Set<String> _perms = {...widget.member.perms};
  late int _devices = widget.member.maxDevices;
  Team? _saved;
  bool _busy = false;

  Future<void> _save({String? role, Set<String>? perms, int? devices}) async {
    final before = (_role, {..._perms}, _devices);
    setState(() {
      if (role != null) {
        _role = role;
        _perms = {...TeamRole.defaults(role)};
      }
      if (perms != null) _perms = perms;
      if (devices != null) _devices = devices;
    });
    try {
      _saved = await TeamApi.update(widget.member.id, role: role, perms: role != null ? null : _perms.toList(), maxDevices: devices);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _role = before.$1;
        _perms = before.$2;
        _devices = before.$3;
      });
      toast(context, e is ApiError ? e.message : context.tr('وصل نشد', 'Couldn’t connect'));
    }
  }

  Future<void> _revoke() async {
    final m = widget.member;
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(context.tr('دسترسی ${m.name} قطع بشه؟', 'Remove ${m.name}?')),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: AutoText(context.tr('از همین لحظه به اطلاعات فروشگاه دسترسی نداره و دفعه‌ی بعد که برنامه‌اش وصل بشه، اطلاعات فروشگاه از گوشی‌اش برداشته می‌شه.',
              'From now on they can’t reach the shop, and the next time their app connects the shop’s data is taken off their phone.')),
        ),
        actions: [
          CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
          CupertinoDialogAction(isDestructiveAction: true, child: AutoText(context.tr('قطع دسترسی', 'Remove')), onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final t = await TeamApi.revoke(m.id);
      if (mounted) Navigator.of(context).pop(t);
    } catch (e) {
      if (mounted) toast(context, e is ApiError ? e.message : context.tr('وصل نشد', 'Couldn’t connect'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final m = widget.member;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_saved);
      },
      child: SettingsPage(title: m.name, children: [
        SGroup(children: [
          if (m.phone != null) STile(icon: Icons.phone_rounded, color: const Color(0xFF30C15A), title: m.phone!),
          STile(
            icon: Icons.devices_rounded,
            color: const Color(0xFFFF9500),
            title: context.tr('دستگاه‌ها', 'Devices'),
            value: m.invited ? context.tr('هنوز وارد نشده', 'Not signed in yet') : context.tr('${num2(m.devices, true)} از ${num2(_devices, true)}', '${m.devices} of $_devices'),
          ),
        ]),
        SGroup(header: context.tr('نقش', 'Role'), children: [
          for (final r in TeamRole.roles)
            STile(
              icon: Icons.badge_rounded,
              color: const Color(0xFF5E5CE6),
              title: fa ? TeamRole.fa(r) : TeamRole.en(r),
              onTap: () => _save(role: r),
              trailing: _role == r ? Icon(Icons.check_rounded, color: C.accent) : const SizedBox(width: 24),
            ),
        ]),
        SGroup(
          header: context.tr('دسترسی ${m.name}', '${m.name} can'),
          footer: _role == 'admin' ? context.tr('مدیر همه‌ی دسترسی‌ها رو داره.', 'A manager can do everything.') : null,
          children: [
            for (final p in Perm.all)
              SSwitch(
                icon: Icons.key_rounded,
                color: const Color(0xFF8E8E93),
                title: fa ? Perm.fa(p) : Perm.en(p),
                value: _role == 'admin' || _perms.contains(p),
                onChanged: (v) {
                  if (_role == 'admin') return;
                  final next = {..._perms};
                  v ? next.add(p) : next.remove(p);
                  _save(perms: next);
                },
              ),
          ],
        ),
        SGroup(header: context.tr('تعداد دستگاه', 'Devices'), children: [
          for (final n in [1, 2, 3])
            STile(
              icon: Icons.devices_rounded,
              color: const Color(0xFFFF9500),
              title: context.tr('${num2(n, true)} دستگاه', '$n device${n > 1 ? 's' : ''}'),
              onTap: () => _save(devices: n),
              trailing: _devices == n ? Icon(Icons.check_rounded, color: C.accent) : const SizedBox(width: 24),
            ),
        ]),
        SGroup(children: [
          _busy
              ? const Padding(padding: EdgeInsets.all(14), child: CupertinoActivityIndicator())
              : STile(icon: Icons.person_remove_rounded, color: const Color(0xFFFF3B30), title: context.tr('قطع دسترسی ${m.name}', 'Remove ${m.name}'), destructive: true, onTap: _revoke),
        ]),
      ]),
    );
  }
}

/// What the team did with customers' details and access (6 months; never message text).
class _AuditPage extends StatefulWidget {
  const _AuditPage();

  @override
  State<_AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends State<_AuditPage> {
  List<Map<String, dynamic>>? _list;
  String? _err;

  @override
  void initState() {
    super.initState();
    TeamApi.audit().then((l) {
      if (mounted) setState(() => _list = l);
    }, onError: (_) {
      if (mounted) setState(() => _err = context.tr('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
    });
  }

  static String _what(String a, String detail, bool fa) => switch (a) {
        'phone' => fa ? 'شماره و آدرس «$detail» رو دید' : 'Saw $detail’s phone and address',
        'export' => fa ? 'خروجی گرفت: $detail' : 'Exported: $detail',
        'invited' => fa ? 'دعوت شد' : 'Was invited',
        'joined' => fa ? 'به تیم پیوست' : 'Joined the team',
        'access' => fa ? 'دسترسی‌اش عوض شد' : 'Access changed',
        'revoked' => fa ? 'دسترسی‌اش قطع شد' : 'Was removed',
        'leave_req' => fa ? 'درخواست خروج داد' : 'Asked to leave',
        'leave_cancel' => fa ? 'درخواست خروج رو پس گرفت' : 'Took back the leave request',
        _ => detail.isEmpty ? a : '$a · $detail',
      };

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final l = _list;
    return SettingsPage(title: context.tr('سوابق تیم', 'Team log'), children: [
      if (_err != null) SGroup(footer: _err, children: const []),
      if (l == null && _err == null) const Padding(padding: EdgeInsets.all(30), child: CupertinoActivityIndicator()),
      if (l != null)
        SGroup(
          footer: context.tr('دیدن و خروجی گرفتن از اطلاعات مشتری و تغییر دسترسی‌ها، ۶ ماه نگه داشته می‌شه. متن پیام‌ها اینجا نمیاد.',
              'Viewing or exporting customer details and access changes are kept 6 months. Message text never appears here.'),
          children: [
            if (l.isEmpty) STile(icon: Icons.check_circle_outline_rounded, color: const Color(0xFF8E8E93), title: context.tr('هنوز چیزی ثبت نشده', 'Nothing yet')),
            for (final x in l)
              STile(
                icon: Icons.person_rounded,
                color: const Color(0xFF5E5CE6),
                title: '${x['who']} · ${_what('${x['action']}', '${x['detail'] ?? ''}', fa)}',
                subtitle: () {
                  final t = DateTime.tryParse('${x['at']}')?.toLocal();
                  return t == null ? null : (fa ? '${agoText(t, true)}' : '${agoText(t, false)}');
                }(),
              ),
          ],
        ),
    ]);
  }
}

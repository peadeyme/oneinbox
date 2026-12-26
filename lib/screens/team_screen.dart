import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../digits.dart';
import '../app_state.dart';
import '../channels/telegram.dart';
import '../handoff.dart';
import 'handoff_screen.dart';
import 'member_key.dart';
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
      if (mounted) _err = context.tr('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again');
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
        if (t != null && t.hasPeople) const _HoldsTile(),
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
                keyOf: m,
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
        SGroup(
          header: context.tr('قبل از سپردن فروشگاه به کسی', 'Before you hand the shop to someone'),
          children: [
            for (final (icon, title, sub) in [
              (Icons.password_rounded, context.tr('رمز اینستاگرام رو به هیچ‌کس نده', 'Never give anyone the Instagram password'),
                  context.tr('عضو تیم فقط از داخل اینزو جواب می‌ده؛ اگه قبلاً به کسی دادی، همین الان عوضش کن.', 'Members answer only inside Inzo. If someone already has it, change it now.')),
              (Icons.verified_user_rounded, context.tr('ورود دومرحله‌ای رو روشن کن', 'Turn on two-step sign-in'), context.tr('هم اینستاگرام، هم تلگرام (تنظیمات › حریم خصوصی).', 'On both Instagram and Telegram.')),
              (Icons.devices_other_rounded, context.tr('دستگاه‌های ناشناس رو خارج کن', 'Sign out devices you don’t know'),
                  context.tr('تلگرام › دستگاه‌ها و اینستاگرام › فعالیت ورود.', 'Telegram › Devices, and Instagram › Login activity.')),
            ])
              STile(icon: icon, color: const Color(0xFF30C15A), title: title, subtitle: sub),
          ],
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
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(child: MemberKey(perms: {for (final p in Perm.all) if (t.can(p)) p}, width: 210, height: 50)),
            ),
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

  Widget _personTile(BuildContext context, {required String name, required String role, String sub = '', bool amber = false, VoidCallback? onTap, TeamMember? keyOf}) => Tap(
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
                // T10: their key, a tooth for each permission; a tap says which
                if (keyOf != null)
                  Tap(
                    onTap: () => showMemberKey(context, name, role, MemberKey.of(keyOf)),
                    child: Padding(padding: const EdgeInsets.only(top: 7, bottom: 3, right: 20), child: MemberKey(perms: MemberKey.of(keyOf))),
                  ),
              ]),
            ),
            const SizedBox(width: 8),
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
      // the shop's Telegram on their phone: ended from here, whether their Inzo ever opens again or not
      final tg = await TelegramService.I.memberSessions(m.id);
      final why = tg == null || tg.isEmpty ? null : await TelegramService.I.endSessions(tg);
      if (!mounted) return;
      if (tg == null || why != null) {
        await showCupertinoDialog<void>(
          context: context,
          builder: (ctx) => CupertinoAlertDialog(
            title: AutoText(context.tr('یه کار مونده', 'One thing left')),
            content: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: AutoText(context.tr('دسترسی ${m.name} به اینزو قطع شد. تلگرام فروشگاه رو هم خودت از گوشی‌اش خارج کن: تلگرام › تنظیمات › دستگاه‌ها › دستگاهی که اسم ${m.name} یا «Inzo» داره › پایان نشست.',
                  '${m.name} is off Inzo. Also sign the shop’s Telegram out of their phone yourself: Telegram › Settings › Devices › the one with ${m.name}’s name or “Inzo” › Terminate.')),
            ),
            actions: [CupertinoDialogAction(isDefaultAction: true, child: AutoText(context.tr('باشه', 'OK')), onPressed: () => Navigator.of(ctx).pop())],
          ),
        );
      }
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
          for (final (name, at) in m.phones)
            STile(icon: Icons.smartphone_rounded, color: const Color(0xFF8E8E93), title: name, value: at == null ? null : agoText(at, fa)),
        ]),
        Padding(padding: const EdgeInsets.only(top: 4, bottom: 16), child: Center(child: MemberKey(perms: MemberKey.withRole(_role, _perms), width: 230, height: 54))),
        if (!m.invited) _TelegramOnPhone(member: m),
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
          footer: _role == 'admin'
              ? context.tr('مدیر همه‌ی دسترسی‌ها رو داره، جز پاک کردن که خودت روشنش می‌کنی. شماره کارت، وصل کردن برنامه‌ها و تیم همیشه فقط دست توئه.', 'A manager can do everything except delete, which you turn on here. The card number, connecting apps and the team always stay with you.')
              : context.tr('شماره کارت، وصل کردن برنامه‌ها و تیم همیشه فقط دست خودته.', 'The card number, connecting apps and the team always stay with you.'),
          children: [
            for (final p in Perm.all)
              SSwitch(
                icon: p == Perm.delete ? Icons.delete_outline_rounded : Icons.key_rounded,
                color: p == Perm.delete ? const Color(0xFFFF3B30) : const Color(0xFF8E8E93),
                title: fa ? Perm.fa(p) : Perm.en(p),
                value: (_role == 'admin' && p != Perm.delete) || _perms.contains(p),
                onChanged: (v) {
                  if (_role == 'admin' && p != Perm.delete) return;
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

/// The shop's Telegram on this member's phone: connected or not, last used, and «sign it out».
class _TelegramOnPhone extends StatefulWidget {
  const _TelegramOnPhone({required this.member});
  final TeamMember member;

  @override
  State<_TelegramOnPhone> createState() => _TelegramOnPhoneState();
}

class _TelegramOnPhoneState extends State<_TelegramOnPhone> {
  List<Map<String, dynamic>>? _list;
  bool _loaded = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await TelegramService.I.memberSessions(widget.member.id);
    if (mounted) {
      setState(() {
        _list = l;
        _loaded = true;
      });
    }
  }

  Future<void> _end() async {
    if (_busy || _list == null) return;
    setState(() => _busy = true);
    final why = await TelegramService.I.endSessions(_list!);
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    toast(
        context,
        why == null
            ? context.tr('تلگرام فروشگاه از گوشی ${widget.member.name} خارج شد', 'The shop’s Telegram is signed out of ${widget.member.name}’s phone')
            : context.tr('تلگرام اجازه نداد (دستگاهی که تازه وارد شده تا ۲۴ ساعت نمی‌تونه بقیه رو خارج کنه)؛ از خود تلگرام › دستگاه‌ها انجامش بده', 'Telegram didn’t allow it (a new sign-in can’t end others for 24 hours); do it in Telegram › Devices'));
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final l = _list;
    if (!_loaded || l == null) return const SizedBox.shrink();
    int? at;
    for (final s in l) {
      final v = (s['last_active_date'] as num?)?.toInt();
      if (v != null && (at == null || v > at)) at = v;
    }
    return SGroup(
      header: context.tr('تلگرام فروشگاه روی گوشی ${widget.member.name}', 'The shop’s Telegram on ${widget.member.name}’s phone'),
      footer: l.isEmpty
          ? context.tr('وصل نیست (یا از نسخه‌ی قدیمی اینزو وصل شده؛ توی تلگرام › دستگاه‌ها ببین).', 'Not connected (or connected with an older Inzo — see Telegram › Devices).')
          : null,
      children: [
        if (l.isNotEmpty) ...[
          STile(
            icon: Icons.send_rounded,
            color: const Color(0xFF2AABEE),
            title: context.tr('وصله', 'Connected'),
            value: at == null ? null : agoText(DateTime.fromMillisecondsSinceEpoch(at * 1000), fa),
          ),
          _busy
              ? const Padding(padding: EdgeInsets.all(14), child: CupertinoActivityIndicator())
              : STile(icon: Icons.link_off_rounded, color: const Color(0xFFFF3B30), title: context.tr('قطع کن', 'Sign it out'), destructive: true, onTap: _end),
        ],
      ],
    );
  }
}

/// 26-12: photos and voices of the team that seem to carry a card number wait here for the owner.
class _HoldsTile extends StatefulWidget {
  const _HoldsTile();

  @override
  State<_HoldsTile> createState() => _HoldsTileState();
}

class _HoldsTileState extends State<_HoldsTile> {
  List<Map<String, dynamic>> _list = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await TeamApi.holds();
      if (mounted) setState(() => _list = l);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_list.isEmpty) return const SizedBox.shrink();
    return SGroup(children: [
      STile(
        icon: Icons.back_hand_rounded,
        color: C.amberBar,
        title: context.tr('منتظر تأیید تو', 'Waiting for your yes'),
        subtitle: context.tr('انگار شماره کارت توشونه', 'There seems to be a card number in them'),
        value: num2(_list.length, context.isFa),
        onTap: () async {
          await Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => HoldsPage(list: _list)));
          await _load();
        },
      ),
    ]);
  }
}

class HoldsPage extends StatefulWidget {
  const HoldsPage({super.key, required this.list});
  final List<Map<String, dynamic>> list;

  @override
  State<HoldsPage> createState() => _HoldsPageState();
}

class _HoldsPageState extends State<HoldsPage> {
  late final _list = [...widget.list];
  String? _busy;

  Future<void> _say(Map<String, dynamic> x, bool ok) async {
    if (_busy != null) return;
    setState(() => _busy = '${x['id']}');
    try {
      await TeamApi.decideHold('${x['id']}', ok);
      if (!mounted) return;
      setState(() => _list.remove(x));
      toast(context, ok ? context.tr('تأیید شد؛ از گوشی خودش فرستاده می‌شه', 'Approved — it goes from their phone') : context.tr('فرستاده نمی‌شه', 'It won’t be sent'));
    } catch (_) {
      if (mounted) toast(context, context.tr('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
    }
    if (mounted) setState(() => _busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    return SettingsPage(title: context.tr('منتظر تأیید تو', 'Waiting for your yes'), children: [
      if (_list.isEmpty) SGroup(children: [STile(icon: Icons.check_circle_outline_rounded, color: const Color(0xFF30C15A), title: context.tr('چیزی منتظرت نیست', 'Nothing is waiting'))]),
      for (final x in _list)
        SGroup(children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AutoText(
                context.tr('$fsi${x['who']}$pdi برای «$fsi${x['customer']}$pdi» ${switch ('${x['kind']}') { 'voice' => 'ویس', 'video' => 'ویدیو', 'file' => 'فایل', _ => 'عکس' }} فرستاده',
                    '${x['who']} sent a ${x['kind']} to “${x['customer']}”'),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink, height: 1.6),
              ),
              if (DateTime.tryParse('${x['at']}') case final at?) AutoText(agoText(at.toLocal(), fa), style: TextStyle(fontSize: 13, color: C.sub)),
              if ('${x['pic'] ?? ''}'.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 360), child: Image.memory(base64Decode('${x['pic']}'), fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                  ),
                ),
              if ('${x['seen'] ?? ''}'.trim().isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: squircle(color: C.field, radius: 12),
                  child: AutoText('${x['seen']}'.trim(), style: TextStyle(fontSize: 14, color: C.ink, height: 1.6)),
                ),
              const SizedBox(height: 12),
              _busy == '${x['id']}'
                  ? const SizedBox(height: 48, child: CupertinoActivityIndicator())
                  : Row(children: [
                      Expanded(child: PrimaryButton(label: context.tr('بفرست', 'Send it'), onTap: () => _say(x, true))),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Tap(
                          onTap: () => _say(x, false),
                          child: Container(height: 48, alignment: Alignment.center, decoration: squircle(color: C.field, radius: 14), child: AutoText(context.tr('نفرست', 'Don’t send'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.red))),
                        ),
                      ),
                    ]),
            ]),
          ),
        ]),
    ]);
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
        'msg_delete' => fa ? 'یه پیام رو پاک کرد' : 'Deleted a message',
        'chat_delete' => fa ? 'یه گفتگوی $detail رو پاک کرد' : 'Deleted a chat ($detail)',
        'order_delete' => fa ? 'سفارش ${faDigits(detail)} رو پاک کرد' : 'Deleted order $detail',
        'order_cancel' => fa ? 'سفارش ${faDigits(detail)} رو لغو کرد' : 'Canceled order $detail',
        'product_delete' => fa ? 'محصول «$detail» رو پاک کرد' : 'Deleted product “$detail”',
        'receipt' => fa ? 'پرداخت سفارش ${faDigits(detail)} رو تأیید کرد' : 'Confirmed payment of $detail',
        'foreign_card' => fa ? '⛔️ خواست شماره کارت غریبه بفرسته: ${faDigits(detail)}' : '⛔️ Tried to send a card that isn’t the shop’s: $detail',
        'media_hold' => fa ? '✋ منتظر تأییدت موند: $detail' : '✋ Waited for your yes: $detail',
        'media_ok' => fa ? 'اجازه داد بره: $detail' : 'Let it go: $detail',
        'media_no' => fa ? 'نذاشت بره: $detail' : 'Didn’t let it go: $detail',
        'media_unread' => fa ? '👀 فرستاد ولی اینزو نتونست بخونه: $detail' : '👀 Sent, but Inzo couldn’t read it: $detail',
        'card_change' => fa ? 'شماره‌ی فروشگاه رو عوض کرد: ${faDigits(detail)}' : 'Changed the shop’s number: $detail',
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
          footer: context.tr('دیدن و خروجی گرفتن از اطلاعات مشتری، پاک کردن‌ها، لغو سفارش، شماره کارت غریبه و تغییر دسترسی‌ها، ۶ ماه نگه داشته می‌شه. متن پیام‌ها اینجا نمیاد.',
              'Viewing or exporting customer details, deletions, canceled orders, foreign cards and access changes are kept 6 months. Message text never appears here.'),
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

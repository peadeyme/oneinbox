import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../data.dart';
import '../server.dart';
import '../sync/sync_engine.dart';
import '../team.dart';
import '../theme.dart';
import '../widgets.dart';

const kNoteBg = Color(0xFF3A2C12);
const kNoteInk = Color(0xFFF7D9A6);
const kNoteAccent = Color(0xFFF2B65A);

/// A note inside a chat that only the team sees.
class TeamNoteBubble extends StatelessWidget {
  const TeamNoteBubble({super.key, required this.note});
  final TeamNote note;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final who = store.team?.nameOf(note.by, fa) ?? '';
    final mine = note.by == store.myId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: GestureDetector(
        onLongPress: !mine && !(store.team?.isOwner ?? true)
            ? null
            : () async {
                final ok = await showCupertinoDialog<bool>(
                  context: context,
                  builder: (ctx) => CupertinoAlertDialog(
                    title: AutoText(context.tr('یادداشت پاک بشه؟', 'Delete the note?')),
                    actions: [
                      CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
                      CupertinoDialogAction(isDestructiveAction: true, child: AutoText(context.tr('پاک کن', 'Delete')), onPressed: () => Navigator.of(ctx).pop(true)),
                    ],
                  ),
                );
                if (ok == true) store.deleteTeamNote(note);
              },
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
          decoration: squircle(color: kNoteBg, radius: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.lock_rounded, size: 13, color: kNoteAccent),
              const SizedBox(width: 5),
              Expanded(
                child: AutoText(context.tr('یادداشت تیم · $who', 'Team note · $who'),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kNoteAccent)),
              ),
              AutoText(hm(note.at, fa), style: const TextStyle(fontSize: 11, color: kNoteAccent)),
            ]),
            const SizedBox(height: 3),
            AutoText(note.text, style: const TextStyle(fontSize: 14, color: kNoteInk, height: 1.5)),
          ]),
        ),
      ),
    );
  }
}

String hm(DateTime t, bool fa) {
  final s = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  return fa ? faDigitsData(s) : s;
}

/// Under the chat header: who's handling this chat, take it, hand it over.
class AssignBar extends StatelessWidget {
  const AssignBar({super.key, required this.conv});
  final Conversation conv;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final t = store.team;
    if (t == null || !store.hasTeam) return const SizedBox.shrink();
    // friends' chats and groups aren't customers: nobody needs to take them
    if (conv.personal || !conv.isPrivate || conv.kind == 'saved' || store.settings.personal) return const SizedBox.shrink();
    final who = conv.assignee;
    final mine = who == store.myId;
    final manage = t.isOwner || t.role == 'admin';
    // D1 (20-12): one bar only — when the smart seller's bar shows and the chat is yours, that
    // bar says who answers (and carries «انتقال»), so this one stays out
    if (mine && SellerBar.applies(store, conv)) return const SizedBox.shrink();
    final text = who == null
        ? context.tr('منتظر اپراتور', 'Waiting for someone')
        : mine
            ? context.tr('این چت دست خودته', 'You’re handling this chat')
            : context.tr('این چت دست ${t.nameOf(who, true)} هست', 'With ${t.nameOf(who, false)}');
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 6, 10, 0),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: squircle(color: C.card, radius: 14),
      child: Row(children: [
        Icon(who == null ? Icons.hourglass_top_rounded : Icons.person_rounded, size: 17, color: who == null ? C.amberText : C.accent),
        const SizedBox(width: 8),
        Expanded(child: AutoText(text, style: TextStyle(fontSize: 13.5, color: C.ink, fontWeight: FontWeight.w600))),
        if (who == null || (!mine && manage))
          _chip(context, context.tr('برش دار', 'Take it'), () {
            HapticFeedback.selectionClick();
            store.assign(conv, store.myId);
          }),
        if (manage || mine) _chip(context, context.tr('انتقال', 'Hand over'), () => pickAssignee(context, conv)),
      ]),
    );
  }

  Widget _chip(BuildContext context, String label, VoidCallback onTap) => Tap(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: AutoText(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: C.accent)),
        ),
      );
}

/// C27 (19-12): with the smart seller on — who answers this customer: the smart seller, or you
/// (you took over by typing). One tap hands it back; the seller goes on from where you left it.
class SellerBar extends StatelessWidget {
  const SellerBar({super.key, required this.conv});
  final Conversation conv;

  static bool applies(AppState store, Conversation c) =>
      store.settings.salesAgent && !store.settings.personal && !c.personal && c.isPrivate && c.kind != 'saved' && !c.id.startsWith('nb:');

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    if (!applies(store, conv)) return const SizedBox.shrink();
    final me = conv.aiOwner == 'me';
    final t = store.team;
    // D1: the team's «انتقال» rides on this bar when the chat is yours (the assign bar hides then)
    final handOver = t != null && store.hasTeam && conv.assignee == store.myId;
    // D1 (20-12): slim — one line, no card shadow
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 6, 10, 0),
      padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
      decoration: squircle(color: C.card.withAlpha(235), radius: 14),
      child: Row(children: [
        Icon(me ? Icons.person_rounded : Icons.auto_awesome_rounded, size: 17, color: C.accent),
        const SizedBox(width: 8),
        Expanded(
          child: AutoText(
            me ? context.tr('خودت جواب می‌دی', 'You’re answering') : context.tr('فروشنده‌ی هوشمند جواب می‌ده', 'The smart seller answers'),
            style: TextStyle(fontSize: 13.5, color: C.ink, fontWeight: FontWeight.w600),
          ),
        ),
        Tap(
          onTap: () {
            HapticFeedback.selectionClick();
            FocusManager.instance.primaryFocus?.unfocus();
            store.setAiOwner(conv, me ? 'ai' : 'me');
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: AutoText(
              me ? context.tr('بسپار به فروشنده‌ی هوشمند', 'Hand to the smart seller') : context.tr('خودم جواب می‌دم', 'I’ll answer'),
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: C.accent),
            ),
          ),
        ),
        if (handOver)
          Tap(
            onTap: () => pickAssignee(context, conv),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Icon(Icons.swap_horiz_rounded, size: 20, color: C.accent, semanticLabel: context.tr('انتقال', 'Hand over')),
            ),
          ),
      ]),
    );
  }
}

/// Hand a chat to someone on the team (or back to «waiting»).
Future<void> pickAssignee(BuildContext context, Conversation c) async {
  final store = context.store;
  final t = store.team;
  if (t == null) return;
  final fa = store.isFa;
  final people = <(String, String, String)>[
    (t.ownerId, t.nameOf(t.ownerId, fa), TeamRole.fa('owner')),
    for (final m in t.active) (m.id, m.id == t.me ? (fa ? 'خودت' : 'You') : m.name, fa ? TeamRole.fa(m.role) : TeamRole.en(m.role)),
  ];
  final picked = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => SafeArea(
      top: false,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(height: 10),
        Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3))),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
          child: AutoText(context.tr('این چت دست کی باشه؟', 'Who handles this chat?'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
        ),
        for (final p in people)
          ListTile(
            leading: CircleAvatar(backgroundColor: C.accentSoft, child: AutoText(p.$2.isEmpty ? '?' : p.$2.characters.first, style: TextStyle(color: C.accent, fontWeight: FontWeight.w800))),
            title: AutoText(p.$2, style: TextStyle(color: C.ink, fontWeight: FontWeight.w600)),
            subtitle: AutoText(p.$3, style: TextStyle(color: C.sub, fontSize: 12.5)),
            trailing: c.assignee == p.$1 ? Icon(Icons.check_rounded, color: C.accent) : null,
            onTap: () => Navigator.of(ctx).pop(p.$1),
          ),
        ListTile(
          leading: CircleAvatar(backgroundColor: C.amberBg, child: Icon(Icons.hourglass_top_rounded, color: C.amberText)),
          title: AutoText(context.tr('هیچ‌کس (منتظر اپراتور)', 'Nobody (waiting)'), style: TextStyle(color: C.ink)),
          onTap: () => Navigator.of(ctx).pop(''),
        ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (picked == null) return;
  store.assign(c, picked.isEmpty ? null : picked);
}

/// In the inbox: a shop invited this number to its team.
class TeamInviteCard extends StatefulWidget {
  const TeamInviteCard({super.key});

  @override
  State<TeamInviteCard> createState() => _TeamInviteCardState();
}

class _TeamInviteCardState extends State<TeamInviteCard> {
  bool _busy = false;

  Future<void> _accept(TeamInvite inv) async {
    final store = context.store;
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AutoText(context.tr('عضو تیم این فروشگاه می‌شی؟', 'Join this shop’s team?')),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: AutoText(context.tr(
              'از این به بعد این برنامه با محصول‌ها، سفارش‌ها، مشتری‌ها، اینستاگرام و اشتراکِ همون فروشگاه کار می‌کنه. اطلاعات فروشگاه خودت از روی این دستگاه برداشته می‌شه (اگه همگام‌سازی روشن بوده، نسخه‌اش روی سرور می‌مونه و با خروج از تیم برمی‌گرده). چت‌های تلگرام خودت روی این دستگاه می‌مونن.',
              'From now on this app works with that shop’s products, orders, customers, Instagram and subscription. Your own shop data is taken off this device (if it was synced, its copy stays on the server and comes back when you leave the team). Your own Telegram chats stay on this device.')),
        ),
        actions: [
          CupertinoDialogAction(child: AutoText(context.tr('انصراف', 'Cancel')), onPressed: () => Navigator.of(ctx).pop(false)),
          CupertinoDialogAction(isDefaultAction: true, child: AutoText(context.tr('عضو می‌شم', 'Join')), onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      // nothing of this device's own shop must go to the new one in the meantime
      await SyncEngine.I.stop();
      await TeamApi.accept(inv.id);
      await store.syncWithServer();
      if (mounted) toast(context, context.tr('به تیم اضافه شدی', 'You joined the team'));
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
      unawaited(SyncEngine.I.start(store));
    } catch (_) {
      if (mounted) toast(context, context.tr('وصل نشد؛ دوباره امتحان کن', 'Couldn’t connect — try again'));
      unawaited(SyncEngine.I.start(store));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _decline(TeamInvite inv) async {
    try {
      await TeamApi.decline(inv.id);
    } catch (_) {}
    if (mounted) await context.store.syncWithServer();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    if (store.invites.isEmpty) return const SizedBox.shrink();
    final inv = store.invites.first;
    final fa = store.isFa;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        decoration: squircle(color: C.accentSoft, radius: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.groups_rounded, size: 19, color: C.accent),
            const SizedBox(width: 8),
            Expanded(
              child: AutoText(
                  context.tr('فروشگاه \u2066${faDigitsData(inv.shop)}\u2069 تو رو به‌عنوان ${TeamRole.fa(inv.role)} دعوت کرده', 'Shop \u2066${inv.shop}\u2069 invited you as ${TeamRole.en(inv.role)}'),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.accent)),
            ),
          ]),
          const SizedBox(height: 10),
          _busy
              ? const CupertinoActivityIndicator()
              : Row(children: [
                  Expanded(child: PrimaryButton(label: fa ? 'قبول' : 'Accept', onTap: () => _accept(inv))),
                  const SizedBox(width: 8),
                  Tap(
                    onTap: () => _decline(inv),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      child: AutoText(context.tr('رد', 'Decline'), style: TextStyle(color: C.sub, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ]),
        ]),
      ),
    );
  }
}

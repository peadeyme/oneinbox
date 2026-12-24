import 'package:flutter/material.dart';

import '../app_state.dart';
import '../team.dart';
import '../theme.dart';
import '../widgets.dart';

/// T10 (24-12): each member has a key: one tooth for each permission. The ones they have are cut
/// long and coloured, the others are short and grey, so one look says how much of the shop it opens.
class MemberKey extends StatelessWidget {
  const MemberKey({super.key, required this.perms, this.width = 96, this.height = 22});

  final Set<String> perms;
  final double width;
  final double height;

  /// What this member can really do (a manager has everything except deleting, unless it's turned on).
  static Set<String> of(TeamMember m) => m.role == 'admin' ? {for (final p in Perm.all) if (p != Perm.delete || m.perms.contains(p)) p} : m.perms.toSet().intersection(Perm.all.toSet());

  static Set<String> withRole(String role, Set<String> perms) => role == 'admin' ? {for (final p in Perm.all) if (p != Perm.delete || perms.contains(p)) p} : perms.intersection(Perm.all.toSet());

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    return Semantics(
      label: fa ? 'کلید دسترسی: ${num2(perms.length, true)} از ${num2(Perm.all.length, true)}' : 'Access key: ${perms.length} of ${Perm.all.length}',
      child: TweenAnimationBuilder<List<double>>(
        tween: _TeethTween(end: [for (final p in Perm.all) perms.contains(p) ? 1.0 : 0.0]),
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutBack,
        builder: (_, teeth, __) => CustomPaint(size: Size(width, height), painter: _KeyPainter(teeth, C.accent, C.sub3)),
      ),
    );
  }
}

class _TeethTween extends Tween<List<double>> {
  _TeethTween({super.end});

  @override
  List<double> lerp(double t) => [for (var i = 0; i < end!.length; i++) (begin == null || begin!.length != end!.length ? end![i] : begin![i] + (end![i] - begin![i]) * t)];
}

class _KeyPainter extends CustomPainter {
  _KeyPainter(this.teeth, this.on, this.off);
  final List<double> teeth;
  final Color on;
  final Color off;

  @override
  void paint(Canvas canvas, Size s) {
    final any = teeth.any((t) => t > 0.5);
    final body = any ? on : off;
    final r = s.height * 0.36;
    final line = s.height * 0.16;
    final cy = r + line / 2;
    final p = Paint()
      ..color = body
      ..style = PaintingStyle.stroke
      ..strokeWidth = line
      ..strokeCap = StrokeCap.round;
    // the ring you hold
    canvas.drawCircle(Offset(r + line / 2, cy), r, p);
    final x0 = r * 2 + line;
    // the blade
    canvas.drawLine(Offset(x0, cy), Offset(s.width - line / 2, cy), p);
    // a tooth for each permission
    final step = (s.width - x0 - line * 1.5) / teeth.length;
    final deep = s.height - cy - line * 0.4;
    for (var i = 0; i < teeth.length; i++) {
      final t = teeth[i].clamp(0.0, 1.2);
      final x = x0 + step * (i + 0.9);
      canvas.drawLine(
        Offset(x, cy),
        Offset(x, cy + deep * (0.38 + 0.62 * t)),
        Paint()
          ..color = Color.lerp(off, on, t.clamp(0.0, 1.0))!
          ..strokeWidth = step * 0.52
          ..strokeCap = StrokeCap.butt,
      );
    }
  }

  @override
  bool shouldRepaint(_KeyPainter old) => old.on != on || old.off != off || !_same(old.teeth, teeth);

  static bool _same(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// A tap on the key: what it opens, and what stays shut.
Future<void> showMemberKey(BuildContext context, String name, String role, Set<String> perms) {
  final fa = context.isFa;
  Widget line(String p, bool on) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(on ? Icons.lock_open_rounded : Icons.lock_outline_rounded, size: 18, color: on ? C.accent : C.sub3),
          const SizedBox(width: 10),
          Expanded(child: AutoText(fa ? Perm.fa(p) : Perm.en(p), style: TextStyle(fontSize: 15, height: 1.5, color: on ? C.ink : C.sub))),
        ]),
      );
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3)))),
          const SizedBox(height: 18),
          Center(child: MemberKey(perms: perms, width: 230, height: 54)),
          const SizedBox(height: 14),
          AutoText(name.isEmpty ? role : '$name · $role', textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.ink)),
          AutoText(fa ? '${num2(perms.length, true)} از ${num2(Perm.all.length, true)} دسترسی' : '${perms.length} of ${Perm.all.length} permissions', textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: C.sub)),
          const SizedBox(height: 10),
          for (final p in Perm.all.where(perms.contains)) line(p, true),
          if (perms.length < Perm.all.length) ...[
            Divider(height: 18, color: C.line),
            for (final p in Perm.all.where((p) => !perms.contains(p))) line(p, false),
          ],
        ]),
      ),
    ),
  );
}

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:inzo/assistant/companion.dart';
import 'package:inzo/assistant/companion_ui.dart';
import 'package:inzo/assistant/did.dart';
import 'package:inzo/assistant/row_marks.dart';
import 'package:inzo/ui/motion.dart';

/// 22-12: the new moving parts run start to end without an error, and end where they should.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('springs start at 0 and land on 1', () {
    for (final c in [Springs.soft, Springs.quick, Springs.pop]) {
      expect(c.transform(0), 0);
      expect(c.transform(1), 1);
      expect(c.transform(0.999), closeTo(1, 0.02));
    }
  });

  testWidgets('the photo opens into the page and back', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: const Scaffold(body: Text('list'))));
    nav.currentState!.push(RevealRoute<void>(from: const Rect.fromLTWH(300, 40, 44, 44), builder: (_) => const Scaffold(body: Text('page'))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(find.text('page'), findsOneWidget);
    // back by swiping from the edge
    final g = await tester.startGesture(const Offset(4, 300));
    for (var i = 0; i < 12; i++) {
      await g.moveBy(const Offset(50, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(find.text('page'), findsNothing);
    expect(find.text('list'), findsOneWidget);
  });

  testWidgets('a sent bubble flies to its place', (tester) async {
    SendFly.from(const Rect.fromLTWH(60, 540, 240, 44));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Align(alignment: Alignment.bottomRight, child: FlyFromBox(child: SizedBox(width: 120, height: 40, child: Text('hi')))))));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(FlyFromBox)).height, 40);
  });

  testWidgets('rows glide when the order changes', (tester) async {
    final order = RowOrder();
    Widget list(List<String> ids) {
      order.update(ids);
      return MaterialApp(home: Scaffold(body: ListView.builder(itemCount: ids.length, itemBuilder: (_, i) => RowMove(key: ValueKey(ids[i]), order: order, id: ids[i], height: 68, child: SizedBox(height: 68, child: Text(ids[i]))))));
    }

    await tester.pumpWidget(list(['a', 'b', 'c']));
    final before = tester.getTopLeft(find.text('a')).dy;
    await tester.pumpWidget(list(['c', 'a', 'b']));
    await tester.pump();
    // it starts from where it was, then ends one row lower
    expect(tester.getTopLeft(find.text('a')).dy, closeTo(before, 12));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('a')).dy, closeTo(before + 68, 0.5));
    expect(tester.getTopLeft(find.text('c')).dy, closeTo(before, 0.5));
  });

  testWidgets('numbers on rows, and the others step back', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Column(children: [
      RowDim(id: 'x', child: RowNumber(id: 'x', size: 48, child: SizedBox(width: 48, height: 48))),
      RowDim(id: 'y', child: RowNumber(id: 'y', size: 48, child: SizedBox(width: 48, height: 48))),
    ])));
    RowMarks.set({'x': 1}, choosing: true);
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    final op = tester.widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity)).map((o) => o.opacity).toList();
    expect(op, [1, 0.25]);
    RowMarks.clear();
    await tester.pumpAndSettle();
    expect(find.text('1'), findsNothing);
  });

  testWidgets('the said bar, the steps and the «what I did» card', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Stack(children: [CompanionHud()]))));
    final c = Companion.I;
    c.on = true;
    c.phase = CompanionPhase.hearing;
    c.heardSoFar = 'چت سارا رو باز کن';
    c.job = AsstJob(['باز کردن چت سارا', 'نوشتن: سلام'])..done = 1;
    c.setHomeTab(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('نوشتن: سلام'), findsOneWidget);
    expect(find.textContaining('چت سارا رو باز کن', findRichText: true), findsWidgets);
    var undone = false;
    c.heardSoFar = '';
    c.job = null;
    c.phase = CompanionPhase.listening;
    AsstLog.add('برچسب', undo: () => undone = true);
    c.showLog(true);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('برچسب'), findsOneWidget);
    await tester.tap(find.text('برگردون'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(undone, isTrue);
    c.on = false;
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpWidget(const SizedBox());
  });
}

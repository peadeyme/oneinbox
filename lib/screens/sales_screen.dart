import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../team.dart';
import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';
import 'orders_screen.dart';
import 'reports_screen.dart';

/// Orders and reports in one tab.
class SalesScreen extends StatefulWidget {
  SalesScreen({super.key});

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  int _seg = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _seg == 0 ? C.bg : C.settingsBg,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          if (Navigator.of(context).canPop())
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Tap(
                onTap: () => Navigator.of(context).maybePop(),
                label: context.tr('بازگشت', 'Back'),
                child: SizedBox(width: 52, height: 40, child: Center(child: BackChevron())),
              ),
            ),
                    Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 16, 4),
            child: Row(children: [
              Expanded(child: AutoText(context.tr('فروش', 'Sales'), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: C.ink, letterSpacing: -0.3))),
              // profit and reports only with that permission (a team member)
              if (context.store.can(Perm.reports))
              CupertinoSlidingSegmentedControl<int>(
                groupValue: _seg,
                backgroundColor: C.chip,
                thumbColor: C.card,
                onValueChanged: (v) {
                  if (v == null) return;
                  HapticFeedback.selectionClick();
                  setState(() => _seg = v);
                },
                children: {
                  0: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), child: AutoText(context.tr('سفارش‌ها', 'Orders'), style: TextStyle(fontSize: 13.5, color: C.ink))),
                  1: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), child: AutoText(context.tr('گزارش‌ها', 'Reports'), style: TextStyle(fontSize: 13.5, color: C.ink))),
                },
              ),
            ]),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: Motion.d(250),
              // Only the visible part is built (reports are heavy, they no longer load with orders).
              child: KeyedSubtree(
                key: ValueKey(_seg),
                child: _seg == 0 || !context.store.can(Perm.reports) ? OrdersScreen(embedded: true) : ReportsScreen(embedded: true),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

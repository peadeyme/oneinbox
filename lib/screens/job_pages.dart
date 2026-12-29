import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../assistant/companion.dart';
import '../assistant/jobs.dart';
import '../assistant/studio_jobs.dart';
import '../social/ig_tab.dart' show CommentsView;
import '../theme.dart';
import '../widgets.dart' show BackHeader;
import 'account_screen.dart' show AccountPage;
import 'assistant_screen.dart';
import 'assistant_settings.dart';
import 'books_screen.dart';
import 'campaign_screen.dart';
import 'order_detail_screen.dart';
import 'receipt_review_screen.dart';
import 'studio_screen.dart';
import 'waitlist_screen.dart';

/// The pages the assistant's jobs open (C12). Set once, when the app's home comes up.
void registerJobPages() {
  AppPages.nav = () => Companion.nav?.currentState;
  AppPages.waitlist = () => WaitlistScreen();
  AppPages.campaign = () => CampaignScreen();
  AppPages.receipts = () => const ReceiptReviewScreen();
  AppPages.payment = () => const SellerSettingsPage();
  AppPages.account = () => const AccountPage();
  AppPages.comments = () => const CommentsPage();
  AppPages.books = () => const BooksScreen();
  AppPages.debts = () => const DebtsScreen();
  AppPagesOrder.build = (id) => OrderDetailScreen(orderId: id);
  StudioJobs.goStudio = (seg) {
    Companion.nav?.currentState?.popUntil((r) => r.isFirst);
    Companion.goTab?.call('studio');
    StudioScreen.want.value = seg;
  };
  StudioJobs.tool = (kind) {
    final n = Companion.nav?.currentState;
    if (n != null) AssistantScreen.tool(n, kind);
  };
  Companion.inStudio = (asked, reply, card) {
    AssistantScreen.put(asked, reply, card);
    StudioJobs.goStudio!(2);
  };
}

/// The page's comments on their own (hide, delete, answer: you pick which).
class CommentsPage extends StatelessWidget {
  const CommentsPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.settingsBg,
        body: SafeArea(
          bottom: false,
          child: Column(children: [
            BackHeader(title: context.tr('کامنت‌ها', 'Comments')),
            Expanded(child: CommentsView(bottomPadding: MediaQuery.paddingOf(context).bottom + 20, active: true)),
          ]),
        ),
      );
}

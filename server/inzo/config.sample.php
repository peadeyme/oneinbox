<?php
/*
 * Inzo server settings.
 * 1) Make a copy of this file named  config.php  (same folder).
 * 2) Fill in the values below in config.php — never send this file to anyone.
 */
return [
    // ── Database (cPanel › MySQL Databases) ──────────────────────────
    'db_host' => 'localhost',
    'db_name' => 'USER_inzo',        // e.g. inzochat_inzo
    'db_user' => 'USER_inzo',        // e.g. inzochat_inzo
    'db_pass' => 'PUT-DATABASE-PASSWORD-HERE',

    // ── Addresses ───────────────────────────────────────────────────
    'api_url'   => 'https://api.inzochat.ir',
    'pay_url'   => 'https://pay.inzochat.ir',
    // the shops' websites (docroot of inzoshop.ir and *.inzoshop.ir: inzo/shop); each shop is <name>.inzoshop.ir
    'shop_url'  => 'https://inzoshop.ir',
    // The shops' own server (Caddy, HTTPS for every shop address) sends visitors here.
    // Both come from the install script's last lines on that server; empty = no such server.
    'shop_proxy_ip'  => '',          // that server's IP, e.g. 94.184.12.68
    'shop_proxy_key' => '',          // the long key the script printed — only here, never in a chat
    // room for each shop's site pictures, in MB
    'shop_mb'   => 300,
    'admin_url' => 'https://admin.inzochat.ir',
    'app_scheme' => 'inzo',          // inzo://paid?... brings people back to the app

    // ── SMS for login codes ─────────────────────────────────────────
    // 'log'       = no SMS is sent; codes show in the admin panel (for testing)
    // 'kavenegar' = Kavenegar  (verify/lookup with a template)
    // 'smsir'     = SMS.ir     (verify with a template)
    'sms_provider' => 'log',
    'sms_api_key'  => '',
    'sms_template' => '',            // template name (Kavenegar) or template id (SMS.ir)
    'sms_param'    => 'CODE',        // SMS.ir parameter name inside the template
    // reminders (one value: number of days). Leave '' to turn a reminder off.
    'sms_template_sub'   => '',      // «اشتراک Inzo شما %token% روز دیگر تمام می‌شود…»
    'sms_template_trial' => '',      // «دوره رایگان Inzo شما %token% روز دیگر تمام می‌شود…»
    'sms_param_days'     => 'DAYS',  // SMS.ir parameter name in those two templates
    // shops' websites: the order code to the customer by SMS (only when the seller turns it on). Leave '' = off.
    'sms_shop_template'  => '',      // «سفارشت ثبت شد. کد پیگیری: %token%» (one value: the order code)
    'sms_shop_param'     => 'CODE',

    // ── Daily report to your Telegram or Bale ──────────────────────
    // Make a bot (@BotFather in Telegram, @botfather in Bale), send it /start, then put its token and your chat id here.
    'report_bot'   => '',            // 'telegram' or 'bale' ('' = off)
    'report_token' => '',
    'report_chat'  => '',            // your numeric chat id

    // ── Inzo's Telegram bot for users (0.51) — a different bot from the report bot above ──
    // @BotFather › @inzochatbot › API Token. Only here, never in a chat. Then: panel › «ربات تلگرام و آپدیت» › «اتصال ربات».
    'user_bot_token'    => '',
    'user_bot_username' => 'inzochatbot',

    // ── Secrets ────────────────────────────────────────────────────
    // Any long random text. Encrypts AI keys. Set once and never change it.
    'app_key'  => '',
    // Lets the cron run from a web address if cPanel cron can't run PHP directly.
    'cron_key' => '',

    // ── Files kept for a few minutes for Nest API (voice→text, remove-bg…) ──
    // Leave as is: a «storage» folder next to api/ (not public). Change only if that folder can't be written.
    // 'storage_dir' => '/home/USER/inzo/storage',

    // ── Instagram & WhatsApp (zernio.com › Developers › API Keys) ────
    'zernio_key' => '',              // sk_… — only here, never in the app or a chat

    // ── Instagram straight from Meta (developers.facebook.com › Inzo app) ──
    'meta_app_id'       => '',       // App settings › Basic › App ID
    'meta_app_secret'   => '',       // App settings › Basic › App secret — only here, never in a chat
    'meta_config_id'    => '',       // Use cases › Instagram › Customize › Configuration ID
    'meta_verify_token' => '',       // any long random text; the same one goes in Meta's webhook form
    'meta_graph'        => 'v23.0',  // Graph API version
    'ig_provider'       => 'zernio', // 'meta' = new Instagram connections go through Meta

    // ── Bank gateway for the site ───────────────────────────────────
    'pay_gateway'       => 'zibal',  // 'zibal' or 'zarinpal'

    // The server's own outgoing IP, shown to sellers when their gateway asks for it (empty = found by itself)
    // 'server_ip' => '1.2.3.4',

    // ── Zibal (zibal.ir › درگاه › کد مرچنت) ─────────────────────────
    // The server's IP must be saved in Zibal's panel (درگاه › تنظیمات › آدرس IP), or every payment fails (115).
    'zibal_merchant'    => '',       // merchant code — only here, never in a chat
    'zibal_sandbox'     => true,     // true = Zibal's test merchant (no real money); false = the real merchant above

    // ── ZarinPal ────────────────────────────────────────────────────
    'zarinpal_merchant' => '',       // 36-character merchant id
    'zarinpal_sandbox'  => true,     // true = test payments (no real money)

    // ── Bale Pay (Bale wallet, through Inzo's own Bale bot) ─────────
    'bale_bot_token'    => '',       // @botfather in Bale › your bot › token — only here, never in a chat
    'bale_bot_username' => '',       // the bot's username, without @
    'bale_wallet_token' => '',       // @botfather › the bot › payment (wallet) token: WALLET-…
    'bale_test'         => true,     // true = Bale's test wallet (no real money)
    'bale_miniapp'      => false,    // true once https://pay.inzochat.ir/bale-app is the bot's main mini app in @botfather

    // While a gateway above is on test, a «payment» moves no money: it buys something only for these numbers (your own).
    'test_phones'       => [],       // e.g. ['09121234567']

    // ── App Review test account (Apple / Google reviewers) ─────────
    'review_phone' => '09000000000',
    // choose your own (6 digits) and write the same one in App Store Connect / Play Console. Empty or 12345 = nobody gets in with it.
    'review_code'  => '',

    // ── Admin panel login ──────────────────────────────────────────
    'admin_user' => 'admin',
    // Open https://admin.inzochat.ir/?p=hash once, type a password, paste the result here.
    'admin_pass_hash' => '',
    // The owner and finance sign in with two steps. Lost the phone with the codes? Put your username here,
    // sign in with the password, set it up again (حساب من › خاموش/روشن کردن), then delete this line.
    // 'admin_2fa_off' => 'admin',

    // ── Free trial ─────────────────────────────────────────────────
    'trial_days' => 15,
    'trial_ai'   => 50,

    // ── 0.47: server backup of sync, off-site backups, tax invoices ──
    // Optional: leave empty and a key file is made once in storage/keys. Panel › پایداری › «نمایش کلیدها»
    // shows both; keep a copy OFF this server (without them a restored database can't open users' sync data).
    'sync_master_key' => '',          // 64 hex characters
    'backup_key'      => '',          // 64 hex characters — locks the nightly backup sent to the report bot
    'backup_dir'      => '',          // optional: a folder outside public_html for the weekly database dumps (default: inzo/backups)
    'backup_chat'     => '',          // optional: another chat for backups (default: report_chat)
    // سامانه‌ی مؤدیان (panel › مالی پیشرفته › مؤدیان) — fill in with your accountant
    'tax_seller_name' => '',
    'tax_seller_code' => '',          // شناسه‌ی ملی / کد اقتصادی
    'tax_memory_id'   => '',          // شناسه‌ی یکتای حافظه‌ی مالیاتی (for sending straight to the system later)

    'timezone' => 'Asia/Tehran',
];

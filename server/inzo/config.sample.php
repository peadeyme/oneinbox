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

    // ── ZarinPal ────────────────────────────────────────────────────
    'zarinpal_merchant' => '',       // 36-character merchant id
    'zarinpal_sandbox'  => true,     // true = test payments (no real money)

    // ── App Review test account (Apple / Google reviewers) ─────────
    'review_phone' => '09000000000',
    'review_code'  => '12345',

    // ── Admin panel login ──────────────────────────────────────────
    'admin_user' => 'admin',
    // Open https://admin.inzochat.ir/?p=hash once, type a password, paste the result here.
    'admin_pass_hash' => '',

    // ── Free trial ─────────────────────────────────────────────────
    'trial_days' => 15,
    'trial_ai'   => 50,

    'timezone' => 'Asia/Tehran',
];

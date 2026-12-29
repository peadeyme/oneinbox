<?php
declare(strict_types=1);

/*
 * Brings the database up to date by itself (no manual SQL needed after v1).
 * Each step runs once; the current step number is kept in flags.schema_version.
 */

const SCHEMA_STEPS = [
    // 2 — admin panel v0.2
    2 => [
        "CREATE TABLE IF NOT EXISTS admins (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            username VARCHAR(40) NOT NULL,
            name VARCHAR(80) NOT NULL,
            role VARCHAR(16) NOT NULL DEFAULT 'support',
            pass_hash VARCHAR(255) NOT NULL,
            totp_secret VARCHAR(64) NULL,
            active TINYINT NOT NULL DEFAULT 1,
            must_change TINYINT NOT NULL DEFAULT 0,
            created_at DATETIME NOT NULL,
            last_seen DATETIME NULL,
            UNIQUE KEY username (username)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS expenses (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            at DATETIME NOT NULL,
            amount INT NOT NULL,
            category VARCHAR(60) NOT NULL,
            note VARCHAR(300) NOT NULL DEFAULT '',
            ref VARCHAR(80) NULL,
            by_admin VARCHAR(80) NULL,
            created_at DATETIME NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS refunds (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            checkout_token VARCHAR(64) NOT NULL,
            at DATETIME NOT NULL,
            amount INT NOT NULL,
            note VARCHAR(300) NOT NULL DEFAULT '',
            by_admin VARCHAR(80) NULL,
            UNIQUE KEY checkout_token (checkout_token)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS coupons (
            code VARCHAR(20) NOT NULL PRIMARY KEY,
            percent TINYINT NOT NULL,
            max_uses INT NOT NULL,
            uses INT NOT NULL DEFAULT 0,
            until DATETIME NOT NULL,
            active TINYINT NOT NULL DEFAULT 1,
            created_at DATETIME NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "ALTER TABLE users ADD COLUMN suspended TINYINT NOT NULL DEFAULT 0, ADD COLUMN suspend_reason VARCHAR(300) NULL",
        "ALTER TABLE checkouts ADD COLUMN method VARCHAR(12) NOT NULL DEFAULT 'gateway', ADD COLUMN coupon VARCHAR(20) NULL, ADD COLUMN list_price INT NULL, ADD COLUMN by_admin VARCHAR(80) NULL, ADD COLUMN note VARCHAR(300) NULL",
        "ALTER TABLE admin_log ADD COLUMN by_admin VARCHAR(80) NULL, ADD COLUMN target VARCHAR(120) NULL, ADD COLUMN detail VARCHAR(500) NULL",
        "INSERT IGNORE INTO flags (k, v) VALUES ('vat_rate', '0.10'), ('fee_gateway', '0.01'), ('fee_bale', '0.01'), ('fee_card', '0')",
    ],
    // 3 — panel v0.3: follow-ups, messages, reminders, partners, plans, features, app data, tickets, AI, crashes
    3 => [
        "ALTER TABLE checkouts ADD COLUMN followup_at DATETIME NULL, ADD COLUMN followup_note VARCHAR(300) NULL, ADD COLUMN followup_by VARCHAR(80) NULL, ADD COLUMN partner_id INT UNSIGNED NULL",
        "ALTER TABLE users ADD COLUMN ref_partner INT UNSIGNED NULL",
        "ALTER TABLE sessions ADD COLUMN platform VARCHAR(12) NULL, ADD COLUMN app_version VARCHAR(16) NULL, ADD COLUMN device_id CHAR(64) NULL, ADD COLUMN device_model VARCHAR(60) NULL, ADD KEY device_id (device_id)",
        "CREATE TABLE IF NOT EXISTS messages (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            title VARCHAR(120) NOT NULL, body VARCHAR(1000) NOT NULL, link VARCHAR(300) NULL,
            audience VARCHAR(20) NOT NULL DEFAULT 'all', user_id INT UNSIGNED NULL,
            starts_at DATETIME NOT NULL, ends_at DATETIME NULL, active TINYINT NOT NULL DEFAULT 1,
            created_by VARCHAR(80) NULL, created_at DATETIME NOT NULL, KEY active (active, starts_at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS message_seen (
            message_id INT UNSIGNED NOT NULL, user_id INT UNSIGNED NOT NULL, at DATETIME NOT NULL,
            PRIMARY KEY (message_id, user_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS reminders (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            user_id INT UNSIGNED NOT NULL, kind VARCHAR(8) NOT NULL, for_end DATETIME NOT NULL,
            sent_at DATETIME NOT NULL, status VARCHAR(8) NOT NULL,
            UNIQUE KEY once (user_id, kind, for_end), KEY sent_at (sent_at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS partners (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            name VARCHAR(80) NOT NULL, handle VARCHAR(80) NULL, code VARCHAR(20) NOT NULL,
            discount TINYINT NOT NULL DEFAULT 0, commission TINYINT NOT NULL DEFAULT 20,
            active TINYINT NOT NULL DEFAULT 1, note VARCHAR(300) NULL, created_at DATETIME NOT NULL,
            UNIQUE KEY code (code)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS partner_payouts (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            partner_id INT UNSIGNED NOT NULL, amount INT NOT NULL, at DATETIME NOT NULL,
            note VARCHAR(300) NULL, by_admin VARCHAR(80) NULL, KEY partner_id (partner_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS features (
            k VARCHAR(40) NOT NULL PRIMARY KEY, name VARCHAR(80) NOT NULL, description VARCHAR(300) NOT NULL DEFAULT '',
            enabled TINYINT NOT NULL DEFAULT 0, platforms VARCHAR(60) NOT NULL DEFAULT 'ios,android,windows',
            min_version VARCHAR(16) NULL, updated_at DATETIME NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "INSERT IGNORE INTO features (k, name, description, enabled, platforms) VALUES
            ('auto_reply', 'پاسخ خودکار', 'پاسخ‌های آماده و پاسخ خودکار به پیام‌ها', 1, 'ios,android,windows'),
            ('ai_assistant', 'دستیار هوش مصنوعی', 'تب گفتگو با هوش مصنوعی', 1, 'ios,android,windows'),
            ('site_builder', 'سایت‌ساز فروشگاه', 'ساخت سایت فروشگاهی از داخل برنامه', 1, 'ios,android,windows'),
            ('personal_mode', 'حالت شخصی', 'امکان رفتن به حالت شخصی', 1, 'ios,android,windows'),
            ('media_downloader', 'ربات دانلودر رسانه', 'تب دانلودر تلگرام — هنگام بررسی اپل خاموش باشد', 0, 'android,windows'),
            ('voice_to_text', 'تبدیل ویس به متن', 'نمایش متن پیام‌های صوتی', 0, 'ios,android,windows'),
            ('image_search', 'جستجوی تصویر', 'جستجوی محصول مشابه با نگه داشتن روی عکس', 0, 'ios,android,windows')",
        "CREATE TABLE IF NOT EXISTS usage_daily (
            user_id INT UNSIGNED NOT NULL, day DATE NOT NULL, data TEXT NOT NULL, updated_at DATETIME NOT NULL,
            PRIMARY KEY (user_id, day)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS tickets (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            user_id INT UNSIGNED NOT NULL, subject VARCHAR(150) NOT NULL,
            status VARCHAR(8) NOT NULL DEFAULT 'open', priority VARCHAR(8) NOT NULL DEFAULT 'normal',
            assignee VARCHAR(80) NULL, created_at DATETIME NOT NULL, updated_at DATETIME NOT NULL,
            KEY status (status, updated_at), KEY user_id (user_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS ticket_msgs (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            ticket_id INT UNSIGNED NOT NULL, from_admin TINYINT NOT NULL DEFAULT 0, by_admin VARCHAR(80) NULL,
            text VARCHAR(4000) NOT NULL, at DATETIME NOT NULL, KEY ticket_id (ticket_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS ai_log (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            user_id INT UNSIGNED NOT NULL, at DATETIME NOT NULL, feature VARCHAR(20) NOT NULL DEFAULT 'assistant',
            model VARCHAR(60) NULL, tokens_in INT NOT NULL DEFAULT 0, tokens_out INT NOT NULL DEFAULT 0, n INT NOT NULL DEFAULT 1,
            KEY at (at), KEY user_id (user_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS ai_providers (
            id VARCHAR(20) NOT NULL PRIMARY KEY, name VARCHAR(60) NOT NULL, key_enc TEXT NULL, key_hint VARCHAR(20) NULL,
            enabled TINYINT NOT NULL DEFAULT 1, note VARCHAR(300) NULL, added_at DATETIME NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS ai_models (
            id VARCHAR(80) NOT NULL PRIMARY KEY, provider VARCHAR(20) NOT NULL, label VARCHAR(80) NOT NULL,
            in_price INT NOT NULL DEFAULT 0, out_price INT NOT NULL DEFAULT 0
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS ai_routes (
            feature VARCHAR(20) NOT NULL PRIMARY KEY, main VARCHAR(80) NULL, backup VARCHAR(80) NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "INSERT IGNORE INTO ai_routes (feature) VALUES ('autoreply'), ('seller'), ('assistant'), ('analytics'), ('postToProduct'), ('voice')",
        "CREATE TABLE IF NOT EXISTS crashes (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            hash CHAR(40) NOT NULL, message VARCHAR(500) NOT NULL, stack TEXT NULL,
            platform VARCHAR(12) NULL, versions VARCHAR(200) NOT NULL DEFAULT '', devices VARCHAR(400) NOT NULL DEFAULT '',
            count INT NOT NULL DEFAULT 1, users INT NOT NULL DEFAULT 1, first_at DATETIME NOT NULL, last_at DATETIME NOT NULL,
            resolved TINYINT NOT NULL DEFAULT 0, UNIQUE KEY hash (hash), KEY last_at (last_at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "INSERT IGNORE INTO flags (k, v) VALUES ('remind_sub', '1'), ('remind_sub_days', '3'), ('remind_trial', '1'), ('remind_trial_days', '2'),
            ('report_daily', '1'), ('ai_monthly_cap', '0'), ('ai_alert_at', '0.8'), ('prices', '{}')",
    ],
    // 4 — app v0.21: paying on the website can be switched off per platform (e.g. during App Store review)
    4 => [
        "INSERT IGNORE INTO features (k, name, description, enabled, platforms) VALUES
            ('web_checkout', 'خرید از سایت', 'دکمه‌ی خرید پکیج که صفحه‌ی پرداخت زرین‌پال رو باز می‌کنه؛ موقع بررسی اپ‌استور برای آیفون خاموشش کن', 1, 'ios,android,windows')",
    ],
    // 5 — buying straight from inzo.chat (pay.inzochat.ir/buy)
    5 => [
        "ALTER TABLE checkouts ADD via VARCHAR(8) NULL",
        "INSERT IGNORE INTO flags (k, v) VALUES ('web_sales', '0')",
    ],
    // 6 — admin panel v0.4: removed team members keep their history, team sign-ins, user tags,
    //     renewal follow-ups, smarter coupons, ticket ratings, canned replies, messages to picked users
    6 => [
        "ALTER TABLE admins ADD deleted_at DATETIME NULL",
        "ALTER TABLE admins ADD session_gen INT NOT NULL DEFAULT 0",
        "CREATE TABLE IF NOT EXISTS admin_logins (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            admin_id INT UNSIGNED NOT NULL, at DATETIME NOT NULL, ip VARCHAR(45) NULL, ua VARCHAR(255) NULL,
            KEY admin_id (admin_id, at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "ALTER TABLE users ADD tags VARCHAR(255) NULL",
        "ALTER TABLE users ADD renew_followup_at DATETIME NULL",
        "ALTER TABLE users ADD renew_followup_note VARCHAR(300) NULL",
        "ALTER TABLE users ADD renew_followup_by VARCHAR(80) NULL",
        "ALTER TABLE coupons ADD plans VARCHAR(120) NULL",
        "ALTER TABLE coupons ADD first_only TINYINT NOT NULL DEFAULT 0",
        "ALTER TABLE coupons ADD once_per_user TINYINT NOT NULL DEFAULT 0",
        "ALTER TABLE coupons ADD batch VARCHAR(40) NULL",
        "ALTER TABLE coupons ADD note VARCHAR(200) NULL",
        "ALTER TABLE tickets ADD rating TINYINT NULL",
        "ALTER TABLE tickets ADD rated_at DATETIME NULL",
        "ALTER TABLE messages ADD user_ids TEXT NULL",
        "CREATE TABLE IF NOT EXISTS canned_replies (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            title VARCHAR(80) NOT NULL, text TEXT NOT NULL, sort INT NOT NULL DEFAULT 0,
            created_by VARCHAR(80) NULL, created_at DATETIME NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "INSERT INTO canned_replies (title, text, sort, created_at)
            SELECT * FROM (SELECT 'در حال بررسی' t, 'سلام، ممنون از پیامتون. در حال بررسی هستیم و خبرتون می‌کنیم.' x, 1 s, NOW() c UNION ALL
                           SELECT 'باز و بسته کردن', 'لطفاً برنامه رو یک‌بار کامل ببندید و دوباره باز کنید و نتیجه رو بگید.', 2, NOW() UNION ALL
                           SELECT 'حل شد', 'مشکل برطرف شد. اگه باز هم پیش اومد همین‌جا بنویسید.', 3, NOW() UNION ALL
                           SELECT 'اطلاعات گوشی', 'لطفاً نسخه‌ی برنامه و مدل گوشی رو بفرستید.', 4, NOW()) d
            WHERE NOT EXISTS (SELECT 1 FROM canned_replies)",
        "INSERT IGNORE INTO flags (k, v) VALUES ('sale_alert', '1'), ('sms_low', '0')",
    ],
    // 7 — Instagram & WhatsApp through Zernio (app 0.23)
    7 => [
        "ALTER TABLE users ADD zernio_profile_id VARCHAR(64) NULL",
        "CREATE TABLE IF NOT EXISTS social_accounts (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            user_id INT UNSIGNED NOT NULL,
            platform VARCHAR(16) NOT NULL,
            zernio_account_id VARCHAR(64) NOT NULL,
            username VARCHAR(80) NULL, name VARCHAR(120) NULL, picture VARCHAR(1000) NULL,
            status VARCHAR(16) NOT NULL DEFAULT 'active',
            connected_at DATETIME NOT NULL,
            UNIQUE KEY acc (platform, zernio_account_id),
            KEY user_id (user_id, platform)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS social_states (
            state VARCHAR(64) NOT NULL PRIMARY KEY,
            user_id INT UNSIGNED NOT NULL, platform VARCHAR(16) NOT NULL, created_at DATETIME NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS social_events (
            id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            user_id INT UNSIGNED NOT NULL, platform VARCHAR(16) NOT NULL, kind VARCHAR(16) NOT NULL,
            zid VARCHAR(64) NOT NULL, data TEXT NOT NULL, created_at DATETIME NOT NULL,
            UNIQUE KEY zid (zid), KEY user_id (user_id, id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS social_contacts (
            user_id INT UNSIGNED NOT NULL, platform VARCHAR(16) NOT NULL, sender_id VARCHAR(80) NOT NULL, first_at DATETIME NOT NULL,
            PRIMARY KEY (user_id, platform, sender_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS social_settings (
            user_id INT UNSIGNED NOT NULL, platform VARCHAR(16) NOT NULL,
            welcome_on TINYINT NOT NULL DEFAULT 0, welcome_text TEXT NULL,
            PRIMARY KEY (user_id, platform)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS social_automation_meta (
            user_id INT UNSIGNED NOT NULL, zid VARCHAR(64) NOT NULL,
            thumb VARCHAR(1000) NULL, post_type VARCHAR(12) NULL, ends_at DATETIME NULL, ended TINYINT NOT NULL DEFAULT 0,
            PRIMARY KEY (user_id, zid), KEY ends_at (ended, ends_at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS social_media_cache (
            user_id INT UNSIGNED NOT NULL, post_id VARCHAR(80) NOT NULL,
            post_type VARCHAR(12) NULL, thumb VARCHAR(1000) NULL, caption VARCHAR(300) NULL, updated_at DATETIME NOT NULL,
            PRIMARY KEY (user_id, post_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS wa_usage (
            user_id INT UNSIGNED NOT NULL, month CHAR(7) NOT NULL, sent INT NOT NULL DEFAULT 0,
            PRIMARY KEY (user_id, month)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS zernio_log (
            id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            at DATETIME NOT NULL, method VARCHAR(8) NOT NULL, path VARCHAR(200) NOT NULL, status SMALLINT NOT NULL, body TEXT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "INSERT IGNORE INTO features (k, name, description, enabled, platforms) VALUES
            ('instagram', 'اینستاگرام', 'دایرکت، کامنت، آنالیز و دایرکت هوشمند (از طریق Zernio)', 1, 'ios,android,windows'),
            ('whatsapp', 'واتس‌اپ', 'دایرکت واتس‌اپ بیزنس با سقف جواب رایگان ماهانه (از طریق Zernio)', 1, 'ios,android,windows')",
        "INSERT IGNORE INTO flags (k, v) VALUES ('wa_free_cap', '1000')",
    ],
    // 8 — chat list details (photo, full name, last message) + per-user app switches (app 0.26)
    8 => [
        "CREATE TABLE IF NOT EXISTS social_profiles (
            user_id INT UNSIGNED NOT NULL, platform VARCHAR(16) NOT NULL, conv VARCHAR(80) NOT NULL,
            name VARCHAR(160) NULL, username VARCHAR(80) NULL, picture VARCHAR(1000) NULL,
            last_text VARCHAR(300) NULL, last_out TINYINT NULL, last_kind VARCHAR(16) NULL, last_at VARCHAR(40) NULL,
            updated_at DATETIME NOT NULL,
            PRIMARY KEY (user_id, platform, conv)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "ALTER TABLE users ADD apps_off VARCHAR(64) NULL",
    ],
    // 9 — extra tools through Nest API (each off until tested in the admin panel)
    9 => [
        "CREATE TABLE IF NOT EXISTS tool_usage (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY, user_id INT UNSIGNED NOT NULL, tool VARCHAR(20) NOT NULL,
            ok TINYINT NOT NULL, ms INT NOT NULL DEFAULT 0, error VARCHAR(60) NOT NULL DEFAULT '', created_at DATETIME NOT NULL,
            KEY by_user (user_id, tool, created_at), KEY by_time (created_at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "INSERT IGNORE INTO features (k, name, description, enabled, platforms) VALUES
            ('tool_voice_text', 'تبدیل ویس به متن', 'متن ویس‌ها، فقط برای خود کاربر (Nest API)', 0, 'ios,android,windows'),
            ('tool_remove_bg', 'حذف پس‌زمینه‌ی عکس', 'برای عکس محصول‌ها (Nest API)', 0, 'ios,android,windows'),
            ('tool_upscale', 'افزایش کیفیت عکس', 'برای عکس محصول‌ها (Nest API)', 0, 'ios,android,windows'),
            ('tool_translate', 'ترجمه‌ی پیام', 'ترجمه‌ی پیام مشتری‌ها (Nest API)', 0, 'ios,android,windows')",
        "INSERT IGNORE INTO flags (k, v) VALUES ('nest_base', 'https://open.nestapi.ir')",
    ],
    // 10 — the assistant reads its answers aloud
    10 => [
        "INSERT IGNORE INTO features (k, name, description, enabled, platforms) VALUES
            ('tool_speak', 'صدای دستیار', 'دستیار جوابش رو بلند می‌خونه (Nest API)', 0, 'ios,android,windows')",
    ],
    // 11 — the assistant answers what its own rules don't know, through the model set for «assistant»
    11 => [
        "INSERT IGNORE INTO features (k, name, description, enabled, platforms) VALUES
            ('ai_assistant', 'دستیار هوشمند', 'وقتی دستیار سؤالی رو بلد نیست، از مدل هوش مصنوعیِ «دستیار» (بخش هوش مصنوعی) کمک می‌گیره', 0, 'ios,android,windows')",
        "INSERT IGNORE INTO flags (k, v) VALUES ('ai_assistant_daily', '150')",
    ],
    // 12 — the assistant's voice and ears through AI models («speak» / «voice» in the AI page)
    12 => [
        "INSERT IGNORE INTO ai_routes (feature) VALUES ('speak'), ('voice')",
        "INSERT IGNORE INTO flags (k, v) VALUES ('tts_voice', '')",
    ],
    // 13 — the assistant: listening through the server (to compare), and how long each answer took
    13 => [
        "INSERT IGNORE INTO features (k, name, description, enabled, platforms) VALUES
            ('asst_server_stt', 'دستیار: تشخیص گفتار با سرور', 'به‌جای تشخیص خود گوشی، صدا با مدل «ویس به متن (دستیار)» به متن می‌شه (آیفون فارسی رو خودش بلد نیست و همیشه با سرور می‌شنوه)', 0, 'android')",
        "UPDATE features SET description = 'دستیار جوابش رو بلند می‌خونه — با مدل «صدای دستیار» در بخش هوش مصنوعی (اگه نبود: Nest API)' WHERE k = 'tool_speak'",
        "UPDATE features SET description = 'ویس به متن — با مدل «ویس به متن (دستیار)» در بخش هوش مصنوعی (اگه نبود: Nest API)' WHERE k = 'tool_voice_text'",
        "CREATE TABLE IF NOT EXISTS assistant_turns (
            id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            user_id BIGINT UNSIGNED NOT NULL,
            platform VARCHAR(12) NOT NULL DEFAULT '',
            hear VARCHAR(10) NOT NULL DEFAULT '',
            answer VARCHAR(10) NOT NULL DEFAULT '',
            hear_ms INT NOT NULL DEFAULT 0,
            think_ms INT NOT NULL DEFAULT 0,
            voice_ms INT NOT NULL DEFAULT 0,
            total_ms INT NOT NULL DEFAULT 0,
            created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
            KEY (created_at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
    ],
    // 14 — the INZO chat (a picture and a button on the panel's messages, for a version and up) and INZO's stories
    14 => [
        "ALTER TABLE messages ADD COLUMN image VARCHAR(40) NULL",
        "ALTER TABLE messages ADD COLUMN button VARCHAR(40) NULL",
        "ALTER TABLE messages ADD COLUMN min_version VARCHAR(14) NULL",
        "ALTER TABLE messages ADD COLUMN push TINYINT NOT NULL DEFAULT 0",
        "CREATE TABLE IF NOT EXISTS stories (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            media VARCHAR(40) NOT NULL,
            caption VARCHAR(300) NULL,
            link VARCHAR(300) NULL,
            button VARCHAR(40) NULL,
            audience VARCHAR(20) NOT NULL DEFAULT 'all',
            user_id INT UNSIGNED NULL,
            user_ids TEXT NULL,
            min_version VARCHAR(14) NULL,
            starts_at DATETIME NOT NULL,
            ends_at DATETIME NULL,
            active TINYINT NOT NULL DEFAULT 1,
            created_by VARCHAR(80) NULL,
            created_at DATETIME NOT NULL,
            KEY active (active, starts_at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS story_seen (
            story_id INT UNSIGNED NOT NULL,
            user_id INT UNSIGNED NOT NULL,
            at DATETIME NOT NULL,
            clicked TINYINT NOT NULL DEFAULT 0,
            PRIMARY KEY (story_id, user_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
    ],
    // 15 — each phone number on at most N devices (3 by default, per account from the panel); a sign-in waiting for a device to be let go
    15 => [
        "ALTER TABLE users ADD COLUMN max_devices TINYINT UNSIGNED NULL",
        "CREATE TABLE IF NOT EXISTS login_pending (
            token_hash CHAR(64) NOT NULL PRIMARY KEY,
            user_id INT UNSIGNED NOT NULL,
            created_at DATETIME NOT NULL,
            expires_at DATETIME NOT NULL,
            platform VARCHAR(12) NULL,
            app_version VARCHAR(16) NULL,
            device_id CHAR(64) NULL,
            device_model VARCHAR(60) NULL,
            KEY user_id (user_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
    ],
    // 16 — sync between a shop's devices (sealed items), the account key, approving a new device
    16 => [
        "CREATE TABLE IF NOT EXISTS sync_items (
            user_id INT UNSIGNED NOT NULL,
            kind VARCHAR(16) NOT NULL,
            item_id VARCHAR(80) NOT NULL,
            rev BIGINT UNSIGNED NOT NULL,
            deleted TINYINT(1) NOT NULL DEFAULT 0,
            data MEDIUMTEXT NULL,
            device CHAR(16) NULL,
            updated_at DATETIME NOT NULL,
            PRIMARY KEY (user_id, kind, item_id),
            KEY user_rev (user_id, rev)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
        "CREATE TABLE IF NOT EXISTS sync_state (
            user_id INT UNSIGNED NOT NULL PRIMARY KEY,
            rev BIGINT UNSIGNED NOT NULL DEFAULT 0,
            key_check CHAR(64) NULL,
            key_escrow TEXT NULL,
            updated_at DATETIME NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
        "CREATE TABLE IF NOT EXISTS sync_pair (
            code_hash CHAR(64) NOT NULL PRIMARY KEY,
            user_id INT UNSIGNED NOT NULL,
            pub VARCHAR(64) NOT NULL,
            name VARCHAR(80) NULL,
            sealed TEXT NULL,
            expires_at DATETIME NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
    ],
    // 17 — "no profile picture" isn't an error (the person has none or hides it)
    17 => [
        "DELETE FROM crashes WHERE message LIKE '%profile photo: Zernio sends no picture%'",
    ],
    // 18 — privacy centre (sync switched off by the owner), AI spend cap per account
    18 => [
        "ALTER TABLE users ADD COLUMN sync_off TINYINT(1) NOT NULL DEFAULT 0",
        "ALTER TABLE users ADD COLUMN ai_cost_cap INT UNSIGNED NULL",
    ],
    // 19 — a shop's team: members invited by phone, each with a role, permissions and a device count
    19 => [
        "CREATE TABLE IF NOT EXISTS team_members (
            id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
            owner_id INT UNSIGNED NOT NULL,
            phone VARCHAR(20) NOT NULL,
            user_id INT UNSIGNED NULL,
            name VARCHAR(60) NOT NULL,
            role VARCHAR(12) NOT NULL,
            perms VARCHAR(300) NOT NULL DEFAULT '',
            max_devices TINYINT UNSIGNED NOT NULL DEFAULT 1,
            status VARCHAR(10) NOT NULL,
            created_at DATETIME NOT NULL,
            joined_at DATETIME NULL,
            last_seen DATETIME NULL,
            KEY owner_id (owner_id),
            KEY phone (phone),
            KEY user_id (user_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
    ],
    // a member asks to leave; the owner lets them go (nobody walks off with the shop on their own)
    20 => [
        "ALTER TABLE team_members ADD COLUMN leave_req DATETIME NULL",
        // one device of the shop does each hand-off step (an «answer soon» to the customer, taking a chat)
        "CREATE TABLE IF NOT EXISTS handoff_claims (
            owner_id INT UNSIGNED NOT NULL,
            k VARCHAR(160) NOT NULL,
            by_user INT UNSIGNED NOT NULL,
            at DATETIME NOT NULL,
            PRIMARY KEY (owner_id, k),
            KEY at (at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
    ],
    21 => [
        // ── end-to-end only: the server never keeps a shop's key ──
        "UPDATE sync_state SET key_escrow = NULL",
        "ALTER TABLE sync_pair ADD COLUMN by_user INT UNSIGNED NULL",
        "ALTER TABLE sync_pair ADD COLUMN created_at DATETIME NULL",
        // ── what the law asks us to keep, and for how long (never readable content) ──
        // a deleted item's sealed copy stays 15 days
        "ALTER TABLE sync_items ADD COLUMN del_at DATETIME NULL",
        // who changed what (no content), 6 months
        "CREATE TABLE IF NOT EXISTS sync_log (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
            user_id INT UNSIGNED NOT NULL,
            by_user INT UNSIGNED NOT NULL,
            device CHAR(16) NULL,
            kinds VARCHAR(200) NOT NULL,
            n INT UNSIGNED NOT NULL,
            dels INT UNSIGNED NOT NULL,
            at DATETIME NOT NULL,
            KEY user_at (user_id, at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
        // sign-ins with IP, 6 months
        "CREATE TABLE IF NOT EXISTS login_log (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
            user_id INT UNSIGNED NOT NULL,
            phone VARCHAR(20) NOT NULL,
            ip VARCHAR(45) NULL,
            platform VARCHAR(16) NULL,
            model VARCHAR(80) NULL,
            at DATETIME NOT NULL,
            KEY user_id (user_id),
            KEY at (at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
        // the team's actions on customer data and access, 6 months (the owner sees them)
        "CREATE TABLE IF NOT EXISTS team_audit (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
            owner_id INT UNSIGNED NOT NULL,
            by_user INT UNSIGNED NOT NULL,
            who VARCHAR(60) NOT NULL,
            action VARCHAR(24) NOT NULL,
            detail VARCHAR(200) NOT NULL DEFAULT '',
            at DATETIME NOT NULL,
            KEY owner_at (owner_id, at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
        // an account after deletion: its number kept 6 months; the panel can hold everything for a court order
        "ALTER TABLE users ADD COLUMN del_phone VARCHAR(20) NULL",
        "ALTER TABLE users ADD COLUMN legal_hold TINYINT(1) NOT NULL DEFAULT 0",
        "ALTER TABLE users ADD COLUMN sync_wipe_at DATETIME NULL",
    ],
    // the shop's own website and the orders placed on it
    22 => [
        "CREATE TABLE IF NOT EXISTS shops (
            owner_id INT UNSIGNED NOT NULL PRIMARY KEY,
            sub VARCHAR(40) NOT NULL,
            data MEDIUMTEXT NOT NULL,
            published TINYINT(1) NOT NULL DEFAULT 1,
            updated_at DATETIME NOT NULL,
            domain VARCHAR(100) NULL,
            UNIQUE KEY sub (sub),
            UNIQUE KEY domain (domain)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
        "CREATE TABLE IF NOT EXISTS shop_orders (
            id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
            owner_id INT UNSIGNED NOT NULL,
            code VARCHAR(12) NOT NULL,
            data TEXT NULL,
            receipt CHAR(64) NULL,
            ip VARCHAR(45) NULL,
            created_at DATETIME NOT NULL,
            fetched_at DATETIME NULL,
            KEY owner_new (owner_id, fetched_at),
            KEY created_at (created_at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
    ],
    // 0.44: the free personal tier counts ready replies (500 a month) and their packs
    23 => [
        "ALTER TABLE users ADD COLUMN reply_used INT NOT NULL DEFAULT 0",
        "ALTER TABLE users ADD COLUMN reply_extra INT NOT NULL DEFAULT 0",
    ],
    // 0.44: Instagram straight from Meta (Inzo's own Meta app) next to Zernio
    24 => [
        "ALTER TABLE social_accounts ADD COLUMN provider VARCHAR(8) NOT NULL DEFAULT 'zernio'",
        "ALTER TABLE social_accounts ADD COLUMN meta_token TEXT NULL",
        "ALTER TABLE social_accounts ADD COLUMN meta_mode VARCHAR(4) NULL",
        "ALTER TABLE social_accounts ADD COLUMN meta_page VARCHAR(40) NULL",
        "ALTER TABLE social_accounts ADD COLUMN meta_ids VARCHAR(200) NULL",
        // Graph's chat ids are longer than Zernio's
        "ALTER TABLE social_profiles MODIFY conv VARCHAR(191) NOT NULL",
        "CREATE TABLE IF NOT EXISTS meta_convs (
            user_id INT UNSIGNED NOT NULL, sender VARCHAR(80) NOT NULL, conv VARCHAR(191) NOT NULL,
            PRIMARY KEY (user_id, sender), KEY conv (user_id, conv)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
    ],
    // 0.45.3: Bale Pay next to ZarinPal
    25 => [
        "ALTER TABLE checkouts ADD COLUMN gateway VARCHAR(10) NULL",
    ],
    // 0.47: server backup of sync — every unlock of an account's key is written down
    26 => [
        "CREATE TABLE IF NOT EXISTS sync_key_log (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, user_id INT UNSIGNED NOT NULL, by_user INT UNSIGNED NULL,
            what VARCHAR(10) NOT NULL, device VARCHAR(60) NULL, ip VARCHAR(45) NULL, at DATETIME NOT NULL,
            KEY user_id (user_id, at), KEY at (at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
    ],
    // 0.47: panel — growth, release, voice & AI, money, stability (lib/ops.php, lib/admin_v5.php)
    27 => [
        // counts from the app (never message text): voice engine, model download, setup steps, feature use
        "CREATE TABLE IF NOT EXISTS app_events (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, user_id INT UNSIGNED NULL, dev CHAR(16) NULL,
            platform VARCHAR(10) NULL, version VARCHAR(16) NULL, model VARCHAR(60) NULL,
            n VARCHAR(16) NOT NULL, k VARCHAR(40) NOT NULL DEFAULT '', v VARCHAR(80) NOT NULL DEFAULT '', num INT NOT NULL DEFAULT 0,
            at DATETIME NOT NULL, KEY n_at (n, at), KEY user_n (user_id, n)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS nps (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, user_id INT UNSIGNED NOT NULL, score TINYINT NULL,
            comment VARCHAR(500) NULL, platform VARCHAR(10) NULL, version VARCHAR(16) NULL, at DATETIME NOT NULL,
            KEY user_id (user_id, at), KEY at (at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS whatsnew (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, version VARCHAR(16) NOT NULL, platforms VARCHAR(60) NOT NULL DEFAULT 'ios,android,windows',
            title VARCHAR(120) NOT NULL, body TEXT NOT NULL, active TINYINT NOT NULL DEFAULT 1, created_at DATETIME NOT NULL, KEY version (version)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS help_items (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, q VARCHAR(200) NOT NULL, a TEXT NOT NULL, sort INT NOT NULL DEFAULT 0,
            active TINYINT NOT NULL DEFAULT 1, updated_at DATETIME NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS recurring_costs (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, title VARCHAR(120) NOT NULL, category VARCHAR(60) NOT NULL,
            amount DECIMAL(14,2) NOT NULL, currency CHAR(3) NOT NULL DEFAULT 'IRT', every VARCHAR(5) NOT NULL DEFAULT 'month',
            next_at DATE NOT NULL, active TINYINT NOT NULL DEFAULT 1, note VARCHAR(300) NOT NULL DEFAULT '', created_at DATETIME NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS tax_invoices (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, checkout_token VARCHAR(64) NOT NULL, user_id INT UNSIGNED NOT NULL,
            amount INT NOT NULL, vat INT NOT NULL DEFAULT 0, status VARCHAR(10) NOT NULL DEFAULT 'ready', tax_id VARCHAR(40) NULL,
            buyer_name VARCHAR(120) NULL, buyer_code VARCHAR(20) NULL, note VARCHAR(300) NULL,
            created_at DATETIME NOT NULL, sent_at DATETIME NULL, UNIQUE KEY checkout_token (checkout_token)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS store_reviews (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, store VARCHAR(12) NOT NULL, author VARCHAR(80) NOT NULL DEFAULT '',
            rating TINYINT NULL, body TEXT NOT NULL, reply TEXT NULL, at DATETIME NOT NULL, replied_at DATETIME NULL, created_at DATETIME NOT NULL,
            KEY at (at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS uptime_log (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, target VARCHAR(30) NOT NULL, ok TINYINT NOT NULL, ms INT NOT NULL DEFAULT 0,
            note VARCHAR(200) NULL, at DATETIME NOT NULL, KEY target (target, at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS sms_log (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, phone VARCHAR(20) NOT NULL, ok TINYINT NOT NULL DEFAULT 1, at DATETIME NOT NULL,
            KEY phone (phone), KEY at (at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "ALTER TABLE features ADD COLUMN percent TINYINT NOT NULL DEFAULT 100",
        "ALTER TABLE shops ADD COLUMN taken_down TINYINT NOT NULL DEFAULT 0",
        "ALTER TABLE shops ADD COLUMN takedown_reason VARCHAR(200) NULL",
        "ALTER TABLE shops ADD COLUMN domain_added TINYINT NOT NULL DEFAULT 0",
        "ALTER TABLE social_accounts ADD COLUMN last_error VARCHAR(300) NULL",
        "ALTER TABLE social_accounts ADD COLUMN last_error_at DATETIME NULL",
        "ALTER TABLE social_accounts ADD COLUMN reconnect_at DATETIME NULL",
    ],
    // 0.48: a refund gives back exactly what was there before the purchase (gift / trial days)
    28 => [
        "ALTER TABLE checkouts ADD COLUMN prev_plan VARCHAR(20) NULL",
        "ALTER TABLE checkouts ADD COLUMN prev_ends DATETIME NULL",
    ],
    // 0.49: Inzo to Inzo — shops talking to shops (lib/net.php). Message text is locked on the phone.
    29 => [
        "CREATE TABLE IF NOT EXISTS net_profiles (
            user_id INT UNSIGNED NOT NULL PRIMARY KEY, handle VARCHAR(30) NOT NULL, title VARCHAR(80) NOT NULL,
            bio VARCHAR(300) NULL, listed TINYINT NOT NULL DEFAULT 0, kind VARCHAR(10) NOT NULL DEFAULT 'shop', city VARCHAR(40) NULL,
            created_at DATETIME NOT NULL, updated_at DATETIME NOT NULL,
            UNIQUE KEY handle (handle), KEY listed (listed, updated_at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS net_links (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, a_id INT UNSIGNED NOT NULL, b_id INT UNSIGNED NOT NULL, from_id INT UNSIGNED NOT NULL,
            status VARCHAR(10) NOT NULL, chat_key TEXT NOT NULL, note VARCHAR(200) NULL, blocked_by INT UNSIGNED NULL,
            created_at DATETIME NOT NULL, answered_at DATETIME NULL, last_at DATETIME NOT NULL,
            UNIQUE KEY pair (a_id, b_id), KEY b_id (b_id), KEY status (status)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS net_messages (
            id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, link_id INT UNSIGNED NOT NULL, sender_id INT UNSIGNED NOT NULL,
            kind VARCHAR(10) NOT NULL, body MEDIUMTEXT NOT NULL, media VARCHAR(40) NULL, cid VARCHAR(40) NULL,
            deleted TINYINT NOT NULL DEFAULT 0, deleted_at DATETIME NULL, created_at DATETIME NOT NULL,
            KEY link (link_id, id), KEY created_at (created_at), KEY cid (link_id, sender_id, cid)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS net_reads (
            link_id INT UNSIGNED NOT NULL, user_id INT UNSIGNED NOT NULL, last_read BIGINT UNSIGNED NOT NULL DEFAULT 0,
            PRIMARY KEY (link_id, user_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS net_media (
            id VARCHAR(40) NOT NULL PRIMARY KEY, link_id INT UNSIGNED NOT NULL, owner_id INT UNSIGNED NOT NULL, size INT UNSIGNED NOT NULL,
            created_at DATETIME NOT NULL, KEY link_id (link_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS net_reports (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, message_id BIGINT UNSIGNED NOT NULL, link_id INT UNSIGNED NOT NULL,
            reporter_id INT UNSIGNED NOT NULL, reported_id INT UNSIGNED NOT NULL, reason VARCHAR(12) NOT NULL, note VARCHAR(500) NULL,
            text MEDIUMTEXT NULL, verified TINYINT NOT NULL DEFAULT 0, context MEDIUMTEXT NULL,
            status VARCHAR(12) NOT NULL DEFAULT 'open', decision_note VARCHAR(500) NULL, decided_by VARCHAR(80) NULL, decided_at DATETIME NULL,
            created_at DATETIME NOT NULL, KEY status (status, created_at), KEY reported_id (reported_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS net_adopt (
            link_id INT UNSIGNED NOT NULL, product VARCHAR(64) NOT NULL, adopter_id INT UNSIGNED NOT NULL, created_at DATETIME NOT NULL,
            PRIMARY KEY (link_id, product, adopter_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "ALTER TABLE users ADD COLUMN net_limited_until DATETIME NULL",
        "ALTER TABLE users ADD COLUMN net_banned TINYINT NOT NULL DEFAULT 0",
        "ALTER TABLE users ADD COLUMN net_warned INT NOT NULL DEFAULT 0",
    ],
    // 0.50: personal ⇄ business — the business waits seven days, paid days are frozen (lib/mode.php)
    30 => [
        "ALTER TABLE users ADD COLUMN biz_off_at DATETIME NULL",
        "ALTER TABLE users ADD COLUMN biz_erased_at DATETIME NULL",
        "ALTER TABLE users ADD COLUMN frozen_secs INT NULL",
        "ALTER TABLE users ADD COLUMN frozen_plan VARCHAR(20) NULL",
    ],
    // 0.51: the shop website's own plan; card-to-card with a receipt; Inzo's Telegram bot for users
    31 => [
        "ALTER TABLE users ADD COLUMN site_ends DATETIME NULL",
        // shops already online keep their site at least as long as their subscription, and 30 days more
        "UPDATE users u JOIN shops s ON s.owner_id = u.id SET u.site_ends = GREATEST(u.sub_ends, NOW()) + INTERVAL 30 DAY WHERE u.site_ends IS NULL",
        "ALTER TABLE checkouts MODIFY status VARCHAR(12) NOT NULL DEFAULT 'pending'",
        "CREATE TABLE IF NOT EXISTS c2c_receipts (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, token VARCHAR(64) NOT NULL, user_id INT UNSIGNED NOT NULL, amount INT NOT NULL,
            last4 VARCHAR(4) NULL, paid_time VARCHAR(20) NULL, file VARCHAR(80) NULL, status VARCHAR(10) NOT NULL DEFAULT 'open',
            reason VARCHAR(300) NULL, decided_by VARCHAR(80) NULL, decided_at DATETIME NULL, created_at DATETIME NOT NULL,
            KEY status (status, created_at), KEY token (token), KEY user_id (user_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS tg_links (
            user_id INT UNSIGNED NOT NULL PRIMARY KEY, chat_id BIGINT NOT NULL, tg_user_id BIGINT NOT NULL, username VARCHAR(64) NULL,
            state VARCHAR(20) NULL, blocked TINYINT NOT NULL DEFAULT 0, linked_at DATETIME NOT NULL, last_at DATETIME NOT NULL,
            UNIQUE KEY chat_id (chat_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS tg_link_codes (
            code_hash CHAR(64) NOT NULL PRIMARY KEY, user_id INT UNSIGNED NOT NULL, expires_at DATETIME NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS bot_broadcasts (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, text TEXT NOT NULL, button VARCHAR(40) NULL, url VARCHAR(300) NULL, filters TEXT NULL,
            total INT NOT NULL DEFAULT 0, sent INT NOT NULL DEFAULT 0, failed INT NOT NULL DEFAULT 0, status VARCHAR(10) NOT NULL DEFAULT 'sending',
            created_by VARCHAR(80) NULL, created_at DATETIME NOT NULL, done_at DATETIME NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS bot_queue (
            broadcast_id INT UNSIGNED NOT NULL, user_id INT UNSIGNED NOT NULL, chat_id BIGINT NOT NULL, status VARCHAR(8) NOT NULL DEFAULT 'wait',
            PRIMARY KEY (broadcast_id, user_id), KEY wait (status, broadcast_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
    ],
    // 0.53: AI is metered by tokens (2,500 tokens = one «message» unit); what a call used
    // above or below one unit carries over here
    32 => [
        "ALTER TABLE users ADD ai_tok_carry INT NOT NULL DEFAULT 0",
    ],
    // 0.54: Instagram ice breakers (questions shown before the first message) and their answers
    33 => [
        "ALTER TABLE social_settings ADD icebreakers TEXT NULL",
    ],
    // 0.65: what the voice assistant didn't get (only from phones that agreed): the heard
    // sentence, the fix, the screen's button names — no audio, no chats
    34 => [
        "CREATE TABLE IF NOT EXISTS asst_misses (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, user_id INT UNSIGNED NULL, platform VARCHAR(12) NULL, version VARCHAR(16) NULL,
            kind VARCHAR(8) NOT NULL, lang VARCHAR(2) NOT NULL DEFAULT 'fa', heard VARCHAR(200) NOT NULL, fixed VARCHAR(200) NULL,
            labels TEXT NULL, done TINYINT NOT NULL DEFAULT 0, at DATETIME NOT NULL, KEY at (at), KEY heard (heard(60))
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
    ],
    // 0.73: shops' websites — the order's state for the customer's tracking page, and «گزارش تخلف»
    35 => [
        "ALTER TABLE shop_orders ADD status VARCHAR(12) NULL",
        "ALTER TABLE shop_orders ADD track VARCHAR(40) NULL",
        "ALTER TABLE shop_orders ADD status_at DATETIME NULL",
        "ALTER TABLE shop_orders ADD who CHAR(64) NULL",
        "CREATE TABLE IF NOT EXISTS shop_reports (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, owner_id INT UNSIGNED NOT NULL, kind VARCHAR(8) NOT NULL,
            text VARCHAR(600) NULL, contact VARCHAR(80) NULL, ip VARCHAR(45) NULL, done TINYINT NOT NULL DEFAULT 0, at DATETIME NOT NULL,
            KEY owner (owner_id, done), KEY ip (ip, at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
    ],
    // 0.73 (T7): the smart seller on Instagram while the phone is away — the phone's pack
    // (products, prices, stock, couriers, facts) and a short history per chat
    36 => [
        "CREATE TABLE IF NOT EXISTS seller_packs (
            user_id INT UNSIGNED NOT NULL PRIMARY KEY, data MEDIUMTEXT NOT NULL, updated_at DATETIME NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
        "CREATE TABLE IF NOT EXISTS seller_chats (
            user_id INT UNSIGNED NOT NULL, conv VARCHAR(120) NOT NULL, customer VARCHAR(80) NOT NULL DEFAULT '', hist TEXT NULL,
            seller_at DATETIME NULL, told_at DATETIME NULL, last_bot TEXT NULL, handed TINYINT NOT NULL DEFAULT 0, at DATETIME NOT NULL,
            PRIMARY KEY (user_id, conv), KEY at (at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
    ],
    // 0.74 (W1): the smart seller's queue (answered by seller-cron.php every minute)
    37 => [
        "CREATE TABLE IF NOT EXISTS seller_queue (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, user_id INT UNSIGNED NOT NULL, acc_id INT UNSIGNED NOT NULL, conv VARCHAR(120) NOT NULL,
            customer VARCHAR(80) NOT NULL DEFAULT '', is_out TINYINT NOT NULL DEFAULT 0, text TEXT NULL, at DATETIME NOT NULL, KEY at (at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
    ],
    // 19-12: smart DM for the next post / reel (bound when it comes out)
    38 => [
        "CREATE TABLE IF NOT EXISTS social_next_rules (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, user_id INT UNSIGNED NOT NULL, kind VARCHAR(8) NOT NULL DEFAULT 'any',
            body MEDIUMTEXT NOT NULL, known MEDIUMTEXT NULL, created_at DATETIME NOT NULL,
            bound_zid VARCHAR(64) NULL, bound_post VARCHAR(64) NULL, bound_at DATETIME NULL, KEY user_id (user_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
    ],
    // 19-12 (C25/C27): the phone says when IT is answering (heartbeat); who owns each chat
    39 => [
        "ALTER TABLE seller_packs ADD COLUMN live_at DATETIME NULL",
        "ALTER TABLE seller_chats ADD COLUMN owner VARCHAR(4) NULL",
        "ALTER TABLE seller_chats ADD COLUMN why VARCHAR(40) NULL",
        // C28: the approving device shows the same code the new device shows
        "ALTER TABLE sync_pair ADD COLUMN code VARCHAR(8) NULL",
    ],
    // 22-12: AU10 «this chat began with our smart DM» is kept (it used to be read from the last 14
    // messages); C43 how long each answer of the smart seller took, step by step
    40 => [
        "ALTER TABLE seller_chats ADD COLUMN from_dm TINYINT NULL",
        "CREATE TABLE IF NOT EXISTS seller_log (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, user_id INT UNSIGNED NOT NULL, src VARCHAR(6) NOT NULL, wait_ms INT NOT NULL DEFAULT 0,
            ai_ms INT NOT NULL DEFAULT 0, total_ms INT NOT NULL DEFAULT 0, sent TINYINT NOT NULL DEFAULT 0, why VARCHAR(40) NULL, at DATETIME NOT NULL,
            KEY at (at), KEY user_id (user_id, at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
    ],
    // 23-12 security: counters that a burst of requests can't slip past; new team permissions
    // (whoever had «settings» could already publish and make automations: they keep both)
    41 => [
        "CREATE TABLE IF NOT EXISTS rate_hits (
            k VARCHAR(100) CHARACTER SET ascii COLLATE ascii_bin NOT NULL, slot INT UNSIGNED NOT NULL, n INT UNSIGNED NOT NULL DEFAULT 0, at DATETIME NOT NULL,
            PRIMARY KEY (k, slot), KEY at (at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
        // chats we've seen and whose they are (one shop's chat never opens in another)
        "CREATE TABLE IF NOT EXISTS social_convs (
            platform VARCHAR(16) NOT NULL, conv VARCHAR(191) CHARACTER SET utf8mb4 COLLATE utf8mb4_bin NOT NULL, user_id INT UNSIGNED NOT NULL,
            PRIMARY KEY (platform, conv), KEY user_id (user_id, platform)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
        // a page that came back from Instagram and waits for «yes, to this account» (sealed)
        "ALTER TABLE social_states ADD COLUMN pending TEXT NULL",
        "UPDATE team_members SET perms = CONCAT(perms, ',publish,automation') WHERE FIND_IN_SET('settings', perms) > 0 AND FIND_IN_SET('publish', perms) = 0",
    ],
    // 23-12 (S33): «the shop took over» was set just by typing once, for good: those start again
    42 => [
        "UPDATE seller_chats SET owner = NULL WHERE owner = 'me'",
    ],
    43 => [
        // 0.85: how far a sale is, chat by chat; its details sealed
        "CREATE TABLE IF NOT EXISTS seller_sales (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, user_id INT UNSIGNED NOT NULL, conv VARCHAR(120) CHARACTER SET utf8mb4 COLLATE utf8mb4_bin NOT NULL,
            customer VARCHAR(80) NOT NULL DEFAULT '', stage VARCHAR(10) NOT NULL, data MEDIUMTEXT NOT NULL, sid VARCHAR(32) NOT NULL, imported TINYINT NOT NULL DEFAULT 0,
            nudged TINYINT NOT NULL DEFAULT 0, at DATETIME NOT NULL, updated_at DATETIME NOT NULL,
            UNIQUE KEY chat (user_id, conv), KEY stage (stage, updated_at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
    ],    // 0.86 (24-12): what the seller remembers of a customer, and a picture / voice waiting to be understood (both sealed)
    44 => [
        'ALTER TABLE seller_chats ADD COLUMN mem TEXT NULL',
        'ALTER TABLE seller_chats ADD COLUMN media TEXT NULL',
        'ALTER TABLE seller_packs MODIFY data MEDIUMTEXT NOT NULL',
        'ALTER TABLE social_next_rules ADD COLUMN from_at DATETIME NULL',
        // a shop's own online gateway (its merchant code sealed) and the payment of a site order
        "CREATE TABLE IF NOT EXISTS shop_gates (
            owner_id INT UNSIGNED PRIMARY KEY, gate VARCHAR(12) NOT NULL, merchant TEXT NOT NULL, tail VARCHAR(8) NOT NULL DEFAULT '',
            is_on TINYINT NOT NULL DEFAULT 1, updated_at DATETIME NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
        'ALTER TABLE shop_orders ADD COLUMN pay_state VARCHAR(8) NULL',
        'ALTER TABLE shop_orders ADD COLUMN pay_gate VARCHAR(12) NULL',
        'ALTER TABLE shop_orders ADD COLUMN pay_track VARCHAR(80) NULL',
    ],
    // 0.87 (26-12): the website's plan is managed; cards in photos, voices and pieces
    45 => [
        'ALTER TABLE checkouts ADD COLUMN prev_site DATETIME NULL',
        // the day a site's time ran out: it's kept 30 days from then, whatever happened before
        'ALTER TABLE shops ADD COLUMN closed_at DATETIME NULL',
        // whoever bought a subscription during the trial lost the website's free days: given back
        "UPDATE users u JOIN (SELECT user_id, MAX(prev_ends) e FROM checkouts WHERE status = 'paid' AND prev_plan = 'trial' GROUP BY user_id) c ON c.user_id = u.id
            SET u.site_ends = c.e WHERE u.site_ends IS NULL AND u.plan_id <> 'trial'",
        "CREATE TABLE IF NOT EXISTS site_days (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, user_id INT UNSIGNED NOT NULL, days INT NOT NULL, reason VARCHAR(200) NOT NULL,
            by_admin VARCHAR(80) NOT NULL, until DATETIME NOT NULL, at DATETIME NOT NULL, KEY user (user_id, id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
        // a photo / voice / video of a member that seems to carry a card number, waiting for the owner
        "CREATE TABLE IF NOT EXISTS team_holds (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, owner_id INT UNSIGNED NOT NULL, member_id INT UNSIGNED NOT NULL, mid VARCHAR(60) NOT NULL,
            kind VARCHAR(10) NOT NULL, tail VARCHAR(40) NOT NULL DEFAULT '', customer VARCHAR(80) NOT NULL DEFAULT '', seen TEXT NULL, pic MEDIUMTEXT NULL,
            state VARCHAR(5) NOT NULL DEFAULT 'wait', at DATETIME NOT NULL, done_at DATETIME NULL,
            UNIQUE KEY msg (member_id, mid), KEY owner (owner_id, state, id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
        // the digits a member wrote in one chat in the last hour (sealed): a card in pieces is still a card
        "CREATE TABLE IF NOT EXISTS team_digits (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, owner_id INT UNSIGNED NOT NULL, conv VARCHAR(140) CHARACTER SET utf8mb4 COLLATE utf8mb4_bin NOT NULL,
            digits TEXT NOT NULL, at DATETIME NOT NULL, KEY chat (owner_id, conv, id), KEY at (at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
    ],
    // 0.88.2 (27-12): personal mode pauses the shop's smart DMs and starter questions at Instagram too
    46 => [
        'ALTER TABLE users ADD COLUMN biz_paused TEXT NULL',
        'ALTER TABLE users ADD COLUMN biz_sync TINYINT NOT NULL DEFAULT 0',
        // whoever is personal already: once, by the cron
        "UPDATE users SET biz_sync = 1 WHERE mode = 'personal' AND id IN (SELECT user_id FROM social_accounts WHERE platform = 'instagram' AND status = 'active')",
    ],
    // 0.89 (29-12): the product a smart DM's card shows
    47 => [
        'ALTER TABLE social_automation_meta ADD COLUMN pid VARCHAR(60) NULL',
    ],
];

function ensure_schema(): void
{
    $cur = (int)flag('schema_version', '1');
    foreach (SCHEMA_STEPS as $ver => $sqls) {
        if ($ver <= $cur) continue;
        foreach ($sqls as $sql) {
            try {
                db()->exec($sql);
            } catch (Throwable $e) {
                // "duplicate column" means this part already ran; anything else is a real problem
                if (!str_contains($e->getMessage(), 'Duplicate column')) throw $e;
            }
        }
        set_flag('schema_version', (string)$ver);
    }
}

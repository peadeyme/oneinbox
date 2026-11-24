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

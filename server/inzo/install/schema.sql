-- Inzo server tables. Import once in phpMyAdmin (select the database › Import).

CREATE TABLE IF NOT EXISTS users (
  id             INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  phone          VARCHAR(11)  NOT NULL,
  created_at     DATETIME     NOT NULL,
  plan_id        VARCHAR(16)  NOT NULL DEFAULT 'trial',
  sub_started    DATETIME     NOT NULL,
  sub_ends       DATETIME     NOT NULL,
  ai_used        INT          NOT NULL DEFAULT 0,
  ai_month_start DATETIME     NOT NULL,
  ai_extra       INT          NOT NULL DEFAULT 0,
  mode           VARCHAR(10)  NOT NULL DEFAULT 'business',
  note           VARCHAR(500) NULL,
  last_seen      DATETIME     NULL,
  deleted_at     DATETIME     NULL,
  UNIQUE KEY phone (phone),
  KEY sub_ends (sub_ends)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS login_codes (
  id         INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  phone      VARCHAR(11)  NOT NULL,
  code_hash  CHAR(64)     NOT NULL,
  code_hint  VARCHAR(8)   NULL,          -- only kept in 'log' SMS mode, for testing
  created_at DATETIME     NOT NULL,
  expires_at DATETIME     NOT NULL,
  attempts   TINYINT      NOT NULL DEFAULT 0,
  used       TINYINT      NOT NULL DEFAULT 0,
  ip         VARCHAR(45)  NULL,
  KEY phone (phone, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS sessions (
  token_hash CHAR(64)     NOT NULL PRIMARY KEY,
  user_id    INT UNSIGNED NOT NULL,
  created_at DATETIME     NOT NULL,
  last_seen  DATETIME     NOT NULL,
  ip         VARCHAR(45)  NULL,
  KEY user_id (user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS checkouts (
  token      VARCHAR(64)  NOT NULL PRIMARY KEY,
  user_id    INT UNSIGNED NOT NULL,
  item       VARCHAR(16)  NOT NULL,
  amount     INT          NOT NULL,      -- toman
  status     VARCHAR(10)  NOT NULL DEFAULT 'pending',   -- pending | paid | failed
  authority  VARCHAR(64)  NULL,
  ref_id     VARCHAR(64)  NULL,
  created_at DATETIME     NOT NULL,
  paid_at    DATETIME     NULL,
  KEY user_id (user_id),
  KEY status (status, paid_at),
  KEY authority (authority)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS flags (
  k VARCHAR(40)  NOT NULL PRIMARY KEY,
  v VARCHAR(500) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS admin_log (
  id         INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  at         DATETIME     NOT NULL,
  action     VARCHAR(200) NOT NULL,
  user_id    INT UNSIGNED NULL,
  ip         VARCHAR(45)  NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT IGNORE INTO flags (k, v) VALUES
  ('review_demo', '1'),
  ('min_version', '0.20'),
  ('notice', ''),
  ('signups_open', '1');

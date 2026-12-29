<?php
declare(strict_types=1);

function db(): PDO
{
    static $pdo = null;
    if ($pdo) return $pdo;
    $dsn = getenv('INZO_TEST_DSN') ?: sprintf('mysql:host=%s;dbname=%s;charset=utf8mb4', cfg('db_host'), cfg('db_name'));
    $pdo = new PDO($dsn, (string)cfg('db_user'), (string)cfg('db_pass'), [
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        PDO::ATTR_EMULATE_PREPARES => false,
    ]);
    // the database's NOW() in the same time zone as PHP's (Tehran): times saved
    // with NOW() and with now() then agree, and "x hours ago" is right
    if ($pdo->getAttribute(PDO::ATTR_DRIVER_NAME) === 'mysql') {
        try {
            $pdo->exec("SET time_zone = '" . date('P') . "'");
        } catch (Throwable $e) {
        }
    }
    return $pdo;
}

function q(string $sql, array $args = []): PDOStatement
{
    $st = db()->prepare($sql);
    $st->execute($args);
    return $st;
}

function row(string $sql, array $args = []): ?array
{
    $r = q($sql, $args)->fetch();
    return $r === false ? null : $r;
}

function val(string $sql, array $args = [])
{
    $v = q($sql, $args)->fetchColumn();
    return $v === false ? null : $v;
}

function flag(string $key, string $default = ''): string
{
    try {
        $v = val('SELECT v FROM flags WHERE k = ?', [$key]);
        return $v === null ? $default : (string)$v;
    } catch (Throwable $e) {
        return $default;
    }
}

function set_flag(string $key, string $value): void
{
    q('INSERT INTO flags (k, v) VALUES (?, ?) ON DUPLICATE KEY UPDATE v = VALUES(v)', [$key, $value]);
}

// ───────────── TinyASR: the small on-phone speech model (v76) ─────────────

/** Its two files in api/stt/, beside Shenava's. */
const TINY_ASR_FILES = ['tiny-fa.tzf', 'tiny-vad.onnx'];

/** What phones are told: version, sizes, and the panel's switch (off = every phone goes back to Shenava). Null = not here. */
function tiny_asr_config(): ?array
{
    $sizes = [];
    foreach (TINY_ASR_FILES as $f) {
        $p = __DIR__ . '/../api/stt/' . $f;
        if (!is_file($p)) return null;
        $sizes[$f] = (int)filesize($p);
    }
    return ['on' => flag('tiny_asr', '1') === '1', 'v' => max(1, (int)flag('tiny_ver', '1')), 'sizes' => $sizes];
}

// ───────────── the assistant's voice on the phone (v74) ─────────────

/** Its three files, beside Shenava's in api/stt/ (made by tools/voice/export_models.py). */
const ASST_VOICE_FILES = ['inzo-voice.onnx', 'inzo-voice.txt', 'inzo-g2p.bin'];

function asst_voice_missing(): array
{
    return array_values(array_filter(ASST_VOICE_FILES, fn($f) => !is_file(__DIR__ . '/../api/stt/' . $f)));
}

/** What phones are told: which version is here, how big each file is (a cut one is never used), and words read wrong. Null = not here. */
function asst_voice_config(): ?array
{
    if (asst_voice_missing()) return null;
    $sizes = [];
    foreach (ASST_VOICE_FILES as $f) $sizes[$f] = (int)filesize(__DIR__ . '/../api/stt/' . $f);
    return ['v' => max(1, (int)flag('voice_ver', '1')), 'sizes' => $sizes, 'fixes' => json_decode(flag('voice_fixes', '[]'), true) ?: []];
}

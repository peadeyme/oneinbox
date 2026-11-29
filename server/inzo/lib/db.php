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

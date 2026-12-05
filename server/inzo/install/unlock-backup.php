<?php
declare(strict_types=1);

/*
 * Opens a backup that the server sent to the report bot (*.sql.gz.locked).
 *   php unlock-backup.php inzo-20261205-030012.sql.gz.locked KEY > inzo.sql.gz
 * KEY: the 64-character backup key (panel › پایداری و امنیت › «نمایش کلیدها»).
 * Then: gunzip inzo.sql.gz and import inzo.sql in phpMyAdmin (or: mysql DB < inzo.sql).
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit;
}
[$_, $file, $hex] = $argv + [null, null, null];
if (!$file || !$hex || !preg_match('/^[0-9a-f]{64}$/i', $hex)) {
    fwrite(STDERR, "usage: php unlock-backup.php FILE.locked KEY64HEX > out.sql.gz\n");
    exit(2);
}
$key = hex2bin($hex);
$in = fopen($file, 'rb');
if (!$in || fread($in, 7) !== 'INZOBK1') {
    fwrite(STDERR, "not an Inzo locked backup\n");
    exit(1);
}
$out = fopen('php://stdout', 'wb');
while (!feof($in)) {
    $h = fread($in, 4);
    if ($h === '' || $h === false) break;
    $len = unpack('N', $h)[1];
    $iv = fread($in, 12);
    $tag = fread($in, 16);
    $c = fread($in, $len);
    $p = openssl_decrypt($c, 'aes-256-gcm', $key, OPENSSL_RAW_DATA, $iv, $tag);
    if ($p === false) {
        fwrite(STDERR, "wrong key or damaged file\n");
        exit(1);
    }
    fwrite($out, $p);
}

<?php
declare(strict_types=1);

/* Encrypts secrets (AI keys) before they go into the database. */

function secret_key(): string
{
    $k = (string)cfg('app_key', '');
    if ($k === '') $k = cfg('db_name') . '|' . cfg('db_pass') . '|inzo';
    return hash('sha256', $k, true);
}

function encrypt_secret(string $plain): string
{
    $iv = random_bytes(12);
    $tag = '';
    $c = openssl_encrypt($plain, 'aes-256-gcm', secret_key(), OPENSSL_RAW_DATA, $iv, $tag);
    return base64_encode($iv . $tag . $c);
}

function decrypt_secret(?string $enc): ?string
{
    if (!$enc) return null;
    $raw = base64_decode($enc, true);
    if ($raw === false || strlen($raw) < 29) return null;
    $p = openssl_decrypt(substr($raw, 28), 'aes-256-gcm', secret_key(), OPENSSL_RAW_DATA, substr($raw, 0, 12), substr($raw, 12, 16));
    return $p === false ? null : $p;
}

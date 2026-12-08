<?php
declare(strict_types=1);

/*
 * Inzo's Telegram bot for users (@inzochatbot) — 0.51.
 * Signs in by the person's own number (Telegram's «share contact»), or by a one-time link from the app.
 * Shows the subscription, sends the website's login codes, renewal reminders, app updates and support.
 * It never sells anything: Telegram's rules let bots sell digital things only for Stars, so buying
 * stays on the website (pay.inzochat.ir) and the bot only names the site, without a payment link.
 * The admins' report bot (report_*) is a different bot and never talks to users.
 */

function tg_ready(): bool
{
    return (string)cfg('user_bot_token', '') !== '';
}

function tg_username(): string
{
    return ltrim((string)cfg('user_bot_username', 'inzochatbot'), '@');
}

/** The secret Telegram sends back with every update (set with setWebhook). */
function tg_secret(): string
{
    return substr(hash_hmac('sha256', 'inzo-tg-hook', (string)cfg('user_bot_token', '')), 0, 48);
}

/** Calls the Bot API; returns [ok, result|description, error_code]. */
function tg_call(string $method, array $params = []): array
{
    if (!tg_ready()) return [false, 'no_bot', 0];
    try {
        [$st, $b] = http_json('POST', rtrim((string)cfg('tg_api_base', 'https://api.telegram.org'), '/') . '/bot' . cfg('user_bot_token') . '/' . $method, $params);
        if (!empty($b['ok'])) return [true, $b['result'] ?? null, 200];
        return [false, (string)($b['description'] ?? 'error'), (int)($b['error_code'] ?? $st)];
    } catch (Throwable $e) {
        return [false, $e->getMessage(), 0];
    }
}

/** The main menu keyboard (for a linked account). */
function tg_menu(): array
{
    return ['keyboard' => [[['text' => '📊 وضعیت اشتراک'], ['text' => '📲 دانلود اپ']], [['text' => '💬 پشتیبانی']]], 'resize_keyboard' => true, 'is_persistent' => true];
}

function tg_send(int $chat, string $text, ?array $markup = null): array
{
    $p = ['chat_id' => $chat, 'text' => $text, 'disable_web_page_preview' => true];
    if ($markup) $p['reply_markup'] = $markup;
    return tg_call('sendMessage', $p);
}

/** A message to an Inzo account's linked chat. Returns 'sent', 'none' (no link) or 'failed'. */
function tg_send_user(int $uid, string $text, ?array $markup = null): string
{
    if (!tg_ready()) return 'none';
    $l = row('SELECT * FROM tg_links WHERE user_id = ? AND blocked = 0', [$uid]);
    if (!$l) return 'none';
    [$ok, , $code] = tg_send((int)$l['chat_id'], $text, $markup);
    if (!$ok && $code === 403) q('UPDATE tg_links SET blocked = 1 WHERE user_id = ?', [$uid]); // they blocked the bot
    return $ok ? 'sent' : 'failed';
}

function tg_linked(int $uid): bool
{
    return (bool)val('SELECT 1 FROM tg_links WHERE user_id = ? AND blocked = 0', [$uid]);
}

/** A one-time link from the app: t.me/inzochatbot?start=L<code> (30 minutes). */
function tg_link_url(int $uid): string
{
    $code = rtrim(strtr(base64_encode(random_bytes(18)), '+/', '-_'), '=');
    q('DELETE FROM tg_link_codes WHERE expires_at < ? OR user_id = ?', [now(), $uid]);
    q('INSERT INTO tg_link_codes (code_hash, user_id, expires_at) VALUES (?, ?, ?)', [hash('sha256', $code), $uid, date('Y-m-d H:i:s', time() + 1800)]);
    return 'https://t.me/' . tg_username() . '?start=L' . $code;
}

/** +98 912… / 98912… / 0912… → 0912… */
function tg_phone(string $p): ?string
{
    $d = preg_replace('/\D/', '', $p);
    if (str_starts_with($d, '0098')) $d = substr($d, 4);
    if (str_starts_with($d, '98') && strlen($d) === 12) $d = substr($d, 2);
    if (strlen($d) === 10 && $d[0] === '9') $d = '0' . $d;
    return preg_match('/^09\d{9}$/', $d) ? $d : null;
}

function tg_link_account(int $uid, array $from, int $chat): void
{
    // one chat ↔ one account: the chat leaves any account it was on, the account any older chat
    q('DELETE FROM tg_links WHERE chat_id = ? OR user_id = ?', [$chat, $uid]);
    q('INSERT INTO tg_links (user_id, chat_id, tg_user_id, username, linked_at, last_at) VALUES (?, ?, ?, ?, ?, ?)',
        [$uid, $chat, (int)($from['id'] ?? 0), isset($from['username']) ? mb_substr((string)$from['username'], 0, 64) : null, now(), now()]);
}

function tg_days_left(?string $end): int
{
    return $end ? max(0, (int)ceil((strtotime($end) - time()) / 86400)) : 0;
}

/** «وضعیت اشتراک» */
function tg_status_text(array $u): string
{
    $lines = ['📊 حساب اینزو: ' . fa_digits(mask_phone_tg((string)$u['phone']))];
    if (($u['mode'] ?? '') === 'personal' && !sub_active($u)) {
        $lines[] = 'حالت شخصی (رایگان)';
        if (!empty($u['frozen_secs'])) $lines[] = '⏸ ' . fa_digits((string)(int)ceil((int)$u['frozen_secs'] / 86400)) . ' روز اشتراک فریز شده؛ با برگشتن به کسب‌وکار ادامه پیدا می‌کنه.';
    } elseif (sub_active($u)) {
        $lines[] = ($u['plan_id'] === 'trial' ? '🎁 دوره‌ی رایگان' : '✅ ' . plan_title((string)$u['plan_id'])) . ' — ' . fa_digits((string)tg_days_left((string)$u['sub_ends'])) . ' روز مونده';
        $u2 = function_exists('roll_ai_month') ? roll_ai_month($u) : $u;
        $left = max(0, plan_ai_month((string)$u2['plan_id']) - (int)$u2['ai_used']) + (int)$u2['ai_extra'];
        $lines[] = '🤖 پیام هوش مصنوعی باقی‌مونده: ' . fa_digits(number_format($left));
    } else {
        $lines[] = '⛔️ اشتراک فعال نیست. پیام‌رسان‌ها همچنان رایگان کار می‌کنن.';
    }
    if ($t = site_until($u)) {
        $lines[] = $t > time() ? '🛍 سایت فروشگاه: ' . fa_digits((string)tg_days_left(date('Y-m-d H:i:s', $t))) . ' روز مونده' : '🛍 زمان سایت فروشگاه تموم شده';
    }
    $lines[] = '';
    $lines[] = 'برای خرید یا تمدید، از داخل اپ اینزو یا سایت inzo.chat اقدام کن.';
    return implode("\n", $lines);
}

function mask_phone_tg(string $p): string
{
    return strlen($p) === 11 ? substr($p, 0, 4) . '***' . substr($p, 8) : $p;
}

/** The latest app for download (set in the panel: «ربات و آپدیت»). */
function tg_app_message(): array
{
    $url = (string)flag('apk_url', '');
    $ver = (string)flag('apk_version', '');
    if ($url === '') return ['نسخه‌ی اندروید به‌زودی از همین‌جا قابل دانلوده. فعلاً از سایت inzo.chat دریافت کن.', null];
    $text = '📲 آخرین نسخه‌ی اینزو برای اندروید' . ($ver !== '' ? ': ' . fa_digits($ver) : '') . "\nآیفون: از App Store · ویندوز و بقیه: سایت inzo.chat";
    return [$text, ['inline_keyboard' => [[['text' => 'دانلود اینزو (اندروید)', 'url' => $url]]]]];
}

/** Handles one update from Telegram. */
function tg_handle(array $up): void
{
    $m = $up['message'] ?? null;
    if (!is_array($m) || ($m['chat']['type'] ?? '') !== 'private') return; // private chats only
    $chat = (int)$m['chat']['id'];
    $from = (array)($m['from'] ?? []);
    $text = trim((string)($m['text'] ?? ''));
    $link = row('SELECT * FROM tg_links WHERE chat_id = ?', [$chat]);
    if ($link) q('UPDATE tg_links SET last_at = ?, blocked = 0 WHERE chat_id = ?', [now(), $chat]);
    $u = $link ? user_by_id((int)$link['user_id']) : null;
    if ($u && !empty($u['deleted_at'])) {
        q('DELETE FROM tg_links WHERE chat_id = ?', [$chat]);
        $u = $link = null;
    }
    $askContact = ['keyboard' => [[['text' => '📱 ارسال شماره‌ی من', 'request_contact' => true]]], 'resize_keyboard' => true, 'one_time_keyboard' => true];

    // the person's own number (Telegram vouches for it only when the contact is their own)
    if (isset($m['contact'])) {
        $c = (array)$m['contact'];
        if ((int)($c['user_id'] ?? 0) !== (int)($from['id'] ?? -1)) {
            tg_send($chat, 'فقط شماره‌ی خودت رو با دکمه‌ی پایین بفرست.', $askContact);
            return;
        }
        $phone = tg_phone((string)($c['phone_number'] ?? ''));
        $acc = $phone ? user_by_phone($phone) : null;
        if (!$acc) {
            tg_send($chat, "با این شماره هنوز حساب اینزو ساخته نشده.\nاول اپ اینزو رو نصب کن و با همین شماره وارد شو، بعد دوباره «/start» رو بزن.\n\ninzo.chat", ['remove_keyboard' => true]);
            return;
        }
        tg_link_account((int)$acc['id'], $from, $chat);
        tg_send($chat, "✅ به حساب اینزوت وصل شدی.\nاز این به بعد کد ورود سایت، یادآوری تمدید و آپدیت‌ها همین‌جا میاد.", tg_menu());
        tg_send($chat, tg_status_text($acc));
        return;
    }

    // /start, maybe with the app's one-time code (L…)
    if (preg_match('#^/start(?:@\w+)?(?:\s+(\S+))?$#', $text, $s)) {
        $payload = (string)($s[1] ?? '');
        if (str_starts_with($payload, 'L')) {
            $uid = val('SELECT user_id FROM tg_link_codes WHERE code_hash = ? AND expires_at > ?', [hash('sha256', substr($payload, 1)), now()]);
            if ($uid) {
                q('DELETE FROM tg_link_codes WHERE user_id = ?', [$uid]);
                tg_link_account((int)$uid, $from, $chat);
                tg_send($chat, "✅ ربات به حساب اینزوت وصل شد.\nاز این به بعد کد ورود سایت، یادآوری تمدید و آپدیت‌ها همین‌جا میاد.", tg_menu());
                if ($acc = user_by_id((int)$uid)) tg_send($chat, tg_status_text($acc));
                return;
            }
            tg_send($chat, 'این لینک منقضی شده. از داخل اپ اینزو دوباره «ربات تلگرام» رو بزن، یا شماره‌ت رو بفرست.', $askContact);
            return;
        }
        if ($u) {
            tg_send($chat, "سلام 👋\nربات اینزو به حسابت وصله.", tg_menu());
            return;
        }
        tg_send($chat, "سلام 👋 به ربات رسمی اینزو خوش اومدی.\nبرای وصل شدن به حسابت، با دکمه‌ی پایین شماره‌ت رو بفرست (همون شماره‌ای که توی اپ اینزو باهاش وارد می‌شی).", $askContact);
        return;
    }

    if (!$u) {
        tg_send($chat, 'اول با دکمه‌ی پایین شماره‌ت رو بفرست تا به حساب اینزوت وصل بشی.', $askContact);
        return;
    }

    if ($text === '📊 وضعیت اشتراک' || str_starts_with($text, '/status')) {
        q('UPDATE tg_links SET state = NULL WHERE chat_id = ?', [$chat]);
        tg_send($chat, tg_status_text($u), tg_menu());
        return;
    }
    if ($text === '📲 دانلود اپ' || str_starts_with($text, '/app')) {
        q('UPDATE tg_links SET state = NULL WHERE chat_id = ?', [$chat]);
        [$t, $kb] = tg_app_message();
        tg_send($chat, $t, $kb);
        return;
    }
    if ($text === '💬 پشتیبانی' || str_starts_with($text, '/support')) {
        q("UPDATE tg_links SET state = 'support' WHERE chat_id = ?", [$chat]);
        tg_send($chat, "پیامت رو بنویس؛ مستقیم به پشتیبانی اینزو می‌رسه و جوابش همین‌جا و توی اپ میاد.\n(فقط متن؛ برای عکس از داخل اپ بفرست)", ['keyboard' => [[['text' => '↩️ برگشت']]], 'resize_keyboard' => true]);
        return;
    }
    if ($text === '↩️ برگشت') {
        q('UPDATE tg_links SET state = NULL WHERE chat_id = ?', [$chat]);
        tg_send($chat, 'باشه.', tg_menu());
        return;
    }
    if (($link['state'] ?? '') === 'support' && $text !== '') {
        require_once __DIR__ . '/inzo_chat.php';
        if ((int)val('SELECT COUNT(*) FROM ticket_msgs tm JOIN tickets t ON t.id = tm.ticket_id WHERE t.user_id = ? AND tm.from_admin = 0 AND tm.at > ?',
                [$u['id'], date('Y-m-d H:i:s', time() - 3600)]) >= 30) {
            tg_send($chat, 'پیام زیاد شد؛ کمی بعد دوباره بنویس.');
            return;
        }
        $tid = inzo_ticket((int)$u['id'], true);
        q('INSERT INTO ticket_msgs (ticket_id, from_admin, text, at) VALUES (?, 0, ?, ?)', [$tid, mb_substr($text, 0, 4000), now()]);
        q("UPDATE tickets SET status = 'open', updated_at = ? WHERE id = ?", [now(), $tid]);
        tg_send($chat, '✓ رسید به پشتیبانی. جوابش همین‌جا میاد.');
        return;
    }
    tg_send($chat, 'از منوی پایین یکی رو انتخاب کن.', tg_menu());
}

/** Renewal reminders (hourly cron, daytime only): subscription and shop website — 7, 3 and 1 day before. */
function tg_reminders(): array
{
    $n = ['sent' => 0];
    if (!tg_ready() || flag('tg_remind', '1') !== '1') return $n;
    $h = (int)date('G');
    if ($h < 10 || $h >= 21) return $n;
    $rows = q("SELECT u.*, l.chat_id FROM tg_links l JOIN users u ON u.id = l.user_id
               WHERE l.blocked = 0 AND u.deleted_at IS NULL AND u.suspended = 0
               AND ((u.sub_ends > ? AND u.sub_ends <= ?) OR (u.site_ends > ? AND u.site_ends <= ?)) LIMIT 300",
        [now(), date('Y-m-d H:i:s', time() + 7 * 86400), now(), date('Y-m-d H:i:s', time() + 7 * 86400)])->fetchAll();
    foreach ($rows as $u) {
        foreach ([['sub', (string)$u['sub_ends']], ['site', (string)($u['site_ends'] ?? '')]] as [$what, $end]) {
            if ($end === '' || strtotime($end) <= time()) continue;
            $left = tg_days_left($end);
            $step = $left <= 1 ? 1 : ($left <= 3 ? 3 : ($left <= 7 ? 7 : 0));
            if (!$step) continue;
            $kind = 'tg_' . $what . $step;
            if (val('SELECT id FROM reminders WHERE user_id = ? AND kind = ? AND for_end = ?', [$u['id'], $kind, $end])) continue;
            // a smaller step already went out for this end date: nothing more to say
            if ($what === 'sub' && $u['plan_id'] === 'trial') {
                $msg = '🎁 دوره‌ی رایگان اینزوت ' . fa_digits((string)$left) . ' روز دیگه تموم می‌شه. پیام‌رسان‌ها بعدش هم رایگان می‌مونن؛ برای امکانات اضافه، از اپ یا سایت inzo.chat اشتراک بگیر.';
            } elseif ($what === 'sub') {
                $msg = '⏳ اشتراک اینزوت ' . fa_digits((string)$left) . ' روز دیگه تموم می‌شه. برای تمدید، از اپ اینزو یا سایت inzo.chat اقدام کن.';
            } else {
                $msg = '🛍 زمان سایت فروشگاهت ' . fa_digits((string)$left) . ' روز دیگه تموم می‌شه و بعدش سایت بسته می‌شه. برای تمدید، از اپ اینزو یا سایت inzo.chat اقدام کن.';
            }
            $res = tg_send_user((int)$u['id'], $msg);
            q('INSERT IGNORE INTO reminders (user_id, kind, for_end, sent_at, status) VALUES (?, ?, ?, ?, ?)', [$u['id'], $kind, $end, now(), $res]);
            if ($res === 'sent') $n['sent']++;
        }
    }
    return $n;
}

// ───────────── broadcasts from the panel ─────────────

/**
 * Who a broadcast reaches. Filters: platform (android|ios|windows|''), below (version, e.g. 0.51),
 * sub (active|inactive|''), mode (business|personal|'').
 */
function tg_audience(array $f): array
{
    $where = ['l.blocked = 0', 'u.deleted_at IS NULL'];
    $args = [];
    $plat = in_array($f['platform'] ?? '', ['android', 'ios', 'windows'], true) ? $f['platform'] : '';
    if ($plat !== '') {
        $where[] = 'EXISTS (SELECT 1 FROM sessions s WHERE s.user_id = u.id AND s.platform = ?)';
        $args[] = $plat;
    }
    if (($f['sub'] ?? '') === 'active') {
        $where[] = 'u.sub_ends > ?';
        $args[] = now();
    } elseif (($f['sub'] ?? '') === 'inactive') {
        $where[] = 'u.sub_ends <= ?';
        $args[] = now();
    }
    if (in_array($f['mode'] ?? '', ['business', 'personal'], true)) {
        $where[] = "COALESCE(u.mode, 'business') = ?";
        $args[] = $f['mode'];
    }
    $rows = q('SELECT u.id, l.chat_id FROM tg_links l JOIN users u ON u.id = l.user_id WHERE ' . implode(' AND ', $where), $args)->fetchAll();
    $below = preg_match('/^\d+(\.\d+){0,3}$/', (string)($f['below'] ?? '')) ? (string)$f['below'] : '';
    if ($below === '') return $rows;
    // version: the newest version this account uses (on that platform, when one is chosen)
    $out = [];
    foreach ($rows as $r) {
        $vers = q('SELECT app_version FROM sessions WHERE user_id = ? AND app_version IS NOT NULL' . ($plat ? ' AND platform = ?' : ''), $plat ? [$r['id'], $plat] : [$r['id']])->fetchAll(PDO::FETCH_COLUMN);
        if (!$vers) continue;
        usort($vers, 'version_compare');
        if (version_compare((string)end($vers), $below, '<')) $out[] = $r;
    }
    return $out;
}

/** Sends the next batch of waiting broadcast messages (Telegram allows about 30 a second). */
function tg_broadcast_tick(int $max = 25): array
{
    $sent = 0;
    if (!tg_ready()) return ['sent' => 0];
    $start = microtime(true);
    foreach (q("SELECT q.*, b.text, b.button, b.url FROM bot_queue q JOIN bot_broadcasts b ON b.id = q.broadcast_id
                WHERE q.status = 'wait' AND b.status = 'sending' ORDER BY q.broadcast_id LIMIT " . max(1, min(200, $max)))->fetchAll() as $x) {
        if (microtime(true) - $start > 20) break;
        $kb = $x['button'] && $x['url'] ? ['inline_keyboard' => [[['text' => $x['button'], 'url' => $x['url']]]]] : null;
        [$ok, , $code] = tg_send((int)$x['chat_id'], (string)$x['text'], $kb);
        if (!$ok && $code === 429) break; // too fast: the rest next time
        if (!$ok && $code === 403) q('UPDATE tg_links SET blocked = 1 WHERE user_id = ?', [$x['user_id']]);
        q('UPDATE bot_queue SET status = ? WHERE broadcast_id = ? AND user_id = ?', [$ok ? 'sent' : 'failed', $x['broadcast_id'], $x['user_id']]);
        q('UPDATE bot_broadcasts SET ' . ($ok ? 'sent = sent + 1' : 'failed = failed + 1') . ' WHERE id = ?', [$x['broadcast_id']]);
        $ok && $sent++;
        usleep(40000);
    }
    q("UPDATE bot_broadcasts b SET status = 'done', done_at = ? WHERE status = 'sending' AND NOT EXISTS (SELECT 1 FROM bot_queue q WHERE q.broadcast_id = b.id AND q.status = 'wait')", [now()]);
    return ['sent' => $sent];
}

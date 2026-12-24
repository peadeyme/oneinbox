<?php
declare(strict_types=1);

/*
 * L4 / L5 (24-12): what the customer sent that isn't words. Only when the shop said yes to it
 * (pack «see»: the consent names it), because the picture / voice itself goes to the AI provider.
 *  - a voice → its words (the model set for «voice»)
 *  - a picture → is it a receipt, a product, something else; if a product, which one of the shop's:
 *    first by what it shows, then side by side with the shop's own photos
 *  - a shared post / reel → its caption
 * A receipt never goes this way while a payment is waited for (sale_step takes it first).
 */

/** The webhook has the file's address only now (Instagram's links expire): kept sealed for the answer. */
function seller_media_note(array $acc, string $conv, bool $out, array $atts): void
{
    if ($out || $conv === '' || !$atts) return;
    $userId = (int)$acc['user_id'];
    $pack = json_decode((string)val('SELECT data FROM seller_packs WHERE user_id = ?', [$userId]), true);
    if (!is_array($pack) || empty($pack['see'])) return;
    $a = (array)$atts[0];
    $url = (string)($a['url'] ?? '');
    if (!in_array((string)($a['type'] ?? ''), ['image', 'audio'], true) || !preg_match('#^https://#', $url)) return;
    if (!function_exists('encrypt_secret')) require_once __DIR__ . '/crypto.php';
    q('INSERT INTO seller_chats (user_id, conv, customer, hist, at, media) VALUES (?, ?, "", "[]", ?, ?) ON DUPLICATE KEY UPDATE media = VALUES(media)',
        [$userId, $conv, now(), encrypt_secret(json_encode(['type' => $a['type'], 'url' => $url, 'at' => time()]))]);
}

/** The history with the last picture / voice turned into words (unchanged when it can't be). */
function seller_see(array $acc, string $conv, string $customer, array $pack, array $hist): array
{
    $i = count($hist) - 1;
    // the newest thing they sent that isn't words, since our last answer
    while ($i >= 0 && ($hist[$i]['w'] ?? '') === 'c' && !preg_match('/^\[(عکس|ویس)\]/u', (string)$hist[$i]['t'])) $i--;
    if ($i < 0 || ($hist[$i]['w'] ?? '') !== 'c') return $hist;
    $userId = (int)$acc['user_id'];
    $sealed = (string)val('SELECT media FROM seller_chats WHERE user_id = ? AND conv = ?', [$userId, $conv]);
    if ($sealed === '') return $hist;
    foreach (['crypto', 'ai', 'assistant'] as $x) require_once __DIR__ . "/$x.php";
    $m = json_decode((string)decrypt_secret($sealed), true);
    q('UPDATE seller_chats SET media = NULL WHERE user_id = ? AND conv = ?', [$userId, $conv]);
    if (!is_array($m) || (int)$m['at'] < time() - 1800 || !seller_may($userId)) return $hist;
    $tmp = tempnam(sys_get_temp_dir(), 'inzo-see');
    try {
        if (!see_get((string)$m['url'], $tmp)) return $hist;
        if ($m['type'] === 'audio') {
            $GLOBALS['ai_uid'] = $userId;
            [$ok, $text] = ai_transcribe($tmp, (string)(mime_content_type($tmp) ?: 'audio/mp4'), 'fa');
            if ($ok && trim($text) !== '') $hist[$i]['t'] = seller_line('[ویس] ' . $text);
        } else {
            $see = see_picture($userId, $tmp, $pack);
            if ($see !== null) $hist[$i]['t'] = seller_line(preg_replace('/^\[عکس\]/u', $see, (string)$hist[$i]['t']));
        }
        q('UPDATE seller_chats SET hist = ? WHERE user_id = ? AND conv = ?', [seller_hist_seal($hist), $userId, $conv]);
    } catch (Throwable $e) {
        error_log('inzo seller see: ' . $e->getMessage());
    } finally {
        @unlink($tmp);
    }
    return $hist;
}

/** Downloads one public https file (12 MB at most). */
function see_get(string $url, string $to): bool
{
    $r = safe_get($url, 12 * 1048576, 20);
    return $r !== null && file_put_contents($to, $r[0]) !== false;
}

/** The picture as a small JPEG data link (at most ~1000 px: enough to tell products apart, cheap to send). */
function see_data(string $file, int $max = 900): ?string
{
    $raw = @file_get_contents($file);
    $im = $raw ? @imagecreatefromstring($raw) : false;
    if (!$im) return null;
    $w = imagesx($im);
    $h = imagesy($im);
    $k = min(1, $max / max($w, $h));
    $o = imagecreatetruecolor(max(1, (int)($w * $k)), max(1, (int)($h * $k)));
    imagefill($o, 0, 0, imagecolorallocate($o, 255, 255, 255));
    imagecopyresampled($o, $im, 0, 0, 0, 0, imagesx($o), imagesy($o), $w, $h);
    ob_start();
    imagejpeg($o, null, 80);
    return 'data:image/jpeg;base64,' . base64_encode((string)ob_get_clean());
}

/** One question about pictures → its JSON (null: no model that sees, or it failed). */
function see_ask(int $userId, string $words, array $pics): ?array
{
    if (!empty($GLOBALS['see_fake'])) return ($GLOBALS['see_fake'])($words, count($pics));
    $mm = assistant_model('vision');
    if (!$mm) return null;
    [$model, $key] = $mm;
    $content = [['type' => 'text', 'text' => $words]];
    foreach ($pics as $p) $content[] = ['type' => 'image_url', 'image_url' => ['url' => $p]];
    [$st, $b] = http_json('POST', assistant_url((string)$model['provider']), ['model' => $model['id'], 'max_tokens' => 300, 'messages' => [['role' => 'user', 'content' => $content]]], ['Authorization: Bearer ' . $key]);
    if ($st !== 200) {
        assistant_log_error('picture ' . $model['provider'] . '/' . $model['id'] . ' — ' . ai_err($st, $b));
        return null;
    }
    $tin = (int)($b['usage']['prompt_tokens'] ?? 0);
    $tout = (int)($b['usage']['completion_tokens'] ?? 0);
    try {
        q('INSERT INTO ai_log (user_id, at, feature, model, tokens_in, tokens_out, n) VALUES (?, NOW(), ?, ?, ?, ?, 1)', [$userId, 'vision', $model['id'], $tin, $tout]);
    } catch (Throwable $e) {
    }
    use_ai($userId, 1);
    ai_settle_tokens($userId, $tin + $tout);
    return preg_match('/\{.*\}/su', (string)($b['choices'][0]['message']['content'] ?? ''), $m) ? (json_decode($m[0], true) ?: null) : null;
}

const SEE_WHAT = 'این عکس رو مشتری یه فروشگاه اینترنتی فرستاده. فقط JSON بده: {"kind":"product|receipt|person|other","what":"نوع محصول در یکی دو کلمه‌ی فارسی، مثلاً مانتو","color":"رنگ اصلی به فارسی","words":"سه چهار کلمه‌ی فارسی که مشخصش می‌کنه (جنس، طرح، مدل)","text":"اگه نوشته‌ای روی عکسه، همون"}. درباره‌ی خود آدم توی عکس هیچی ننویس. چیزی رو که نمی‌بینی ننویس.';
const SEE_SAME = 'عکس اول رو مشتری فرستاده. بقیه، به ترتیب شماره ۱ تا %d، عکس محصول‌های فروشگاهن: %s. کدومشون دقیقاً همون محصوله؟ فقط JSON: {"n":شماره یا 0 اگه هیچ‌کدوم,"sure":عددی بین 0 و 1}';

/** «[عکس: …]» for the talk: what it is, and the shop's product it looks like. */
function see_picture(int $userId, string $file, array $pack): ?string
{
    $pic = see_data($file);
    if ($pic === null) return null;
    $j = see_ask($userId, SEE_WHAT, [$pic]);
    if (!$j) return null;
    $s = fn($k, $n = 60) => mb_substr(trim((string)preg_replace('/\s+/u', ' ', is_scalar($j[$k] ?? null) ? (string)$j[$k] : '')), 0, $n);
    if ($s('kind') === 'receipt') return '[عکس یه رسید]';
    if ($s('kind') !== 'product' || $s('what') === '') return '[عکس]';
    $words = trim($s('what') . ' ' . $s('color') . ' ' . $s('words') . ' ' . $s('text'));
    $r = array_slice(find_rank(array_map('find_item', $pack['products']), [[$words, 1.0]]), 0, 4);
    if (!$r) return '[عکس: ' . $words . '؛ شبیهش تو محصول‌های فروشگاه پیدا نشد]';
    // side by side with the shop's own photos
    if (!function_exists('shop_dir')) require_once __DIR__ . '/shop.php';
    $by = array_column($pack['products'], null, 'p');
    $pics = [$pic];
    $names = [];
    $of = [];
    foreach ($r as [$x]) {
        $id = (string)($by[$x['id']]['imgs'][0] ?? '');
        $f = shop_dir($userId) . '/' . $id;
        $d = $id !== '' && is_file($f) ? see_data($f, 600) : null;
        if ($d === null) continue;
        $pics[] = $d;
        $of[] = $x;
        $names[] = count($of) . ') ' . $x['name'];
    }
    if ($of) {
        $k = see_ask($userId, sprintf(SEE_SAME, count($of), implode('، ', $names)), $pics);
        $n = (int)($k['n'] ?? 0);
        if ($n >= 1 && $n <= count($of) && (float)($k['sure'] ?? 0) >= 0.8) return '[عکس محصول ' . $of[$n - 1]['id'] . ' «' . $of[$n - 1]['name'] . '»]';
    }
    return '[عکس: ' . $words . '؛ مطمئن نیستیم، شاید ' . implode(' یا ', array_map(fn($x) => $x[0]['id'] . ' «' . $x[0]['name'] . '»', array_slice($r, 0, 2))) . '؛ ازش بپرس]';
}

/**
 * The app's own seller asks here (while Inzo is open), and the caption writer (C3):
 *   POST /assistant/see {ask: 'what' | 'same' | 'caption', pics: [base64 JPEG…], names, words}
 */
function see_routes(string $method, string $path): void
{
    if ($method !== 'POST' || $path !== '/assistant/see') return;
    foreach (['crypto', 'ai', 'assistant'] as $x) require_once __DIR__ . "/$x.php";
    $u = need_shop();
    if (!(bool)val('SELECT enabled FROM features WHERE k = ?', ['ai_assistant'])) fail(403, 'off', 'دستیار هوشمند فعلاً خاموشه');
    if (rate_over('see:' . $u['id'], 60, 3600)) fail(429, 'limit', 'چند دقیقه دیگه دوباره امتحان کن');
    ai_feature_cap((int)$u['id'], 'vision');
    ai_check_cap($u);
    $b = body();
    $pics = [];
    foreach (array_slice((array)($b['pics'] ?? []), 0, 5) as $p) {
        $raw = is_string($p) ? base64_decode($p, true) : false;
        if ($raw === false || strlen($raw) > 3 * 1048576) continue;
        $tmp = tempnam(sys_get_temp_dir(), 'inzo-see');
        file_put_contents($tmp, $raw);
        $d = see_data($tmp, $pics ? 600 : 900);
        @unlink($tmp);
        if ($d !== null) $pics[] = $d;
    }
    if (!$pics) fail(422, 'bad_input', 'عکس باز نشد');
    if (!seller_may((int)$u['id'])) fail(402, 'no_ai', 'سهم هوش مصنوعی این ماه تموم شده');
    $names = array_map(fn($x) => mb_substr((string)$x, 0, 120), array_slice((array)($b['names'] ?? []), 0, 4));
    $words = match ((string)($b['ask'] ?? 'what')) {
        'same' => sprintf(SEE_SAME, count($pics) - 1, implode('، ', array_map(fn($k, $n) => ($k + 1) . ') ' . $n, array_keys($names), $names))),
        'caption' => 'این' . (count($pics) > 1 ? ' عکس‌ها (صحنه‌های یه ویدیو یا چند عکس یه پست)' : ' عکس') . ' برای یه پست اینستاگرام فروشگاهه. فقط JSON بده: {"shows":"تو دو سه جمله‌ی فارسی چی دیده می‌شه: محصول، رنگ، طرح، فضا"}. درباره‌ی خود آدم توی عکس (قیافه، هویت) هیچی ننویس. چیزی رو که نمی‌بینی ننویس.',
        default => SEE_WHAT,
    };
    $j = see_ask((int)$u['id'], $words, $pics);
    if (!$j) fail(502, 'ai_failed', 'عکس خونده نشد؛ دوباره امتحان کن');
    out(200, ['see' => $j]);
}

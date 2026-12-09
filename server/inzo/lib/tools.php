<?php
declare(strict_types=1);

/*
 * Extra tools through Nest API (open.nestapi.ir, free, no key):
 *   voice → text (wispr-flow) · remove background · upscale · translate
 *
 * The app never talks to Nest API itself: it asks us, so the provider can be
 * swapped later without an app update. Each tool has its own switch in
 * «قابلیت‌های برنامه» (features: tool_voice_text, tool_remove_bg, tool_upscale,
 * tool_translate), all off until tested from the admin panel (AI page).
 *
 * Nest API reads files only from a link, so an upload is kept here for a few
 * minutes under a long random name (GET /f/{token}) and deleted right after.
 *
 *   POST /tools/voice-text  multipart file | {url} [, language]  → {text}
 *   POST /tools/remove-bg   multipart file                       → {url}
 *   POST /tools/upscale     multipart file [, scale=2|3|4]       → {url}
 *   POST /tools/translate   {text, to?, from?}                   → {text}
 *   POST /tools/speak       {text, lang=fa|en}                   → audio/mpeg (the assistant's voice)
 *   GET  /f/{token}         the kept file (public, short-lived)
 */

const TOOLS = [
    'voice_text' => ['feature' => 'tool_voice_text', 'name' => 'تبدیل ویس به متن', 'daily' => 120],
    'remove_bg' => ['feature' => 'tool_remove_bg', 'name' => 'حذف پس‌زمینه‌ی عکس', 'daily' => 60],
    'upscale' => ['feature' => 'tool_upscale', 'name' => 'افزایش کیفیت عکس', 'daily' => 40],
    'translate' => ['feature' => 'tool_translate', 'name' => 'ترجمه‌ی پیام', 'daily' => 300],
    'speak' => ['feature' => 'tool_speak', 'name' => 'صدای دستیار (خواندن جواب)', 'daily' => 400],
];

/** Voices for the assistant's answers (Microsoft neural voices through Nest API). */
const TOOL_VOICES = ['fa' => 'fa-IR-DilaraNeural', 'en' => 'en-US-JennyNeural'];
const TOOL_TTL = 600; // seconds a kept file lives

function tools_dir(): string
{
    $d = (string)cfg('storage_dir', __DIR__ . '/../storage') . '/tmp';
    if (!is_dir($d)) @mkdir($d, 0700, true);
    return $d;
}

/** Keep a file for a few minutes and give back its public link. */
function tool_keep(string $srcPath, string $mime): string
{
    $ext = match (true) {
        str_contains($mime, 'png') => 'png',
        str_contains($mime, 'webp') => 'webp',
        str_contains($mime, 'jpeg'), str_contains($mime, 'jpg') => 'jpg',
        str_contains($mime, 'ogg'), str_contains($mime, 'opus') => 'ogg',
        str_contains($mime, 'wav') => 'wav',
        str_contains($mime, 'mp4'), str_contains($mime, 'm4a'), str_contains($mime, 'aac') => 'm4a',
        str_contains($mime, 'mpeg'), str_contains($mime, 'mp3') => 'mp3',
        default => 'bin',
    };
    $tok = bin2hex(random_bytes(20));
    $dst = tools_dir() . "/$tok.$ext";
    if (!@copy($srcPath, $dst)) throw new RuntimeException('فایل روی سرور ذخیره نشد');
    @chmod($dst, 0600);
    return rtrim((string)cfg('api_url'), '/') . "/f/$tok.$ext";
}

function tool_forget(string $url): void
{
    if (preg_match('#/f/([a-f0-9]{40}\.[a-z0-9]{2,4})$#', $url, $m)) @unlink(tools_dir() . '/' . $m[1]);
}

/** Old kept files (called on each tools request and by cron). */
function tools_cleanup(): void
{
    foreach (glob(tools_dir() . '/*') ?: [] as $f) {
        if (@filemtime($f) < time() - TOOL_TTL) @unlink($f);
    }
}

/** GET open.nestapi.ir{path}?{params} → [ok, data|errorCode, ms] */
function nest_call(string $path, array $params, int $timeout = 60): array
{
    $base = rtrim(flag('nest_base', 'https://open.nestapi.ir'), '/');
    $t0 = microtime(true);
    $ch = curl_init($base . $path . '?' . http_build_query($params));
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => $timeout, CURLOPT_CONNECTTIMEOUT => 10,
        CURLOPT_FOLLOWLOCATION => true, CURLOPT_USERAGENT => 'Inzo/1.0',
        CURLOPT_HTTPHEADER => ['Accept: application/json'],
    ]);
    $raw = curl_exec($ch);
    $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    $cerr = curl_error($ch);
    curl_close($ch);
    $ms = (int)round((microtime(true) - $t0) * 1000);
    if ($raw === false || $raw === '') return [false, $cerr !== '' ? 'NETWORK' : 'EMPTY', $ms];
    $j = json_decode((string)$raw, true);
    if (!is_array($j)) return [false, 'BAD_JSON_' . $code, $ms];
    if (empty($j['success'])) return [false, (string)($j['error']['code'] ?? ('HTTP_' . $code)), $ms];
    return [true, $j['data'] ?? null, $ms];
}

/** Spoken text as MP3 bytes. → [ok, bytes|errorCode, ms] */
function tool_speak(string $text, string $lang): array
{
    $text = trim(mb_substr($text, 0, 900));
    if ($text === '') return [false, 'MISSING', 0];
    // the voice set for «speak» in the AI page (natural voices through AvalAI), else Nest's
    if (function_exists('ai_speak')) {
        [$aok, $audio, $ams] = ai_speak($text, $lang);
        if ($aok) return [true, $audio, $ams];
    }
    $voice = TOOL_VOICES[$lang] ?? 'auto';
    $base = rtrim(flag('nest_base', 'https://open.nestapi.ir'), '/');
    $t0 = microtime(true);
    // louder voice first (if the service doesn't know "volume", ask again without it)
    foreach ([['volume' => '+60%'], []] as $extra) {
        $ch = curl_init($base . '/apis-1/text-to-speech?' . http_build_query(['text' => $text, 'voice' => $voice, 'stream' => 'true', 'format' => 'mp3'] + $extra));
        curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 40, CURLOPT_CONNECTTIMEOUT => 10, CURLOPT_FOLLOWLOCATION => true, CURLOPT_USERAGENT => 'Inzo/1.0']);
        $raw = curl_exec($ch);
        $type = (string)curl_getinfo($ch, CURLINFO_CONTENT_TYPE);
        $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
        curl_close($ch);
        if (is_string($raw) && strlen($raw) > 800 && $code < 400 && !str_contains($type, 'json')) break;
    }
    $ms = (int)round((microtime(true) - $t0) * 1000);
    if (is_string($raw) && strlen($raw) > 800 && $code < 400 && !str_contains($type, 'json')) return [true, tool_louder($raw), $ms];
    // no raw audio: maybe a JSON answer with a link to it
    $j = is_string($raw) ? json_decode($raw, true) : null;
    if (is_array($j) && !empty($j['success']) && ($u = tool_find_url($j['data'] ?? null))) {
        $got = @file_get_contents($u, false, stream_context_create(['http' => ['timeout' => 30]]));
        if (is_string($got) && strlen($got) > 800) return [true, $got, (int)round((microtime(true) - $t0) * 1000)];
    }
    return [false, is_array($j) ? (string)($j['error']['code'] ?? 'NO_AUDIO') : ($raw === false ? 'NETWORK' : 'NO_AUDIO_' . $code), $ms];
}

/** If the host has ffmpeg, even the voice out to a loud, steady level. Otherwise as it came. */
function tool_louder(string $mp3): string
{
    static $ff = null;
    if ($ff === null) {
        $ff = '';
        if (function_exists('shell_exec') && !in_array('shell_exec', array_map('trim', explode(',', (string)ini_get('disable_functions'))), true)) {
            $ff = trim((string)@shell_exec('command -v ffmpeg 2>/dev/null'));
        }
    }
    if ($ff === '') return $mp3;
    $in = tempnam(sys_get_temp_dir(), 'tts') . '.mp3';
    $out = $in . '.out.mp3';
    file_put_contents($in, $mp3);
    @shell_exec(escapeshellarg($ff) . ' -v error -y -i ' . escapeshellarg($in) . ' -af loudnorm=I=-14:TP=-1 -ar 24000 -b:a 64k ' . escapeshellarg($out) . ' 2>/dev/null');
    $got = is_file($out) ? (string)file_get_contents($out) : '';
    @unlink($in);
    @unlink($out);
    return strlen($got) > 800 ? $got : $mp3;
}

/** The first link in an answer (an image result), wherever Nest API puts it. */
function tool_find_url($d): ?string
{
    if (is_string($d)) return preg_match('#^https?://#i', $d) ? $d : null;
    if (!is_array($d)) return null;
    foreach (['url', 'image', 'image_url', 'result', 'output', 'link', 'download', 'file', 'src'] as $k) {
        if (isset($d[$k]) && ($u = tool_find_url($d[$k]))) return $u;
    }
    foreach ($d as $v) {
        if ($u = tool_find_url($v)) return $u;
    }
    return null;
}

/** The text in an answer (a transcript or a translation): the preferred keys first, never the input itself. */
function tool_find_text($d, array $prefer = [], string $not = ''): ?string
{
    $skip = fn(string $t) => trim($t) === '' || preg_match('#^https?://#i', $t) || ($not !== '' && trim($t) === trim($not));
    if (is_string($d)) return $skip($d) ? null : trim($d);
    if (!is_array($d)) return null;
    $keys = array_merge($prefer, ['translation', 'translated', 'translatedText', 'translated_text', 'transcript', 'transcription', 'text', 'result', 'output', 'content']);
    foreach ($keys as $k) {
        if (isset($d[$k]) && ($t = tool_find_text($d[$k], $prefer, $not))) return $t;
    }
    foreach ($d as $k => $v) {
        if (in_array($k, ['source', 'from', 'original', 'input', 'source_text', 'sourceText', 'query', 'lang', 'language', 'detected'], true)) continue;
        if ($t = tool_find_text($v, $prefer, $not)) return $t;
    }
    return null;
}

/** Bring an image result to our own server (its link may expire, and the app only talks to us). → [path, mime] */
function tool_fetch_result(string $url): ?array
{
    $tmp = tempnam(sys_get_temp_dir(), 'inzo');
    $fh = fopen($tmp, 'wb');
    $ch = curl_init($url);
    curl_setopt_array($ch, [CURLOPT_FILE => $fh, CURLOPT_TIMEOUT => 60, CURLOPT_FOLLOWLOCATION => true, CURLOPT_USERAGENT => 'Inzo/1.0',
        CURLOPT_MAXFILESIZE => 30 * 1024 * 1024]);
    $ok = curl_exec($ch);
    $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    $mime = (string)curl_getinfo($ch, CURLINFO_CONTENT_TYPE);
    curl_close($ch);
    fclose($fh);
    if (!$ok || $code >= 400 || filesize($tmp) < 100) {
        @unlink($tmp);
        return null;
    }
    if (!str_starts_with($mime, 'image/')) $mime = (string)(mime_content_type($tmp) ?: 'image/png');
    return [$tmp, $mime];
}

/** A short look at an answer we couldn't read (shown on the admin test bench). */
function tool_peek($d): string
{
    return mb_substr((string)json_encode($d, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES), 0, 300);
}

function tool_log(int $userId, string $tool, bool $ok, int $ms, string $err = ''): void
{
    try {
        q('INSERT INTO tool_usage (user_id, tool, ok, ms, error, created_at) VALUES (?, ?, ?, ?, ?, NOW())', [$userId, $tool, $ok ? 1 : 0, $ms, mb_substr($err, 0, 60)]);
    } catch (Throwable $e) {
    }
}

/** Run one tool. $in: path+mime (file), url, text, to, from, scale, language. → [ok, result|fa-error, ms, code, raw] */
function tool_run(string $tool, array $in): array
{
    $kept = null;
    $src = $in['url'] ?? null;
    if (!$src && !empty($in['path'])) $src = $kept = tool_keep($in['path'], (string)($in['mime'] ?? ''));
    try {
        switch ($tool) {
            case 'voice_text':
                // the speech-to-text model set in the AI page (faster, direct upload), else Nest
                if (!empty($in['path']) && function_exists('ai_transcribe')) {
                    [$aok, $atext, $ams] = ai_transcribe((string)$in['path'], (string)($in['mime'] ?? ''), (string)($in['language'] ?? ''));
                    if ($aok) return [true, $atext, $ams, '', 'ai'];
                }
                if (!$src) return [false, 'فایل صوتی نیومد', 0, 'MISSING'];
                $p = ['url' => $src];
                if (!empty($in['language'])) $p['language'] = (string)$in['language'];
                [$ok, $d, $ms] = nest_call('/apis-1/wispr-flow', $p, 90);
                $t = $ok ? tool_find_text($d) : null;
                return $t !== null ? [true, $t, $ms, '', tool_peek($d)] : [false, 'متنی ازش درنیومد', $ms, $ok ? 'NO_TEXT ' . tool_peek($d) : (string)$d];
            case 'remove_bg':
                if (!$src) return [false, 'عکسی نیومد', 0, 'MISSING'];
                [$ok, $d, $ms] = nest_call('/apis-1/remove-bg', ['url' => $src, 'trim' => 'false'], 90);
                if (!$ok && in_array($d, ['HTTP_CONNECTION_ERROR', 'PROCESSING_FAILED', 'EMPTY_RESPONSE', 'NETWORK'], true)) {
                    sleep(2);
                    [$ok, $d, $ms2] = nest_call('/apis-1/remove-bg', ['url' => $src, 'trim' => 'false'], 90);
                    $ms += $ms2;
                }
                $u = $ok ? tool_find_url($d) : null;
                return $u ? [true, $u, $ms, '', tool_peek($d)] : [false, 'پس‌زمینه حذف نشد', $ms, $ok ? 'NO_URL ' . tool_peek($d) : (string)$d];
            case 'upscale':
                if (!$src) return [false, 'عکسی نیومد', 0, 'MISSING'];
                $scale = in_array((string)($in['scale'] ?? '2'), ['2', '3', '4'], true) ? (string)$in['scale'] : '2';
                [$ok, $d, $ms] = nest_call('/apis-2/upscale-image', ['url' => $src, 'scale' => $scale], 120);
                $u = $ok ? tool_find_url($d) : null;
                return $u ? [true, $u, $ms, '', tool_peek($d)] : [false, $d === 'SERVER_BUSY' ? 'سرویس شلوغه؛ چند ثانیه دیگه دوباره امتحان کن' : 'کیفیت عکس بالا نرفت', $ms, $ok ? 'NO_URL ' . tool_peek($d) : (string)$d];
            case 'translate':
                $text = trim((string)($in['text'] ?? ''));
                if ($text === '') return [false, 'متنی برای ترجمه نیست', 0, 'MISSING'];
                $p = ['text' => mb_substr($text, 0, 1800), 'from' => (string)($in['from'] ?? 'auto')];
                if (!empty($in['to'])) $p['to'] = (string)$in['to'];
                [$ok, $d, $ms] = nest_call('/apis-1/google-translate', $p, 30);
                $t = $ok ? tool_find_text($d, ['translation', 'translated', 'translatedText', 'translated_text', 'target', 'result'], $text) : null;
                return $t !== null ? [true, $t, $ms, '', tool_peek($d)] : [false, 'ترجمه نشد', $ms, $ok ? 'NO_TEXT ' . tool_peek($d) : (string)$d];
        }
        return [false, 'ابزار ناشناخته', 0, 'UNKNOWN'];
    } finally {
        if ($kept) tool_forget($kept);
    }
}

function tool_feature_on(string $tool): bool
{
    $v = val('SELECT enabled FROM features WHERE k = ?', [TOOLS[$tool]['feature']]);
    return (bool)$v;
}

function tools_routes(string $method, string $path): void
{
    // the kept file, for Nest API to fetch
    if ($method === 'GET' && preg_match('#^/f/([a-f0-9]{40}\.[a-z0-9]{2,4})$#', $path, $m)) {
        $f = tools_dir() . '/' . $m[1];
        if (!is_file($f) || filemtime($f) < time() - TOOL_TTL) fail(404, 'not_found', 'پیدا نشد');
        $mime = match (pathinfo($f, PATHINFO_EXTENSION)) {
            'png' => 'image/png', 'jpg' => 'image/jpeg', 'webp' => 'image/webp', 'mp3' => 'audio/mpeg',
            'ogg' => 'audio/ogg', 'wav' => 'audio/wav', 'm4a' => 'audio/mp4', default => 'application/octet-stream',
        };
        header('Content-Type: ' . $mime);
        header('Content-Length: ' . filesize($f));
        header('Cache-Control: no-store');
        readfile($f);
        exit;
    }

    if ($method !== 'POST' || !str_starts_with($path, '/tools/')) return;
    $tool = str_replace('-', '_', substr($path, 7));
    if (!isset(TOOLS[$tool])) fail(404, 'not_found', 'پیدا نشد');
    $u = need_user();
    $GLOBALS['ai_uid'] = (int)$u['id']; // speech-to-text cost goes on this user's AI log
    if (!tool_feature_on($tool)) fail(403, 'off', 'این قابلیت فعلاً غیرفعاله');
    tools_cleanup();
    // the assistant's live text while you speak: small pieces, counted on their own
    $live = $tool === 'voice_text' && !empty($_POST['live']);
    $logAs = $live ? 'voice_live' : $tool;
    $daily = $live ? 1500 : TOOLS[$tool]['daily'];
    // a paid voice (a model set for «speak» in the AI page) costs per second: a much lower daily limit
    if ($tool === 'speak' && function_exists('assistant_model') && assistant_model('speak', false)) $daily = (int)flag('speak_daily_paid', '30');
    // a fair daily limit per person (the service is shared and free)
    $today = (int)val("SELECT COUNT(*) FROM tool_usage WHERE user_id = ? AND tool = ? AND created_at >= CURDATE()", [$u['id'], $logAs]);
    if ($today >= $daily) fail(429, 'limit', 'سقف امروزِ این قابلیت پر شده؛ فردا دوباره امتحان کن');

    $in = body();
    if ($tool === 'speak') {
        $lang = ($in['lang'] ?? '') === 'en' ? 'en' : 'fa';
        [$ok, $audio, $ms] = tool_speak((string)($in['text'] ?? ''), $lang);
        tool_log((int)$u['id'], 'speak', $ok, $ms, $ok ? '' : (string)$audio);
        if (!$ok) fail(502, 'tool_failed', 'صدا ساخته نشد');
        header('Content-Type: audio/mpeg');
        header('Content-Length: ' . strlen($audio));
        echo $audio;
        exit;
    }
    if (!empty($_FILES['file']['tmp_name']) && is_uploaded_file($_FILES['file']['tmp_name'])) {
        $max = $tool === 'voice_text' ? 20 : 15;
        if ($_FILES['file']['size'] > $max * 1024 * 1024) fail(413, 'too_large', "فایل بیشتر از {$max} مگابایته");
        $in['path'] = $_FILES['file']['tmp_name'];
        $mime = (string)($_FILES['file']['type'] ?? '');
        if ($mime === '' || $mime === 'application/octet-stream') $mime = (string)(mime_content_type($_FILES['file']['tmp_name']) ?: '');
        if ($mime === '' || $mime === 'application/octet-stream') {
            $mime = match (strtolower(pathinfo((string)$_FILES['file']['name'], PATHINFO_EXTENSION))) {
                'ogg', 'oga', 'opus' => 'audio/ogg', 'mp3' => 'audio/mpeg', 'wav' => 'audio/wav', 'm4a', 'aac', 'mp4' => 'audio/mp4',
                'png' => 'image/png', 'jpg', 'jpeg' => 'image/jpeg', 'webp' => 'image/webp', default => '',
            };
        }
        $in['mime'] = $mime;
        $in += $_POST;
    }
    if (!empty($in['url']) && !preg_match('#^https://#i', (string)$in['url'])) fail(422, 'bad_url', 'لینک درست نیست');
    [$ok, $res, $ms, $code] = tool_run($tool, $in);
    if ($ok && in_array($tool, ['remove_bg', 'upscale'], true)) {
        $got = tool_fetch_result($res);
        if ($got) {
            $res = tool_keep($got[0], $got[1]);
            @unlink($got[0]);
        } else {
            [$ok, $res, $code] = [false, 'نتیجه دانلود نشد', 'RESULT_FETCH'];
        }
    }
    tool_log((int)$u['id'], $logAs, $ok, $ms, $code);
    if (!$ok) fail(502, 'tool_failed', $res);
    out(200, in_array($tool, ['voice_text', 'translate'], true) ? ['text' => $res] : ['url' => $res]);
}

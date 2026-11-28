<?php
declare(strict_types=1);

/*
 * The app's voice assistant, when its own rules don't understand a request.
 * The app sends the conversation and the tools it can run on the phone (find
 * chats, sales, send a message after the seller's "yes"…); the model picks a tool
 * or answers. The data stays on the phone: only what a tool returns comes back
 * here, and the key never leaves the server.
 */

const ASSISTANT_PROMPT = 'تو دستیار صوتی «اینزو» هستی، یک برنامه‌ی صندوق پیام یکپارچه برای فروشنده‌های اینترنتی ایرانی (تلگرام، اینستاگرام، واتس‌اپ). '
    . 'با خود فروشنده حرف می‌زنی، نه با مشتری. همیشه به زبانی جواب بده که فروشنده باهاش حرف زد (فارسی محاوره‌ای و گرم، یا انگلیسی). '
    . 'جواب‌ها خیلی کوتاه باشن (حداکثر دو جمله)، چون بلند خونده می‌شن. عدد و اسم رو از خودت نساز: برای هر چیزی که به پیام‌ها، مشتری‌ها، فروش یا سفارش‌ها مربوطه، از ابزارها استفاده کن. '
    . 'برای فرستادن پیام فقط ابزار مربوطه رو صدا بزن؛ خود برنامه قبل از فرستادن از فروشنده تأیید می‌گیره. اگه کاری از ابزارها برنمیاد، صادقانه بگو بلد نیستی.';

/** The model for a feature: its main, else its backup, else the first usable OpenAI-format model. → [model row, key] */
function assistant_model(string $feature = 'assistant'): ?array
{
    $route = row('SELECT * FROM ai_routes WHERE feature = ?', [$feature]);
    $ids = array_values(array_filter([$route['main'] ?? null, $route['backup'] ?? null]));
    $cands = [];
    foreach ($ids as $id) {
        $m = row('SELECT * FROM ai_models WHERE id = ?', [$id]);
        if ($m) $cands[] = $m;
    }
    if (!$cands) $cands = q('SELECT * FROM ai_models ORDER BY in_price, id')->fetchAll();
    foreach ($cands as $m) {
        if (!in_array($m['provider'], ['openai', 'openrouter', 'meta', 'avalai', 'gapgpt'], true)) continue;
        $p = row('SELECT * FROM ai_providers WHERE id = ? AND enabled = 1', [$m['provider']]);
        $key = $p ? decrypt_secret((string)$p['key_enc']) : null;
        if ($key) return [$m, $key];
    }
    return null;
}

function assistant_url(string $provider): string
{
    return match ($provider) {
        'openai' => 'https://api.openai.com/v1/chat/completions',
        'meta' => 'https://api.meta.ai/v1/chat/completions',
        'avalai' => 'https://api.avalai.ir/v1/chat/completions',
        'gapgpt' => 'https://api.gapgpt.app/v1/chat/completions',
        default => 'https://openrouter.ai/api/v1/chat/completions',
    };
}

/** This month's AI spend in Tomans (from ai_log and the model prices). */
function assistant_month_cost(): float
{
    try {
        $r = row("SELECT SUM(l.tokens_in * m.in_price + l.tokens_out * m.out_price) c FROM ai_log l JOIN ai_models m ON m.id = l.model
                  WHERE l.at >= DATE_FORMAT(NOW(), '%Y-%m-01')");
        return (float)($r['c'] ?? 0) / 1e6;
    } catch (Throwable $e) {
        return 0;
    }
}

/** A failure of the smart assistant, shown in the panel's «خطاهای برنامه» (same rows as app crashes). */
function assistant_log_error(string $what): void
{
    try {
        $msg = mb_substr('Smart assistant: ' . $what, 0, 480);
        q('INSERT INTO crashes (hash, message, stack, platform, versions, devices, count, users, first_at, last_at, resolved)
           VALUES (?, ?, NULL, ?, ?, ?, 1, 1, NOW(), NOW(), 0)
           ON DUPLICATE KEY UPDATE count = count + 1, last_at = NOW(), resolved = 0',
            [sha1('assistant|' . preg_replace('/\d+/', '#', $what)), $msg, 'server', 'server', '']);
    } catch (Throwable $e) {
    }
}

function assistant_routes(string $method, string $path): void
{
    if ($method !== 'POST' || $path !== '/assistant/chat') return;
    $u = need_user();
    if (!(bool)val('SELECT enabled FROM features WHERE k = ?', ['ai_assistant'])) fail(403, 'off', 'دستیار هوشمند فعلاً خاموشه');
    $today = (int)val('SELECT COUNT(*) FROM ai_log WHERE user_id = ? AND feature = ? AND at >= CURDATE()', [$u['id'], 'assistant']);
    if ($today >= (int)flag('ai_assistant_daily', '150')) fail(429, 'limit', 'سقف امروزِ دستیار هوشمند پر شده؛ فردا دوباره امتحان کن');
    $cap = (int)flag('ai_monthly_cap', '0');
    if ($cap > 0 && assistant_month_cost() >= $cap) fail(429, 'limit', 'سقف ماهانه‌ی هوش مصنوعی پر شده');

    $in = body();
    $msgs = is_array($in['messages'] ?? null) ? array_slice($in['messages'], -16) : [];
    $tools = is_array($in['tools'] ?? null) ? array_slice($in['tools'], 0, 16) : [];
    if (!$msgs) fail(422, 'bad_input', 'پیامی نیومد');
    if (strlen((string)json_encode($msgs, JSON_UNESCAPED_UNICODE)) > 60000) fail(413, 'too_large', 'گفتگو خیلی بلنده');
    // only the roles and fields the format knows (nothing else is passed on)
    $clean = [];
    foreach ($msgs as $m) {
        if (!is_array($m)) continue;
        $role = (string)($m['role'] ?? '');
        if (!in_array($role, ['user', 'assistant', 'tool'], true)) continue;
        $x = ['role' => $role, 'content' => mb_substr((string)($m['content'] ?? ''), 0, 8000)];
        if ($role === 'tool') $x['tool_call_id'] = mb_substr((string)($m['tool_call_id'] ?? ''), 0, 80);
        if ($role === 'assistant' && is_array($m['tool_calls'] ?? null)) $x['tool_calls'] = array_slice($m['tool_calls'], 0, 6);
        $clean[] = $x;
    }
    $lang = ($in['lang'] ?? '') === 'en' ? 'en' : 'fa';
    $sys = ASSISTANT_PROMPT . ($lang === 'en' ? ' The seller is speaking English now: answer in English.' : ' فروشنده الان فارسی حرف می‌زنه: فارسی جواب بده.')
        . ' تاریخ و ساعت الان: ' . date('Y-m-d H:i') . ' (تهران).';
    $ctx = mb_substr(trim((string)($in['context'] ?? '')), 0, 1500);
    if ($ctx !== '') $sys .= ' وضعیت الان برنامه: ' . $ctx;

    $mm = assistant_model();
    if (!$mm) {
        assistant_log_error('no model with a working key (set «assistant» in the AI page)');
        fail(503, 'no_model', 'هنوز مدلی برای دستیار تنظیم نشده');
    }
    [$model, $key] = $mm;
    $req = ['model' => $model['id'], 'max_tokens' => 500, 'messages' => array_merge([['role' => 'system', 'content' => $sys]], $clean)];
    if ($tools) {
        $req['tools'] = $tools;
        $req['tool_choice'] = 'auto';
    }
    $t0 = microtime(true);
    try {
        [$st, $b] = http_json('POST', assistant_url((string)$model['provider']), $req, ['Authorization: Bearer ' . $key]);
    } catch (Throwable $e) {
        assistant_log_error('no connection to ' . $model['provider'] . ': ' . $e->getMessage());
        fail(502, 'ai_failed', 'به سرویس هوش مصنوعی وصل نشد');
    }
    if ($st !== 200) {
        assistant_log_error($model['provider'] . '/' . $model['id'] . ' — ' . ai_err($st, $b));
        fail(502, 'ai_failed', $st === 429 ? 'سرویس هوش مصنوعی شلوغه؛ چند ثانیه دیگه' : 'دستیار هوشمند جواب نداد');
    }
    $msg = $b['choices'][0]['message'] ?? [];
    try {
        q('INSERT INTO ai_log (user_id, at, feature, model, tokens_in, tokens_out, n) VALUES (?, NOW(), ?, ?, ?, ?, 1)',
            [$u['id'], 'assistant', $model['id'], (int)($b['usage']['prompt_tokens'] ?? 0), (int)($b['usage']['completion_tokens'] ?? 0)]);
    } catch (Throwable $e) {
    }
    out(200, [
        'message' => ['content' => (string)($msg['content'] ?? ''), 'tool_calls' => is_array($msg['tool_calls'] ?? null) ? $msg['tool_calls'] : []],
        'ms' => (int)round((microtime(true) - $t0) * 1000),
    ]);
}

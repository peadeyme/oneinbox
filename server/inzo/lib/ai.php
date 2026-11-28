<?php
declare(strict_types=1);

/* One call to an AI provider. Used by the panel's "test model" (and later by the app's AI features). */

const AI_PROVIDERS = [
    'openai' => 'OpenAI',
    'anthropic' => 'Anthropic (Claude)',
    'gemini' => 'Google Gemini',
    'openrouter' => 'OpenRouter',
    'meta' => 'Meta (Muse Spark)',
    'avalai' => 'AvalAI (ایرانی)',
    'gapgpt' => 'GapGPT (ایرانی)',
];

/** Returns ['text' => ..., 'in' => tokens, 'out' => tokens, 'ms' => time]. Throws with a readable message. */
function ai_chat(string $provider, string $key, string $model, string $system, string $prompt): array
{
    $t0 = microtime(true);
    switch ($provider) {
        case 'openai':
        case 'openrouter':
        case 'meta':
        case 'avalai':
        case 'gapgpt':
            // Meta's Model API (Muse Spark) speaks the same format as OpenAI
            $url = match ($provider) {
                'openai' => 'https://api.openai.com/v1/chat/completions',
                'meta' => 'https://api.meta.ai/v1/chat/completions',
                // Iranian gateways, same format as OpenAI (no foreign card or VPN needed)
                'avalai' => 'https://api.avalai.ir/v1/chat/completions',
                'gapgpt' => 'https://api.gapgpt.app/v1/chat/completions',
                default => 'https://openrouter.ai/api/v1/chat/completions',
            };
            [$st, $b] = http_json('POST', $url, ['model' => $model, 'max_tokens' => 400, 'messages' => [['role' => 'system', 'content' => $system], ['role' => 'user', 'content' => $prompt]]],
                ['Authorization: Bearer ' . $key]);
            if ($st !== 200) throw new RuntimeException(ai_err($st, $b));
            return ['text' => (string)($b['choices'][0]['message']['content'] ?? ''), 'in' => (int)($b['usage']['prompt_tokens'] ?? 0), 'out' => (int)($b['usage']['completion_tokens'] ?? 0), 'ms' => (int)((microtime(true) - $t0) * 1000)];
        case 'anthropic':
            [$st, $b] = http_json('POST', 'https://api.anthropic.com/v1/messages', ['model' => $model, 'max_tokens' => 400, 'system' => $system, 'messages' => [['role' => 'user', 'content' => $prompt]]],
                ['x-api-key: ' . $key, 'anthropic-version: 2023-06-01']);
            if ($st !== 200) throw new RuntimeException(ai_err($st, $b));
            return ['text' => (string)($b['content'][0]['text'] ?? ''), 'in' => (int)($b['usage']['input_tokens'] ?? 0), 'out' => (int)($b['usage']['output_tokens'] ?? 0), 'ms' => (int)((microtime(true) - $t0) * 1000)];
        case 'gemini':
            $url = 'https://generativelanguage.googleapis.com/v1beta/models/' . rawurlencode($model) . ':generateContent';
            [$st, $b] = http_json('POST', $url, ['systemInstruction' => ['parts' => [['text' => $system]]], 'contents' => [['role' => 'user', 'parts' => [['text' => $prompt]]]]],
                ['x-goog-api-key: ' . $key]);
            if ($st !== 200) throw new RuntimeException(ai_err($st, $b));
            return ['text' => (string)($b['candidates'][0]['content']['parts'][0]['text'] ?? ''), 'in' => (int)($b['usageMetadata']['promptTokenCount'] ?? 0), 'out' => (int)($b['usageMetadata']['candidatesTokenCount'] ?? 0), 'ms' => (int)((microtime(true) - $t0) * 1000)];
    }
    throw new RuntimeException('سرویس‌دهنده‌ی ناشناخته');
}

function ai_err(int $status, array $b): string
{
    $m = $b['error']['message'] ?? $b['error'] ?? $b['message'] ?? '';
    if (is_array($m)) $m = json_encode($m, JSON_UNESCAPED_UNICODE);
    return "خطای $status" . ($m ? ': ' . mb_substr((string)$m, 0, 200) : '');
}

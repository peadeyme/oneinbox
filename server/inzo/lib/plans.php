<?php
declare(strict_types=1);

/*
 * What can be bought. Same ids and prices as the app (lib/data.dart):
 *   m3 / m6 / m12  = packages,   ai500 / ai1500 / ai5000 = extra AI messages.
 * Prices in toman. Change them here (and in the app) when pricing changes.
 */
const INZO_ITEMS = [
    'm3'     => ['title' => 'پکیج ۳ ماهه',        'price' => 2900000, 'months' => 3,  'ai_month' => 800,  'ai' => 0],
    'm6'     => ['title' => 'پکیج ۶ ماهه',        'price' => 5200000, 'months' => 6,  'ai_month' => 1000, 'ai' => 0],
    'm12'    => ['title' => 'پکیج ۱۲ ماهه',       'price' => 9500000, 'months' => 12, 'ai_month' => 1500, 'ai' => 0],
    'ai500'  => ['title' => '۱٫۲۵ میلیون توکن هوش مصنوعی (حدود ۵۰۰ پیام)',   'price' => 450000,  'months' => 0,  'ai_month' => 0,    'ai' => 500],
    'ai1500' => ['title' => '۳٫۷۵ میلیون توکن هوش مصنوعی (حدود ۱٬۵۰۰ پیام)', 'price' => 1200000, 'months' => 0,  'ai_month' => 0,    'ai' => 1500],
    'ai5000' => ['title' => '۱۲٫۵ میلیون توکن هوش مصنوعی (حدود ۵٬۰۰۰ پیام)', 'price' => 3500000, 'months' => 0,  'ai_month' => 0,    'ai' => 5000],
    // ready-reply packs for the free personal tier: no price yet, so they stay off until the
    // admin panel gives them one (Plans page)
    'rp1000' => ['title' => '۱٬۰۰۰ پاسخ آماده', 'price' => 0, 'months' => 0, 'ai_month' => 0, 'ai' => 0, 'replies' => 1000],
    'rp5000' => ['title' => '۵٬۰۰۰ پاسخ آماده', 'price' => 0, 'months' => 0, 'ai_month' => 0, 'ai' => 0, 'replies' => 5000],
    // the shop website (site builder): its own end date, bought only with a subscription running
    'site3'  => ['title' => 'سایت فروشگاه ۳ ماهه',  'price' => 2100000, 'months' => 0, 'ai_month' => 0, 'ai' => 0, 'site_months' => 3],
    'site6'  => ['title' => 'سایت فروشگاه ۶ ماهه',  'price' => 3600000, 'months' => 0, 'ai_month' => 0, 'ai' => 0, 'site_months' => 6],
    'site12' => ['title' => 'سایت فروشگاه ۱۲ ماهه', 'price' => 6000000, 'months' => 0, 'ai_month' => 0, 'ai' => 0, 'site_months' => 12],
];

/**
 * AI amounts are counted in «message» units of 2,500 tokens and shown as tokens:
 * 800 → «۲ میلیون توکن». $about adds «(حدود ۸۰۰ پیام)».
 */
function ai_tokens_fa(int $units, bool $about = false): string
{
    $t = $units * 2500;
    $num = fn(float $v) => fa_digits(str_replace('.', '٫', rtrim(rtrim(number_format($v, 2, '.', ''), '0'), '.')));
    $s = $t >= 1000000 ? $num($t / 1000000) . ' میلیون توکن' : ($t >= 1000 ? $num($t / 1000) . ' هزار توکن' : fa_digits((string)$t) . ' توکن');
    return $about ? $s . ' (حدود ' . fa_digits(number_format($units)) . ' پیام)' : $s;
}

/** The shop website may be online: its own plan, or the free trial (which includes it). */
function site_active(array $u): bool
{
    if (!empty($u['site_ends']) && strtotime((string)$u['site_ends']) > time()) return true;
    return ($u['plan_id'] ?? '') === 'trial' && strtotime((string)$u['sub_ends']) > time();
}

/** When the shop website's time ends (its plan, or the trial's end), or null. */
function site_until(array $u): ?int
{
    $t = !empty($u['site_ends']) ? strtotime((string)$u['site_ends']) : 0;
    if (($u['plan_id'] ?? '') === 'trial') $t = max($t, (int)strtotime((string)$u['sub_ends']));
    return $t > 0 ? $t : null;
}

/** Free personal tier: a personal account with no package (or trial) running. */
function personal_free(array $u): bool
{
    return ($u['mode'] ?? '') === 'personal' && strtotime((string)$u['sub_ends']) <= time();
}

/** May use the app's paid parts (AI, connecting Instagram/WhatsApp): a package, the trial, or free personal. */
function can_use(array $u): bool
{
    return strtotime((string)$u['sub_ends']) > time() || personal_free($u);
}

/** Ready replies a month on the free personal tier (business packages: no limit). */
function personal_replies(): int
{
    return max(0, (int)flag('personal_replies', '500'));
}

/** Changes made in the admin panel (Plans page): price, sale price, AI quota, on/off. */
function price_overrides(): array
{
    static $o = null;
    if ($o === null) {
        $o = json_decode(flag('prices', '{}'), true);
        if (!is_array($o)) $o = [];
    }
    return $o;
}

function item(string $id): ?array
{
    if (!isset(INZO_ITEMS[$id])) return null;
    $it = INZO_ITEMS[$id] + ['id' => $id, 'active' => true, 'list' => INZO_ITEMS[$id]['price'], 'replies' => 0, 'site_months' => 0];
    $o = price_overrides()[$id] ?? [];
    if (isset($o['price']) && (int)$o['price'] > 0) $it['price'] = $it['list'] = (int)$o['price'];
    if (isset($o['ai_month']) && $it['months'] > 0) $it['ai_month'] = max(0, (int)$o['ai_month']);
    if (isset($o['active'])) $it['active'] = (bool)$o['active'];
    // nothing is sold for 0
    if ($it['price'] <= 0) $it['active'] = false;
    // a sale price shows the list price struck through in the app and on the pay page
    if (!empty($o['sale']) && (int)$o['sale'] > 0 && (int)$o['sale'] < $it['price']
        && (empty($o['sale_until']) || strtotime((string)$o['sale_until']) > time())) {
        $it['price'] = (int)$o['sale'];
        $it['sale_until'] = $o['sale_until'] ?? null;
    }
    return $it;
}

/** Everything the app shows on its subscription screen. */
function catalog(): array
{
    $out = [];
    foreach (array_keys(INZO_ITEMS) as $id) {
        $it = item($id);
        // site plans are listed apart (site_catalog): older apps would show them as packs
        if (!$it['active'] || $it['site_months'] > 0) continue;
        $out[] = ['id' => $id, 'title' => $it['title'], 'price' => $it['price'], 'list' => $it['list'], 'months' => $it['months'],
            'aiPerMonth' => $it['ai_month'], 'ai' => $it['ai'], 'replies' => $it['replies'], 'saleUntil' => $it['sale_until'] ?? null];
    }
    return $out;
}

/** The shop website's plans. */
function site_catalog(): array
{
    $out = [];
    foreach (array_keys(INZO_ITEMS) as $id) {
        $it = item($id);
        if (!$it['active'] || $it['site_months'] <= 0) continue;
        $out[] = ['id' => $id, 'title' => $it['title'], 'price' => $it['price'], 'list' => $it['list'], 'months' => $it['site_months'], 'saleUntil' => $it['sale_until'] ?? null];
    }
    return $out;
}

/** AI messages per month for a plan id ('trial' included). */
function plan_ai_month(string $planId): int
{
    if ($planId === 'trial') return (int)cfg('trial_ai', 50);
    if ($planId === 'personal') return max(0, (int)flag('personal_ai', '80'));
    return (int)(item($planId)['ai_month'] ?? 0);
}

function plan_title(string $planId): string
{
    return $planId === 'trial' ? 'دوره‌ی آزمایشی' : (INZO_ITEMS[$planId]['title'] ?? $planId);
}

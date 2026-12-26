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
    // 26-12: «اشتراک + سایت»: both at once, cheaper. The price always follows the two plans in it
    // (pack_percent off, Plans page), so it can't end up dearer than buying them apart.
    'pack3'  => ['title' => 'اشتراک + سایت ۳ ماهه',  'price' => 0, 'months' => 3,  'ai_month' => 0, 'ai' => 0, 'site_months' => 3,  'of' => ['m3', 'site3']],
    'pack6'  => ['title' => 'اشتراک + سایت ۶ ماهه',  'price' => 0, 'months' => 6,  'ai_month' => 0, 'ai' => 0, 'site_months' => 6,  'of' => ['m6', 'site6']],
    'pack12' => ['title' => 'اشتراک + سایت ۱۲ ماهه', 'price' => 0, 'months' => 12, 'ai_month' => 0, 'ai' => 0, 'site_months' => 12, 'of' => ['m12', 'site12']],
];

/** How much cheaper the two together are. */
function pack_percent(): int
{
    return max(0, min(60, (int)flag('pack_percent', '10')));
}

/** Days a closed shop site (and its pictures) is kept, always counted from the day it closed. */
const SITE_KEEP_DAYS = 30;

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
    if (isset($it['of'])) {
        [$a, $b] = array_map('item', $it['of']);
        $it['list'] = $a['list'] + $b['list'];
        $it['price'] = (int)(round(($a['price'] + $b['price']) * (100 - pack_percent()) / 100 / 10000) * 10000);
        $it['ai_month'] = $a['ai_month'];
        $it['active'] = $a['active'] && $b['active'] && (!isset($o['active']) || $o['active']) && pack_percent() > 0;
        return $it;
    }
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
        if (!$it['active'] || $it['site_months'] <= 0 || $it['months'] > 0) continue;
        $out[] = ['id' => $id, 'title' => $it['title'], 'price' => $it['price'], 'list' => $it['list'], 'months' => $it['site_months'], 'saleUntil' => $it['sale_until'] ?? null];
    }
    return $out;
}

/** «اشتراک + سایت». */
function pack_catalog(): array
{
    $out = [];
    foreach (INZO_ITEMS as $id => $base) {
        if (!isset($base['of'])) continue;
        $it = item($id);
        if ($it['active']) $out[] = ['id' => $id, 'title' => $it['title'], 'price' => $it['price'], 'list' => $it['list'], 'months' => $it['months'], 'percent' => pack_percent()];
    }
    return $out;
}

/** A month and a day: the most a pack gives for free so that both end together. */
const PACK_JOIN_DAYS = 31;

/**
 * When the subscription and the website end after buying this: [sub, site] (0 = untouched).
 * Each goes on from the time it still has. A pack brings the two to one date (the later one)
 * when they're a month apart or less; further apart, each keeps its own: no paid day is taken
 * away, and no months are given for free.
 */
function pack_dates(array $u, array $it): array
{
    $sub = $site = 0;
    if ($it['months'] > 0) {
        $running = $u['plan_id'] !== 'trial' && sub_active($u);
        $sub = (int)strtotime('+' . $it['months'] . ' months', $running ? (int)strtotime((string)$u['sub_ends']) : time());
    }
    if ($it['site_months'] > 0) {
        $site = (int)strtotime('+' . $it['site_months'] . ' months', max(time(), !empty($u['site_ends']) ? (int)strtotime((string)$u['site_ends']) : 0));
    }
    if ($sub && $site && abs($sub - $site) <= PACK_JOIN_DAYS * 86400) $sub = $site = max($sub, $site);
    return [$sub, $site];
}

/** The part of a purchase that belongs to the shop website (0 for anything else). */
function site_share(string $id, int $amount): int
{
    $b = INZO_ITEMS[$id] ?? null;
    if (!$b || empty($b['site_months'])) return 0;
    if (!isset($b['of'])) return $amount;
    $s = item($b['of'][1])['list'];
    return (int)round($amount * $s / max(1, $s + item($b['of'][0])['list']));
}

/**
 * How the shop website stands: state 'trial' | 'active' | 'closed' | 'none', when its time ends,
 * and for a closed one that was built: when it's erased.
 */
function site_state(array $u): array
{
    $until = site_until($u);
    $shop = row('SELECT closed_at, published FROM shops WHERE owner_id = ?', [$u['id']]);
    $paid = !empty($u['site_ends']) && strtotime((string)$u['site_ends']) > time();
    $state = site_active($u) ? ($paid ? 'active' : 'trial') : ($shop || $until ? 'closed' : 'none');
    $erase = null;
    if ($state === 'closed' && $shop) $erase = (!empty($shop['closed_at']) ? (int)strtotime((string)$shop['closed_at']) : max(time() - 3600, $until ?? 0)) + SITE_KEEP_DAYS * 86400;
    return ['state' => $state, 'until' => $until, 'erase' => $erase, 'built' => (bool)$shop];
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

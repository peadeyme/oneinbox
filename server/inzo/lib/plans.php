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
    'ai500'  => ['title' => '۵۰۰ پیام هوش مصنوعی',   'price' => 450000,  'months' => 0,  'ai_month' => 0,    'ai' => 500],
    'ai1500' => ['title' => '۱٬۵۰۰ پیام هوش مصنوعی', 'price' => 1200000, 'months' => 0,  'ai_month' => 0,    'ai' => 1500],
    'ai5000' => ['title' => '۵٬۰۰۰ پیام هوش مصنوعی', 'price' => 3500000, 'months' => 0,  'ai_month' => 0,    'ai' => 5000],
];

function item(string $id): ?array
{
    return isset(INZO_ITEMS[$id]) ? INZO_ITEMS[$id] + ['id' => $id] : null;
}

/** AI messages per month for a plan id ('trial' included). */
function plan_ai_month(string $planId): int
{
    if ($planId === 'trial') return (int)cfg('trial_ai', 50);
    return (int)(INZO_ITEMS[$planId]['ai_month'] ?? 0);
}

function plan_title(string $planId): string
{
    return $planId === 'trial' ? 'دوره‌ی آزمایشی' : (INZO_ITEMS[$planId]['title'] ?? $planId);
}

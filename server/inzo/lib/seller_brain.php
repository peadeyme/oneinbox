<?php
declare(strict_types=1);

/*
 * What the smart seller knows and how it's kept honest (24-12). The app has the same three parts
 * in lib/ai/seller_brain.dart, and both read the same rules file (seller_rules.json, K8);
 * server/tests/fixtures/seller_cases.json is checked against both.
 *  - seller_rules / seller_words: how it talks, its actions, the words it knows
 *  - find_rank / find_pick: which products fit what the customer says, out of all of them (L1, L2)
 *  - guard_check / guard_strip: every price and promise must be in the shop's own data (L13)
 *  - memory_clean: what may be remembered of a customer (L3)
 */

function seller_rules(): array
{
    static $j = null;
    return $j ??= json_decode((string)file_get_contents(__DIR__ . '/seller_rules.json'), true) ?: [];
}

function seller_re(string $k): string
{
    return '~' . str_replace('~', '\~', (string)seller_rules()['re'][$k]) . '~iu';
}

/** The whole instruction, from the parts both sides fill in (SellerRules.prompt in the app). */
function rules_prompt(array $x): string
{
    $r = seller_rules();
    $off = str_replace('{maxOff}', (string)$x['maxOff'], $r['off'][$x['maxOff'] > 0 ? 'yes' : 'no']);
    $greet = $r['greet'][$x['greeted'] ? 'later' : 'first'];
    $n = 0;
    $rules = [];
    foreach ($r['rules'] as $t) $rules[] = fa_digits((string)++$n) . '. ' . str_replace(['{off}', '{greet}'], [$off, $greet], $t);
    if (!empty($x['pair'])) $rules[] = fa_digits((string)++$n) . '. ' . $r[$x['pair'] === 'done' ? 'paired' : 'pair'];
    if (trim((string)($x['style'] ?? '')) !== '') $rules[] = fa_digits((string)++$n) . '. لحن همین فروشگاه: ' . trim((string)$x['style']);
    $l = [str_replace(['{store}', '{channel}', '{tone}'], [$x['store'], $x['channel'], $r['tones'][($x['tone'] ?? '') === 'formal' ? 'formal' : 'warm']], $r['intro']), 'قانون‌ها:', ...$rules, '',
        'محصولات (شناسه | اسم | قیمت | موجودی | عکس):', $x['products'] !== '' ? $x['products'] : '(هنوز محصولی ثبت نشده)'];
    if (($x['more'] ?? '') !== '') $l[] = $x['more'];
    foreach (['details' => "\nتوضیح کامل محصول‌هایی که الان حرفشونه:\n", 'ships' => "\nروش‌های ارسال: ", 'facts' => "\nاطلاعات فروشگاه: ", 'answers' => "\nجواب‌های فروشگاه (خود فروشنده گفته):\n",
        'about' => "\nاین مشتری: ", 'state' => "\nوضعیت همین مشتری: "] as $k => $h) if (($x[$k] ?? '') !== '') $l[] = $h . $x[$k];
    $l[] = "\nگفتگو:";
    $l[] = $x['talk'];
    $l[] = '';
    if (($x['fix'] ?? '') !== '') $l[] = $x['fix'] . "\n";
    foreach ($r['format'] as $t) $l[] = $t;
    foreach ($x['actions'] as $a) $l[] = $r['actions'][$a];
    return implode("\n", $l);
}

// ───────────── finding the product ─────────────

function find_digits(string $s): string
{
    return strtr($s, ['۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9', '٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4', '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9']);
}

function find_norm(string $s): string
{
    $s = mb_strtolower(find_digits($s));
    $s = (string)preg_replace('/[\x{064B}-\x{065F}\x{0670}\x{0640}]/u', '', $s);
    $s = strtr($s, ['ي' => 'ی', 'ك' => 'ک', 'ة' => 'ه', 'ۀ' => 'ه', 'أ' => 'ا', 'إ' => 'ا', 'آ' => 'ا']);
    return trim((string)preg_replace('/[^\p{L}\p{N}]+/u', ' ', $s));
}

function find_stem(string $w): string
{
    foreach (['هاتون', 'هایی', 'های', 'ها', 'تون', 'شون', 'مون', 'ای', 'ی'] as $e) {
        if (str_ends_with($w, $e) && mb_strlen($w) - mb_strlen($e) >= 3) return mb_substr($w, 0, mb_strlen($w) - mb_strlen($e));
    }
    return $w;
}

function find_tokens(string $s): array
{
    static $stop = null;
    $stop ??= array_flip(array_map('find_norm', seller_rules()['stop']));
    $out = [];
    foreach (explode(' ', find_norm($s)) as $w) if ($w !== '' && !isset($stop[$w]) && (mb_strlen($w) > 1 || ctype_digit($w))) $out[] = find_stem($w);
    return $out;
}

function find_lev(string $a, string $b): int
{
    $a = mb_str_split($a);
    $b = mb_str_split($b);
    if (abs(count($a) - count($b)) > 1) return 9;
    $prev = range(0, count($b));
    foreach ($a as $i => $ca) {
        $cur = [$i + 1];
        foreach ($b as $j => $cb) $cur[] = min($cur[$j] + 1, $prev[$j + 1] + 1, $prev[$j] + ($ca === $cb ? 0 : 1));
        $prev = $cur;
    }
    return (int)end($prev);
}

function find_match(string $a, string $b): float
{
    static $syn = null;
    $syn ??= array_map(fn($g) => array_map(fn($w) => find_stem(find_norm($w)), $g), seller_rules()['syn']);
    if ($a === $b) return 1;
    if (ctype_digit($a) || ctype_digit($b)) return 0;
    $n = min(mb_strlen($a), mb_strlen($b));
    if ($n >= 3 && (str_starts_with($a, $b) || str_starts_with($b, $a))) return 0.75;
    foreach ($syn as $g) if (in_array($a, $g, true) && in_array($b, $g, true)) return 0.7;
    if ($n >= 4 && find_lev($a, $b) <= 1) return 0.6;
    return 0;
}

function find_best(string $t, array $words): float
{
    $v = 0.0;
    foreach ($words as $w) {
        $v = max($v, find_match($t, (string)$w));
        if ($v >= 1) break;
    }
    return $v;
}

/** «زیر ۵۰۰» / «تا یه میلیون» → the most they want to pay (0 = not said). */
function find_budget(string $s): int
{
    $s = (string)preg_replace('/(?<=\d) (?=\d{3}(?!\d))/', '', find_norm($s));
    if (!preg_match('/(?:زیر|کمتر از|حداکثر|تا|under|below)\s*(\d+)\s*(هزار|میلیون|ملیون|k|m)?/u', $s, $m)) return 0;
    $n = (int)$m[1];
    $u = $m[2] ?? '';
    $v = str_starts_with($u, 'م') || $u === 'm' ? $n * 1000000 : ($u !== '' || $n < 10000 ? $n * 1000 : $n);
    return $v < 10000 ? 0 : $v;
}

/** One product of the pack as the finder sees it. */
function find_item(array $p): array
{
    $c = $s = [];
    $in = false;
    foreach ((array)($p['v'] ?? []) as $v) {
        if (($v['c'] ?? '') !== '') $c[$v['c']] = true;
        if (($v['s'] ?? '') !== '') $s[$v['s']] = true;
        if ((int)($v['n'] ?? 0) > 0) $in = true;
    }
    return ['id' => (string)$p['p'], 'name' => (string)$p['name'], 'category' => (string)($p['cat'] ?? ''), 'colors' => array_map('strval', array_keys($c)), 'sizes' => array_map('strval', array_keys($s)),
        'description' => (string)($p['desc'] ?? ''), 'price' => (int)($p['price'] ?? 0), 'inStock' => $in];
}

/** $said: [[words, weight], …], newest first → [[item, score], …], best first. */
function find_rank(array $all, array $said): array
{
    $q = [];
    $top = 0;
    foreach ($said as [$t, $w]) {
        foreach (find_tokens($t) as $k) if (!isset($q['t' . $k])) $q['t' . $k] = [$k, $w];
        if ($top === 0) $top = find_budget($t);
    }
    $out = [];
    foreach ($all as $i => $p) {
        $name = find_tokens($p['name']);
        $cat = find_tokens($p['category']);
        $desc = array_flip(array_map(fn($x) => 't' . $x, find_tokens($p['description'])));
        $colors = array_merge([], ...array_map('find_tokens', $p['colors']));
        $sizes = array_map('find_norm', $p['sizes']);
        $s = 0.0;
        foreach ($q as [$t, $w]) $s += $w * max(5 * find_best($t, $name), 3 * find_best($t, $cat), 2.5 * find_best($t, $colors), in_array($t, $sizes, true) ? 2.0 : 0.0, isset($desc['t' . $t]) ? 1.0 : 0.0);
        if ($s <= 0 && $top === 0) continue;
        if ($top > 0) $s += $p['price'] > 0 && $p['price'] <= $top ? 2 : -4;
        if ($s <= 0) continue;
        $out[] = [$p, $s + ($p['inStock'] ? 0.2 : 0), $i];
    }
    usort($out, fn($a, $b) => $b[1] <=> $a[1] ?: $a[2] - $b[2]);
    return array_map(fn($x) => [$x[0], $x[1]], $out);
}

/** What the model gets: the list, the ones being talked about with everything about them, and a line about the rest. */
function find_pick(array $all, array $said, array $keep = []): array
{
    $r = find_rank($all, $said);
    $best = $r ? $r[0][1] : 0.0;
    $about = [];
    foreach ($r as [$p, $s]) if ($s >= max(1.5, $best * 0.45) && count($about) < 4) $about[$p['id']] = $p;
    foreach ($all as $p) if (in_array($p['id'], $keep, true) && !isset($about[$p['id']])) $about = [$p['id'] => $p] + $about;
    $about = array_slice($about, 0, 5, true);
    if (count($all) <= 40) return ['list' => $all, 'about' => array_values($about), 'more' => ''];
    $ids = array_fill_keys(array_keys($about), true);
    foreach (array_slice($r, 0, 24) as [$p]) $ids[$p['id']] = true;
    if (count($r) < 8) foreach ($all as $p) {
        if (count($ids) >= 24) break;
        if ($p['inStock']) $ids[$p['id']] = true;
    }
    $cats = [];
    foreach ($all as $p) if (trim($p['category']) !== '') $cats[trim($p['category'])] = ($cats[trim($p['category'])] ?? 0) + 1;
    arsort($cats);
    $c = [];
    foreach (array_slice($cats, 0, 12, true) as $k => $n) $c[] = "$k ($n)";
    return ['list' => array_values(array_filter($all, fn($p) => isset($ids[$p['id']]))), 'about' => array_values($about),
        'more' => '(این‌ها نزدیک‌ترین‌هان. فروشگاه ' . count($all) . ' محصول داره' . ($c ? '؛ دسته‌ها: ' . implode('، ', $c) : '') . '.)'];
}

// ───────────── nothing the shop didn't say ─────────────

function guard_plain(string $s): string
{
    $s = strtr(find_digits($s), ["\u{200c}" => ' ', 'ي' => 'ی', 'ك' => 'ک']);
    $s = (string)preg_replace('/(?<=\d)[,٬،](?=\d{3})/u', '', $s);
    $s = (string)preg_replace('/(?<=\d)[.٫\/](?=\d)/u', '.', $s);
    return (string)preg_replace('/\s+/u', ' ', $s);
}

/** Every amount of money in it: each as the values it could mean («۸۵۰ تومن» = 850 or 850,000). */
function guard_amounts(string $t): array
{
    $out = [];
    preg_match_all('/(\d+(?:\.\d+)?)\s*(میلیون|ملیون|هزار)?(?:\s*و\s*(\d+)\s*هزار)?\s*(تومان|تومن|ت(?![\x{0600}-\x{06FF}])|ریال)?/u', guard_plain($t), $all, PREG_SET_ORDER);
    foreach ($all as $m) {
        $unit = $m[2] ?? '';
        $cur = $m[4] ?? '';
        $n = (float)$m[1];
        if ($unit === '' && $cur === '') {
            if (str_contains($m[1], '.') || $n < 10000 || $n > 999999999 || $m[1][0] === '0' || fmod($n, 500) != 0) continue;
            $out[] = [(int)$n];
            continue;
        }
        if ($unit === 'هزار' && $cur === '' && $n < 10) continue;
        $v = $n * (str_starts_with($unit, 'م') ? 1000000 : ($unit === '' ? 1 : 1000));
        if (($m[3] ?? '') !== '') $v += (int)$m[3] * 1000;
        if ($cur === 'ریال') $v /= 10;
        $o = [(int)round($v)];
        if ($unit === '' && $cur !== 'ریال' && $n < 10000) $o[] = (int)round($n * 1000);
        $out[] = $o;
    }
    return $out;
}

/** What's in the answer that the shop never said ([] = fine). $f: prices, ships, totals, maxOff, freeOver, text. */
function guard_check(string $reply, array $f): array
{
    $bad = [];
    $ok = array_merge($f['ships'] ?? [], $f['totals'] ?? [], ($f['freeOver'] ?? 0) > 0 ? [$f['freeOver']] : []);
    foreach ($f['prices'] as $p) {
        for ($k = 1; $k <= 5; $k++) $ok[] = $p * $k;
        foreach ($f['ships'] ?? [] as $s) $ok[] = $p + $s;
    }
    foreach (guard_amounts((string)($f['text'] ?? '')) as $a) $ok = array_merge($ok, $a);
    foreach (guard_amounts($reply) as $a) if (!array_intersect($a, $ok)) $bad[] = 'مبلغ ' . end($a);
    $t = guard_plain($reply);
    $facts = guard_plain((string)($f['text'] ?? ''));
    preg_match_all('/(\d+(?:\.\d+)?)\s*(?:٪|%|درصد)/u', $t, $ps);
    foreach ($ps[1] as $n) {
        $there = (bool)preg_match('/(?<!\d)' . preg_quote($n, '/') . '\s*(?:٪|%|درصد)/u', $facts);
        if (preg_match('/تخفیف|off/iu', $t) ? (float)$n > ($f['maxOff'] ?? 0) && !$there : !$there) $bad[] = $n . '٪';
    }
    preg_match_all('/(\d+)\s*(?:تا\s*(\d+)\s*)?(روز|ساعت|هفته)/u', $t, $ds, PREG_SET_ORDER);
    foreach ($ds as $m) {
        $n = $m[2] !== '' ? $m[2] : $m[1];
        if (!preg_match("/(?<!\\d)$n\\s*(?:روز|ساعت|هفته)|(?<!\\d)$n\\s*تا/u", $facts)) $bad[] = 'زمان «' . $m[0] . '»';
    }
    foreach (seller_rules()['promise'] as $x) {
        if (!preg_match('~' . $x['re'] . '~iu', $t)) continue;
        if ($x['why'] === 'ارسال رایگان' && ($f['freeOver'] ?? 0) > 0) continue;
        if (!array_filter($x['ok'], fn($w) => str_contains($facts, $w))) $bad[] = $x['why'];
    }
    if (preg_match('/(?<!\d)\d{4}[ \-]?\d{4}[ \-]?\d{4}[ \-]?\d{4}(?!\d)/', $t)) $bad[] = 'شماره کارت';
    return array_values(array_unique($bad));
}

/** The answer without the sentences that say what the shop never did. */
function guard_strip(string $reply, array $f): string
{
    $keep = [];
    foreach (preg_split('/(?<=[.!؟?\n])\s*/u', $reply) ?: [] as $p) if (trim($p) !== '' && !guard_check($p, $f)) $keep[] = $p;
    return trim(implode(' ', $keep));
}

function guard_retry(array $bad): string
{
    return 'جواب قبلی‌ت رد شد، چون این‌ها تو اطلاعات فروشگاه نیست: ' . implode('، ', $bad) . '. دوباره جواب بده، بدون هیچ عدد یا قولی که بالا نیومده.';
}

/** L3: only what they said about size, colour, taste and what they're waiting for. */
function memory_clean($raw): array
{
    $out = [];
    if (!is_array($raw)) return $out;
    foreach (['size', 'color', 'taste', 'waiting'] as $k) {
        $v = is_scalar($raw[$k] ?? null) ? trim((string)preg_replace('/\s+/u', ' ', (string)$raw[$k])) : '';
        if ($v === '' || $v === 'null' || mb_strlen($v) > 40) continue;
        if (preg_match('/\d{5,}|@|بیمار|باردار|حامله|سرطان|دیابت|قرص|دارو|طلاق|مجرد|متأهل|مذهب|خیابان|کوچه|پلاک|آدرس|حقوق|قرض|بدهی/u', find_digits($v))) continue;
        $out[$k] = $v;
    }
    // L9: the matching product it already offered (once per purchase)
    if (is_scalar($raw['paired'] ?? null) && preg_match('/^P\d{1,5}$/', (string)$raw['paired'])) $out['paired'] = (string)$raw['paired'];
    return $out;
}

function memory_line(array $m, string $bought = ''): string
{
    $l = [];
    foreach (['size' => 'سایز', 'color' => 'رنگ', 'taste' => 'سلیقه', 'waiting' => 'منتظر'] as $k => $n) if (($m[$k] ?? '') !== '') $l[] = "$n: " . $m[$k];
    if ($bought !== '') $l[] = 'قبلاً خریده: ' . $bought;
    return implode(' · ', $l);
}

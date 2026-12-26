<?php
declare(strict_types=1);

/* pay.inzochat.ir/buy?plan=m6 — buying from the website (inzo.chat):
   phone → SMS code → order summary (pay/index.php) → the bank gateway.
   The account is the phone number; the app signs in with the same number. */

require __DIR__ . '/../lib/bootstrap.php';
require __DIR__ . '/../lib/page.php';
require __DIR__ . '/view.php';

session_name('inzo_buy');
session_set_cookie_params(['lifetime' => 0, 'path' => '/', 'secure' => !empty($_SERVER['HTTPS']), 'httponly' => true, 'samesite' => 'Lax']);
session_start();

$site = 'https://inzo.chat/#pricing';
if (flag('web_sales', '0') !== '1') {
    pay_message('خرید از سایت به‌زودی', 'فروش از سایت هنوز باز نشده. همین روزها از داخل اپ Inzo یا همین‌جا می‌تونی بخری.', 'amber', $site, 'برگشت به سایت');
    exit;
}

$planId = (string)($_GET['plan'] ?? $_POST['plan'] ?? $_SESSION['plan'] ?? '');
$it = item($planId);
if (!$it || !$it['active']) {
    pay_message('این پکیج پیدا نشد', 'از صفحه‌ی قیمت‌ها یه پکیج رو انتخاب کن.', 'amber', $site, 'دیدن پکیج‌ها');
    exit;
}

$step = 'phone';
$error = null;
$post = ($_SERVER['REQUEST_METHOD'] ?? '') === 'POST';
$csrf = $_SESSION['csrf'] ??= random_token(16);
if ($post && !hash_equals($csrf, (string)($_POST['csrf'] ?? ''))) {
    $error = 'صفحه قدیمی شده بود؛ دوباره امتحان کن.';
    $post = false;
}

if ($post && ($_POST['do'] ?? '') === 'code') {
    $phone = normalize_phone((string)($_POST['phone'] ?? ''));
    $code = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', (string)($_POST['promo'] ?? '')));
    if (!$phone) {
        $error = 'شماره موبایل درست نیست.';
    } elseif ($e = login_code_send($phone, ($_POST['sms'] ?? '') !== '1', $via)) {
        $error = $e;
    } else {
        $_SESSION = ['csrf' => $csrf, 'plan' => $it['id'], 'phone' => $phone, 'promo' => $code, 'at' => time(), 'via' => $via];
        $step = 'verify';
    }
} elseif ($post && ($_POST['do'] ?? '') === 'verify' && !empty($_SESSION['phone']) && ($_SESSION['plan'] ?? '') === $it['id']) {
    $phone = (string)$_SESSION['phone'];
    $e = login_code_check($phone, (string)($_POST['code'] ?? ''));
    if ($e) {
        $error = $e[1];
        $step = in_array($e[0], ['expired', 'too_many'], true) ? 'phone' : 'verify';
    } else {
        $promo = (string)($_SESSION['promo'] ?? '');
        $u = user_sign_in($phone, $promo);
        if (!empty($u['suspended'])) {
            pay_message('حسابت معلق شده', 'برای پیگیری به پشتیبانی Inzo پیام بده: support@inzo.chat', 'red');
            exit;
        }
        if ($it['ai'] > 0 && !can_use($u)) {
            pay_message('اول اشتراک لازمه', 'بسته‌ی پیام اضافه فقط با اشتراک فعال خریدنیه. اول یکی از پکیج‌های اشتراک رو بخر.', 'amber', $site, 'دیدن پکیج‌ها');
            exit;
        }
        if ($it['site_months'] > 0 && $it['months'] > 0 && ($u['mode'] ?? 'business') !== 'business') {
            pay_message('برای حالت کسب‌وکاره', '«اشتراک + سایت» برای حالت کسب‌وکاره. اول توی اپ، حالت حسابت رو کسب‌وکار کن.', 'amber', $site, 'دیدن پکیج‌ها');
            exit;
        }
        if ($it['site_months'] > 0 && $it['months'] <= 0 && (!sub_active($u) || ($u['mode'] ?? 'business') !== 'business')) {
            pay_message('اول اشتراک لازمه', 'پلن سایت فروشگاه فقط با اشتراک فعال (حالت کسب‌وکار) خریدنیه. اول یکی از پکیج‌های اشتراک رو بخر.', 'amber', $site, 'دیدن پکیج‌ها');
            exit;
        }
        $token = checkout_create($u, $it, $promo, 'web');
        $_SESSION = ['csrf' => $csrf];
        header('Location: ' . rtrim((string)cfg('pay_url'), '/') . '/checkout?t=' . rawurlencode($token), true, 303);
        exit;
    }
} elseif (!empty($_SESSION['phone']) && ($_SESSION['plan'] ?? '') === $it['id'] && time() - (int)($_SESSION['at'] ?? 0) < 300 && !isset($_GET['edit'])) {
    $step = 'verify'; // refreshed the page while waiting for the code
}

page_head('خرید ' . $it['title'] . ' · Inzo', pay_css());
echo '<div class="wrap">';
pay_brand();
echo '<div class="card">';
echo '<div class="plan"><div><b>' . h($it['title']) . '</b>';
if ($it['months'] > 0) echo '<small>' . h(ai_tokens_fa((int)$it['ai_month'])) . ' هوش مصنوعی در ماه (حدود ' . fa_digits(number_format($it['ai_month'])) . ' پیام) · همه‌ی امکانات' . ($it['site_months'] > 0 ? ' · سایت فروشگاه' : '') . '</small>';
elseif ($it['site_months'] > 0) echo '<small>سایت فروشگاه با ۸ قالب · روی اسم خودت</small>';
else echo '<small>بسته‌ی توکن اضافه · تا پایان اشتراک</small>';
echo '</div><div class="p">' . money_fa((int)$it['price']) . '</div></div>';
if ($error) echo '<div class="err" style="margin-top:12px">' . h($error) . '</div>';

$hidden = '<input type="hidden" name="csrf" value="' . h($csrf) . '"><input type="hidden" name="plan" value="' . h($it['id']) . '">';
if ($step === 'phone') {
    echo '<form method="post" autocomplete="on">' . $hidden . '<input type="hidden" name="do" value="code">';
    echo '<label for="phone">شماره موبایل</label><input id="phone" name="phone" class="ltr-input" inputmode="tel" autocomplete="tel" placeholder="09xx xxx xxxx" required value="' . h((string)($_SESSION['phone'] ?? '')) . '" style="direction:ltr;text-align:center;font-size:18px">';
    echo '<label for="promo">کد تخفیف یا معرف (اختیاری)</label><input id="promo" name="promo" autocomplete="off" style="direction:ltr;text-align:center;text-transform:uppercase">';
    echo '<button class="btn" type="submit" style="margin-top:16px">دریافت کد تأیید</button></form>';
    echo '<p class="hint">اشتراک روی همین شماره فعال می‌شه؛ توی اپ Inzo هم با همین شماره وارد شو.</p>';
} else {
    echo '<form method="post" autocomplete="one-time-code">' . $hidden . '<input type="hidden" name="do" value="verify">';
    if (($_SESSION['via'] ?? '') === 'bot') {
        echo '<label for="code">کد ورود رو برات توی ربات تلگرام اینزو (<span class="ltr">@' . h(tg_username()) . '</span>) فرستادیم</label>';
    } else {
        echo '<label for="code">کدی که به <span class="ltr">' . h(fa_digits((string)$_SESSION['phone'])) . '</span> پیامک شد</label>';
    }
    echo '<input id="code" name="code" class="code" inputmode="numeric" autocomplete="one-time-code" maxlength="6" required autofocus>';
    echo '<button class="btn" type="submit" style="margin-top:16px">ادامه</button></form>';
    if (($_SESSION['via'] ?? '') === 'bot') {
        // no access to Telegram right now: the same number by SMS
        echo '<form method="post">' . $hidden . '<input type="hidden" name="do" value="code"><input type="hidden" name="sms" value="1"><input type="hidden" name="phone" value="' . h((string)$_SESSION['phone']) . '"><input type="hidden" name="promo" value="' . h((string)($_SESSION['promo'] ?? '')) . '">';
        echo '<button class="linkbtn" type="submit">به تلگرام دسترسی ندارم؛ با پیامک بفرست</button></form>';
    }
    echo '<a class="linkbtn" style="text-align:center" href="?plan=' . h(rawurlencode($it['id'])) . '&edit=1">تغییر شماره یا ارسال دوباره</a>';
}
echo '</div><p class="hint"><a href="https://inzo.chat">inzo.chat</a> · پرداخت امن با ' . pay_gateway_fa() . '</p></div>';
page_foot();

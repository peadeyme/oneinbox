سرور Inzo — نسخه‌ی ۱
=====================

پوشه‌ها:
  config.sample.php  → یک کپی به اسم config.php بساز و پرش کن (رمزها فقط این‌جا)
  lib/               → کد مشترک (از اینترنت در دسترس نیست)
  install/schema.sql → جدول‌های دیتابیس؛ یک‌بار در phpMyAdmin ایمپورت کن
  api/               → ریشه‌ی api.inzochat.ir   (برنامه با این حرف می‌زنه)
  pay/               → ریشه‌ی pay.inzochat.ir   (صفحه‌ی پرداخت زرین‌پال)
  admin/             → ریشه‌ی admin.inzochat.ir (پنل مدیریت)
  shop/              → ریشه‌ی inzoshop.ir و *.inzoshop.ir  (سایت فروشگاه‌ها: اسم.inzoshop.ir)
                       در cPanel › Subdomains یه ساب‌دامین shop بساز و Document Root رو بذار روی inzo/shop
                       دامنه‌ی اختصاصی فروشنده: در cPanel › Aliases (یا Addon Domains با همون ریشه‌ی inzo/shop) اضافه‌ش کن

این پوشه (inzo) رو کنار public_html بذار، نه داخلش.

تست سریع بعد از نصب:
  https://api.inzochat.ir/config   → باید یه متن JSON نشون بده
  https://admin.inzochat.ir/?p=hash → ساخت رمز پنل (فقط بار اول)
  https://admin.inzochat.ir        → ورود به پنل

حالت تست:
  sms_provider = 'log'   → پیامک نمی‌ره؛ کد ورود تو پنل › کدهای ورود دیده می‌شه
  zibal_sandbox = true    → پرداخت آزمایشی زیبال، پولی کم نمی‌شه
  zarinpal_sandbox = true → پرداخت آزمایشی زرین‌پال (اگه pay_gateway = 'zarinpal' باشه)

استوری و عکس پیام‌های اینزو (پنل › پیام به کاربرها):
  فایل‌ها توی storage/inzo_media ذخیره می‌شن.
  برای ویدیوی استوری (تا ۲۰ مگ) در cPanel › Select PHP Version › Options
  مقدار post_max_size رو حداقل 32M بذار (برای عکس 8M کافیه).

نگهداری اطلاعات (cron.php هر ساعت):
  حذف‌ها ۱۵ روز، سوابق تغییر و ورود و تیم ۶ ماه، سفارش‌های سایت ۷ روز بعد از رسیدن به اپ.
  «حفظ داده برای دستور قضایی» در پنل › کاربر، جلوی پاک شدن اطلاعات همون حساب رو می‌گیره.
  اطلاعات همگام‌شده رمز شده نگه داشته می‌شه؛ کلید هر فروشگاه جدا و قفل‌شده با کلید سرور (storage/keys) نگه داشته می‌شه.
  برای عضو تیم، سرور همون لحظه و فقط توی حافظه بازش می‌کنه تا چیزی که اجازه نداره برداشته بشه.

── امنیت (۰.۸۳) ──
  ۱) review_code رو توی config.php عوض کن (خالی یا 12345 = هیچ‌کس با شماره‌ی آزمایشی وارد نمی‌شه) و همونو توی App Store Connect بنویس.
  ۲) تا درگاه آزمایشیه، پرداخت چیزی رو فعال نمی‌کنه؛ برای امتحان، شماره‌ی خودت رو بذار:  'test_phones' => ['0912...'],
  ۳) اولین ورود به پنل: مدیر کل و مالی باید ورود دومرحله‌ای رو روشن کنن (Google Authenticator).
     گوشی گم شد؟ این خط رو موقت بذار توی config.php و بعد پاکش کن:  'admin_2fa_off' => 'نام کاربری',
  ۴) پوشه‌ی storage خودش قفل می‌شه (فایل .htaccess). داشبورد پنل هر چیزی که مونده باشه رو قرمز نشون می‌ده.

── اینستاگرام مستقیم از متا (اپ متای خود اینزو) ──
در config.php:
  'meta_app_id'       => App ID (developers.facebook.com › اپ Inzo › App settings › Basic)
  'meta_app_secret'   => App secret (همون صفحه؛ فقط اینجا، هیچ‌وقت توی چت)
  'meta_config_id'    => Configuration ID (Use cases › Instagram › Customize)
  'meta_verify_token' => یه متن تصادفی بلند؛ همین رو توی فرم Webhook متا هم می‌نویسن
  'ig_provider'       => 'meta'   (اتصال‌های جدید اینستاگرام از راه متا؛ 'zernio' = مثل قبل)
آدرس‌هایی که توی متا ثبت می‌شن:
  Redirect URL:  https://api.inzochat.ir/meta/callback
  Webhook URL:   https://api.inzochat.ir/meta/webhook   (فیلدهای messages و comments)
تا App Review انجام نشده، فقط حساب‌هایی که توی اپ متا نقش دارن (مثل تستر inzo.chat) وصل می‌شن.
خطاهای متا توی پنل › «پاسخ‌های اخیر Zernio» با پیشوند «meta» دیده می‌شن.

── v72 (اپ ۰.۸۶) ──
  ۱) همه‌ی فایل‌ها رو جای قبلی‌ها بریز؛ به config.php و storage دست نزن. جدول‌ها خودشون ساخته می‌شن.
  ۲) seller-cron.php هر دقیقه لازمه (فروشنده وقتی اینزو بسته‌ست، پرداخت‌های آنلاین سایت‌ها). cron.php مثل قبل هر ساعت.
  ۳) درگاه خود فروشنده: کد پذیرنده رو خود فروشنده توی اپ وارد می‌کنه و قفل‌شده می‌مونه؛ توی config چیزی لازم نیست.
     زیبال ممکنه آی‌پی این سرور رو بخواد؛ اگه چیزی که به فروشنده نشون می‌ده درست نبود، server_ip رو توی config.php بذار.

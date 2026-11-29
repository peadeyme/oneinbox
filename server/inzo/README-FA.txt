سرور Inzo — نسخه‌ی ۱
=====================

پوشه‌ها:
  config.sample.php  → یک کپی به اسم config.php بساز و پرش کن (رمزها فقط این‌جا)
  lib/               → کد مشترک (از اینترنت در دسترس نیست)
  install/schema.sql → جدول‌های دیتابیس؛ یک‌بار در phpMyAdmin ایمپورت کن
  api/               → ریشه‌ی api.inzochat.ir   (برنامه با این حرف می‌زنه)
  pay/               → ریشه‌ی pay.inzochat.ir   (صفحه‌ی پرداخت زرین‌پال)
  admin/             → ریشه‌ی admin.inzochat.ir (پنل مدیریت)

این پوشه (inzo) رو کنار public_html بذار، نه داخلش.

تست سریع بعد از نصب:
  https://api.inzochat.ir/config   → باید یه متن JSON نشون بده
  https://admin.inzochat.ir/?p=hash → ساخت رمز پنل (فقط بار اول)
  https://admin.inzochat.ir        → ورود به پنل

حالت تست:
  sms_provider = 'log'   → پیامک نمی‌ره؛ کد ورود تو پنل › کدهای ورود دیده می‌شه
  zarinpal_sandbox = true → پرداخت آزمایشی، پولی کم نمی‌شه

استوری و عکس پیام‌های اینزو (پنل › پیام به کاربرها):
  فایل‌ها توی storage/inzo_media ذخیره می‌شن.
  برای ویدیوی استوری (تا ۲۰ مگ) در cPanel › Select PHP Version › Options
  مقدار post_max_size رو حداقل 32M بذار (برای عکس 8M کافیه).

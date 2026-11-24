# Inzo Admin — پنل مدیریت اینزو

نسخه‌ی ۰٫۱ — با داده‌ی نمونه، بدون سرور.

## اجرا روی کامپیوتر
```
npm install
npm run dev        # http://localhost:5173
npm run build      # خروجی در پوشه‌ی dist (قابل آپلود روی هر هاست)
```

## ساختار
- `src/api/types.ts` — شکل همه‌ی داده‌ها (سرور باید دقیقاً همین‌ها رو برگردونه)
- `src/api/config.ts` — پلن‌ها، قیمت‌ها، کارمزد بازار/مایکت/درگاه، نرخ مالیات، دسته‌های هزینه، نقش‌ها
- `src/api/mock/` — سرور ساختگی داخل مرورگر (داده در localStorage)
- `src/api/index.ts` — تنها جایی که برای اتصال به سرور واقعی عوض می‌شه
- `src/pages/` — صفحه‌ها

## اتصال به سرور (بعداً)
هر تابع در `src/api/mock/index.ts` یک endpoint می‌شه، مثلاً:

| تابع | endpoint |
|---|---|
| login / me / logout | `POST /admin/auth/login` · `GET /admin/me` |
| dashboard / cohorts | `GET /admin/dashboard` · `GET /admin/cohorts` |
| report(from,to,gran) | `GET /admin/finance/report?from&to&gran` |
| txs(filter) | `GET /admin/finance/txs?...` |
| addExpense / deleteTx / refund | `POST /admin/finance/expenses` · `DELETE /admin/finance/txs/:id` · `POST /admin/finance/txs/:id/refund` |
| stores / store | `GET /admin/stores?...` · `GET /admin/stores/:id` |
| extend / gift / suspend / unsuspend / setNote | `POST /admin/stores/:id/{extend,gift,suspend,unsuspend,note}` |
| ai / addProvider / toggleProvider / removeProvider / saveModel / setRoute / saveAiSettings / testModel | `/admin/ai/...` |
| tickets / reply / assign / setTicketStatus | `/admin/tickets/...` |
| coupons / addCoupon / toggleCoupon | `/admin/coupons/...` |
| team / saveAdmin / audit | `/admin/team` · `/admin/audit` |

قوانین امنیتی سرور:
- کلیدهای API مدل‌ها فقط روی سرور، رمزنگاری‌شده؛ به پنل فقط شکل پوشیده برمی‌گرده؛ اپ موبایل هیچ‌وقت کلید نمی‌بینه.
- دسترسی هر نقش روی سرور هم چک بشه، نه فقط در ظاهر پنل.
- هر تغییر در audit ثبت بشه و قابل حذف نباشه.
- ورود ادمین با رمز + کد دومرحله‌ای.

نرخ کارمزد بازار/مایکت/اپ استور و مالیات در `config.ts` نمونه‌اند؛ قبل از استفاده‌ی واقعی با قرارداد فعلی چک بشن.

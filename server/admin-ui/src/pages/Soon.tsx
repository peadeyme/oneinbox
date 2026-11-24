import { Icon } from '../components/ui';

const TEXT = {
  ai: {
    title: 'مدل‌های هوش مصنوعی',
    lines: ['کلید سرویس‌دهنده‌ها (رمزنگاری‌شده روی سرور)', 'انتخاب مدل اصلی و پشتیبان برای هر قابلیت: پاسخ خودکار، فروشنده، دستیار، تبدیل پست به محصول', 'قیمت هر مدل، مصرف روزانه، سقف هزینه‌ی ماهانه و هشدار', 'تست یک مدل با پیام نمونه'],
    when: 'وقتی هوش مصنوعی واقعی به برنامه وصل بشه، این بخش با مصرف و هزینه‌ی واقعی روشن می‌شه.',
  },
  support: {
    title: 'پشتیبانی',
    lines: ['تیکت‌های کاربرها از داخل برنامه', 'تخصیص به اعضای تیم پشتیبانی', 'پاسخ، بستن و پیگیری', 'دیدن پرونده‌ی کاربر کنار هر تیکت'],
    when: 'وقتی بخش «پشتیبانی» به برنامه اضافه بشه، تیکت‌ها این‌جا میان.',
  },
};

export default function Soon({ kind }: { kind: 'ai' | 'support' }) {
  const t = TEXT[kind];
  return (
    <>
      <div className="top"><div><h1>{t.title}</h1><div className="sub small">به‌زودی</div></div></div>
      <div className="card" style={{ maxWidth: 640 }}>
        <div className="row" style={{ gap: 12, marginBottom: 10 }}><span className="pill p-mute">به‌زودی</span><span className="small sub">داده‌ی ساختگی نشون نمی‌دیم؛ این بخش با داده‌ی واقعی باز می‌شه.</span></div>
        <h3 style={{ marginBottom: 6 }}>چی این‌جا میاد</h3>
        {t.lines.map((l) => <div key={l} className="row small" style={{ padding: '5px 0' }}><span className="good" style={{ display: 'flex' }}><Icon.plus /></span><span>{l}</span></div>)}
        <div className="small sub" style={{ marginTop: 12 }}>{t.when}</div>
      </div>
    </>
  );
}

// K2 (17-12): Inzo's home-screen widgets on Android. The app writes one JSON ("inzo") into
// home_widget's shared preferences; these draw it. Copied into the project by
// tool/android_setup.py (package com.peadey.inzo).
package com.peadey.inzo

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject

object InzoW {
    private const val PREFS = "HomeWidgetPreferences"

    fun data(c: Context): JSONObject = try {
        JSONObject(c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("inzo", null) ?: "{}")
    } catch (e: Exception) { JSONObject() }

    fun confirmed(c: Context): Set<String> =
        (c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("pendingConfirms", "") ?: "").split(",").filter { it.isNotEmpty() }.toSet()

    fun addConfirm(c: Context, id: String) {
        val p = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val s = confirmed(c) + id
        p.edit().putString("pendingConfirms", s.joinToString(",")).apply()
    }

    fun num(n: Long, fa: Boolean): String {
        val s = String.format("%,d", n).replace(',', '٬')
        return if (!fa) s.replace('٬', ',') else s.map { ch -> if (ch in '0'..'9') ('۰' + (ch - '0')) else ch }.joinToString("")
    }

    fun ago(m: Int, fa: Boolean): String = when {
        m < 60 -> if (fa) "${num(maxOf(m, 1).toLong(), true)} د" else "${maxOf(m, 1)}m"
        m < 1440 -> if (fa) "${num((m / 60).toLong(), true)} س" else "${m / 60}h"
        else -> if (fa) "${num((m / 1440).toLong(), true)} روز" else "${m / 1440}d"
    }

    fun open(c: Context, url: String, code: Int): PendingIntent {
        val i = Intent(Intent.ACTION_VIEW, Uri.parse(url)).setPackage(c.packageName).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(c, code, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    fun updateAll(c: Context) {
        val m = AppWidgetManager.getInstance(c)
        for (cls in listOf(InzoWaitingWidget::class.java, InzoListWidget::class.java, InzoAssistantWidget::class.java, InzoTodayWidget::class.java)) {
            val ids = m.getAppWidgetIds(ComponentName(c, cls))
            if (ids.isNotEmpty()) c.sendBroadcast(Intent(c, cls).setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE).putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids))
        }
    }
}

/** منتظر جواب — the count. */
class InzoWaitingWidget : AppWidgetProvider() {
    override fun onUpdate(c: Context, m: AppWidgetManager, ids: IntArray) {
        val d = InzoW.data(c); val fa = d.optBoolean("fa", true)
        for (id in ids) {
            val v = RemoteViews(c.packageName, R.layout.inzo_waiting)
            val n = d.optInt("waiting", 0)
            v.setTextViewText(R.id.w_title, if (fa) "منتظر جواب" else "Waiting")
            v.setTextViewText(R.id.w_count, InzoW.num(n.toLong(), fa))
            v.setTextViewText(R.id.w_sub, if (n == 0) (if (fa) "کسی منتظر نیست" else "Nobody waiting") else (if (fa) "قدیمی‌ترین " else "oldest ") + InzoW.ago(d.optInt("oldestMin", 0), fa))
            v.setOnClickPendingIntent(R.id.w_root, InzoW.open(c, "inzo://waiting", 10))
            m.updateAppWidget(id, v)
        }
    }
}

/** منتظر جواب — three people, each opens their chat. */
class InzoListWidget : AppWidgetProvider() {
    override fun onUpdate(c: Context, m: AppWidgetManager, ids: IntArray) {
        val d = InzoW.data(c); val fa = d.optBoolean("fa", true)
        val people = d.optJSONArray("people")
        val rows = listOf(Triple(R.id.l_row1, R.id.l_name1, R.id.l_text1), Triple(R.id.l_row2, R.id.l_name2, R.id.l_text2), Triple(R.id.l_row3, R.id.l_name3, R.id.l_text3))
        val times = listOf(R.id.l_time1, R.id.l_time2, R.id.l_time3)
        for (id in ids) {
            val v = RemoteViews(c.packageName, R.layout.inzo_list)
            v.setTextViewText(R.id.l_title, (if (fa) "منتظر جواب · " else "Waiting · ") + InzoW.num(d.optLong("waiting", 0), fa))
            v.setViewVisibility(R.id.l_empty, if ((people?.length() ?: 0) == 0) View.VISIBLE else View.GONE)
            v.setTextViewText(R.id.l_empty, if (fa) "کسی منتظر نیست 👌" else "Nobody's waiting 👌")
            for (i in 0 until 3) {
                val p = people?.optJSONObject(i)
                val (row, name, text) = rows[i]
                if (p == null) { v.setViewVisibility(row, View.GONE); continue }
                v.setViewVisibility(row, View.VISIBLE)
                v.setTextViewText(name, p.optString("name"))
                v.setTextViewText(text, p.optString("text"))
                val min = p.optInt("min", 0)
                v.setTextViewText(times[i], InzoW.ago(min, fa))
                v.setTextColor(times[i], if (min >= 60) 0xFFC2342E.toInt() else 0xFF8A8696.toInt())
                v.setOnClickPendingIntent(row, InzoW.open(c, "inzo://chat/" + Uri.encode(p.optString("id")), 20 + i))
            }
            v.setOnClickPendingIntent(R.id.l_root, InzoW.open(c, "inzo://waiting", 19))
            m.updateAppWidget(id, v)
        }
    }
}

/** دستیار — one tap: Inzo opens listening. */
class InzoAssistantWidget : AppWidgetProvider() {
    override fun onUpdate(c: Context, m: AppWidgetManager, ids: IntArray) {
        val fa = InzoW.data(c).optBoolean("fa", true)
        for (id in ids) {
            val v = RemoteViews(c.packageName, R.layout.inzo_assistant)
            v.setTextViewText(R.id.a_title, if (fa) "دستیار" else "Assistant")
            v.setTextViewText(R.id.a_sub, if (fa) "بزن و بگو" else "Tap and talk")
            v.setOnClickPendingIntent(R.id.a_root, InzoW.open(c, "inzo://assistant?k=" + Uri.encode(InzoW.data(c).optString("k")), 30))
            m.updateAppWidget(id, v)
        }
    }
}

/** امروز — sales, waiting, receipts (confirm right here), to ship, low stock. */
class InzoTodayWidget : AppWidgetProvider() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action == CONFIRM) {
            val oid = i.getStringExtra("id")
            if (!oid.isNullOrEmpty()) InzoW.addConfirm(c, oid)
            InzoW.updateAll(c)
            return
        }
        super.onReceive(c, i)
    }

    override fun onUpdate(c: Context, m: AppWidgetManager, ids: IntArray) {
        val d = InzoW.data(c); val fa = d.optBoolean("fa", true)
        val done = InzoW.confirmed(c)
        val rec = d.optJSONArray("receipts")
        for (id in ids) {
            val v = RemoteViews(c.packageName, R.layout.inzo_today)
            v.setTextViewText(R.id.t_title, if (fa) "امروز" else "Today")
            // personal mode: nothing about sales or stock
            val shop = if (d.optBoolean("personal", false)) View.GONE else View.VISIBLE
            v.setViewVisibility(R.id.t_sales_box, shop)
            v.setViewVisibility(R.id.t_shop_row, shop)
            v.setTextViewText(R.id.t_sales, InzoW.num(d.optLong("sales", 0), fa))
            v.setTextViewText(R.id.t_sales_sub, if (fa) "تومان · ${InzoW.num(d.optLong("orders", 0), true)} سفارش" else "IRT · ${d.optLong("orders", 0)} orders")
            v.setTextViewText(R.id.t_wait, if (fa) "${InzoW.num(d.optLong("waiting", 0), true)} نفر" else "${d.optLong("waiting", 0)}")
            v.setTextViewText(R.id.t_ship, if (fa) "${InzoW.num(d.optLong("toShip", 0), true)} سفارش" else "${d.optLong("toShip", 0)}")
            val low = d.optJSONArray("low")
            v.setTextViewText(R.id.t_low, if (low == null || low.length() == 0) "—" else (0 until low.length()).joinToString(" · ") { low.optString(it) })
            v.setTextViewText(R.id.t_rec_title, if (fa) "${InzoW.num(d.optLong("receiptsAll", 0), true)} رسید کارت‌به‌کارت منتظر تأیید" else "${d.optLong("receiptsAll", 0)} receipts to confirm")
            v.setViewVisibility(R.id.t_rec, if ((rec?.length() ?: 0) == 0) View.GONE else View.VISIBLE)
            val rows = listOf(Triple(R.id.t_r1, R.id.t_r1_text, R.id.t_r1_ok), Triple(R.id.t_r2, R.id.t_r2_text, R.id.t_r2_ok))
            for (k in 0 until 2) {
                val r = rec?.optJSONObject(k)
                val (row, text, ok) = rows[k]
                if (r == null) { v.setViewVisibility(row, View.GONE); continue }
                v.setViewVisibility(row, View.VISIBLE)
                val oid = r.optString("id")
                v.setTextViewText(text, "${r.optString("name")} · ${InzoW.num(r.optLong("amount", 0), fa)}")
                v.setOnClickPendingIntent(text, InzoW.open(c, "inzo://receipts", 40 + k))
                if (done.contains(oid)) {
                    v.setTextViewText(ok, if (fa) "ثبت شد ✓" else "Done ✓")
                    v.setInt(ok, "setBackgroundResource", android.R.color.transparent)
                    v.setTextColor(ok, 0xFF22A06B.toInt())
                } else {
                    v.setTextViewText(ok, if (fa) "تأیید" else "Confirm")
                    val pi = PendingIntent.getBroadcast(c, 50 + k, Intent(c, InzoTodayWidget::class.java).setAction(CONFIRM).putExtra("id", oid), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                    v.setOnClickPendingIntent(ok, pi)
                }
            }
            v.setOnClickPendingIntent(R.id.t_wait_box, InzoW.open(c, "inzo://waiting", 48))
            m.updateAppWidget(id, v)
        }
    }

    companion object { const val CONFIRM = "com.peadey.inzo.CONFIRM_RECEIPT" }
}

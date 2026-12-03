package com.peadey.inzo_native;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.widget.RemoteViews;

/** Home-screen widget: today's sales, chats waiting for you, money owed. Tap opens Inzo. */
public class InzoWidget extends AppWidgetProvider {
  private static final String PREFS = "inzo_widget";

  static void save(Context c, String sales, String waiting, String owed, String title, String l1, String l2, String l3) {
    if (c == null) return;
    c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
        .putString("sales", sales).putString("waiting", waiting).putString("owed", owed)
        .putString("title", title).putString("l1", l1).putString("l2", l2).putString("l3", l3)
        .apply();
    AppWidgetManager m = AppWidgetManager.getInstance(c);
    int[] ids = m.getAppWidgetIds(new ComponentName(c, InzoWidget.class));
    for (int id : ids) draw(c, m, id);
  }

  @Override
  public void onUpdate(Context c, AppWidgetManager m, int[] ids) {
    for (int id : ids) draw(c, m, id);
  }

  private static String s(SharedPreferences p, String k, String d) {
    String v = p.getString(k, null);
    return v == null ? d : v;
  }

  private static void draw(Context c, AppWidgetManager m, int id) {
    SharedPreferences p = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    RemoteViews v = new RemoteViews(c.getPackageName(), R.layout.inzo_widget);
    v.setTextViewText(R.id.w_title, s(p, "title", "Inzo"));
    v.setTextViewText(R.id.w_sales, s(p, "sales", "—"));
    v.setTextViewText(R.id.w_waiting, s(p, "waiting", "—"));
    v.setTextViewText(R.id.w_owed, s(p, "owed", "—"));
    v.setTextViewText(R.id.w_l1, s(p, "l1", ""));
    v.setTextViewText(R.id.w_l2, s(p, "l2", ""));
    v.setTextViewText(R.id.w_l3, s(p, "l3", ""));
    Intent open = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
    if (open != null) {
      PendingIntent pi = PendingIntent.getActivity(c, 0, open, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
      v.setOnClickPendingIntent(R.id.w_root, pi);
    }
    m.updateAppWidget(id, v);
  }
}

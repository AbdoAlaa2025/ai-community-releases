package com.cib.eg.android;

import android.app.Activity;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.content.Intent;
import android.os.Build;
import android.os.Bundle;

/**
 * بينشر إشعار بنك واحد وبعدين يقفل.
 *
 * النصوص جوه الكود مش بتيجي من adb: تمرير نص عربي عبر adb shell ممكن يتلخبط
 * في الترميز، وساعتها الفحص هيفشل على النص مش على التطبيق.
 */
public class Main extends Activity {

    static final String EN = "CIB: Purchase of EGP 250.00 at CARREFOUR using card ending 4567";
    // أرقام عربي-هندي وفاصلة عشرية عربية — نفس شكل رسايل البنوك المصرية
    static final String AR = "خصم ١٨٥٫٥٠ ج.م — TALABAT — بطاقة تنتهي بـ 9876";
    // دخل: عشان اللقطة تورّي صف مصروف وصف دخل مع بعض
    static final String IN = "إيداع ٣٢٠٠٫٠٠ ج.م من جهة العمل — بطاقة تنتهي بـ 1122";

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        Intent in = getIntent();
        String scenario = in != null ? in.getStringExtra("scenario") : null;
        String text = in != null ? in.getStringExtra("text") : null;
        if (text == null || text.isEmpty()) {
            text = "ar".equals(scenario) ? AR : ("income".equals(scenario) ? IN : EN);
        }
        int id = in != null ? in.getIntExtra("id", 1001) : 1001;

        NotificationManager nm = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
        String ch = "bank";
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(new NotificationChannel(ch, "Bank", NotificationManager.IMPORTANCE_DEFAULT));
        }
        Notification.Builder nb = Build.VERSION.SDK_INT >= 26
                ? new Notification.Builder(this, ch)
                : new Notification.Builder(this);
        nb.setSmallIcon(android.R.drawable.stat_notify_more)
                .setContentTitle("CIB")
                .setContentText(text)
                .setStyle(new Notification.BigTextStyle().bigText(text))
                .setAutoCancel(true);
        nm.notify(id, nb.build());
        finish();
    }
}

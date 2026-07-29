package com.hassan.adhkar_app

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * ودجت الشاشة الرئيسية: تعرض تقدّم جلسات اليوم وطول السلسلة.
 *
 * لا تحسب شيئاً بنفسها — التطبيق يكتب القيم الجاهزة عبر حزمة home_widget،
 * والودجت تعرضها فقط. سبب ذلك أن منطق العدّ والسلسلة في Dart، وتكراره بلغة
 * Kotlin يعني مصدرَي حقيقة يتباعدان مع الوقت.
 *
 * ملاحظة للصيانة: هذا الملف يُنسخ إلى android/ عبر setup/fix.ps1 وcodemagic.yaml
 * لأن مجلد android/ يُعاد توليده في كل بناء. لا تعدّله داخل android/.
 */
class AdhkarWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.adhkar_widget).apply {
                setTextViewText(
                    R.id.widget_streak,
                    widgetData.getString("widget_streak", "🌰 0 يوم")
                )
                setTextViewText(
                    R.id.widget_morning,
                    widgetData.getString("widget_morning", "الصباح —")
                )
                setTextViewText(
                    R.id.widget_evening,
                    widgetData.getString("widget_evening", "المساء —")
                )
                setTextViewText(
                    R.id.widget_sleep,
                    widgetData.getString("widget_sleep", "النوم —")
                )
                setTextViewText(
                    R.id.widget_hijri,
                    widgetData.getString("widget_hijri", "")
                )

                // الضغط على الودجت يفتح التطبيق على الجلسة المناسبة للوقت
                setOnClickPendingIntent(
                    R.id.widget_root,
                    HomeWidgetLaunchIntent.getActivity(
                        context,
                        MainActivity::class.java
                    )
                )
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}

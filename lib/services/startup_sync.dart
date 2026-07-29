/// مزامنات بدء التشغيل: التاريخ الهجري، أوقات الصلاة، وجدولة كل التنبيهات.
/// مفصولة عن main.dart لأنها منطق خدمات لا واجهة — وأي فشل فيها يُبتلع عمداً
/// حتى لا يمنع فتح التطبيق.
import 'package:package_info_plus/package_info_plus.dart';

import '../state/app_state.dart';
import 'backup_service.dart';
import 'fasting_reminders.dart';
import 'hijri_sync.dart';
import 'notifications.dart';
import 'prayer_times.dart';
import 'update_check.dart';

/// يفحص GitHub Releases ويُعيد التحديث المتاح — أو null إن لم يكن هناك ما
/// يستحق عرضه (لا اتصال، أو النسخة الحالية أحدث أو مساوية، أو سبق تخطّيه).
/// [force] للفحص اليدوي من الإعدادات: يتجاوز حدّ المرة اليومية والتخطّي.
Future<UpdateInfo?> pendingUpdate({bool force = false}) async {
  if (!force && !appState.shouldCheckForUpdate) return null;
  final res = await UpdateCheckService.fetchLatest();
  appState.markUpdateChecked();
  final info = res.info;
  if (!res.ok || info == null) return null;

  final current = (await PackageInfo.fromPlatform()).version;
  if (UpdateCheckService.compareVersions(info.version, current) <= 0) return null;
  if (!force &&
      UpdateCheckService.compareVersions(
              info.version, appState.skippedUpdateVersion) <=
          0) {
    return null; // إصدار سبق أن اختار المستخدم تخطّيه
  }
  return info;
}

/// يأخذ لقطة احتياطية يومية بصمت — تحمي من فساد البيانات أو مسحها بالخطأ
Future<void> maybeAutoBackup() async {
  try {
    if (!appState.shouldAutoBackup) return;
    final file = await BackupService.createSnapshot();
    if (file != null) appState.markAutoBackedUp();
  } catch (_) {/* فشل النسخ لا يعطّل التطبيق */}
}

/// يزامن التاريخ الهجري الرسمي عند الحاجة (يوم ٢٩/٣٠ أو أول تفعيل) بصمت
Future<void> maybeSyncHijri() async {
  try {
    if (!appState.shouldAutoSyncHijri) return;
    final r = await HijriSyncService.sync(
        method: appState.hijriMethod,
        fallbackCountry:
            appState.prayerCountry.isNotEmpty ? appState.prayerCountry : null);
    if (r.ok) {
      appState.applyHijriSync(offset: r.offset ?? 0, method: r.method,
          country: r.country, hijriDate: r.hijriDate);
    }
  } catch (_) {/* فشل المزامنة لا يعطّل شيئاً — يبقى الحساب المحلي */}
}

/// يجلب أوقات الصلاة لشهر ميلادي كامل ويخزّنها محلياً — وللشهر التالي أيضاً إن
/// قارب الحالي على الانتهاء، حتى لا تنقطع التغطية عند رأس الشهر.
/// يُعيد null عند النجاح، أو نص الخطأ عند الفشل.
Future<String?> refreshPrayerCache() async {
  final city = appState.prayerCity, country = appState.prayerCountry;
  if (city.isEmpty || country.isEmpty) return 'أدخل المدينة والدولة أولاً';
  final now = DateTime.now();
  final res = await PrayerTimesService.fetchMonthByCity(city, country,
      year: now.year, month: now.month);
  if (!res.ok) return res.error ?? 'فشلت المزامنة';
  final days = <String, DayTimings>{...res.days};
  final daysLeftInMonth = DateTime(now.year, now.month + 1, 0).day - now.day;
  if (daysLeftInMonth < 7) {
    final next = DateTime(now.year, now.month + 1, 1);
    final res2 = await PrayerTimesService.fetchMonthByCity(city, country,
        year: next.year, month: next.month);
    // فشل الشهر التالي وحده لا يُفشل العملية — الشهر الحالي كافٍ
    if (res2.ok) days.addAll(res2.days);
  }
  appState.applyPrayerMonths(days);
  return null;
}

Future<void> setupNotifications() async {
  try {
    await NotificationService.init();
    if (appState.autoPrayerSync &&
        appState.prayerCity.isNotEmpty && appState.prayerCountry.isNotEmpty) {
      // ١) أوقات اليوم من المخزون المحلي فوراً — تعمل بلا إنترنت وبلا انتظار
      appState.applyCachedPrayerTimes();
      // ٢) لا نجلب من الشبكة إلا حين يقارب المخزون على النفاد
      if (appState.shouldRefreshPrayerCache) {
        await refreshPrayerCache();
      }
      // فشل المزامنة لا يعطّل أي شيء — يبقى آخر وقت محفوظ كما هو
    }
    if (appState.fastingEnabled) {
      await FastingReminderService.reschedule(appState);
    }
    if (appState.notif) {
      await NotificationService.scheduleDaily(appState.timeM, appState.timeE, appState.timeS);
      if (appState.unfinished) {
        await NotificationService.armUnfinished(appState.timeM, appState.timeE,
            morningDone: appState.sessionDone(0),
            eveningDone: appState.sessionDone(1),
            morningLeft: appState.remaining(0),
            eveningLeft: appState.remaining(1),
            twice: appState.unfinishedTwice,
            gapMinutes: appState.unfinishedGapMinutes);
      }
      if (appState.streakGuard) {
        await NotificationService.armStreakGuard(appState.timeS,
            streak: appState.streak, atRisk: appState.streakAtRisk);
      }
    }
  } catch (_) {
    // إن مُنعت التنبيهات الدقيقة من النظام فلن يتعطل التطبيق
  }
}

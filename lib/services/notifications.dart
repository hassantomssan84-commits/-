import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// نقطة دخول مطلوبة من flutter_local_notifications للتعامل مع ضغط زر
/// الإجراء على الإشعار عندما يكون التطبيق مغلقاً تماماً (عزلة خلفية مستقلة)
@pragma('vm:entry-point')
void notificationActionBackgroundEntry(NotificationResponse response) {
  if (response.actionId == 'snooze_15' && response.id != null) {
    NotificationService._snoozeReminder(response.id!);
  }
}

/// نتيجة الجدولة — تُستخدم لعرض رسالة واضحة للمستخدم بدل إخفاء الخطأ بصمت
class ScheduleResult {
  final bool ok;
  final bool exact;     // هل استُخدمت إنذارات دقيقة فعلاً؟
  final String? error;
  const ScheduleResult(this.ok, this.exact, [this.error]);
}

/// IDs: 1=صباح  2=مساء  3=تذكير-صباح  4=تذكير-مساء  5=نوم  6=حماية-السلسلة  7=تذكير٢-صباح  8=تذكير٢-مساء  99=اختبار
class NotificationService {
  static final _plugin = FlutterLocalNotificationsPlugin();

  // معرّفات القنوات — مُتاحة للإعدادات لفتح صفحة الصوت الخاصة بكل قناة مباشرة
  static const chMorningId = 'adhkar_morning_v3';
  static const chEveningId = 'adhkar_evening_v3';
  static const chSleepId   = 'adhkar_sleep_v3';

  static const _chMorning = AndroidNotificationDetails(
    chMorningId, 'تذكير أذكار الصباح',
    channelDescription: 'تنبيه يومي بوقت أذكار الصباح',
    importance: Importance.max, priority: Priority.max,
    enableVibration: true, playSound: true, enableLights: true,
    color: Color(0xFF9A6A1F),
  );
  static const _chEvening = AndroidNotificationDetails(
    chEveningId, 'تذكير أذكار المساء',
    channelDescription: 'تنبيه يومي بوقت أذكار المساء',
    importance: Importance.max, priority: Priority.max,
    enableVibration: true, playSound: true, enableLights: true,
    color: Color(0xFF1A2338),
  );
  static const _chSleep = AndroidNotificationDetails(
    chSleepId, 'تذكير أذكار النوم',
    channelDescription: 'تنبيه يومي بوقت أذكار النوم',
    importance: Importance.max, priority: Priority.max,
    enableVibration: true, playSound: true, enableLights: true,
    color: Color(0xFF0D0D0D),
  );
  // نفس قناتي الصباح والمساء، لكن مع زر "أجّل" — خاصة بتذكير الأذكار غير المكتملة فقط
  static const _chMorningUnf = AndroidNotificationDetails(
    chMorningId, 'تذكير أذكار الصباح',
    channelDescription: 'تنبيه يومي بوقت أذكار الصباح',
    importance: Importance.max, priority: Priority.max,
    enableVibration: true, playSound: true, enableLights: true,
    color: Color(0xFF9A6A1F),
    actions: [AndroidNotificationAction('snooze_15', 'أجّل 15 دقيقة',
        showsUserInterface: false, cancelNotification: true)],
  );
  static const _chEveningUnf = AndroidNotificationDetails(
    chEveningId, 'تذكير أذكار المساء',
    channelDescription: 'تنبيه يومي بوقت أذكار المساء',
    importance: Importance.max, priority: Priority.max,
    enableVibration: true, playSound: true, enableLights: true,
    color: Color(0xFF1A2338),
    actions: [AndroidNotificationAction('snooze_15', 'أجّل 15 دقيقة',
        showsUserInterface: false, cancelNotification: true)],
  );
  static const _chTest = AndroidNotificationDetails(
    'adhkar_test_v1', 'اختبار التنبيهات',
    channelDescription: 'قناة اختبار فورية للتأكد من عمل التنبيهات',
    importance: Importance.max, priority: Priority.max,
    enableVibration: true, playSound: true,
  );
  // تذكير «السلسلة في خطر» — يُطلق مساءً إن لم يكتمل اليوم وكانت هناك سلسلة تُخسر
  static const _chStreak = AndroidNotificationDetails(
    'adhkar_streak_v1', 'حماية السلسلة',
    channelDescription: 'تذكير مسائي إذا كانت سلسلة أيامك المتتالية في خطر',
    importance: Importance.max, priority: Priority.max,
    enableVibration: true, playSound: true, enableLights: true,
    color: Color(0xFF9A6A1F),
  );

  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  static bool _initialized = false;

  static Future<void> init() async {
    if (_initialized) return;
    tzdata.initializeTimeZones();
    final offset = DateTime.now().timeZoneOffset;
    tz.Location? best;
    for (final loc in tz.timeZoneDatabase.locations.values) {
      final locOffset = Duration(milliseconds: loc.currentTimeZone.offset);
      if (locOffset == offset) {
        if (best == null || (!best.name.startsWith('Asia/') && loc.name.startsWith('Asia/'))) {
          best = loc;
        }
        if (loc.name.startsWith('Asia/')) break;
      }
    }
    if (best != null) tz.setLocalLocation(best);

    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: _onNotificationAction,
      onDidReceiveBackgroundNotificationResponse: notificationActionBackgroundEntry,
    );
    _initialized = true;
  }

  /// تأجيل تذكير غير مكتمل 15 دقيقة — يعمل سواء كان التطبيق مفتوحاً أو مغلقاً
  static Future<void> _snoozeReminder(int id) async {
    tzdata.initializeTimeZones();
    if (tz.local.name == 'UTC') {
      // في العزلة الخلفية قد لا يكون الموقع المحلي محدَّداً بعد — أعد تحديده
      final offset = DateTime.now().timeZoneOffset;
      for (final loc in tz.timeZoneDatabase.locations.values) {
        if (Duration(milliseconds: loc.currentTimeZone.offset) == offset) {
          tz.setLocalLocation(loc);
          break;
        }
      }
    }
    final newTime = tz.TZDateTime.now(tz.local).add(const Duration(minutes: 15));
    String body;
    AndroidNotificationDetails details;
    switch (id) {
      case 3:
        body = 'حان وقت أذكار الصباح غير المكتملة — بعد التأجيل';
        details = _chMorningUnf;
        break;
      case 7:
        body = 'حان وقت أذكار الصباح غير المكتملة — تذكير ثانٍ مؤجَّل';
        details = _chMorningUnf;
        break;
      case 4:
        body = 'حان وقت أذكار المساء غير المكتملة — بعد التأجيل';
        details = _chEveningUnf;
        break;
      case 8:
        body = 'حان وقت أذكار المساء غير المكتملة — تذكير ثانٍ مؤجَّل';
        details = _chEveningUnf;
        break;
      default:
        return;
    }
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    await plugin.zonedSchedule(id, 'تذكير ⏳ (مؤجَّل)', body, newTime,
        NotificationDetails(android: details),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.wallClockTime);
  }

  static void _onNotificationAction(NotificationResponse response) {
    if (response.actionId == 'snooze_15' && response.id != null) {
      _snoozeReminder(response.id!);
    }
  }

  /// طلب إذن النظام لعرض الإشعارات (Android 13+)
  static Future<bool> requestPermission() async {
    await init();
    final granted = await _android?.requestNotificationsPermission() ?? false;
    return granted;
  }

  /// هل النظام يسمح بإنذارات دقيقة الآن؟ (مهم بعد Android 12)
  static Future<bool> canScheduleExact() async {
    await init();
    try {
      return await _android?.canScheduleExactNotifications() ?? false;
    } catch (_) {
      return false; // المنصّة لا تدعم الاستعلام — افترض لا للأمان
    }
  }

  /// يفتح صفحة نظام Android لمنح إذن "الإنذارات والمنبهات الدقيقة" يدوياً
  static Future<void> openExactAlarmSettings() async {
    await init();
    try {
      await _android?.requestExactAlarmsPermission();
    } catch (_) {}
  }

  static tz.TZDateTime _next(String hm, {int addMinutes = 0}) {
    final parts = hm.split(':');
    final now = tz.TZDateTime.now(tz.local);
    var t = tz.TZDateTime(tz.local, now.year, now.month, now.day,
        int.parse(parts[0]), int.parse(parts[1])).add(Duration(minutes: addMinutes));
    if (t.isBefore(now)) t = t.add(const Duration(days: 1));
    return t;
  }

  /// إشعار فوري بعد 5 ثوان — لاختبار أن القناة والإذن يعملان فعلاً
  static Future<ScheduleResult> sendTestIn5Seconds() async {
    try {
      await init();
      final granted = await requestPermission();
      if (!granted) return const ScheduleResult(false, false, 'لم يُمنح إذن الإشعارات');
      await _plugin.zonedSchedule(
        99, '🔔 اختبار التنبيهات',
        'إذا رأيت هذا الإشعار، فالتنبيهات تعمل بشكل سليم على جهازك',
        tz.TZDateTime.now(tz.local).add(const Duration(seconds: 5)),
        const NotificationDetails(android: _chTest),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.wallClockTime,
      );
      return const ScheduleResult(true, true);
    } catch (e) {
      // فشل الوضع الدقيق — جرّب الوضع التقريبي كحل أخير
      try {
        await _plugin.zonedSchedule(
          99, '🔔 اختبار التنبيهات',
          'تعمل التنبيهات (بوضع تقريبي وقد تتأخر قليلاً)',
          tz.TZDateTime.now(tz.local).add(const Duration(seconds: 5)),
          const NotificationDetails(android: _chTest),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.wallClockTime,
        );
        return const ScheduleResult(true, false);
      } catch (e2) {
        return ScheduleResult(false, false, e2.toString());
      }
    }
  }

  /// يجدول التنبيهات اليومية الثلاثة — مع تراجع تلقائي للوضع التقريبي
  /// إن لم تُسمح الإنذارات الدقيقة، بدل فشل صامت لا يُجدول شيئاً إطلاقاً
  static Future<ScheduleResult> scheduleDaily(
      String timeM, String timeE, String timeS) async {
    await init();
    final exactOk = await canScheduleExact();
    final mode = exactOk
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    try {
      await _plugin.zonedSchedule(1, 'أذكار الصباح ☀️',
          'حان وقت أذكار الصباح، لا تنسَ وردك اليومي',
          _next(timeM), const NotificationDetails(android: _chMorning),
          androidScheduleMode: mode,
          matchDateTimeComponents: DateTimeComponents.time,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.wallClockTime);
      await _plugin.zonedSchedule(2, 'أذكار المساء 🌙',
          'حان وقت أذكار المساء، اختم يومك بذكر الله',
          _next(timeE), const NotificationDetails(android: _chEvening),
          androidScheduleMode: mode,
          matchDateTimeComponents: DateTimeComponents.time,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.wallClockTime);
      await _plugin.zonedSchedule(5, 'أذكار النوم 🛏️',
          'قبل أن تنام، اختم يومك بأذكار النوم',
          _next(timeS), const NotificationDetails(android: _chSleep),
          androidScheduleMode: mode,
          matchDateTimeComponents: DateTimeComponents.time,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.wallClockTime);
      return ScheduleResult(true, exactOk);
    } catch (e) {
      return ScheduleResult(false, exactOk, e.toString());
    }
  }

  static Future<void> armUnfinished(String timeM, String timeE,
      {required bool morningDone, required bool eveningDone,
       required int morningLeft, required int eveningLeft,
       bool twice = false, int gapMinutes = 60}) async {
    await init();
    final exactOk = await canScheduleExact();
    final mode = exactOk
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    await _plugin.cancel(3);
    await _plugin.cancel(4);
    await _plugin.cancel(7);
    await _plugin.cancel(8);
    if (!morningDone) {
      await _plugin.zonedSchedule(3, 'تذكير ⏳',
          'بقي $morningLeft من أذكار الصباح لم تكتمل بعد',
          _next(timeM, addMinutes: 90),
          const NotificationDetails(android: _chMorningUnf),
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.wallClockTime);
      if (twice) {
        await _plugin.zonedSchedule(7, 'تذكير ⏳ (الثاني)',
            'ما زال بقي $morningLeft من أذكار الصباح لم تكتمل',
            _next(timeM, addMinutes: 90 + gapMinutes),
            const NotificationDetails(android: _chMorningUnf),
            androidScheduleMode: mode,
            uiLocalNotificationDateInterpretation:
                UILocalNotificationDateInterpretation.wallClockTime);
      }
    }
    if (!eveningDone) {
      await _plugin.zonedSchedule(4, 'تذكير ⏳',
          'بقي $eveningLeft من أذكار المساء لم تكتمل بعد',
          _next(timeE, addMinutes: 90),
          const NotificationDetails(android: _chEveningUnf),
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.wallClockTime);
      if (twice) {
        await _plugin.zonedSchedule(8, 'تذكير ⏳ (الثاني)',
            'ما زال بقي $eveningLeft من أذكار المساء لم تكتمل',
            _next(timeE, addMinutes: 90 + gapMinutes),
            const NotificationDetails(android: _chEveningUnf),
            androidScheduleMode: mode,
            uiLocalNotificationDateInterpretation:
                UILocalNotificationDateInterpretation.wallClockTime);
      }
    }
  }

  static Future<void> cancelUnfinished(bool morning) async {
    await _plugin.cancel(morning ? 3 : 4);
    await _plugin.cancel(morning ? 7 : 8); // التذكير الثاني أيضاً
  }

  /// يجدول تذكير «السلسلة في خطر» قبل وقت النوم بـ 45 دقيقة (ID 6).
  /// يُلغى دائماً أولاً؛ ولا يُجدول إلا إن كانت السلسلة في خطر فعلاً.
  static Future<void> armStreakGuard(String sleepTime,
      {required int streak, required bool atRisk}) async {
    await init();
    await _plugin.cancel(6);
    if (!atRisk) return;
    final exactOk = await canScheduleExact();
    final mode = exactOk
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    try {
      await _plugin.zonedSchedule(6, 'سلسلتك في خطر 🔥',
          'سلسلة $streak يوماً على وشك الانقطاع — أكمل أذكار اليوم قبل نومك',
          _next(sleepTime, addMinutes: -45),
          const NotificationDetails(android: _chStreak),
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.wallClockTime);
    } catch (_) {/* منع الإنذار الدقيق لا يعطّل التطبيق */}
  }

  static Future<void> cancelStreakGuard() => _plugin.cancel(6);

  static Future<void> cancelAll() => _plugin.cancelAll();

  /// عدد التنبيهات المُجدوَلة حالياً — لتشخيص المشكلة من الإعدادات
  static Future<int> pendingCount() async {
    await init();
    final list = await _plugin.pendingNotificationRequests();
    return list.length;
  }
}

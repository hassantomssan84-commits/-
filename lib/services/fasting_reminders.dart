import 'package:flutter/material.dart' show Color;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import '../state/app_state.dart';
import '../utils/hijri.dart';
import 'notifications.dart';

/// تعريف مناسبة صيام: دالة تُحدّد هل تاريخ هجري معيّن هو يوم الصيام نفسه،
/// بالإضافة إلى نص التذكير الذي يُرسَل مساء اليوم السابق (بعد صلاة العشاء)
class _FastingOccasion {
  final String key;
  final String notifTitle;
  final String Function(HijriDate h) notifBody;
  final bool Function(HijriDate h) matches;
  final bool Function(AppState s) isEnabled;
  const _FastingOccasion(this.key, this.notifTitle, this.notifBody,
      this.matches, this.isEnabled);
}

final List<_FastingOccasion> _occasions = [
  _FastingOccasion(
    'ashura',
    'تذكير بصيام مستحب 🌙',
    (h) => 'غداً يوم عاشوراء (العاشر من محرم) — يُستحب صيامه، ويُكفّر صيامه السنة الماضية',
    (h) => h.month == 1 && h.day == 10,
    (s) => s.fastAshura,
  ),
  _FastingOccasion(
    'arafah',
    'تذكير بصيام مستحب 🌙',
    (h) => 'غداً يوم عرفة — من أفضل أيام السنة، وصيامه لغير الحاج يُكفّر سنتين',
    (h) => h.month == 12 && h.day == 9,
    (s) => s.fastArafah,
  ),
  _FastingOccasion(
    'shawwalSix',
    'تذكير بصيام مستحب 🌙',
    (h) => 'بدءاً من الغد يمكنك صيام ستة أيام من شوال — من صامها مع رمضان فكأنما صام الدهر',
    (h) => h.month == 10 && h.day == 2,
    (s) => s.fastShawwalSix,
  ),
  _FastingOccasion(
    'dhulHijjahTen',
    'تذكير بصيام مستحب 🌙',
    (h) => 'غداً من الأيام العشر الأُوَل من ذي الحجة — أحبّ الأيام إلى الله للعمل الصالح فيها',
    (h) => h.month == 12 && h.day >= 1 && h.day <= 9,
    (s) => s.fastDhulHijjahTen,
  ),
  // ملاحظة: يُستثنى ذو الحجة من يوم 13 لأنه من أيام التشريق التي يحرم صيامها
  _FastingOccasion(
    'ayyam13',
    'تذكير بصيام الأيام البيض 🌙',
    (h) => 'غداً الثالث عشر — من أيام البيض المستحب صيامها (تعدل صيام الشهر كله)',
    (h) => h.day == 13 && h.month != 9 && h.month != 12,
    (s) => s.fastAyyam13,
  ),
  _FastingOccasion(
    'ayyam14',
    'تذكير بصيام الأيام البيض 🌙',
    (h) => 'غداً الرابع عشر — من أيام البيض المستحب صيامها (تعدل صيام الشهر كله)',
    (h) => h.day == 14 && h.month != 9,
    (s) => s.fastAyyam14,
  ),
  _FastingOccasion(
    'ayyam15',
    'تذكير بصيام الأيام البيض 🌙',
    (h) => 'غداً الخامس عشر — من أيام البيض المستحب صيامها (تعدل صيام الشهر كله)',
    (h) => h.day == 15 && h.month != 9,
    (s) => s.fastAyyam15,
  ),
];

class FastingReminderService {
  // نطاق مُخصَّص لتنبيهات الصيام؛ لا يتقاطع مع معرّفات 1-8 و99 المستخدَمة
  // في NotificationService الأساسي
  static const _idBase = 200;
  static const _idMax = 299;

  static tz.TZDateTime _atTime(DateTime day, String hm, int offsetMinutes) {
    final parts = hm.split(':');
    var total = int.parse(parts[0]) * 60 + int.parse(parts[1]) + offsetMinutes;
    var dayShift = 0;
    while (total < 0) { total += 24 * 60; dayShift--; }
    while (total >= 24 * 60) { total -= 24 * 60; dayShift++; }
    final d = day.add(Duration(days: dayShift));
    return tz.TZDateTime(tz.local, d.year, d.month, d.day, total ~/ 60, total % 60);
  }

  /// يُلغي كل تنبيهات الصيام المُجدوَلة سابقاً، ثم يعيد جدولتها من جديد
  /// بحسب الإعدادات الحالية — يُستدعى عند فتح التطبيق وعند تغيير الإعدادات
  static Future<void> reschedule(AppState state) async {
    await NotificationService.init();
    final plugin = FlutterLocalNotificationsPlugin();
    for (var id = _idBase; id <= _idMax; id++) {
      await plugin.cancel(id);
    }
    if (!state.fastingEnabled) return;

    final exactOk = await NotificationService.canScheduleExact();
    final mode = exactOk
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;

    const details = AndroidNotificationDetails(
      'adhkar_fasting_v1', 'تذكير الصيام المستحب',
      channelDescription: 'تنبيه مسائي بمناسبات الصيام المستحب في التقويم الهجري',
      importance: Importance.max, priority: Priority.max,
      enableVibration: true, playSound: true, enableLights: true,
      color: Color(0xFF3E7C4F),
    );

    var id = _idBase;
    final now = DateTime.now();
    // نافذة البحث: سنة هجرية تقريباً لضمان العثور على كل المناسبات السنوية
    // مرة واحدة على الأقل، مع تكرار كافٍ لأيام البيض الشهرية
    for (var offset = 1; offset <= 380 && id <= _idMax; offset++) {
      final fastDay = now.add(Duration(days: offset));
      final h = gregorianToHijri(fastDay, adjustment: state.effectiveHijriAdj);
      for (final occ in _occasions) {
        if (!occ.isEnabled(state)) continue;
        if (!occ.matches(h)) continue;
        final reminderDay = fastDay.subtract(const Duration(days: 1));
        final when = _atTime(reminderDay, state.ishaTime, state.fastingOffsetMinutes);
        if (when.isBefore(tz.TZDateTime.now(tz.local))) continue;
        try {
          await plugin.zonedSchedule(
            id, occ.notifTitle, occ.notifBody(h), when,
            const NotificationDetails(android: details),
            androidScheduleMode: mode,
            uiLocalNotificationDateInterpretation:
                UILocalNotificationDateInterpretation.wallClockTime,
          );
        } catch (_) {
          // تجاهل فشل جدولة تنبيه واحد ومتابعة البقية
        }
        id++;
        if (id > _idMax) break;
      }
    }
  }
}

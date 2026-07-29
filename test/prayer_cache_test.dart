import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:adhkar_app/services/prayer_times.dart';
import 'package:adhkar_app/state/app_state.dart';

/// استجابة مصغّرة على شكل ما يُرجعه calendarByCity
Map<String, dynamic> _apiResponse(List<List<String>> rows) => {
      'code': 200,
      'data': [
        for (final r in rows)
          {
            'timings': {'Fajr': r[1], 'Asr': r[2], 'Isha': r[3]},
            'date': {
              'gregorian': {'date': r[0]}
            },
          },
      ],
    };

String _key(DateTime d) => PrayerTimesService.dateKey(d);
DateTime _daysFromToday(int n) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + n);
}

/// حالة جاهزة: مزامنة مفعّلة لمدينة معروفة، بلا إزاحة دقائق
Future<AppState> _stateForMakkah() async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await s.init();
  s.setPrayerSync(auto: true, city: 'Makkah', country: 'Saudi Arabia');
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PrayerTimesService.parseMonth', () {
    test('يقلب DD-MM-YYYY إلى مفتاح قابل للترتيب ويزيل لاحقة المنطقة الزمنية', () {
      final res = PrayerTimesService.parseMonth(_apiResponse([
        ['01-07-2026', '04:31 (+03)', '15:41 (+03)', '20:14 (+03)'],
        ['02-07-2026', '04:32', '15:41', '20:14'],
      ]));
      expect(res.ok, isTrue);
      expect(res.days.keys, containsAll(['2026-07-01', '2026-07-02']));
      expect(res.days['2026-07-01']!.fajr, '04:31');
      expect(res.days['2026-07-01']!.asr, '15:41');
      expect(res.days['2026-07-01']!.isha, '20:14');
    });

    test('المفاتيح مبطَّنة بأصفار فيصحّ ترتيبها نصياً', () {
      final res = PrayerTimesService.parseMonth(_apiResponse([
        ['09-01-2026', '05:30', '15:00', '19:00'],
        ['10-01-2026', '05:30', '15:00', '19:00'],
      ]));
      final keys = res.days.keys.toList()..sort();
      expect(keys, ['2026-01-09', '2026-01-10']);
    });

    test('يتجاهل الأيام المشوّهة ويفشل إن لم يبقَ شيء', () {
      final mixed = PrayerTimesService.parseMonth({
        'code': 200,
        'data': [
          {'timings': {'Fajr': '04:31', 'Asr': '15:41', 'Isha': '20:14'},
           'date': {'gregorian': {'date': '01-07-2026'}}},
          {'timings': {'Fajr': '04:32'}, 'date': {'gregorian': {'date': '02-07-2026'}}},
          {'date': {'gregorian': {'date': '03-07-2026'}}},
        ],
      });
      expect(mixed.ok, isTrue);
      expect(mixed.days, hasLength(1));

      expect(PrayerTimesService.parseMonth({'code': 200, 'data': []}).ok, isFalse);
      expect(PrayerTimesService.parseMonth({'code': 404, 'data': 'Not found'}).ok, isFalse);
    });
  });

  group('ذاكرة أوقات الصلاة في AppState', () {
    test('applyPrayerMonths يضبط أوقات اليوم ويحفظ بقية الأيام', () async {
      final s = await _stateForMakkah();
      s.applyPrayerMonths({
        _key(_daysFromToday(0)): const DayTimings('04:30', '15:40', '20:10'),
        _key(_daysFromToday(1)): const DayTimings('04:31', '15:41', '20:11'),
      });
      expect(s.timeM, '04:30');
      expect(s.timeE, '15:40');
      expect(s.ishaTime, '20:10');
      expect(s.prayerCacheDaysAhead, 2);
    });

    test('إزاحة الدقائق بعد الأذان تُطبَّق على الأوقات المخزَّنة', () async {
      final s = await _stateForMakkah();
      s.setPrayerSync(offsetM: 20, offsetE: 15);
      s.applyPrayerMonths({
        _key(_daysFromToday(0)): const DayTimings('04:30', '15:40', '20:10'),
      });
      expect(s.timeM, '04:50'); // الفجر + ٢٠
      expect(s.timeE, '15:55'); // العصر + ١٥
    });

    test('الأيام الماضية تُحذف فلا تتضخّم الذاكرة', () async {
      final s = await _stateForMakkah();
      s.applyPrayerMonths({
        _key(_daysFromToday(-5)): const DayTimings('04:20', '15:30', '20:00'),
        _key(_daysFromToday(-1)): const DayTimings('04:29', '15:39', '20:09'),
        _key(_daysFromToday(0)): const DayTimings('04:30', '15:40', '20:10'),
      });
      expect(s.prayerCache, hasLength(1));
      expect(s.cachedPrayerFor(_daysFromToday(-1)), isNull);
    });

    test('prayerCacheDaysAhead يعدّ الأيام المتصلة فقط', () async {
      final s = await _stateForMakkah();
      s.applyPrayerMonths({
        for (var i = 0; i < 3; i++)
          _key(_daysFromToday(i)): const DayTimings('04:30', '15:40', '20:10'),
        // فجوة عند اليوم ٣، ثم يوم منفصل
        _key(_daysFromToday(4)): const DayTimings('04:30', '15:40', '20:10'),
      });
      expect(s.prayerCacheDaysAhead, 3);
    });

    test('تغيير المدينة يُبطل الأوقات المخزَّنة', () async {
      final s = await _stateForMakkah();
      s.applyPrayerMonths({
        _key(_daysFromToday(0)): const DayTimings('04:30', '15:40', '20:10'),
      });
      expect(s.prayerCacheDaysAhead, 1);

      s.setPrayerSync(city: 'Cairo', country: 'Egypt');
      expect(s.prayerCacheDaysAhead, 0);
      expect(s.cachedPrayerFor(DateTime.now()), isNull);
      expect(s.applyCachedPrayerTimes(), isFalse);
    });

    test('shouldRefreshPrayerCache يطلب الجلب فقط عند قرب النفاد', () async {
      final s = await _stateForMakkah();
      expect(s.shouldRefreshPrayerCache, isTrue, reason: 'لا يوجد مخزون بعد');

      s.applyPrayerMonths({
        for (var i = 0; i < 10; i++)
          _key(_daysFromToday(i)): const DayTimings('04:30', '15:40', '20:10'),
      });
      expect(s.shouldRefreshPrayerCache, isFalse, reason: 'المخزون كافٍ');

      s.applyPrayerMonths({
        for (var i = 0; i < 3; i++)
          _key(_daysFromToday(i)): const DayTimings('04:30', '15:40', '20:10'),
      });
      // ما زالت ١٠ أيام مخزَّنة (الدمج لا يحذف المستقبل)
      expect(s.prayerCacheDaysAhead, 10);

      s.setPrayerSync(auto: false);
      expect(s.shouldRefreshPrayerCache, isFalse, reason: 'المزامنة مُطفأة');
    });

    test('الأوقات تبقى بعد إعادة تشغيل التطبيق', () async {
      final s = await _stateForMakkah();
      s.applyPrayerMonths({
        for (var i = 0; i < 5; i++)
          _key(_daysFromToday(i)): const DayTimings('04:30', '15:40', '20:10'),
      });
      await s.save();

      // نسخة جديدة تقرأ من نفس التخزين — كما يحدث عند فتح التطبيق من جديد
      final restored = AppState();
      await restored.init();
      expect(restored.prayerCacheDaysAhead, 5);
      expect(restored.applyCachedPrayerTimes(), isTrue);
      expect(restored.timeM, '04:30');
    });

    test('prayerSyncAgeDays يعكس عمر آخر جلب', () async {
      final s = await _stateForMakkah();
      expect(s.prayerSyncAgeDays, isNull);
      s.applyPrayerMonths({
        _key(_daysFromToday(0)): const DayTimings('04:30', '15:40', '20:10'),
      });
      expect(s.prayerSyncAgeDays, 0);
    });
  });
}

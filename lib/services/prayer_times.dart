import 'dart:convert';
import 'dart:io';

/// نتيجة جلب أوقات الصلاة — يُستخدم Dart HttpClient المدمج
/// (بدون مكتبة خارجية جديدة، لتفادي مشاكل compileSdk المتكررة)
class PrayerResult {
  final bool ok;
  final String? fajr, asr, isha; // 'HH:mm'
  final String? error;
  const PrayerResult(this.ok, {this.fajr, this.asr, this.isha, this.error});
}

/// أوقات يوم واحد كما تُخزَّن في الذاكرة المؤقتة
class DayTimings {
  final String fajr, asr, isha; // 'HH:mm'
  const DayTimings(this.fajr, this.asr, this.isha);

  List<String> toJson() => [fajr, asr, isha];

  static DayTimings? fromJson(dynamic v) {
    if (v is List && v.length == 3 && v.every((e) => e is String)) {
      return DayTimings(v[0] as String, v[1] as String, v[2] as String);
    }
    return null;
  }
}

/// نتيجة جلب شهر كامل — المفاتيح بصيغة 'YYYY-MM-DD'
class MonthResult {
  final bool ok;
  final Map<String, DayTimings> days;
  final String? error;
  const MonthResult(this.ok, {this.days = const {}, this.error});
}

class PrayerTimesService {
  /// طريقة الحساب: 4 = أم القرى (مكة) — مناسبة للمنطقة العربية والخليجية
  static const int defaultMethod = 4;

  /// الأوقات تأتي كـ "HH:mm" وقد تحتوي على لاحقة منطقة زمنية أحياناً
  static String _clean(String t) => t.split(' ').first;

  static String dateKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static Future<String> _get(Uri uri) async {
    final client = HttpClient();
    try {
      client.connectionTimeout = const Duration(seconds: 10);
      final req = await client.getUrl(uri);
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        throw HttpException('فشل الاتصال (${res.statusCode})');
      }
      return body;
    } finally {
      client.close();
    }
  }

  /// أوقات اليوم الحالي فقط — يُستخدم في زر "مزامنة الآن" اليدوي
  static Future<PrayerResult> fetchByCity(
      String city, String country, {int method = defaultMethod}) async {
    try {
      final now = DateTime.now();
      final dateStr = '${now.day.toString().padLeft(2, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-${now.year}';
      final uri = Uri.https('api.aladhan.com', '/v1/timingsByCity/$dateStr', {
        'city': city, 'country': country, 'method': '$method',
      });
      final json = jsonDecode(await _get(uri)) as Map<String, dynamic>;
      if (json['code'] != 200) {
        return const PrayerResult(false, error: 'لم يتم العثور على المدينة');
      }
      final timings = json['data']['timings'] as Map<String, dynamic>;
      return PrayerResult(true,
          fajr: _clean(timings['Fajr'] as String),
          asr: _clean(timings['Asr'] as String),
          isha: _clean(timings['Isha'] as String));
    } on SocketException {
      return const PrayerResult(false, error: 'لا يوجد اتصال بالإنترنت');
    } on HttpException catch (e) {
      return PrayerResult(false, error: e.message);
    } catch (e) {
      return PrayerResult(false, error: 'خطأ غير متوقع: $e');
    }
  }

  /// يحوّل استجابة calendarByCity إلى خريطة مفاتيحها 'YYYY-MM-DD'.
  /// مفصولة عن الشبكة لتكون قابلة للاختبار.
  static MonthResult parseMonth(Map<String, dynamic> json) {
    if (json['code'] != 200 || json['data'] is! List) {
      return const MonthResult(false, error: 'لم يتم العثور على المدينة');
    }
    final days = <String, DayTimings>{};
    for (final entry in json['data'] as List) {
      if (entry is! Map) continue;
      final timings = entry['timings'];
      // التاريخ يصل بصيغة 'DD-MM-YYYY' فنقلبه إلى مفتاح قابل للترتيب نصياً
      final greg = entry['date']?['gregorian']?['date'];
      if (timings is! Map || greg is! String) continue;
      final parts = greg.split('-');
      final fajr = timings['Fajr'], asr = timings['Asr'], isha = timings['Isha'];
      if (parts.length != 3 ||
          fajr is! String || asr is! String || isha is! String) continue;
      days['${parts[2]}-${parts[1]}-${parts[0]}'] =
          DayTimings(_clean(fajr), _clean(asr), _clean(isha));
    }
    if (days.isEmpty) {
      return const MonthResult(false, error: 'استجابة غير متوقعة من الخادم');
    }
    return MonthResult(true, days: days);
  }

  /// أوقات شهر ميلادي كامل في طلب واحد — أساس العمل دون إنترنت:
  /// طلب واحد شهرياً يكفي لجدولة التنبيهات طوال الشهر حتى لو انقطع الاتصال.
  static Future<MonthResult> fetchMonthByCity(String city, String country,
      {required int year, required int month,
      int method = defaultMethod}) async {
    try {
      final uri = Uri.https('api.aladhan.com', '/v1/calendarByCity/$year/$month', {
        'city': city, 'country': country, 'method': '$method',
      });
      return parseMonth(jsonDecode(await _get(uri)) as Map<String, dynamic>);
    } on SocketException {
      return const MonthResult(false, error: 'لا يوجد اتصال بالإنترنت');
    } on HttpException catch (e) {
      return MonthResult(false, error: e.message);
    } catch (e) {
      return MonthResult(false, error: 'خطأ غير متوقع: $e');
    }
  }
}

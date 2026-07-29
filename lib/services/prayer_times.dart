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

class PrayerTimesService {
  /// طريقة الحساب: 4 = أم القرى (مكة) — مناسبة للمنطقة العربية والخليجية
  static const int defaultMethod = 4;

  static Future<PrayerResult> fetchByCity(
      String city, String country, {int method = defaultMethod}) async {
    try {
      final now = DateTime.now();
      final dateStr = '${now.day.toString().padLeft(2, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-${now.year}';
      final uri = Uri.https('api.aladhan.com', '/v1/timingsByCity/$dateStr', {
        'city': city, 'country': country, 'method': '$method',
      });
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 10);
      final req = await client.getUrl(uri);
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      client.close();

      if (res.statusCode != 200) {
        return PrayerResult(false, error: 'فشل الاتصال (${res.statusCode})');
      }
      final json = jsonDecode(body) as Map<String, dynamic>;
      if (json['code'] != 200) {
        return const PrayerResult(false, error: 'لم يتم العثور على المدينة');
      }
      final timings = json['data']['timings'] as Map<String, dynamic>;
      // الأوقات تأتي كـ "HH:mm" وقد تحتوي على لاحقة منطقة زمنية أحياناً
      String clean(String t) => t.split(' ').first;
      return PrayerResult(true,
          fajr: clean(timings['Fajr'] as String),
          asr: clean(timings['Asr'] as String),
          isha: clean(timings['Isha'] as String));
    } on SocketException {
      return const PrayerResult(false, error: 'لا يوجد اتصال بالإنترنت');
    } catch (e) {
      return PrayerResult(false, error: 'خطأ غير متوقع: $e');
    }
  }
}

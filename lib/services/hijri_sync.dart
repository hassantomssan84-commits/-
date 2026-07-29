import 'dart:convert';
import 'dart:io';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import '../utils/hijri.dart';

/// نتيجة مزامنة التاريخ الهجري الرسمي عبر الإنترنت (Aladhan gToH)
class HijriSyncResult {
  final bool ok;
  final int? offset;       // الإزاحة المطبَّقة على الخوارزمية المحلية (± أيام)
  final String? method;    // الجهة الرسمية المستخدمة فعلاً
  final String? country;   // رمز/اسم البلد المكتشف أو البديل
  final String? hijriDate; // التاريخ الهجري كما ورد من الإنترنت (منسّق)
  final String? error;
  const HijriSyncResult(this.ok,
      {this.offset, this.method, this.country, this.hijriDate, this.error});
}

class HijriSyncService {
  /// أسماء الجهات الرسمية المدعومة في Aladhan للاختيار اليدوي
  static const Map<String, String> methodLabels = {
    'AUTO': 'تلقائي حسب موقعي',
    'UAQ': 'أم القرى (السعودية والخليج)',
    'HJCoSA': 'المجلس الأعلى القضائي (رؤية)',
    'DIYANET': 'ديانت (تركيا)',
    'MATHEMATICAL': 'الحساب الفلكي',
  };

  /// خريطة رمز الدولة (ISO) → جهة Aladhan الأقرب رسمياً
  static String methodForCountry(String? iso) {
    switch ((iso ?? '').toUpperCase()) {
      case 'SA': case 'AE': case 'KW': case 'QA':
      case 'BH': case 'OM': case 'YE':
        return 'UAQ'; // دول الخليج تتبع أم القرى غالباً
      case 'TR':
        return 'DIYANET';
      default:
        return 'HJCoSA'; // رؤية شرعية — افتراضي معقول لبقية المناطق
    }
  }

  /// تخمين رمز الدولة من اسم بلد الصلاة المُدخل يدوياً (احتياطي عند تعذّر GPS)
  static String? isoGuess(String? country) {
    if (country == null) return null;
    final c = country.toLowerCase().trim();
    const map = {
      'saudi arabia': 'SA', 'saudi': 'SA', 'ksa': 'SA',
      'السعودية': 'SA', 'المملكة العربية السعودية': 'SA',
      'egypt': 'EG', 'مصر': 'EG',
      'turkey': 'TR', 'türkiye': 'TR', 'تركيا': 'TR',
      'united arab emirates': 'AE', 'uae': 'AE', 'الإمارات': 'AE',
      'kuwait': 'KW', 'الكويت': 'KW',
      'qatar': 'QA', 'قطر': 'QA',
      'bahrain': 'BH', 'البحرين': 'BH',
      'oman': 'OM', 'عمان': 'OM', 'عُمان': 'OM',
      'yemen': 'YE', 'اليمن': 'YE',
      'jordan': 'JO', 'الأردن': 'JO',
    };
    return map[c];
  }

  /// يكتشف رمز دولة الموقع الحالي عبر GPS ثم الترميز الجغرافي العكسي.
  /// يُرجع null إن رُفض الإذن أو تعذّر التحديد.
  static Future<String?> detectCountryIso() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return null;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.low,
            timeLimit: Duration(seconds: 15)),
      );
      final marks = await placemarkFromCoordinates(pos.latitude, pos.longitude);
      if (marks.isEmpty) return null;
      final iso = marks.first.isoCountryCode;
      return (iso != null && iso.isNotEmpty) ? iso : null;
    } catch (_) {
      return null; // أي فشل (إذن/شبكة/مهلة) يعني الرجوع للبديل
    }
  }

  /// يجلب التاريخ الهجري الرسمي لليوم ويحسب الإزاحة عن الخوارزمية المحلية.
  /// [method] إمّا 'AUTO' (يُشتق من الموقع) أو قيمة صريحة من [methodLabels].
  /// [fallbackCountry] بلد الصلاة كبديل عند تعذّر GPS في وضع AUTO.
  static Future<HijriSyncResult> sync({
    required String method,
    String? fallbackCountry,
  }) async {
    String resolved = method;
    String? country;
    if (method == 'AUTO') {
      final iso = await detectCountryIso();
      final effIso = iso ?? isoGuess(fallbackCountry);
      country = iso ?? fallbackCountry;
      resolved = methodForCountry(effIso);
    }
    try {
      final now = DateTime.now();
      final dateStr = '${now.day.toString().padLeft(2, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-${now.year}';
      final uri = Uri.https('api.aladhan.com', '/v1/gToH/$dateStr',
          {'calendarMethod': resolved});
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 12);
      final req = await client.getUrl(uri);
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      client.close();
      if (res.statusCode != 200) {
        return HijriSyncResult(false, error: 'فشل الاتصال (${res.statusCode})');
      }
      final json = jsonDecode(body) as Map<String, dynamic>;
      if (json['code'] != 200) {
        return const HijriSyncResult(false, error: 'استجابة غير صالحة');
      }
      final hij = json['data']['hijri'] as Map<String, dynamic>;
      final apiYear = int.parse(hij['year'] as String);
      final apiMonth = ((hij['month'] as Map)['number'] as num).toInt();
      final apiDay = int.parse(hij['day'] as String);
      final usedMethod = (hij['method'] as String?) ?? resolved;

      // ابحث عن الإزاحة التي تجعل الخوارزمية المحلية تطابق التاريخ الرسمي
      int offset = 0; var found = false;
      for (var o = -4; o <= 4; o++) {
        final h = gregorianToHijri(now, adjustment: o);
        if (h.year == apiYear && h.month == apiMonth && h.day == apiDay) {
          offset = o; found = true; break;
        }
      }
      if (!found) offset = 0; // فرق كبير غير متوقع — لا تطبّق إزاحة

      return HijriSyncResult(true,
          offset: offset,
          method: usedMethod,
          country: country,
          hijriDate: formatHijri(HijriDate(apiYear, apiMonth, apiDay)));
    } on SocketException {
      return const HijriSyncResult(false, error: 'لا يوجد اتصال بالإنترنت');
    } catch (e) {
      return HijriSyncResult(false, error: '$e');
    }
  }
}

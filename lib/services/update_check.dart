import 'dart:convert';
import 'dart:io';

/// فحص وجود إصدار أحدث على GitHub Releases — التطبيق يُوزَّع خارج المتاجر،
/// فلا شيء يُخطر المستخدم بالتحديثات إن لم يفعل التطبيق ذلك بنفسه.
class UpdateInfo {
  final String version;   // '3.11.0' — بلا بادئة v
  final String url;       // صفحة الإصدار على GitHub
  final String notes;     // وصف الإصدار كما كتبه المطوّر
  const UpdateInfo(this.version, this.url, this.notes);
}

class UpdateResult {
  final bool ok;
  final UpdateInfo? info;
  final String? error;
  const UpdateResult(this.ok, {this.info, this.error});
}

class UpdateCheckService {
  static const repo = 'hassantomssan84-commits/Adhkar_application';

  /// يقارن رقمي إصدار بصيغة major.minor.patch.
  /// يُعيد موجباً إن كان [a] أحدث، وسالباً إن كان أقدم، وصفراً إن تساويا.
  /// الأجزاء غير الرقمية أو الناقصة تُعامل كصفر حتى لا يفشل الفحص على وسم غريب.
  static int compareVersions(String a, String b) {
    List<int> parts(String v) {
      final clean = v.trim().replaceFirst(RegExp(r'^[vV]'), '');
      // نتجاهل أي لاحقة مثل '+33' أو '-beta'
      final core = clean.split(RegExp(r'[+\-]')).first;
      return core.split('.').map((p) => int.tryParse(p.trim()) ?? 0).toList();
    }

    final pa = parts(a), pb = parts(b);
    for (var i = 0; i < 3; i++) {
      final x = i < pa.length ? pa[i] : 0;
      final y = i < pb.length ? pb[i] : 0;
      if (x != y) return x > y ? 1 : -1;
    }
    return 0;
  }

  /// يستخرج معلومات الإصدار من استجابة GitHub — مفصولة عن الشبكة للاختبار
  static UpdateResult parseRelease(dynamic json) {
    if (json is! Map) return const UpdateResult(false, error: 'استجابة غير متوقعة');
    final tag = json['tag_name'];
    if (tag is! String || tag.trim().isEmpty) {
      return const UpdateResult(false, error: 'لا يوجد إصدار منشور');
    }
    // الإصدارات المسوّدة أو التجريبية لا تُعرض على المستخدمين
    if (json['draft'] == true || json['prerelease'] == true) {
      return const UpdateResult(false, error: 'لا يوجد إصدار منشور');
    }
    final version = tag.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final url = json['html_url'] is String
        ? json['html_url'] as String
        : 'https://github.com/$repo/releases/latest';
    final notes = json['body'] is String ? (json['body'] as String).trim() : '';
    return UpdateResult(true, info: UpdateInfo(version, url, notes));
  }

  static Future<UpdateResult> fetchLatest() async {
    final client = HttpClient();
    try {
      client.connectionTimeout = const Duration(seconds: 10);
      final uri = Uri.https('api.github.com', '/repos/$repo/releases/latest');
      final req = await client.getUrl(uri);
      // GitHub يرفض الطلبات بلا User-Agent برمز 403
      req.headers.set(HttpHeaders.userAgentHeader, 'adhkar-app');
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 404) {
        return const UpdateResult(false, error: 'لا يوجد إصدار منشور');
      }
      if (res.statusCode != 200) {
        return UpdateResult(false, error: 'تعذّر الفحص (${res.statusCode})');
      }
      return parseRelease(jsonDecode(body));
    } on SocketException {
      return const UpdateResult(false, error: 'لا يوجد اتصال بالإنترنت');
    } catch (e) {
      return UpdateResult(false, error: 'خطأ غير متوقع: $e');
    } finally {
      client.close();
    }
  }
}

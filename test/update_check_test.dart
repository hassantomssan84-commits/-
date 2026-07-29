import 'package:flutter_test/flutter_test.dart';

import 'package:adhkar_app/services/update_check.dart';

void main() {
  group('compareVersions', () {
    int cmp(String a, String b) => UpdateCheckService.compareVersions(a, b);

    test('يقارن الأجزاء عددياً لا نصياً', () {
      // '10' > '9' عددياً، بينما المقارنة النصية تعطي العكس
      expect(cmp('3.10.0', '3.9.0'), greaterThan(0));
      expect(cmp('3.9.0', '3.10.0'), lessThan(0));
      expect(cmp('3.100.0', '3.99.0'), greaterThan(0));
    });

    test('يحترم ترتيب major ثم minor ثم patch', () {
      expect(cmp('4.0.0', '3.99.99'), greaterThan(0));
      expect(cmp('3.11.0', '3.10.9'), greaterThan(0));
      expect(cmp('3.10.1', '3.10.0'), greaterThan(0));
      expect(cmp('3.10.0', '3.10.0'), 0);
    });

    test('يتجاهل البادئة v ورقم البناء واللواحق', () {
      expect(cmp('v3.10.0', '3.10.0'), 0);
      expect(cmp('V3.10.0', '3.10.0'), 0);
      expect(cmp('3.10.0+33', '3.10.0'), 0);
      expect(cmp('3.11.0-beta', '3.10.0'), greaterThan(0));
    });

    test('الأجزاء الناقصة أو المشوّهة تُعامل كصفر بدل أن تُفشل الفحص', () {
      expect(cmp('3.10', '3.10.0'), 0);
      expect(cmp('3', '3.0.0'), 0);
      expect(cmp('3.10.1', '3.10'), greaterThan(0));
      expect(cmp('3.x.0', '3.0.0'), 0);
      // سلسلة فارغة = 0.0.0، فأي إصدار حقيقي أحدث منها
      expect(cmp('3.10.0', ''), greaterThan(0));
    });
  });

  group('parseRelease', () {
    test('يقرأ الوسم والرابط والوصف', () {
      final r = UpdateCheckService.parseRelease({
        'tag_name': 'v3.11.0',
        'html_url': 'https://github.com/x/y/releases/tag/v3.11.0',
        'body': '  إضافة ميزة كذا  ',
        'draft': false,
        'prerelease': false,
      });
      expect(r.ok, isTrue);
      expect(r.info!.version, '3.11.0'); // بلا بادئة v
      expect(r.info!.url, contains('releases/tag'));
      expect(r.info!.notes, 'إضافة ميزة كذا');
    });

    test('يتجاهل المسوّدات والإصدارات التجريبية', () {
      expect(UpdateCheckService.parseRelease(
          {'tag_name': 'v3.11.0', 'draft': true}).ok, isFalse);
      expect(UpdateCheckService.parseRelease(
          {'tag_name': 'v3.11.0', 'prerelease': true}).ok, isFalse);
    });

    test('يفشل بلطف على استجابة ناقصة', () {
      expect(UpdateCheckService.parseRelease({}).ok, isFalse);
      expect(UpdateCheckService.parseRelease({'tag_name': '  '}).ok, isFalse);
      expect(UpdateCheckService.parseRelease('not json').ok, isFalse);
      expect(UpdateCheckService.parseRelease(null).ok, isFalse);
    });

    test('يعوّض الرابط الناقص برابط آخر إصدار', () {
      final r = UpdateCheckService.parseRelease({'tag_name': '3.11.0'});
      expect(r.ok, isTrue);
      expect(r.info!.url, contains(UpdateCheckService.repo));
      expect(r.info!.notes, isEmpty);
    });
  });
}

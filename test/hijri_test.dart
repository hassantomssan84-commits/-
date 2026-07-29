import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:adhkar_app/data/changelog_data.dart';
import 'package:adhkar_app/utils/hijri.dart';

void main() {
  group('gregorianToHijri', () {
    test('يعطي تاريخاً هجرياً صالحاً على مدى ٥٠ سنة ميلادية', () {
      var d = DateTime.utc(2000, 1, 1);
      final end = DateTime.utc(2050, 1, 1);
      while (d.isBefore(end)) {
        final h = gregorianToHijri(d);
        expect(h.month, inInclusiveRange(1, 12), reason: 'شهر غير صالح عند $d');
        expect(h.day, inInclusiveRange(1, 30), reason: 'يوم غير صالح عند $d');
        expect(h.year, inInclusiveRange(1400, 1500), reason: 'سنة غير صالحة عند $d');
        d = d.add(const Duration(days: 1));
      }
    });

    test('يتقدّم يوماً واحداً مع كل يوم ميلادي (أو يبدأ شهراً جديداً)', () {
      var d = DateTime.utc(2026, 1, 1);
      var prev = gregorianToHijri(d);
      for (var i = 0; i < 400; i++) {
        d = d.add(const Duration(days: 1));
        final h = gregorianToHijri(d);
        if (h.month == prev.month && h.year == prev.year) {
          expect(h.day, prev.day + 1, reason: 'قفزة داخل نفس الشهر عند $d');
        } else {
          expect(h.day, 1, reason: 'الشهر الجديد يجب أن يبدأ باليوم ١ عند $d');
          expect(prev.day, inInclusiveRange(29, 30),
              reason: 'الشهر السابق يجب أن ينتهي بـ ٢٩ أو ٣٠ عند $d');
        }
        prev = h;
      }
    });

    test('الضبط اليدوي يزيح النتيجة بنفس عدد الأيام', () {
      final base = DateTime.utc(2026, 7, 29);
      for (final adj in [-2, -1, 0, 1, 2]) {
        final adjusted = gregorianToHijri(base, adjustment: adj);
        final shifted = gregorianToHijri(base.add(Duration(days: adj)));
        expect(adjusted.year, shifted.year);
        expect(adjusted.month, shifted.month);
        expect(adjusted.day, shifted.day);
      }
    });
  });

  group('التنسيق', () {
    test('formatHijri', () {
      expect(formatHijri(const HijriDate(1447, 1, 10)), '10 محرم 1447هـ');
      expect(formatHijri(const HijriDate(1447, 12, 9)), '9 ذو الحجة 1447هـ');
    });

    test('formatWeekday يطابق أيام الأسبوع الميلادية', () {
      // ٢٩ يوليو ٢٠٢٦ يوافق يوم الأربعاء
      expect(formatWeekday(DateTime.utc(2026, 7, 29)), 'الأربعاء');
      expect(formatWeekday(DateTime.utc(2026, 7, 31)), 'الجمعة');
      expect(formatWeekday(DateTime.utc(2026, 8, 2)), 'الأحد');
    });

    test('formatGregorian', () {
      expect(formatGregorian(DateTime.utc(2026, 7, 29)), 'الأربعاء، 29 يوليو 2026م');
    });

    test('أسماء الشهور والأيام مكتملة', () {
      expect(hijriMonthNames, hasLength(12));
      expect(gregorianMonthNames, hasLength(12));
      expect(arabicWeekdayNames, hasLength(7));
    });
  });

  group('currentOccasion', () {
    String? titleOf(int month, int day) =>
        currentOccasion(HijriDate(1447, month, day))?.title;

    test('عاشوراء في ٩ و١٠ محرم', () {
      expect(titleOf(1, 9), 'عاشوراء');
      expect(titleOf(1, 10), 'عاشوراء');
      expect(titleOf(1, 8), isNull);
    });

    test('العشر من ذي الحجة ويوم عرفة', () {
      expect(titleOf(12, 1), 'العشر من ذي الحجة');
      expect(titleOf(12, 8), 'العشر من ذي الحجة');
      expect(titleOf(12, 9), contains('عرفة'));
    });

    test('العيدان وأيام التشريق تسبق أيام البيض في الأولوية', () {
      expect(titleOf(12, 10), 'عيد الأضحى');
      expect(titleOf(12, 11), 'أيام التشريق');
      // ١٣ ذي الحجة يوم تشريق يحرم صيامه — يجب ألا يُعرض كيوم بيض
      expect(titleOf(12, 13), 'أيام التشريق');
      // ١٤ و١٥ خارج أيام التشريق فتُعرض كأيام بيض
      expect(titleOf(12, 14), 'أيام البيض');
      expect(titleOf(12, 15), 'أيام البيض');
      expect(titleOf(10, 1), 'عيد الفطر');
    });

    test('رمضان', () {
      expect(titleOf(9, 1), 'بداية شهر رمضان');
      expect(titleOf(9, 22), contains('العشر الأواخر'));
      // أيام البيض لا تظهر في رمضان لأن الشهر كله صيام
      expect(titleOf(9, 13), isNull);
      expect(titleOf(9, 15), isNull);
    });

    test('أيام البيض في بقية الشهور', () {
      for (final day in [13, 14, 15]) {
        expect(titleOf(2, day), 'أيام البيض');
        expect(titleOf(7, day), 'أيام البيض');
      }
      expect(titleOf(2, 12), isNull);
      expect(titleOf(2, 16), isNull);
    });

    test('الأدعية المرفقة غير فارغة ولها مصدر', () {
      for (var month = 1; month <= 12; month++) {
        for (var day = 1; day <= 30; day++) {
          final occ = currentOccasion(HijriDate(1447, month, day));
          if (occ == null) continue;
          expect(occ.duas, isNotEmpty, reason: 'مناسبة بلا أدعية: $month/$day');
          for (final dua in occ.duas) {
            expect(dua.title.trim(), isNotEmpty);
            expect(dua.text.trim(), isNotEmpty);
            expect(dua.source.trim(), isNotEmpty);
          }
        }
      }
    });
  });

  group('سجل التحديثات', () {
    // نافذة "ما الجديد" تبحث عن مفتاح يطابق إصدار pubspec تماماً؛ نسيان إضافة
    // المفتاح عند رفع الإصدار يعني أن المستخدمين لن يروا شيئاً بعد التحديث.
    test('يحتوي على مدخل لإصدار pubspec الحالي', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match = RegExp(r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)', multiLine: true)
          .firstMatch(pubspec);
      expect(match, isNotNull, reason: 'تعذّر قراءة الإصدار من pubspec.yaml');
      final version = match!.group(1)!;
      expect(changelog.keys, contains(version),
          reason: 'أضف مدخلاً للإصدار $version في lib/data/changelog_data.dart');
    });

    test('كل إصدار له بند واحد على الأقل', () {
      changelog.forEach((version, entries) {
        expect(entries, isNotEmpty, reason: 'الإصدار $version بلا بنود');
        for (final e in entries) {
          expect(e.trim(), isNotEmpty);
        }
      });
    });
  });
}

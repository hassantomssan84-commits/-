import 'package:flutter_test/flutter_test.dart';

import 'package:adhkar_app/data/adhkar_data.dart';

/// الباب ٢٧ في hisnmuslim يغطي المعرّفات ٧٥-٩٨، والباب ٢٨ يغطي ٩٩-١١١.
const _morningEveningRange = (75, 98);
const _sleepRange = (99, 111);

void main() {
  group('خريطة التلاوة الصوتية', () {
    test('كل فهرس مربوط يقع داخل قائمته — لا إشارة إلى ذكر غير موجود', () {
      for (var i = 0; i < morningAdhkar.length; i++) {
        expect(adhkarAudioUrl(0, i), anyOf(isNull, isA<String>()));
      }
      // فهرس خارج القائمة (ذكر مخصّص أضافه المستخدم) لا تلاوة له
      expect(adhkarAudioUrl(0, morningAdhkar.length), isNull);
      expect(adhkarAudioUrl(1, eveningAdhkar.length), isNull);
      expect(adhkarAudioUrl(2, sleepAdhkar.length), isNull);
      expect(adhkarAudioUrl(0, 999), isNull);
    });

    test('المعرّفات تقع في نطاق الباب الصحيح', () {
      int idOf(String url) =>
          int.parse(RegExp(r'/(\d+)\.mp3$').firstMatch(url)!.group(1)!);

      for (final entry in [(0, morningAdhkar.length), (1, eveningAdhkar.length)]) {
        for (var i = 0; i < entry.$2; i++) {
          final url = adhkarAudioUrl(entry.$1, i);
          if (url == null) continue;
          final id = idOf(url);
          expect(id, inInclusiveRange(_morningEveningRange.$1, _morningEveningRange.$2),
              reason: 'الجلسة ${entry.$1} الذكر $i يشير إلى باب آخر');
        }
      }
      for (var i = 0; i < sleepAdhkar.length; i++) {
        final url = adhkarAudioUrl(2, i);
        if (url == null) continue;
        expect(idOf(url), inInclusiveRange(_sleepRange.$1, _sleepRange.$2),
            reason: 'ذكر النوم $i يشير إلى باب آخر');
      }
    });

    test('الروابط تستخدم https ونطاق المصدر المعتمد', () {
      final url = adhkarAudioUrl(2, 0);
      expect(url, isNotNull);
      expect(url, startsWith('https://hisnmuslim.com/audio/ar/'));
      expect(url, endsWith('.mp3'));
    });

    test('أذكار النوم مغطّاة بالكامل', () {
      for (var i = 0; i < sleepAdhkar.length; i++) {
        expect(adhkarAudioUrl(2, i), isNotNull, reason: 'ذكر النوم $i بلا تلاوة');
      }
    });

    test('التغطية لم تنخفض عمّا رُوجع يدوياً', () {
      int covered(int tab, int len) => List.generate(len, (i) => i)
          .where((i) => adhkarAudioUrl(tab, i) != null)
          .length;
      // الأذكار غير المغطّاة متروكة عمداً لعدم وجود مقابل دقيق في المصدر
      expect(covered(0, morningAdhkar.length), 23); // من ٢٩
      expect(covered(1, eveningAdhkar.length), 23); // من ٢٨
      expect(covered(2, sleepAdhkar.length), 15);   // من ١٥ — تغطية كاملة
    });

    test('الأذكار المتشابهة تتشارك التلاوة عمداً', () {
      // المعوّذات الثلاث مدخل واحد في المصدر
      expect(adhkarAudioUrl(0, 4), adhkarAudioUrl(0, 5));
      expect(adhkarAudioUrl(0, 5), adhkarAudioUrl(0, 6));
      // تسبيح النوم الثلاثي كذلك
      expect(adhkarAudioUrl(2, 6), adhkarAudioUrl(2, 7));
      expect(adhkarAudioUrl(2, 7), adhkarAudioUrl(2, 8));
    });

    test('التسبيح المفرد بلا تلاوة — المصدر لا يفرده', () {
      // سبحان الله / الحمد لله / الله أكبر مفردة (١٠٠ مرة) في الصباح والمساء
      for (final i in [23, 24, 25]) {
        expect(adhkarAudioUrl(0, i), isNull);
      }
      for (final i in [22, 23, 24]) {
        expect(adhkarAudioUrl(1, i), isNull);
      }
    });
  });
}

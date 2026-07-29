import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:adhkar_app/data/adhkar_data.dart';
import 'package:adhkar_app/services/widget_service.dart';
import 'package:adhkar_app/state/app_state.dart';
import 'package:adhkar_app/utils/hijri.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await appState.init();
  });

  group('نصوص ودجت الشاشة الرئيسية', () {
    test('سطر الجلسة يعرض المنجز من الإجمالي', () {
      final line = WidgetService.sessionLine(0);
      expect(line, startsWith('الصباح'));
      expect(line, contains('/'));
      expect(line, contains('${appState.sessionTotal(0)}'));
      expect(line, contains('0 /'), reason: 'لم يُنجز شيء بعد');
    });

    test('الجلسة المكتملة تُعرض كـ «تمّت» لا كنسبة', () {
      // إكمال كل أذكار الصباح
      for (var i = 0; i < morningAdhkar.length; i++) {
        appState.m[i] = morningAdhkar[i].count;
      }
      expect(appState.sessionDone(0), isTrue);
      expect(WidgetService.sessionLine(0), contains('تمّت'));
      expect(WidgetService.sessionLine(0), isNot(contains('/')));
    });

    test('كل جلسة تحمل اسمها الصحيح', () {
      expect(WidgetService.sessionLine(0), startsWith('الصباح'));
      expect(WidgetService.sessionLine(1), startsWith('المساء'));
      expect(WidgetService.sessionLine(2), startsWith('النوم'));
    });

    test('سطر السلسلة يصرّف العدد عربياً', () {
      appState.streak = 0;
      expect(WidgetService.streakLine(), contains('يوماً'));
      appState.streak = 1;
      expect(WidgetService.streakLine(), contains('1 يوم'));
      appState.streak = 2;
      expect(WidgetService.streakLine(), contains('يومان'));
      appState.streak = 30;
      expect(WidgetService.streakLine(), contains('30 يوماً'));
    });

    test('سطر السلسلة يعرض رمز الشجرة المناسب', () {
      appState.streak = 0;
      expect(WidgetService.streakLine(), startsWith('🌰'));
      appState.streak = 100;
      expect(WidgetService.streakLine(), startsWith('🌳'));
    });

    test('السطر الهجري يحمل يوماً واسم شهر معروفاً', () {
      final line = WidgetService.hijriLine();
      expect(hijriMonthNames.any((m) => line.endsWith(m)), isTrue,
          reason: 'اسم شهر غير معروف في: $line');
      expect(RegExp(r'^\d{1,2} ').hasMatch(line), isTrue);
    });
  });

  group('sessionTotal', () {
    test('يطابق طول القائمة الأصلية قبل أي حذف أو إضافة', () {
      expect(appState.sessionTotal(0), morningAdhkar.length);
      expect(appState.sessionTotal(1), eveningAdhkar.length);
      expect(appState.sessionTotal(2), sleepAdhkar.length);
    });

    test('لا يتأثر بالجلسة المفتوحة حالياً', () {
      appState.tab = 2;
      expect(appState.sessionTotal(0), morningAdhkar.length,
          reason: 'إجمالي الصباح يجب ألا يتبع التبويب المفتوح');
    });
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:adhkar_app/services/backup_service.dart';
import 'package:adhkar_app/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppState> freshState() async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.init();
    return s;
  }

  group('حالة النسخ الاحتياطي', () {
    test('لقطة واحدة يومياً كحد أقصى', () async {
      final s = await freshState();
      expect(s.shouldAutoBackup, isTrue, reason: 'لا توجد لقطة بعد');
      s.markAutoBackedUp();
      expect(s.shouldAutoBackup, isFalse, reason: 'أُخذت لقطة اليوم');
    });

    test('الإطفاء يمنع اللقطات', () async {
      final s = await freshState();
      s.setAutoBackupEnabled(false);
      expect(s.shouldAutoBackup, isFalse);
      s.setAutoBackupEnabled(true);
      expect(s.shouldAutoBackup, isTrue);
    });

    test('عمر آخر نسخة دائمة يبدأ فارغاً ثم يُصفَّر عند المشاركة', () async {
      final s = await freshState();
      expect(s.sharedBackupAgeDays, isNull);
      s.markBackupShared();
      expect(s.sharedBackupAgeDays, 0);
    });

    test('الإعدادات تبقى بعد إعادة التشغيل', () async {
      final s = await freshState();
      s.setAutoBackupEnabled(false);
      s.markBackupShared();
      await s.save();

      final restored = AppState();
      await restored.init();
      expect(restored.autoBackupEnabled, isFalse);
      expect(restored.sharedBackupAgeDays, 0);
    });
  });

  group('محتوى النسخة', () {
    test('exportBackup ينتج JSON صالحاً يحمل التقدّم', () async {
      final s = await freshState();
      s.streak = 12;
      s.timeM = '05:11';
      await s.save();

      final raw = s.exportBackup();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      expect(decoded['streak'], 12);
      expect(decoded['timeM'], '05:11');
      expect(decoded.containsKey('m'), isTrue, reason: 'أعداد الأذكار مطلوبة');
    });

    test('importBackup يستعيد الحالة ويرفض التالف', () async {
      final source = await freshState();
      source.streak = 7;
      source.timeE = '17:45';
      final raw = source.exportBackup();

      final target = await freshState();
      expect(target.streak, 0);
      expect(target.importBackup(raw), isTrue);
      expect(target.streak, 7);
      expect(target.timeE, '17:45');

      // نص ليس JSON، أو JSON بلا حقول الأذكار — كلاهما مرفوض
      expect(target.importBackup('ليس ملفاً'), isFalse);
      expect(target.importBackup('{"foo":1}'), isFalse);
      expect(target.streak, 7, reason: 'الرفض لا يمسّ الحالة الحالية');
    });

    test('BackupService.restore يقرأ من ملف حقيقي إلى الحالة العامة', () async {
      // BackupService يعمل على appState العام، فنُهيّئه هو لا نسخة منفصلة
      SharedPreferences.setMockInitialValues({});
      await appState.init();
      appState.streak = 21;
      appState.timeS = '23:15';

      final dir = await Directory.systemTemp.createTemp('adhkar-test-');
      final file = File('${dir.path}/adhkar-auto-2026-07-29.json');
      await file.writeAsString(appState.exportBackup());

      appState.streak = 0;
      appState.timeS = '22:00';
      expect(await BackupService.restore(file), isTrue);
      expect(appState.streak, 21);
      expect(appState.timeS, '23:15');

      await file.writeAsString('{ نص تالف');
      expect(await BackupService.restore(file), isFalse);
      expect(appState.streak, 21, reason: 'الفشل لا يمسّ الحالة');
      await dir.delete(recursive: true);
    });

    test('restore على ملف غير موجود يفشل بلطف', () async {
      SharedPreferences.setMockInitialValues({});
      await appState.init();
      final missing = File('${Directory.systemTemp.path}/'
          'missing-${DateTime.now().microsecondsSinceEpoch}.json');
      expect(await BackupService.restore(missing), isFalse);
    });
  });
}

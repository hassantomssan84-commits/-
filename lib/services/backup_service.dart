import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../state/app_state.dart';

/// نسخة احتياطية محفوظة على الجهاز
class BackupFile {
  final File file;
  final DateTime savedAt;
  final int bytes;
  const BackupFile(this.file, this.savedAt, this.bytes);

  String get name => file.uri.pathSegments.last;
}

/// نسخ احتياطي تلقائي: لقطة يومية من حالة التطبيق تُحفظ على الجهاز، مع
/// الاحتفاظ بآخر [keepCount] نسخ فقط.
///
/// حدوده الصريحة: المجلد خاص بالتطبيق، فالنسخ تنجو من تحديث التطبيق ومن أي
/// خطأ يُفسد البيانات، لكنها **تُحذف مع إلغاء تثبيت التطبيق**. النسخة الدائمة
/// الوحيدة هي التي يشاركها المستخدم ويحفظها خارج الجهاز.
class BackupService {
  static const keepCount = 5;
  static const _dirName = 'backups';
  static const _prefix = 'adhkar-auto-';

  /// المجلد الخارجي الخاص بالتطبيق مُفضَّل: يبقى بعد التحديث ويظهر في مدير
  /// الملفات، ونرجع للتخزين الداخلي إن تعذّر
  static Future<Directory> _dir() async {
    Directory? base;
    try {
      base = await getExternalStorageDirectory();
    } catch (_) {
      base = null;
    }
    base ??= await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/$_dirName');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static String _stamp(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// يُنشئ نسخة اليوم إن لم تكن موجودة، ويحذف الأقدم زيادةً عن الحد.
  /// يُعيد الملف المكتوب، أو null إن تعذّرت الكتابة.
  static Future<File?> createSnapshot() async {
    try {
      final dir = await _dir();
      final file = File('${dir.path}/$_prefix${_stamp(DateTime.now())}.json');
      await file.writeAsString(appState.exportBackup(), flush: true);
      await _prune(dir);
      return file;
    } catch (_) {
      // امتلاء التخزين أو منع الوصول لا يعطّل التطبيق
      return null;
    }
  }

  static Future<void> _prune(Directory dir) async {
    final files = await list(dir: dir);
    for (final b in files.skip(keepCount)) {
      try {
        await b.file.delete();
      } catch (_) {/* تجاهل فشل حذف ملف واحد */}
    }
  }

  /// النسخ المحفوظة مرتّبة من الأحدث إلى الأقدم
  static Future<List<BackupFile>> list({Directory? dir}) async {
    try {
      final d = dir ?? await _dir();
      if (!await d.exists()) return [];
      final out = <BackupFile>[];
      await for (final e in d.list()) {
        if (e is! File || !e.path.endsWith('.json')) continue;
        if (!e.uri.pathSegments.last.startsWith(_prefix)) continue;
        final stat = await e.stat();
        out.add(BackupFile(e, stat.modified, stat.size));
      }
      out.sort((a, b) => b.savedAt.compareTo(a.savedAt));
      return out;
    } catch (_) {
      return [];
    }
  }

  /// يستعيد الحالة من ملف نسخة — يُعيد false إن كان الملف تالفاً أو ناقصاً
  static Future<bool> restore(File file) async {
    try {
      return appState.importBackup(await file.readAsString());
    } catch (_) {
      return false;
    }
  }
}

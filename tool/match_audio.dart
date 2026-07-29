// أداة تطوير (لا تُشحن مع التطبيق): تُطابق أذكار الجلسات في adhkar_data.dart
// مع أدعية hisnmuslim.com لاستخراج معرّفات الملفات الصوتية آلياً بدل تخمينها.
//
// الاستخدام:
//   dart run tool/match_audio.dart <مسار c27.json> <مسار c28.json>
//
// تطبع كل ذكر مع أفضل تطابق ونسبة التشابه، حتى تُراجَع النتائج يدوياً قبل
// إدخالها في adhkar_data.dart — التطابق الخاطئ يعني تشغيل دعاء غير الذكر.

import 'dart:convert';
import 'dart:io';

import 'package:adhkar_app/data/adhkar_data.dart';

/// تجريد النص العربي: حذف التشكيل وعلامات الترقيم وتوحيد صور الألف والهمزة
/// والتاء المربوطة، ليصمد التطابق أمام اختلافات الرسم بين المصدرين.
String normalize(String s) {
  final noHarakat = s.replaceAll(RegExp(r'[ً-ْٰـ]'), '');
  final unified = noHarakat
      .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي');
  return unified.replaceAll(RegExp(r'[^ء-ي]'), '');
}

/// نسبة تشابه بسيطة على ثلاثيات الحروف — كافية للتمييز بين أدعية مختلفة
double similarity(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0;
  Set<String> grams(String s) => {
        for (var i = 0; i + 3 <= s.length; i++) s.substring(i, i + 3),
      };
  final ga = grams(a), gb = grams(b);
  if (ga.isEmpty || gb.isEmpty) return a == b ? 1 : 0;
  return ga.intersection(gb).length / ga.union(gb).length;
}

class Source {
  final int id;
  final String text;
  Source(this.id, this.text);
}

List<Source> loadChapter(String path) {
  final raw = File(path).readAsStringSync().replaceFirst('﻿', '');
  final json = jsonDecode(raw) as Map<String, dynamic>;
  final entries = json.values.first as List;
  return [
    for (final e in entries)
      Source((e['ID'] as num).toInt(), e['ARABIC_TEXT'] as String),
  ];
}

void report(String label, List<Dhikr> list, List<Source> sources) {
  stdout.writeln('\n════════ $label (${list.length} ذكراً) ════════');
  for (var i = 0; i < list.length; i++) {
    final target = normalize(list[i].text);
    Source? best;
    var bestScore = 0.0;
    for (final s in sources) {
      final score = similarity(target, normalize(s.text));
      if (score > bestScore) {
        bestScore = score;
        best = s;
      }
    }
    final pct = (bestScore * 100).toStringAsFixed(0);
    final name = list[i].name ?? list[i].text;
    final label = name.length > 42 ? '${name.substring(0, 42)}…' : name;
    final flag = bestScore >= 0.60 ? '✓' : (bestScore >= 0.40 ? '?' : '✗');
    stdout.writeln('$flag [$i] id=${best?.id ?? "-"} ($pct%)  $label');
  }
}

void main(List<String> args) {
  if (args.length < 2) {
    stderr.writeln('الاستخدام: dart run tool/match_audio.dart <c27.json> <c28.json>');
    exit(64);
  }
  final morningEvening = loadChapter(args[0]);
  final sleep = loadChapter(args[1]);
  stdout.writeln('المصدر: ${morningEvening.length} مدخلاً للصباح/المساء، '
      '${sleep.length} للنوم');
  report('الصباح', morningAdhkar, morningEvening);
  report('المساء', eveningAdhkar, morningEvening);
  report('النوم', sleepAdhkar, sleep);
}

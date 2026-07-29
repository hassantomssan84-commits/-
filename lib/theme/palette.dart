import 'package:flutter/material.dart';

import '../state/app_state.dart';

// ── الثيمات ────────────────────────────────────────────────────
class Palette {
  final Color bg, card, ink, ink2, gold, goldSoft, track, done;
  final String key, label, emoji;
  const Palette(this.bg, this.card, this.ink, this.ink2, this.gold,
      this.goldSoft, this.track, this.done,
      {required this.key, required this.label, required this.emoji});

  // 1 فجر — الحالي الصباح
  static const dawn = Palette(
    Color(0xFFFBF5E9), Color(0xFFFFFDF7),
    Color(0xFF2C2316), Color(0xFF6B5B3E),
    Color(0xFF9A6A1F), Color(0xFFC9A24B),
    Color(0xFFE8DCC2), Color(0xFF3E7C4F),
    key: 'dawn', label: 'فجر', emoji: '🌅');

  // 2 ليل — الحالي المساء
  static const night = Palette(
    Color(0xFF101728), Color(0xFF1A2338),
    Color(0xFFEDE7D5), Color(0xFFA89E84),
    Color(0xFFD4B05E), Color(0xFFC9A24B),
    Color(0xFF2A3550), Color(0xFF7FBF8E),
    key: 'night', label: 'ليل', emoji: '🌙');

  // 3 زيتون — أخضر طبيعي هادئ
  static const olive = Palette(
    Color(0xFFF2F5EE), Color(0xFFFAFCF7),
    Color(0xFF1A2B18), Color(0xFF4A6B3A),
    Color(0xFF4E7C35), Color(0xFF79A857),
    Color(0xFFD0E4C4), Color(0xFF3A7A4A),
    key: 'olive', label: 'زيتون', emoji: '🌿');

  // 4 ورقي — أبيض نظيف كالمصحف
  static const paper = Palette(
    Color(0xFFFDFCF8), Color(0xFFFFFFFF),
    Color(0xFF1A1A14), Color(0xFF666655),
    Color(0xFF7A6A30), Color(0xFFA89040),
    Color(0xFFE8E4D8), Color(0xFF4A7A5A),
    key: 'paper', label: 'ورقي', emoji: '🤍');

  // 5 تراب — بني دافئ تراثي
  static const earth = Palette(
    Color(0xFFF5EFE6), Color(0xFFFFF8F0),
    Color(0xFF2B1F0F), Color(0xFF7A5A35),
    Color(0xFF8A6025), Color(0xFFB08040),
    Color(0xFFE0CEB0), Color(0xFF5A7A4A),
    key: 'earth', label: 'تراب', emoji: '🟫');

  // 6 أسود — AMOLED لتوفير البطارية
  static const black = Palette(
    Color(0xFF000000), Color(0xFF0D0D0D),
    Color(0xFFE8E4D8), Color(0xFF888070),
    Color(0xFFC8A84A), Color(0xFFA89038),
    Color(0xFF1A1A1A), Color(0xFF6AAA7A),
    key: 'black', label: 'أسود', emoji: '🌑');

  // 7 فيروزي — هادئ منعش
  static const turquoise = Palette(
    Color(0xFFEAF6F6), Color(0xFFFFFFFF),
    Color(0xFF12302E), Color(0xFF4A7472),
    Color(0xFF1A8F86), Color(0xFF4DBCB2),
    Color(0xFFCDE8E6), Color(0xFF3E7C4F),
    key: 'turquoise', label: 'فيروزي', emoji: '💎');

  // 8 عنابي — دافئ تراثي
  static const burgundy = Palette(
    Color(0xFFFAF0F0), Color(0xFFFFFBFB),
    Color(0xFF2E1212), Color(0xFF7A4A4A),
    Color(0xFF8E2A3B), Color(0xFFB8556A),
    Color(0xFFE8CDD2), Color(0xFF3E7C4F),
    key: 'burgundy', label: 'عنابي', emoji: '🍷');

  // 9 محيط — أزرق ليلي عميق
  static const ocean = Palette(
    Color(0xFF0A1A2E), Color(0xFF13243D),
    Color(0xFFE3EEF7), Color(0xFF8FA8C0),
    Color(0xFF4FA8D8), Color(0xFF7CC0E8),
    Color(0xFF1F3A56), Color(0xFF6AAA7A),
    key: 'ocean', label: 'محيط', emoji: '🌊');

  // 10 وردي — ناعم مهدّئ
  static const rose = Palette(
    Color(0xFFFBF0F3), Color(0xFFFFFAFB),
    Color(0xFF301A22), Color(0xFF7A4F5C),
    Color(0xFFC2547D), Color(0xFFDB85A6),
    Color(0xFFF0D4DE), Color(0xFF3E7C4F),
    key: 'rose', label: 'وردي', emoji: '🌸');

  // 11 بنفسجي — أرجواني فاتح
  static const violet = Palette(
    Color(0xFFF3F0FA), Color(0xFFFCFAFF),
    Color(0xFF221A30), Color(0xFF5F567A),
    Color(0xFF6B4FA0), Color(0xFF9683C4),
    Color(0xFFDCD4F0), Color(0xFF3E7C4F),
    key: 'violet', label: 'بنفسجي', emoji: '💜');

  // 12 قهوة — بني غامق دافئ
  static const coffee = Palette(
    Color(0xFF1C140F), Color(0xFF2A1F17),
    Color(0xFFEEE3D5), Color(0xFFA08A72),
    Color(0xFFC8915A), Color(0xFFD9AD7E),
    Color(0xFF3A2C20), Color(0xFF6AAA7A),
    key: 'coffee', label: 'قهوة', emoji: '🟤');

  static const all = [dawn, night, olive, paper, earth, black,
      turquoise, burgundy, ocean, rose, violet, coffee];

  static Palette byKey(String key) =>
      all.firstWhere((p) => p.key == key, orElse: () => dawn);

  /// الثيم الحالي للجلسة — يقرأ اختيار المستخدم
  static Palette forSession(int tab) {
    final key = tab == 0 ? appState.themeM
        : (tab == 1 ? appState.themeE
        : (tab == 2 ? appState.themeS : appState.themeH));
    return byKey(key);
  }
}

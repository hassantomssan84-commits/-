import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../theme/palette.dart';
import '../utils/hijri.dart';
import '../utils/streak_tree.dart';

class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p   = Palette.forSession(appState.tab);
    final w   = appState.rangeStats(7);
    final mo  = appState.rangeStats(30);
    final hm  = appState.hijriMonthStats();
    const names = ['أحد', 'اثنين', 'ثلاثاء', 'أربعاء', 'خميس', 'جمعة', 'سبت'];

    // ── مخطط آخر 30 يوم ──────────────────────────────────────
    final bars = <Widget>[];
    for (var k = 29; k >= 0; k--) {
      final day  = DateTime.now().subtract(Duration(days: k));
      final info = appState.dayInfo(day.toIso8601String().substring(0, 10));
      double mH = 0, eH = 0, sH = 0;
      if (info != null) {
        mH = info['mt'] > 0 ? (info['md'] / info['mt']).clamp(0.0, 1.0) : 0;
        eH = info['et'] > 0 ? (info['ed'] / info['et']).clamp(0.0, 1.0) : 0;
        sH = info['st'] != null && info['sd'] != null && info['st'] > 0
            ? (info['sd'] / info['st']).clamp(0.0, 1.0) : 0;
      }
      final isToday = k == 0;
      bars.add(Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              // ثلاثة شرائح: صباح / مساء / نوم — الحد الأقصى لكل شريحة 18
              // بكسل بحيث لا يتجاوز مجموع الثلاث (54) ارتفاع الحاوية (80)
              // حتى في يوم مكتمل تماماً، فلا يطغى الرسم على وسم "نوم" أسفله
              Column(mainAxisSize: MainAxisSize.min, children: [
                _barSeg(22 * mH, p.gold),
                _barSeg(22 * eH, p.done),
                _barSeg(22 * sH, p.goldSoft),
              ]),
              const SizedBox(height: 2),
              Container(
                width: isToday ? 5 : 3,
                height: isToday ? 5 : 3,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isToday ? p.gold : p.track,
                ),
              ),
            ],
          ),
        ),
      ));
    }

    // ── دوائر أيام الأسبوع ───────────────────────────────────
    final weekCells = <Widget>[];
    for (var k = 6; k >= 0; k--) {
      final day  = DateTime.now().subtract(Duration(days: k));
      final info = appState.dayInfo(day.toIso8601String().substring(0, 10));
      Color? bg; String mark = ''; bool full = false;
      if (info != null) {
        final mDone = info['md'] >= info['mt'];
        final eDone = info['ed'] >= info['et'];
        final sDone = info['sd'] != null && info['st'] != null &&
            info['sd'] >= info['st'];
        final doneCount = (mDone ? 1 : 0) + (eDone ? 1 : 0) + (sDone ? 1 : 0);
        full = doneCount == 3;
        if (full) { bg = p.done; mark = '✓'; }
        else if (doneCount > 0) { bg = p.goldSoft; mark = '$doneCount/3'; }
      }
      weekCells.add(Expanded(child: Column(children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 400),
          width: 36, height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: bg ?? p.track.withOpacity(.4),
            border: Border.all(
                color: full ? p.done : p.track, width: full ? 2 : 1),
            boxShadow: full ? [BoxShadow(
                color: p.done.withOpacity(.3), blurRadius: 8)] : [],
          ),
          alignment: Alignment.center,
          child: Text(mark, style: TextStyle(
              color: Colors.white, fontSize: mark.length > 1 ? 11 : 13)),
        ),
        const SizedBox(height: 4),
        Text(names[day.weekday % 7],
            style: TextStyle(fontSize: 10, color: p.ink2)),
      ])));
    }

    Widget card(String v, String l) => Expanded(child: Container(
      margin: const EdgeInsets.all(4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: p.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.track)),
      child: Column(children: [
        Text(v, style: TextStyle(fontSize: 17,
            fontWeight: FontWeight.bold, color: p.gold)),
        const SizedBox(height: 3),
        Text(l, style: TextStyle(fontSize: 10, color: p.ink2),
            textAlign: TextAlign.center),
      ]),
    ));

    Widget h(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(6, 14, 6, 6),
      child: Row(children: [
        Container(width: 3, height: 16,
            margin: const EdgeInsets.only(left: 6),
            decoration: BoxDecoration(
                color: p.gold, borderRadius: BorderRadius.circular(2))),
        Text(t, style: TextStyle(
            color: p.gold, fontWeight: FontWeight.bold, fontSize: 15)),
      ]),
    );

    // أسطورة المخطط
    Widget legend(Color c, String l) => Row(
      mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, margin: const EdgeInsets.only(left: 4),
            decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
        Text(l, style: TextStyle(color: p.ink2, fontSize: 11)),
      ]);

    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(backgroundColor: p.bg, foregroundColor: p.ink,
        title: Text('۞ الإحصائيات', style: TextStyle(fontFamily: 'Amiri',
            color: p.gold, fontWeight: FontWeight.bold))),
      body: ListView(padding: const EdgeInsets.all(12), children: [

        // ── مخطط 30 يوم ───────────────────────────────────────
        h('آخر 30 يوماً — رسم بياني'),
        Container(
          height: 92,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          decoration: BoxDecoration(
            color: p.card, borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.track),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: bars,
          ),
        ),
        const SizedBox(height: 6),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          legend(p.gold,    'صباح'),
          const SizedBox(width: 12),
          legend(p.done,    'مساء'),
          const SizedBox(width: 12),
          legend(p.goldSoft,'نوم'),
        ]),

        // ── دوائر الأسبوع ─────────────────────────────────────
        h('آخر 7 أيام'),
        Row(children: weekCells),
        const SizedBox(height: 8),
        Row(children: [
          card('${w.full}/7', 'أيام مكتملة'),
          card(fmtDur(w.avgMs), 'متوسط الجلسة'),
        ]),
        Row(children: [
          card('${w.mFull}/7', 'صباح ☀️'),
          card('${w.eFull}/7', 'مساء 🌙'),
          card('${w.sFull}/7', 'نوم 🛏️'),
        ]),

        // ── 30 يوم ────────────────────────────────────────────
        h('الشهر الماضي'),
        Row(children: [
          card('${mo.full}/30', 'أيام مكتملة'),
          card(fmtDur(mo.avgMs), 'متوسط الجلسة'),
        ]),
        Row(children: [
          card('${mo.mFull}/30', 'صباح ☀️'),
          card('${mo.eFull}/30', 'مساء 🌙'),
          card('${mo.sFull}/30', 'نوم 🛏️'),
        ]),

        // ── نسبة الشهر الهجري ─────────────────────────────────
        h('نسبة الشهر الهجري — ${hijriMonthNames[hm.monthNum - 1]}'),
        Builder(builder: (_) {
          // تلوين النسبة حسب المستوى: أخضر ≥ ٨٠، ذهبي ≥ ٥٠، أحمر هادئ أقل
          final Color pct = hm.percent >= 80
              ? const Color(0xFF43A047)
              : (hm.percent >= 50 ? p.gold : const Color(0xFFE57373));
          final diff = hm.percent - hm.prevPercent;
          return Container(
            margin: const EdgeInsets.all(4),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: p.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.track)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center, children: [
                Text('${hm.percent}٪', style: TextStyle(fontSize: 32,
                    fontWeight: FontWeight.bold, color: pct)),
                Text('أنجزت ${hm.done} من ${hm.possible} جلسة\nخلال ${hm.days} يوماً من الشهر',
                    textAlign: TextAlign.left,
                    style: TextStyle(fontSize: 11, color: p.ink2, height: 1.6)),
              ]),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (hm.percent / 100).clamp(0.0, 1.0),
                  minHeight: 10,
                  backgroundColor: p.track,
                  valueColor: AlwaysStoppedAnimation(pct),
                ),
              ),
              // اتجاه المقارنة بالشهر الهجري السابق
              if (hm.hasPrev) ...[
                const SizedBox(height: 10),
                Row(children: [
                  Icon(
                    diff > 0 ? Icons.trending_up
                        : (diff < 0 ? Icons.trending_down : Icons.trending_flat),
                    size: 18,
                    color: diff > 0 ? const Color(0xFF43A047)
                        : (diff < 0 ? const Color(0xFFE57373) : p.ink2),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    diff == 0
                        ? 'كنسبة الشهر الهجري السابق (${hm.prevPercent}٪)'
                        : '${diff > 0 ? '+' : ''}$diff٪ عن الشهر الهجري السابق (${hm.prevPercent}٪)',
                    style: TextStyle(fontSize: 12, color: p.ink2),
                  ),
                ]),
              ],
            ]),
          );
        }),

        // ── خريطة الشهر الهجري (إنجاز يومي) ───────────────────
        h('تقويم الشهر — الإنجاز اليومي'),
        Container(
          margin: const EdgeInsets.all(4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: p.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.track)),
          child: Column(children: [
            Wrap(
              spacing: 6, runSpacing: 6, alignment: WrapAlignment.center,
              children: [
                for (final cell in appState.hijriMonthGrid())
                  Builder(builder: (_) {
                    final d = cell.done;
                    final Color bg = d == null
                        ? p.track.withOpacity(.18)
                        : (d >= 3 ? p.done
                            : (d == 2 ? p.gold
                                : (d == 1 ? p.goldSoft : p.track.withOpacity(.5))));
                    final Color fg = d == null
                        ? p.ink2.withOpacity(.4)
                        : (d >= 1 ? Colors.white : p.ink2);
                    return Container(
                      width: 34, height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text('${cell.day}',
                          style: TextStyle(fontSize: 12, color: fg,
                              fontWeight: FontWeight.w600)),
                    );
                  }),
              ],
            ),
            const SizedBox(height: 10),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              legend(p.track.withOpacity(.5), '٠'),
              const SizedBox(width: 10),
              legend(p.goldSoft, '١'),
              const SizedBox(width: 10),
              legend(p.gold, '٢'),
              const SizedBox(width: 10),
              legend(p.done, '٣ جلسات'),
            ]),
          ]),
        ),

        // ── عام ───────────────────────────────────────────────
        h('إجمالي'),
        Row(children: [
          card('${treeStageEmoji(appState.streak)} ${appState.streak}', 'أيام متتالية'),
          card('🏆 ${appState.bestStreak}', 'أعلى رقم قياسي'),
        ]),
        if (appState.bestStreakDate != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.emoji_events, size: 13, color: p.gold),
              const SizedBox(width: 5),
              Text('سُجّل الرقم القياسي في ${appState.bestStreakDate}',
                  style: TextStyle(fontSize: 11, color: p.ink2)),
            ]),
          ),
        // أوسمة الإنجاز حسب أعلى رقم قياسي
        Builder(builder: (_) {
          const tiers = [
            (3, '🌱'), (7, '🌿'), (30, '🌳'), (100, '🏅'), (365, '👑'),
          ];
          return Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Wrap(
              spacing: 8, runSpacing: 8, alignment: WrapAlignment.center,
              children: [
                for (final t in tiers)
                  Builder(builder: (_) {
                    final reached = appState.bestStreak >= t.$1;
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: reached ? p.gold.withOpacity(.15) : p.track.withOpacity(.25),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: reached ? p.gold : p.track,
                            width: reached ? 1.5 : 1),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(t.$2, style: TextStyle(
                            fontSize: 15,
                            color: reached ? null : p.ink2.withOpacity(.4))),
                        const SizedBox(width: 5),
                        Text('${t.$1}', style: TextStyle(
                            fontSize: 13,
                            fontWeight: reached ? FontWeight.bold : FontWeight.normal,
                            color: reached ? p.gold : p.ink2.withOpacity(.5))),
                      ]),
                    );
                  }),
              ],
            ),
          );
        }),
        Row(children: [
          card(fmtDur(appState.dur["m"]), 'اليوم: صباح ☀️'),
          card(fmtDur(appState.dur["e"]), 'اليوم: مساء 🌙'),
          card(fmtDur(appState.dur["s"]), 'اليوم: نوم 🛏️'),
        ]),
        const SizedBox(height: 20),
      ]),
    );
  }

  static Widget _barSeg(double h, Color c) {
    if (h <= 0) return const SizedBox.shrink();
    return Container(
      height: h, width: double.infinity,
      margin: const EdgeInsets.only(bottom: 1),
      decoration: BoxDecoration(
        color: c, borderRadius: BorderRadius.circular(2)),
    );
  }
}

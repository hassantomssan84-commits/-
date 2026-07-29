import 'package:home_widget/home_widget.dart';

import '../state/app_state.dart';
import '../utils/hijri.dart';
import '../utils/streak_tree.dart';

/// تحديث ودجت الشاشة الرئيسية.
///
/// الودجت لا تحسب شيئاً — نكتب لها نصوصاً جاهزة فتعرضها. المنطق كله يبقى في
/// Dart مصدراً وحيداً للحقيقة، بدل تكراره بلغة Kotlin.
class WidgetService {
  /// يجب أن يطابق اسم الصنف في setup/widget/kotlin/AdhkarWidgetProvider.kt
  static const _provider = 'AdhkarWidgetProvider';
  static const _appGroup = 'com.hassan.adhkar_app';

  static const _sessionLabels = ['الصباح', 'المساء', 'النوم'];

  /// سطر جلسة واحدة: «الصباح ✓ تمّت» أو «الصباح ٧ / ٢٩»
  static String sessionLine(int tab) {
    final label = _sessionLabels[tab];
    final total = appState.sessionTotal(tab);
    if (total == 0) return '$label —';
    final left = appState.remaining(tab);
    if (left == 0) return '$label  ✓ تمّت';
    return '$label  ${total - left} / $total';
  }

  static String streakLine() {
    final s = appState.streak;
    return '${treeStageEmoji(s)}  $s ${s == 1 ? "يوم" : (s == 2 ? "يومان" : "يوماً")}';
  }

  static String hijriLine() {
    final h = gregorianToHijri(DateTime.now(), adjustment: appState.effectiveHijriAdj);
    return '${h.day} ${hijriMonthNames[h.month - 1]}';
  }

  /// يُستدعى بعد كل تغيّر في العدّ. أي فشل يُبتلع: غياب الودجت من الشاشة
  /// الرئيسية ليس خطأً، والمنصات غير المدعومة تتجاهله بصمت.
  static Future<void> update() async {
    try {
      await HomeWidget.setAppGroupId(_appGroup);
      await Future.wait([
        HomeWidget.saveWidgetData<String>('widget_streak', streakLine()),
        HomeWidget.saveWidgetData<String>('widget_morning', sessionLine(0)),
        HomeWidget.saveWidgetData<String>('widget_evening', sessionLine(1)),
        HomeWidget.saveWidgetData<String>('widget_sleep', sessionLine(2)),
        HomeWidget.saveWidgetData<String>('widget_hijri', hijriLine()),
      ]);
      await HomeWidget.updateWidget(name: _provider, androidName: _provider);
    } catch (_) {
      // لا ودجت مضافة، أو منصة لا تدعمها
    }
  }
}

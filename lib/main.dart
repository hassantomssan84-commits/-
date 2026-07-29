import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:vibration/vibration.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'data/adhkar_data.dart';
import 'data/hisn_data.dart';
import 'data/changelog_data.dart';
import 'screens/hisn_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/settings_screen.dart';
import 'services/adhkar_audio.dart';
import 'services/notifications.dart';
import 'services/startup_sync.dart';
import 'services/widget_service.dart';
import 'state/app_state.dart';
import 'theme/palette.dart';
import 'utils/hijri.dart';
import 'utils/share_card.dart';
import 'utils/streak_tree.dart';
import 'widgets/update_dialog.dart';

/// كل أدعية حصن المسلم مُسطّحة في قائمة واحدة (لاستخدامها في ميزة "دعاء اليوم")
final List<MapEntry<HisnCategory, HisnEntry>> _flatHisnEntries = [
  for (final cat in hisnCategories)
    for (final e in cat.entries) MapEntry(cat, e),
];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await appState.init();
  } catch (_) {}
  // اعرض الواجهة فوراً — لا شيء يمنع فتح التطبيق
  runApp(const AdhkarApp());
  // التنبيهات تُجهَّز في الخلفية بعد فتح التطبيق، وأي خطأ فيها لا يوقفه
  unawaited(setupNotifications());
  unawaited(maybeSyncHijri());
  unawaited(maybeAutoBackup());
}


class AdhkarApp extends StatefulWidget {
  const AdhkarApp({super.key});
  @override
  State<AdhkarApp> createState() => _AdhkarAppState();
}

class _AdhkarAppState extends State<AdhkarApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // الخروج من التطبيق = إيقاف مؤقت العدّ تلقائياً
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      appState.pauseTimers();
      AdhkarAudio.instance.stop(); // لا تُكمل التلاوة بعد مغادرة التطبيق
    } else if (state == AppLifecycleState.resumed) {
      // تصفير أذكار اليوم السابق إذا تغيّر التاريخ أثناء بقاء التطبيق في الخلفية
      appState.rolloverIfNeeded();
      // إعادة مزامنة وقت الصلاة عند الرجوع للتطبيق (يقلّل انحراف التوقيت خلال اليوم)
      unawaited(setupNotifications());
      unawaited(maybeSyncHijri());
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) => MaterialApp(
        title: 'أذكار الصباح والمساء',
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        builder: (context, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        theme: ThemeData(
          useMaterial3: true,
          fontFamily: 'Tajawal',
        ),
        home: appState.onboardingSeen
            ? const HomeScreen()
            : const OnboardingScreen(),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late PageController _page;
  Timer? _tick;
  bool _reviewing = false;
  String? _pendingHisnQuery;
  final Set<String> _dailyDuaShownToday = {};
  String? _dailyDuaTrackDate;

  @override
  void initState() {
    super.initState();
    _page = PageController(initialPage: _firstUnfinished());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      appState.rolloverIfNeeded();
      _checkOccasionReminder();
      if (mounted) setState(() {}); // refresh live timer
    });
    appState.addListener(_onState);
    appState.addListener(_syncWidget);
    AdhkarAudio.instance.addListener(_onAudioChanged);
    unawaited(WidgetService.update()); // أول تحديث عند فتح التطبيق
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkOccasionReminder();
      _checkWhatsNew().then((_) => _checkForUpdate());
    });
  }

  /// فحص التحديث يجري بعد "ما الجديد" حتى لا تتزاحم نافذتان عند أول فتح
  /// بعد الترقية — ونافذة "ما الجديد" أولى لأنها تخصّ ما ثُبّت للتو
  Future<void> _checkForUpdate() async {
    try {
      final info = await pendingUpdate();
      if (info == null || !mounted) return;
      await showUpdateDialog(context, Palette.forSession(appState.tab), info);
    } catch (_) {
      // فشل الفحص لا يُزعج المستخدم بشيء
    }
  }

  Future<void> _checkWhatsNew() async {
    if (!mounted) return;
    final info = await PackageInfo.fromPlatform();
    final version = info.version;
    if (!changelog.containsKey(version)) {
      // لا يوجد سجل تحديث لهذا الإصدار — تجاهل بصمت
      if (appState.lastSeenVersion != version) {
        appState.markVersionSeen(version);
      }
      return;
    }
    if (appState.lastSeenVersion == version) return; // عُرض من قبل
    // "أول تشغيل" الحقيقي يُعرف من onboardingSeen (موجود منذ أول إصدار)،
    // وليس من فراغ lastSeenVersion — فهذا الحقل جديد وسيكون فارغاً حتى
    // عند المستخدمين القدامى الذين حدّثوا التطبيق للتو، مما كان يمنع
    // ظهور النافذة لهم خطأً ويُعاملهم كأنهم تثبيت جديد
    final firstRun = !appState.onboardingSeen;
    appState.markVersionSeen(version);
    if (firstRun) return; // لا تُظهر النافذة عند أول تثبيت — المقدمة التعريفية تكفي
    if (!mounted) return;
    final p = Palette.forSession(appState.tab);
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.card,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: p.goldSoft)),
          title: Row(children: [
            Icon(Icons.new_releases_outlined, color: p.gold, size: 22),
            const SizedBox(width: 8),
            Text('ما الجديد',
                style: TextStyle(fontFamily: 'Amiri', color: p.gold,
                    fontWeight: FontWeight.bold, fontSize: 17)),
          ]),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('v$version', style: TextStyle(
                    color: p.gold, fontWeight: FontWeight.bold, fontSize: 15)),
                const SizedBox(height: 8),
                for (final line in changelog[version]!)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('•  ', style: TextStyle(color: p.gold, fontWeight: FontWeight.bold)),
                        Expanded(child: Text(line,
                            style: TextStyle(color: p.ink, fontSize: 14, height: 1.6))),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('حسناً', style: TextStyle(color: p.gold)),
            ),
          ],
        ),
      ),
    );
  }

  void _checkOccasionReminder() {
    if (!mounted) return;
    final occ = appState.pendingOccasionReminder();
    if (occ == null) return;
    appState.markOccasionReminderShown();
    final p = Palette.forSession(appState.tab);
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.card,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: p.goldSoft)),
          title: Row(children: [
            Icon(Icons.notifications_active_outlined, color: p.gold, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text('تذكير: غداً ${occ.title}',
                  style: TextStyle(fontFamily: 'Amiri', color: p.gold,
                      fontWeight: FontWeight.bold, fontSize: 17)),
            ),
          ]),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final dua in occ.duas) ...[
                  Text(dua.title,
                      style: TextStyle(color: p.ink, fontWeight: FontWeight.bold, fontSize: 14)),
                  const SizedBox(height: 4),
                  Text(dua.text,
                      style: TextStyle(fontFamily: 'Amiri', color: p.ink, fontSize: 15, height: 1.7)),
                  const SizedBox(height: 2),
                  Text('﹝${dua.source}﹞', style: TextStyle(color: p.ink2, fontSize: 11)),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('حسناً', style: TextStyle(color: p.gold)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    appState.removeListener(_onState);
    appState.removeListener(_syncWidget);
    _widgetDebounce?.cancel();
    AdhkarAudio.instance.removeListener(_onAudioChanged);
    AdhkarAudio.instance.stop();
    _page.dispose();
    super.dispose();
  }

  void _onState() { if (mounted) setState(() {}); }

  /// العدّ بالضغط يُطلق إشعارات متتابعة بسرعة؛ تحديث الودجت عند كل ضغطة هدر،
  /// فنؤخّره حتى تهدأ الضغطات
  Timer? _widgetDebounce;
  void _syncWidget() {
    _widgetDebounce?.cancel();
    _widgetDebounce = Timer(const Duration(seconds: 2), WidgetService.update);
  }

  /// فشل التشغيل يُبلَّغ مرة واحدة — غالباً انقطاع الإنترنت، فالتلاوة تُبثّ
  /// من hisnmuslim.com ولا تُخزَّن في التطبيق
  void _onAudioChanged() {
    if (!mounted) return;
    if (AdhkarAudio.instance.consumeFailure()) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('تعذّر تشغيل التلاوة — تحقّق من الاتصال بالإنترنت'),
      ));
    }
  }

  int _firstUnfinished() {
    final vo = appState.visibleOrder;
    final i = vo.indexWhere((oi) => appState.countAt(oi) < appState.dhikrAt(oi).count);
    return i == -1 ? 0 : i;
  }

  /// اهتزاز مباشر عبر Android Vibrator API — لا يعتمد على إعداد
  /// "الاهتزاز التفاعلي" في النظام (وهو ما كان يعطّل HapticFeedback على Samsung)
  Future<void> _vib(int ms) async {
    try {
      final has = await Vibration.hasVibrator();
      if (has) {
        Vibration.vibrate(duration: ms);
      } else {
        HapticFeedback.heavyImpact(); // جهاز بلا محرك اهتزاز فعلي
      }
    } catch (_) {
      HapticFeedback.heavyImpact();
    }
  }

  void _tap(int pos) {
    final oi = appState.visibleOrder[pos];
    final completed = appState.tapAt(oi);
    if (appState.vib) _vib(30); // نقرة خفيفة عند كل عدّة
    _maybeCelebrateRecord();
    _cancelStreakGuardIfDayDone();
    if (completed) {
      if (appState.vib) _vib(120); // اهتزاز أقوى عند اكتمال الذكر
      // أذكار هذه الجلسة اكتملت؟ ألغِ تذكير "غير المكتمل" لها
      if (appState.tab < 2 && appState.sessionDone(appState.tab)) {
        NotificationService.cancelUnfinished(appState.tab == 0);
      }
      Future.delayed(const Duration(milliseconds: 550), () {
        if (!mounted) return;
        final next = _nextUnfinished(pos);
        if (next != null) {
          if (appState.vib) _vib(50); // اهتزاز عند الشروع بالذكر التالي
          _page.animateToPage(next,
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOut);
        } else {
          setState(() {}); // إظهار شاشة الإتمام
        }
      });
    }
  }

  // اعتبار الذكر مقروءاً بالكامل بضغطة واحدة، ثم الانتقال للذكر التالي
  void _completeDhikr(int pos) {
    final oi = appState.visibleOrder[pos];
    final done = appState.completeDhikrAt(oi);
    if (!done) return;
    if (appState.vib) _vib(120); // اهتزاز الاكتمال
    _maybeCelebrateRecord();
    _cancelStreakGuardIfDayDone();
    if (appState.tab < 2 && appState.sessionDone(appState.tab)) {
      NotificationService.cancelUnfinished(appState.tab == 0);
    }
    Future.delayed(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      final next = _nextUnfinished(pos);
      if (next != null) {
        if (appState.vib) _vib(50);
        _page.animateToPage(next,
            duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
      } else {
        setState(() {}); // إظهار شاشة الإتمام
      }
    });
  }

  // إلغاء تذكير «السلسلة في خطر» بمجرد اكتمال جلسات اليوم الثلاث
  void _cancelStreakGuardIfDayDone() {
    if (appState.sessionDone(0) && appState.sessionDone(1) &&
        appState.sessionDone(2)) {
      NotificationService.cancelStreakGuard();
    }
  }

  // عرض احتفال عند تحطيم الرقم القياسي للأيام المتتالية (إن وُجد)
  void _maybeCelebrateRecord() {
    final rec = appState.consumeRecordCelebration();
    if (rec == null) return;
    if (appState.vib) _vib(200);
    final p = Palette.forSession(appState.tab);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: p.card,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20)),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('🏆', style: TextStyle(fontSize: 56)),
              const SizedBox(height: 10),
              Text('ما شاء الله!',
                  style: TextStyle(color: p.gold, fontFamily: 'Amiri',
                      fontSize: 24, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text('حطّمت رقمك القياسي — $rec ${rec >= 11 ? "يومًا" : "أيام"} متتالية!',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.ink, fontSize: 16, height: 1.6)),
              const SizedBox(height: 6),
              Text('نسأل الله أن يعينك على الدوام',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.ink2, fontSize: 13)),
            ]),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('الحمد لله',
                    style: TextStyle(color: p.gold, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      );
    });
  }

  int? _nextUnfinished(int from) {
    final vo = appState.visibleOrder;
    for (var k = 1; k <= vo.length; k++) {
      final p = (from + k) % vo.length;
      if (appState.countAt(vo[p]) < appState.dhikrAt(vo[p]).count) return p;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.forSession(appState.tab);
    final done = appState.doneCount, total = appState.visibleOrder.length;
    final showComplete = done == total && !_reviewing;

    if (appState.tab != 3 && showComplete) {
      _maybeQueueDailyDuaPopup(appState.tab);
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 500),
      color: p.bg,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(children: [
            _header(p),
            if (appState.tab != 3) ...[
              _progress(p, done, total),
              Expanded(child: showComplete ? _completeView(p) : _pager(p)),
            ] else
              Expanded(child: HisnLibraryScreen(
                  key: ValueKey(_pendingHisnQuery),
                  initialQuery: _pendingHisnQuery)),
          ]),
        ),
      ),
    );
  }

  /// يجدول عرض نافذة "دعاء اليوم" مرة واحدة فقط لكل جلسة (صباح/مساء/نوم) كل يوم،
  /// بعد إتمامها مباشرة
  void _maybeQueueDailyDuaPopup(int tab) {
    if (_dailyDuaTrackDate != appState.date) {
      _dailyDuaShownToday.clear();
      _dailyDuaTrackDate = appState.date;
    }
    final key = ['m', 'e', 's'][tab];
    if (_dailyDuaShownToday.contains(key)) return;
    _dailyDuaShownToday.add(key);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showDailyDuaPopup(tab);
    });
  }

  void _showDailyDuaPopup(int tab) {
    if (_flatHisnEntries.isEmpty) return;
    final p = Palette.forSession(tab);
    final dayOfYear = DateTime.now()
        .difference(DateTime(DateTime.now().year, 1, 1))
        .inDays;
    // كل جلسة (صباح/مساء/نوم) تأخذ دعاءً مختلفاً عن الجلستين الأخريين في نفس اليوم
    final entry = _flatHisnEntries[(dayOfYear * 3 + tab) % _flatHisnEntries.length];

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'دعاء اليوم',
      barrierColor: Colors.black.withOpacity(.45),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, anim1, anim2) => const SizedBox.shrink(),
      transitionBuilder: (ctx, anim, _, __) => Transform.scale(
        scale: 0.92 + 0.08 * anim.value,
        child: Opacity(
          opacity: anim.value,
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Center(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() {
                      _pendingHisnQuery = entry.value.title;
                      appState.setTab(3);
                    });
                  },
                  child: Container(
                    width: 300,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: p.card,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: p.gold.withOpacity(.6)),
                      boxShadow: [BoxShadow(
                          color: Colors.black.withOpacity(.3),
                          blurRadius: 20, offset: const Offset(0, 8))],
                    ),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Row(children: [
                        Text(entry.key.icon, style: const TextStyle(fontSize: 20)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('دعاء اليوم', textAlign: TextAlign.right,
                              style: TextStyle(color: p.gold, fontWeight: FontWeight.bold, fontSize: 14)),
                        ),
                        InkWell(
                          onTap: () => Navigator.pop(ctx),
                          child: Icon(Icons.close, color: p.ink2, size: 18),
                        ),
                      ]),
                      const SizedBox(height: 10),
                      Text(entry.value.title, textAlign: TextAlign.center,
                          style: TextStyle(color: p.ink, fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(height: 10),
                      Text(entry.value.text, textAlign: TextAlign.center, maxLines: 5,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: p.ink, fontFamily: 'Amiri', fontSize: 16, height: 1.6)),
                      const SizedBox(height: 12),
                      Text('اضغط لعرض الدعاء كاملاً في حصن المسلم',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.ink2, fontSize: 11)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(Palette p) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
    child: Column(children: [
      Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('أذكار الصباح والمساء',
                  style: TextStyle(fontFamily: 'Amiri', fontSize: 19, fontWeight: FontWeight.bold, color: p.ink)),
              Text(
                '${formatHijri(gregorianToHijri(DateTime.now(), adjustment: appState.effectiveHijriAdj))}  •  ${formatGregorian(DateTime.now())}',
                style: TextStyle(color: p.ink2, fontSize: 11),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
              color: p.card, borderRadius: BorderRadius.circular(20),
              border: Border.all(color: p.track)),
          child: Text('${treeStageEmoji(appState.streak)} ${appState.streak}',
              style: TextStyle(color: p.ink2, fontSize: 13)),
        ),
        IconButton(
          icon: Icon(appState.focusMode ? Icons.center_focus_strong : Icons.center_focus_weak,
              color: appState.focusMode ? p.gold : p.ink2),
          tooltip: appState.focusMode ? 'إيقاف وضع التركيز' : 'تفعيل وضع التركيز',
          onPressed: () => appState.updateSettings(focus: !appState.focusMode),
        ),
        IconButton(
          icon: Icon(Icons.settings, color: p.ink2),
          onPressed: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const SettingsScreen())),
        ),
      ]),
      const SizedBox(height: 4),
      Row(children: [
        _tab(p, 0, '☀️ الصباح', 'بعد الفجر'),
        const SizedBox(width: 5),
        _tab(p, 1, '🌙 المساء', 'بعد العصر'),
        const SizedBox(width: 5),
        _tab(p, 2, '🛏️ النوم', 'قبل النوم'),
        const SizedBox(width: 5),
        _tab(p, 3, '📖 حصن المسلم', 'أدعية المناسبات'),
      ]),
    ]),
  );

  Widget _tab(Palette p, int t, String label, String sub) {
    final active = appState.tab == t;
    return Expanded(
      child: InkWell(
        onTap: () {
          appState.setTab(t);
          _reviewing = false;
          if (t == 3) { setState(() { _pendingHisnQuery = null; }); }
          if (t < 3) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (_page.hasClients) _page.jumpToPage(_firstUnfinished());
            });
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 3),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(
                color: active ? p.gold : Colors.transparent, width: 2.5)),
          ),
          child: SizedBox(
            height: 34,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: active ? p.gold : p.ink2,
                        fontWeight: FontWeight.bold, fontSize: 12)),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.ink2, fontSize: 9)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _progress(Palette p, int done, int total) {
    final live = appState.liveMs(appState.sKey);
    final pct  = total == 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
    final finished = done == total && total > 0;
    // شريط رفيع جداً — أقصى ما يمكن من الشاشة يُترك للبطاقة نفسها
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 2),
      child: Row(children: [
        SizedBox(
          width: 30, height: 30,
          child: Stack(alignment: Alignment.center, children: [
            SizedBox(width: 30, height: 30,
              child: CircularProgressIndicator(
                value: pct, strokeWidth: 3.5,
                backgroundColor: p.track.withOpacity(.3),
                valueColor: AlwaysStoppedAnimation(finished ? p.done : p.gold),
              ),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            finished ? '✨ اكتملت الجلسة' : 'اكتمل $done من $total',
            style: TextStyle(
                color: finished ? p.done : p.ink2,
                fontWeight: FontWeight.w600, fontSize: 12.5),
          ),
        ),
        if (!finished && total > 0)
          TextButton(
            onPressed: () => _confirmCompleteSession(p),
            style: TextButton.styleFrom(
                foregroundColor: p.done,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            child: const Text('أتمّ الجلسة ✓',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ),
        if (!appState.focusMode && live != null)
          Text('⏱ ${fmtDur(live)}',
              style: TextStyle(color: p.ink2, fontSize: 11)),
      ]),
    );
  }

  // تأكيد إكمال كل أذكار الجلسة الحالية دفعة واحدة
  void _confirmCompleteSession(Palette p) {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.card,
          title: Text('إتمام الجلسة',
              style: TextStyle(color: p.gold, fontFamily: 'Amiri',
                  fontWeight: FontWeight.bold)),
          content: Text('هل تريد اعتبار كل أذكار هذه الجلسة مقروءة؟',
              style: TextStyle(color: p.ink)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('إلغاء', style: TextStyle(color: p.ink2)),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                appState.completeSession();
                if (appState.vib) _vib(120);
                if (appState.tab < 2 && appState.sessionDone(appState.tab)) {
                  NotificationService.cancelUnfinished(appState.tab == 0);
                }
                setState(() {});
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(
                    content: const Text('تم اعتبار كل أذكار الجلسة مقروءة'),
                    duration: const Duration(seconds: 5),
                    behavior: SnackBarBehavior.floating,
                    action: SnackBarAction(
                      label: 'تراجع',
                      onPressed: () {
                        appState.undoCompleteSession();
                        setState(() {});
                      },
                    ),
                  ));
                _maybeCelebrateRecord();
                _cancelStreakGuardIfDayDone();
              },
              child: Text('نعم، أتمّ',
                  style: TextStyle(color: p.done, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- بطاقات الأذكار: PageView = سحب للتنقل ----------
  Widget _pager(Palette p) {
    final vo = appState.visibleOrder;
    return Stack(children: [
      PageView.builder(
        controller: _page,
        itemCount: vo.length,
        itemBuilder: (context, pos) => _dhikrCard(p, pos),
      ),
      if (!appState.focusMode)
      // زر إضافة ذكر مخصص
      Positioned(
        bottom: 16, left: 16,
        child: FloatingActionButton.small(
          heroTag: 'add_dhikr',
          backgroundColor: p.card,
          foregroundColor: p.gold,
          tooltip: 'إضافة ذكر مخصص',
          onPressed: () => _addCustomDialog(p),
          child: const Icon(Icons.add),
        ),
      ),
      if (!appState.focusMode)
      // زر إعادة ضبط العداد
      Positioned(
        bottom: 16, right: 16,
        child: FloatingActionButton.small(
          heroTag: 'reset_session',
          backgroundColor: p.card,
          foregroundColor: p.ink2,
          tooltip: 'إعادة ضبط عداد الجلسة',
          onPressed: () => _confirmReset(p),
          child: const Icon(Icons.refresh, size: 20),
        ),
      ),
    ]);
  }

  /// زر التلاوة — يستمع للمشغّل المشترك فيتحدّث تلقائياً حين يوقفه ذكر آخر
  Widget _audioButton(Palette p, String url) => AnimatedBuilder(
        animation: AdhkarAudio.instance,
        builder: (_, __) {
          final audio = AdhkarAudio.instance;
          final playing = audio.isPlaying(url);
          if (playing && audio.loading) {
            return const Padding(
              padding: EdgeInsets.all(11),
              child: SizedBox(width: 18, height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2)),
            );
          }
          return IconButton(
            icon: Icon(
                playing ? Icons.pause_circle_filled : Icons.play_circle_outline,
                color: playing ? p.gold : p.ink2,
                size: 20),
            tooltip: playing ? 'إيقاف التلاوة' : 'استماع للتلاوة',
            padding: EdgeInsets.zero,
            onPressed: () => AdhkarAudio.instance.toggle(url),
          );
        },
      );

  Widget _dhikrCard(Palette p, int pos) {
    final oi = appState.visibleOrder[pos];
    final d  = appState.dhikrAt(oi);
    final n  = appState.countAt(oi);
    final finished = n >= d.count;
    // الأذكار المخصّصة التي يضيفها المستخدم لا تلاوة لها (فهرسها خارج القوائم)
    final audioUrl = adhkarAudioUrl(appState.tab, oi);
    final badge = [
      if (d.name != null) d.name!,
      countLabel(d.count),
      if (d.extra != null) d.extra!,
    ].join(' — ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 4),
      child: GestureDetector(
        onTap: () => _tap(pos),
        child: Container(
          decoration: BoxDecoration(
            color: p.card,
            // قوس المحراب
            borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(110), topRight: Radius.circular(110),
                bottomLeft: Radius.circular(22), bottomRight: Radius.circular(22)),
            border: Border.all(color: p.goldSoft, width: 1.5),
            boxShadow: [BoxShadow(
                color: Colors.black.withOpacity(.12),
                blurRadius: 24, offset: const Offset(0, 8))],
          ),
          padding: const EdgeInsets.fromLTRB(12, 22, 12, 12),
          constraints: const BoxConstraints(minHeight: 260),
          child: Column(children: [
            Row(children: [
              SizedBox(
                width: 40,
                child: (audioUrl != null && !appState.focusMode)
                    ? _audioButton(p, audioUrl)
                    : null,
              ),
              Expanded(
                child: Text('﴾ $badge ﴿',
                    style: TextStyle(color: p.gold, fontSize: 13),
                    textAlign: TextAlign.center),
              ),
              SizedBox(
                width: 40,
                child: !appState.focusMode
                    ? IconButton(
                        icon: Icon(Icons.auto_awesome, color: p.gold, size: 19),
                        tooltip: 'فضل الذكر',
                        padding: EdgeInsets.zero,
                        onPressed: () => _showVirtue(p, d, oi),
                      )
                    : null,
              ),
            ]),
            const SizedBox(height: 2),
            // حجم الخط 100٪: النص كاملاً دون تمرير (FittedBox)
            // أكبر من 100٪: نص بالحجم المختار مع تمرير عند الحاجة
            Expanded(
              child: appState.fontScale <= 1.0
                  ? Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                              maxWidth: MediaQuery.of(context).size.width - 36),
                          child: Text(d.text,
                              textAlign: TextAlign.center,
                              style: TextStyle(fontFamily: 'Amiri',
                                  fontSize: 24, height: 2.0, color: p.ink)),
                        ),
                      ),
                    )
                  : SingleChildScrollView(
                      child: Center(
                        child: Text(d.text,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontFamily: 'Amiri',
                                fontSize: 24 * appState.fontScale,
                                height: 2.0, color: p.ink)),
                      ),
                    ),
            ),
            if (d.source != null)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 4),
                child: Text('﹝${d.source}﹞',
                    style: TextStyle(color: p.ink2, fontSize: 11),
                    textAlign: TextAlign.center),
              ),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              OutlinedButton(
                onPressed: () { appState.undoAt(oi); setState(() {}); },
                style: OutlinedButton.styleFrom(
                    foregroundColor: p.ink2, side: BorderSide(color: p.track)),
                child: const Text('تراجع ↩', style: TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 18),
              SizedBox(
                width: 84, height: 84,
                child: Stack(alignment: Alignment.center, children: [
                  SizedBox(width: 84, height: 84,
                    child: CircularProgressIndicator(
                        value: (n / d.count).clamp(0, 1).toDouble(),
                        strokeWidth: 7, backgroundColor: p.track,
                        valueColor: AlwaysStoppedAnimation(
                            finished ? p.done : p.gold)),
                  ),
                  Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('${n.clamp(0, d.count)}', style: TextStyle(
                        fontSize: 22, fontWeight: FontWeight.bold, color: p.ink)),
                    Text('من ${d.count}',
                        style: TextStyle(fontSize: 11, color: p.ink2)),
                  ]),
                ]),
              ),
              const SizedBox(width: 14),
              Column(mainAxisSize: MainAxisSize.min, children: [
                if (!finished)
                  OutlinedButton(
                    onPressed: () => _completeDhikr(pos),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: p.done,
                        side: BorderSide(color: p.done),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    child: const Text('تمّ ✓', style: TextStyle(fontSize: 13)),
                  )
                else
                  Icon(Icons.check_circle, color: p.done, size: 26),
                const SizedBox(height: 8),
                Text('اضغط للعدّ\nاسحب للتنقل ⇄',
                    style: TextStyle(color: p.ink2, fontSize: 10, height: 1.6),
                    textAlign: TextAlign.center),
              ]),
            ]),
            const SizedBox(height: 4),
            if (!appState.focusMode)
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              // مشاركة الذكر كبطاقة مصمَّمة
              IconButton(
                icon: Icon(Icons.ios_share, color: p.ink2, size: 20),
                tooltip: 'مشاركة كبطاقة',
                onPressed: () {
                  final sessionIcon = appState.tab == 0 ? '☀️'
                      : (appState.tab == 1 ? '🌙' : '🛏️');
                  final sessionLabel = appState.tab == 0 ? 'أذكار الصباح'
                      : (appState.tab == 1 ? 'أذكار المساء' : 'أذكار النوم');
                  shareDuaCard(context, p,
                      icon: sessionIcon,
                      title: d.name ?? sessionLabel,
                      text: d.text,
                      source: d.source ?? sessionLabel);
                },
              ),
              const SizedBox(width: 24),
              // حذف الذكر
              IconButton(
                icon: Icon(Icons.delete_outline, color: Colors.redAccent.withOpacity(.7), size: 20),
                tooltip: 'حذف هذا الذكر',
                onPressed: () => _confirmDelete(p, pos, oi, d),
              ),
            ]),
            Text('الذِّكر ${pos + 1} من ${appState.visibleOrder.length}',
                style: TextStyle(color: p.ink2, fontSize: 12)),
          ]),
        ),
      ),
    );
  }

  void _showVirtue(Palette p, Dhikr d, int oi) {
    final virtue = appState.virtueFor(appState.tab, oi, d);
    final isOverridden = appState.hasVirtueOverride(appState.tab, oi);
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.card,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(color: p.goldSoft)),
          title: Row(children: [
            Icon(Icons.auto_awesome, color: p.gold, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text('فضل الذكر وجزاؤه',
                  style: TextStyle(fontFamily: 'Amiri', color: p.gold,
                      fontWeight: FontWeight.bold, fontSize: 20)),
            ),
            IconButton(
              icon: Icon(Icons.edit_outlined, color: p.ink2, size: 19),
              tooltip: 'تعديل الفضل',
              onPressed: () {
                Navigator.pop(ctx);
                _editVirtueDialog(p, d, oi, virtue);
              },
            ),
          ]),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  virtue ??
                      (d.source != null
                          ? 'لم يَرِد في هذا الذكر فضل أو ثواب خاص منصوص عليه، وهو ثابت ومذكور في: ${d.source}'
                          : 'لم يَرِد في هذا الذكر فضل أو ثواب خاص منصوص عليه فيما تيسّر لنا من المصادر.'),
                  style: TextStyle(fontFamily: 'Amiri', color: p.ink,
                      fontSize: 18 * appState.fontScale, height: 1.9),
                ),
                if (virtue != null && d.source != null) ...[
                  const SizedBox(height: 10),
                  Text('﹝${d.source}﹞',
                      style: TextStyle(color: p.ink2, fontSize: 12)),
                ],
                if (isOverridden) ...[
                  const SizedBox(height: 10),
                  Text('✎ نص مُعدَّل منك', style: TextStyle(color: p.ink2, fontSize: 11)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('إغلاق', style: TextStyle(color: p.gold)),
            ),
          ],
        ),
      ),
    );
  }

  void _editVirtueDialog(Palette p, Dhikr d, int oi, String? current) {
    final ctrl = TextEditingController(text: current ?? '');
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: p.goldSoft)),
          title: Row(children: [
            Icon(Icons.edit_outlined, color: p.gold, size: 20),
            const SizedBox(width: 8),
            Text('تعديل فضل الذكر', style: TextStyle(color: p.ink, fontWeight: FontWeight.bold)),
          ]),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(d.name ?? d.text, maxLines: 2, overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(color: p.ink2, fontFamily: 'Amiri', fontSize: 14)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              maxLines: 5,
              textAlign: TextAlign.right,
              style: TextStyle(color: p.ink, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'اكتب فضل/ثواب هذا الذكر هنا...',
                hintStyle: TextStyle(color: p.ink2.withOpacity(.6), fontSize: 13),
              ),
            ),
          ]),
          actions: [
            if (appState.hasVirtueOverride(appState.tab, oi))
              TextButton(
                onPressed: () {
                  appState.setVirtueOverride(appState.tab, oi, null);
                  Navigator.pop(ctx);
                  setState(() {});
                },
                child: Text('استرجاع الأصل', style: TextStyle(color: Colors.redAccent.withOpacity(.8))),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx),
                child: Text('إلغاء', style: TextStyle(color: p.ink2))),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: p.gold),
              onPressed: () {
                appState.setVirtueOverride(appState.tab, oi, ctrl.text);
                Navigator.pop(ctx);
                setState(() {});
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }


  // ── حذف ذكر ──────────────────────────────────────────────────
  void _confirmDelete(Palette p, int pos, int oi, Dhikr d) {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: p.goldSoft)),
          title: Row(children: [
            Icon(Icons.delete_outline, color: Colors.redAccent, size: 22),
            const SizedBox(width: 8),
            Text('حذف الذكر', style: TextStyle(color: p.ink, fontWeight: FontWeight.bold)),
          ]),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(d.name ?? 'هذا الذكر', textAlign: TextAlign.center,
                style: TextStyle(color: p.gold, fontFamily: 'Amiri', fontSize: 16)),
            const SizedBox(height: 8),
            Text('سيُحذف من قائمة الجلسة. يمكنك استعادته لاحقاً من إعدادات الترتيب.',
                style: TextStyle(color: p.ink2, fontSize: 13), textAlign: TextAlign.center),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx),
                child: Text('إلغاء', style: TextStyle(color: p.ink2))),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                onPressed: () {
                  Navigator.pop(ctx);
                  appState.deleteAt(oi);
                  // إذا كانت الصفحة الأخيرة، نرجع للصفحة السابقة
                  if (pos >= appState.visibleOrder.length && pos > 0) {
                    _page.animateToPage(pos - 1,
                        duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
                  }
                  setState(() {});
                },
                child: const Text('حذف')),
          ],
        ),
      ),
    );
  }

  // ── إضافة ذكر مخصص ───────────────────────────────────────────
  void _addCustomDialog(Palette p) {
    final textCtrl  = TextEditingController();
    final countCtrl = TextEditingController(text: '1');
    final nameCtrl  = TextEditingController();
    final virtueCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: p.goldSoft)),
          title: Row(children: [
            Icon(Icons.add_circle_outline, color: p.gold, size: 22),
            const SizedBox(width: 8),
            Text('إضافة ذكر مخصص', style: TextStyle(color: p.gold, fontWeight: FontWeight.bold)),
          ]),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: textCtrl, maxLines: 4,
                textDirection: TextDirection.rtl,
                style: TextStyle(color: p.ink, fontFamily: 'Amiri', fontSize: 17, height: 1.8),
                decoration: InputDecoration(
                  hintText: 'نص الذكر...',
                  hintStyle: TextStyle(color: p.ink2, fontFamily: 'Amiri'),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: p.gold)),
                ),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: nameCtrl,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(color: p.ink, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'عنوان (اختياري)',
                      hintStyle: TextStyle(color: p.ink2),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 70,
                  child: TextField(
                    controller: countCtrl, keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: p.ink, fontSize: 16, fontWeight: FontWeight.bold),
                    decoration: InputDecoration(
                      hintText: 'عدد',
                      hintStyle: TextStyle(color: p.ink2),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              TextField(
                controller: virtueCtrl, maxLines: 3,
                textDirection: TextDirection.rtl,
                style: TextStyle(color: p.ink, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'فضل/ثواب الذكر (اختياري)',
                  hintStyle: TextStyle(color: p.ink2),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx),
                child: Text('إلغاء', style: TextStyle(color: p.ink2))),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: p.gold),
                onPressed: () {
                  final txt = textCtrl.text.trim();
                  final cnt = int.tryParse(countCtrl.text.trim()) ?? 1;
                  if (txt.isEmpty) return;
                  Navigator.pop(ctx);
                  appState.addCustom(txt, cnt.clamp(1, 1000),
                      name: nameCtrl.text.trim().isEmpty ? null : nameCtrl.text.trim(),
                      virtue: virtueCtrl.text.trim().isEmpty ? null : virtueCtrl.text.trim());
                  // انتقل للذكر المضاف
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (_page.hasClients) {
                      _page.animateToPage(appState.visibleOrder.length - 1,
                          duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
                    }
                  });
                },
                child: const Text('إضافة')),
          ],
        ),
      ),
    );
  }

  // ── إعادة ضبط العداد ─────────────────────────────────────────
  void _confirmReset(Palette p) {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: p.goldSoft)),
          title: Row(children: [
            Icon(Icons.refresh, color: p.gold, size: 22),
            const SizedBox(width: 8),
            Text('إعادة ضبط العداد', style: TextStyle(color: p.ink, fontWeight: FontWeight.bold)),
          ]),
          content: Text('سيُصفَّر عداد جلسة ${appState.tab == 0 ? "الصباح" : (appState.tab == 1 ? "المساء" : "النوم")} ويُعاد من البداية.',
              style: TextStyle(color: p.ink2), textAlign: TextAlign.center),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx),
                child: Text('إلغاء', style: TextStyle(color: p.ink2))),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: p.gold),
                onPressed: () {
                  Navigator.pop(ctx);
                  appState.resetSessionCounts();
                  setState(() => _reviewing = false);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (_page.hasClients) _page.jumpToPage(0);
                  });
                },
                child: const Text('تأكيد')),
          ],
        ),
      ),
    );
  }

  Widget _completeView(Palette p) {
    final d = appState.dur[appState.sKey];
    final otherDone = appState.sessionDone(0) && appState.sessionDone(1) && appState.sessionDone(2);
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('۞', style: TextStyle(fontSize: 38, color: p.goldSoft)),
        const SizedBox(height: 8),
        Text(appState.tab == 0
                ? '🌅 تقبّل الله — اكتملت أذكار الصباح'
                : (appState.tab == 1
                    ? '🌙 تقبّل الله — اكتملت أذكار المساء'
                    : '🛏️ تقبّل الله — اكتملت أذكار النوم، نمتَ على ذكر الله'),
            style: TextStyle(fontFamily: 'Amiri', fontSize: 22,
                fontWeight: FontWeight.bold, color: p.gold),
            textAlign: TextAlign.center),
        if (d != null) Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('⏱ أتممتها في ${fmtDur(d)}',
              style: TextStyle(color: p.gold, fontWeight: FontWeight.bold)),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text('﴿فَاذْكُرُونِي أَذْكُرْكُمْ وَاشْكُرُوا لِي وَلَا تَكْفُرُونِ﴾',
              style: TextStyle(fontFamily: 'Amiri', fontSize: 19, color: p.ink2, height: 2),
              textAlign: TextAlign.center),
        ),
        Text(otherDone
                ? 'أتممتَ أذكار اليوم كاملة، زادك الله من فضله 🤍'
                : (appState.tab == 0
                    ? 'ولا تنسَ أذكار المساء بعد العصر'
                    : (appState.tab == 1
                        ? 'ولا تنسَ أذكار النوم قبل أن تنام'
                        : 'ولا تنسَ أذكار الصباح غداً بإذن الله')),
            style: TextStyle(color: p.ink2, fontSize: 13)),
        const SizedBox(height: 16),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: p.gold),
          onPressed: () {
            setState(() => _reviewing = true);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (_page.hasClients) _page.jumpToPage(0);
            });
          },
          child: const Text('مراجعة الأذكار'),
        ),
      ]),
    );
  }
}

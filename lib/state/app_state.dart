import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/adhkar_data.dart';
import '../services/prayer_times.dart';
import '../utils/hijri.dart';

String _todayKey() => DateTime.now().toIso8601String().substring(0, 10);

const sessionKeys = ['m', 'e', 's'];
List<Dhikr> sessionList(int t) =>
    t == 0 ? morningAdhkar : (t == 1 ? eveningAdhkar : sleepAdhkar);

/// الحالة الوحيدة المشتركة في التطبيق كله. مكانها هنا لا في main.dart حتى لا
/// تضطر الشاشات والخدمات إلى استيراد main.dart للوصول إليها.
final appState = AppState();

class AppState extends ChangeNotifier {
  late SharedPreferences _prefs;

  String date = _todayKey();

  // أعداد الأذكار الأصلية
  List<int> m  = List.filled(morningAdhkar.length,  0);
  List<int> e  = List.filled(eveningAdhkar.length,  0);
  List<int> sl = List.filled(sleepAdhkar.length,    0);

  // ترتيب العرض (أرقام أصلية 0..n-1 + مخصصة n..n+k-1)
  List<int> orderM = List.generate(morningAdhkar.length, (i) => i);
  List<int> orderE = List.generate(eveningAdhkar.length, (i) => i);
  List<int> orderS = List.generate(sleepAdhkar.length,   (i) => i);

  // الأذكار المحذوفة (أرقام أصلية)
  Set<int> deletedM = {};
  Set<int> deletedE = {};
  Set<int> deletedS = {};

  // الأذكار المخصصة + أعدادها
  List<Dhikr> customM = []; List<int> customCountM = [];
  List<Dhikr> customE = []; List<int> customCountE = [];
  List<Dhikr> customS = []; List<int> customCountS = [];

  // مؤقت الجلسة
  Map<String, int?> startedAt = {'m': null, 'e': null, 's': null};
  Map<String, int>  elapsed   = {'m': 0, 'e': 0, 's': 0};
  Map<String, int?> dur       = {'m': null, 'e': null, 's': null};

  int    streak     = 0;
  int    bestStreak = 0;            // أعلى رقم قياسي للأيام المتتالية
  String? bestStreakDate;          // تاريخ هجري لتسجيل الرقم القياسي
  String? lastFullDay;
  Map<String, dynamic> history = {};

  // حقول مؤقتة لا تُحفَظ ──────────────────────────────────────────
  int? _pendingRecord;               // رقم قياسي جديد ينتظر عرض احتفال
  Map<String, dynamic>? _sessionUndo; // لقطة للتراجع عن «أتمّ الجلسة»

  // الإعدادات
  String timeM = '05:45', timeE = '17:30', timeS = '22:00';
  String themeM = 'dawn', themeE = 'night', themeS = 'black', themeH = 'paper';
  bool   notif = false, unfinished = false, vib = true;
  bool   streakGuard = true;      // تذكير مسائي إن كانت السلسلة في خطر
  bool   unfinishedTwice = false; // تنبيه ثانٍ إن لم تكتمل الأذكار بعد الأول
  int    unfinishedGapMinutes = 60; // الفترة بين التنبيه الأول والثاني (دقائق)
  bool   focusMode = false;    // وضع التركيز: يخفي الأزرار الثانوية
  bool   onboardingSeen = false; // هل ظهرت المقدمة التعريفية من قبل؟
  int    hijriAdjustment = 0;    // ضبط يدوي للتاريخ الهجري (± يومين)
  // ── التاريخ الهجري الرسمي عبر الإنترنت ──
  bool   hijriOnline = false;        // تفعيل جلب التاريخ الرسمي من الإنترنت
  String hijriMethod = 'AUTO';       // الجهة الرسمية: AUTO/UAQ/HJCoSA/DIYANET/MATHEMATICAL
  int    hijriOnlineOffset = 0;      // إزاحة مشتقّة من آخر مزامنة رسمية
  String? hijriDetectedCountry;      // البلد المكتشف/المستخدم
  String? hijriMethodResolved;       // الجهة المستخدمة فعلاً في آخر مزامنة
  String? hijriOnlineDate;           // آخر تاريخ هجري رسمي مجلوب (منسّق)
  String? lastHijriSync;             // مفتاح يوم آخر مزامنة (YYYY-MM-DD)
  bool   autoPrayerSync = false; // مزامنة أوقات الصباح/المساء مع الفجر/العصر تلقائياً
  String prayerCity = '';
  String prayerCountry = '';
  int    prayerOffsetM = 0; // دقائق تأخير بعد أذان الفجر لوقت تذكير الصباح
  int    prayerOffsetE = 0; // دقائق تأخير بعد أذان العصر لوقت تذكير المساء
  // أوقات صلاة مخزَّنة مسبقاً لشهر أو أكثر — المفتاح 'YYYY-MM-DD'. تُجلب بطلب
  // واحد شهرياً فيبقى التطبيق قادراً على ضبط أوقاته بدقة دون إنترنت.
  Map<String, DayTimings> prayerCache = {};
  String? lastPrayerSync;      // مفتاح يوم آخر جلب ناجح (YYYY-MM-DD)
  String  prayerCacheKey = ''; // "المدينة|الدولة" التي تخصّها الأوقات المخزَّنة
  bool   orderLocked = false;  // قفل الترتيب: يمنع إعادة الترتيب العرضي
  double fontScale = 1.0;
  // فضل/ثواب مُعدَّل من المستخدم لذكر معيّن — المفتاح "tab-index"، يطغى على virtue الأصلي
  Map<String, String> virtueOverrides = {};
  String? lastOccasionReminderDate; // آخر يوم عُرض فيه تذكير المناسبة القادمة
  Set<String> hisnFavorites = {}; // مفاتيح الأدعية المفضّلة في حصن المسلم

  // ── الصيام المستحب ────────────────────────────────────────────
  bool   fastingEnabled = false;      // التذكير بالصيام (تبديل رئيسي)
  int    fastingOffsetMinutes = 45;   // دقائق قبل (سالب) أو بعد (موجب) صلاة العشاء
  bool   fastAshura = true;           // يوم عاشوراء
  bool   fastArafah = true;           // يوم عرفة
  bool   fastShawwalSix = true;       // ست أيام من شوال
  bool   fastDhulHijjahTen = true;    // الأيام العشرة الأولى من ذي الحجة
  bool   fastAyyam13 = true;          // الثالث عشر من كل شهر هجري
  bool   fastAyyam14 = true;          // الرابع عشر من كل شهر هجري
  bool   fastAyyam15 = true;          // الخامس عشر من كل شهر هجري
  String ishaTime = '19:30';          // وقت العشاء (يُحدَّث تلقائياً مع المزامنة)

  // ── ما الجديد بعد التحديث ────────────────────────────────────
  String lastSeenVersion = '';        // آخر إصدار عُرض له "ما الجديد"

  // ── فحص التحديثات من GitHub ──────────────────────────────────
  bool    updateCheckEnabled = true;  // فحص تلقائي مرة يومياً عند فتح التطبيق
  String? lastUpdateCheck;            // مفتاح يوم آخر فحص (YYYY-MM-DD)
  String  skippedUpdateVersion = '';  // إصدار اختار المستخدم تخطّيه

  // ── النسخ الاحتياطي التلقائي ─────────────────────────────────
  bool    autoBackupEnabled = true;   // لقطة يومية تُحفظ على الجهاز
  String? lastAutoBackup;             // مفتاح يوم آخر لقطة تلقائية
  String? lastSharedBackup;           // مفتاح يوم آخر نسخة شاركها المستخدم

  int  tab      = 0;
  bool get isMorning => tab == 0;

  /// الضبط الفعّال للتاريخ الهجري: الإزاحة الرسمية (إن فُعّلت) + التعديل اليدوي
  int get effectiveHijriAdj =>
      hijriAdjustment + (hijriOnline ? hijriOnlineOffset : 0);

  // ── getters ──────────────────────────────────────────────────
  List<Dhikr> get origList    => sessionList(tab);
  List<int>   get counts      => tab == 0 ? m  : (tab == 1 ? e  : sl);
  List<int>   get order       => tab == 0 ? orderM : (tab == 1 ? orderE : orderS);
  Set<int>    get deleted     => tab == 0 ? deletedM : (tab == 1 ? deletedE : deletedS);
  List<Dhikr> get customList  => tab == 0 ? customM  : (tab == 1 ? customE  : customS);
  List<int>   get customCounts=> tab == 0 ? customCountM : (tab == 1 ? customCountE : customCountS);
  String      get sKey        => sessionKeys[tab];

  /// الترتيب المرئي (بدون المحذوفات)
  List<int> get visibleOrder => order.where((i) => !deleted.contains(i)).toList();

  Set<int>    _delOf(int t)    => t == 0 ? deletedM : (t == 1 ? deletedE : deletedS);
  List<int>   _cntOf(int t)   => t == 0 ? m  : (t == 1 ? e  : sl);
  List<Dhikr> _custOf(int t)  => t == 0 ? customM  : (t == 1 ? customE  : customS);
  List<int>   _ccntOf(int t)  => t == 0 ? customCountM : (t == 1 ? customCountE : customCountS);

  Dhikr dhikrAt(int idx) {
    final o = origList;
    return idx < o.length ? o[idx] : customList[idx - o.length];
  }

  int countAt(int idx) {
    final o = origList;
    return idx < o.length ? counts[idx] : customCounts[idx - o.length];
  }

  int get doneCount {
    final o = origList; var n = 0;
    for (var i = 0; i < o.length; i++) {
      if (!deleted.contains(i) && counts[i] >= o[i].count) n++;
    }
    for (var i = 0; i < customList.length; i++) {
      if (customCounts[i] >= customList[i].count) n++;
    }
    return n;
  }

  int get totalVisible =>
      order.where((i) => !deleted.contains(i)).length + customList.length
          - order.where((i) => i >= origList.length).length
          + order.where((i) => i >= origList.length).length;
  // simplified: visible originals + custom
  int get totalVisibleCount =>
      visibleOrder.length; // already excludes deleted; custom are included via order

  /// عدد أذكار جلسة معيّنة (غير المحذوفة + المخصّصة) — بعكس totalVisibleCount
  /// الذي يخصّ الجلسة المفتوحة حالياً فقط
  int sessionTotal(int t) {
    final del = _delOf(t);
    final visibleOriginals = sessionList(t).length -
        del.where((i) => i < sessionList(t).length).length;
    return visibleOriginals + _custOf(t).length;
  }

  bool sessionDone(int t) {
    final l = sessionList(t), c = _cntOf(t), del = _delOf(t);
    for (var i = 0; i < l.length; i++) {
      if (del.contains(i)) continue;
      if (c[i] < l[i].count) return false;
    }
    final cl = _custOf(t), cc = _ccntOf(t);
    for (var i = 0; i < cl.length; i++) {
      if (cc[i] < cl[i].count) return false;
    }
    return true;
  }

  int remaining(int t) {
    final l = sessionList(t), c = _cntOf(t), del = _delOf(t);
    var left = 0;
    for (var i = 0; i < l.length; i++) {
      if (del.contains(i)) continue;
      if (c[i] < l[i].count) left++;
    }
    final cl = _custOf(t), cc = _ccntOf(t);
    for (var i = 0; i < cl.length; i++) {
      if (cc[i] < cl[i].count) left++;
    }
    return left;
  }

  // ── init / load ───────────────────────────────────────────────
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs.getString('adhkar-state');
    if (raw != null) _load(raw);
    rolloverIfNeeded();
    final h = DateTime.now().hour;
    tab = (h >= 3 && h < 12) ? 0 : (h >= 21 ? 2 : 1);
    notifyListeners();
  }

  void _load(String raw) {
    try {
      final s = jsonDecode(raw) as Map<String, dynamic>;
      date = s['date'] ?? date;
      m  = _ilist(s['m'],  morningAdhkar.length);
      e  = _ilist(s['e'],  eveningAdhkar.length);
      sl = _ilist(s['s'],  sleepAdhkar.length);
      deletedM = _iset(s['deletedM'], morningAdhkar.length);
      deletedE = _iset(s['deletedE'], eveningAdhkar.length);
      deletedS = _iset(s['deletedS'], sleepAdhkar.length);
      customM = _loadCustom(s['customM']); customCountM = _ilist(s['customCountM'], customM.length);
      customE = _loadCustom(s['customE']); customCountE = _ilist(s['customCountE'], customE.length);
      customS = _loadCustom(s['customS']); customCountS = _ilist(s['customCountS'], customS.length);
      orderM = _vorder(s['orderM'], morningAdhkar.length, customM.length);
      orderE = _vorder(s['orderE'], eveningAdhkar.length, customE.length);
      orderS = _vorder(s['orderS'], sleepAdhkar.length,   customS.length);
      startedAt = {'m': null, 'e': null, 's': null};
      elapsed = {
        'm': ((s['elapsed']?['m'] ?? 0) as num).toInt(),
        'e': ((s['elapsed']?['e'] ?? 0) as num).toInt(),
        's': ((s['elapsed']?['s'] ?? 0) as num).toInt(),
      };
      dur = {
        'm': s['dur']?['m'] != null ? (s['dur']['m'] as num).toInt() : null,
        'e': s['dur']?['e'] != null ? (s['dur']['e'] as num).toInt() : null,
        's': s['dur']?['s'] != null ? (s['dur']['s'] as num).toInt() : null,
      };
      streak = s['streak'] ?? 0;
      // المستخدمون الحاليون ليس لديهم bestStreak محفوظ — نبدأه بقيمة السلسلة الحالية
      bestStreak = s['bestStreak'] ?? (s['streak'] ?? 0);
      if (bestStreak < streak) bestStreak = streak;
      bestStreakDate = s['bestStreakDate'];
      lastFullDay = s['lastFullDay'];
      history = Map<String, dynamic>.from(s['history'] ?? {});
      timeM = s['timeM'] ?? timeM; timeE = s['timeE'] ?? timeE; timeS = s['timeS'] ?? timeS;
      themeM = s['themeM'] ?? 'dawn'; themeE = s['themeE'] ?? 'night'; themeS = s['themeS'] ?? 'black';
      themeH = s['themeH'] ?? 'paper';
      notif = s['notif'] ?? false; unfinished = s['unfinished'] ?? false;
      streakGuard = s['streakGuard'] ?? true;
      unfinishedTwice = s['unfinishedTwice'] ?? false;
      unfinishedGapMinutes = s['unfinishedGapMinutes'] ?? 60;
      vib = s['vib'] ?? true;
      focusMode  = s['focusMode']   ?? false;
      onboardingSeen = s['onboardingSeen'] ?? false;
      hijriAdjustment = s['hijriAdjustment'] ?? 0;
      hijriOnline = s['hijriOnline'] ?? false;
      hijriMethod = s['hijriMethod'] ?? 'AUTO';
      hijriOnlineOffset = s['hijriOnlineOffset'] ?? 0;
      hijriDetectedCountry = s['hijriDetectedCountry'];
      hijriMethodResolved = s['hijriMethodResolved'];
      hijriOnlineDate = s['hijriOnlineDate'];
      lastHijriSync = s['lastHijriSync'];
      autoPrayerSync = s['autoPrayerSync'] ?? false;
      prayerCity = s['prayerCity'] ?? '';
      prayerCountry = s['prayerCountry'] ?? '';
      prayerOffsetM = s['prayerOffsetM'] ?? 0;
      prayerOffsetE = s['prayerOffsetE'] ?? 0;
      lastPrayerSync = s['lastPrayerSync'];
      prayerCacheKey = s['prayerCacheKey'] ?? '';
      prayerCache = _loadPrayerCache(s['prayerCache']);
      orderLocked = s['orderLocked'] ?? false;
      fontScale = ((s['fontScale'] ?? 1.0) as num).toDouble().clamp(1.0, 1.5);
      virtueOverrides = Map<String, String>.from(s['virtueOverrides'] ?? {});
      lastOccasionReminderDate = s['lastOccasionReminderDate'];
      hisnFavorites = Set<String>.from(s['hisnFavorites'] ?? []);
      fastingEnabled = s['fastingEnabled'] ?? false;
      fastingOffsetMinutes = s['fastingOffsetMinutes'] ?? 45;
      fastAshura = s['fastAshura'] ?? true;
      fastArafah = s['fastArafah'] ?? true;
      fastShawwalSix = s['fastShawwalSix'] ?? true;
      fastDhulHijjahTen = s['fastDhulHijjahTen'] ?? true;
      fastAyyam13 = s['fastAyyam13'] ?? true;
      fastAyyam14 = s['fastAyyam14'] ?? true;
      fastAyyam15 = s['fastAyyam15'] ?? true;
      ishaTime = s['ishaTime'] ?? '19:30';
      lastSeenVersion = s['lastSeenVersion'] ?? '';
      updateCheckEnabled = s['updateCheckEnabled'] ?? true;
      lastUpdateCheck = s['lastUpdateCheck'];
      skippedUpdateVersion = s['skippedUpdateVersion'] ?? '';
      autoBackupEnabled = s['autoBackupEnabled'] ?? true;
      lastAutoBackup = s['lastAutoBackup'];
      lastSharedBackup = s['lastSharedBackup'];
    } catch (_) {}
  }

  Map<String, DayTimings> _loadPrayerCache(dynamic v) {
    if (v is! Map) return {};
    final out = <String, DayTimings>{};
    v.forEach((key, value) {
      if (key is! String) return;
      final t = DayTimings.fromJson(value);
      if (t != null) out[key] = t;
    });
    return out;
  }

  List<int> _ilist(dynamic v, int len) {
    if (v is List && v.length == len) return v.map((x) => (x as num).toInt()).toList();
    return List.filled(len, 0);
  }

  Set<int> _iset(dynamic v, int max) {
    if (v is List) return v.map((x) => (x as num).toInt()).where((i) => i < max).toSet();
    return {};
  }

  List<Dhikr> _loadCustom(dynamic v) {
    if (v is! List) return [];
    return v.map<Dhikr>((item) {
      final mm = item as Map<String, dynamic>;
      return Dhikr(mm['text'] as String, (mm['count'] as num).toInt(),
          name: mm['name'] as String?, source: mm['source'] as String?,
          virtue: mm['virtue'] as String?);
    }).toList();
  }

  List<int> _vorder(dynamic v, int origLen, int customLen) {
    final total = origLen + customLen;
    if (v is List && v.length == total) {
      final o = v.map((x) => (x as num).toInt()).toList();
      final sorted = [...o]..sort();
      if (List.generate(total, (i) => i).toString() == sorted.toString()) return o;
    }
    // إعادة بناء: الأصلية غير المحذوفة + المخصصة
    final del = tab == 0 ? deletedM : (tab == 1 ? deletedE : deletedS);
    return [
      ...List.generate(origLen, (i) => i).where((i) => !del.contains(i)),
      ...List.generate(customLen, (i) => origLen + i),
    ];
  }

  void rolloverIfNeeded() {
    if (date == _todayKey()) return;
    _snapshotInto(date);
    date = _todayKey();
    m  = List.filled(morningAdhkar.length, 0);
    e  = List.filled(eveningAdhkar.length, 0);
    sl = List.filled(sleepAdhkar.length,   0);
    customCountM = List.filled(customM.length, 0);
    customCountE = List.filled(customE.length, 0);
    customCountS = List.filled(customS.length, 0);
    startedAt = {'m': null, 'e': null, 's': null};
    elapsed   = {'m': 0, 'e': 0, 's': 0};
    dur       = {'m': null, 'e': null, 's': null};
    save();
    notifyListeners();
  }

  void _snapshotInto(String key) {
    int md = 0, ed = 0, sd = 0;
    for (var i = 0; i < morningAdhkar.length; i++) { if (!deletedM.contains(i) && m[i]  >= morningAdhkar[i].count) md++; }
    for (var i = 0; i < eveningAdhkar.length; i++) { if (!deletedE.contains(i) && e[i]  >= eveningAdhkar[i].count) ed++; }
    for (var i = 0; i < sleepAdhkar.length;   i++) { if (!deletedS.contains(i) && sl[i] >= sleepAdhkar[i].count)  sd++; }
    for (var i = 0; i < customM.length; i++) { if (customCountM[i] >= customM[i].count) md++; }
    for (var i = 0; i < customE.length; i++) { if (customCountE[i] >= customE[i].count) ed++; }
    for (var i = 0; i < customS.length; i++) { if (customCountS[i] >= customS[i].count) sd++; }
    final mt = morningAdhkar.length - deletedM.length + customM.length;
    final et = eveningAdhkar.length - deletedE.length + customE.length;
    final st = sleepAdhkar.length   - deletedS.length + customS.length;
    history[key] = {'md': md, 'mt': mt, 'ed': ed, 'et': et, 'sd': sd, 'st': st,
                    'mDur': dur['m'], 'eDur': dur['e'], 'sDur': dur['s']};
    final keys = history.keys.toList()..sort();
    while (keys.length > 92) { history.remove(keys.removeAt(0)); }
  }

  List<Map<String, dynamic>> _saveCustom(List<Dhikr> list) =>
      list.map((d) => {
        'text': d.text, 'count': d.count,
        if (d.name != null)   'name':   d.name,
        if (d.source != null) 'source': d.source,
        if (d.virtue != null) 'virtue': d.virtue,
      }).toList();

  String _stateJson() {
    _snapshotInto(date);
    return jsonEncode({
      'date': date, 'm': m, 'e': e, 's': sl,
      'orderM': orderM, 'orderE': orderE, 'orderS': orderS,
      'deletedM': deletedM.toList(), 'deletedE': deletedE.toList(), 'deletedS': deletedS.toList(),
      'customM': _saveCustom(customM), 'customE': _saveCustom(customE), 'customS': _saveCustom(customS),
      'customCountM': customCountM, 'customCountE': customCountE, 'customCountS': customCountS,
      'startedAt': startedAt, 'elapsed': elapsed, 'dur': dur,
      'streak': streak, 'bestStreak': bestStreak, 'bestStreakDate': bestStreakDate,
      'lastFullDay': lastFullDay, 'history': history,
      'timeM': timeM, 'timeE': timeE, 'timeS': timeS,
      'themeM': themeM, 'themeE': themeE, 'themeS': themeS, 'themeH': themeH,
      'notif': notif, 'unfinished': unfinished, 'streakGuard': streakGuard,
      'vib': vib, 'fontScale': fontScale,
      'unfinishedTwice': unfinishedTwice, 'unfinishedGapMinutes': unfinishedGapMinutes,
      'focusMode': focusMode, 'orderLocked': orderLocked, 'onboardingSeen': onboardingSeen,
      'hijriAdjustment': hijriAdjustment,
      'hijriOnline': hijriOnline, 'hijriMethod': hijriMethod,
      'hijriOnlineOffset': hijriOnlineOffset,
      'hijriDetectedCountry': hijriDetectedCountry,
      'hijriMethodResolved': hijriMethodResolved,
      'hijriOnlineDate': hijriOnlineDate, 'lastHijriSync': lastHijriSync,
      'autoPrayerSync': autoPrayerSync, 'prayerCity': prayerCity, 'prayerCountry': prayerCountry,
      'prayerOffsetM': prayerOffsetM, 'prayerOffsetE': prayerOffsetE,
      'lastPrayerSync': lastPrayerSync, 'prayerCacheKey': prayerCacheKey,
      'prayerCache': {
        for (final entry in prayerCache.entries) entry.key: entry.value.toJson(),
      },
      'virtueOverrides': virtueOverrides,
      'lastOccasionReminderDate': lastOccasionReminderDate,
      'hisnFavorites': hisnFavorites.toList(),
      'fastingEnabled': fastingEnabled,
      'fastingOffsetMinutes': fastingOffsetMinutes,
      'fastAshura': fastAshura,
      'fastArafah': fastArafah,
      'fastShawwalSix': fastShawwalSix,
      'fastDhulHijjahTen': fastDhulHijjahTen,
      'fastAyyam13': fastAyyam13,
      'fastAyyam14': fastAyyam14,
      'fastAyyam15': fastAyyam15,
      'ishaTime': ishaTime,
      'lastSeenVersion': lastSeenVersion,
      'updateCheckEnabled': updateCheckEnabled,
      'lastUpdateCheck': lastUpdateCheck,
      'skippedUpdateVersion': skippedUpdateVersion,
      'autoBackupEnabled': autoBackupEnabled,
      'lastAutoBackup': lastAutoBackup,
      'lastSharedBackup': lastSharedBackup,
    });
  }

  Future<void> save() async => _prefs.setString('adhkar-state', _stateJson());

  String exportBackup() => _stateJson();

  bool importBackup(String raw) {
    try {
      final s = jsonDecode(raw.trim());
      if (s is! Map<String, dynamic> || !s.containsKey('m')) return false;
      _load(raw.trim()); rolloverIfNeeded(); save(); notifyListeners(); return true;
    } catch (_) { return false; }
  }

  // ── مؤقت ─────────────────────────────────────────────────────
  void pauseTimers() {
    final now = DateTime.now().millisecondsSinceEpoch; var changed = false;
    for (final k in sessionKeys) {
      if (dur[k] == null && startedAt[k] != null) {
        elapsed[k] = elapsed[k]! + (now - startedAt[k]!);
        startedAt[k] = null; changed = true;
      }
    }
    if (changed) save();
  }

  int? liveMs(String k) {
    if (dur[k] != null) return dur[k];
    final active = startedAt[k] != null
        ? DateTime.now().millisecondsSinceEpoch - startedAt[k]!
        : 0;
    final total = elapsed[k]! + active;
    return (total > 0 || startedAt[k] != null) ? total : null;
  }

  // ── تفاعل ─────────────────────────────────────────────────────
  bool tapAt(int idx) {
    rolloverIfNeeded();
    final d = dhikrAt(idx); final origLen = origList.length;
    if (countAt(idx) >= d.count) return false;
    startedAt[sKey] ??= DateTime.now().millisecondsSinceEpoch;
    if (idx < origLen) { counts[idx]++; } else { customCounts[idx - origLen]++; }
    final completedNow = countAt(idx) >= d.count;
    if (sessionDone(tab) && dur[sKey] == null) {
      final active = startedAt[sKey] != null
          ? DateTime.now().millisecondsSinceEpoch - startedAt[sKey]! : 0;
      dur[sKey] = elapsed[sKey]! + active;
      startedAt[sKey] = null;
      _updateStreak();
    }
    save(); notifyListeners(); return completedNow;
  }

  void undoAt(int idx) {
    final origLen = origList.length;
    if (idx < origLen) { if (counts[idx] > 0) counts[idx]--; }
    else { final ci = idx - origLen; if (customCounts[ci] > 0) customCounts[ci]--; }
    save(); notifyListeners();
  }

  // إغلاق مؤقت الجلسة وتحديث السلسلة إذا اكتملت الجلسة الحالية
  void _closeSessionTimerIfDone() {
    if (sessionDone(tab) && dur[sKey] == null) {
      final active = startedAt[sKey] != null
          ? DateTime.now().millisecondsSinceEpoch - startedAt[sKey]! : 0;
      dur[sKey] = elapsed[sKey]! + active;
      startedAt[sKey] = null;
      _updateStreak();
    }
  }

  /// اعتبار ذكر واحد مقروءاً بالكامل بضغطة واحدة. يُرجع true إن أُكمل الآن
  bool completeDhikrAt(int idx) {
    rolloverIfNeeded();
    final d = dhikrAt(idx); final origLen = origList.length;
    if (countAt(idx) >= d.count) return false;
    startedAt[sKey] ??= DateTime.now().millisecondsSinceEpoch;
    if (idx < origLen) { counts[idx] = d.count; }
    else { customCounts[idx - origLen] = d.count; }
    _closeSessionTimerIfDone();
    save(); notifyListeners(); return true;
  }

  /// اعتبار كل أذكار الجلسة الحالية مقروءة بضغطة واحدة
  void completeSession() {
    rolloverIfNeeded();
    // لقطة للتراجع (مستوى واحد)
    _sessionUndo = {
      'tab': tab,
      'counts': List<int>.of(counts),
      'custom': List<int>.of(customCounts),
      'dur': dur[sKey],
      'started': startedAt[sKey],
      'elapsed': elapsed[sKey],
      'streak': streak,
      'bestStreak': bestStreak,
      'bestStreakDate': bestStreakDate,
      'lastFullDay': lastFullDay,
    };
    final o = origList;
    for (var i = 0; i < o.length; i++) {
      if (deleted.contains(i)) continue;
      counts[i] = o[i].count;
    }
    for (var i = 0; i < customList.length; i++) {
      customCounts[i] = customList[i].count;
    }
    startedAt[sKey] ??= DateTime.now().millisecondsSinceEpoch;
    _closeSessionTimerIfDone();
    save(); notifyListeners();
  }

  bool get canUndoSession => _sessionUndo != null;

  /// التراجع عن آخر «أتمّ الجلسة» واستعادة العدّادات والسلسلة كما كانت
  void undoCompleteSession() {
    final u = _sessionUndo; if (u == null) return;
    final t = u['tab'] as int; final key = sessionKeys[t];
    final c = _cntOf(t); final savedC = (u['counts'] as List).cast<int>();
    for (var i = 0; i < c.length && i < savedC.length; i++) c[i] = savedC[i];
    final cc = _ccntOf(t); final savedCC = (u['custom'] as List).cast<int>();
    for (var i = 0; i < cc.length && i < savedCC.length; i++) cc[i] = savedCC[i];
    dur[key]       = u['dur'] as int?;
    startedAt[key] = u['started'] as int?;
    elapsed[key]   = u['elapsed'] as int;
    streak      = u['streak'] as int;
    bestStreak  = u['bestStreak'] as int;
    bestStreakDate = u['bestStreakDate'] as String?;
    lastFullDay = u['lastFullDay'] as String?;
    _pendingRecord = null;
    _sessionUndo = null;
    save(); notifyListeners();
  }

  // ── حذف ذكر ──────────────────────────────────────────────────
  void deleteAt(int idx) {
    final origLen = origList.length;
    if (idx < origLen) {
      deleted.add(idx);
      order.remove(idx);
    } else {
      final ci = idx - origLen;
      customList.removeAt(ci); customCounts.removeAt(ci);
      order.remove(idx);
      for (var i = 0; i < order.length; i++) { if (order[i] > idx) order[i]--; }
    }
    save(); notifyListeners();
  }

  // ── فضل الذكر: قراءة وتعديل ──────────────────────────────────
  /// النص الفعلي المعروض للفضل: نص المستخدم المُعدَّل إن وُجد، وإلا الأصلي
  String? virtueFor(int t, int oi, Dhikr d) =>
      virtueOverrides['$t-$oi'] ?? d.virtue;

  bool hasVirtueOverride(int t, int oi) => virtueOverrides.containsKey('$t-$oi');

  /// تعديل/إضافة فضل لذكر معيّن. تمرير نص فارغ أو null يحذف التعديل ويرجع للأصل
  void setVirtueOverride(int t, int oi, String? text) {
    final k = '$t-$oi';
    final trimmed = text?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      virtueOverrides.remove(k);
    } else {
      virtueOverrides[k] = trimmed;
    }
    save(); notifyListeners();
  }

  // ── إضافة ذكر مخصص ───────────────────────────────────────────
  void addCustom(String text, int count, {String? name, String? source, String? virtue}) {
    final d = Dhikr(text, count, name: name, source: source, virtue: virtue);
    final newIdx = origList.length + customList.length;
    customList.add(d); customCounts.add(0); order.add(newIdx);
    save(); notifyListeners();
  }

  // ── استعادة الجلسة (حذف المحذوفات + إزالة المخصصة) ──────────
  void restoreSession() {
    deleted.clear(); customList.clear(); customCounts.clear();
    final origLen = origList.length;
    final newOrder = List.generate(origLen, (i) => i);
    if (tab == 0) { orderM = newOrder; }
    else if (tab == 1) { orderE = newOrder; }
    else { orderS = newOrder; }
    save(); notifyListeners();
  }

  // ── إعادة ضبط العداد ─────────────────────────────────────────
  void resetSessionCounts() {
    final origLen = origList.length;
    for (var i = 0; i < origLen; i++) counts[i] = 0;
    for (var i = 0; i < customCounts.length; i++) customCounts[i] = 0;
    elapsed[sKey] = 0; startedAt[sKey] = null; dur[sKey] = null;
    save(); notifyListeners();
  }

  // ── المفضلة في حصن المسلم ────────────────────────────────────
  bool isHisnFavorite(String key) => hisnFavorites.contains(key);

  void toggleHisnFavorite(String key) {
    if (hisnFavorites.contains(key)) {
      hisnFavorites.remove(key);
    } else {
      hisnFavorites.add(key);
    }
    save(); notifyListeners();
  }

  // ── تذكير بمناسبة دينية تبدأ غداً (مثل عاشوراء أو يوم عرفة) ──
  /// إن كانت غداً مناسبة دينية ولم يُعرض تذكيرها اليوم، يُرجعها لعرض نافذة منبثقة
  Occasion? pendingOccasionReminder() {
    if (lastOccasionReminderDate == _todayKey()) return null;
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final h = gregorianToHijri(tomorrow, adjustment: effectiveHijriAdj);
    return currentOccasion(h);
  }

  void markOccasionReminderShown() {
    lastOccasionReminderDate = _todayKey();
    save(); notifyListeners();
  }

  void _updateStreak() {
    if (sessionDone(0) && sessionDone(1) && sessionDone(2) && lastFullDay != date) {
      final y = DateTime.now().subtract(const Duration(days: 1))
          .toIso8601String().substring(0, 10);
      streak = (lastFullDay == y) ? streak + 1 : 1;
      // تجاوز رقم قياسي سابق حقيقي (≥ ٣) → إشارة احتفال
      if (streak > bestStreak && bestStreak >= 3) _pendingRecord = streak;
      if (streak > bestStreak) {
        bestStreak = streak; // تحطيم الرقم القياسي وحفظه
        bestStreakDate = formatHijri(
            gregorianToHijri(DateTime.now(), adjustment: effectiveHijriAdj));
      }
      lastFullDay = date;
    }
  }

  /// يُرجع رقم الاحتفال بالرقم القياسي إن وُجد (ويستهلكه)، وإلا null
  int? consumeRecordCelebration() {
    final r = _pendingRecord; _pendingRecord = null; return r;
  }

  void setTab(int t) { tab = t; notifyListeners(); }

  void completeOnboarding() {
    onboardingSeen = true;
    save(); notifyListeners();
  }

  void replayOnboarding() {
    onboardingSeen = false;
    save(); notifyListeners();
  }

  void adjustHijri(int delta) {
    hijriAdjustment = (hijriAdjustment + delta).clamp(-2, 2);
    save(); notifyListeners();
  }

  void setHijriOnline({bool? enabled, String? method}) {
    if (enabled != null) hijriOnline = enabled;
    if (method != null) hijriMethod = method;
    save(); notifyListeners();
  }

  /// يُطبّق نتيجة مزامنة رسمية ناجحة (تُمرَّر كقيم أوّلية لتفادي الاقتران بالخدمة)
  void applyHijriSync({required int offset, String? method,
      String? country, String? hijriDate}) {
    hijriOnlineOffset = offset;
    hijriMethodResolved = method;
    hijriDetectedCountry = country;
    hijriOnlineDate = hijriDate;
    lastHijriSync = _todayKey();
    save(); notifyListeners();
  }

  /// هل تجري مزامنة تلقائية الآن؟ مُفعّلة، ولم تتم اليوم، واليوم ٢٩ أو ٣٠
  /// هجرياً (وقت احتمال تغيّر الشهر)، أو لم تُجرَ مزامنة من قبل إطلاقاً
  bool get shouldAutoSyncHijri {
    if (!hijriOnline) return false;
    if (lastHijriSync == _todayKey()) return false;
    if (lastHijriSync == null) return true; // أول تفعيل
    final d = gregorianToHijri(DateTime.now(), adjustment: effectiveHijriAdj).day;
    return d == 29 || d == 30;
  }

  void setPrayerSync({bool? auto, String? city, String? country,
      int? offsetM, int? offsetE}) {
    if (auto != null) autoPrayerSync = auto;
    if (city != null) prayerCity = city;
    if (country != null) prayerCountry = country;
    if (offsetM != null) prayerOffsetM = offsetM.clamp(0, 180);
    if (offsetE != null) prayerOffsetE = offsetE.clamp(0, 180);
    save(); notifyListeners();
  }

  static String _addMinutes(String hm, int minutes) {
    final parts = hm.split(':');
    var total = (int.parse(parts[0]) * 60 + int.parse(parts[1]) + minutes) % (24 * 60);
    if (total < 0) total += 24 * 60;
    final h = (total ~/ 60).toString().padLeft(2, '0');
    final m = (total % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// يُستدعى بعد جلب أوقات الفجر/العصر/العشاء بنجاح — يحدّث وقتي الصباح
  /// والمساء مع إضافة فترة التأخير المختارة بعد الأذان (إن وُجدت)، ويحفظ
  /// وقت العشاء لاستخدامه في تذكيرات الصيام المستحب
  void applyPrayerTimes(String fajr, String asr, [String? isha]) {
    timeM = _addMinutes(fajr, prayerOffsetM);
    timeE = _addMinutes(asr, prayerOffsetE);
    if (isha != null) ishaTime = isha;
    save(); notifyListeners();
  }

  /// المدينة/الدولة التي يجب أن تخصّها الأوقات المخزَّنة حالياً — أي تغيير فيها
  /// يُبطل الذاكرة المؤقتة كلها (أوقات مكة لا تصلح لمن انتقل إلى القاهرة)
  String get _currentPrayerKey => '$prayerCity|$prayerCountry';

  /// عدد الأيام المتتالية المُغطّاة بالأوقات المخزَّنة بدءاً من اليوم
  int get prayerCacheDaysAhead {
    if (prayerCacheKey != _currentPrayerKey) return 0;
    final now = DateTime.now();
    var n = 0;
    while (prayerCache.containsKey(PrayerTimesService.dateKey(
        DateTime(now.year, now.month, now.day + n)))) {
      n++;
    }
    return n;
  }

  DayTimings? cachedPrayerFor(DateTime day) =>
      prayerCacheKey == _currentPrayerKey
          ? prayerCache[PrayerTimesService.dateKey(day)]
          : null;

  /// يضبط أوقات اليوم من الذاكرة المؤقتة دون أي اتصال — يُستدعى عند كل فتح
  /// للتطبيق قبل محاولة الجلب من الإنترنت
  bool applyCachedPrayerTimes() {
    final t = cachedPrayerFor(DateTime.now());
    if (t == null) return false;
    applyPrayerTimes(t.fajr, t.asr, t.isha);
    return true;
  }

  /// نجلب شهراً جديداً حين تقارب التغطية على النفاد (أو تتغيّر المدينة)، لا
  /// يومياً — طلب واحد شهرياً بدل ٣٠ طلباً
  bool get shouldRefreshPrayerCache =>
      autoPrayerSync &&
      prayerCity.isNotEmpty &&
      prayerCountry.isNotEmpty &&
      prayerCacheDaysAhead <= 3;

  /// كم يوماً مضى على آخر جلب ناجح — null إن لم يحدث جلب قط
  int? get prayerSyncAgeDays {
    if (lastPrayerSync == null) return null;
    final then = DateTime.tryParse(lastPrayerSync!);
    if (then == null) return null;
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).difference(then).inDays;
  }

  /// يدمج أوقات شهر (أو شهرين) في الذاكرة المؤقتة، ويُسقط الأيام الماضية،
  /// ويضبط أوقات اليوم مباشرة إن كان ضمن المجلوب
  void applyPrayerMonths(Map<String, DayTimings> days) {
    if (prayerCacheKey != _currentPrayerKey) prayerCache = {};
    prayerCache.addAll(days);
    final todayKey = _todayKey();
    prayerCache.removeWhere((k, _) => k.compareTo(todayKey) < 0);
    prayerCacheKey = _currentPrayerKey;
    lastPrayerSync = todayKey;
    final t = prayerCache[todayKey];
    if (t != null) {
      applyPrayerTimes(t.fajr, t.asr, t.isha); // يحفظ ويُخطر بنفسه
    } else {
      save();
      notifyListeners();
    }
  }

  /// نفحص مرة واحدة يومياً كحد أقصى — لا نُثقل GitHub ولا اتصال المستخدم
  bool get shouldCheckForUpdate =>
      updateCheckEnabled && lastUpdateCheck != _todayKey();

  void markUpdateChecked() {
    lastUpdateCheck = _todayKey();
    save();
  }

  /// «تخطَّ هذا الإصدار» — لا يُذكَّر به مجدداً، لكن أي إصدار أحدث منه يُعرض
  void skipUpdateVersion(String version) {
    skippedUpdateVersion = version;
    save();
    notifyListeners();
  }

  void setUpdateCheckEnabled(bool v) {
    updateCheckEnabled = v;
    save();
    notifyListeners();
  }

  /// لقطة واحدة يومياً تكفي — الحالة لا تتغيّر بما يستحق أكثر من ذلك
  bool get shouldAutoBackup =>
      autoBackupEnabled && lastAutoBackup != _todayKey();

  void markAutoBackedUp() {
    lastAutoBackup = _todayKey();
    save();
    notifyListeners();
  }

  void setAutoBackupEnabled(bool v) {
    autoBackupEnabled = v;
    save();
    notifyListeners();
  }

  void markBackupShared() {
    lastSharedBackup = _todayKey();
    save();
    notifyListeners();
  }

  /// كم يوماً مضى منذ آخر نسخة شاركها المستخدم وحفظها خارج الجهاز — null إن
  /// لم يفعل قط. النسخ التلقائية تُحذف مع إلغاء التثبيت، فهذه وحدها الدائمة.
  int? get sharedBackupAgeDays {
    if (lastSharedBackup == null) return null;
    final then = DateTime.tryParse(lastSharedBackup!);
    if (then == null) return null;
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).difference(then).inDays;
  }

  /// إعدادات تذكير الصيام المستحب
  void setFastingSettings({bool? enabled, int? offsetMinutes,
      bool? ashura, bool? arafah, bool? shawwalSix, bool? dhulHijjahTen,
      bool? ayyam13, bool? ayyam14, bool? ayyam15}) {
    if (enabled != null) fastingEnabled = enabled;
    if (offsetMinutes != null) fastingOffsetMinutes = offsetMinutes.clamp(-180, 180);
    if (ashura != null) fastAshura = ashura;
    if (arafah != null) fastArafah = arafah;
    if (shawwalSix != null) fastShawwalSix = shawwalSix;
    if (dhulHijjahTen != null) fastDhulHijjahTen = dhulHijjahTen;
    if (ayyam13 != null) fastAyyam13 = ayyam13;
    if (ayyam14 != null) fastAyyam14 = ayyam14;
    if (ayyam15 != null) fastAyyam15 = ayyam15;
    save(); notifyListeners();
  }

  /// يُسجَّل بعد عرض نافذة "ما الجديد" حتى لا تظهر مرة أخرى لنفس الإصدار
  void markVersionSeen(String version) {
    lastSeenVersion = version;
    save(); notifyListeners();
  }

  void reorder(int oldPos, int newPos) {
    if (orderLocked) return; // مقفول
    if (newPos > oldPos) newPos--;
    // الشاشة تعرض "visibleOrder" (بدون المحذوفات)، فيجب تطبيق السحب على
    // نفس القائمة المرئية، ثم إعادة إلحاق عناصر المحذوفات بنفس ترتيبها
    // النسبي بدلاً من السحب على القائمة الكاملة مباشرة (وهو ما كان يُسبب
    // انتقال عناصر غير مقصودة عند وجود أذكار محذوفة في الجلسة)
    final vis = visibleOrder;
    final item = vis.removeAt(oldPos);
    vis.insert(newPos, item);
    final delItems = order.where((i) => deleted.contains(i)).toList();
    final newOrder = [...vis, ...delItems];
    if (tab == 0) { orderM = newOrder; }
    else if (tab == 1) { orderE = newOrder; }
    else { orderS = newOrder; }
    save(); notifyListeners();
  }

  void resetOrder() {
    final origLen = origList.length; final customLen = customList.length;
    final newOrder = [
      ...List.generate(origLen,   (i) => i).where((i) => !deleted.contains(i)),
      ...List.generate(customLen, (i) => origLen + i),
    ];
    if (tab == 0) { orderM = newOrder; }
    else if (tab == 1) { orderE = newOrder; }
    else { orderS = newOrder; }
    save(); notifyListeners();
  }

  void updateSettings({String? tM, String? tE, String? tS,
      String? thmM, String? thmE, String? thmS, String? thmH,
      bool? n, bool? unf, bool? v, double? fs,
      bool? focus, bool? lock, bool? unfTwice, int? unfGap, bool? streakG}) {
    if (tM != null) timeM = tM; if (tE != null) timeE = tE; if (tS != null) timeS = tS;
    if (thmM != null) themeM = thmM; if (thmE != null) themeE = thmE; if (thmS != null) themeS = thmS;
    if (thmH != null) themeH = thmH;
    if (n  != null) notif = n;  if (unf != null) unfinished = unf;
    if (v  != null) vib = v;
    if (fs != null)    fontScale   = fs.clamp(1.0, 1.5);
    if (focus != null) focusMode   = focus;
    if (lock  != null) orderLocked = lock;
    if (unfTwice != null) unfinishedTwice = unfTwice;
    if (unfGap != null) unfinishedGapMinutes = unfGap.clamp(15, 180);
    if (streakG != null) streakGuard = streakG;
    save(); notifyListeners();
  }

  /// هل السلسلة في خطر الآن؟ (فيها ما يُخسر واليوم لم يكتمل بعد)
  bool get streakAtRisk =>
      streak >= 2 && !(sessionDone(0) && sessionDone(1) && sessionDone(2));

  Map<String, dynamic>? dayInfo(String key) {
    if (key == date) {
      int md = 0, ed = 0, sd = 0;
      for (var i = 0; i < morningAdhkar.length; i++) { if (!deletedM.contains(i) && m[i]  >= morningAdhkar[i].count) md++; }
      for (var i = 0; i < eveningAdhkar.length; i++) { if (!deletedE.contains(i) && e[i]  >= eveningAdhkar[i].count) ed++; }
      for (var i = 0; i < sleepAdhkar.length;   i++) { if (!deletedS.contains(i) && sl[i] >= sleepAdhkar[i].count)  sd++; }
      for (var i = 0; i < customM.length; i++) { if (customCountM[i] >= customM[i].count) md++; }
      for (var i = 0; i < customE.length; i++) { if (customCountE[i] >= customE[i].count) ed++; }
      for (var i = 0; i < customS.length; i++) { if (customCountS[i] >= customS[i].count) sd++; }
      final mt = morningAdhkar.length - deletedM.length + customM.length;
      final et = eveningAdhkar.length - deletedE.length + customE.length;
      final st = sleepAdhkar.length   - deletedS.length + customS.length;
      return {'md': md, 'mt': mt, 'ed': ed, 'et': et, 'sd': sd, 'st': st,
              'mDur': dur['m'], 'eDur': dur['e'], 'sDur': dur['s']};
    }
    return history[key] as Map<String, dynamic>?;
  }

  ({int full, int mFull, int eFull, int sFull, double? avgMs}) rangeStats(int days) {
    int full = 0, mF = 0, eF = 0, sF = 0; final durs = <int>[];
    for (var k = 0; k < days; k++) {
      final d = DateTime.now().subtract(Duration(days: k)).toIso8601String().substring(0, 10);
      final info = dayInfo(d); if (info == null) continue;
      final mDone = info['md'] >= info['mt'], eDone = info['ed'] >= info['et'];
      final sDone = (info['sd'] ?? 0) >= (info['st'] ?? sleepAdhkar.length) && info['sd'] != null;
      if (mDone) mF++; if (eDone) eF++; if (sDone) sF++;
      if (mDone && eDone && sDone) full++;
      if (info['mDur'] != null) durs.add((info['mDur'] as num).toInt());
      if (info['eDur'] != null) durs.add((info['eDur'] as num).toInt());
      if (info['sDur'] != null) durs.add((info['sDur'] as num).toInt());
    }
    final avg = durs.isEmpty ? null : durs.reduce((a, b) => a + b) / durs.length;
    return (full: full, mFull: mF, eFull: eF, sFull: sF, avgMs: avg);
  }

  // عدد الجلسات المنجزة في يوم معيّن (0..3) من history/الحالة، أو null إن لا بيانات
  int? _sessionsDoneOn(DateTime day) {
    final key = day.toIso8601String().substring(0, 10);
    final info = dayInfo(key); if (info == null) return null;
    var n = 0;
    if (info['mt'] > 0 && info['md'] >= info['mt']) n++;
    if (info['et'] > 0 && info['ed'] >= info['et']) n++;
    if ((info['st'] ?? 0) > 0 && info['sd'] != null && info['sd'] >= info['st']) n++;
    return n;
  }

  // أول يوم ميلادي في الشهر الهجري الذي يحتوي [date]
  DateTime _hijriMonthStart(DateTime date) {
    final h = gregorianToHijri(date, adjustment: effectiveHijriAdj);
    return DateTime(date.year, date.month, date.day)
        .subtract(Duration(days: h.day - 1));
  }

  /// إحصائيات الشهر الهجري الحالي (من أول الشهر حتى اليوم) مع مقارنة الشهر السابق.
  /// النسبة = إجمالي الجلسات المنجزة ÷ إجمالي الجلسات الممكنة (٣ جلسات/يوم)
  ({int done, int possible, int percent, int days, int monthNum,
    int prevPercent, bool hasPrev}) hijriMonthStats() {
    final today = DateTime.now();
    final h = gregorianToHijri(today, adjustment: effectiveHijriAdj);
    final elapsed = h.day; // عدد الأيام المنقضية من الشهر الهجري (يبدأ من ١)

    // الشهر الحالي حتى اليوم
    var done = 0;
    for (var k = 0; k < elapsed; k++) {
      final n = _sessionsDoneOn(today.subtract(Duration(days: k)));
      if (n != null) done += n;
    }
    final possible = elapsed * 3;
    final percent = possible == 0 ? 0 : ((done / possible) * 100).round();

    // الشهر السابق — أول (elapsed) يوماً منه لمقارنة عادلة
    final prevStart = _hijriMonthStart(
        _hijriMonthStart(today).subtract(const Duration(days: 1)));
    var prevDone = 0, prevData = 0;
    for (var k = 0; k < elapsed; k++) {
      final day = prevStart.add(Duration(days: k));
      if (day.isAfter(today)) break;
      final n = _sessionsDoneOn(day);
      if (n != null) { prevDone += n; prevData++; }
    }
    final prevPossible = elapsed * 3;
    final prevPercent = prevPossible == 0 ? 0 : ((prevDone / prevPossible) * 100).round();

    return (done: done, possible: possible, percent: percent, days: elapsed,
        monthNum: h.month, prevPercent: prevPercent, hasPrev: prevData > 0);
  }

  /// شبكة أيام الشهر الهجري الحالي (٣٠ خانة): لكل يوم عدد الجلسات المنجزة
  /// (0..3)، أو null لأيام المستقبل التي لم تأتِ بعد
  List<({int day, int? done})> hijriMonthGrid() {
    final today = DateTime.now();
    final start = _hijriMonthStart(today); // منتصف ليل أول يوم في الشهر
    final out = <({int day, int? done})>[];
    for (var i = 0; i < 30; i++) {
      final date = start.add(Duration(days: i));
      out.add((day: i + 1,
          done: date.isAfter(today) ? null : (_sessionsDoneOn(date) ?? 0)));
    }
    return out;
  }
}

String fmtDur(num? ms) {
  if (ms == null) return '—';
  final s = (ms / 1000).round(), min = s ~/ 60, r = s % 60;
  return min > 0 ? '$min د $r ث' : '$r ثانية';
}

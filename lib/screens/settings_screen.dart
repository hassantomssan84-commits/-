import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import '../data/adhkar_data.dart';
import '../main.dart' show appState, Palette, treeStageEmoji, refreshPrayerCache;
import '../services/notifications.dart';
import '../services/hijri_sync.dart';
import '../state/app_state.dart';
import '../utils/hijri.dart';
import 'onboarding_screen.dart';
import 'fasting_settings_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Palette get p => Palette.forSession(appState.tab);

  String? _lastError;
  bool? _lastExact;
  String? _prayerSyncMsg;
  bool _prayerSyncOk = false;
  String? _hijriSyncMsg;
  bool _hijriSyncing = false;

  Future<void> _syncHijriNow() async {
    setState(() { _hijriSyncing = true; _hijriSyncMsg = 'جارٍ التحديث...'; });
    final r = await HijriSyncService.sync(
        method: appState.hijriMethod,
        fallbackCountry:
            appState.prayerCountry.isNotEmpty ? appState.prayerCountry : null);
    if (!mounted) return;
    if (r.ok) {
      appState.applyHijriSync(offset: r.offset ?? 0, method: r.method,
          country: r.country, hijriDate: r.hijriDate);
      setState(() {
        _hijriSyncing = false;
        _hijriSyncMsg = 'تم التحديث ✓  ${r.hijriDate ?? ''}';
      });
    } else {
      setState(() {
        _hijriSyncing = false;
        _hijriSyncMsg = 'تعذّر التحديث: ${r.error ?? ''}';
      });
    }
  }
  late final TextEditingController _cityCtrl =
      TextEditingController(text: appState.prayerCity);
  late final TextEditingController _countryCtrl =
      TextEditingController(text: appState.prayerCountry);

  Future<void> _syncPrayerTimes() async {
    final city = _cityCtrl.text.trim();
    final country = _countryCtrl.text.trim();
    if (city.isEmpty || country.isEmpty) {
      setState(() {
        _prayerSyncOk = false;
        _prayerSyncMsg = 'أدخل المدينة والدولة أولاً';
      });
      return;
    }
    // نثبّت المدينة في الحالة أولاً لأن المزامنة تقرأ منها لا من حقول النص
    appState.setPrayerSync(city: city, country: country);
    setState(() { _prayerSyncMsg = 'جارٍ المزامنة...'; });
    final error = await refreshPrayerCache();
    if (!mounted) return;
    if (error == null) {
      await _reschedule();
      if (!mounted) return;
      setState(() {
        _prayerSyncOk = true;
        _prayerSyncMsg = 'تمت المزامنة ✓ الصباح ${appState.timeM} — '
            'المساء ${appState.timeE} (أوقات ${appState.prayerCacheDaysAhead} يوماً محفوظة للعمل دون إنترنت)';
      });
    } else {
      setState(() {
        _prayerSyncOk = false;
        _prayerSyncMsg = error;
      });
    }
  }

  /// رسالة الحالة الأولى عند فتح الإعدادات: تُظهر عمر آخر مزامنة ناجحة حتى
  /// يعرف المستخدم إن كانت أوقاته قديمة
  String? _initialPrayerStatus() {
    if (!appState.autoPrayerSync) return null;
    final age = appState.prayerSyncAgeDays;
    if (age == null) return 'لم تتم أي مزامنة بعد';
    final ahead = appState.prayerCacheDaysAhead;
    final when = age == 0 ? 'اليوم' : (age == 1 ? 'أمس' : 'قبل $age يوماً');
    return ahead > 0
        ? 'آخر مزامنة $when — أوقات $ahead يوماً محفوظة للعمل دون إنترنت'
        : 'آخر مزامنة $when — انتهت الأوقات المحفوظة، اضغط «مزامنة الآن»';
  }

  String _appVersion = '...';

  @override
  void initState() {
    super.initState();
    _prayerSyncMsg = _initialPrayerStatus();
    _prayerSyncOk = (appState.prayerCacheDaysAhead > 0);
    PackageInfo.fromPlatform().then((info) {
      if (mounted) setState(() => _appVersion = '${info.version}+${info.buildNumber}');
    });
    if (appState.notif) {
      NotificationService.canScheduleExact().then((v) {
        if (mounted) setState(() => _lastExact = v);
      });
    }
  }

  @override
  void dispose() {
    _cityCtrl.dispose();
    _countryCtrl.dispose();
    super.dispose();
  }

  Future<void> _openChannelSoundSettings(String channelId, String channelLabel) async {
    try {
      final info = await PackageInfo.fromPlatform();
      final intent = AndroidIntent(
        action: 'android.settings.CHANNEL_NOTIFICATION_SETTINGS',
        arguments: <String, dynamic>{
          'android.provider.extra.APP_PACKAGE': info.packageName,
          'android.provider.extra.CHANNEL_ID': channelId,
        },
        flags: <int>[Flag.FLAG_ACTIVITY_NEW_TASK],
      );
      await intent.launch();
    } catch (_) {
      if (!mounted) return;
      final p = Palette.forSession(appState.tab);
      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          backgroundColor: p.card,
          title: Text('اختيار نغمة التنبيه', style: TextStyle(color: p.gold)),
          content: Text(
            'افتح إعدادات الهاتف ← التطبيقات ← أذكار الصباح والمساء ← '
            'الإشعارات ← اختر قناة "$channelLabel" ← الصوت\n\n'
            'هناك يمكنك اختيار أي نغمة من نغمات هاتفك لهذه القناة فقط.',
            style: TextStyle(color: p.ink, height: 1.8),
          ),
          actions: [TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('فهمت', style: TextStyle(color: p.gold)),
          )],
        ),
      );
    }
  }

  Future<void> _reschedule() async {
    try {
      if (!appState.notif) {
        await NotificationService.cancelAll();
        setState(() { _lastError = null; _lastExact = null; });
        return;
      }
      final res = await NotificationService.scheduleDaily(
          appState.timeM, appState.timeE, appState.timeS);
      setState(() { _lastError = res.error; _lastExact = res.exact; });
      if (appState.unfinished) {
        await NotificationService.armUnfinished(appState.timeM, appState.timeE,
            morningDone: appState.sessionDone(0),
            eveningDone: appState.sessionDone(1),
            morningLeft: appState.remaining(0),
            eveningLeft: appState.remaining(1),
            twice: appState.unfinishedTwice,
            gapMinutes: appState.unfinishedGapMinutes);
      } else {
        await NotificationService.cancelUnfinished(true);
        await NotificationService.cancelUnfinished(false);
      }
      await NotificationService.armStreakGuard(appState.timeS,
          streak: appState.streak,
          atRisk: appState.streakGuard && appState.streakAtRisk);
    } catch (e) {
      setState(() => _lastError = e.toString());
    }
  }

  // يحفظ النسخة الاحتياطية كملف JSON ويشاركها (نسخة دائمة تنجو من إعادة التثبيت)
  Future<void> _shareBackupFile() async {
    try {
      final now = DateTime.now();
      final stamp = '${now.year}-${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/adhkar-backup-$stamp.json');
      await file.writeAsString(appState.exportBackup());
      await Share.shareXFiles([XFile(file.path)],
          text: 'نسخة احتياطية من تطبيق أذكار الصباح والمساء — '
              'احتفظ بهذا الملف لاستعادة تقدمك وسلسلتك لاحقاً');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('تعذّر إنشاء الملف: $e')));
      }
    }
  }

  Future<void> _testNow() async {
    final res = await NotificationService.sendTestIn5Seconds();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      duration: const Duration(seconds: 4),
      content: Text(res.ok
          ? (res.exact
              ? '✅ أُرسل إشعار تجريبي — سيظهر بعد 5 ثوان'
              : '⚠️ أُرسل بوضع تقريبي (قد يتأخر) — افتح إعدادات الإنذارات الدقيقة أدناه')
          : '❌ فشل الإرسال: ${res.error ?? "إذن الإشعارات غير ممنوح"}'),
    ));
  }

  Future<void> _pickTime(int session) async {
    final cur = session == 0 ? appState.timeM
        : (session == 1 ? appState.timeE : appState.timeS);
    final parts = cur.split(':');
    final t = await showTimePicker(context: context,
        initialTime: TimeOfDay(
            hour: int.parse(parts[0]), minute: int.parse(parts[1])));
    if (t == null) return;
    final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    appState.updateSettings(
        tM: session == 0 ? hm : null,
        tE: session == 1 ? hm : null,
        tS: session == 2 ? hm : null);
    await _reschedule();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.bg, foregroundColor: p.ink,
        title: Text('۞ الإعدادات', style: TextStyle(fontFamily: 'Amiri', 
            color: p.gold, fontWeight: FontWeight.bold)),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        _timeRow('تذكير أذكار الصباح', appState.timeM, () => _pickTime(0), () {
          final now = TimeOfDay.now();
          final hh = now.hour.toString().padLeft(2, '0');
          final mm = now.minute.toString().padLeft(2, '0');
          appState.updateSettings(tM: '$hh:$mm');
          _reschedule(); setState(() {});
        }),
        _timeRow('تذكير أذكار المساء', appState.timeE, () => _pickTime(1), () {
          final now = TimeOfDay.now();
          final hh = now.hour.toString().padLeft(2, '0');
          final mm = now.minute.toString().padLeft(2, '0');
          appState.updateSettings(tE: '$hh:$mm');
          _reschedule(); setState(() {});
        }),
        _timeRow('تذكير أذكار النوم', appState.timeS, () => _pickTime(2), () {
          final now = TimeOfDay.now();
          final hh = now.hour.toString().padLeft(2, '0');
          final mm = now.minute.toString().padLeft(2, '0');
          appState.updateSettings(tS: '$hh:$mm');
          _reschedule(); setState(() {});
        }),
        const Divider(),
        SwitchListTile(
          secondary: Icon(Icons.mosque_outlined, color: p.gold),
          title: Text('مزامنة تلقائية مع وقت الصلاة', style: TextStyle(color: p.ink)),
          subtitle: Text('يحدّث وقتي الصباح والمساء تلقائياً مع الفجر والعصر الفعليين',
              style: TextStyle(color: p.ink2, fontSize: 12)),
          value: appState.autoPrayerSync,
          activeColor: p.gold,
          onChanged: (v) async {
            appState.setPrayerSync(auto: v);
            if (v) await _syncPrayerTimes();
            setState(() {});
          },
        ),
        if (appState.autoPrayerSync) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _cityCtrl,
                  textAlign: TextAlign.right,
                  style: TextStyle(color: p.ink, fontSize: 14),
                  decoration: InputDecoration(
                    labelText: 'المدينة',
                    hintText: 'مثال: Riyadh',
                    labelStyle: TextStyle(color: p.ink2, fontSize: 12),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _countryCtrl,
                  textAlign: TextAlign.right,
                  style: TextStyle(color: p.ink, fontSize: 14),
                  decoration: InputDecoration(
                    labelText: 'الدولة',
                    hintText: 'مثال: Saudi Arabia',
                    labelStyle: TextStyle(color: p.ink2, fontSize: 12),
                    isDense: true,
                  ),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    appState.setPrayerSync(
                        city: _cityCtrl.text.trim(),
                        country: _countryCtrl.text.trim());
                    await _syncPrayerTimes();
                  },
                  icon: const Icon(Icons.sync, size: 16),
                  label: const Text('مزامنة الآن', style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(foregroundColor: p.gold),
                ),
              ),
            ]),
          ),
          // التأخير بعد الأذان — لمن يفضّل البدء بعد الأذان بفترة بدل وقته تماماً
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(children: [
              Expanded(
                child: Text('تأخير الصباح بعد الفجر',
                    style: TextStyle(color: p.ink, fontSize: 13)),
              ),
              IconButton(
                icon: Icon(Icons.remove_circle_outline, color: p.ink2, size: 20),
                onPressed: appState.prayerOffsetM <= 0 ? null : () {
                  appState.setPrayerSync(offsetM: appState.prayerOffsetM - 5);
                  setState(() {});
                },
              ),
              SizedBox(
                width: 46,
                child: Text('${appState.prayerOffsetM} د',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: p.gold, fontWeight: FontWeight.bold, fontSize: 13)),
              ),
              IconButton(
                icon: Icon(Icons.add_circle_outline, color: p.ink2, size: 20),
                onPressed: appState.prayerOffsetM >= 180 ? null : () {
                  appState.setPrayerSync(offsetM: appState.prayerOffsetM + 5);
                  setState(() {});
                },
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(children: [
              Expanded(
                child: Text('تأخير المساء بعد العصر',
                    style: TextStyle(color: p.ink, fontSize: 13)),
              ),
              IconButton(
                icon: Icon(Icons.remove_circle_outline, color: p.ink2, size: 20),
                onPressed: appState.prayerOffsetE <= 0 ? null : () {
                  appState.setPrayerSync(offsetE: appState.prayerOffsetE - 5);
                  setState(() {});
                },
              ),
              SizedBox(
                width: 46,
                child: Text('${appState.prayerOffsetE} د',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: p.gold, fontWeight: FontWeight.bold, fontSize: 13)),
              ),
              IconButton(
                icon: Icon(Icons.add_circle_outline, color: p.ink2, size: 20),
                onPressed: appState.prayerOffsetE >= 180 ? null : () {
                  appState.setPrayerSync(offsetE: appState.prayerOffsetE + 5);
                  setState(() {});
                },
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            child: Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _syncPrayerTimes,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('تطبيق فترة التأخير الآن', style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(foregroundColor: p.gold),
                ),
              ),
            ]),
          ),
          if (_prayerSyncMsg != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(_prayerSyncMsg!,
                  style: TextStyle(
                      color: _prayerSyncOk ? Colors.green : Colors.redAccent,
                      fontSize: 12)),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'يُحسب الفجر والعصر حسب طريقة "أم القرى". تتم المزامنة عند فتح التطبيق تلقائياً، أو يدوياً بالزر أعلاه. يمكنك أيضاً تأخير وقت تذكير الصباح/المساء بعد الأذان بالدقائق التي تختارها.',
              style: TextStyle(color: p.ink2, fontSize: 11, height: 1.5),
            ),
          ),
        ],
        SwitchListTile(
          title: Text('تفعيل التنبيهات', style: TextStyle(color: p.ink)),
          subtitle: Text('تعمل حتى عند إغلاق التطبيق',
              style: TextStyle(color: p.ink2, fontSize: 12)),
          activeColor: p.gold,
          value: appState.notif,
          onChanged: (v) async {
            if (v) {
              bool ok = false;
              try {
                ok = await NotificationService.requestPermission();
              } catch (_) {}
              if (!ok) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text(
                        'يرجى السماح بالإشعارات من إعدادات الهاتف ← التطبيقات ← أذكار الصباح والمساء ← الإشعارات'),
                    duration: Duration(seconds: 5),
                  ));
                }
                return;
              }
            }
            appState.updateSettings(n: v);
            await _reschedule();
            setState(() {});
          },
        ),
        if (appState.notif) ...[
          Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.track),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(
                  _lastExact == true ? Icons.check_circle : Icons.warning_amber,
                  color: _lastExact == true ? Colors.green : Colors.orange,
                  size: 18,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _lastExact == true
                        ? 'الإنذارات الدقيقة مفعّلة — التوقيت سيكون دقيقاً'
                        : 'الإنذارات الدقيقة غير مفعّلة — قد تتأخر التنبيهات',
                    style: TextStyle(color: p.ink2, fontSize: 12),
                  ),
                ),
              ]),
              if (_lastError != null) ...[
                const SizedBox(height: 4),
                Text('خطأ: $_lastError',
                    style: const TextStyle(color: Colors.redAccent, fontSize: 11)),
              ],
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _testNow,
                    icon: const Icon(Icons.notifications_active, size: 16),
                    label: const Text('اختبار الآن', style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(foregroundColor: p.gold),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await NotificationService.openExactAlarmSettings();
                      await Future.delayed(const Duration(milliseconds: 600));
                      await _reschedule();
                    },
                    icon: const Icon(Icons.alarm, size: 16),
                    label: const Text('إعدادات الدقّة', style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(foregroundColor: p.gold),
                  ),
                ),
              ]),
            ]),
          ),
        ],
        SwitchListTile(
          title: Text('تذكير بالأذكار غير المكتملة',
              style: TextStyle(color: p.ink)),
          subtitle: Text('بعد ساعة ونصف من وقت التذكير',
              style: TextStyle(color: p.ink2, fontSize: 12)),
          activeColor: p.gold,
          value: appState.unfinished,
          onChanged: (v) async {
            appState.updateSettings(unf: v);
            await _reschedule();
            setState(() {});
          },
        ),
        if (appState.unfinished) ...[
          SwitchListTile(
            title: Text('تنبيه ثانٍ إن لم تكتمل', style: TextStyle(color: p.ink, fontSize: 14)),
            subtitle: Text('تذكير إضافي بعد التنبيه الأول إن بقيت أذكار',
                style: TextStyle(color: p.ink2, fontSize: 12)),
            activeColor: p.gold,
            value: appState.unfinishedTwice,
            onChanged: (v) async {
              appState.updateSettings(unfTwice: v);
              await _reschedule();
              setState(() {});
            },
          ),
          if (appState.unfinishedTwice)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(children: [
                Expanded(
                  child: Text('الفترة بين التنبيهين',
                      style: TextStyle(color: p.ink, fontSize: 13)),
                ),
                IconButton(
                  icon: Icon(Icons.remove_circle_outline, color: p.ink2, size: 20),
                  onPressed: appState.unfinishedGapMinutes <= 15 ? null : () async {
                    appState.updateSettings(unfGap: appState.unfinishedGapMinutes - 15);
                    await _reschedule();
                    setState(() {});
                  },
                ),
                SizedBox(
                  width: 50,
                  child: Text('${appState.unfinishedGapMinutes} د',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.gold, fontWeight: FontWeight.bold, fontSize: 13)),
                ),
                IconButton(
                  icon: Icon(Icons.add_circle_outline, color: p.ink2, size: 20),
                  onPressed: appState.unfinishedGapMinutes >= 180 ? null : () async {
                    appState.updateSettings(unfGap: appState.unfinishedGapMinutes + 15);
                    await _reschedule();
                    setState(() {});
                  },
                ),
              ]),
            ),
        ],
        SwitchListTile(
          title: Text('حماية السلسلة 🔥', style: TextStyle(color: p.ink)),
          subtitle: Text('تذكير مسائي إذا كانت سلسلة أيامك المتتالية على وشك الانقطاع',
              style: TextStyle(color: p.ink2, fontSize: 12)),
          activeColor: p.gold,
          value: appState.streakGuard,
          onChanged: (v) async {
            appState.updateSettings(streakG: v);
            await _reschedule();
            setState(() {});
          },
        ),
        SwitchListTile(
          title: Text('الاهتزاز عند العدّ', style: TextStyle(color: p.ink)),
          activeColor: p.gold,
          value: appState.vib,
          onChanged: (v) { appState.updateSettings(v: v); setState(() {}); },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
          child: Text('نغمة التنبيه 🎵', style: TextStyle(color: p.ink, fontWeight: FontWeight.bold)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Text('لكل جلسة قناة تنبيه مستقلة بصوتها الخاص — اضغط لاختيار نغمة من نغمات هاتفك لكل واحدة',
              style: TextStyle(color: p.ink2, fontSize: 12, height: 1.6)),
        ),
        ListTile(
          leading: const Text('☀️', style: TextStyle(fontSize: 18)),
          title: Text('نغمة تنبيه الصباح', style: TextStyle(color: p.ink, fontSize: 14)),
          trailing: Icon(Icons.chevron_left, color: p.ink2),
          onTap: () => _openChannelSoundSettings(
              NotificationService.chMorningId, 'تذكير أذكار الصباح'),
        ),
        ListTile(
          leading: const Text('🌙', style: TextStyle(fontSize: 18)),
          title: Text('نغمة تنبيه المساء', style: TextStyle(color: p.ink, fontSize: 14)),
          trailing: Icon(Icons.chevron_left, color: p.ink2),
          onTap: () => _openChannelSoundSettings(
              NotificationService.chEveningId, 'تذكير أذكار المساء'),
        ),
        ListTile(
          leading: const Text('🛏️', style: TextStyle(fontSize: 18)),
          title: Text('نغمة تنبيه النوم', style: TextStyle(color: p.ink, fontSize: 14)),
          trailing: Icon(Icons.chevron_left, color: p.ink2),
          onTap: () => _openChannelSoundSettings(
              NotificationService.chSleepId, 'تذكير أذكار النوم'),
        ),
        const Divider(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(children: [
            Icon(Icons.text_fields, color: p.gold, size: 20),
            const SizedBox(width: 10),
            Text('حجم الخط', style: TextStyle(color: p.ink)),
            Expanded(
              child: Slider(
                value: appState.fontScale,
                min: 1.0, max: 1.5, divisions: 5,
                activeColor: p.gold,
                label: '${(appState.fontScale * 100).round()}٪',
                onChanged: (v) {
                  appState.updateSettings(fs: v);
                  setState(() {});
                },
              ),
            ),
            Text('${(appState.fontScale * 100).round()}٪',
                style: TextStyle(color: p.gold, fontWeight: FontWeight.bold)),
          ]),
        ),
        const Divider(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(children: [
            Icon(Icons.calendar_month, color: p.gold, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('التاريخ الهجري', style: TextStyle(color: p.ink)),
                Text(
                  formatHijri(gregorianToHijri(DateTime.now(),
                      adjustment: appState.effectiveHijriAdj)),
                  style: TextStyle(color: p.gold, fontSize: 13, fontWeight: FontWeight.bold),
                ),
              ]),
            ),
            IconButton(
              icon: Icon(Icons.remove_circle_outline, color: p.ink2),
              onPressed: () { appState.adjustHijri(-1); setState(() {}); },
            ),
            IconButton(
              icon: Icon(Icons.add_circle_outline, color: p.ink2),
              onPressed: () { appState.adjustHijri(1); setState(() {}); },
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'الحساب تقريبي وقد يختلف يوماً عن رؤية الهلال الفعلية في بعض المناطق — استخدم +/- للتصحيح',
            style: TextStyle(color: p.ink2, fontSize: 11, height: 1.5),
          ),
        ),
        // ── التاريخ الهجري الرسمي من الإنترنت ──────────────────
        SwitchListTile(
          secondary: Icon(Icons.public, color: p.gold),
          title: Text('التاريخ الرسمي من الإنترنت',
              style: TextStyle(color: p.ink)),
          subtitle: Text('يُحدَّث تلقائياً يومي ٢٩ و٣٠ حسب موقعك والجهة الرسمية',
              style: TextStyle(color: p.ink2, fontSize: 12)),
          activeColor: p.gold,
          value: appState.hijriOnline,
          onChanged: (v) async {
            appState.setHijriOnline(enabled: v);
            setState(() {});
            if (v) await _syncHijriNow();
          },
        ),
        if (appState.hijriOnline) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(children: [
              Text('الجهة الرسمية:',
                  style: TextStyle(color: p.ink, fontSize: 13)),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: appState.hijriMethod,
                  dropdownColor: p.card,
                  style: TextStyle(color: p.ink, fontSize: 13),
                  underline: Container(height: 1, color: p.track),
                  items: [
                    for (final e in HijriSyncService.methodLabels.entries)
                      DropdownMenuItem(value: e.key,
                          child: Text(e.value, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: _hijriSyncing ? null : (v) async {
                    if (v == null) return;
                    appState.setHijriOnline(method: v);
                    setState(() {});
                    await _syncHijriNow();
                  },
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(children: [
              Expanded(
                child: Text(
                  _hijriSyncMsg ??
                      (appState.lastHijriSync != null
                          ? 'آخر تحديث: ${appState.hijriOnlineDate ?? '—'}'
                            '${appState.hijriDetectedCountry != null ? ' • ${appState.hijriDetectedCountry}' : ''}'
                          : 'لم يُحدَّث بعد'),
                  style: TextStyle(color: p.ink2, fontSize: 11, height: 1.4),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _hijriSyncing ? null : _syncHijriNow,
                icon: _hijriSyncing
                    ? SizedBox(width: 14, height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: p.gold))
                    : Icon(Icons.sync, size: 16, color: p.gold),
                label: const Text('تحديث الآن', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                    foregroundColor: p.gold, side: BorderSide(color: p.goldSoft)),
              ),
            ]),
          ),
        ],
        const Divider(),
        if (appState.tab != 3) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(children: [
              Icon(Icons.palette_outlined, color: p.gold, size: 20),
              const SizedBox(width: 10),
              Text('ثيم الجلسات', style: TextStyle(
                  color: p.ink, fontWeight: FontWeight.bold, fontSize: 15)),
            ]),
          ),
          _themePicker('ثيم الصباح ☀️', appState.themeM,
              (k) { appState.updateSettings(thmM: k); setState(() {}); }, p),
          _themePicker('ثيم المساء 🌙', appState.themeE,
              (k) { appState.updateSettings(thmE: k); setState(() {}); }, p),
          _themePicker('ثيم النوم 🛏️', appState.themeS,
              (k) { appState.updateSettings(thmS: k); setState(() {}); }, p),
          _themePicker('ثيم حصن المسلم 📖', appState.themeH,
              (k) { appState.updateSettings(thmH: k); setState(() {}); }, p),
        ],
        const Divider(),
        ListTile(
          leading: Icon(Icons.save_alt, color: p.gold),
          title: Text('حفظ نسخة كملف', style: TextStyle(color: p.ink)),
          subtitle: Text('احفظ ملف نسخة احتياطية دائم (جوجل درايف، واتساب، الملفات...)',
              style: TextStyle(color: p.ink2, fontSize: 12)),
          onTap: _shareBackupFile,
        ),
        ListTile(
          leading: Icon(Icons.backup_outlined, color: p.gold),
          title: Text('نسخ احتياطي (نص)', style: TextStyle(color: p.ink)),
          subtitle: Text('انسخ تقدمك وسلسلتك كنص لحفظه أو نقله لهاتف آخر',
              style: TextStyle(color: p.ink2, fontSize: 12)),
          onTap: () async {
            await Clipboard.setData(
                ClipboardData(text: appState.exportBackup()));
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('تم نسخ النسخة الاحتياطية — ألصقها في ملاحظة أو رسالة واتساب لنفسك واحتفظ بها'),
                duration: Duration(seconds: 4),
              ));
            }
          },
        ),
        ListTile(
          leading: Icon(Icons.restore, color: p.gold),
          title: Text('استعادة من نسخة', style: TextStyle(color: p.ink)),
          subtitle: Text('ألصق النسخة الاحتياطية لاستعادة بياناتك',
              style: TextStyle(color: p.ink2, fontSize: 12)),
          onTap: () => _restoreDialog(),
        ),
        const Divider(),
        ListTile(
          leading: Icon(Icons.nights_stay_outlined, color: p.gold),
          title: Text('الصوم المستحب', style: TextStyle(color: p.ink)),
          subtitle: Text('تذكير بعاشوراء وعرفة والأيام البيض وغيرها',
              style: TextStyle(color: p.ink2, fontSize: 12)),
          trailing: Icon(Icons.arrow_back_ios, size: 14, color: p.ink2),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const FastingSettingsScreen())),
        ),
        if (appState.tab != 3) ...[
        const Divider(),
        SwitchListTile(
          secondary: Icon(Icons.center_focus_strong, color: p.gold),
          title: Text('وضع التركيز', style: TextStyle(color: p.ink)),
          subtitle: Text('يخفي الأزرار الثانوية ويُبقي النص والعداد فقط',
              style: TextStyle(color: p.ink2, fontSize: 12)),
          value: appState.focusMode,
          activeColor: p.gold,
          onChanged: (v) { appState.updateSettings(focus: v); setState(() {}); },
        ),
        SwitchListTile(
          secondary: Icon(Icons.lock_outline, color: p.gold),
          title: Text('قفل الترتيب', style: TextStyle(color: p.ink)),
          subtitle: Text('يمنع تغيير ترتيب الأذكار عن طريق الخطأ',
              style: TextStyle(color: p.ink2, fontSize: 12)),
          value: appState.orderLocked,
          activeColor: p.gold,
          onChanged: (v) { appState.updateSettings(lock: v); setState(() {}); },
        ),
        ListTile(
          leading: Icon(Icons.swap_vert, color: p.gold),
          title: Text('ترتيب الأذكار', style: TextStyle(color: p.ink)),
          subtitle: Text('اسحب وأفلت لإعادة الترتيب',
              style: TextStyle(color: p.ink2, fontSize: 12)),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const ReorderScreen())),
        ),
        ],
        ListTile(
          leading: Icon(Icons.bar_chart, color: p.gold),
          title: Text('الإحصائيات', style: TextStyle(color: p.ink)),
          subtitle: Text('أسبوعية وشهرية، مع متوسط الوقت',
              style: TextStyle(color: p.ink2, fontSize: 12)),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const StatsScreen())),
        ),
        const Divider(),
        // ── عن البرنامج ──────────────────────────────────────────
        Container(
          margin: const EdgeInsets.only(top: 8, bottom: 16),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: p.goldSoft.withOpacity(.5)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 20),
            child: Column(children: [
              Text('۩', style: TextStyle(fontSize: 32, color: p.goldSoft)),
              const SizedBox(height: 10),
              Text('أذكار الصباح والمساء والنوم',
                  style: TextStyle(fontFamily: 'Amiri', fontSize: 20,
                      fontWeight: FontWeight.bold, color: p.gold)),
              const SizedBox(height: 6),
              Text('V $_appVersion',
                  style: TextStyle(color: p.ink2, fontSize: 13,
                      letterSpacing: 1.2)),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  appState.replayOnboarding();
                  Navigator.of(context).popUntil((r) => r.isFirst);
                  Navigator.of(context).pushReplacement(
                      MaterialPageRoute(builder: (_) => const OnboardingScreen()));
                },
                icon: Icon(Icons.replay, size: 16, color: p.gold),
                label: Text('إعادة عرض المقدمة التعريفية',
                    style: TextStyle(color: p.gold, fontSize: 12)),
                style: OutlinedButton.styleFrom(
                    side: BorderSide(color: p.goldSoft)),
              ),
              const SizedBox(height: 16),
              Divider(color: p.track),
              const SizedBox(height: 12),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.person_outline, color: p.goldSoft, size: 18),
                const SizedBox(width: 8),
                Text('تصميم وبرمجة',
                    style: TextStyle(color: p.ink2, fontSize: 13)),
              ]),
              const SizedBox(height: 6),
              Text('حسن المساعيد',
                  style: TextStyle(fontFamily: 'Amiri', fontSize: 22,
                      fontWeight: FontWeight.bold, color: p.ink)),
              const SizedBox(height: 16),
              Divider(color: p.track),
              const SizedBox(height: 10),
              Text('جميع الأذكار من كتاب حصن المسلم',
                  style: TextStyle(color: p.ink2, fontSize: 12),
                  textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text('نسأل الله أن يتقبّل منا ومنكم صالح الأعمال',
                  style: TextStyle(fontFamily: 'Amiri', color: p.ink2, fontSize: 14),
                  textAlign: TextAlign.center),
            ]),
          ),
        ),
      ]),
    );
  }

  Future<void> _restoreDialog() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.card,
        title: Text('استعادة من نسخة احتياطية', style: TextStyle(color: p.gold)),
        content: TextField(
          controller: ctrl,
          maxLines: 5,
          style: TextStyle(color: p.ink, fontSize: 12),
          decoration: InputDecoration(
            hintText: 'ألصق النسخة الاحتياطية هنا...',
            hintStyle: TextStyle(color: p.ink2),
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false),
              child: Text('إلغاء', style: TextStyle(color: p.ink2))),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: p.gold),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('استعادة')),
        ],
      ),
    );
    if (ok != true) return;
    final success = appState.importBackup(ctrl.text);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(success
            ? 'تمت الاستعادة بنجاح ✓'
            : 'النسخة غير صالحة — تأكد من لصقها كاملة'),
      ));
      setState(() {});
    }
  }

  Widget _themePicker(String label, String selectedKey,
      void Function(String) onSelect, Palette p) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(color: p.ink2, fontSize: 13)),
        const SizedBox(height: 6),
        SizedBox(
          height: 62,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: Palette.all.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final t = Palette.all[i];
              final selected = t.key == selectedKey;
              return GestureDetector(
                onTap: () => onSelect(t.key),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 58, height: 58,
                  decoration: BoxDecoration(
                    color: t.bg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: selected ? t.gold : t.goldSoft.withOpacity(.4),
                        width: selected ? 2.5 : 1.2),
                    boxShadow: selected
                        ? [BoxShadow(color: t.gold.withOpacity(.35),
                            blurRadius: 8, spreadRadius: 1)]
                        : [],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(t.emoji, style: const TextStyle(fontSize: 20)),
                      const SizedBox(height: 2),
                      Text(t.label,
                          style: TextStyle(color: t.ink, fontSize: 10,
                              fontWeight: selected ? FontWeight.bold : FontWeight.normal)),
                      if (selected)
                        Icon(Icons.check_circle, color: t.gold, size: 11),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _timeRow(String label, String value, VoidCallback onTap,
      VoidCallback onNow) => ListTile(
    title: Text(label, style: TextStyle(color: p.ink)),
    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        icon: Icon(Icons.access_time_filled, color: p.ink2, size: 20),
        tooltip: 'اضبط على الوقت الحالي',
        onPressed: onNow,
      ),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
            border: Border.all(color: p.track),
            borderRadius: BorderRadius.circular(10)),
        child: GestureDetector(
          onTap: onTap,
          child: Text(value, style: TextStyle(
              color: p.gold, fontWeight: FontWeight.bold)),
        ),
      ),
    ]),
  );
}

// ===================== إعادة الترتيب (سحب وإفلات) =====================
class ReorderScreen extends StatefulWidget {
  const ReorderScreen({super.key});
  @override
  State<ReorderScreen> createState() => _ReorderScreenState();
}

class _ReorderScreenState extends State<ReorderScreen> {
  Palette get p => Palette.forSession(appState.tab);

  @override
  Widget build(BuildContext context) {
    final o = appState.visibleOrder;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.bg, foregroundColor: p.ink,
        title: Text('ترتيب أذكار ${appState.tab == 0 ? "الصباح" : (appState.tab == 1 ? "المساء" : "النوم")}',
            style: TextStyle(fontFamily: 'Amiri', color: p.gold, fontWeight: FontWeight.bold)),
        actions: [
          // قفل الترتيب
          IconButton(
            icon: Icon(
              appState.orderLocked ? Icons.lock : Icons.lock_open,
              color: appState.orderLocked ? p.gold : p.ink2),
            tooltip: appState.orderLocked ? 'فتح القفل' : 'قفل الترتيب',
            onPressed: () {
              appState.updateSettings(lock: !appState.orderLocked);
              setState(() {});
            },
          ),
          TextButton(
            onPressed: () { if (!appState.orderLocked) { appState.resetOrder(); setState(() {}); } },
            child: Text('ترتيب افتراضي', style: TextStyle(color: appState.orderLocked ? p.ink2.withOpacity(.4) : p.ink2, fontSize: 13)),
          ),
          TextButton(
            onPressed: () => showDialog(context: context,
              builder: (ctx) => Directionality(textDirection: TextDirection.rtl,
                child: AlertDialog(
                  backgroundColor: p.card,
                  title: Text('استعادة كل الأذكار', style: TextStyle(color: p.gold)),
                  content: Text('سيُستعاد جميع الأذكار المحذوفة وتُحذف المخصصة وتُعاد للترتيب الأصلي.',
                      style: TextStyle(color: p.ink2)),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx),
                        child: Text('إلغاء', style: TextStyle(color: p.ink2))),
                    FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: p.gold),
                        onPressed: () {
                          Navigator.pop(ctx); appState.restoreSession();
                          Navigator.pop(context);
                        },
                        child: const Text('استعادة')),
                  ],
                ))),
            child: Text('استعادة', style: TextStyle(color: Colors.redAccent, fontSize: 13)),
          ),
        ],
      ),
      body: Column(children: [
        if (appState.orderLocked)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
            color: p.gold.withOpacity(.12),
            child: Row(children: [
              Icon(Icons.lock, color: p.gold, size: 16),
              const SizedBox(width: 8),
              Text('الترتيب مقفول — اضغط 🔓 في الأعلى لتعديله',
                  style: TextStyle(color: p.gold, fontSize: 13)),
            ]),
          ),
        Expanded(child: ReorderableListView.builder(
        itemCount: appState.visibleOrder.length,
        buildDefaultDragHandles: !appState.orderLocked,
        onReorder: (a, b) { if (!appState.orderLocked) { appState.reorder(a, b); setState(() {}); } },
        itemBuilder: (context, pos) {
          final idx = appState.visibleOrder[pos];
          final d = appState.dhikrAt(idx);
          final snippet = d.name ??
              d.text.replaceAll('\n', ' ');
          return ListTile(
            key: ValueKey(idx),
            tileColor: p.card,
            leading: Text('${pos + 1}', style: TextStyle(
                color: p.gold, fontWeight: FontWeight.bold)),
            title: Text(snippet, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: 'Amiri', color: p.ink, fontSize: 17)),
            subtitle: Text(countLabel(d.count),
                style: TextStyle(color: p.gold, fontSize: 11)),
            trailing: Icon(Icons.drag_handle, color: p.ink2),
          );
        },
      )),
      ]),
    );
  }
}

// ===================== الإحصائيات =====================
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

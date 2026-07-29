import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import '../services/backup_service.dart';
import '../services/hijri_sync.dart';
import '../services/notifications.dart';
import '../services/startup_sync.dart' show refreshPrayerCache, pendingUpdate;
import '../services/update_check.dart';
import '../state/app_state.dart';
import '../theme/palette.dart';
import '../utils/hijri.dart';
import 'fasting_settings_screen.dart';
import 'onboarding_screen.dart';
import 'reorder_screen.dart';
import 'stats_screen.dart';
import '../widgets/update_dialog.dart';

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
  bool _updateChecking = false;
  String? _updateMsg;

  /// فحص يدوي: يتجاوز حدّ المرة اليومية وأي إصدار سبق تخطّيه
  Future<void> _checkUpdateNow() async {
    setState(() { _updateChecking = true; _updateMsg = null; });
    UpdateInfo? info;
    try {
      info = await pendingUpdate(force: true);
    } catch (_) {
      info = null;
    }
    if (!mounted) return;
    setState(() => _updateChecking = false);
    if (info == null) {
      setState(() => _updateMsg = 'أنت على أحدث إصدار ✓');
      return;
    }
    await showUpdateDialog(context, p, info);
    if (mounted) setState(() => _updateMsg = null);
  }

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
      appState.markBackupShared();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('تعذّر إنشاء الملف: $e')));
      }
    }
  }

  /// النسخ التلقائية على الجهاز لا تنجو من إلغاء التثبيت — نُذكّر بالنسخة
  /// الدائمة إن لم يُشارك المستخدم واحدة منذ مدة
  String? _permanentBackupWarning() {
    final age = appState.sharedBackupAgeDays;
    if (age == null) {
      return 'النسخ التلقائية تُحذف مع إلغاء تثبيت التطبيق. استخدم «مشاركة '
          'نسخة احتياطية» مرة واحدة على الأقل لحفظ نسخة دائمة خارج الجهاز.';
    }
    if (age >= 30) {
      return 'آخر نسخة دائمة حفظتها كانت قبل $age يوماً — يُستحسن تحديثها.';
    }
    return null;
  }

  String _formatBackupDate(DateTime d) =>
      '${formatWeekday(d)} ${d.day}/${d.month} — '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Future<void> _showAutoBackups() async {
    final backups = await BackupService.list();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.card,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: p.goldSoft)),
          title: Text('النسخ المحفوظة',
              style: TextStyle(color: p.gold, fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: double.maxFinite,
            child: backups.isEmpty
                ? Text(
                    'لا توجد نسخ بعد — تُنشأ أول نسخة تلقائياً عند فتح التطبيق.',
                    style: TextStyle(color: p.ink2, fontSize: 13, height: 1.6))
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: backups.length,
                    separatorBuilder: (_, __) => Divider(color: p.track, height: 1),
                    itemBuilder: (_, i) {
                      final b = backups[i];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(_formatBackupDate(b.savedAt),
                            style: TextStyle(color: p.ink, fontSize: 13)),
                        subtitle: Text('${(b.bytes / 1024).toStringAsFixed(1)} ك.ب'
                            '${i == 0 ? "  •  الأحدث" : ""}',
                            style: TextStyle(color: p.ink2, fontSize: 11)),
                        trailing: TextButton(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _confirmRestoreFile(b);
                          },
                          child: Text('استعادة',
                              style: TextStyle(color: p.gold, fontSize: 12)),
                        ),
                      );
                    },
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

  /// الاستعادة تكتب فوق كل التقدّم الحالي — تأكيد صريح قبلها
  Future<void> _confirmRestoreFile(BackupFile backup) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.card,
          title: Text('تأكيد الاستعادة',
              style: TextStyle(color: p.ink, fontWeight: FontWeight.bold)),
          content: Text(
            'سيُستبدل تقدّمك الحالي بالكامل ببيانات نسخة '
            '${_formatBackupDate(backup.savedAt)}.\n\nلا يمكن التراجع عن هذا.',
            style: TextStyle(color: p.ink2, fontSize: 13, height: 1.7),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text('إلغاء', style: TextStyle(color: p.ink2))),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('استعادة')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final success = await BackupService.restore(backup.file);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(success
          ? 'تمت الاستعادة بنجاح ✓'
          : 'تعذّرت الاستعادة — الملف تالف أو غير مكتمل'),
    ));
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
        SwitchListTile(
          secondary: Icon(Icons.backup_outlined, color: p.gold),
          value: appState.autoBackupEnabled,
          onChanged: (v) => setState(() => appState.setAutoBackupEnabled(v)),
          activeColor: p.gold,
          title: Text('نسخ احتياطي تلقائي', style: TextStyle(color: p.ink)),
          subtitle: Text(
              'لقطة يومية تُحفظ على الجهاز — يُحتفظ بآخر ${BackupService.keepCount} نسخ',
              style: TextStyle(color: p.ink2, fontSize: 12)),
        ),
        if (appState.autoBackupEnabled)
          ListTile(
            leading: Icon(Icons.history, color: p.gold),
            title: Text('النسخ المحفوظة على الجهاز',
                style: TextStyle(color: p.ink)),
            subtitle: Text('استعرضها واسترجع أيّها دون لصق نص',
                style: TextStyle(color: p.ink2, fontSize: 12)),
            trailing: Icon(Icons.arrow_back_ios, size: 14, color: p.ink2),
            onTap: _showAutoBackups,
          ),
        // النسخ التلقائية تُحذف مع إلغاء التثبيت — التذكير هنا ليس زينة
        if (_permanentBackupWarning() != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.info_outline, size: 15, color: p.gold),
              const SizedBox(width: 6),
              Expanded(
                child: Text(_permanentBackupWarning()!,
                    style: TextStyle(color: p.ink2, fontSize: 11, height: 1.5)),
              ),
            ]),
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
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _updateChecking ? null : _checkUpdateNow,
                icon: _updateChecking
                    ? SizedBox(width: 14, height: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: p.gold))
                    : Icon(Icons.system_update_alt, size: 16, color: p.gold),
                label: Text('التحقق من وجود تحديث',
                    style: TextStyle(color: p.gold, fontSize: 12)),
                style: OutlinedButton.styleFrom(
                    side: BorderSide(color: p.goldSoft)),
              ),
              if (_updateMsg != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_updateMsg!, textAlign: TextAlign.center,
                      style: TextStyle(color: p.ink2, fontSize: 11)),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: appState.updateCheckEnabled,
                onChanged: (v) => setState(() => appState.setUpdateCheckEnabled(v)),
                activeColor: p.gold,
                title: Text('فحص التحديثات تلقائياً',
                    style: TextStyle(color: p.ink, fontSize: 13)),
                subtitle: Text('مرة واحدة يومياً عند فتح التطبيق',
                    style: TextStyle(color: p.ink2, fontSize: 11)),
              ),
              const SizedBox(height: 6),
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

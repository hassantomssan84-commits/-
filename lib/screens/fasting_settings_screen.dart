import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../theme/palette.dart';
import '../services/fasting_reminders.dart';

class FastingSettingsScreen extends StatefulWidget {
  const FastingSettingsScreen({super.key});
  @override
  State<FastingSettingsScreen> createState() => _FastingSettingsScreenState();
}

class _FastingSettingsScreenState extends State<FastingSettingsScreen> {
  Palette get p => Palette.forSession(appState.tab);

  Future<void> _apply() async {
    await FastingReminderService.reschedule(appState);
  }

  Future<void> _pickOffset() async {
    final abs = appState.fastingOffsetMinutes.abs();
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: abs ~/ 60, minute: abs % 60),
      helpText: 'مدة التذكير قبل/بعد صلاة العشاء',
    );
    if (t == null) return;
    final before = appState.fastingOffsetMinutes < 0;
    final minutes = t.hour * 60 + t.minute;
    appState.setFastingSettings(offsetMinutes: before ? -minutes : minutes);
    await _apply();
    setState(() {});
  }

  Widget _checkboxTile(String label, bool value, ValueChanged<bool?> onChanged) {
    return CheckboxListTile(
      value: value,
      onChanged: (v) async { onChanged(v); await _apply(); setState(() {}); },
      activeColor: p.gold,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(label, style: TextStyle(color: p.ink, fontSize: 14.5)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final offsetMin = appState.fastingOffsetMinutes;
    final hh = (offsetMin.abs() ~/ 60).toString().padLeft(2, '0');
    final mm = (offsetMin.abs() % 60).toString().padLeft(2, '0');
    final beforeAfterLabel = offsetMin < 0 ? 'قبل' : 'بعد';

    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.bg, foregroundColor: p.ink,
        title: Text('الصوم المستحب', style: TextStyle(fontFamily: 'Amiri',
            color: p.gold, fontWeight: FontWeight.bold)),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SwitchListTile(
          secondary: Icon(Icons.nights_stay_outlined, color: p.gold),
          title: Text('التذكير بالصيام', style: TextStyle(color: p.ink, fontWeight: FontWeight.bold)),
          subtitle: Text('تنبيه مسائي بالمناسبات الآتية أدناه، مبني على تقويمك الهجري',
              style: TextStyle(color: p.ink2, fontSize: 12)),
          value: appState.fastingEnabled,
          activeColor: p.gold,
          onChanged: (v) async {
            appState.setFastingSettings(enabled: v);
            await _apply();
            setState(() {});
          },
        ),
        if (appState.fastingEnabled) ...[
          const Divider(),
          ListTile(
            leading: Icon(Icons.access_time, color: p.gold),
            title: Text('وقت التذكير قبل أو بعد صلاة العشاء', style: TextStyle(color: p.ink, fontSize: 13.5)),
            subtitle: Text('يُرسَل مساء اليوم السابق ليوم الصيام',
                style: TextStyle(color: p.ink2, fontSize: 11.5)),
            trailing: Text('$beforeAfterLabel  $hh:$mm',
                style: TextStyle(color: p.gold, fontWeight: FontWeight.bold, fontSize: 15)),
            onTap: _pickOffset,
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text('حدد الأيام', style: TextStyle(
                color: p.ink2, fontWeight: FontWeight.bold, fontSize: 12)),
          ),
          _checkboxTile('يوم عاشوراء', appState.fastAshura,
              (v) => appState.setFastingSettings(ashura: v)),
          _checkboxTile('يوم عرفة', appState.fastArafah,
              (v) => appState.setFastingSettings(arafah: v)),
          _checkboxTile('ست أيام من شوال', appState.fastShawwalSix,
              (v) => appState.setFastingSettings(shawwalSix: v)),
          _checkboxTile('الأيام العشرة الأولى من شهر ذي الحجة', appState.fastDhulHijjahTen,
              (v) => appState.setFastingSettings(dhulHijjahTen: v)),
          _checkboxTile('الثالث عشر من كل شهر هجري', appState.fastAyyam13,
              (v) => appState.setFastingSettings(ayyam13: v)),
          _checkboxTile('الرابع عشر من كل شهر هجري', appState.fastAyyam14,
              (v) => appState.setFastingSettings(ayyam14: v)),
          _checkboxTile('الخامس عشر من كل شهر هجري', appState.fastAyyam15,
              (v) => appState.setFastingSettings(ayyam15: v)),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'ملاحظة: تُستثنى أيام التشريق (١١-١٣ ذي الحجة) من أيام البيض تلقائياً '
              'لأن صيامها منهيّ عنه شرعاً. التواريخ محسوبة فلكياً وقد تختلف يوماً عن '
              'رؤية الهلال الفعلية — يمكن ضبط ذلك من إعدادات التاريخ الهجري.',
              style: TextStyle(color: p.ink2, fontSize: 11, height: 1.6),
            ),
          ),
        ],
      ]),
    );
  }
}

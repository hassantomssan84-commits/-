import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/update_check.dart';
import '../state/app_state.dart';
import '../theme/palette.dart';

/// نافذة «يتوفّر تحديث» — تفتح صفحة الإصدار على GitHub لتنزيل الـ APK،
/// لأن التطبيق يُوزَّع خارج المتاجر فلا تحديث تلقائي له.
Future<void> showUpdateDialog(
    BuildContext context, Palette p, UpdateInfo info) async {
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
          Icon(Icons.system_update_alt, color: p.gold, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text('يتوفّر تحديث',
                style: TextStyle(
                    fontFamily: 'Amiri',
                    color: p.gold,
                    fontWeight: FontWeight.bold,
                    fontSize: 18)),
          ),
        ]),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('الإصدار ${info.version}',
                  style: TextStyle(
                      color: p.gold, fontWeight: FontWeight.bold, fontSize: 15)),
              const SizedBox(height: 10),
              if (info.notes.isNotEmpty)
                Text(info.notes,
                    style: TextStyle(color: p.ink, fontSize: 14, height: 1.7))
              else
                Text('صدر إصدار أحدث من التطبيق.',
                    style: TextStyle(color: p.ink, fontSize: 14, height: 1.7)),
              const SizedBox(height: 12),
              Text(
                'سيُفتح موقع GitHub لتنزيل ملف APK وتثبيته يدوياً فوق النسخة '
                'الحالية — لن تفقد تقدّمك ولا سلسلتك.',
                style: TextStyle(color: p.ink2, fontSize: 12, height: 1.6),
              ),
            ],
          ),
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton(
            onPressed: () {
              appState.skipUpdateVersion(info.version);
              Navigator.pop(ctx);
            },
            child: Text('تخطَّ هذا الإصدار',
                style: TextStyle(color: p.ink2, fontSize: 12)),
          ),
          Row(mainAxisSize: MainAxisSize.min, children: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('لاحقاً', style: TextStyle(color: p.ink2)),
            ),
            const SizedBox(width: 4),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: p.gold),
              onPressed: () async {
                Navigator.pop(ctx);
                try {
                  await launchUrl(Uri.parse(info.url),
                      mode: LaunchMode.externalApplication);
                } catch (_) {
                  // تعذّر فتح المتصفح — لا شيء نفعله، والرابط معروض في الإعدادات
                }
              },
              child: const Text('تنزيل'),
            ),
          ]),
        ],
      ),
    ),
  );
}

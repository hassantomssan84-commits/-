import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../main.dart' show Palette;

/// يعرض معاينة لبطاقة دعاء مصمَّمة، ويشاركها كصورة (بدل نص عادي) عند الضغط
Future<void> shareDuaCard(
  BuildContext context,
  Palette p, {
  required String icon,
  required String title,
  required String text,
  required String source,
}) async {
  final cardKey = GlobalKey();
  bool sharing = false;

  await showDialog(
    context: context,
    barrierColor: Colors.black.withOpacity(.6),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            RepaintBoundary(
              key: cardKey,
              child: _DuaCardDesign(p: p, icon: icon, title: title, text: text, source: source),
            ),
            const SizedBox(height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('إغلاق', style: TextStyle(color: Colors.white.withOpacity(.8))),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: p.gold),
                icon: sharing
                    ? const SizedBox(width: 16, height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.ios_share, size: 18),
                label: Text(sharing ? 'جارٍ التحضير...' : 'مشاركة كبطاقة'),
                onPressed: sharing ? null : () async {
                  setState(() => sharing = true);
                  try {
                    final boundary = cardKey.currentContext!.findRenderObject()
                        as RenderRepaintBoundary;
                    final image = await boundary.toImage(pixelRatio: 3.0);
                    final byteData =
                        await image.toByteData(format: ui.ImageByteFormat.png);
                    final bytes = byteData!.buffer.asUint8List();
                    final dir = await getTemporaryDirectory();
                    final file = File(
                        '${dir.path}/dua_card_${DateTime.now().millisecondsSinceEpoch}.png');
                    await file.writeAsBytes(bytes);
                    if (ctx.mounted) Navigator.pop(ctx);
                    await Share.shareXFiles([XFile(file.path)],
                        text: '$title\n\n$text\n\n﹝$source﹞\n\n'
                            '📱 حمّل تطبيق أذكار الصباح والمساء:\n'
                            'https://github.com/hassantomssan84-commits/Adhkar_application/releases/latest');
                  } catch (_) {
                    setState(() => sharing = false);
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(content: Text('تعذّر إنشاء البطاقة')),
                      );
                    }
                  }
                },
              ),
            ]),
          ]),
        ),
      ),
    ),
  );
}

class _DuaCardDesign extends StatelessWidget {
  final Palette p;
  final String icon, title, text, source;
  const _DuaCardDesign({
    required this.p, required this.icon, required this.title,
    required this.text, required this.source,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 320,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [p.bg, p.card],
          begin: Alignment.topCenter, end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.gold.withOpacity(.6), width: 1.4),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('📿', style: const TextStyle(fontSize: 13)),
          const SizedBox(width: 6),
          Text('أذكار', style: TextStyle(
              color: p.gold, fontFamily: 'Amiri', fontWeight: FontWeight.bold, fontSize: 13)),
        ]),
        const SizedBox(height: 14),
        Text(icon, style: const TextStyle(fontSize: 30)),
        const SizedBox(height: 10),
        Text(title, textAlign: TextAlign.center,
            style: TextStyle(color: p.gold, fontWeight: FontWeight.bold, fontSize: 15)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Container(height: 1, width: 60, color: p.gold.withOpacity(.4)),
        ),
        Text(text, textAlign: TextAlign.center,
            style: TextStyle(color: p.ink, fontFamily: 'Amiri', fontSize: 18, height: 1.8)),
        const SizedBox(height: 14),
        Text('﹝$source﹞', textAlign: TextAlign.center,
            style: TextStyle(color: p.ink2, fontSize: 11)),
        const SizedBox(height: 16),
        Container(
          height: 1,
          width: double.infinity,
          color: p.gold.withOpacity(.2),
        ),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: () async {
            const appUrl = 'https://github.com/hassantomssan84-commits/Adhkar_application/releases/latest';
            if (await canLaunchUrl(Uri.parse(appUrl))) {
              await launchUrl(Uri.parse(appUrl));
            }
          },
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('📱 ', style: const TextStyle(fontSize: 14)),
              Text('حمّل التطبيق',
                  style: TextStyle(
                      color: p.gold,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      decoration: TextDecoration.underline)),
            ],
          ),
        ),
      ]),
    );
  }
}

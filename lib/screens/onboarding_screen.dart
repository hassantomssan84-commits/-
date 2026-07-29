import 'package:flutter/material.dart';
import '../main.dart' show HomeScreen;
import '../state/app_state.dart';
import '../theme/palette.dart';

class _Slide {
  final IconData icon;
  final String title;
  final String body;
  final List<_Point>? points;
  const _Slide(this.icon, this.title, this.body, [this.points]);
}

class _Point {
  final IconData icon;
  final String label;
  const _Point(this.icon, this.label);
}

const _slides = [
  _Slide(
    Icons.menu_book_rounded,
    'مرحباً بك في أذكار الصباح والمساء',
    'تطبيق بسيط لمتابعة أذكارك اليومية: الصباح، المساء، النوم، وأدعية المناسبات من حصن المسلم.\n\nجولة سريعة قبل أن تبدأ — تظهر مرة واحدة فقط.',
  ),
  _Slide(
    Icons.tab_rounded,
    'الجلسات الأربع',
    'تنتقل بين الجلسات من الأعلى:',
    [
      _Point(Icons.wb_sunny, 'الصباح — بعد الفجر'),
      _Point(Icons.nightlight_round, 'المساء — بعد العصر'),
      _Point(Icons.bed, 'النوم — قبل النوم'),
      _Point(Icons.menu_book, 'حصن المسلم — مكتبة مرجعية لأدعية المناسبات، بدون عدّاد'),
    ],
  ),
  _Slide(
    Icons.touch_app_rounded,
    'بطاقة الذكر',
    'اضغط على البطاقة لزيادة العداد. عند اكتمال الذكر ينتقل تلقائياً للذكر التالي مع اهتزاز خفيف.\n\nاسحب يمين أو يسار للتنقل اليدوي بين الأذكار.',
    [
      _Point(Icons.auto_awesome, 'فضل الذكر والحديث الوارد فيه'),
      _Point(Icons.share_outlined, 'مشاركة نص الذكر'),
      _Point(Icons.delete_outline, 'حذف ذكر من القائمة (يمكن استعادته)'),
    ],
  ),
  _Slide(
    Icons.workspace_premium,
    'التقدم والإحصائيات',
    'الحلقة العلوية تعرض نسبة إنجاز الجلسة الحالية، وشجرة 🌱 تكبر تدريجياً مع عدد أيامك المتتالية.',
    [
      _Point(Icons.visibility, 'وضع التركيز — يخفي كل شيء عدا النص والعداد'),
      _Point(Icons.bar_chart, 'الإحصائيات — من الإعدادات، رسم بياني لآخر 30 يوماً'),
    ],
  ),
  _Slide(
    Icons.settings,
    'الإعدادات ⚙️',
    'من أيقونة الترس في الأعلى تصل إلى:',
    [
      _Point(Icons.palette_outlined, 'تغيير ثيم كل جلسة على حدة'),
      _Point(Icons.notifications_active_outlined, 'تفعيل تذكير يومي بوقت كل جلسة'),
      _Point(Icons.swap_vert, 'إعادة ترتيب الأذكار أو قفل الترتيب'),
      _Point(Icons.add_circle_outline, 'إضافة ذكر مخصّص أو إعادة ضبط العداد'),
    ],
  ),
];

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _page = PageController();
  int _idx = 0;

  void _finish() {
    appState.completeOnboarding();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.dawn;
    final last = _idx == _slides.length - 1;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: TextButton(
                onPressed: _finish,
                child: Text('تخطي', style: TextStyle(color: p.ink2)),
              ),
            ),
          ),
          Expanded(
            child: PageView.builder(
              controller: _page,
              itemCount: _slides.length,
              onPageChanged: (i) => setState(() => _idx = i),
              itemBuilder: (context, i) => _slideView(p, _slides[i]),
            ),
          ),
          // نقاط الصفحات
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_slides.length, (i) => Container(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: i == _idx ? 22 : 8, height: 8,
                decoration: BoxDecoration(
                  color: i == _idx ? p.gold : p.track,
                  borderRadius: BorderRadius.circular(4),
                ),
              )),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: p.gold,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: last
                    ? _finish
                    : () => _page.nextPage(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOut),
                child: Text(last ? 'ابدأ الآن' : 'التالي',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _slideView(Palette p, _Slide s) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 10),
      child: Column(children: [
        const SizedBox(height: 10),
        Container(
          width: 96, height: 96,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: p.goldSoft.withOpacity(.25),
          ),
          child: Icon(s.icon, size: 48, color: p.gold),
        ),
        const SizedBox(height: 24),
        Text(s.title,
            textAlign: TextAlign.center,
            style: TextStyle(fontFamily: 'Amiri', fontSize: 22,
                fontWeight: FontWeight.bold, color: p.ink)),
        const SizedBox(height: 12),
        Text(s.body,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: p.ink2, height: 1.6)),
        if (s.points != null) ...[
          const SizedBox(height: 20),
          ...s.points!.map((pt) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: p.card,
                  shape: BoxShape.circle,
                  border: Border.all(color: p.track),
                ),
                child: Icon(pt.icon, size: 18, color: p.gold),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(pt.label,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 13.5, color: p.ink)),
              ),
            ]),
          )),
        ],
      ]),
    );
  }
}

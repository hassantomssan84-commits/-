# CLAUDE.md

تطبيق أندرويد عربي (Flutter/Dart) لأذكار الصباح والمساء والنوم، مع مكتبة حصن
المسلم، أوقات الصلاة، التقويم الهجري، وتذكيرات الصيام المستحب. واجهة عربية RTL
بالكامل، أندرويد فقط.

**الإصدار = `pubspec.yaml` وحده.** لا تثق باسم المجلد (`adhkar_app_v3_7_4`) ولا
بملف `Adhkar_App_Summary.md` في المجلد الأب — كلاهما قديم.

## القيد المعماري الأهم

مجلد `android/` **مُولَّد بالكامل ويُحذف في كل بناء**. لا تعدّل أي ملف داخله —
سيضيع التعديل. كل تعديل أندرويد يجب أن يذهب إلى واحد من هذه الثلاثة:

| الوجهة | لماذا |
|---|---|
| `setup/fix.ps1` | تعديلات gradle/SDK محلياً بعد `flutter create` |
| `setup/AndroidManifest.xml` | المانيفست الكامل — يُنسخ فوق المُولَّد |
| `setup/widget/` | مصادر ودجت الشاشة الرئيسية (Kotlin + XML) — تُنسخ عند البناء |
| `codemagic.yaml` | نسخة CI من نفس التعديلات (سكربت Python) |

⚠️ `fix.ps1` و`codemagic.yaml` يطبّقان نفس التعديلات بلغتين مختلفتين. **أي تغيير
في أحدهما يجب أن يُنسخ إلى الآخر**، وإلا اختلف بناء CI عن البناء المحلي.

ما يطبّقانه حالياً: `minSdk 23`، `compileSdk 36` (للتطبيق **ولكل** الـ plugins عبر
`subprojects` في `android/build.gradle.kts`)، تفعيل core library desugaring،
وتعطيل R8/minify (بدونه ينهار التطبيق بـ "Missing type parameter" لأن R8 يحذف
معلومات الأنواع التي تحتاجها Gson داخل `flutter_local_notifications`).

## الأوامر

Flutter **ليس على PATH**. المسار: `C:\Users\User\flutter\bin`.

```powershell
$env:PATH = "C:\Users\User\flutter\bin;$env:PATH"
```

اختبار (سريع، لا يحتاج مجلد android):

```powershell
flutter test
```

بناء إصدار كامل — بالترتيب:

```powershell
flutter create . --platforms=android --org com.hassan
Set-ExecutionPolicy -Scope Process Bypass
.\setup\fix.ps1
.\setup\release.ps1
```

`fix.ps1` يشغّل `flutter pub get` وتوليد الأيقونة وشاشة البدء تلقائياً.

`release.ps1` يبني ثم ينسخ الناتج إلى **`release/Adhkar-v<الإصدار>.apk`**، والاسم
يُشتقّ من `pubspec.yaml` وحده. هذا هو المكان المعتمد لكل النسخ الجاهزة للنشر —
لا تنشر من `build/` مباشرة، فاسم الملف هناك `app-release.apk` بلا رقم إصدار،
وقد يحمل إصداراً قديماً إن بُني قبل رفع الرقم. `codemagic.yaml` يفعل الشيء نفسه
في CI ويجمع مخرجاته من `release/`.

ملفات APK مستثناة من Git (٦٠ ميجابايت لكل نسخة) — مكانها GitHub Releases.

## قائمة إصدار جديد

1. رفع `version:` في `pubspec.yaml`
2. إضافة مفتاح بنفس الرقم (بدون build number) في `lib/data/changelog_data.dart`
3. `flutter test` — يوجد اختبار يفشل عمداً إذا نسيت الخطوة ٢
4. بناء ورفع APK على GitHub Releases

نافذة "ما الجديد" تطابق مفتاح `changelog` بإصدار pubspec **حرفياً**؛ عدم التطابق
يعني أن المستخدم لن يرى شيئاً بعد التحديث.

## معرّفات الإشعارات

نطاق واحد مشترك — التصادم يعني إشعاراً يمسح آخر. المرجع في
[notifications.dart:23](lib/services/notifications.dart#L23):

| ID | الاستخدام |
|---|---|
| 1 / 2 / 5 | أذكار الصباح / المساء / النوم |
| 3 / 4 | تذكير غير المكتمل (صباح / مساء) |
| 7 / 8 | التذكير الثاني (صباح / مساء) |
| 6 | حماية السلسلة |
| 99 | إشعار اختبار |
| 200–299 | تذكيرات الصيام (`FastingReminderService`) |

عند إضافة نوع إشعار جديد: خذ معرّفاً غير مستخدَم وحدّث الجدول أعلاه وسطر التوثيق
في `notifications.dart`.

## خريطة الكود

```
lib/
  main.dart              1270 سطر — main()، AdhkarApp، HomeScreen وعدّاداتها
  state/app_state.dart    960 سطر — كل الحالة والتخزين + الكائن العام appState
  theme/palette.dart              — الثيمات الاثنا عشر و Palette.forSession
  screens/
    settings_screen.dart 1020 سطر — الإعدادات
    stats_screen.dart             — الإحصائيات والمخططات والتقويم الهجري
    reorder_screen.dart           — ترتيب/استعادة الأذكار
    hisn_screen.dart              — مكتبة حصن المسلم
    fasting_settings_screen.dart  — تبديلات مناسبات الصيام
    onboarding_screen.dart
  services/
    startup_sync.dart             — مزامنات بدء التشغيل وجدولة كل التنبيهات
    notifications.dart            — كل الجدولة + التأجيل (snooze)
    fasting_reminders.dart        — مناسبات الصيام ← يعتمد على utils/hijri.dart
    prayer_times.dart             — Aladhan API (method=4 أم القرى) + تحليل الشهر
    hijri_sync.dart               — تاريخ هجري رسمي من الإنترنت + GPS
    update_check.dart             — فحص GitHub Releases ومقارنة الإصدارات
    backup_service.dart           — لقطات احتياطية يومية على الجهاز
    adhkar_audio.dart             — مشغّل تلاوة مفرد مشترك بين البطاقات
    widget_service.dart           — كتابة نصوص ودجت الشاشة الرئيسية
  tool/match_audio.dart           — أداة تطوير: مطابقة الأذكار بأصوات hisnmuslim
  utils/hijri.dart                — التحويل الفلكي (الخوارزمية الكويتية) والمناسبات
  utils/share_card.dart           — بطاقات PNG عبر RepaintBoundary
  utils/streak_tree.dart          — رمز الشجرة بحسب طول السلسلة
  data/                           — أذكار، حصن المسلم، سجل التحديثات
```

**لا تستورد `main.dart` من أي ملف آخر.** الحالة العامة في `state/app_state.dart`
والثيمات في `theme/palette.dart` — الاستثناء الوحيد المسموح هو
`onboarding_screen.dart` الذي يحتاج `HomeScreen` للانتقال إليها.

`main.dart` و`settings_screen.dart` ما زالا كبيرين — عند العمل فيهما استعمل بحثاً
موجَّهاً بدل قراءة الملف كاملاً. حوارات `_HomeScreenState` مرتبطة بحالة الشاشة
(`setState` و`_page` و`_reviewing`) فتقسيمها يحتاج تغطية اختبارات واجهة أولاً.

## أعراف المشروع

- **العربية لغة الواجهة والتعليقات.** كل نص يراه المستخدم عربي.
- **لا تُضف حزم بلا داعٍ.** كل حزمة جديدة قد ترفع متطلبات compileSdk وتكسر
  البناء. لهذا `prayer_times.dart` يستخدم `HttpClient` المدمج بدل `package:http`.
- **التخزين محلي فقط** عبر `shared_preferences` — لا خادم ولا حساب مستخدم.
- **دقة المحتوى الديني**: نصوص حصن المسلم مصدرها hisnmuslim.com. لا تُعدّل نص
  ذكر أو دعاء أو تخميناً في تخريجه.
- **خريطة التلاوة الصوتية** في آخر `data/adhkar_data.dart` رُوجعت يدوياً. الأذكار
  غير المغطّاة متروكة عمداً لعدم وجود مقابل دقيق. **لا تُضف معرّفاً بالتخمين** —
  تشغيل تلاوة لا تطابق النص المعروض أسوأ من غياب الصوت. استعمل
  `tool/match_audio.dart` ثم راجع النتيجة.
- **أولوية المناسبات في `currentOccasion` مقصودة**: العيدان وأيام التشريق تُفحص
  قبل أيام البيض حتى لا يُقترح صيام يوم يحرم صيامه. لا تُعِد ترتيب الشروط.
- الأصول الوحيدة الثابتة: `lib/`، `assets/`، `pubspec.yaml`، `setup/`، `test/`.

## الاختبارات

`test/hijri_test.dart` — منطق خالص فقط (لا widgets، لأن الشاشات تعتمد على plugins
لا تعمل في بيئة الاختبار): التحويل الهجري على مدى ٥٠ سنة، الضبط اليدوي، التنسيق
العربي، أولوية المناسبات، وسلامة سجل التحديثات.

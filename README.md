# أذكار الصباح والمساء والنوم — تطبيق أندرويد أصلي (APK)
# Adhkar App — Native Android (Flutter)

Complete Flutter project: tap counters, swipe navigation, auto-advance,
session timer, drag-and-drop reordering, weekly/monthly statistics, streaks,
and native notifications that fire **even when the app is closed** —
including the unfinished-adhkar reminder 90 minutes after each session time.

## 🎵 Notification sound from YOUR phone's sounds (the native advantage)
The app creates two Android notification channels (morning / evening).
To pick any sound from the phone's full sound list:
**App → Settings → "نغمة التنبيه" → opens Android notification settings →
tap the channel → Sound → choose any phone ringtone.**
This is exactly the feature a web app could not provide.

## Build the APK (Windows / Mac / Linux PC)

1. Install Flutter: https://docs.flutter.dev/get-started/install
   (includes Android SDK via Android Studio).
2. Unzip this project, open a terminal inside the `adhkar_app` folder.
3. Run these commands:

```
flutter create . --platforms=android --org com.hassan
flutter pub get
```

4. **Important:** copy `setup/AndroidManifest.xml` over
   `android/app/src/main/AndroidManifest.xml`
   (it adds notification permissions and the boot receiver, and sets the
   Arabic app name).

5. In `android/app/build.gradle` make sure:
   - `minSdkVersion 21` (or higher)
   - `compileSdkVersion 34` (or higher)

6. Build:

```
flutter build apk --release
```

Your APK appears at:
`build/app/outputs/flutter-apk/app-release.apk`
Send it by WhatsApp — family members just open it and tap Install
(they may need to allow "Install from unknown sources" once).

## No PC? Build in the cloud (free)
1. Create a free GitHub account and upload this folder as a repository.
2. Sign up at https://codemagic.io with that GitHub account (free tier).
3. Add the repository → select "Flutter App" → Start build →
   download the APK from the build artifacts.

## Testing on your phone first
With Flutter installed and the phone in developer mode (USB debugging):
```
flutter run --release
```

## Project layout
```
lib/
  main.dart                  التطبيق والشاشة الرئيسية (بطاقات + سحب + عدّاد + مؤقت)
  data/adhkar_data.dart      نصوص الأذكار وعدد المرات (صباح ٢٨ / مساء ٢٤)
  state/app_state.dart       الحالة والحفظ والإحصائيات والسلسلة اليومية
  services/notifications.dart  التنبيهات الأصلية (يومية + غير المكتملة)
  screens/settings_screen.dart الإعدادات + الترتيب بالسحب + الإحصائيات
setup/AndroidManifest.xml    انسخه فوق ملف المانيفست بعد flutter create
```

تقبّل الله طاعتكم 🤍

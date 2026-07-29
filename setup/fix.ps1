# fix.ps1 - run AFTER "flutter create ." to apply all required patches automatically
$ErrorActionPreference = "Stop"

# 1) Find the generated app gradle file (Kotlin or Groovy)
$kts = "android/app/build.gradle.kts"
$groovy = "android/app/build.gradle"
if (Test-Path $kts) { $gradle = $kts; $isKts = $true }
elseif (Test-Path $groovy) { $gradle = $groovy; $isKts = $false }
else { Write-Host "ERROR: gradle file not found. Run 'flutter create . --platforms=android' first."; exit 1 }

$c = Get-Content $gradle -Raw

# 2) minSdk 23 (required by the notifications plugin)
$c = $c -replace 'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 23'
$c = $c -replace 'minSdkVersion\s+flutter\.minSdkVersion', 'minSdkVersion 23'

# 3) compileSdk 35 (required by vibration package >= 2.0 which needs compileSdk >= 34)
$c = $c -replace 'compileSdk\s*=\s*flutter\.compileSdkVersion', 'compileSdk = 36'
$c = $c -replace 'compileSdkVersion\s+flutter\.compileSdkVersion', 'compileSdkVersion 36'
$c = $c -replace 'compileSdk\s*=\s*\d+', 'compileSdk = 36'
$c = $c -replace 'compileSdkVersion\s+\d+', 'compileSdkVersion 36'

# 4) Enable core library desugaring (required by flutter_local_notifications)
if ($c -notmatch 'oreLibraryDesugaring') {
    if ($isKts) {
        $c = $c -replace '(compileOptions\s*\{)', "`$1`n        isCoreLibraryDesugaringEnabled = true"
        $c += "`ndependencies {`n    coreLibraryDesugaring(`"com.android.tools:desugar_jdk_libs:2.1.4`")`n}`n"
    } else {
        $c = $c -replace '(compileOptions\s*\{)', "`$1`n        coreLibraryDesugaringEnabled true"
        $c += "`ndependencies {`n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'`n}`n"
    }
}

# 4b) تعطيل تصغير/تعتيم الكود (R8/ProGuard) في نسخة الإصدار
# السبب: R8 يحذف معلومات الأنواع العامة (generics) التي تحتاجها مكتبة Gson
# الداخلية في flutter_local_notifications لقراءة التنبيهات المحفوظة،
# فيتسبب بخطأ "Missing type parameter" في كل عملية جدولة/إلغاء تنبيه
# (مشكلة معروفة: github.com/MaikuB/flutter_local_notifications/issues/382 و 2573)
if ($isKts) {
    if ($c -notmatch 'isMinifyEnabled') {
        $c = $c -replace '(release\s*\{)', "`$1`n            isMinifyEnabled = false`n            isShrinkResources = false"
    } else {
        $c = $c -replace 'isMinifyEnabled\s*=\s*true', 'isMinifyEnabled = false'
        $c = $c -replace 'isShrinkResources\s*=\s*true', 'isShrinkResources = false'
    }
} else {
    if ($c -notmatch 'minifyEnabled') {
        $c = $c -replace '(release\s*\{)', "`$1`n            minifyEnabled false`n            shrinkResources false"
    } else {
        $c = $c -replace 'minifyEnabled\s+true', 'minifyEnabled false'
        $c = $c -replace 'shrinkResources\s+true', 'shrinkResources false'
    }
}

Set-Content $gradle $c -Encoding UTF8
Write-Host "Patched $gradle"

# 4c) Force compileSdk 36 on ALL plugin subprojects (geolocator/geocoding's
# AndroidX deps require it; checkReleaseAarMetadata fails otherwise).
# Reflection is used so the root script doesn't depend on AGP types.
$rootKts = "android/build.gradle.kts"
if (Test-Path $rootKts) {
    $r = Get-Content $rootKts -Raw
    if ($r -notmatch 'forceCompileSdk36') {
        $r += @'

// اجبار كل المكونات الاضافية (plugins) على البناء مقابل compileSdk 36
subprojects {
    val forceCompileSdk36 = {
        val android = extensions.findByName("android")
        if (android != null) {
            try {
                val current = android.javaClass.getMethod("getCompileSdkVersion").invoke(android) as? String
                val ver = current?.substringAfter("android-")?.toIntOrNull()
                if (ver == null || ver < 36) {
                    android.javaClass
                        .getMethod("compileSdkVersion", Int::class.javaPrimitiveType)
                        .invoke(android, 36)
                }
            } catch (e: Exception) {
                // بعض المكونات قد لا تملك امتداد android قياسيا - نتجاهلها بامان
            }
        }
    }
    if (state.executed) forceCompileSdk36() else afterEvaluate { forceCompileSdk36() }
}
'@
        Set-Content $rootKts $r -Encoding UTF8
        Write-Host "Patched $rootKts (subprojects compileSdk 36)"
    }
}

# 5) Copy the notification manifest
Copy-Item "setup/AndroidManifest.xml" "android/app/src/main/AndroidManifest.xml" -Force
Write-Host "Manifest copied"
Write-Host ""
Write-Host "Generating app icon and splash screen..."
flutter pub get
dart run flutter_launcher_icons
dart run flutter_native_splash:create
Write-Host ""
Write-Host "ALL PATCHES APPLIED - now run: flutter build apk --release"

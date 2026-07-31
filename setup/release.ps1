# release.ps1 - يبني نسخة الإصدار ويضعها في مجلد release باسم يحمل رقم الإصدار.
#
# الاستخدام (من جذر المشروع):
#   .\setup\release.ps1
#
# يفترض أن مجلد android/ مُجهَّز مسبقاً. إن كنت تبني من الصفر فشغّل أولاً:
#   flutter create . --platforms=android --org com.hassan
#   .\setup\fix.ps1
#
# ملاحظة للصيانة: رسائل الإخراج بالإنجليزية عمداً، كما في fix.ps1.
# Windows PowerShell 5.1 يقرأ ملفات .ps1 بترميز ANSI ما لم تبدأ بـ BOM، فالنص
# العربي داخل سلسلة مقتبسة يتلف ويكسر التحليل. العربية في التعليقات آمنة لأن
# السطر الجديد ينهيها.

$ErrorActionPreference = "Stop"

if (-not (Test-Path "pubspec.yaml")) {
    Write-Host "ERROR: run this from the project root (where pubspec.yaml is)."
    exit 1
}

# رقم الإصدار من pubspec وحده - لا يُكتب يدوياً في مكانين
$versionLine = Select-String -Path "pubspec.yaml" -Pattern '^version:\s*(.+)$' | Select-Object -First 1
if (-not $versionLine) {
    Write-Host "ERROR: could not read 'version:' from pubspec.yaml"
    exit 1
}
$full = $versionLine.Matches[0].Groups[1].Value.Trim()
$version = ($full -split '\+')[0]   # 3.11.0+34 -> 3.11.0
$build   = ($full -split '\+')[1]

Write-Host ""
Write-Host "Building release $version (build $build)..."
Write-Host ""

# flutter يكتب تحذيرات على stderr حتى عند النجاح، و ErrorActionPreference=Stop
# يحوّلها إلى خطأ قاتل. نُرخّيه هنا ونحكم على النجاح برمز الخروج وحده.
$prevEAP = $ErrorActionPreference
$ErrorActionPreference = "Continue"
flutter build apk --release
$buildExit = $LASTEXITCODE
$ErrorActionPreference = $prevEAP

if ($buildExit -ne 0) {
    Write-Host ""
    Write-Host "BUILD FAILED - nothing copied to release/"
    exit $buildExit
}

$src = "build/app/outputs/flutter-apk/app-release.apk"
if (-not (Test-Path $src)) {
    Write-Host "ERROR: $src not found even though the build succeeded."
    exit 1
}

New-Item -ItemType Directory -Force -Path "release" | Out-Null
$dest = "release/Adhkar-v$version.apk"

# لا نكتب فوق إصدار منشور دون قصد - رفعُ الإصدار في pubspec هو الطريق الصحيح
if (Test-Path $dest) {
    Write-Host ""
    Write-Host "WARNING: $dest already exists and will be overwritten."
    Write-Host "If this is a new release, bump 'version:' in pubspec.yaml first."
    Write-Host ""
}

Copy-Item $src $dest -Force

$mb = [math]::Round((Get-Item $dest).Length / 1MB, 1)
Write-Host ""
Write-Host "READY: $dest  ($mb MB)"
Write-Host "Upload it to GitHub Releases with tag v$version"
Write-Host ""

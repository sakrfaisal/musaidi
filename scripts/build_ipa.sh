#!/bin/bash
set -euo pipefail

musaidi_root="$(cd "$(dirname "$0")/.." && pwd)"
musaidi_build_dir="$musaidi_root/build/ios"

if ! xcodebuild -version >/dev/null 2>&1; then
    echo 'يلزم Xcode الكامل. بعد تثبيته استخدم:' >&2
    echo 'DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash scripts/build_ipa.sh' >&2
    exit 1
fi
if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
    echo 'افتح Xcode وأكمل اتفاقية Apple وتثبيت مكوّنات التشغيل الأول، ثم أعد المحاولة.' >&2
    exit 1
fi
if ! xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
    echo 'أضف منصة iOS من Xcode → Settings → Components ثم أعد المحاولة.' >&2
    exit 1
fi

python3 - "$musaidi_root/Musaidi/App/Config.swift" <<'PY'
from pathlib import Path
import re, sys
config_path = Path(sys.argv[1])
if not config_path.is_file():
    sys.exit('انسخ Musaidi/App/Config.swift.example إلى Config.swift وأضف مفتاحك أولًا.')
keys = re.findall(r'static let gemini(?:Backup)?APIKey\s*=\s*"([^"\n]*)"', config_path.read_text())
if not any(key.strip() and 'YOUR_' not in key for key in keys):
    sys.exit('أضف مفتاح Gemini في Config.swift قبل بناء نسختك الشخصية.')
PY

mkdir -p "$musaidi_build_dir"
xcodebuild \
    -project "$musaidi_root/Musaidi.xcodeproj" \
    -scheme Musaidi \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$musaidi_build_dir/DerivedData" \
    -jobs 1 \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' \
    build

musaidi_app="$musaidi_build_dir/DerivedData/Build/Products/Release-iphoneos/Musaidi.app"
test -f "$musaidi_app/Musaidi"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleSupportedPlatforms:0' "$musaidi_app/Info.plist")" = 'iPhoneOS'
case "$(/usr/bin/lipo -archs "$musaidi_app/Musaidi")" in
    *arm64*) ;;
    *) echo 'الناتج لا يحتوي نسخة arm64 لجهاز iPhone.' >&2; exit 1 ;;
esac

python3 - "$musaidi_app" <<'PY'
from pathlib import Path
import plistlib, sys
app = Path(sys.argv[1])
info = plistlib.loads((app / 'Info.plist').read_bytes())
name = info.get('CFBundleDisplayName', '')
if not name or not name.isascii():
    sys.exit('اسم الحزمة الأساسي يجب أن يكون ASCII لتوافق تسجيل App ID في SideStore.')
localized = plistlib.loads((app / 'ar.lproj/InfoPlist.strings').read_bytes())
if localized.get('CFBundleDisplayName') != 'مساعدي':
    sys.exit('الاسم العربي المعرّب غير موجود داخل التطبيق.')
extension = app / 'PlugIns/MusaidiAlarmWidget.appex'
if not (extension / 'MusaidiAlarmWidget').is_file():
    sys.exit('امتداد عرض الغفوة غير موجود داخل التطبيق.')
widget_info = plistlib.loads((extension / 'Info.plist').read_bytes())
if widget_info.get('NSExtension', {}).get('NSExtensionPointIdentifier') != 'com.apple.widgetkit-extension':
    sys.exit('امتداد المنبّه ليس امتداد WidgetKit صالحًا.')
if widget_info.get('CFBundleIdentifier') != info['CFBundleIdentifier'] + '.alarms':
    sys.exit('معرّف امتداد المنبّه لا يتبع معرّف التطبيق.')
for key in ['CFBundleShortVersionString', 'CFBundleVersion']:
    if widget_info.get(key) != info.get(key):
        sys.exit('رقم إصدار امتداد المنبّه لا يطابق التطبيق.')
if not info.get('NSAlarmKitUsageDescription') or info.get('NSSupportsLiveActivities') is not True:
    sys.exit('وصف إذن المنبّهات أو دعم Live Activities غير موجود.')
PY

musaidi_stage="$(mktemp -d "$musaidi_build_dir/package.XXXXXX")"
trap 'rm -rf "$musaidi_stage"' EXIT
mkdir "$musaidi_stage/Payload"
/usr/bin/ditto "$musaidi_app" "$musaidi_stage/Payload/Musaidi.app"
/usr/bin/ditto --norsrc -c -k --keepParent "$musaidi_stage/Payload" "$musaidi_stage/Musaidi-unsigned.ipa"
/usr/bin/unzip -tq "$musaidi_stage/Musaidi-unsigned.ipa"
mv "$musaidi_stage/Musaidi-unsigned.ipa" "$musaidi_build_dir/Musaidi-unsigned.ipa"
echo "ملف IPA غير الموقّع: $musaidi_build_dir/Musaidi-unsigned.ipa"
echo 'افتحه في Sideloadly لتوقيعه بحسابك وتثبيته على iPhone.'

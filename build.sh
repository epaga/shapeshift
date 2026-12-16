#!/bin/bash
# Builds ShapeShift.app and (re)launches it. --no-launch only builds.
# Needs Apple's Command Line Tools (xcode-select --install); Xcode only if they lack a usable SDK, see scripts/sdk.sh.
# The running app is replaced only after everything has compiled.
#
# Where the app goes: the folder named in .app-folder (the installer puts ~/Applications there), else build/.
# Your tools are kept in ~/ShapeShift/Tools, outside this folder; SHAPESHIFT_TOOLS picks another folder.
# SHAPESHIFT_BUNDLE_ID changes the bundle identifier; SHAPESHIFT_SIGN picks another signing identity, see scripts/sign.sh.
set -euo pipefail
cd "$(dirname "$0")"

HOME_DIR=$(pwd)
BUNDLE_ID=${SHAPESHIFT_BUNDLE_ID:-com.epaga.shapeshift}
APP_DIR=$(cat .app-folder 2>/dev/null || echo build)
APP_DIR=${APP_DIR/#\~/$HOME}
ARCH=$(uname -m)
TARGET=$ARCH-apple-macosx26.0
SDK=${SHAPESHIFT_SDK:-$(scripts/sdk.sh)}
SWIFTC=$(xcrun -f swiftc)
OBJ=build/obj
STAGE=build/stage/ShapeShift.app

if [[ $(sw_vers -productVersion | cut -d. -f1) -lt 26 ]]; then
  echo "ShapeShift needs macOS 26 or later." >&2; exit 1
fi

rm -rf build/stage
mkdir -p "$OBJ" "$APP_DIR" "$STAGE/Contents/MacOS" "$STAGE/Contents/Frameworks" "$STAGE/Contents/Resources/Kit"

# ShapeShiftKit, only when it or the compiler changed. It ships with a module interface,
# so tools still compile after a software update brings a newer Swift compiler.
STAMP=$({ "$SWIFTC" --version 2>/dev/null; echo "$SDK $TARGET"; cat Sources/ShapeShiftKit/*.swift; } | shasum -a 256 | cut -c1-16)
MODULE=$OBJ/ShapeShiftKit.swiftmodule
if [[ "$(cat "$OBJ/stamp" 2>/dev/null || true)" != "$STAMP" ]]; then
  rm -rf "$OBJ/stamp" "$MODULE"
  mkdir -p "$MODULE"
  "$SWIFTC" -O -sdk "$SDK" -target "$TARGET" -swift-version 5 -parse-as-library \
    -enable-upcoming-feature BareSlashRegexLiterals -enable-library-evolution \
    -emit-library -emit-module -module-name ShapeShiftKit \
    -emit-module-path "$MODULE/$ARCH-apple-macos.swiftmodule" \
    -emit-module-interface-path "$MODULE/$ARCH-apple-macos.swiftinterface" \
    -Xlinker -install_name -Xlinker @rpath/libShapeShiftKit.dylib \
    Sources/ShapeShiftKit/*.swift -o "$OBJ/libShapeShiftKit.dylib"
  echo "$STAMP" > "$OBJ/stamp"
fi
cp "$OBJ/libShapeShiftKit.dylib" "$STAGE/Contents/Frameworks/"
cp -R "$MODULE" "$STAGE/Contents/Resources/Kit/"
cp "$OBJ/stamp" "$STAGE/Contents/Resources/Kit/"

"$SWIFTC" -O -wmo -sdk "$SDK" -target "$TARGET" -swift-version 5 -default-isolation MainActor \
  -enable-upcoming-feature BareSlashRegexLiterals -parse-as-library -module-name ShapeShift \
  -I "$OBJ" -L "$OBJ" -lShapeShiftKit -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  Sources/ShapeShift/*.swift -o "$STAGE/Contents/MacOS/ShapeShift"

if [[ ! -f "$OBJ/AppIcon.icns" || scripts/icon.swift -nt "$OBJ/AppIcon.icns" ]]; then
  swift scripts/icon.swift "$OBJ/AppIcon.iconset"
  iconutil -c icns "$OBJ/AppIcon.iconset" -o "$OBJ/AppIcon.icns"
fi
cp "$OBJ/AppIcon.icns" "$STAGE/Contents/Resources/"

# Tools run inside the app, so macOS looks here for the reason it shows when a tool first asks for something private.
# Without a reason it refuses, or ends the app. HomeKit, Siri and Health are missing: they need a paid Apple entitlement.
PRIVACY=$(while read -r KEY REASON; do
  echo "<key>NS${KEY}UsageDescription</key><string>One of your ShapeShift tools wants to $REASON.</string>"
done <<'KEYS'
Camera use the camera
Microphone use the microphone
AudioCapture record the sound your Mac plays
SpeechRecognition turn speech into text
Location know where you are
LocationWhenInUse know where you are
LocationAlways know where you are
LocationAlwaysAndWhenInUse know where you are
Contacts see and change your contacts
Calendars see and change your calendars
CalendarsFullAccess see and change your calendars
CalendarsWriteOnlyAccess add events to your calendar
Reminders see and change your reminders
RemindersFullAccess see and change your reminders
PhotoLibrary see and change your photos
PhotoLibraryAdd add to your photos
AppleMusic use Apple Music and your media library
BluetoothAlways use Bluetooth
BluetoothPeripheral use Bluetooth
LocalNetwork find and talk to devices on your network
AppleEvents control other apps
SystemAdministration change system settings
DesktopFolder use files on your Desktop
DocumentsFolder use files in your Documents folder
DownloadsFolder use files in your Downloads folder
NetworkVolumes use files on a network drive
RemovableVolumes use files on an external drive
FileProviderDomain use files in your cloud storage
FileProviderPresence see when you use files in your cloud storage
AppData use data from other apps
AppBundles update or delete other apps
Motion use motion data, for example from your AirPods
FaceID confirm that it is you
KEYS
)

cat > "$STAGE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundleName</key><string>ShapeShift</string>
<key>CFBundleExecutable</key><string>ShapeShift</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSSupportsAutomaticTermination</key><false/>
$PRIVACY
<key>ShapeShiftHome</key><string>$HOME_DIR</string>
<key>ShapeShiftTools</key><string>${SHAPESHIFT_TOOLS:-}</string>
</dict></plist>
PLIST
scripts/sign.sh "$STAGE"

rm -rf build/previous && mkdir -p build/previous
if [[ -d "$APP_DIR/ShapeShift.app" ]]; then mv "$APP_DIR/ShapeShift.app" build/previous/; fi
mv "$STAGE" "$APP_DIR/ShapeShift.app"
rm -rf build/stage

if [[ "${1:-}" != "--no-launch" ]]; then
  EXE="$APP_DIR/ShapeShift.app/Contents/MacOS/ShapeShift"
  pkill -f "$EXE" 2>/dev/null || true
  for _ in {1..40}; do pgrep -f "$EXE" >/dev/null || break; sleep 0.05; done
  open "$APP_DIR/ShapeShift.app"
fi

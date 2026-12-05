#!/bin/sh
# Installs the app so that Android Auto shows it in a real car (not only on the DHU).
#
# Android Auto's app check (log tag CAR.VALIDATOR) does not let a sideloaded Car App Library app
# through in a car, even with "Unknown sources" on; the DHU skips the check. It does accept an app
# whose install record says: initiated by the system package installer, installed by the Play Store.
# `adb install` (even with -i com.android.vending) records the shell as initiator, so the app is
# denied. This script hands the APK to the system package installer with the Play Store named as
# installer, the way KingInstaller does. App data is kept. Every update must be installed this way.
#
# Usage: scripts/install-for-car.sh [path/to/app.apk]   (default: newest giuliaAA debug APK)
set -eu
PKG=org.obd.graphs.my.giulia.aa
APK=${1:-$(ls -t app/build/outputs/apk/giuliaAA/debug/*.apk | head -1)}
REMOTE=/storage/emulated/0/Download/install-for-car.apk

echo "Installing $APK"
adb push "$APK" "$REMOTE" >/dev/null
adb shell content call --uri content://media/external/file --method scan_file --arg "$REMOTE" >/dev/null
ID=$(adb shell content query --uri content://media/external/file --projection _id \
    --where "_data=\\'$REMOTE\\'" | sed -n 's/.*_id=\([0-9]*\).*/\1/p' | head -1)
[ -n "$ID" ] || { echo "APK not found in MediaStore"; exit 1; }

BEFORE=$(adb shell dumpsys package $PKG | sed -n 's/.*lastUpdateTime=//p' | head -1)
adb shell am start -a android.intent.action.INSTALL_PACKAGE -d "content://media/external/file/$ID" \
    -t application/vnd.android.package-archive \
    --es android.intent.extra.INSTALLER_PACKAGE_NAME com.android.vending \
    --ez android.intent.extra.NOT_UNKNOWN_SOURCE true --grant-read-uri-permission >/dev/null
echo "Confirm the install on the phone if it asks."

i=0
while [ $i -lt 60 ]; do
    sleep 3
    NOW=$(adb shell dumpsys package $PKG | sed -n 's/.*lastUpdateTime=//p' | head -1)
    [ "$NOW" != "$BEFORE" ] && break
    i=$((i + 1))
done
adb shell rm -f "$REMOTE"

RECORD=$(adb shell dumpsys package $PKG | grep -E 'installerPackageName|initiatingPackageName')
echo "$RECORD"
if echo "$RECORD" | grep -q 'installerPackageName=com.android.vending' &&
    echo "$RECORD" | grep -q 'initiatingPackageName=com.google.android.packageinstaller'; then
    echo "OK: Android Auto should list the app (check AA settings > Customize launcher on the phone)."
else
    echo "Install record is not Play Store / package installer: Android Auto will hide the app in the car."
    exit 1
fi

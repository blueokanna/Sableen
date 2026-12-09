#!/usr/bin/env bash
set -euo pipefail
adb install -r dist/Sableen-android-universal.apk
adb shell settings put secure immersive_mode_confirmations confirmed
adb shell am start -W -n com.blue.sableen/.MainActivity | grep -F 'Status: ok'
trap 'adb logcat -d -s flutter:I AndroidRuntime:E MediaCodec:E | tail -n 80' ERR
if [[ "${SABLEEN_VERIFY_PLAYBACK:-true}" == true ]]; then
    sableen-ci android-offline
else
    sableen-ci android-catalog
fi

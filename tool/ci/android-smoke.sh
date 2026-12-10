#!/usr/bin/env bash
set -euo pipefail
sample=$(base64 -w 0 rust/tests/data/cenc-av.mp4)
flutter test "--dart-define=SABLEEN_CENC_TEST_FILE=base64:$sample" \
    "--dart-define=SABLEEN_VERIFY_PLAYBACK=${SABLEEN_VERIFY_PLAYBACK:-false}" \
    integration_test/playback_test.dart -d "$(adb get-serialno)"
# The ephemeral emulator next installs the independently signed distribution.
if adb shell pm path com.blue.sableen | grep -q '^package:'; then
    adb uninstall com.blue.sableen
fi
adb install -r dist/Sableen-android-universal.apk
adb shell settings put secure immersive_mode_confirmations confirmed
adb shell am start -W -n com.blue.sableen/.MainActivity | grep -F 'Status: ok'
trap 'adb logcat -d -s flutter:I AndroidRuntime:E MediaCodec:E | tail -n 80' ERR
if [[ "${SABLEEN_VERIFY_PLAYBACK:-true}" == true ]]; then
    sableen-ci android-offline
else
    sableen-ci android-catalog
fi

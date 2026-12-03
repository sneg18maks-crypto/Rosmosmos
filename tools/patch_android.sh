#!/usr/bin/env bash
# Разрешения и cleartext-трафик для Android (запускать из корня Flutter-проекта)
set -euo pipefail
M=android/app/src/main/AndroidManifest.xml
sed -i 's#<application#<uses-permission android:name="android.permission.INTERNET"/>\n    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>\n    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>\n    <application\n        android:usesCleartextTraffic="true"#' "$M"
sed -i 's/android:label="[^"]*"/android:label="Одуванчик"/' "$M"
echo "Android manifest patched"

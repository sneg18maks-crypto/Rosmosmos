#!/usr/bin/env bash
# Разрешения и ATS для iOS (запускать из корня Flutter-проекта на macOS)
set -euo pipefail
P=ios/Runner/Info.plist
PB=/usr/libexec/PlistBuddy
$PB -c "Add :NSLocationWhenInUseUsageDescription string Показать ваше положение на карте поиска" "$P"
$PB -c "Add :NSLocalNetworkUsageDescription string Подключение к прокси в локальной сети" "$P"
$PB -c "Add :NSAppTransportSecurity dict" "$P"
$PB -c "Add :NSAppTransportSecurity:NSAllowsArbitraryLoads bool true" "$P"
$PB -c "Set :CFBundleDisplayName Одуванчик" "$P"
echo "Info.plist patched"

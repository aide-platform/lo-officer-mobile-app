#!/usr/bin/env bash
# Build a release IPA the way CIRA and VAPT expect: HTTPS gateway only, Dart
# code obfuscated, Swift symbols stripped, symbol files kept for crash reports.
# The iOS twin of scripts/build-release.ps1.
#
# Usage:
#   scripts/build-ios.sh 1.0.15          # GCP test gateway
#   scripts/build-ios.sh 1.0.15 nic      # NIC gateway
#
# Output:
#   build/ios/ipa/*.ipa                  upload with Transporter or Xcode
#   build/symbols/ios/<version>[-nic]/   Dart symbols (keep: needed to read
#                                        crash traces; `flutter symbolize`,
#                                        or `firebase crashlytics:symbols:upload`)
#   build/ios/archive/Runner.xcarchive/dSYMs/   Swift dSYMs for Crashlytics

set -euo pipefail

version="${1:?usage: scripts/build-ios.sh <version> [gcp|nic]}"
target="${2:-gcp}"

case "$target" in
  nic) gateway="https://aeroindia.gov.in/api"; suffix="-nic" ;;
  gcp) gateway="https://aeroindia.evenuefy.com/api"; suffix="" ;;
  *) echo "target must be gcp or nic" >&2; exit 1 ;;
esac

cd "$(dirname "$0")/.."
symbols="build/symbols/ios/$version$suffix"

flutter build ipa --release \
  --obfuscate \
  --split-debug-info="$symbols" \
  --dart-define=USE_MOCK_API=false \
  --dart-define=API_GATEWAY_URL="$gateway" \
  --dart-define=ENABLE_FCM=true

echo "IPA:     $(ls build/ios/ipa/*.ipa)"
echo "Gateway: $gateway"
echo "Symbols: $symbols"
echo "dSYMs:   build/ios/archive/Runner.xcarchive/dSYMs"

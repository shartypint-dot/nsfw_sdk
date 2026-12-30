#!/bin/bash
# Creates the platform folders and applies the settings the plugins need.
# Safe to run again.
set -e
cd "$(dirname "$0")"

flutter create --platforms=android,ios,macos --org dev.nsfwsdk --project-name nsfw_sdk_example . >/dev/null
rm -rf test
flutter pub get

# iOS 16 and macOS 14 are what ONNX Runtime needs.
sed -i '' -E 's/IPHONEOS_DEPLOYMENT_TARGET = [0-9.]+;/IPHONEOS_DEPLOYMENT_TARGET = 16.0;/' ios/Runner.xcodeproj/project.pbxproj
sed -i '' -E 's/MACOSX_DEPLOYMENT_TARGET = [0-9.]+;/MACOSX_DEPLOYMENT_TARGET = 14.0;/' macos/Runner.xcodeproj/project.pbxproj
if [ -f ios/Podfile ]; then
  sed -i '' -E "s/^#? *platform :ios.*/platform :ios, '16.0'/; s/^( *)use_frameworks!.*/\1use_frameworks! :linkage => :static/" ios/Podfile
fi
if [ -f macos/Podfile ]; then
  sed -i '' -E "s/^#? *platform :osx.*/platform :osx, '14.0'/" macos/Podfile
fi

# Lets the macOS app read files the user picks.
for f in macos/Runner/DebugProfile.entitlements macos/Runner/Release.entitlements; do
  /usr/libexec/PlistBuddy -c "Add :com.apple.security.files.user-selected.read-only bool true" "$f" 2>/dev/null || true
done

# Keeps ONNX Runtime classes in Android release builds.
echo '-keep class ai.onnxruntime.** { *; }' > android/app/proguard-rules.pro

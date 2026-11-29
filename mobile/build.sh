#!/usr/bin/env bash
# Local Android build, the same steps as .github/workflows/mobile.yml, but
# incremental: the Go engine is rebound only when Go code changed, Gradle and
# pub keep their caches. Output: bin/aniclitr-android.apk
#
#   mobile/build.sh            analyze + build APK
#   mobile/build.sh analyze    only `flutter analyze`
#   mobile/build.sh install    build, then `adb install -r` to a connected phone
#
# SDKs are looked up in $ANICLITR_SDK (default ~/sdk): jdk17, flutter,
# android (with ndk). With .yerel/android/aniclitr.p12 + parola.txt the APK is
# signed with the release key, so it installs over the GitHub release.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
app="$root/mobile/app"
sdk="${ANICLITR_SDK:-$HOME/sdk}"
export JAVA_HOME="$sdk/jdk17"
export ANDROID_HOME="$sdk/android"
ndk="$(ls -d "$ANDROID_HOME"/ndk/* 2>/dev/null | sort | tail -1)"
export ANDROID_NDK_HOME="$ndk"
export PATH="$sdk/flutter/bin:$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$(go env GOPATH)/bin:$PATH"
mode="${1:-build}"

cd "$app"

# 1. the Android project around lib/ (generated, git-ignored)
if [ ! -f android/app/build.gradle.kts ]; then
  flutter create --org com.aniclitr --project-name aniclitr --platforms android . > /dev/null
  rm -rf test
fi
if ! grep -q aniclitrcore.aar android/app/build.gradle.kts; then
  printf '\ndependencies {\n    implementation(files("libs/aniclitrcore.aar"))\n}\n' >> android/app/build.gradle.kts
fi

if [ "$mode" = analyze ]; then
  flutter analyze --no-fatal-infos
  exit 0
fi

# 2. the Go engine, only when Go code changed
aar="android/app/libs/aniclitrcore.aar"
sum="$(cd "$root" && cat go.mod go.sum $(git ls-files 'mobile/core/*.go' 'internal/**/*.go' 'internal/*.go') 2>/dev/null | sha256sum | cut -c1-16)"
if [ ! -f "$aar" ] || [ "$(cat "$aar.sum" 2>/dev/null)" != "$sum" ]; then
  echo "Go motoru bağlanıyor…"
  command -v gomobile > /dev/null || go install golang.org/x/mobile/cmd/gomobile@latest
  command -v gobind > /dev/null || go install golang.org/x/mobile/cmd/gobind@latest
  mkdir -p android/app/libs
  (cd "$root" && gomobile bind -target=android/arm,android/arm64 -androidapi 21 -tags notorrent -ldflags "-s -w" \
    -o "$app/$aar" ./mobile/core)
  echo "$sum" > "$aar.sum"
fi

# 3. release signing with the local key, when present
key="$root/.yerel/android/aniclitr.p12"
if [ -f "$key" ] && [ -f "$root/.yerel/android/parola.txt" ]; then
  cp "$key" android/app/aniclitr.p12
  ANDROID_KEYSTORE_PASS="$(tr -d '\r\n\t ' < "$root/.yerel/android/parola.txt")"
  export ANDROID_KEYSTORE_PASS
  if ! grep -q 'create("aniclitr")' android/app/build.gradle.kts; then
    cat >> android/app/build.gradle.kts <<'EOF'

android {
    signingConfigs {
        create("aniclitr") {
            storeFile = file("aniclitr.p12")
            storePassword = System.getenv("ANDROID_KEYSTORE_PASS")
            keyAlias = "aniclitr"
            keyPassword = System.getenv("ANDROID_KEYSTORE_PASS")
            storeType = "pkcs12"
        }
    }
    buildTypes {
        getByName("release") {
            signingConfig = signingConfigs.getByName("aniclitr")
        }
    }
}
EOF
  fi
fi

# 4. analyze, then the APK
flutter analyze --no-fatal-infos
flutter build apk --release --target-platform android-arm,android-arm64 --build-number="$(date +%s | cut -c1-9)"
mkdir -p "$root/bin"
cp build/app/outputs/flutter-apk/app-release.apk "$root/bin/aniclitr-android.apk"
ls -la "$root/bin/aniclitr-android.apk"

if [ "$mode" = install ]; then
  adb install -r "$root/bin/aniclitr-android.apk"
fi

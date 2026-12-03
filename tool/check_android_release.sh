#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
expected=$(sha256sum "$RUNNER_TEMP/upload-cert.der" | cut -d' ' -f1)
apk_dir=build/app/outputs/flutter-apk
if [[ "$BUILD_TYPE" == aab ]]; then
  files=(build/app/outputs/bundle/release/app-release.aab)
else
  signer=$(find "$ANDROID_HOME/build-tools" -type f -name apksigner | sort -V | tail -1)
  test -x "$signer"
  files=("$apk_dir/app-release.apk")
  if [[ "$SPLIT_APKS" == true ]]; then
    files=("$apk_dir"/app-{armeabi-v7a,arm64-v8a,x86_64}-release.apk)
  fi
fi

mkdir -p build/distribution
oversize=0
for file in "${files[@]}"; do
  if [[ "$BUILD_TYPE" == apk ]]; then
    report=$("$signer" verify --verbose --print-certs "$file")
    actual=$(sed -n 's/^Signer #1 certificate SHA-256 digest: //p' <<< "$report")
  else
    verification=$(jarsigner -verify "$file")
    grep -Fq 'jar verified.' <<< "$verification"
    cert=$(keytool -printcert -jarfile "$file")
    actual=$(sed -n 's/^[[:space:]]*SHA256: //p' <<< "$cert" | head -1 | tr -d ':' | tr 'A-F' 'a-f')
  fi
  test "$actual" = "$expected" || { echo 'Unexpected release signing certificate'; exit 1; }
  bytes=$(stat --format=%s "$file")
  digest=$(sha256sum "$file" | cut -d' ' -f1)
  printf '%s | %s bytes | SHA-256 %s | signer %s\n' "$(basename "$file")" "$bytes" "$digest" "$actual" | tee -a "$GITHUB_STEP_SUMMARY"
  if (( bytes > 25000000 )); then oversize=1; fi
done
echo 'Size limit per distributable: 25,000,000 bytes. Startup, scroll FPS and battery benchmarks: not run.' >> "$GITHUB_STEP_SUMMARY"
if (( oversize )); then echo 'Release exceeds the configured size limit'; exit 1; fi
cp -- "${files[@]}" build/distribution/

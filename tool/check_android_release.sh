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
  aapt="$(dirname "$signer")/aapt"
  test -x "$aapt"
  branding_dir="$RUNNER_TEMP/verified-branding"
  mkdir -p "$branding_dir"
  files=("$apk_dir/app-release.apk")
  if [[ "$SPLIT_APKS" == true ]]; then
    files=("$apk_dir"/app-{armeabi-v7a,arm64-v8a,x86_64}-release.apk)
  fi
fi

mkdir -p build/distribution
oversize=0
for file in "${files[@]}"; do
  if [[ "$BUILD_TYPE" == apk ]]; then
    python3 tool/check_android_branding.py "$aapt" "$file" "$branding_dir/branding.json" | tee -a "$GITHUB_STEP_SUMMARY"
    report=$("$signer" verify --verbose --print-certs-pem "$file")
    # Hash the verified certificates directly; apksigner's display labels vary.
    cert_dir=$(mktemp -d)
    awk -v dir="$cert_dir" '
      /^-----BEGIN CERTIFICATE-----/ { cert = dir "/signer-" ++count ".pem" }
      cert != "" { print > cert }
      /^-----END CERTIFICATE-----/ { close(cert); cert = "" }
      END { if (count == 0 || cert != "") exit 1 }
    ' <<< "$report" || { printf '%s\n' "$report" >&2; exit 1; }
    actual=$(
      for certificate in "$cert_dir"/*.pem; do
        openssl x509 -in "$certificate" -outform DER | sha256sum | cut -d' ' -f1
      done | sort -u
    )
    rm -r -- "$cert_dir"
  else
    verification=$(jarsigner -verify "$file")
    grep -Fq 'jar verified.' <<< "$verification"
    cert=$(keytool -printcert -jarfile "$file")
    actual=$(sed -n 's/^[[:space:]]*SHA256: //p' <<< "$cert" | head -1 | tr -d ':' | tr 'A-F' 'a-f')
  fi
  if [[ "$actual" != "$expected" ]]; then
    printf 'Signing certificate mismatch for %s: expected %s, observed %s\n' "$(basename "$file")" "$expected" "${actual:-unrecognized signer report}" >&2
    exit 1
  fi
  bytes=$(stat --format=%s "$file")
  digest=$(sha256sum "$file" | cut -d' ' -f1)
  printf '%s | %s bytes | SHA-256 %s | signer %s\n' "$(basename "$file")" "$bytes" "$digest" "$actual" | tee -a "$GITHUB_STEP_SUMMARY"
  if (( bytes > 25000000 )); then oversize=1; fi
done
echo 'Size limit per distributable: 25,000,000 bytes. Startup, scroll FPS and battery benchmarks: not run.' >> "$GITHUB_STEP_SUMMARY"
if (( oversize )); then echo 'Release exceeds the configured size limit'; exit 1; fi
cp -- "${files[@]}" build/distribution/
if [[ "$BUILD_TYPE" == apk ]]; then
  convert "$RUNNER_TEMP/branding-logo.png" -resize 96x96 -strip "PNG32:$branding_dir/icon.png"
fi

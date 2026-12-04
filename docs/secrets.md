# Android release environment secrets

- ANDROID_KEYSTORE_BASE64
- ANDROID_KEYSTORE_PASSWORD
- ANDROID_KEY_ALIAS
- ANDROID_KEY_PASSWORD
- GOOGLE_SERVICES_JSON_BASE64

An uploaded Android keystore is provisioned for one build in the existing
`android-release` environment using these build-scoped secret names. Its
workflow input contains only the uppercase hexadecimal build reference.
The builder removes the uploaded secrets after the run finishes.

- `PERFEX_ANDROID_<REFERENCE>_KEYSTORE`
- `PERFEX_ANDROID_<REFERENCE>_STORE_PASSWORD`
- `PERFEX_ANDROID_<REFERENCE>_ALIAS`
- `PERFEX_ANDROID_<REFERENCE>_KEY_PASSWORD`

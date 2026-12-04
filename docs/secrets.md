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

# iOS release environment secrets

Optional default iOS signing in the protected `ios-release` environment:

- `IOS_CERTIFICATE_BASE64`
- `IOS_CERTIFICATE_PASSWORD`
- `IOS_PROVISIONING_PROFILE_BASE64`

The builder creates and removes these secrets for a one-time upload:

- `PERFEX_IOS_<REFERENCE>_CERTIFICATE`
- `PERFEX_IOS_<REFERENCE>_PASSWORD`
- `PERFEX_IOS_<REFERENCE>_PROFILE`

Use a password-protected Apple Developer `.p12` containing the private key,
plus an unexpired `.mobileprovision` for the exact bundle ID and that certificate.
The profile determines how the IPA can be distributed. App Store profiles
require App Store Connect distribution, and development or ad hoc profiles
limit installation to registered devices. The workflow exports the IPA.
Submitting it to Apple is a separate step.

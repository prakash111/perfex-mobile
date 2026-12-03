# Perfex Mobile

Staff Flutter client for the Perfex mobile connector. The app discovers an HTTPS server, handles password and two-factor sign-in, and uses the authenticated menu and input schemas to open and edit records. Mobile acceptance is pending.

## Continuous integration

GitHub Actions owns the Flutter toolchain. The pinned version is in `.fvmrc`. Every push and pull request runs the Linux checks in `.github/workflows/ci.yml`. Coverage, test events and failed golden comparisons are available in the run artifacts.

Regenerate baseline images on Linux by dispatching **update-goldens** against the branch under review. It formats Dart sources and opens a pull request containing the changes. Review the images and merge the PR before expecting a golden comparison to succeed.

See [the CI and release guide](docs/ci.md) for setup, first-run instructions, build inputs, iOS signing and device acceptance. The [secret inventory](docs/secrets.md) lists the Android release environment names.

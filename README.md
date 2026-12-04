# ZooM CRM for mobile

Staff Flutter client for the Perfex mobile connector. The app discovers an HTTPS server, handles password and two-factor sign-in, and uses the authenticated menu and input schemas to open and edit records.

The five main tabs are Home, Leads, Tasks, Invoices and More. Create forms follow the fields your CRM exposes. Drafts are saved in the encrypted cache for the current session and can be kept or discarded when leaving a form. Invoice totals are estimates until the CRM applies its pricing, tax and rounding rules.

The native splash uses the ink background and Z artwork from `flutter_native_splash.yaml`. The Build workflow applies the supplied logo to launcher icons. The Flutter intro animates the same mark and shows progress while the workspace connects.

## Continuous integration

GitHub Actions owns the Flutter toolchain. The pinned version is in `.fvmrc`. Every push and pull request runs the Linux checks in `.github/workflows/ci.yml`. Coverage, test events and failed golden comparisons are available in the run artifacts.

Regenerate baseline images on Linux by dispatching **update-goldens** against the branch under review. It formats Dart sources and opens a pull request containing the changes. Review the images and merge the PR before expecting a golden comparison to succeed.

See [the CI and release guide](docs/ci.md) for setup, first-run instructions, build inputs, iOS signing and device acceptance. The [secret inventory](docs/secrets.md) lists the Android release environment names.

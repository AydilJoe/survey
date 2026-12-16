# Duitful (Flutter)

The Flutter rebuild of Duitful. The web app in `../app/` is the reference, and
`../DESIGN.md` decides how it looks. Build order and open questions are in
`../docs/flutter-plan.md`.

App ID: `com.aydiljoe.duitful` (the live store app; don't change it).

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

- `lib/theme/tokens.dart`: colour tokens from `app/styles.css` (light and
  dark) and the four radii (3, 8, 14, pill).
- `lib/theme/theme.dart`: Inter and Fraunces type roles. Both fonts are
  bundled in `assets/fonts/` (SIL OFL 1.1).
- `lib/home/`: the glance Home (balance hero, Today, Upcoming).
- `lib/shell/`: the bottom bar (Home · Monthly · bubble · Debts · Savings).

## Releases

Set up by storeduo (`.github/workflows/storeduo.yml`, `fastlane/`). It uses
the repo's existing signing secrets. Nothing ships until the `flutter-release`
branch is pushed or the Store release workflow is run by hand; both go to Play
internal testing and TestFlight internal testers only. The Capacitor app keeps
shipping through `release.yml` / `ios.yml` until the switch. Don't run both iOS
pipelines at the same time: each run makes a fresh distribution certificate
and revokes the older ones. `storeduo-ci.yml` runs analyze, test and a release
APK build on every PR.

# Countdown Reminder / 倒计时提醒

A Flutter app for running multiple named countdown timers at once, with Chinese/English UI, preset categories, local notifications and a spoken voice ringtone generated from each timer's name.

This is the source repository used by the free GitHub Actions macOS runner to produce an unsigned iOS IPA (no Apple Developer account and no code signing required).

## Build

```
cd app
flutter pub get
flutter analyze
flutter test
flutter build apk --release
flutter build ios --release --no-codesign
```

The workflow at `.github/workflows/ios-unsigned.yml` runs the same steps on a free macOS runner and uploads `countdown-unsigned.ipa` as an artifact.

## Status

- Windows desktop version and the mobile app are feature-complete for local use.
- iOS install for personal testing uses free Apple ID sideloading (7-day signature).
- App Store distribution is intentionally not enabled: it requires a paid Apple Developer Program membership.

# Tez Rider

Tez Rider is a Flutter application for a trusted delivery platform.

## Requirements

- Flutter SDK with Dart `^3.9.2`

## Run locally

```sh
flutter pub get
flutter run
```

## Project layout

- `lib/` — application source
- `assets/` — images, animations, and video
- `test/` — Flutter tests
- `android/`, `ios/`, `web/`, `linux/`, `macos/`, and `windows/` — platform projects

## Configuration and security

The app uses Supabase and Firebase client configuration. Supabase anon keys and
Firebase app API keys are client-side values, not server credentials; secure
data with Supabase row-level security and restrict Firebase/Google API keys.
Never put Supabase service-role keys, database passwords, signing keys, or other
server secrets in the Flutter app or this public repository.

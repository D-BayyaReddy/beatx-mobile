# BeatX mobile

Flutter wrapper with native Android audio playback and a hosted WebView UI.
This repository contains only mobile source, not the hosted web application.

## Build

Use Flutter compatible with pubspec.yaml and JDK 21. Supply your own
android/app/google-services.json for com.beatx.app. Firebase client identifiers
are public application configuration; never commit service credentials or keys.

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release --build-name=1.0.1 --build-number=2
```

The existing release configuration uses the debug signing key. This is a
sideload/testing build, not a production-key-signed Play Store release.

## Verification

- Home vertical scrolling fixed in the wrapper and verified on Android:
  vertical position 0 -> 447 -> 0; horizontal row position 0 -> 317.
- Added bridge stop, fingerprint serialization, and delayed-load playback tests.
- Background position updates are suppressed without pausing native audio.
  Audible lock/unlock cutouts remain unverified, not confirmed fixed.
- Search keeps the viewport behind the keyboard, adds scroll space, focuses
  Search and stores ten recent queries locally with a clear action. Physical
  keyboard verification is pending.

## Offline cache contract

The tested engine accepts cacheQueue bridge messages with urls in current-track
first order and retains current plus FIVE upcoming tracks. Limits: 24 MiB per
track and 160 MiB total. It downloads sequentially, discards partial files, evicts
obsolete entries and retries failed downloads on queue updates. The session cache
is cleared on audio-service initialization. Only complete files play offline.

Caching is DISABLED by default. Enable only licensed origins using
--dart-define=BEATX_CACHE_ORIGINS=https://licensed.example. Redirects, non-audio,
no-store and no-cache responses are rejected. No catalog origin is approved.
The hosted UI must send the queue contract; this integration is not deployed
by the mobile-only change. A playable URL alone does not establish offline rights.

Tests cover six-entry retention during simulated server outage, queue eviction,
reconnect retries, origin policy, storage restrictions and size limits. The
isolated test/device_cache_probe.dart generates test audio; its Gradle app-ID
property is beatxApplicationId=com.beatx.probe. Physical-device outage playback
and audible lock/unlock checks remain pending.

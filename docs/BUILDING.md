# Building MyLife OS

How to build, test, sign, and release the Android app.

## Toolchain

| Tool | Version |
|------|---------|
| Flutter | 3.50.4 (stable channel) |
| Dart | 3.14.4 (bundled with Flutter) |
| JDK | 17 |
| Android SDK | API level 35 (compile/target), with platform-tools and build-tools |
| Android Studio / VS Code | Optional, for IDE support and an emulator |

Install Flutter from the official Flutter docs, then verify:

```sh
flutter --version
flutter doctor
```

`flutter doctor` should show no errors for the Android toolchain. Accept the
Android SDK licences if prompted:

```sh
flutter doctor --android-licenses
```

Make sure `JAVA_HOME` points at JDK 17 — newer/older JDKs can break the
Android Gradle build.

## Get dependencies and run checks

From the project root (the directory containing `pubspec.yaml`):

```sh
flutter pub get
flutter analyze
flutter test
```

- `flutter pub get` resolves dependencies from `pubspec.yaml` /
  `pubspec.lock`. Commit `pubspec.lock` so builds are reproducible.
- `flutter analyze` runs static analysis; keep it clean.
- `flutter test` runs the unit and widget tests in `test/`.

## Run and build (debug)

```sh
flutter run                    # run on a connected device/emulator
flutter build apk --debug      # debug APK
```

The debug APK is written to
`build/app/outputs/flutter-apk/app-debug.apk`. Debug builds are signed with
the debug key and are for development only — do not distribute them as
releases.

## Release build and signing

Release builds must be signed with your own upload/release key.

1. **Create a keystore** (once) with `keytool` from JDK 17, and store it
   somewhere safe **outside** the repository. Losing it means you cannot
   update the app under the same identity.

   ```sh
   keytool -genkey -v -keystore mylife-os-release.jks \
     -keyalg RSA -keysize 2048 -validity 10000 -alias mylife-os
   ```

2. **Create `android/key.properties`** pointing at the keystore:

   ```properties
   storeFile=/absolute/path/to/mylife-os-release.jks
   storePassword=<keystore password>
   keyAlias=mylife-os
   keyPassword=<key password>
   ```

3. **Never commit secrets.** `android/key.properties` and any `*.jks` /
   `*.keystore` file must be in `.gitignore` and must never be committed,
   shared in chat, or included in backups of the source tree. The Gradle
   signing config reads `key.properties` if present; without it, release
   signing is not configured and a release build must not be treated as
   distributable.

4. **Build the release artifact:**

   ```sh
   flutter build apk --release        # APK for direct installation
   flutter build appbundle --release  # AAB, if publishing via Google Play
   ```

5. Bump `version:` in `pubspec.yaml` (`versionName+versionCode`, e.g.
   `0.1.0+1`) for every release, and update
   [../RELEASE_NOTES.md](../RELEASE_NOTES.md).

## Continuous integration

`.github/workflows/flutter.yml` runs on pushes and pull requests:

1. Check out the repository.
2. Set up JDK 17.
3. Set up Flutter (stable channel) via `subosito/flutter-action`.
4. `flutter pub get`
5. `flutter analyze`
6. `flutter test`
7. `flutter build apk --debug`
8. Upload the debug APK as a workflow artifact.

CI builds the **debug** APK only. Release signing keys are not stored in CI
for v0.1; signed releases are built locally with `key.properties` as above.
If signed CI releases are wanted later, the keystore and passwords must go in
the CI provider's encrypted secrets — never in the repository.

## Troubleshooting

- **Gradle/JDK errors:** confirm `java -version` reports 17 and `JAVA_HOME`
  matches.
- **SDK licence errors:** run `flutter doctor --android-licenses` and accept.
- **Stale build state:** `flutter clean && flutter pub get`, then rebuild.
- **Dependency resolution failures:** check network access and that
  `pubspec.lock` matches the Flutter/Dart versions above.

## Release size / performance
- Release: R8 minify + resource shrink enabled
  (`android/app/build.gradle.kts`, keep rules in
  `android/app/proguard-rules.pro`) — **must be device-tested** after
  first successful release build (ML Kit/Flutter keeps included).
- Smaller APK per phone: `flutter build apk --release --split-per-abi`
  (arm64-v8a is the one most phones need).
- App bundle: `flutter build appbundle --release`.
- APK size: not yet measurable (build blocked in this environment by
  the `other_tcp` sandbox permission); report size after first build.
  Bundled assets: KanjiVG strokes ~64 KB, Noto Sans Sinhala ~462 KB,
  alarm tones ~424 KB. Dictionary pack is downloaded, not bundled.
- Performance measures in code: lazy ListView builders, const widgets,
  Riverpod state, DB indexes (tasks/transactions/chat/generic dates),
  dictionary search indexed in SQLite with LIMIT, debounced global
  search, batched dictionary import, timeouts + retry-once, cached
  weather/dictionary/strokes. No FPS claim without device testing.
- Accessibility: Material 3 light/dark contrast, system font scaling
  respected, ≥48dp touch targets on primary controls.

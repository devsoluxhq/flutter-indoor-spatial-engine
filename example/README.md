# indoor_spatial_engine example

A diagnostics app for `indoor_spatial_engine`. It shows the localization
state, platform, AR framework, ONNX Runtime version, execution provider
status, and epochs, with Start and Stop actions.

The example ships no model and starts disabled: `Start` reports that a
verified model bundle is required. To use it with a real model, add the
verified `.ort` artifact, its converter metadata, and its semantic contract as
described in `assets/model/README.md`, list them in `pubspec.yaml`, set the
expected identity, version, and SHA-256 in `lib/main.dart`, and enable
`_configured`.

## Running

The repository does not include Android or iOS runner projects. Generate them
once from this directory with Flutter 3.50.3 or newer, keeping `lib/` and
`pubspec.yaml`:

```sh
flutter create --platforms=android,ios .
```

Then:

- Android: set `minSdk = 27` in `android/app/build.gradle.kts`.
- iOS: set the deployment target to 26.0 in `ios/Podfile`
  (`platform :ios, '26.0'`) and in the Runner project, and add
  `NSCameraUsageDescription` to `ios/Runner/Info.plist`.

The widget test runs without runners: `flutter test`.

The example covers diagnostics only; it has no maps, routing, or other
application features.

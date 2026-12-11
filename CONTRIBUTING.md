# Contributing

Thanks for helping improve `indoor_spatial_engine`. Bug reports and pull
requests are welcome in the
[issue tracker](https://github.com/devsoluxhq/flutter-indoor-spatial-engine/issues).

## Ground rules

- The runtime must keep failing closed. Never add guessed tensor names,
  preprocessing, state handling, or output decoding; model semantics come only
  from a verified model contract with golden fixtures.
- Keep the native pins documented in `README.md` (ONNX Runtime `1.30.0`,
  ARCore `1.54.0`, Android `minSdk 27` / `compileSdk 36`, iOS `26.0`) unless a
  change is agreed in an issue first.
- Record user-visible changes under `## Unreleased` at the top of
  `CHANGELOG.md`. Maintainers choose versions when releasing.

## Local checks

The project has no hosted CI; run the checks locally before opening a pull
request. Use Flutter 3.50.3 or newer. In the repository root and in
`example/`:

```sh
flutter pub get
flutter analyze --fatal-infos --fatal-warnings
flutter test
```

From the repository root:

```sh
dart format --output=none --set-exit-if-changed lib test example/lib example/test
```

Native changes also need the Android and iOS builds described in
`example/README.md` and, for Android, the plugin's JVM unit tests
(`./gradlew :indoor_spatial_engine:testDebugUnitTest` from the generated
example `android/` directory).

## Security issues

Do not report vulnerabilities in public issues; follow
[SECURITY.md](SECURITY.md).

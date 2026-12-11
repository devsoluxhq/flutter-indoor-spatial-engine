# Technical example

This directory contains the Flutter-side technical diagnostics example source. It intentionally contains no model and starts disabled.

The current build environment did not have the Flutter SDK, so Android/iOS example runner projects were not generated here. With Flutter 3.50.3+ installed, generate the host runners once from this directory, preserve `lib/main.dart` and `pubspec.yaml`, raise the generated Android `minSdk` to `27` and the iOS deployment target to `26.0` (Podfile and Runner project), then add the verified model assets described in `assets/model/README.md`.

The example is diagnostics-only; it does not implement indoor routing, map UI, navigation, voice, accounts, backend logic, or other application responsibilities.

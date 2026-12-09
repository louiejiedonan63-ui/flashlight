# Flashlight

A small, dark-themed Flutter flashlight app for Android. It provides a one-tap
torch control, an SOS Morse-code pattern, and a blinking strobe mode.

## Features

- Large animated power button with clear on/off feedback.
- SOS mode that repeats the Morse-code signal (`... --- ...`).
- Strobe mode that alternates the torch on and off.
- Responsive layout for different screen sizes.
- Checks whether a torch is available and reports plugin/device errors.
- Requests Android camera permission at runtime before controlling the flash.
- Turns off the torch and stops flashing when the app is backgrounded or closed.

## Requirements

- Flutter SDK and Dart SDK (the project uses Dart 3.13 or later).
- Android Studio or Android SDK command-line tools.
- An Android device with a camera flash for hardware testing.

An emulator may not have a usable torch. Camera use by another application or
device restrictions can also make the flash unavailable.

## Setup and run

From the project directory:

```shell
flutter pub get
flutter devices
flutter run
```

For static checks and widget tests:

```shell
flutter analyze
flutter test
```

To create a release APK:

```shell
flutter build apk --release
```

The APK is written to
`build/app/outputs/flutter-apk/app-release.apk`. Configure your own Android
release signing before publishing it.

## Android permission

`android/app/src/main/AndroidManifest.xml` declares
`android.permission.CAMERA`, which the torch plugin requires to control the
camera flash. `permission_handler` requests this dangerous permission at
runtime when the user first tries to use the torch. If permission is denied,
the app explains why the flash cannot be used. The manifest declares flash
hardware as optional so the app can install on devices without a flash and
explain the limitation when a user tries to turn it on.

## Project structure

```text
lib/
  main.dart                         App UI, permission, torch controls, patterns
android/
  app/src/main/AndroidManifest.xml  Android permission and flash feature
test/
  widget_test.dart                  Basic UI smoke test
pubspec.yaml                        Flutter and plugin dependencies
```

## How it works

- `FlashlightApp` sets the dark Material theme and starts `FlashlightPage`.
- `FlashlightPage` owns the current torch/mode state and uses
  `permission_handler` to request camera permission, then `torch_light` to check
  availability, enable the flash, and disable it.
- The SOS mode follows timed on/off units to repeat the Morse-code sequence.
  Strobe mode alternates the torch every 500 ms. Both patterns stop when the
  user switches modes, turns the torch off, or backgrounds the app.
- Torch operations are queued so a pending mode transition cannot race an
  on/off command. Errors are shown to the user; failures while releasing the
  torch are reported through Flutter's error reporter.

## Limitations

The app controls the device camera LED, not the screen brightness. Android
devices and manufacturers differ in their camera/torch behavior. The torch is
released when the app is backgrounded, so SOS and strobe are not intended to
run as background services. Flashing lights may trigger photosensitive
reactions; use strobe and SOS responsibly. Continuous torch use can consume
battery and generate heat.

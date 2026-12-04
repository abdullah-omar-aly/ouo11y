# A Flutter plugin's folder must be named after its package (Swift Package Manager)

Found on 2026-11-30 with Flutter 3.47.0 (Dart 3.13, Xcode 26) while placing the W10 plugin. The roadmap's lane E folder is `sdk/flutter`; the plugin is `ouo11y_flutter` and lives in `sdk/flutter/ouo11y_flutter`.

## Symptom

With the plugin's root folder named differently from its package (`sdk/flutter/` holding `name: ouo11y_flutter`), building the example app for iOS fails while Xcode resolves Swift packages:

```
unable to override package 'ouo11y_flutter' because its identity 'flutter' doesn't match override's identity (directory name) 'ouo11y_flutter'
```

## Why

- With Swift Package Manager on (the default for new plugins), Flutter writes `example/ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage/Package.swift` and links each plugin's `ios/<package>/` folder into `.packages/` under **the basename of the plugin's root folder** (`flutter_tools/lib/src/macos/swift_package_manager.dart`: "Use the plugin basename as the symlink plugin directory name since the basename has the version number in it").
- SwiftPM gives a local package the identity of its folder name. The link is `.packages/flutter`, the package says `ouo11y_flutter`: the identities differ and resolution stops.
- The package cannot simply be named `flutter`: `flutter create` refuses the names of Flutter's own dependencies (`collection`, `flutter`, `flutter_test`, `meta`; `flutter_tools/lib/src/commands/create_base.dart`), and it would clash with the SDK package.

## Fix

Give the plugin its own folder named after the package, under whatever parent the repository wants: `sdk/flutter/ouo11y_flutter/`. The parent's name is never read. The same parent can later hold companion packages (an `http` or `dio` integration, a router integration).

## How it was checked

Two scratch copies of the plugin, each built with:

```bash
cd <plugin>/example
flutter build ios --config-only --simulator --debug
xcodebuild -resolvePackageDependencies -workspace ios/Runner.xcworkspace -scheme Runner -derivedDataPath <scratch>/dd
```

The copy at `…/sdk/flutter/` failed with the error above (link `.packages/flutter`); the copy at `…/sdk/flutter/ouo11y_flutter/` resolved (`ouo11y_flutter: …/ios/ouo11y_flutter`). No compile is needed, so the check takes seconds.

Not checked: an app that takes the plugin from the pub cache, where the folder is `<package>-<version>`. Published plugins build, so the failing override is likely specific to the path dependency of a plugin's own example app.

## Related: HTTP in Flutter tests

`testWidgets` (any test that initialises the Flutter test binding) replaces `HttpOverrides.global` with a mock whose every response is 400 (`flutter_test/lib/src/_binding_io.dart`). Tests that talk to an in-process fake collector over loopback must use plain `test()`, as `sdk/flutter/ouo11y_flutter/test/` does.

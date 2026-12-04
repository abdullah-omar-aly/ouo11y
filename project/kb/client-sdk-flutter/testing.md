# Testing a Flutter plugin: two traps

Found on 2026-11-30 with Flutter 3.47.0 (Dart 3.13), while testing `sdk/flutter/ouo11y_flutter` (W10 batch 3).

## Flutter's test binding fakes every HTTP answer

**Symptom.** Requests to an in-process fake collector (a `dart:io` `HttpServer` on loopback) all come back `400` with an empty body once the test has a binding.

**Why.** `TestWidgetsFlutterBinding` (started by `testWidgets`, or by `TestWidgetsFlutterBinding.ensureInitialized()`) replaces `HttpOverrides.global` with a mock client whose every response has `statusCode` 400 (`flutter_test/lib/src/_binding_io.dart`).

**What works.**

- Tests that need no binding use plain `test()`: no mock is installed.
- Tests that need the binding (the SDK registers a `WidgetsBindingObserver`, calls a `MethodChannel`) start it once and undo the mock:

  ```dart
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
  });
  ```

  App lifecycle changes are then driven with `TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(AppLifecycleState.hidden)`.

## Mockito 5.0.0 cannot mock `android.content.Context` on Java 21

**Symptom.** The plugin template's Kotlin unit test setup (`org.mockito:mockito-core:5.0.0`, inline mock maker) fails at `Mockito.mock(Context::class.java)` with `Mockito cannot mock this class: class android.content.Context` / `Could not modify all classes [class java.lang.Object, class android.content.Context]` when Gradle runs on Java 21 (Android Studio's JBR 21).

**What works.** Keep `Context` out of the function under test: read what it needs from `Context` (or `Build`) at the call site and pass plain values (`File`, `String`) into a pure function, which the test calls directly. Interfaces such as `MethodChannel.Result` still mock fine. A newer Mockito is the other way out, but it is a dependency change the template's version pins.

Running them: `./gradlew :ouo11y_flutter:testDebugUnitTest` in `example/android` (the plugin is the Gradle project named after the package). `./gradlew --stop` afterwards stops every daemon of that Gradle version on the machine.

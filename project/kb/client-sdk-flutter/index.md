# Client SDK: Flutter

How the Flutter SDK (W10 of the [mobile SDK roadmap](../../kb-archive/mobile-sdk-research/roadmap.md), package `ouo11y_flutter` in `sdk/flutter/ouo11y_flutter`) is built, and the toolchain quirks met on the way. Started 2026-11-30.

| Path | Question it answers |
|---|---|
| [swiftpm-plugin-folder-name.md](swiftpm-plugin-folder-name.md) | Why must the plugin live in `sdk/flutter/ouo11y_flutter` and not `sdk/flutter`, and how to check a layout in seconds? |
| [testing.md](testing.md) | Why does every HTTP request answer 400 in a test with Flutter's binding, why can the template's Mockito not mock `Context` on Java 21, and what works instead? |
| [ios-launch-and-logs.md](ios-launch-and-logs.md) | What does `lifecycleState` say at `main()` on an iOS launch (so a background launch can be told apart), and where do Dart's `print` lines go on the simulator? |

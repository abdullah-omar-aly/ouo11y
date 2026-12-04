# iOS: the lifecycle state at launch, and where `print` goes

Two things met while checking sessions (W10 batch 4, [summary](../../agents/mobile-sdk/summaries/2026-12-04-w10-flutter-batch-4.md)) on an iPhone 17 simulator, iOS 26.1, Flutter 3.47.0.

## `lifecycleState` at `main()` is not `resumed` on a fresh launch

An SDK that must not start a session on a background launch (spec LIF-13) has to know at `init`, in `main()`, whether the app is opening in front of the user. `WidgetsBinding.instance.lifecycleState` (after `WidgetsFlutterBinding.ensureInitialized()`) reported:

| Launch | `lifecycleState` |
|---|---|
| `simctl launch`, first launch after `simctl install` | `inactive` |
| `simctl launch` again, after `simctl terminate` | `resumed` |
| nothing reported yet | `null`: the API allows it, not seen on the simulator |

Each was seen once; why they differ was not dug into. Either way `inactive` must count as foreground at `init`, with `resumed` and `null`; only `hidden`, `paused` and `detached` mean a background launch. `Ouo.init` does this and writes a debug line that names the state it saw (`init: foreground (lifecycle inactive)`), so a device run shows which branch it took. Android was not checked yet (batch 6).

## Dart `print` on the iOS simulator goes to the unified log

A debug build (`flutter build ios --simulator --debug`), installed with `simctl install` and started with `xcrun simctl launch --console-pty <udid> <bundle id>`, printed none of the SDK's `debugPrint` lines in that console. They are in the simulator's unified log, under the process `Runner`:

```bash
xcrun simctl spawn <udid> log show --last 5m --style compact \
  --predicate 'process == "Runner" AND eventMessage CONTAINS "[ouo]"'
```

`log stream` with the same predicate follows them live.

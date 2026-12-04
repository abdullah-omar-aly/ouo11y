# 2026-12-04 W10 Flutter batch 4: sessions

Branch `flutter/sessions`, third of three stacked branches on a contributor fork (`flutter/first-event` for [batch 2](2026-11-30-w10-flutter-batch-2.md) and the CI job, `flutter/delivery` for [batch 3](2026-11-30-w10-flutter-batch-3.md), then this one), each cut on `origin/main` `3c456e2` and opened as a pull request on the fork; nothing upstream yet. The single branch `feat/flutter-sdk` of the earlier summaries is replaced by them: the commit hashes in those summaries are from before the rebase. Package `sdk/flutter/ouo11y_flutter`. Stack: the raw compose stack (`deploy/compose/compose.yaml` + `compose.muninn.yaml`), not an `ouo-env` env. Simulator: iPhone 17, iOS 26.1 (33AC9BBC-B203-4C0C-B807-D0546FCEEDE9). One commit per step: `7473ac6`, `1da3bec`, `a0922b8`, `1383306`, `2ff586c`, then `b4adae2` for comments.

What a launch does now:

```
init → foreground? ──no──→ no session until the app opens or is touched (LIF-13)
          │ yes
          ▼
       session.json read (≤ 1.5 s) → previous session ended: terminated or its deadline
          │                           (a cold start never resumes, mobile start rule 1)
          ▼
       session.start (previous_id) → every record: session.id, session.previous_id
          │                          unsampled: nothing sent, start and end included (SMP-3)
          ▼
       touches, lifecycle = activity → saved at most once a second, at once on background
       end: inactivity 30 min, max 4 h, background 15 min, restartSession(), next launch
```

## What was done

- **Step 1, sampling** (`sampling.dart`): `fmix32(fnv1a32(salt + ":" + sessionId)) / 2^32 < rate` over UTF-16 code units, the rule of `@ouo11y/react-native` `sampling.ts`, with its salts (`session`, `replay`, `replay_on_error`); 32-bit products computed in 16-bit halves so Dart's 64-bit `int` stays exact. The four reference vectors shared with RN and Go pass, an emoji id included.
- **Step 2, session manager** (`session/manager.dart`): one session at a time, `session.start` / `session.end` with `EndReason` (`inactivity`, `max_duration`, `background`, `manual`, `terminated`, `crash`, `shutdown`), checked on activity, on return to the foreground and by one timer at the earliest deadline; a maximum duration reached in the foreground starts the next session at once (SES-9), any other end waits for activity (SES-10). An end found late is stamped with the moment it happened: the earliest deadline for `inactivity`, `max_duration`, `background`; `min(lastActivity, now)` for `terminated`.
- **Step 3, across launches** (`session/store.dart`): `session.json` as `sdk/ios` keeps it (`{"session": {...}}`), written `.tmp` then renamed, reads and writes in call order. At launch the previous session is closed, never resumed: `terminated`, or the reason of a deadline it passed while the app was not running (`crash` waits for crash detection in batch 5); the new one carries its id as `session.previous_id`. A file that exists but cannot be read (iOS before the first unlock) is not overwritten; the SDK adopts it once it can be read. The read is bounded at 1.5 s; a session that starts meanwhile waits for it, and `session.start` goes out once it is done.
- **Step 4, wired into `Ouo`**: every record carries `session.id` and, when there is one, `session.previous_id` (as RN); with no session (background launch, after an end) records are dropped with a diagnostic; an unsampled session sends nothing, its start and end included (SMP-3, RN's `SampledLogProcessor`). Activity is a pointer-down anywhere (`GestureBinding.pointerRouter.addGlobalRoute`) and a return to the foreground; the lifecycle observer of batch 3 tells the session first, then flushes. `binding.lifecycleState` at `init` decides foreground or background launch, with a debug line saying which. New public API: `Ouo.restartSession()`; `Ouo.init(session: OuoSessionOptions(...), sampling: OuoSamplingOptions(...))` with `Duration` fields, checked (at least 1 min, max duration at most 24 h, out of range falls back to the default with a diagnostic). `Ouo.flush()` also saves the session.
- **Step 5, example**: shows `no session` when there is none and a `Restart session` button.
- Choices confirmed with the maintainer in this run: the `Ouo` prefix on the option types (RN's `SessionOptions` clashes easily in a Dart app), `Duration` fields, the lifecycle state read at `init` plus the debug line, `session.previous_id` on every record.
- **Dependencies**: none added.

## Verified, and how

- `flutter analyze`: no issues. `flutter test`: 120 package tests (session manager 27, `Ouo` 21, outbox 19, exporter 13, lifecycle 11, batcher 8, store 7, encoder 6, sampling 5, options 3) and the example's widget test. Negative controls, each failing only its own tests: `session.end` stamped when the SDK noticed it, 2 (frozen app, earliest deadline); saving allowed during the launch read, 12 of the 13 launch tests; `terminated` stamped at launch time, 1; unsampled sessions sending, touches ignored, the restart-during-read fix removed, 1 each.
- No native code changed in this batch; the Swift and Kotlin tests of batch 3 were not run again.
- On the simulator against the stack, read back from Loki (`{service_name="flutter-example"}`):
  - first launch: the debug line said `init: foreground (lifecycle inactive)`; `session.start` and three taps on session `9672f7e7…`;
  - killed with `simctl terminate`, relaunched: `session.end` reason `terminated` for `9672f7e7…`, then `session.start` `e033f09f…` with `previous_id` `9672f7e7…`; the debug line said `lifecycle resumed`;
  - `Restart session`: `session.end` reason `manual`, `session.start` `06c19dbd…` linked to the previous one; the next tap carries `previous_id`.

## What is left

- **Batch 5**: errors, screens, network spans with `traceparent` and `baggage`, `app.lifecycle` events, the rest of the API (`shutdown`, `setUser`, `setConsent`, ...), REC-8 truncation, ERR-7 drop counts, ERR-6 self-disable.
- **Batch 6**: the shop example on the demo backend, a trace in Tempo, the session in the plugin, the Android emulator (and there, what `lifecycleState` says at launch).
- Not checked on the simulator: the background timeout (needs a shorter option and a wait), a background launch.
- Before upstream: an ADR for the Flutter scope (checklist N111, next number 0030), an `ouo-env` env instead of the raw stack, the Flutter column of the `docs/specs/mobile-sdk.md` matrix, a review session for each pull request.

## Questions for the maintainer

Questions 1 to 6 are in the [batch 2 summary](2026-11-30-w10-flutter-batch-2.md#questions-for-the-maintainer), 7 to 9 in the [batch 3 summary](2026-11-30-w10-flutter-batch-3.md#questions-for-the-maintainer). New:

10. How often to save activity: at most once a second here, as `docs/specs/session-lifecycle.md` and `sdk/ios`; RN and the draft spec's SES-6 say 5 s. Which one?
11. A `terminated` end is stamped at the last saved activity, a pointer-down. The example records a tap on pointer-up, so on the simulator `session.end` (22:05:17.307) came before the session's last tap (17.429); the once-a-second save can widen the gap to a second. RN and `sdk/ios` do the same. Keep it, or stamp the end with the last record's time?

## What the next session must know

- Use the Flutter in `/Users/development/flutter/bin` (3.47.0, Dart 3.13.0), the project's `FLUTTER_ROOT`; `~/flutter` is older and cannot parse null-aware elements. The shell's `PATH` may not have it: export it.
- On the iOS simulator Dart's `print` goes to the unified log, not to `simctl launch --console-pty`: `xcrun simctl spawn <udid> log show --last 5m --predicate 'process == "Runner"'` ([kb](../../../kb/client-sdk-flutter/ios-launch-and-logs.md)).
- `docker` once hung without an answer here: wrap calls with a timeout (`perl -e 'alarm 15; exec @ARGV' docker ps`, macOS has no `timeout`).
- The tests that depend on the launch read compare records unordered, then check their timestamps: `session.start` now leaves after the read, so it can follow the first records in a batch, as in RN.
- A local stash keeps someone else's `package-lock.json` change (npm `"peer": true` annotations), set aside for the rebase; it is not part of this work.
- Still running when this run ended: the compose stack (`ouo-*` containers), the iPhone 17 simulator with the example app. The two foreign containers on the machine are not ours.

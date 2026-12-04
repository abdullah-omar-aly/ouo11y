# 2026-12-04: inventory, GC plan, paid-beta checklist

## Done
- Inventory of what the post-MVP stack superseded: rum-api, the MVP plugin and the `grafana` image, the `ouoreplay` receiver / exporter, rum-api e2e and conformance suites, plugin-only quickstarts, MVP onboarding guides (`examples/fast-tracked`, `tiny-shop`), vendor capture harnesses, `docs/operations` bodies on rum-api, `mvp.md` / `roadmap.md`, dead `kb-archive` entries, 20 open PRs and 23 remote branches without an open PR.
- Found PR #208 (remove rum-api, the MVP plugin and the MVP replay path): open since 2026-11-15, all checks green, mergeable on today's main, no review, author session gone. Adopted as GC1 instead of redoing it; reviewer session `review-208` started.
- `project/tracker/checklist.md` rewritten as the paid-beta list: workstreams (clean-up, kit, demo, SDK releases per platform, website and docs, bridge, platform), GC1 to GC9 as the GC plan, open items kept with their ids, new items N93 to N118, a "Closed by this rewrite" section with the reason for each closure. The old file stays in git history (`git show 8cc1a3fc:project/tracker/checklist.md`). Business lines (prospects, pitch kit, contract templates) are not carried over.
- Founder decisions written to the shared notes folder (`beta-cleanup-gc-decisions.md`) and asked through the main session: client deployments on rum-api / plugin, closing 9 stale PRs, deleting branches, deleting the capture harnesses and MVP guides.

## Verified
- Each "done" in the closed list checked against `git log origin/main` (PR numbers) or the code (browser 0.4 `transport/retry.ts` retries only 429 and 502–504, so N88 is closed; consent in `sdk/browser/src`).
- Native `:4319/v1/replay/chunks` uploaders still in `sdk/ios` and `sdk/android` (grep): kept as N105, blocking those releases.
- lychee offline on the tree.

## Left
- GC1 review and the founder's merge; GC2 to GC9 after the founder's answers, one PR at a time.
- My checklist PR conflicts with #208's checklist hunk; whichever merges second is rebased (mine is mine to rebase; #208's checklist edits are already folded into this rewrite).

## Next agent must know
- Never delete published images, tags, releases or chart versions: deployments pin them.
- `claude/plugin-bff-player-3a00ee` and `claude/clearance-idp-groups-f56458` stay (ADR-0025 keeps them for the record).

## Update, later on 2026-12-04: founder's answers applied
- Founder said yes to A to D (relayed by the main session). Closed #148 #150 #152 #159 #163 #164 #166 #167 #214, each with a comment naming the checklist item that keeps its idea.
- Deleted 27 remote branches after checking that no linked or other session works on them and none has an open PR. Kept `claude/plugin-bff-full`, `claude/plugin-bff-player-3a00ee`, `claude/clearance-idp-groups-f56458`. Two listed branches were already gone. Name and last SHA of each deleted branch (restore with `git push origin <sha>:refs/heads/<name>`):

```
chore/quickstart-collector-0.7.0 6c87aa8006c80f569da4fac9c0ea076e51c8de35
claude/ouo-go-readers-54e454 d868024699c13250bd03e830a4054048ac49d283
claude/public-flip-ci-046261 5be79f175cfa38b381a754b83c521821bdd8e3c5
claude/rum-api-leftovers-33b874 c0976146d375aba6ff1e1ab22fea82ad9a7ec2fd
claude/scrub-client-name b4b4c69767fcd028a73867ea5cf295f562a181e2
claude/sentry-hybrid-mirror 4d170706c11220e8228a5c9bb114b92317333c23
docs/compat-collector-0.6 6fc3c8a96837494199ddc0a84e57bc3128898448
feat/kit-ouo-video-player b97aefcf5dfb5d40278abc954b43a00b0274565f
feat/kit-seek-players b0a8d257bc09d237d9b4e1b5c6c6e4280bd01200
feat/sentry-replay-muninn 62ccd0b9ff9efbfaf5d3038d7ba9e50835a09602
fix/sentry-numeric-user-id a1fdf09e4e1c50d04bf451976272f87f2a751a4a
release-please--branches--main--components--browser 8d4f586ebd4ec1f7ef5a9ac7db748e5986e1ef4f
release-please--branches--main--components--collector 644307d13eb104cce799a047c97250f5ef09951e
release-please--branches--main--components--muninn daa499cedb84c935dcf0c01799993c67d4d9bee1
release-please--branches--main--components--react-native 71aebc8c06856b24a88a3991c2bc8b54de2edf64
claude/n88-browser-retries 7e24a1c77b654d5e9aa5c3b3f68a1f8549022ad9
claude/n78-native-suite-ci 3175675a25c7e0f8007f0c4854879bf166aa2afa
claude/wb1-rrweb-record fb1aec8fe90eefe0e6d3c4c3b1bd8edbc75317ac
claude/p2-consent 86e9c9f5271975c4cfeea9207eae6f7cd0e017a4
claude/b1b-ndk 8c5548ee1837f4aa845178c7858933dddb04c2b4
claude/b2-bare-rn 30fe1be29fe929edaa63d1b3ff9c1eea660eace2
claude/f1f2-attributes 7ba66b23ef9402df8b6b56ff785593dae3b5bc20
claude/f4-rage-dead-taps 2661842778c2a0fa433ed39cdd8eeebd2e96e5f5
claude/sentry-bridge-muninn-lgtm d55c7da6e5671fb679cac3ac8d12e0fd67b5a2f8
claude/sourcemaps-without-rum-api-26d7f6 3869d1c3bd90f00189352b7d5a755643803a33d4
claude/f3-inp 36727c113beb2a435261d9c10aebee3bcce59d0c
claude/plugin-funnels-overview ba1c5cec377f80f297eb2bd3eca4f8a6dfb72b38
```

- GC5, GC6 and the tracker archive of GC8 are one commit on `claude/beta-cleanup-gc-examples` (cut from #208's branch, lychee 0 errors, check-embeds in sync), pushed as a PR once #208 merges. `tiny-shop-otel`'s hand-written replay still posts to `:4319`: N116.

## Update: #208 ready
- Review of #208 asked for five text fixes (`--muninn` instructions, the `:4319` proxy rules in `docs/first-party-endpoint.md`, the bridge §10 banner, release-check wording, the known gaps as checklist items N101 / N105 / N116); done in `fc1856bb`.
- New react-router 6.x advisories failed `security / npm-audit` on every PR; #208 also moves `examples/ouo-web` to react-router-dom 7.18.7 (`e4d905f4`). With the plugin's dependencies gone, the runtime gate passes.
- #208: approved, author agreed, CI 19/19 green on `e4d905f4`. #229: approved, author agreed. Merge order: #208, then #229 (rebased by beta-cleanup).
- Worktrees left: `.claude/worktrees/beta-cleanup-208` (detached, #208 fixes, can go once #208 merges) and `.claude/worktrees/beta-cleanup-gc-examples` (GC5/GC6/GC8 commit, to push after #208).

## Update: #208 merged

The founder merged #208 (`d0ced8a7`). #229 was rebased on it: `checklist.md` conflicted and resolved to #229's version, which already carried #208's checklist edits (N8, N11, N28, N30, N41, N78, N85, N90 closed; N101, N105, N116 added); every id was checked. GC1 and GC2 are marked done: release PRs #203 and #204 were closed with their branches, and release-please no longer lists rum-api or the plugin. Next: rebase `claude/beta-cleanup-gc-examples` (GC5, GC6, the GC8 tracker archive) on main and open it as the next PR.

## Update: GC5, GC6, GC8 PR

#229 merged. Branch `claude/beta-cleanup-gc-examples` rebased on main (`project/tracker/index.md` conflict: kept the new checklist description and the archive rows). The PR deletes `examples/{datadog-capture,posthog-capture,fast-tracked}` and `examples/quickstarts/tiny-shop`, moves `project/tracker/{mvp,roadmap}.md` to `project/tracker/archive/`, points vendor-internals kb links at the harnesses on `8cc1a3fc`, fixes the README examples and e2e rows, and marks the rum-api, grafana-plugin and qa agents retired (web-demo stays: it owns `examples/ouo-web`). Verified: lychee offline 0 errors, `check-embeds.mjs` in sync, no reference to the deleted paths in `.github/`, `package.json`, release-please or `deploy/`. Left: GC7 (docs/operations rewrite), GC9 (kb-archive).

## Update: GC7 PR

#235 merged. GC7 on branch `claude/beta-cleanup-gc7-docs` (this worktree, cut from `85bb1b56`):

- `docs/operations/existing-lgtm.md`, `data-lifecycle.md`, `upgrade.md` rewritten for the current stack (collector, Muninn, `ouo-go`, `ouo-erase`, stock Grafana). Every flag, key and default was read from the code: `libs/ouo-go/cmd/ouo-erase/main.go`, `libs/ouo-go/erase/{erase,backends}.go`, `services/muninn/config.example.yaml` and `internal/muninn/{ingest,server}.go`, `deploy/helm/ouo/values.yaml`, `deploy/compose/{compose,compose.external}.yaml`, `deploy/compose/collector/config.yaml`.
- Facts found on the way: the Helm chart does not deploy Muninn (N118), Muninn tags S3 objects but writes no lifecycle rules, and there is no server-side sampling cap any more. The bridge's `replay_wire: legacy` is still in the code with no consumer (left for a code clean-up).
- What the old pages verified through rum-api (the existing-LGTM run, a user erasure through Loki compaction and `tempo-cli redact`, S3 lifecycle expiry, upgrade rehearsals) has not been rerun on the Muninn stack: new item N119.
- Specs: `sentry-bridge.md` status, section 10 wiring (now the real `routing/replay` config), section 11 and verification items 3 and 4; `mobile-vitals.md` sections 4, 7 and 8 around `Loki.SessionVitals`; one line each in `mobile-replay.md` and `session-lifecycle.md`. A stale anchor in `docs/sourcemaps.md` was fixed.
- Verified: lychee offline 0 errors on the repo, lychee with `--include-fragments` 0 errors on `docs/`.

Founder question (2026-12-04): the GitHub packages `rum-api` and `grafana` and the `rum-api-v*`, `grafana-v*` and `ouo11y-rum-app-v*` releases are still listed, because decision A kept everything published. Deleting them is irreversible; waiting for the founder's answer. `charts/ouo` is the live chart, private by `docs/releasing.md` policy.

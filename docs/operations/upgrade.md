# Upgrading ouo

Operator procedure for moving an installation from one release to the next, for the Docker
Compose path (laptop and the VM install under `deploy/vm/`) and the Helm path. Versioning
and tag names are in [`../releasing.md`](../releasing.md); this page assumes the images and
packages of the target release already exist.

What an install runs: the ouo collector (`ghcr.io/ouo11y/collector`), Muninn
(`ghcr.io/ouo11y/muninn`; replays, debug files and erasure records), stock Grafana, and Loki,
Tempo and Mimir (bundled or your own). The SDKs (`@ouo11y/browser`, `@ouo11y/react-native`,
`sdk/ios`) ship inside your apps, and `@ouo11y/kit` and `libs/ouo-go` inside your own plugin.

## 1. Before any upgrade

1. Read the per-package changelogs for every version you are skipping over, especially the
   `Breaking` and `Compatibility` headings (`CHANGELOG.md` at the root links them all).
2. Check the compatibility matrix ([`../compatibility.md`](../compatibility.md)). When more than
   one component changes, upgrade in this order: **Muninn, then the collector, then the SDKs and
   your plugin** (kit, `ouo-go`). An SDK one minor behind the collector is supported; an SDK
   ahead of it is not.
3. Back up what cannot be rebuilt: Muninn's store (the MinIO volume or bucket, or its data
   directory: replays, debug files, audit records) and the Grafana database (dashboards, service
   accounts). Loki, Tempo and Mimir data are telemetry; back them up according to your retention
   needs. Compose: the commands in [`deploy/vm/README.md`](../../deploy/vm/README.md), "Backup"
   (volumes `ouo_<name>`; under `ouo-env`, `ouo-<env>_<name>`).
4. Note the running versions so you can roll back:
   - compose: `docker compose -f deploy/compose/compose.yaml images`
   - Helm: `helm history ouo -n <namespace>` and `helm get values ouo -n <namespace>`

## 2. Compose path (laptop, VM install)

**Released images** (`-f deploy/compose/compose.images.yaml`): edit the pins in
`deploy/compose/.env`, one component at a time in the order of section 1, and `up -d` after each
(it pulls a tag that is not on the host yet and recreates only the changed container):

```bash
export COMPOSE_FILE=deploy/compose/compose.yaml:deploy/compose/compose.images.yaml
sed -i.bak 's/^OUO_MUNINN_VERSION=.*/OUO_MUNINN_VERSION=<new>/' deploy/compose/.env
docker compose up -d && deploy/scripts/wait-ready.sh    # then OUO_COLLECTOR_VERSION
deploy/scripts/smoke.sh
```

The images bring their own binaries but not their config files: `compose.yaml` mounts the
collector, Muninn, Loki, Tempo and Mimir configs from the checkout. When a release changes
anything under `deploy/compose/` other than the pins (`git diff <your commit> <release commit>
-- deploy/compose`), check out the release commit first (keeping your `.env`, which is
gitignored), then edit the pins. The `ghcr.io/ouo11y/*` images are public, so the host needs no
`docker login`.

**From source** (no `compose.images.yaml`): check out the release and rebuild.

```bash
git fetch --tags && git checkout <release commit>
docker compose -f deploy/compose/compose.yaml pull     # Grafana, Loki, Tempo, Mimir, MinIO
docker compose -f deploy/compose/compose.yaml build    # collector, Muninn, demo backend
docker compose -f deploy/compose/compose.yaml up -d    # recreates only changed containers
deploy/scripts/wait-ready.sh && deploy/scripts/smoke.sh
```

### VM install (`deploy/vm/install.sh`)

Re-run the installer with the target ref; it keeps `.env`, the project registry and the data,
switches the checkout, pulls or builds, re-applies `up -d` and rewrites `ouo.service` for the
same compose files. Run it as root (`sudo`): the checkout belongs to root, so plain `git` in
`/opt/ouo` stops with `detected dubious ownership`.

```bash
sudo /opt/ouo/deploy/vm/install.sh --images --ref <tag or main>    # released images
sudo /opt/ouo/deploy/vm/install.sh --ref <tag or main>             # build from source
```

Verify through the public URL afterwards (`deploy/vm/README.md`, "Operate": `smoke.sh` against
`https://<otel host>`).

Compare the `.env` next to the compose file against `deploy/compose/.env.example` of the new
release; new variables have defaults, but a renamed variable is listed under `Breaking` in its
component's changelog and must be updated before `up -d`.

**Upgrading from an install that ran rum-api** (before #208): the new compose files have no
`rum-api` or `grafana-plugin` service, and Grafana is stock. Replays stored by rum-api are not
migrated to Muninn ([ADR-0019](../adr/0019-collector-to-muninn.md)); they stay in rum-api's
volume until you remove it. Erasure moves to `ouo-erase` ([data-lifecycle.md](data-lifecycle.md)).
SDKs older than browser 0.4 and React Native 0.4 post replays to `:4319`, which has no receiver
any more: upgrade them to keep replay.

## 3. Helm path

The chart is published as `oci://ghcr.io/ouo11y/charts/ouo11y` (public, no login;
[ADR-0029](../adr/0029-helm-chart-ouo11y.md)); a checkout of the chart tag works the same
(use `deploy/helm/ouo11y` and drop `--version` below). Chart `ouo` 0.2.0 has no in-place upgrade
to `ouo11y`: install `ouo11y` as a new release. The package leaves out the example values
files (`values-kind.yaml`, `values-external-lgtm.yaml`, `values-ha-example.yaml`, excluded by
`.helmignore`): take them from the tag. The chart deploys the collector, Muninn, Grafana and, with
`lgtm.mode: bundled`, Loki, Tempo and Mimir. One `helm upgrade` moves them together; to keep
the order of section 1 (Muninn before the collector), bump `muninn.image.tag` in one upgrade and
`collector.image.tag` in the next.

```bash
helm diff upgrade ouo11y oci://ghcr.io/ouo11y/charts/ouo11y --version <new chart> -n <namespace> -f my-values.yaml   # optional, helm-diff plugin
helm upgrade ouo11y oci://ghcr.io/ouo11y/charts/ouo11y --version <new chart> -n <namespace> -f my-values.yaml \
  --set muninn.image.tag=<muninn version> --set collector.image.tag=<collector version> \
  --rollback-on-failure --timeout 10m     # Helm 4; Helm 3: --atomic
kubectl -n <namespace> rollout status deploy/ouo11y-muninn
kubectl -n <namespace> rollout status deploy/ouo11y-collector
kubectl -n <namespace> rollout status deploy/ouo11y-grafana
```

- `--rollback-on-failure` (Helm 4; `--atomic` in Helm 3) rolls the release back automatically
  if a pod does not become ready.
- Image tags default from `values.yaml` (`collector.image.tag`, `muninn.image.tag`, `grafana.image.tag`); pin them
  in your values file so an `upgrade` with an unchanged chart does not move them.
- Bundled LGTM (`lgtm.bundled`): Loki, Tempo and Mimir versions come from the chart; read their
  upstream upgrade notes when the chart bumps them. External LGTM (`values-external-lgtm.yaml`):
  nothing in this chart touches your stores.
- Grafana's SQLite database lives on the Grafana PVC and is upgraded in place by Grafana itself;
  it is **not** downgradeable across Grafana major versions, so take the backup from section 1
  before a Grafana major bump.

## 4. Stored data versions

- **Muninn store layout.** Muninn writes `schema.json` at the root of its store with the highest
  layout version it has written, and **refuses to start** on a store with a newer layout than it
  knows ([spec](../specs/muninn.md) section 6.2). Every other object is create-only and never
  rewritten by an upgrade. So an older Muninn never half-reads newer data; roll forward instead.
- **Replay formats.** Muninn stores each chunk with its `ouo.replay.format` (`rrweb/2`,
  `ouo-frames/3`, `ouo-video/1`, `ouo-wireframe/1`) and stores any format opaquely: a new format
  needs no Muninn upgrade, only a player that plays it (`@ouo11y/kit`; the formats each kit line
  plays are in [`../compatibility.md`](../compatibility.md)). Upgrade the kit in your plugin
  before the SDKs that emit a new format.
- **Native frames `schema_version`.** The iOS frames chunk carries an integer `schema_version`
  ([`../specs/mobile-replay.md`](../specs/mobile-replay.md)); the values each side reads or emits
  are the "Replay schema" table of [`../compatibility.md`](../compatibility.md). Raising it is a
  breaking change for stored data and comes with an upgrade note in the changelog.

## 5. Rollback

- **Compose:** put the previous `OUO_*_VERSION` back in `.env` and `up -d` (released images), or
  check out the previous release and rebuild (from source). Data volumes are untouched by an
  upgrade, so a rollback works unless the newer Muninn raised its store layout (section 4): then
  the older Muninn refuses to start, and you fix forward. Restore the Grafana volume from the
  backup if Grafana itself was downgraded across a major version.
- **Helm:** `helm rollback ouo <revision> -n <namespace>` (revision from `helm history`). With
  `--rollback-on-failure` / `--atomic` the failed upgrade already rolled back. PVCs are kept
  across rollbacks.
- **SDKs:** pin the previous version in the application's `package.json` / `Package.swift`
  and redeploy the app. Sessions started by the newer SDK remain readable.
- **Your plugin:** pin the previous `@ouo11y/kit` and `ouo-go` versions and rebuild it.
- Never roll back by deleting data. A Muninn that refuses to start on newer data is doing its
  job; move forward to the version that wrote the data instead.

## 6. After the upgrade

- `deploy/scripts/smoke.sh` (compose) or the chart's `NOTES.txt` checks (Helm): one trace, one
  log and one metric round trip with the project token; `wait-ready.sh` checks Muninn is ready.
- Open your plugin and check that sessions fill for the last hour and that an older session with
  a replay still plays.
- Record the upgrade (from, to, date, who, anything unexpected) in your operations log.

## 7. Rehearsals

The upgrade procedure was rehearsed on the MVP stack (2026-10-23: a VM install from 0.2.0 to
0.3.0 images and `helm upgrade` from chart 0.1.0 to 0.1.1 on kind; 2026-11-01: compose with the
released images across the replay schema 2 bump), with every replay byte-identical before and
after (`project/agents/platform-infra/reports/2026-10-23-8a-vm-upgrade-n12.html`,
`project/agents/release/reports/2026-11-01-qa-upgrade-m2-m3.html`). Those runs went through
rum-api. No upgrade has been rehearsed on the Muninn stack yet; the first one across two Muninn
releases is checklist N119.

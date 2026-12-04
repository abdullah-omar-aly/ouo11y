# Data lifecycle: retention, deletion, audit, sampling

How long ouo keeps each signal, how an operator deletes one user's or one project's data,
where every deletion is recorded, and how much is collected in the first place.

| Signal | Store | Default retention | Enforced by | Per project | Delete by user / project |
|---|---|---|---|---|---|
| Logs and RUM events | Loki | 720h (30 d) | Loki compactor (`retention_period`) | yes (`retention_stream` on `ouo_project_id`) | Loki delete API, sent by `ouo-erase` |
| Traces | Tempo | 336h (14 d) | Tempo backend scheduler + worker (`block_retention`) | no (single tenant) | `tempo-cli redact` with the trace ids `ouo-erase` lists (user); retention only (project) |
| Metrics | Mimir | 2160h (90 d) | Mimir compactor (`compactor_blocks_retention_period`) | no (single tenant) | not needed: metrics carry no user id; a project's series age out |
| Replays | Muninn (S3 or a directory) | 720h (30 d) | Muninn sweeper; S3 lifecycle rule on the object tag | yes (`retention.per_project`) | `ouo-erase`, at once |
| Debug files (source maps, dSYMs, R8 mappings) | Muninn | 8760h (1 year) from the last upload | Muninn sweeper | yes (`debug_files.retention.per_project`) | `ouo-erase project` |

Retention is counted from the data's own time for Loki, Tempo and Mimir, from a replay's newest
stored object for replays, and from the last upload for debug files. Loki removes expired chunks
from storage at compaction, but a running single binary can keep answering queries for them from
its in-process chunk cache until the cache turns over or Loki restarts (seen on 3.7.7).

## 1. Set the retention

| Deployment | Where | Keys |
|---|---|---|
| Compose (laptop, `ouo-env`) | `deploy/compose/.env` | `OUO_RETENTION_LOGS`, `OUO_RETENTION_TRACES`, `OUO_RETENTION_METRICS`, `OUO_RETENTION_REPLAYS`, `OUO_REPLAY_SWEEP_INTERVAL` |
| VM install | `/opt/ouo/deploy/compose/.env`, or `install.sh --retention logs=720h,traces=336h,metrics=2160h,replays=720h` | the compose keys |
| Helm | `values.yaml` | `retention.logs`, `retention.traces`, `retention.metrics`, `retention.projects`, `retention.loki.*` (bundled LGTM), `retention.replays`, `retention.sweepInterval` and `retention.projects.<id>.replays` (the chart's Muninn). With `muninn.enabled: false`, set replay retention in your Muninn's own config |

Values are Go durations in hours (`720h`). Loki refuses a retention below `24h`. `0` keeps
replays forever; Loki, Tempo and Mimir treat `0` as "no retention" too.

What each entry becomes:

| Signal | Config key it renders |
|---|---|
| logs | Loki `limits_config.retention_period` (with `compactor.retention_enabled: true`) |
| traces | Tempo 3.0 `backend_scheduler.provider.compaction.compaction.block_retention` and `backend_worker.compaction.block_retention` (keep them equal) |
| metrics | Mimir `limits.compactor_blocks_retention_period` |
| replays | Muninn `retention.default`, swept every `retention.sweep_interval` (`deploy/compose/muninn/config.yaml`) |

With `lgtm.mode: external` the chart renders none of the LGTM keys; set them in your Loki, Tempo
and Mimir deployments (the upstream `grafana/loki` chart: `loki.limits_config.retention_period`
and `loki.compactor.retention_enabled: true`; `grafana/tempo-distributed`: the two
`block_retention` keys; `grafana/mimir-distributed`: `mimir.structuredConfig.limits.compactor_blocks_retention_period`).
[existing-lgtm.md](existing-lgtm.md) lists what a shared Loki needs.

Apply: Helm rolls the pods on a config change (checksum annotations). Compose:
`deploy/envs/ouo-env up <env>` or, on a VM, `sudo systemctl restart ouo`.

### Per-project retention

- **Logs.** A `retention_stream` entry per project on the `ouo_project_id` stream label
  (promoted from the `ouo.project.id` resource attribute the collector stamps).
  Helm: `retention.projects.<id>.logs`. Compose and VM: `deploy/compose/loki/runtime.yaml`,
  which Loki reloads every 10 s:

  ```yaml
  overrides:
    fake:                      # Loki's tenant when auth_enabled is false
      retention_stream:
        - selector: '{ouo_project_id="ttltest"}'
          priority: 1
          period: 24h
  ```

- **Replays.** Muninn's `retention.per_project` (for example `{shop-web: 168h}`) in
  `deploy/compose/muninn/config.yaml`, then restart Muninn. Every key:
  `services/muninn/config.example.yaml`.
- **Debug files.** Muninn's `debug_files.retention.per_project`.
- **Traces and metrics** have no per-project retention: Tempo and Mimir run single-tenant
  in ouo. A project that needs a different trace retention needs its own tenant.

## 2. Replay retention in Muninn

Normative rules: [Muninn spec](../specs/muninn.md) sections 8, 9 and 13.4.

- **Sweeper.** Every `retention.sweep_interval` (default `1h`), Muninn deletes a replay as a
  whole, with a tombstone marked `retention`, when the newest object under its prefix is older
  than its project's retention. Debug files are swept in the same pass. The sweep is safe in
  several replicas and counted in `muninn.sweeper.deleted` (`ouo.project.id`, `reason`).
- **Tombstones.** A deleted replay keeps a `deleted.json` tombstone for `tombstone_ttl`
  (default 7 days), so a chunk that arrives late is not stored again. Reads of a tombstoned
  replay answer as if it does not exist.
- **S3 lifecycle rules.** On S3, Muninn tags every object `ouo-retention=<n>d` (the project's
  retention in whole days plus the days of `tombstone_ttl`), or `keep` for retention `0`.
  Muninn does not write bucket lifecycle rules: provision one expiration rule per tag value in
  use, as a safety net for when Muninn is down. On AWS:

  ```json
  {"Rules": [{
    "ID": "ouo-replays-37d", "Status": "Enabled",
    "Filter": {"And": {"Prefix": "muninn/", "Tags": [{"Key": "ouo-retention", "Value": "37d"}]}},
    "Expiration": {"Days": 37}
  }]}
  ```

  `aws s3api put-bucket-lifecycle-configuration --bucket <bucket> --lifecycle-configuration file://rules.json`
  (prefix `<prefix>/muninn/` with a storage prefix). MinIO:
  `mc ilm rule add --expire-days 37 --prefix muninn/ --tags "ouo-retention=37d" <alias>/<bucket>`.
  Do not put such a rule on `debug-files/` (its tags count from the first upload, not the
  last) or on `audit/` (never expires).

## 3. Delete by user, delete by project

Run `ouo-erase` (`go install github.com/ouo11y/ouo11y/libs/ouo-go/cmd/ouo-erase@latest`) from
inside the network, with the operator's credentials ([ADR-0026](../adr/0026-debug-files-and-erasure-without-rum-api.md)
section 5):

```bash
export MUNINN_ADMIN_TOKEN=...  # Muninn's auth.admin_token: the only token that deletes a project or writes audit records
ouo-erase user <user id> [--project <project id>] --reason <ticket> --actor dpo@example.com \
  --muninn-url http://muninn:3400 --loki-url http://loki:3100 --tempo-url http://tempo:3200 [--dry-run]
ouo-erase project <project id> --reason <ticket> --actor ops@example.com --muninn-url ... --loki-url ...
ouo-erase audit [--entry <id>] --muninn-url http://muninn:3400
```

`user` and `project` print the final audit record as JSON and exit 1 when anything failed.
Other flags: `--tenant` (multi-tenant backends), `--loki-delete-url` (Loki's compactor when it
is not `--loki-url`), `--loki-delete=false` (no Loki delete request), `--log-retention` (the
window searched and deleted, default `720h`: set it to Loki's retention). A Tempo bearer comes
from `OUO_TEMPO_TOKEN`; tokens never go on the command line.

What happens, in order:

1. A `started` record is written to Muninn. If that fails, nothing is deleted.
2. **Sessions.** Loki is asked for the distinct `(project, session)` pairs of every line of the
   subject, one day at a time over `--log-retention`. A user is matched on `enduser_id` (the
   browser SDK's `enduser.id`) or `user_id` (React Native and the Sentry bridge).
3. **Traces (user).** The sessions' trace ids are looked up in Tempo (`span.session.id`) before
   anything is deleted and kept in the record.
4. **Replays.** Each session's replays are deleted in Muninn at once, each with a tombstone.
   `ouo-erase project` calls Muninn's project delete, which also removes the project's debug
   files.
5. **Loki.** A delete request is submitted:
   `{service_name=~".+"} | ouo_project_id="<p>" | enduser_id="<u>" or user_id="<u>"`
   (without a project: `| ouo_project_id!=""`, so only lines that came through the ouo collector
   match, which matters in a Loki shared with other senders). Loki applies it after
   `compactor.delete_request_cancel_period` (24h by default, the window in which
   `DELETE /loki/api/v1/delete?request_id=` can cancel it); from then on queries no longer
   return the lines, and the next compaction rewrites the chunks without them
   (`deletion_mode: filter-and-delete`). Compose knobs: `OUO_LOKI_DELETE_CANCEL_PERIOD`,
   `OUO_LOKI_COMPACTION_INTERVAL`, `OUO_LOKI_RETENTION_DELETE_DELAY`; Helm: `retention.loki.*`.
   Status: `GET /loki/api/v1/delete` on Loki lists the requests (`received`, `processed`).
6. A `completed` (or `failed`) record with the counts and backend results is written.

- **The admin token stays with the operator.** Muninn's read token, which every plugin backend
  holds, cannot delete a project or write an audit record; keep `MUNINN_ADMIN_TOKEN` out of
  plugin backends.
- **A project delete can take minutes.** If `ouo-erase project` times out (Muninn gives it 10
  minutes), the run is recorded `failed`; run it again: the delete is idempotent and the second
  run finishes it.

**Tempo.** Tempo 3.0 has no delete API. It has trace **redaction**: `tempo-cli redact`
sends trace ids to the backend scheduler, which rewrites the blocks holding them (progress
at `/status/backendscheduler`). For a user deletion, run it with the ids from the record:

```bash
tempo-cli redact --tenant=single-tenant $(jq -r '.tempo.trace_ids[] | "--trace-id=" + .' record.json) <tempo>:9095
```

The tenant of ouo's single-tenant Tempo is `single-tenant`; the scheduler listens on the
gRPC port 9095 (compose: `docker run --rm --network ouo-<env>_default grafana/tempo-cli:3.0.3 redact ... tempo:9095`;
Helm: the Tempo pod's 9095). A redacted trace still answers `GET /api/v2/traces/<id>` with
200, but with an empty trace (`{"trace":{}}`), and a search no longer finds it.
Redaction by attribute arrives with Tempo 3.1; deleting a whole project's traces is not possible
in 3.0 beyond waiting for `block_retention`. Spans carry the user id, so keep the trace retention
as short as the product allows.

**Mimir.** Metrics carry no user or session id, so a user deletion does not touch them. A
project's series age out with `compactor_blocks_retention_period`.

**Grafana.** Dashboards and plugins read the stores above; nothing to delete there.

## 4. Audit records

`ouo-erase` writes its `started`, `completed` and `failed` records to Muninn
([spec](../specs/muninn.md) section 14) under `[<prefix>/]audit/<tenant>/<entry>/<status>.json`,
create-only: Muninn never updates or deletes them, and no retention applies. `ouo-erase audit`
lists them, oldest first.

**Tamper evidence exists only on S3 with Object Lock** (compliance mode) on the `audit/` prefix.
On Muninn's filesystem backend the records are plain create-only files that anyone with disk
access can edit or remove without a trace. The bucket lifecycle rules of section 2 never match
these objects.

Every replay delete is also sent to the collector as a log record (tenant, project, session,
replay, objects removed; Muninn spec MUN-44). The retention sweeper writes no audit record (it
is policy, not a request); its deletions are counted in `muninn.sweeper.deleted`.

## 5. Sampling

Less data collected is less data to keep and delete. Sampling is decided in the SDKs, per
session; a session that is not sampled sends only its errors (marked
`ouo.sampling.bypass=true`). The options and their rules are in each SDK's README:
`sdk/browser/README.md` ("Sessions and sampling") and `sdk/react-native/README.md`
("Sampling"). There is no server-side cap: the collector stores what the SDKs send, within its
per-project rate limit (`ouoratelimit`).

## 6. Verification

- Unit tests: `go test -race ./...` in `services/muninn` (retention sweep and S3 tags,
  delete and tombstone, project delete counts, debug-file retention, create-only audit entries) and in
  `libs/ouo-go` (`erase`: a user across sessions and in one project, a project, dry run, nothing
  deleted when the `started` record fails, a Loki failure keeping the other results).
- Live on 2026-11-15 (ouo-env with Muninn on MinIO, summary
  `project/agents/rum-api-retirement/summaries/2026-11-14-debug-files-and-erasure.md`):
  `ouo-erase project demo` removed 3 live replays and 5 debug files; with only the read token it
  stopped before deleting anything; `ouo-erase user` wrote its records and a real Loki accepted
  the delete request.
- Not yet run on the current stack: a user deletion followed through Loki compaction and
  `tempo-cli redact`, and S3 lifecycle rules expiring objects. Both were run on the MVP stack
  (2026-10-23) with the same Loki query and the same redaction; a rerun is checklist
  N119.

## Masking and legal templates

What a replay contains with the default masking, with screenshots: [masking-proof.md](masking-proof.md).
The data processing agreement template is legal material and lives outside this repository.

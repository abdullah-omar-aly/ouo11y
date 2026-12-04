# Run ouo on an existing Loki, Tempo and Mimir

This page is for a team that already runs Grafana's LGTM backends (its own Loki, Tempo and
Mimir, often behind its own OpenTelemetry Collectors) and wants ouo's data in them, not in a
second, bundled stack. ouo then deploys its collector (the public ingest edge), Muninn (replays
and debug files, [ADR-0019](../adr/0019-collector-to-muninn.md)) and, if you want it, a stock
Grafana. The page covers what the existing backends need, what changes for the data already in
them, and how each deployment path points at them. If you add the Loki settings the way shown
below, nothing changes for your existing data.

| Deployment | How |
|---|---|
| Helm | `lgtm.mode: external`, `-f deploy/helm/ouo11y/values-external-lgtm.yaml` (`deploy/helm/ouo11y/README.md`) |
| Compose / VM | `-f deploy/compose/compose.external.yaml` after the other compose files (section 7) |

## 1. What stays where

```
browsers, phones, backends ──OTLP──▶ ouo collector (public edge, ADR-0007)
                                       │ traces (gRPC), logs + metrics (HTTP)    │ replay chunks
                                       ▼                                         ▼ (routing/replay)
                your OTel collector ──▶ your Loki / Tempo / Mimir               Muninn (S3 or disk)
                                       ▲                                         ▲
             client plugin backend (ouo-go), ouo-erase, Grafana datasources ─────┘
```

- The **ouo collector stays the only public ingest** (ADR-0007). Project credentials, CORS,
  rate limits, `ouo.project.id` stamping, replay routing and the Sentry bridge all live there.
  Your collectors are a downstream hop. They are not an edge for ouo's SDKs.
- **Replays never reach Loki.** The collector routes the `ouo.replay.chunk` log records to
  Muninn, which keeps them in its own store. Their retention is Muninn's
  ([data-lifecycle.md](data-lifecycle.md), section 2).
- Readers of your Loki and Tempo:
  - a client's own plugin backend through `libs/ouo-go` (session list, health, funnels, vitals,
    session events, trace ids; [ADR-0025](../adr/0025-generic-libs-clients-own-plugin-and-access.md));
  - `ouo-erase` for deletions (section 2.3);
  - Grafana through its datasources (Explore, trace view).

## 2. Loki

### 2.1 Required (without these the readers find no sessions)

| Setting | Why |
|---|---|
| `schema_config` period with `store: tsdb`, `schema: v13` | structured metadata exists only on v13 / tsdb |
| `limits_config.allow_structured_metadata: true` (the 3.x default) | `session.id`, `enduser.id`, `trace_id`, `service.version` and every other ouo attribute land there |
| OTLP ingestion (`/otlp/v1/logs`, on by default in 3.x) | the ouo collector, or your collector, sends OTLP |
| the **additive** `otlp_config` below | the stream labels `ouo-go` and `ouo-erase` select on |

ouo's own bundled Loki (`deploy/compose/loki/config.yaml`) uses `ignore_defaults: true` and a
fixed label list. That suits a stack that holds only ouo data and wants as few labels as possible.
**Do not copy that block into a shared Loki.** `ignore_defaults: true` replaces Loki's default
resource-attribute list for every sender. New streams from your own services would lose their
`k8s_namespace_name`, `k8s_pod_name`, `service_instance_id`, `cloud_region` and similar labels,
and your queries and alerts on those labels would stop matching.

Add ouo's attributes instead. When `ignore_defaults` is false, Loki appends `attributes_config`
entries to its defaults:

```yaml
limits_config:
  allow_structured_metadata: true
  otlp_config:
    resource_attributes:
      # ignore_defaults: false (the default): Loki's own list (service.name, service.namespace,
      # service.instance.id, deployment.environment(.name), cloud.*, k8s.*, container.name)
      # keeps working for every sender.
      attributes_config:
        - action: index_label
          attributes:
            - ouo.platform
            - ouo.project.id
    log_attributes:
      - action: index_label
        attributes:
          - event.name
          - ouo.platform
```

Already have an `otlp_config`? Append the two entries to your `attributes_config` and
`log_attributes` lists. On a multi-tenant Loki, you can put the same block into the ouo
tenant's `overrides` in the runtime config, not the global `limits_config`.

The stream labels ouo uses (Loki writes `.` as `_`):

| Label | From | Used for |
|---|---|---|
| `service_name` | resource `service.name` (Loki default) | every query: `{service_name=~".+", ...}` |
| `deployment_environment_name` | resource `deployment.environment.name` (Loki default) | environment filters |
| `service_namespace` | resource `service.namespace` (Loki default) | Grafana Explore |
| `event_name` | log attribute `event.name` (the collector copies the OTLP `EventName` field into it) | session list, health, vitals, funnels: `event_name=~...` |
| `ouo_platform` | resource or log attribute `ouo.platform` (web, ios, android, react-native) | platform filters |
| `ouo_project_id` | resource `ouo.project.id`, stamped by the ouo collector from the project credential | project filters, per-project `retention_stream`, delete by project |

Everything else stays structured metadata, filtered after the selector (`| session_id="..."`,
`| enduser_id="..."`).

The cost to your Loki is small:
- `ouo_project_id` has one value per ouo project.
- `ouo_platform` has four values.
- `event_name` has the SDKs' fixed event set (a few dozen) plus your custom event names.

The `event.name` log-attribute rule also applies to your own services' logs. A service that sets
an `event.name` attribute (OTel events) gets an `event_name` label too.

To check, restart Loki, then:
- `GET /config`: under `limits_config.otlp_config.resource_attributes.attributes_config`, Loki's
  default list comes first, followed by the ouo entries.
- `GET /loki/api/v1/series?match[]={service_name="<one of your services>"}` returns the same label
  set as before.

Without the additive block, Loki still accepts ouo's logs, but `event_name`, `ouo_platform`
and `ouo_project_id` are only structured metadata. Selectors such as
`{service_name=~".+", event_name=~".+"}` then match no stream, so session lists, health and
funnels stay empty. Reads of one session (`| session_id=`) still work.

### 2.2 Retention and per-project retention

Loki's `retention_period` is your retention for ouo's logs too. Give `ouo-erase` the same value
(`--log-retention`, default `720h`): it sets how far back a deletion looks for the user's
sessions.
- Shorter than Loki's retention: deletion misses older sessions.
- Longer: costs only a few more empty queries.

To give one ouo project a shorter or longer retention, add a `retention_stream` on its label in
your Loki's limits or runtime overrides. It matches only ouo's streams, because only they carry
`ouo_project_id`:

```yaml
retention_stream:
  - selector: '{ouo_project_id="web-store"}'
    priority: 1
    period: 168h
```

### 2.3 Only for delete by user / project

`ouo-erase user` and `ouo-erase project` ([data-lifecycle.md](data-lifecycle.md), section 3)
submit a Loki delete request. Your Loki needs:

```yaml
compactor:
  retention_enabled: true            # deletes are applied by the retention pass
  delete_request_store: filesystem   # or your object store (s3, gcs, azure); Loki refuses to start without one
  # delete_request_cancel_period: 24h  (default; requests can be cancelled during it)
limits_config:
  deletion_mode: filter-and-delete   # hide the lines at query time, then rewrite the chunks
```

The compactor serves `POST /loki/api/v1/delete`: the `backend` target in simple-scalable mode,
`compactor` in microservices mode. The grafana/loki chart's gateway routes it. If your own
gateway or ingress forwards only queries, either:
- route `/loki/api/v1/delete` to the compactor as well, or
- point `ouo-erase` straight at the compactor (`--loki-delete-url`, env `OUO_LOKI_DELETE_URL`).

On a multi-tenant Loki, pass the tenant with `--tenant` (env `OUO_TENANT`); `ouo-erase` sends
it to Loki, Tempo and Muninn.

`GET /loki/api/v1/delete` lists the requests and their status. A request stays `received`
during `delete_request_cancel_period`, then becomes `processed` at the next compaction. Queries
stop returning the lines a minute or two after that, once the queriers refresh their cached
list of delete requests.

The delete query is always scoped to ouo's lines:
`{service_name=~".+"} | ouo_project_id="<project>" | enduser_id="<user>" or user_id="<user>"`,
or `| ouo_project_id!=""` when no project is given. Your own services' logs never match, even
when they carry a `user_id`.

Without compactor deletion, Loki answers `Retention is not enabled` or 404. In that case run
`ouo-erase` with `--loki-delete=false`: it still deletes the replays and lists the trace ids,
and the user's log lines stay until your retention removes them.

## 3. Tempo

| Setting | Why |
|---|---|
| OTLP gRPC receiver on the distributor (`distributor.receivers.otlp.protocols.grpc`) | the ouo collector exports traces over OTLP gRPC (`tempoOtlpGrpcEndpoint` / `OUO_EXTERNAL_OTLP_TRACES`); your collector's OTLP gRPC port works the same |
| `stream_over_http_enabled: true` | Grafana 11+ streams search and trace results over the HTTP port |
| TraceQL search on span attributes (default) | `ouo-go` and `ouo-erase` find a session's traces with `{ span.session.id = "..." }` |

Retention is your `block_retention` (Tempo 3.0: under `backend_scheduler.provider.compaction.compaction`
and `backend_worker.compaction`). Tempo has no delete API. A user deletion lists the user's trace
ids in its audit record; either age them out with the retention, or redact them with
`tempo-cli redact` ([data-lifecycle.md](data-lifecycle.md), section 3).

## 4. Mimir

Mimir receives, over OTLP/HTTP at `<mimir>/otlp`:
- the collector's self-metrics (`otelcol_*`, `ouo_ratelimit_rejected_total`)
- Muninn's metrics (`muninn_*`)
- your SDKs' metrics

Beyond OTLP ingestion (on by default), Mimir needs nothing for ouo. `ouo-go` does not query
Mimir. Grafana's `mimir` datasource does (Tempo's service map, the collector dashboards).

## 5. Your own OTel collectors in front

Point the three writes at your collector, and keep the read URLs on Loki, Tempo and Mimir:

| Signal | Helm | Compose |
|---|---|---|
| traces, OTLP gRPC `host:port` | `lgtm.external.tempoOtlpGrpcEndpoint` | `OUO_EXTERNAL_OTLP_TRACES` |
| logs, OTLP/HTTP base (`/v1/logs` is appended) | `lgtm.external.lokiOtlpUrl` | `OUO_EXTERNAL_OTLP_LOGS` |
| metrics, OTLP/HTTP base (`/v1/metrics` is appended) | `lgtm.external.mimirOtlpUrl` | `OUO_EXTERNAL_OTLP_METRICS` |

Replay chunks do not take this hop: the ouo collector sends them straight to Muninn.

Your collector needs an `otlp` receiver (gRPC and HTTP) and three pipelines:
- logs to Loki's OTLP endpoint (`otlp_http` to `http://<loki>/otlp`)
- traces to Tempo
- metrics to Mimir

These must pass through that hop unchanged:

- **Resource attributes**: `ouo.project.id` (the collector stamped it from the credential; do not
  overwrite or drop it), `ouo.platform`, `service.name`, `service.version`,
  `deployment.environment.name`.
- **Log records**: the `event.name` attribute (and the OTLP `EventName` field), `session.id`,
  `enduser.id`, `user.id`, `ouo.platform`, every `ouo.*` attribute, the body, the trace and
  span ids.
- **Spans**: `session.id`, and the parent link between the browser or app span and your backend's
  span.

Processors to check:
- `attributes`, `resource` or `transform` rules that delete unknown attributes or rewrite
  `service.*` or `deployment.environment.*`.
- A `filter` that drops logs without a known severity.
- `tail_sampling` or `probabilistic_sampler` on traces: a session's trace ids then cover only
  the sampled traces.
- `k8sattributes`: it tags ouo's data with the ouo collector pod's `k8s.*` attributes, and Loki's
  defaults turn those into labels on ouo's streams. That is harmless (a handful of values), but
  ouo's streams then split per collector pod.

Batch and memory-limiter processors are fine.

Tenants: by default your collector does not forward the ouo collector's `X-Scope-OrgID`. It
needs `include_metadata: true` on the receiver plus the `headers_setter` extension. In front of
a multi-tenant stack, it is usually your collector's own exporters that set the tenant.

Compose without `OUO_LGTM_TENANT_ID` sends that header with an **empty** value. A collector
whose `headers_setter` copies it `from_context` can pass the empty value on, and a multi-tenant
backend then refuses the data (no org id). Set `OUO_LGTM_TENANT_ID` in that setup, or have
your collector set the tenant itself.

## 6. Tenant, headers and authentication

| | collector | Grafana | `ouo-go` (client backend) | `ouo-erase` |
|---|---|---|---|---|
| `X-Scope-OrgID` | Helm `lgtm.external.tenantId`; compose `OUO_LGTM_TENANT_ID` | same values (datasource custom header) | `Loki.OrgID`, `Tempo.OrgID` | `--tenant` (`OUO_TENANT`) |
| other headers, basic auth | Helm `collector.configOverride`; compose, the exporters in `deploy/compose/external/collector.yaml` | your datasources | the `http.Client` it passes; `Tempo.Token` for a bearer | `OUO_TEMPO_TOKEN` for a Tempo bearer |

A single-tenant stack needs none of this: `auth_enabled: false` on Loki, multitenancy off on
Tempo and Mimir.

Keep basic-auth passwords and credential headers out of committed files: in Helm, put them in a
Secret of your own; compose reads them from `deploy/compose/.env`, which is gitignored.

## 7. Compose and VM

```bash
# deploy/compose/.env (see .env.example, section "Existing LGTM")
OUO_EXTERNAL_LOKI_URL=http://loki.example.internal:3100
OUO_EXTERNAL_TEMPO_URL=http://tempo.example.internal:3200
OUO_EXTERNAL_MIMIR_URL=http://mimir.example.internal:9009/prometheus
OUO_EXTERNAL_OTLP_TRACES=otelcol.example.internal:4317
OUO_EXTERNAL_OTLP_LOGS=http://otelcol.example.internal:4318
OUO_EXTERNAL_OTLP_METRICS=http://otelcol.example.internal:4318
```

```bash
docker compose -f deploy/compose/compose.yaml -f deploy/compose/compose.images.yaml \
  -f deploy/compose/compose.external.yaml up -d
```

What `compose.external.yaml` does:
- Moves the bundled `loki`, `tempo` and `mimir` services to the profile `bundled-lgtm`, so they
  do not start. Muninn and MinIO (replays) stay bundled.
- Starts the collector with a second config file, `deploy/compose/external/collector.yaml`,
  merged over `collector/config.yaml`. Only the three exporters and the self-metrics push change.
- Mounts `deploy/compose/external/datasources.yaml` into Grafana, with the same uids `loki`,
  `tempo` and `mimir`.

`deploy/scripts/wait-ready.sh` probes the backends from the host. Set `OUO_LOKI_URL`,
`OUO_TEMPO_URL` and `OUO_MIMIR_URL` in the same `.env`.

On a VM install (`deploy/vm`), add the file to the `docker compose` line of `ouo.service`.

## 8. Your own Grafana

1. Leave out ouo's Grafana: `grafana.enabled=false` (Helm), or drop the `grafana` service (compose).
2. Add a derived field `trace_id` to your Tempo datasource on your Loki datasource, for the
   log-to-trace links (example: `deploy/compose/grafana/provisioning/datasources/datasources.yaml`).
3. Sessions and replays are shown by a plugin you build on `ouo-go` and `@ouo11y/kit`
   ([ADR-0025](../adr/0025-generic-libs-clients-own-plugin-and-access.md)). Its backend reads
   your Loki and Tempo, and Muninn's private read API.

## 9. Verification

The Loki settings of section 2 (additive labels, compactor deletion scoped to ouo's lines, a
multi-tenant Loki) were verified on 2026-11-04 against a client-shaped stack: a single-tenant
Loki 3.7.7 with Loki's default OTLP labels, Tempo 3.0.3, Mimir 3.2.1 and an OTel Collector
contrib 0.160.0 in front of them. The client's own streams kept their label set, and a delete by
user removed only that user's lines. That run used the MVP reader (rum-api), and its harness was
removed with it. `ouo-go` and `ouo-erase` use the same selectors and the same delete query, but
the run has not been repeated on the current stack (checklist N119).

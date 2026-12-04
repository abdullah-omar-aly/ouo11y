# Muninn on Kubernetes (the `ouo11y` chart)

Learned while putting Muninn into the Helm chart on 2026-12-04 (ADR-0029, `project/agents/helm/summaries/2026-12-04-chart-ouo11y.md`).

- **Config with secrets.** Run Muninn with `-config.file=... -config.expand-env=true`. Put `${MUNINN_INGEST_TOKEN}` and `${MUNINN_READ_TOKEN:-}` in the ConfigMap and give the values as env from a Secret. An empty `:-` default turns the read or admin routes off (401) instead of failing at start.
- **Upload tokens per project.** Each project's token goes in `debug_files.upload_tokens` as `${MUNINN_UPLOAD_TOKEN_<PROJECT>}`. The project id is uppercased, and every character outside `A-Z0-9` becomes `_`.
- **S3 credentials are static only.** `internal/store/s3.go` uses minio `credentials.NewStaticV4`, so there is no instance role, IRSA or env chain. Empty keys send unsigned requests.
- **Filesystem backend.** One replica on a ReadWriteOnce PVC needs `strategy: Recreate`; a rolling update would deadlock on the volume. The image is distroless `nonroot` (65532), so set `fsGroup: 65532` for it to write the volume. `/tmp` must be an emptyDir when the root filesystem is read-only.
- **Own telemetry through the collector.** Set `OTEL_EXPORTER_OTLP_HEADERS=Authorization=Basic%20<base64 id:token>` (the space is written `%20`). Metrics then reach Mimir as `job="muninn"` every 15 s (`muninn_store_operation_duration_*`), not under a `service_name` label. Read routes produce no trace you can search for, so check Mimir, not Tempo.
- **Running `tests/e2e/muninn/run.mjs` against a cluster.** Its queue step calls `docker compose -p <p> stop|start muninn`. Put a `docker` shim first on PATH that runs `kubectl scale deploy/<release>-muninn --replicas=0|1`. After `start`, restart the port-forward: a forward to a Service stays bound to the pod it picked and dies with that pod.

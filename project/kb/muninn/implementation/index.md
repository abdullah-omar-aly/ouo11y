# Muninn: building it

What was learned building `services/muninn` and `deploy/compose/collector/config.muninn.yaml` (agent [muninn-build](../../../agents/muninn-build/index.md)). The design itself: [ADR-0019](../../../../docs/adr/0019-collector-to-muninn.md), [docs/specs/muninn.md](../../../../docs/specs/muninn.md), [collector-path/](../collector-path/index.md).

| Entry | What it answers |
|---|---|
| [collector-path-verified.md](collector-path-verified.md) | Which of the design's untested Collector points running the stack settled, and which are still open |
| [gzip-on-the-read-path.md](gzip-on-the-read-path.md) | Node `fetch`, Go's transport and Traefik decompress gzip chunks behind the reader's back; send `Accept-Encoding: gzip` |
| [build-notes.md](build-notes.md) | ocb and the `filestorage` module, minio-go create-only writes, the filesystem create-only recipe, the SDK's OTLP value types |
| [running-on-kubernetes.md](running-on-kubernetes.md) | Muninn in the `ouo11y` chart: env-expanded tokens, static-only S3 keys, Recreate on a PVC, its telemetry in Mimir, the e2e against a cluster |

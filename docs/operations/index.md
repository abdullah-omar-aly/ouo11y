# Operations

Operator-facing procedures. Install guides live next to the deployment files
(`deploy/README.md`, `deploy/helm/ouo11y/README.md`, `deploy/vm/`).

| File | Content |
|---|---|
| [upgrade.md](upgrade.md) | upgrade procedure for the compose and Helm paths (Muninn, collector, SDKs), stored data versions (Muninn store layout, replay formats), rollback (the component matrix is `../compatibility.md`) |
| [existing-lgtm.md](existing-lgtm.md) | run ouo on an existing Loki / Tempo / Mimir behind the customer's OTel collectors: required Loki settings (additive OTLP labels), delete by user with `ouo-erase`, Tempo, Mimir, retention, tenants, Helm / compose |
| [data-lifecycle.md](data-lifecycle.md) | retention per signal, Muninn's replay sweeper and S3 tags, delete by user / project with `ouo-erase`, audit records in Muninn, SDK sampling |
| [masking-proof.md](masking-proof.md) | what a web and an iOS replay contain with the default masking, live screen next to the stored replay, screenshots in `masking-proof/` |

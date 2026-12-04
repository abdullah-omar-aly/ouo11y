# ADR-0029 Helm chart `ouo11y`: renamed, public, and it deploys Muninn

Status: **proposed** (2026-12-04). Amends [ADR-0009](../adr-archive/0009-org-and-product-naming.md) section 4 (the chart kept the short name `ouo`) and the chart line of `docs/releasing.md` ("Everything published stays private", which listed the chart).

## 1. Context

- The chart `ouo` (`deploy/helm/ouo`, published as `oci://ghcr.io/ouo11y/charts/ouo`, last 0.2.0) was built for the MVP stack. After #208 removed rum-api and the plugin, it still defaulted to collector 0.5.0. That release has no `file_storage`, so the chart's own collector config could not start. It also did not deploy Muninn: an install needed a Muninn run by hand (checklist N118).
- On 2026-12-04 the founder deleted the published `charts/ouo` package and the `chart-v0.2.0` release, together with the rum-api, grafana and plugin leftovers, and asked for a new chart called `ouo11y`, public like the images.

## 2. Decision

1. **Name.** The chart is `ouo11y`: directory `deploy/helm/ouo11y`, `name: ouo11y` in `Chart.yaml`, published as `oci://ghcr.io/ouo11y/charts/ouo11y`. A chart is a published identifier like `@ouo11y/browser` and `ghcr.io/ouo11y/collector`, so it follows ADR-0009's published-name rule. Template helper names (`ouo.*`), labels (`app.kubernetes.io/part-of: ouo`) and value keys keep the short name, as code does. The recommended release name is `ouo11y`, which gives the resources `ouo11y-collector`, `ouo11y-muninn`, `ouo11y-grafana`, and so on.
2. **Public.** The chart package is public from its first push, like the container images. `helm install` needs no `helm registry login`.
3. **Muninn in the chart.** `muninn.enabled: true` (the default) deploys Muninn (`ghcr.io/ouo11y/muninn`) with its config, tokens and storage. The storage is a filesystem PVC for one replica, or S3 for several. The collector then points at it by itself. `muninn.enabled: false` keeps today's behaviour: an external Muninn at `muninn.endpoint`. Replay retention joins the other signals under `retention` (`retention.replays`, `retention.projects.<id>.replays`).
4. **Release line.** The release-please component stays `chart` with tags `chart-v<version>`, and the line continues at 0.3.0. The deleted `chart-v0.2.0` release and the `charts/ouo` package are not recreated. Open release PR #161 (chart 0.3.0 of `ouo`) is closed. release-please opens the next one from this change.

## 3. Why

- One name per published thing: `ouo11y` everywhere a user types it (npm, ghcr, Helm), `ouo` in code. The old exception for the chart gave users two names for one product.
- A chart that installs the whole replay path is what a pilot can run from the docs. Without Muninn in it, every Kubernetes install needed a second, undocumented deployment.
- Continuing the `chart` component avoids a release-please bootstrap and keeps `chart-v*` tags and the compatibility check (`compat-check.mjs`) as they are.

## 4. Consequences

- A cluster that runs chart `ouo` 0.2.0 cannot `helm upgrade` in place to `ouo11y`: the chart name, and so the resource names, change. Install `ouo11y` as a new release and move the data, or run both side by side and cut the SDKs over. The old package is gone, so 0.2.0 installs keep only what is already pulled.
- The debug-file upload route (Muninn spec 13.6, the one public Muninn route) has no Ingress in the chart yet: expose `PUT /api/v1/projects/*/debug-files/*` through your own ingress or gateway, which can restrict the method. The chart README says how.
- AGENTS.md's list of short names drops "the Helm chart `ouo`".

# Quickstarts

Small, standalone apps that show ouo end to end, from an empty folder to the trace in Grafana.
Each brings its own ouo stack, one folder per service. To run ouo for your own app from one
file, use [`deploy/compose/quickstart.yaml`](../../deploy/compose/quickstart.yaml).

| Quickstart | What it shows |
|---|---|
| [tiny-shop-otel](tiny-shop-otel/README.md) ([build it yourself](tiny-shop-otel/build-it-yourself-guide.md)) | Tiny Shop with no ouo SDK in the browser: OpenTelemetry JS, rrweb and web-vitals by hand, sending exactly what ouo reads; the same crashed session and cross-service trace |

## Writing a quickstart

The rules every quickstart follows (shape, paths, the stack one folder per service, image
versions, packages, readable telemetry, embeds, verification) are in
[index.md, "Rules for every quickstart"](index.md#rules-for-every-quickstart).
[tiny-shop-otel](tiny-shop-otel/build-it-yourself-guide.md) is the reference.

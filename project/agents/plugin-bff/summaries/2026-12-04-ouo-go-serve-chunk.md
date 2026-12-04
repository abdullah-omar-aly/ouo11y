# 2026-12-04 `ouo-go`: `ServeChunk`, chunks gzip'd on the way to the browser

Branch `claude/ouo-go-chunk-gzip`, cut from `origin/main` at `8cc1a3f`. Companion to the kit PR of the same day (PR #230, summary `2026-12-04-kit-pilot-port.md`).

## Why

A pilot client's plugin served replay chunks from `Muninn.Chunk`, which returns the body decompressed. Sent as it was, an `rrweb/2` chunk of about 130 KB stored went out as about 1.1 MB (around 11 s over a VPN); Grafana passes a plugin's `Content-Encoding` through and does not compress plugin answers. The client added gzip in its handler. Every client serving chunks needs the same, so it is in `ouo-go` now.

## What was done

- `ouogo.ServeChunk(w, r, *ChunkBytes)` (`serve.go`): `Content-Type: application/octet-stream`, `Vary: Accept-Encoding`; gzip (best speed, streamed) when `Accept-Encoding` lists `gzip` or `*` with q above 0 (explicit `gzip` wins over `*`); bodies under 1 KiB and clients without gzip get the body with `Content-Length`. Caching and access stay the caller's. Over the client's version: `*`, several headers, and `q=0.0` read correctly; streamed instead of buffered.
- README row.

## Verified, and how

`go test ./...` (10 cases: accepted, q values, refused, `*`, two headers, none, identity, small body; gzip'd output decodes to the input) and `go vet ./...` in `libs/ouo-go`. `lychee --offline` clean.

## Next

Review by a second session; the founder merges. Tag `libs/ouo-go/v0.3.0` at the next checkpoint (ouo-go is tagged by hand).

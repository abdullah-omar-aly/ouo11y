package ouogo

import (
	"compress/gzip"
	"net/http"
	"strconv"
	"strings"
)

// ServeChunk writes a chunk's body (from Muninn.Chunk) as the answer to r, gzip'd when the
// client accepts gzip. Muninn stores chunks compressed and Muninn.Chunk hands the body over
// decompressed: an rrweb/2 chunk written as it is went out about 9 times its stored size.
// Grafana passes a plugin's Content-Encoding through and does not compress plugin answers
// itself.
//
// It sets Content-Type (application/octet-stream) and Vary: Accept-Encoding; caching headers
// and who may read the chunk are the caller's. Bodies under 1 KiB are sent as they are.
func ServeChunk(w http.ResponseWriter, r *http.Request, c *ChunkBytes) {
	h := w.Header()
	h.Set("Content-Type", "application/octet-stream")
	h.Add("Vary", "Accept-Encoding")
	if len(c.Body) < 1024 || !acceptsGzip(r.Header.Values("Accept-Encoding")) {
		h.Set("Content-Length", strconv.Itoa(len(c.Body)))
		_, _ = w.Write(c.Body)
		return
	}
	h.Set("Content-Encoding", "gzip")
	h.Del("Content-Length")
	zw, _ := gzip.NewWriterLevel(w, gzip.BestSpeed) // a valid level: no error
	_, _ = zw.Write(c.Body)
	_ = zw.Close()
}

// acceptsGzip reads Accept-Encoding headers: gzip (or *) listed with a q above 0. gzip named
// explicitly wins over *.
func acceptsGzip(headers []string) bool {
	star := false
	for _, h := range headers {
		for _, part := range strings.Split(h, ",") {
			name, params, _ := strings.Cut(strings.TrimSpace(part), ";")
			name = strings.ToLower(strings.TrimSpace(name))
			if name != "gzip" && name != "*" {
				continue
			}
			ok := qAbove0(params)
			if name == "gzip" {
				return ok
			}
			star = ok
		}
	}
	return star
}

// qAbove0 reads a coding's parameters: no q, or a q that parses above 0.
func qAbove0(params string) bool {
	for _, p := range strings.Split(params, ";") {
		k, v, _ := strings.Cut(strings.TrimSpace(p), "=")
		if strings.EqualFold(strings.TrimSpace(k), "q") {
			q, err := strconv.ParseFloat(strings.TrimSpace(v), 64)
			return err == nil && q > 0
		}
	}
	return true
}

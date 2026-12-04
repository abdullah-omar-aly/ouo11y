package ouogo

import (
	"bytes"
	"compress/gzip"
	"io"
	"net/http"
	"net/http/httptest"
	"strconv"
	"testing"
)

func TestServeChunk(t *testing.T) {
	big := bytes.Repeat([]byte(`{"type":3,"timestamp":1764000000000,"data":{"source":1}}`+"\n"), 200)
	cases := []struct {
		name   string
		accept []string
		body   []byte
		gzip   bool
	}{
		{"gzip accepted", []string{"gzip, deflate, br"}, big, true},
		{"gzip with q", []string{"br;q=1.0, gzip;q=0.8"}, big, true},
		{"gzip refused", []string{"gzip;q=0, br"}, big, false},
		{"gzip refused as q=0.000", []string{"gzip; q=0.000"}, big, false},
		{"star", []string{"*"}, big, true},
		{"star but gzip refused", []string{"*, gzip;q=0"}, big, false},
		{"two headers", []string{"br", "GZIP"}, big, true},
		{"no header", nil, big, false},
		{"identity only", []string{"identity"}, big, false},
		{"small body", []string{"gzip"}, []byte("tiny"), false},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			r := httptest.NewRequest(http.MethodGet, "/chunks/0", nil)
			for _, a := range c.accept {
				r.Header.Add("Accept-Encoding", a)
			}
			w := httptest.NewRecorder()
			ServeChunk(w, r, &ChunkBytes{Format: "rrweb/2", Body: c.body})
			res := w.Result()
			if got := res.Header.Get("Content-Type"); got != "application/octet-stream" {
				t.Errorf("Content-Type %q", got)
			}
			if got := res.Header.Get("Vary"); got != "Accept-Encoding" {
				t.Errorf("Vary %q", got)
			}
			body := w.Body.Bytes()
			if gz := res.Header.Get("Content-Encoding") == "gzip"; gz != c.gzip {
				t.Fatalf("gzip %v, want %v", gz, c.gzip)
			}
			if c.gzip {
				if got := res.Header.Get("Content-Length"); got != "" {
					t.Errorf("Content-Length %q on a gzip'd answer", got)
				}
				if len(body) >= len(c.body)/4 {
					t.Errorf("gzip'd to %d bytes of %d", len(body), len(c.body))
				}
				zr, err := gzip.NewReader(bytes.NewReader(body))
				if err != nil {
					t.Fatal(err)
				}
				if body, err = io.ReadAll(zr); err != nil {
					t.Fatal(err)
				}
			} else if got := res.Header.Get("Content-Length"); got != strconv.Itoa(len(c.body)) {
				t.Errorf("Content-Length %q", got)
			}
			if !bytes.Equal(body, c.body) {
				t.Errorf("body differs: %d bytes, want %d", len(body), len(c.body))
			}
		})
	}
}

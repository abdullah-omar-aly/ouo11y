package ouosentryreceiver

import (
	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"
	"testing"
	"time"
)

const (
	phone     = "203.0.113.7,10.0.1.3" // origin key: X-Forwarded-For chain + peer, behind nginx
	otherNet  = "198.51.100.9,10.0.1.3"
	appUserID = "13639" // the app's own user id: what replay_event.user.id carries once logged in
	sidOther  = "0c0b0a09080706050403020100ffeedd"
)

func (x *tx) lost() []rec {
	var out []rec
	for _, r := range x.records() {
		if r.name == eventReplayLost {
			out = append(out, r)
		}
	}
	return out
}

// expire makes every held segment past its hold and flushes them.
func (x *tx) expire(t *testing.T) {
	t.Helper()
	x.r.pending.mu.Lock()
	for k, l := range x.r.pending.segs {
		for i := range l {
			l[i].until = time.Now().Add(-time.Second)
		}
		x.r.pending.segs[k] = l
	}
	x.r.pending.mu.Unlock()
	x.r.flushPending(t.Context())
}

// A logged-in user's replay: replay user.id is the app's id, the session's
// did the installation id. Nothing links them but the network origin.
func TestReplayLinkedByOrigin(t *testing.T) {
	x := newMuninnTx(t)
	x.sendFrom(t, phone, hdr("sentry.cocoa"), item("session", session(sid1, true, "ok", 0, "2026-10-14T10:00:00Z")))
	x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem(replay, 0, 1791972000000, appUserID))
	// Later segments resolve by the replay id the first one taught, from any network.
	x.sendFrom(t, otherNet, hdr("sentry.cocoa"), replayItem(replay, 1, 1791972005000, appUserID))
	cs := x.muninnChunks(t)
	if len(cs) != 2 {
		t.Fatalf("chunks: %d, lost: %+v", len(cs), x.lost())
	}
	for _, c := range cs {
		if c.attrs["session.id"] != sid1 {
			t.Errorf("chunk session: %v", c.attrs["session.id"])
		}
	}
	if l := x.lost(); len(l) != 0 {
		t.Errorf("lost records: %+v", l)
	}
}

// Two sessions from one origin both cover the replay start: never guess.
func TestReplayAmbiguousOrigin(t *testing.T) {
	x := newMuninnTx(t)
	x.sendFrom(t, phone, hdr("sentry.cocoa"), item("session", session(sid1, true, "ok", 0, "2026-10-14T10:00:00Z")))
	s2 := session(sidOther, true, "ok", 0, "2026-10-14T10:00:00Z")
	s2["did"] = "installation-0002"
	x.sendFrom(t, phone, hdr("sentry.cocoa"), item("session", s2))
	x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem(replay, 0, 1791972000000, appUserID))
	if cs := x.muninnChunks(t); len(cs) != 0 {
		t.Fatalf("ambiguous replay was linked: %+v", cs)
	}
	x.expire(t)
	l := x.lost()
	if len(l) != 1 || l[0].attrs["ouo.replay.lost.reason"] != replayAmbiguous || l[0].attrs["ouo.replay.id"] != replay ||
		l[0].attrs["ouo.replay.sequence"] != int64(0) || l[0].attrs["user.id"] != appUserID ||
		l[0].attrs["ouo.sentry.release"] != "com.acme.store@2.3.0+45" {
		t.Errorf("lost: %+v", l)
	}
}

// No session from that origin, or one of another release: lost, and said so.
func TestReplayNoSession(t *testing.T) {
	for name, send := range map[string]func(x *tx){
		"other origin": func(x *tx) {
			x.sendFrom(t, otherNet, hdr("sentry.cocoa"), item("session", session(sid1, true, "ok", 0, "2026-10-14T10:00:00Z")))
		},
		"other release": func(x *tx) {
			s := session(sid1, true, "ok", 0, "2026-10-14T10:00:00Z")
			s["attrs"] = map[string]any{"release": "com.acme.store@2.2.0+40", "environment": "production"}
			x.sendFrom(t, phone, hdr("sentry.cocoa"), item("session", s))
		},
	} {
		t.Run(name, func(t *testing.T) {
			x := newMuninnTx(t)
			send(x)
			x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem(replay, 0, 1791972000000, appUserID))
			x.expire(t)
			if cs := x.muninnChunks(t); len(cs) != 0 {
				t.Fatalf("linked: %+v", cs)
			}
			if l := x.lost(); len(l) != 1 || l[0].attrs["ouo.replay.lost.reason"] != replayNoSession {
				t.Errorf("lost: %+v", l)
			}
		})
	}
}

// The user-id rule still wins when it matches (anonymous users: user.id is
// the installation id), whatever the origin.
func TestReplayLinkedByUserIDFirst(t *testing.T) {
	x := newMuninnTx(t)
	x.sendFrom(t, phone, hdr("sentry.cocoa"), item("session", session(sid1, true, "ok", 0, "2026-10-14T10:00:00Z")))
	x.sendFrom(t, otherNet, hdr("sentry.cocoa"), replayItem(replay, 0, 1791972000000, device))
	if cs := x.muninnChunks(t); len(cs) != 1 || cs[0].attrs["session.id"] != sid1 {
		t.Fatalf("chunks: %+v", cs)
	}
}

// A session that already holds a replay is no candidate for another one.
func TestReplayOriginSkipsSessionWithReplay(t *testing.T) {
	x := newMuninnTx(t)
	x.sendFrom(t, phone, hdr("sentry.cocoa"), item("session", session(sid1, true, "ok", 0, "2026-10-14T10:00:00Z")))
	x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem(replay, 0, 1791972000000, appUserID))
	x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem("f1f2f3f4f5f6f7f8f9e0e1e2e3e4e5e6", 0, 1791972060000, appUserID))
	x.expire(t)
	if cs := x.muninnChunks(t); len(cs) != 1 {
		t.Fatalf("chunks: %d", len(cs))
	}
	if l := x.lost(); len(l) != 1 || l[0].attrs["ouo.replay.lost.reason"] != replayNoSession {
		t.Errorf("lost: %+v", l)
	}
}

// Every segment is counted: received, how it was linked or held, and one
// terminal outcome.
func TestReplayOutcomeCounters(t *testing.T) {
	x := newMuninnTx(t)
	reader := sdkmetric.NewManualReader()
	x.r.replaySegs, _ = sdkmetric.NewMeterProvider(sdkmetric.WithReader(reader)).Meter("t").Int64Counter("ouo_sentry_replay_segments_total")
	x.sendFrom(t, phone, hdr("sentry.cocoa"), item("session", session(sid1, true, "ok", 0, "2026-10-14T10:00:00Z")))
	x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem(replay, 0, 1791972000000, appUserID))
	x.sendFrom(t, otherNet, hdr("sentry.cocoa"), replayItem("f1f2f3f4f5f6f7f8f9e0e1e2e3e4e5e6", 0, 1791972000000, appUserID))
	x.expire(t)
	var rm metricdata.ResourceMetrics
	if err := reader.Collect(t.Context(), &rm); err != nil {
		t.Fatal(err)
	}
	got := map[string]int64{}
	for _, sm := range rm.ScopeMetrics {
		for _, m := range sm.Metrics {
			for _, dp := range m.Data.(metricdata.Sum[int64]).DataPoints {
				o, _ := dp.Attributes.Value("outcome")
				got[o.AsString()] += dp.Value
			}
		}
	}
	want := map[string]int64{replayReceived: 2, replayLinkedOrigin: 1, replaySent: 1, replayHeld: 1, replayNoSession: 1}
	for k, v := range want {
		if got[k] != v {
			t.Errorf("%s = %d, want %d (all: %v)", k, got[k], v, got)
		}
	}
	if len(got) != len(want) {
		t.Errorf("outcomes: %v", got)
	}
}

package ouosentryreceiver

import (
	"encoding/json"
	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"
	"testing"
	"time"
)

const (
	phone     = "203.0.113.7,10.0.1.3" // a phone behind nginx (X-Forwarded-For chain + peer)
	otherNet  = "198.51.100.9,10.0.1.3"
	appUserID = "13639" // the app's own user id: what replay_event.user.id carries once logged in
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

// expireSeq ends the hold of the held segments with this segment id only.
func (x *tx) expireSeq(t *testing.T, seq int) {
	t.Helper()
	x.r.pending.mu.Lock()
	for _, l := range x.r.pending.segs {
		for i := range l {
			if l[i].seg.event.SegmentID == seq {
				l[i].until = time.Now().Add(-time.Second)
			}
		}
	}
	x.r.pending.mu.Unlock()
	x.r.flushPending(t.Context())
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

// A keyed replay keeps its key when its session becomes known later (review of
// PR 226): segment 0 expired and was keyed, segment 1 was still held when an
// error envelope linked the replay id to the session.
func TestReplayKeyedStaysKeyed(t *testing.T) {
	x := newMuninnTx(t)
	x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem(replay, 0, 1791972000000, appUserID))
	x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem(replay, 1, 1791972005000, appUserID))
	x.expireSeq(t, 0) // segment 0 is keyed by the replay id, segment 1 still waits
	x.sendFrom(t, phone, hdr("sentry.cocoa"), item("session", session(sid1, true, "ok", 0, "2026-10-14T10:00:00Z")))
	x.sendFrom(t, phone, hdr("sentry.cocoa"),
		item("event", map[string]any{"event_id": "e1", "level": "error", "message": "x", "contexts": map[string]any{"replay": map[string]any{"replay_id": replay}}}),
		item("session", session(sid1, false, "ok", 1, "2026-10-14T10:00:05Z")))
	x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem(replay, 2, 1791972010000, appUserID))
	x.expire(t)
	cs := x.muninnChunks(t)
	if len(cs) != 3 {
		t.Fatalf("chunks: %d", len(cs))
	}
	for _, c := range cs {
		if c.attrs["session.id"] != replay {
			t.Errorf("segment %v under %v, want the replay id", c.attrs["ouo.replay.sequence"], c.attrs["session.id"])
		}
	}
}

// A logged-in user's replay: replay user.id is the app's id, the session's
// did the installation id. No id proves the session, so the replay is keyed by
// its own replay id (rule 6a), never dropped and never guessed.
func TestReplayKeyedByReplayID(t *testing.T) {
	x := newMuninnTx(t)
	x.sendFrom(t, phone, hdr("sentry.cocoa"), item("session", session(sid1, true, "ok", 0, "2026-10-14T10:00:00Z")))
	x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem(replay, 0, 1791972000000, appUserID))
	x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem(replay, 1, 1791972005000, appUserID))
	if cs := x.muninnChunks(t); len(cs) != 0 {
		t.Fatalf("emitted before the hold ended: %d", len(cs))
	}
	x.expire(t)
	// A later segment of a keyed replay follows at once, from any network.
	x.sendFrom(t, otherNet, hdr("sentry.cocoa"), replayItem(replay, 2, 1791972010000, appUserID))
	cs := x.muninnChunks(t)
	if len(cs) != 3 {
		t.Fatalf("chunks: %d", len(cs))
	}
	for _, c := range cs {
		if c.attrs["session.id"] != replay {
			t.Errorf("chunk %v keyed by %v, want the replay id", c.attrs["ouo.replay.sequence"], c.attrs["session.id"])
		}
	}
	if l := x.lost(); len(l) != 0 {
		t.Errorf("lost records: %+v", l)
	}
}

// The user-id rule still links when it can prove the session (a phone that is
// not logged in: user.id is the installation id).
func TestReplayLinkedByUserIDStill(t *testing.T) {
	x := newMuninnTx(t)
	x.sendFrom(t, phone, hdr("sentry.cocoa"), item("session", session(sid1, true, "ok", 0, "2026-10-14T10:00:00Z")))
	x.sendFrom(t, otherNet, hdr("sentry.cocoa"), replayItem(replay, 0, 1791972000000, device))
	if cs := x.muninnChunks(t); len(cs) != 1 || cs[0].attrs["session.id"] != sid1 {
		t.Fatalf("chunks: %+v", cs)
	}
}

// A session that already holds a replay: the second replay is its own
// session, not dropped (was replay_conflict).
func TestReplayConflictKeyedByReplayID(t *testing.T) {
	x := newMuninnTx(t)
	other := "f1f2f3f4f5f6f7f8f9e0e1e2e3e4e5e6"
	x.sendFrom(t, phone, hdr("sentry.cocoa"), item("session", session(sid1, true, "ok", 0, "2026-10-14T10:00:00Z")))
	x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem(replay, 0, 1791972000000, device))
	x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem(other, 0, 1791972060000, device))
	x.expire(t)
	cs := x.muninnChunks(t)
	if len(cs) != 2 || cs[0].attrs["session.id"] != sid1 || cs[1].attrs["session.id"] != other {
		t.Fatalf("chunks: %+v", cs)
	}
}

// A segment without video is the one replay loss left: counted and recorded.
func TestReplayIncompleteIsLost(t *testing.T) {
	x := newMuninnTx(t)
	ev, _ := json.Marshal(map[string]any{"type": "replay_event", "replay_id": replay, "segment_id": 0, "replay_type": "session",
		"timestamp": 1791972005.0, "user": map[string]any{"id": appUserID}, "release": "com.acme.store@2.3.0+45"})
	x.sendFrom(t, phone, hdr("sentry.cocoa"), binItem("replay_video", msgpackMap([][2][]byte{{[]byte("replay_event"), ev}})))
	if l := x.lost(); len(l) != 1 || l[0].attrs["ouo.replay.lost.reason"] != replayIncomplete || l[0].attrs["user.id"] != appUserID {
		t.Errorf("lost: %+v", l)
	}
}

// Every segment is counted: received, how it was keyed or held, and one
// terminal outcome.
func TestReplayOutcomeCounters(t *testing.T) {
	x := newMuninnTx(t)
	reader := sdkmetric.NewManualReader()
	x.r.replaySegs, _ = sdkmetric.NewMeterProvider(sdkmetric.WithReader(reader)).Meter("t").Int64Counter("ouo_sentry_replay_segments_total")
	x.sendFrom(t, phone, hdr("sentry.cocoa"), item("session", session(sid1, true, "ok", 0, "2026-10-14T10:00:00Z")))
	x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem(replay, 0, 1791972000000, device))
	x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem("f1f2f3f4f5f6f7f8f9e0e1e2e3e4e5e6", 0, 1791972000000, appUserID))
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
	want := map[string]int64{replayReceived: 2, replayLinkedUserID: 1, replayHeld: 1, replayKeyedReplayID: 1, replaySent: 2}
	for k, v := range want {
		if got[k] != v {
			t.Errorf("%s = %d, want %d (all: %v)", k, got[k], v, got)
		}
	}
	if len(got) != len(want) {
		t.Errorf("outcomes: %v", got)
	}
}

// Records under a replay id are tagged replay_only, so readers leave them out
// of session counts and crash-free (Ziad 2026-11-29, tag and skip); a replay
// linked to its Sentry session carries no tag.
func TestReplayKeyedTaggedReplayOnly(t *testing.T) {
	x := newMuninnTx(t)
	x.sendFrom(t, phone, hdr("sentry.cocoa"), item("session", session(sid1, true, "ok", 0, "2026-10-14T10:00:00Z")))
	x.sendFrom(t, phone, hdr("sentry.cocoa"), replayItem(replay, 0, 1791972000000, appUserID))
	x.expire(t)
	var taps int
	for _, r := range x.records() {
		if r.attrs["session.id"] != replay {
			continue
		}
		if r.name == eventUITap {
			taps++
		}
		if r.attrs[attrSessionKind] != sessionReplayOnly {
			t.Errorf("%s under the replay id: kind %v", r.name, r.attrs[attrSessionKind])
		}
	}
	if taps != 1 {
		t.Fatalf("breadcrumb taps under the replay id: %d", taps)
	}
	for _, c := range x.muninnChunks(t) {
		if c.attrs[attrSessionKind] != sessionReplayOnly {
			t.Errorf("chunk kind %v", c.attrs[attrSessionKind])
		}
	}

	y := newMuninnTx(t)
	y.sendFrom(t, phone, hdr("sentry.cocoa"), item("session", session(sid1, true, "ok", 0, "2026-10-14T10:00:00Z")))
	y.sendFrom(t, otherNet, hdr("sentry.cocoa"), replayItem(replay, 0, 1791972000000, device))
	for _, r := range y.records() {
		if _, ok := r.attrs[attrSessionKind]; ok {
			t.Errorf("linked %s tagged %v", r.name, r.attrs[attrSessionKind])
		}
	}
}

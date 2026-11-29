package ouosentryreceiver // import "github.com/ouo11y/ouo11y/collector/receiver/ouosentryreceiver"

import (
	"context"

	"go.opentelemetry.io/collector/client"
	"go.opentelemetry.io/collector/pdata/pcommon"
	"go.opentelemetry.io/collector/pdata/plog"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric"
	"go.uber.org/zap"
)

// eventReplayLost is the record a lost replay segment leaves in the logs
// pipeline, so a loss is never silent: the replay id, the segment, why it was
// lost and what the bridge knew (release, user id, platform) to look it up in
// Sentry. One record per lost segment; segment 0 lost means the replay never
// shows in Muninn.
const eventReplayLost = "ouo.replay.lost"

func (r *sentryReceiver) replayOutcome(ctx context.Context, j job, outcome string) {
	if r.replaySegs == nil {
		return
	}
	r.replaySegs.Add(ctx, 1, metric.WithAttributes(
		attribute.String("ouo.project.id", j.project.OuoProjectID),
		attribute.String("outcome", outcome)))
}

// replayLost counts the terminal outcome and emits an ouo.replay.lost record.
func (r *sentryReceiver) replayLost(ctx context.Context, j job, seg *replaySegment, reason string) {
	r.replayOutcome(ctx, j, reason)
	logsNext, _ := r.consumers()
	if logsNext == nil {
		return
	}
	project := j.project.OuoProjectID
	ld := plog.NewLogs()
	rl := ld.ResourceLogs().AppendEmpty()
	ra := rl.Resource().Attributes()
	if seg.resource != (pcommon.Map{}) {
		seg.resource.CopyTo(ra)
	}
	ra.PutStr("service.name", firstString(j.project.ServiceName, replayServiceName))
	ra.PutStr(attrProjectID, project)
	sl := rl.ScopeLogs().AppendEmpty()
	sl.Scope().SetName(scopeName)
	lr := sl.LogRecords().AppendEmpty()
	lr.SetEventName(eventReplayLost)
	at := firstTime(seg.startedAt, seg.event.Timestamp.Time, j.receivedAt)
	lr.SetTimestamp(pcommon.NewTimestampFromTime(at))
	lr.SetObservedTimestamp(pcommon.NewTimestampFromTime(j.receivedAt))
	lr.SetSeverityNumber(plog.SeverityNumberWarn)
	lr.SetSeverityText("WARN")
	lr.Body().SetStr(eventReplayLost)
	a := lr.Attributes()
	a.PutStr("event.name", eventReplayLost)
	a.PutStr("ouo.replay.id", hex32(seg.event.ReplayID))
	a.PutInt("ouo.replay.sequence", int64(seg.event.SegmentID))
	a.PutStr("ouo.replay.lost.reason", reason)
	a.PutBool("ouo.replay.web", seg.web)
	if seg.event.Release != "" {
		a.PutStr("ouo.sentry.release", seg.event.Release)
	}
	if seg.event.User != nil && seg.event.User.ID != "" {
		a.PutStr("user.id", string(seg.event.User.ID))
	}
	if seg.os != "" {
		a.PutStr("os.name", seg.os)
	}
	if err := logsNext.ConsumeLogs(client.NewContext(ctx, j.clientInfo()), ld); err != nil {
		r.drop(ctx, project, "consumer_replay_lost")
		r.set.Logger.Debug("replay lost record rejected by the pipeline", zap.Error(err))
	}
}

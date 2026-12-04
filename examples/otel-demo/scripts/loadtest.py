#!/usr/bin/env python3
"""Load test the shop on ouo: Locust users in stages, feature flags flipped per stage, and
what the ouo stack did with the load, read back from Mimir (ouo-collector's own metrics)
and Loki (sessions and replays that arrived).

    scripts/loadtest.py [--env <ouo env>] [--stages SPEC] [--out DIR]

SPEC is a comma-separated list of stages, each `users:duration[:flag=variant+flag=variant]`:

    10:3m                         10 Locust users for 3 minutes
    50:5m:paymentFailure=50%      50 users for 5 minutes with half the payments failing

The default runs a warm-up, a ramp, a peak with failures and a cool-down. Stdlib only.
Writes <out>/loadtest.json and <out>/loadtest.html (self-contained).
"""
from __future__ import annotations

import argparse
import datetime as dt
import html
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
SHOP = "http://localhost:8080"
DEFAULT_STAGES = (
    "10:3m,"
    "30:5m:imageSlowLoad=5sec,"
    "60:5m:paymentFailure=50%+cartFailure=25%,"
    "60:3m:paymentFailure=off+cartFailure=off+imageSlowLoad=off,"
    "0:2m"
)

# PromQL over ouo-collector's own metrics (its periodic OTLP reader to Mimir; job ouo-collector).
# The shop's collector reports as job otelcol-contrib.
COLLECTOR_QUERIES = {
    "spans accepted /s": 'sum(rate(otelcol_receiver_accepted_spans{job="ouo-collector"}[1m]))',
    "spans refused /s": 'sum(rate(otelcol_receiver_refused_spans{job="ouo-collector"}[1m]))',
    "log records accepted /s": 'sum(rate(otelcol_receiver_accepted_log_records{job="ouo-collector"}[1m]))',
    "log records refused /s": 'sum(rate(otelcol_receiver_refused_log_records{job="ouo-collector"}[1m]))',
    "metric points accepted /s": 'sum(rate(otelcol_receiver_accepted_metric_points{job="ouo-collector"}[1m]))',
    "replay queue size": 'max(otelcol_exporter_queue_size{job="ouo-collector", exporter="otlp_http/muninn"})',
    "shop collector queue": 'max(otelcol_exporter_queue_size{job="otelcol-contrib", exporter="otlp_http/ouo"})',
    "collector RSS MiB": 'max(otelcol_process_memory_rss{job="ouo-collector"}) / 1048576',
}


def parse_duration(s: str) -> int:
    unit = s[-1]
    n = float(s[:-1]) if unit in "smh" else float(s)
    return int(n * {"s": 1, "m": 60, "h": 3600}.get(unit, 1))


def parse_stages(spec: str) -> list[dict]:
    stages = []
    for part in spec.split(","):
        bits = part.strip().split(":")
        flags = {}
        if len(bits) > 2 and bits[2]:
            for kv in bits[2].split("+"):
                k, v = kv.split("=", 1)
                flags[k] = v
        stages.append({"users": int(bits[0]), "seconds": parse_duration(bits[1]), "flags": flags})
    return stages


def http(method: str, url: str, data: dict | None = None, timeout: float = 15) -> bytes:
    body = urllib.parse.urlencode(data).encode() if data is not None else None
    req = urllib.request.Request(url, data=body, method=method)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def locust_swarm(users: int) -> None:
    # Stopping waits for the Playwright users to close their browsers: slow, and not worth failing on.
    try:
        if users == 0:
            http("GET", f"{SHOP}/loadgen/stop", timeout=120)
        else:
            http("POST", f"{SHOP}/loadgen/swarm", {"user_count": users, "spawn_rate": max(1, users // 10)}, timeout=60)
    except (urllib.error.URLError, TimeoutError) as e:
        print(f"  locust: {e}", flush=True)


def locust_restart() -> None:
    # A fresh Locust process per run. locust_plugins starts its Playwright asyncio loop on each
    # test_start; a second start in the same process (a swarm after a stop) cannot run that loop
    # under Python 3.14, and every Playwright user then hangs the spawner. A restart also zeroes
    # the stats. The demo's Locust autostarts LOCUST_USERS users.
    subprocess.run(["docker", "restart", "load-generator"], check=True, capture_output=True, timeout=180)
    for _ in range(60):
        time.sleep(2)
        try:
            if json.loads(http("GET", f"{SHOP}/loadgen/stats/requests", timeout=10)).get("state") in ("running", "spawning"):
                return
        except (urllib.error.URLError, TimeoutError, ValueError, ConnectionError):
            pass
    sys.exit("Locust did not come back after the restart")


def locust_stats() -> dict:
    try:
        d = json.loads(http("GET", f"{SHOP}/loadgen/stats/requests", timeout=60))
    except (urllib.error.URLError, TimeoutError, ValueError) as e:
        return {"error": str(e)}
    total = next((s for s in d.get("stats", []) if s.get("name") == "Aggregated"), {})
    return {
        "users": d.get("user_count"),
        "rps": round(d.get("total_rps", 0.0), 1),
        "fail_ratio": round(d.get("fail_ratio", 0.0), 3),
        "p95_ms": total.get("response_time_percentile_0.95"),
        "requests": total.get("num_requests"),
        "failures": total.get("num_failures"),
    }


def prom(mimir: str, q: str) -> float | None:
    url = f"{mimir}/prometheus/api/v1/query?" + urllib.parse.urlencode({"query": q})
    try:
        d = json.loads(http("GET", url))
        res = d["data"]["result"]
        return round(float(res[0]["value"][1]), 2) if res else 0.0
    except (urllib.error.URLError, TimeoutError, ValueError, KeyError, IndexError):
        return None


def loki_count(loki: str, logql: str, end_ns: int) -> float | None:
    url = f"{loki}/loki/api/v1/query?" + urllib.parse.urlencode({"query": logql, "time": end_ns})
    try:
        d = json.loads(http("GET", url, timeout=60))
        res = d["data"]["result"]
        return float(res[0]["value"][1]) if res else 0.0
    except (urllib.error.URLError, TimeoutError, ValueError, KeyError, IndexError):
        return None


FLAGS_FILE = os.path.join(HERE, "..", "upstream", "src", "flagd", "demo.flagd.json")


def check_flags(stages: list[dict]) -> None:
    known = json.load(open(FLAGS_FILE))["flags"]
    for st in stages:
        for name, variant in st["flags"].items():
            if name not in known or variant not in known[name]["variants"]:
                have = list(known[name]["variants"]) if name in known else "no such flag"
                sys.exit(f"flag {name}={variant}: variants are {have}")


def set_flags(flags: dict) -> None:
    for name, variant in flags.items():
        subprocess.run([os.path.join(HERE, "shop.sh"), "flag", name, variant], check=True)


def docker_mem(env: str) -> dict:
    out = subprocess.run(
        ["docker", "stats", "--no-stream", "--format", "{{.Name}}\t{{.MemUsage}}\t{{.CPUPerc}}"],
        capture_output=True, text=True, timeout=60,
    ).stdout
    rows = {}
    for line in out.splitlines():
        name, mem, cpu = line.split("\t")
        if name.startswith(f"ouo-{env}-") and any(k in name for k in ("collector", "muninn", "loki", "tempo", "mimir")) or name in ("frontend", "frontend-proxy", "load-generator", "otel-collector"):
            rows[name] = {"mem": mem.split(" / ")[0], "cpu": cpu}
    return rows


def report_html(result: dict) -> str:
    def table(rows: list[dict], cols: list[str]) -> str:
        head = "".join(f"<th>{html.escape(c)}</th>" for c in cols)
        body = "".join(
            "<tr>" + "".join(f"<td>{html.escape(str(r.get(c, '')))}</td>" for c in cols) + "</tr>" for r in rows
        )
        return f"<table><thead><tr>{head}</tr></thead><tbody>{body}</tbody></table>"

    stage_rows, metric_rows = [], []
    for i, st in enumerate(result["stages"]):
        last = st["samples"][-1] if st["samples"] else {}
        flags = ", ".join(f"{k}={v}" for k, v in st["flags"].items()) or "none"
        stage_rows.append({"stage": i + 1, "users": st["users"], "duration s": st["seconds"], "flags": flags,
                           **{k: v for k, v in last.get("locust", {}).items()}})
        metric_rows.append({"stage": i + 1, **(last.get("collector") or {})})
    totals = result.get("totals", {})
    mem = result.get("docker_peak", {})
    mem_rows = [{"container": k, **v} for k, v in sorted(mem.items())]
    return f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Shop load test</title>
<style>
:root{{--bg:#fff;--fg:#1d1d1f;--mut:#6e6e73;--line:#e5e5ea;--acc:#0a66c2}}
@media (prefers-color-scheme:dark){{:root{{--bg:#111;--fg:#f2f2f7;--mut:#a1a1a6;--line:#2c2c2e;--acc:#64a8ff}}}}
body{{background:var(--bg);color:var(--fg);font:15px/1.5 -apple-system,system-ui,sans-serif;margin:0;padding:24px 16px;max-width:1100px;margin:auto}}
h1{{font-size:22px}} h2{{font-size:17px;margin-top:28px}} p{{color:var(--mut)}}
table{{border-collapse:collapse;width:100%;font-variant-numeric:tabular-nums;display:block;overflow-x:auto}}
th,td{{border-bottom:1px solid var(--line);padding:6px 10px;text-align:left;white-space:nowrap}}
th{{color:var(--mut);font-weight:600}}
</style></head><body>
<h1>Shop load test on ouo env <code>{html.escape(result["env"])}</code></h1>
<p>{html.escape(result["started"])} to {html.escape(result["ended"])}. Locust users in stages against the OpenTelemetry Demo 3.1.0
frontend (browser users run <code>@ouo11y/browser</code> with replay); ouo-collector metrics from Mimir, sessions and replays from Loki.</p>
<h2>Stages (Locust, end of stage)</h2>{table(stage_rows, ["stage","users","duration s","flags","rps","fail_ratio","p95_ms","requests","failures"])}
<h2>ouo-collector (end of stage)</h2>{table(metric_rows, ["stage", *COLLECTOR_QUERIES.keys()])}
<h2>What arrived over the whole run</h2>{table([totals], list(totals.keys()))}
<h2>Peak memory and CPU per container</h2>{table(mem_rows, ["container","mem","cpu"])}
</body></html>"""


def mem_bytes(s: str) -> float:
    units = {"B": 1, "KiB": 1024, "MiB": 1024**2, "GiB": 1024**3, "kB": 1e3, "MB": 1e6, "GB": 1e9}
    for u in sorted(units, key=len, reverse=True):
        if s.endswith(u):
            try:
                return float(s[: -len(u)]) * units[u]
            except ValueError:
                return 0.0
    return 0.0


def run_stages(stages: list[dict], result: dict, peak: dict, mimir: str, every: int, t0: float) -> None:
    for i, st in enumerate(stages):
        print(f"stage {i + 1}/{len(stages)}: {st['users']} users, {st['seconds']} s, flags {st['flags'] or 'none'}", flush=True)
        set_flags(st["flags"])
        locust_swarm(st["users"])
        rec = {**st, "samples": []}
        end = time.time() + st["seconds"]
        while time.time() < end:
            time.sleep(min(every, max(1, end - time.time())))
            sample = {
                "t": round(time.time() - t0),
                "locust": locust_stats(),
                "collector": {k: prom(mimir, q) for k, q in COLLECTOR_QUERIES.items()},
            }
            for name, v in docker_mem(result["env"]).items():
                if name not in peak or mem_bytes(v["mem"]) > mem_bytes(peak[name]["mem"]):
                    peak[name] = v
            rec["samples"].append(sample)
            c = sample["collector"]
            print(f"  t={sample['t']}s {sample['locust']} spans/s={c['spans accepted /s']} "
                  f"logs/s={c['log records accepted /s']} refused={c['log records refused /s']}", flush=True)
        result["stages"].append(rec)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--env", default=None)
    ap.add_argument("--stages", default=DEFAULT_STAGES)
    ap.add_argument("--project", default="demo", help="ouo project id the shop sends as (OUO_PROJECT_ID)")
    ap.add_argument("--out", default=os.path.join(HERE, "..", "reports"))
    ap.add_argument("--sample", type=int, default=30, help="seconds between samples")
    a = ap.parse_args()
    env = a.env or subprocess.run([os.path.join(REPO, "deploy/envs/ouo-env"), "slug"], capture_output=True, text=True).stdout.strip()
    mimir, loki = f"http://mimir.{env}.ouo.localhost", f"http://loki.{env}.ouo.localhost"
    stages = parse_stages(a.stages)
    check_flags(stages)
    os.makedirs(a.out, exist_ok=True)

    t0 = time.time()
    result = {"env": env, "started": dt.datetime.now().isoformat(timespec="seconds"), "stages": []}
    peak: dict = {}
    locust_restart()
    try:
        run_stages(stages, result, peak, mimir, a.sample, t0)
    except KeyboardInterrupt:
        print("interrupted: writing the report for the stages run so far", flush=True)
    finally:
        locust_swarm(0)
        set_flags({"paymentFailure": "off", "cartFailure": "off", "imageSlowLoad": "off"})

    rng = f"{int(time.time() - t0) + 60}s"
    end_ns = time.time_ns()
    def count(event: str) -> float | None:
        q = (f'sum(count_over_time({{ouo_project_id="{a.project}", service_name=~"frontend-web|react-native-app", '
             f'event_name="{event}"}} [{rng}]))')
        return loki_count(loki, q, end_ns)

    result["totals"] = {
        "sessions started": count("session.start"),
        "exceptions": count("exception"),
        "web vitals": count("browser.web_vital"),
        "replay chunks": count("ouo.replay.chunk"),
    }
    result["docker_peak"] = peak
    result["ended"] = dt.datetime.now().isoformat(timespec="seconds")
    with open(os.path.join(a.out, "loadtest.json"), "w") as f:
        json.dump(result, f, indent=2)
    with open(os.path.join(a.out, "loadtest.html"), "w") as f:
        f.write(report_html(result))
    print(json.dumps(result["totals"], indent=2))
    print(f"report: {os.path.abspath(os.path.join(a.out, 'loadtest.html'))}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

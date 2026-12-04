#!/usr/bin/env bash
# Run the OpenTelemetry Demo 3.1.0 ("Astronomy Shop") on an ouo env.
#
#   scripts/shop.sh up   [--env <ouo env>]   fetch 3.1.0, apply our patches, build, start
#   scripts/shop.sh down                     stop the shop (its volumes are kept; no --env needed)
#   scripts/shop.sh ps | logs [service]      compose status / logs
#   scripts/shop.sh flag <name> <variant>    flip a flagd feature flag (e.g. paymentFailure 50%)
#
# The ouo side runs first: deploy/envs/ouo-env up <env> --muninn (<env> defaults to the branch
# slug). `up` joins that env's network and exports to its collector container.
# Shop UI: http://localhost:8080, Locust at http://localhost:8080/loadgen/, flags at
# http://localhost:8080/feature/.
set -euo pipefail

TAG=3.1.0
COMMIT=dedc0178918e260823323b8d95005a8cb924b007
HERE="$(cd "$(dirname "$0")/.." && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
UP="$HERE/upstream"
PROJECT=otel-shop

cmd="${1:-}"; shift || true
ENV_NAME="$("$REPO/deploy/envs/ouo-env" slug)"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --env) ENV_NAME="$2"; shift 2 ;;
    *) break ;;
  esac
done

fetch() {
  if [[ ! -d "$UP/.git" ]]; then
    git clone -q --depth 1 --branch "$TAG" https://github.com/open-telemetry/opentelemetry-demo.git "$UP"
  fi
  local head; head="$(git -C "$UP" rev-parse HEAD)"
  [[ "$head" == "$COMMIT" ]] || { echo "upstream is at $head, expected $TAG ($COMMIT)" >&2; exit 1; }
  # Apply each patch once; a patch that is already in the tree is skipped. Never resets
  # the tree, so local edits in upstream/ survive (scripts/patches.sh refreshes the patches).
  for p in "$HERE"/patches/*.patch; do
    if git -C "$UP" apply --reverse --check "$p" 2>/dev/null; then continue; fi
    git -C "$UP" apply --whitespace=nowarn "$p" || { echo "patch $(basename "$p") does not apply: upstream/ has other edits" >&2; exit 1; }
  done
}

ouo_env() {
  # The ouo env's compose project names its network and its collector container.
  local vars; vars="$("$REPO/deploy/envs/ouo-env" env "$ENV_NAME")" || { echo "start it first: deploy/envs/ouo-env up $ENV_NAME --muninn" >&2; exit 1; }
  eval "$vars"
  export OUO_NETWORK="${OUO_COMPOSE_PROJECT}_default" OUO_COLLECTOR="${OUO_COMPOSE_PROJECT}-otel-collector-1"
}

compose() {
  # down, ps and logs do not need the ouo env: the override only needs its names to parse.
  : "${OUO_NETWORK:=unused}" "${OUO_COLLECTOR:=unused}"
  export OUO_NETWORK OUO_COLLECTOR OUO_SHOP_DIR="$HERE/shop" OUO_UPSTREAM_DIR="$UP" DEMO_VERSION="$TAG" IMAGE_VERSION="$TAG"
  docker compose -p "$PROJECT" --project-directory "$UP" --env-file "$UP/.env" \
    -f "$UP/compose.yaml" -f "$HERE/shop/compose.ouo.yaml" "$@"
}

case "$cmd" in
  up)
    ouo_env
    fetch
    docker build -q -t "ouo-otel-demo:$TAG-frontend" -f "$UP/src/frontend/Dockerfile" "$UP" >/dev/null
    compose up -d --no-build --pull missing
    echo "shop on ouo env $ENV_NAME:"
    echo "  shop     http://localhost:8080"
    echo "  locust   http://localhost:8080/loadgen/"
    echo "  flags    http://localhost:8080/feature/"
    echo "  grafana  http://grafana.$ENV_NAME.ouo.localhost (admin / testing567)"
    ;;
  down) compose down ;;
  ps) compose ps ;;
  logs) compose logs --tail 100 "$@" ;;
  flag)
    name="$1"; variant="$2"
    f="$UP/src/flagd/demo.flagd.json"
    python3 - "$f" "$name" "$variant" <<'PY'
import json, sys
path, name, variant = sys.argv[1:]
d = json.load(open(path))
flag = d["flags"][name]
if variant not in flag["variants"]:
    sys.exit(f"{name}: no variant {variant!r}; have {list(flag['variants'])}")
flag["defaultVariant"] = variant
json.dump(d, open(path, "w"), indent=2)
print(f"{name} -> {variant}")
PY
    ;;
  *) sed -n '2,13p' "$0"; exit 2 ;;
esac

#!/usr/bin/env bash
# DAST for agentic-service: OWASP ZAP (automation framework) + targeted HTTP checks.
#
# Starts a throwaway agentic-service on 127.0.0.1 with:
#   - a random API key generated per run,
#   - backends (ticket API, RabbitMQ) and the LLM pointed at closed local ports,
#   - its own temp working directory, so no .env is loaded.
# Nothing outside localhost is contacted; no LLM credit can be spent.
#
# Usage:
#   security-review/dast/run-dast.sh            # ZAP + checks
#   SKIP_ZAP=1 security-review/dast/run-dast.sh # targeted checks only (fast)
#
# Needs: java 17+, curl, python3, and ZAP unpacked at $ZAP_HOME
# (default ~/.cache/garamatic-dast/zap; see security-review/dast/README.md).
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT_DIR="$REPO/security-review/dast/results"
ZAP_HOME="${ZAP_HOME:-$HOME/.cache/garamatic-dast/zap}"
PORT="${PORT:-3001}"
TARGET="http://127.0.0.1:$PORT"
KEY="dast-$(python3 -c 'import secrets; print(secrets.token_hex(12))')"
RUN_DIR="$(mktemp -d -t garamatic-dast.XXXXXX)"
mkdir -p "$OUT_DIR"

# shellcheck disable=SC2329  # invoked via trap
cleanup() {
  [ -f "$RUN_DIR/api.pid" ] && kill "$(cat "$RUN_DIR/api.pid")" 2>/dev/null
  rm -rf "$RUN_DIR"
}
trap cleanup EXIT

if lsof -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
  echo "port $PORT is already in use; stop it or set PORT=..." >&2
  exit 2
fi

# ── Start the throwaway target ────────────────────────────────────────────────
# exec keeps the recorded PID equal to the server's, so cleanup really stops it.
( cd "$RUN_DIR" && exec env -i PATH="$PATH" HOME="$HOME" OTEL_SDK_DISABLED=true \
    API_HOST=127.0.0.1 API_PORT="$PORT" API_KEY="$KEY" LOG_LEVEL=INFO \
    AGENT_DB_PATH="$RUN_DIR/approvals.db" TICKET_API_URL=http://127.0.0.1:5999 \
    LLM_PROVIDER=llamacpp LLM_BASE_URL=http://127.0.0.1:9/v1 \
    RABBITMQ_HOST=127.0.0.1 RABBITMQ_PORT=5998 \
    "$REPO/agentic-service/.venv/bin/python" -m agentic_service.api ) \
    > "$OUT_DIR/target.log" 2>&1 &
echo $! > "$RUN_DIR/api.pid"

for _ in $(seq 1 40); do
  curl -fs "$TARGET/health" >/dev/null 2>&1 && break
  sleep 0.5
done
curl -fs "$TARGET/health" >/dev/null || { echo "target did not start; see $OUT_DIR/target.log" >&2; exit 2; }
echo "target up: $TARGET (pid $(cat "$RUN_DIR/api.pid"))"

# ── Targeted checks (deterministic, one line per check) ───────────────────────
python3 "$REPO/security-review/dast/http_checks.py" "$TARGET" "$KEY" | tee "$OUT_DIR/http-checks.txt"
checks_rc=${PIPESTATUS[0]}

# ── OWASP ZAP ─────────────────────────────────────────────────────────────────
zap_rc=0
status_mix() {  # status-code histogram of target.log lines after line $1
  tail -n +"$(( $1 + 1 ))" "$OUT_DIR/target.log" | grep -oE '" [0-9]{3} ' | sort | uniq -c | sort -rn
}
if [ "${SKIP_ZAP:-0}" != "1" ]; then
  [ -x "$ZAP_HOME/zap.sh" ] || { echo "ZAP not found at $ZAP_HOME" >&2; exit 2; }
  : > "$OUT_DIR/zap-console.log"

  # Pass 1: unauthenticated.
  start=$(wc -l < "$OUT_DIR/target.log")
  TARGET="$TARGET" OUT_DIR="$OUT_DIR" \
    "$ZAP_HOME/zap.sh" -cmd -dir "$RUN_DIR/zaphome-unauth" -port 8095 \
    -autorun "$REPO/security-review/dast/zap-plan-unauth.yaml" >> "$OUT_DIR/zap-console.log" 2>&1
  rc1=$?
  { echo "unauthenticated pass — target responses:"; status_mix "$start"; } > "$OUT_DIR/zap-auth-coverage.txt"

  # Pass 2: authenticated active scan. ZAP adds the header to every request.
  start=$(wc -l < "$OUT_DIR/target.log")
  TARGET="$TARGET" OUT_DIR="$OUT_DIR" \
    ZAP_AUTH_HEADER=Authorization ZAP_AUTH_HEADER_VALUE="Bearer $KEY" ZAP_AUTH_HEADER_SITE=127.0.0.1 \
    "$ZAP_HOME/zap.sh" -cmd -dir "$RUN_DIR/zaphome-auth" -port 8096 \
    -autorun "$REPO/security-review/dast/zap-plan-auth.yaml" >> "$OUT_DIR/zap-console.log" 2>&1
  rc2=$?
  zap_rc=$(( rc1 != 0 ? rc1 : rc2 ))

  # Prove pass 2 really got past authentication.
  total=$(tail -n +"$(( start + 1 ))" "$OUT_DIR/target.log" | grep -cE '" [0-9]{3} ')
  denied=$(tail -n +"$(( start + 1 ))" "$OUT_DIR/target.log" | grep -cE '" 401 ')
  { echo; echo "authenticated pass — target responses:"; status_mix "$start"
    echo "authenticated share: $(( total - denied ))/$total requests passed auth"; } \
    >> "$OUT_DIR/zap-auth-coverage.txt"
  cat "$OUT_DIR/zap-auth-coverage.txt"
  if [ "$total" -eq 0 ] || [ $(( (total - denied) * 100 / total )) -lt 80 ]; then
    echo "WARNING: authenticated pass mostly hit 401 — results do not cover protected routes" >&2
    zap_rc=3
  fi

  python3 "$REPO/security-review/dast/summarize_zap.py" "$OUT_DIR/zap-report.json" \
    | tee "$OUT_DIR/zap-summary.txt"
  python3 "$REPO/security-review/dast/summarize_zap.py" "$OUT_DIR/zap-unauth.json" \
    > "$OUT_DIR/zap-unauth-summary.txt"
fi

# Never keep the per-run key in committed output.
sed -i.bak "s/$KEY/<redacted-key>/g" "$OUT_DIR"/*.txt "$OUT_DIR"/*.log "$OUT_DIR"/*.json \
  "$OUT_DIR"/*.html 2>/dev/null; rm -f "$OUT_DIR"/*.bak

echo "results: $OUT_DIR  (http checks rc=$checks_rc, zap rc=$zap_rc)"
exit $(( checks_rc != 0 ? checks_rc : zap_rc ))

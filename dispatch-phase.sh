#!/usr/bin/env bash
# ============================================================================
# dispatch-phase.sh — Auto-update VF (Visual Office) specialist phases
# ============================================================================
# Called automatically when specialists are dispatched/completed.
# No more manual PUTs from Oly — this script handles it all.
#
# Usage:
#   dispatch-phase.sh <specialist_id> <status> <task_label> [zone]
#
# Parameters:
#   specialist_id  — builder|sentry|archive|bulwark|sage|haven|ledger|main
#   status         — working|idle|completed
#   task_label     — human-readable task description
#   zone           — (optional) desk|data_center|meeting|workshop|vault|home|datacenter|…
#
# Examples:
#   dispatch-phase.sh builder working "building dispatch script" datacenter
#   dispatch-phase.sh builder idle ""                              # auto-logs to history
#   dispatch-phase.sh sentry working "network audit" data_center
# ============================================================================

set -euo pipefail

# ─── Config ──────────────────────────────────────────────────────────
API_BASE="${VF_API_BASE:-http://mission-api.mission-control.svc.cluster.local:8000}"
API_PATH="/api/visual-office"
CONNECT_TIMEOUT="${VF_CONNECT_TIMEOUT:-5}"
REQUEST_TIMEOUT="${VF_REQUEST_TIMEOUT:-15}"

# ─── Argument parsing ────────────────────────────────────────────────
SPECIALIST_ID="${1:-}"
STATUS="${2:-}"
TASK_LABEL="${3:-}"
ZONE="${4:-}"

usage() {
    cat <<EOF
Usage: $(basename "$0") <specialist_id> <status> <task_label> [zone]

  specialist_id  — builder|sentry|archive|bulwark|sage|haven|ledger|main
  status         — working|idle|completed
  task_label     — human-readable task description
  zone           — (optional) desk|data_center|meeting|workshop|vault|home|datacenter|…

Examples:
  $(basename "$0") builder working "building dispatch script" datacenter
  $(basename "$0") builder idle ""
  $(basename "$0") sentry working "network audit" data_center

Environment:
  VF_API_BASE         — API base URL (default: $API_BASE)
  VF_CONNECT_TIMEOUT  — curl connect timeout seconds (default: $CONNECT_TIMEOUT)
  VF_REQUEST_TIMEOUT  — curl max time seconds (default: $REQUEST_TIMEOUT)
EOF
    exit 1
}

if [[ -z "$SPECIALIST_ID" || -z "$STATUS" ]]; then
    echo "[dispatch-phase] ERROR: specialist_id and status are required" >&2
    usage
fi

# ─── Normalize status ────────────────────────────────────────────────
# "completed" is an alias for "idle" — the backend auto-logs to history
# when transitioning from working→idle.
case "$STATUS" in
    working|idle|completed)
        if [[ "$STATUS" == "completed" ]]; then
            STATUS="idle"
        fi
        ;;
    *)
        echo "[dispatch-phase] ERROR: invalid status '$STATUS'. Must be one of: working, idle, completed" >&2
        exit 2
        ;;
esac

# ─── Build task label with zone context ──────────────────────────────
# The API auto-classifies zone from task_label keywords.
# If zone is explicitly provided, we prepend it to the label
# as structured metadata so classification works reliably.
FINAL_LABEL="$TASK_LABEL"
if [[ -n "$ZONE" && -n "$TASK_LABEL" ]]; then
    # Include zone as keyword prefix for classification
    FINAL_LABEL="[$ZONE] $TASK_LABEL"
fi

# ─── Build curl args ─────────────────────────────────────────────────
CURL_ARGS=(
    --silent
    --show-error
    --connect-timeout "$CONNECT_TIMEOUT"
    --max-time "$REQUEST_TIMEOUT"
    --request PUT
    --header "Content-Type: application/json"
)

# ─── Build JSON payload ──────────────────────────────────────────────
NOW_MS="$(date +%s%3N 2>/dev/null || echo $(($(date +%s) * 1000)))"

if [[ "$STATUS" == "working" ]]; then
    PAYLOAD=$(cat <<EOF
{
  "status": "working",
  "task_label": "${FINAL_LABEL}",
  "started_at": ${NOW_MS}
}
EOF
)
else
    # idle/completed: hand back to the backend — history is auto-logged
    # by the visual_office router when detecting working→idle transition
    PAYLOAD=$(cat <<EOF
{
  "status": "idle",
  "completed_at": ${NOW_MS}
}
EOF
)
fi

# ─── Execute ─────────────────────────────────────────────────────────
URL="${API_BASE}${API_PATH}/${SPECIALIST_ID}"

echo "[dispatch-phase] → $STATUS :: $SPECIALIST_ID :: ${FINALAL_LABEL:-"(no label)"}" >&2
echo "[dispatch-phase] PUT $URL" >&2

HTTP_CODE=$(curl "${CURL_ARGS[@]}" \
    --output /tmp/dispatch-phase-response.json \
    --write-out '%{http_code}' \
    --data "$PAYLOAD" \
    "$URL" 2>/tmp/dispatch-phase-error.log)

CURL_EXIT=$?

if [[ $CURL_EXIT -ne 0 ]]; then
    echo "[dispatch-phase] ERROR: curl failed (exit=$CURL_EXIT)" >&2
    cat /tmp/dispatch-phase-error.log >&2
    exit 3
fi

if [[ "$HTTP_CODE" -ge 200 && "$HTTP_CODE" -lt 300 ]]; then
    RESPONSE=$(cat /tmp/dispatch-phase-response.json 2>/dev/null || echo "{}")
    echo "[dispatch-phase] ✓ OK ($HTTP_CODE) :: $SPECIALIST_ID → $STATUS" >&2
    echo "$RESPONSE"
    exit 0
else
    echo "[dispatch-phase] ERROR: HTTP $HTTP_CODE" >&2
    cat /tmp/dispatch-phase-response.json >&2 2>/dev/null || true
    exit 4
fi

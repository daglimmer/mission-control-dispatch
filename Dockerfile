# ─── Build Stage ────────────────────────────────────────────────────
FROM alpine:3.21

RUN apk add --no-cache curl bash jq

COPY dispatch-phase.sh /usr/local/bin/dispatch-phase.sh
RUN chmod +x /usr/local/bin/dispatch-phase.sh

# Default API base (overridable via VF_API_BASE env var)
ENV VF_API_BASE=http://mission-api.mission-control.svc.cluster.local:8000

ENTRYPOINT ["/usr/local/bin/dispatch-phase.sh"]
